--!strict
-- Commits, pushes, pulls and pull requests, and the drafts of their messages.
local index = require("./index")
local process = require("./run")
local repo = require("./repo")
local settings = require("./settings")
local writer = require("./writer")
local run, reason = process.run, process.reason
local t = require("./text")

type Repo = repo.Repo

-- A message being written, by the user or an agent, in the card under the dock.
export type Draft = {
	kind: string, -- "commit" or "pr"
	repo: Repo,
	by: writer.Writer,
	subject: string,
	body: string,
	writing: boolean,
	turn: number, -- grows with each text asked for, and when the user doesn't want to wait for one any more
	filled: number, -- grows when a text is put in that the user didn't type
	fresh: boolean, -- just asked for, so its field takes the keys
	push: boolean, -- after the commit
	base: string?, -- the branch a pull request goes to; on a commit's draft, one follows the push
	ticks: { [string]: boolean }, -- by path: whether the user wants the file in the commit
	rest: boolean?, -- the same for all other files, once the user said so
	quiet: boolean?, -- written in the Git panel, so it has no card
}

local commit = {
	drafts = {} :: { [string]: Draft }, -- by repository root
	rounds = {} :: { [string]: number }, -- by root: grows when a draft goes to git or comes back from it
	busy = {} :: { [string]: { key: string, args: any } }, -- by root: the message saying what runs there
	-- By root: a branch whose commits the server has were given another base, and the last of them there.
	rewritten = {} :: { [string]: { branch: string, from: string } },
	changed = (nil :: any) :: () -> (), -- the window's part
}

local function trim(text: string): string
	return (string.gsub(text, "^%s*(.-)%s*$", "%1"))
end

local function draft(kind: string, r: Repo, by: writer.Writer, base: string?): Draft
	return {
		kind = kind, repo = r, by = by, subject = "", body = "", writing = false, turn = 0, filled = 0, fresh = false,
		push = settings.get("push"), base = base, ticks = {}, rest = nil, quiet = nil,
	}
end

function commit.is_blank(d: Draft): boolean
	return trim(d.subject .. d.body) == ""
end

-- A draft for the Git panel; it counts once it is among the drafts.
function commit.quiet(r: Repo, by: writer.Writer): Draft
	local d = draft("commit", r, by, nil)
	d.quiet = true
	return d
end

-- In the middle of a merge the files left out would be lost from it, so there is no choice.
function commit.can_pick(d: Draft): boolean
	return d.kind == "commit" and not d.repo.operation
end

-- Whether a file goes into the commit. Once something is staged, only that does unless the user says more.
function commit.picked(d: Draft, change: index.Change): boolean
	local chosen = d.ticks[change.path]
	if chosen == nil then
		chosen = d.rest
	end
	return if chosen == nil then change.staged or d.repo.staged == 0 else chosen
end

local function shown_plan(d: Draft): index.Plan
	if d.repo.operation then
		return { all = d.repo.staged == 0, add = {}, drop = {} }
	end
	return index.plan(repo.changes(d.repo), function(change)
		return commit.picked(d, change)
	end)
end

