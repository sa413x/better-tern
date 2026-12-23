--!strict
-- Commits, pushes, pulls and pull requests, and the drafts of their messages.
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
	filled: number, -- grows when an agent puts text in
	fresh: boolean, -- just asked for, so its field takes the keys
	push: boolean, -- after the commit
	base: string?, -- the branch a pull request goes to; on a commit's draft, one follows the push
}

local commit = {
	drafts = {} :: { [string]: Draft }, -- by repository root
	busy = {} :: { [string]: { key: string, args: any } }, -- by root: the message saying what runs there
	changed = (nil :: any) :: () -> (), -- the window's part
}

local function trim(text: string): string
	return (string.gsub(text, "^%s*(.-)%s*$", "%1"))
end

-- `key` names the message for what starts in `root`; nil when it is over.
local function settle(root: string, key: string?, cx: any, args: any)
	commit.busy[root] = (if key then { key = key, args = args } else nil) :: any
	commit.changed()
	if not key then
		repo.reread(cx)
	end
end

local function done(r: Repo, title: string)
	run(r.root, { "git", "log", "-1", "--format=%h %s" }, 10000, function(last, cx)
		cx:toast("success", t(title, { branch = r.branch :: string }), trim(last.stdout))
		settle(r.root, nil, cx)
	end)
end

local open_request: (r: Repo, base: string, by: writer.Writer, cx: any) -> ()

local function push(r: Repo, committed: boolean, cx: any, after: ((cx: any) -> ())?)
	settle(r.root, "dock.pushing", cx)
	local argv = if r.upstream then { "git", "push" } else { "git", "push", "-u", "origin", "HEAD" }
	run(r.root, argv, 600000, function(pushed, cx)
		if pushed.status ~= 0 then
			cx:toast("error", t(if committed then "dock.kept" else "dock.push_failed"), reason(pushed))
			repo.ask_again(r.root)
			settle(r.root, nil, cx)
		elseif after then
			settle(r.root, nil, cx)
			after(cx)
		else
			done(r, "dock.pushed")
		end
	end)
end

local function pull(r: Repo, cx: any)
	settle(r.root, "dock.pulling", cx)
	-- Commits of one's own go on top of the new ones.
	local rebase = r.ahead > 0
	run(r.root, { "git", "pull", if rebase then "--rebase" else "--ff-only" }, 600000, function(pulled, cx)
		if pulled.status == 0 then
			done(r, "dock.pulled")
			return
		end
		cx:toast("error", t("dock.pull_failed"), reason(pulled))
		if rebase then
			-- Out of a rebase that met a conflict; without one this does nothing.
			run(r.root, { "git", "rebase", "--abort" }, 60000, function(_, cx)
				settle(r.root, nil, cx)
			end)
		else
			settle(r.root, nil, cx)
		end
	end)
end

local function land(d: Draft, cx: any)
	local r = d.repo
	local message = d.subject .. (if d.body ~= "" then "\n\n" .. d.body else "")
	commit.drafts[r.root] = nil
	settle(r.root, "dock.committing", cx)
	run(r.root, { "git", "diff", "--cached", "--quiet" }, 60000, function(index)
		local nothing_staged = index.status == 0
		local function committed(result: process.Result, cx: any)
			if result.status == 0 then
				if not d.push then
					done(r, "dock.committed")
				elseif d.base then
					push(r, true, cx, function(cx)
						open_request(r, d.base :: string, d.by, cx)
					end)
				else
					push(r, true, cx)
				end
				return
			end
			cx:toast("error", t("dock.commit_failed"), reason(result))
			d.fresh = false
			commit.drafts[r.root] = d
			-- Leave the index as it was. Mid-merge a reset would drop the merge itself.
			if nothing_staged and not r.operation then
				run(r.root, { "git", "reset", "-q" }, 60000, function(_, cx)
					settle(r.root, nil, cx)
				end)
			else
				settle(r.root, nil, cx)
			end
		end
		local function write()
			run(r.root, { "git", "commit", "-F", "-" }, 600000, committed, { stdin = message })
		end
		if not nothing_staged then
			write()
			return
		end
		run(r.root, { "git", "add", "-A" }, 300000, function(added, cx)
			if added.status == 0 then
				write()
			else
				committed(added, cx)
			end
		end)
	end)
end

local function create_request(d: Draft, cx: any)
	local r = d.repo
	commit.drafts[r.root] = nil
	settle(r.root, "dock.pr_opening", cx)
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
		settle(r.root, nil, cx)
	end, { stdin = d.body })
end

-- An agent fills the draft, unless the user wrote something meanwhile or closed it.
local function fill(d: Draft)
	local root = d.repo.root
	d.writing = true
	commit.changed()
	local function written(text: string?, why: string?, cx: any)
		d.writing = false
		if commit.drafts[root] ~= d then
			return
		elseif not text then
			cx:toast("error", t("dock.no_message", { name = d.by.name }), why)
		elseif trim(d.subject) == "" and trim(d.body) == "" then
			local first, rest = string.match(text, "^([^\r\n]*)[\r\n]*(.*)$")
			d.subject, d.body = first :: string, rest :: string
			d.filled += 1
			if d.kind == "commit" and not settings.get("preview") then
				land(d, cx)
				return
			end
		end
		commit.changed()
	end
	if d.kind == "pr" then
		writer.pull_request(d.by, root, d.base :: string, written)
	else
		writer.message(d.by, root, d.repo.staged > 0, written)
	end
end

function open_request(r: Repo, base: string, by: writer.Writer, cx: any)
	settle(r.root, "dock.pr_opening", cx)
	run(r.root, { "gh", "pr", "view", r.branch :: string, "--json", "url,state" }, 30000, function(found, cx)
		local ok, there = pcall(tern.json.decode, found.stdout)
		settle(r.root, nil, cx)
		if found.status == 0 and ok and there.state == "OPEN" then
			cx:toast("info", t("dock.pr_exists"), there.url)
			cx:open(there.url)
			return
		end
		local d: Draft = {
			kind = "pr", repo = r, by = by, subject = "", body = "", writing = false,
			filled = 0, fresh = false, push = false, base = base,
		}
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
	if not r then
		return
	elseif commit.drafts[r.root] then
		commit.close(r.root)
		return
	end
	commit.drafts[r.root] = {
		kind = "commit", repo = r, by = writer.of(cx), subject = "", body = "", writing = false,
		filled = 0, fresh = true, push = with_push, base = base,
	}
	commit.changed()
end

function commit.push(cx: any)
	local r = ready(cx)
	if r then
		push(r, false, cx)
	end
end

function commit.pull(cx: any)
	local r = ready(cx)
	if r and r.upstream and not r.operation then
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

-- Goes on with the draft: an agent writes an empty one, a written one lands.
function commit.submit(root: string, cx: any)
	local d = commit.drafts[root]
	if not d or d.writing then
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