-- The same for what git says now: a file the card has not shown stays out, unless the user staged it.
local function plan_now(d: Draft, status: any): index.Plan
	if d.repo.operation then
		return { all = #status.staged == 0, add = {}, drop = {} }
	end
	local shown: { [string]: boolean } = {}
	for _, change in repo.changes(d.repo) do
		shown[change.path] = true
	end
	return index.plan(index.changes(status), function(change)
		return if shown[change.path] then commit.picked(d, change) else change.staged
	end)
end

-- `key` names the message for what starts in `root`; nil when it is over.
function commit.settle(root: string, key: string?, cx: any, args: any)
	commit.busy[root] = (if key then { key = key, args = args } else nil) :: any
	commit.changed()
	if not key then
		repo.reread(cx)
	end
end

local function done(r: Repo, title: string)
	run(r.root, { "git", "log", "-1", "--format=%h %s" }, 10000, function(last, cx)
		cx:toast("success", t(title, { branch = r.branch :: string }), trim(last.stdout))
		commit.settle(r.root, nil, cx)
	end)
end

-- Whether the branch and the one on the server went apart by a rebase here, so that only a forced push fits.
function commit.is_rewritten(r: Repo): boolean
	local was = commit.rewritten[r.root]
	return was ~= nil and was.branch == r.branch and r.ahead > 0 and r.behind > 0
end

local open_request: (r: Repo, base: string, by: writer.Writer, cx: any) -> ()

local function push(r: Repo, committed: boolean, cx: any, after: ((cx: any) -> ())?)
	commit.settle(r.root, "dock.pushing", cx)
	local argv = if r.upstream then { "git", "push" } else { "git", "push", "-u", "origin", "HEAD" }
	if commit.is_rewritten(r) then
		-- The server lets go only of the commits known here: someone's newer ones stay safe.
		local name = string.match(r.upstream :: string, "^[^/]+/(.+)$")
		table.insert(argv, `--force-with-lease={name}:{commit.rewritten[r.root].from}`)
	end
	run(r.root, argv, 600000, function(pushed, cx)
		if pushed.status == 0 then
			commit.rewritten[r.root] = nil
		end
		if pushed.status ~= 0 then
			cx:toast("error", t(if committed then "dock.kept" else "dock.push_failed"), reason(pushed))
			repo.ask_again(r.root)
			commit.settle(r.root, nil, cx)
		elseif after then
			commit.settle(r.root, nil, cx)
			after(cx)
		else
			done(r, "dock.pushed")
		end
	end)
end

local function pull(r: Repo, cx: any)
	commit.settle(r.root, "dock.pulling", cx)
	local function fail(result: process.Result, cx: any)
		cx:toast("error", t("dock.pull_failed"), reason(result))
	end
	repo.ask(r.root, false, function(asked, cx)
		if asked.status ~= 0 then
			fail(asked, cx)
			commit.settle(r.root, nil, cx)
			return
		end
		-- Commits of one's own go on top of the new ones.
		local rebase = r.ahead > 0
		local argv = if rebase then { "git", "rebase" } else { "git", "merge", "--ff-only", "@{upstream}" }
		run(r.root, argv, 600000, function(pulled, cx)
			if pulled.status == 0 then
				done(r, "dock.pulled")
				return
			end
			fail(pulled, cx)
			if rebase then
				-- Out of a rebase that met a conflict; without one this does nothing.
				run(r.root, { "git", "rebase", "--abort" }, 60000, function(_, cx)
					commit.settle(r.root, nil, cx)
				end)
			else
				commit.settle(r.root, nil, cx)
			end
		end)
	end)
end

local function land(d: Draft, cx: any)
	local r = d.repo
	local message = d.subject .. (if d.body ~= "" then "\n\n" .. d.body else "")
	local function hold(kept: Draft?)
		commit.drafts[r.root] = kept :: any
		commit.rounds[r.root] = (commit.rounds[r.root] or 0) + 1
	end
	hold(nil)
	commit.settle(r.root, "dock.committing", cx)
	local before: string? = nil -- the index as a tree, once it is about to change
	local function fail(why: string, cx: any)
		cx:toast("error", t("dock.commit_failed"), why)
		d.fresh = false
		hold(d)
		if before then
			-- Unlike a reset, this keeps a merge under way.
			run(r.root, { "git", "read-tree", "-m", before }, 60000, function(_, cx)
				commit.settle(r.root, nil, cx)
			end)
		else
			commit.settle(r.root, nil, cx)
		end
	end
	local function write()
		run(r.root, { "git", "commit", "-F", "-" }, 600000, function(result, cx)
			if result.status ~= 0 then
				fail(reason(result), cx)
			elseif not d.push then
				done(r, "dock.committed")
			elseif d.base then
				push(r, true, cx, function(cx)
					open_request(r, d.base :: string, d.by, cx)
				end)
			else
				push(r, true, cx)
			end
		end, { stdin = message })
	end
	cx.git:status(r.root):next(function(status: any, err, cx)
		if err then
			fail(tostring(err), cx)
			return
		elseif #status.conflicts > 0 then
			fail(t("dock.conflict_files", { count = #status.conflicts }), cx)
			return
		end
		local plan = plan_now(d, status)
		if index.is_ready(plan) then
			write()
			return
		end
		run(r.root, { "git", "write-tree" }, 60000, function(tree, cx)
			if tree.status ~= 0 then
				fail(reason(tree), cx)
				return
			end
			before = trim(tree.stdout)
			index.apply(r.root, plan, nil, function(applied, cx)
				if applied.status == 0 then
					write()
				else
					fail(reason(applied), cx)
				end
			end)
		end)
	end)
end

local function create_request(d: Draft, cx: any)
	local r = d.repo
	commit.drafts[r.root] = nil
	commit.settle(r.root, "dock.pr_opening", cx)
	local argv = {
		"gh", "pr", "create", "--base", d.base :: string, "--head", r.branch :: string,
		"--title", d.subject, "--body-file", "-",
	}
	run(r.root, argv, 120000, function(made, cx)
		if made.status == 0 then
			local url = string.match(made.stdout, "https://%S+") or ""
			cx:toast("success", t("dock.pr_opened"), url)
			if url ~= "" then
				cx:open(url)
			end
		else
			cx:toast("error", t("dock.pr_failed"), reason(made))
			d.fresh = false
			commit.drafts[r.root] = d
		end
		commit.settle(r.root, nil, cx)
	end, { stdin = d.body })
end

-- An agent fills the draft or writes its text anew, unless the user changed that meanwhile or closed it.
local function fill(d: Draft)
	local root = d.repo.root
	local subject, body = trim(d.subject), trim(d.body)
	local refused = if subject .. body ~= "" then trim(subject .. "\n\n" .. body) else nil
	d.writing = true
	d.turn += 1
	local turn = d.turn
	commit.changed()
	local function written(text: string?, why: string?, cx: any)
		if d.turn ~= turn then
			return
		end
		d.writing = false
		if commit.drafts[root] ~= d then
			return
		elseif not text then
			cx:toast("error", t("dock.no_message", { name = d.by.name }), why)
		elseif trim(d.subject) == subject and trim(d.body) == body then
			local first, rest = string.match(text, "^([^\r\n]*)[\r\n]*(.*)$")
			d.subject, d.body = first :: string, rest :: string
			d.filled += 1
			if d.kind == "commit" and not refused and not settings.get("preview") then
				land(d, cx)
				return
			end
		end
		commit.changed()
	end
	if d.kind == "pr" then
		writer.pull_request(d.by, root, d.base :: string, refused, written)
	else
		writer.message(d.by, root, shown_plan(d), refused, written)
	end
end

function open_request(r: Repo, base: string, by: writer.Writer, cx: any)
	commit.settle(r.root, "dock.pr_opening", cx)
	run(r.root, { "gh", "pr", "view", r.branch :: string, "--json", "url,state" }, 30000, function(found, cx)
		local ok, there = pcall(tern.json.decode, found.stdout)
		commit.settle(r.root, nil, cx)
		if found.status == 0 and ok and there.state == "OPEN" then
			cx:toast("info", t("dock.pr_exists"), there.url)
			cx:open(there.url)
			return
		end
		local d = draft("pr", r, by, base)
		commit.drafts[r.root] = d
		fill(d)
	end)
end

-- Whether something can start in the repository shown.
local function ready(cx: any): Repo?
	local r = repo.shown
	if not r or commit.busy[r.root] then
		return nil
	elseif not r.branch then
		cx:toast("warning", t("dock.detached"), t("dock.detached_hint"))
		return nil
	elseif r.conflicts > 0 then
		cx:toast("warning", t("dock.conflicts"), t("dock.conflict_files", { count = r.conflicts }))
		return nil
	end
	return r
end

-- Asks for the message; a second time, closes the card.
function commit.start(cx: any, with_push: boolean, base: string?)
	local r = ready(cx)
	local old = r and commit.drafts[r.root]
	if not r then
		return
	elseif old and not old.quiet then
		commit.close(r.root)
		return
	end
	local d = old or draft("commit", r, writer.of(cx), nil)
	d.base, d.quiet = base, nil
	d.fresh, d.push = true, with_push
	commit.drafts[r.root] = d
	commit.changed()
end

-- Takes the last commit back while no remote has it: its changes stay staged, its message is in the card.
function commit.undo(cx: any)
	local r = ready(cx)
	if not r or r.operation or not repo.has_own_commit(r) then
		return
	end
	local root = r.root
	commit.settle(root, "dock.undo", cx)
	local function fail(why: string, cx: any)
		cx:toast("error", t("dock.undo_failed"), why)
		commit.settle(root, nil, cx)
	end
	run(root, { "git", "log", "-1", "--format=%P%n%B" }, 10000, function(last, cx)
		local parents, message = string.match(last.stdout, "^([^\n]*)\n(.*)$")
		if last.status ~= 0 or not parents then
			fail(reason(last), cx)
			return
		elseif string.find(parents, " ", 1, true) then
			fail(t("dock.undo_merge"), cx)
			return
		end
		run(root, { "git", "for-each-ref", "--count=1", "--contains", "HEAD", "refs/remotes" }, 30000, function(there, cx)
			if there.status ~= 0 or there.stdout ~= "" then
				fail(if there.status ~= 0 then reason(there) else t("dock.undo_pushed"), cx)
				return
			end
			local argv = if parents == ""
				then { "git", "update-ref", "-d", "HEAD" }
				else { "git", "reset", "-q", "--soft", "HEAD~1" }
			run(root, argv, 60000, function(undone, cx)
				if undone.status ~= 0 then
					fail(reason(undone), cx)
					return
				end
				local subject, body = string.match(trim(message :: string), "^([^\r\n]*)[\r\n]*(.*)$")
				cx:toast("success", t("dock.undone"), subject)
				local old = commit.drafts[root]
				if not old or commit.is_blank(old) then
					local d = old or draft("commit", r, writer.of(cx), nil)
					d.subject, d.body, d.filled, d.fresh = subject :: string, body :: string, d.filled + 1, true
					commit.drafts[root] = d
				end
				commit.settle(root, nil, cx)
			end)
		end)
	end)
end

-- Asks the remote for new commits.
function commit.fetch(cx: any)
	local r = repo.shown
	if not r or commit.busy[r.root] then
		return
	end
	commit.settle(r.root, "desk.fetching", cx)
	repo.ask(r.root, false, function(result, cx)
		if result.status ~= 0 then
			cx:toast("error", t("desk.not_fetched"), reason(result))
		end
		commit.settle(r.root, nil, cx)
	end)
end

function commit.push(cx: any, after: ((cx: any) -> ())?)
	local r = ready(cx)
	if r then
		push(r, false, cx, after)
	end
end

function commit.pull(cx: any)
	local r = ready(cx)
	if r and r.upstream and not r.operation and not commit.is_rewritten(r) then
		pull(r, cx)
	end
end

function commit.pull_request(cx: any)
	local r = ready(cx)
	local base = r and repo.base(r)
	if not r or not base then
		return
	elseif r.files > 0 then
		commit.start(cx, true, base)
	elseif r.ahead > 0 or not r.upstream then
		local by = writer.of(cx)
		push(r, false, cx, function(cx)
			open_request(r, base, by, cx)
		end)
	else
		open_request(r, base, writer.of(cx), cx)
	end
end

function commit.close(root: string)
	commit.drafts[root] = nil
	commit.changed()
end

-- Whether at least one file is in the commit.
function commit.has_files(d: Draft): boolean
	if not commit.can_pick(d) then
		return true
	end
	for _, change in repo.changes(d.repo) do
		if commit.picked(d, change) then
			return true
		end
	end
	return false
end

-- Takes a file into the commit or leaves it out; without a path, all of them.
function commit.tick(root: string, path: string?, on: boolean)
	local d = commit.drafts[root]
	if not d or d.writing then
		return
	elseif path then
		d.ticks[path] = on
	else
		d.ticks, d.rest = {}, on
	end
	commit.changed()
end

-- Has the text written anew, by another agent if one is given. Before there is any that an agent wrote,
-- this only says who will be asked.
function commit.rewrite(root: string, by: writer.Writer?)
	local d = commit.drafts[root]
	if not d or d.writing then
		return
	end
	d.by = by or d.by
	if d.filled > 0 and not commit.is_blank(d) and commit.has_files(d) then
		fill(d)
	else
		commit.changed()
	end
end

-- Doesn't wait for the agent's text any more.
function commit.stop(root: string)
	local d = commit.drafts[root]
	if d and d.writing then
		d.writing = false
		d.turn += 1
		commit.changed()
	end
end

-- Goes on with the draft: an agent writes an empty one, a written one lands.
function commit.submit(root: string, cx: any)
	local d = commit.drafts[root]
	if not d or d.writing or not commit.has_files(d) then
		return
	end
	d.subject, d.body = trim(d.subject), trim(d.body)
	if d.subject == "" and d.body == "" then
		fill(d)
	elseif d.kind == "pr" then
		create_request(d, cx)
	else
		if d.subject == "" then
			d.subject, d.body = d.body, ""
		end
		land(d, cx)
	end
end

return commit
