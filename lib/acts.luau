--!strict
-- What the Git panel does to the repository shown besides committing: to its commits, tags, branches and
-- files. Whatever can lose something asks first, and what stops half way is taken back.
local commit = require("./commit")
local index = require("./index")
local process = require("./run")
local projects = require("./projects")
local repo = require("./repo")
local settings = require("./settings")
local t = require("./text")

type Repo = repo.Repo
type Result = process.Result

export type Ask = {
	title: string,
	text: string?,
	go: string,
	danger: boolean?,
	fields: { { label: string, value: string } }?,
	check: string?, -- something else to do with it
	files: { string }?, -- what it is about
	note: string?, -- below them
	options: { { id: string, label: string, hint: string } }?, -- one of them is picked, at first the first
	options_label: string?,
	answer: (values: { string }, checked: boolean, cx: any, picked: string) -> (),
}

local acts = {
	ask = (nil :: any) :: (ask: Ask) -> (), -- the panel's part
	changed = (nil :: any) :: (root: string) -> (), -- its commits or branches did; the panel's part
	made = (nil :: any) :: (root: string, cx: any) -> (), -- another copy of the repository; the panel's part
	-- By root: what was discarded last, and the commit it was discarded on.
	discarded = {} :: { [string]: { sha: string, count: number, head: string } },
}

local function trim(text: string): string
	return (string.gsub(text, "^%s*(.-)%s*$", "%1"))
end

-- Git takes no spaces in the name of a branch or a tag.
local function ref_name(text: string): string
	return (string.gsub(trim(text), "%s+", "-"))
end

-- The repository shown, when something can start in it.
local function free(): Repo?
	local r = repo.shown
	return if r and not commit.busy[r.root] and not acts.waiting(r) then r else nil
end

type More = { stdin: string?, env: { [string]: string }? }

local function git(root: string, args: { string }, done: (Result, any) -> (), more: More?)
	local argv = { "git" }
	for _, arg in args do
		table.insert(argv, arg)
	end
	process.run(root, argv, 600000, done, more)
end

local function finish(r: Repo, cx: any)
	acts.changed(r.root)
	commit.settle(r.root, nil, cx)
end

local function begin(r: Repo, cx: any)
	commit.settle(r.root, "desk.working", cx)
end

local function fail(result: Result, cx: any)
	local met = string.find(result.stdout .. result.stderr, "CONFLICT", 1, true)
	cx:toast("error", t("desk.failed"), if met then t("desk.conflict") else process.reason(result))
end

type Then = {
	back: { string }?, -- takes a half done one back
	done: ((cx: any) -> ())?,
	env: { [string]: string }?,
}

-- Runs one command that changes the repository.
local function act(r: Repo, args: { string }, cx: any, after: Then?)
	begin(r, cx)
	git(r.root, args, function(result, cx)
		if result.status == 0 then
			if after and after.done then
				after.done(cx)
			end
			finish(r, cx)
			return
		end
		fail(result, cx)
		if after and after.back then
			git(r.root, after.back, function(_, cx)
				finish(r, cx)
			end)
		else
			finish(r, cx)
		end
	end, { env = after and after.env })
end

local function count(root: string, args: { string }, done: (number, any) -> ())
	local all = { "rev-list", "--count" }
	for _, arg in args do
		table.insert(all, arg)
	end
	git(root, all, function(result, cx)
		done(tonumber(result.stdout) or 0, cx)
	end)
end

-- `words`, and for a merge what makes git take it as a change to the branch it was made on.
local function with_mainline(root: string, words: { string }, sha: string, done: ({ string }, any) -> ())
	git(root, { "rev-list", "--parents", "-n", "1", sha }, function(result, cx)
		local args = table.clone(words)
		if #string.split(trim(result.stdout), " ") > 2 then
			table.insert(args, "-m")
			table.insert(args, "1")
		end
		table.insert(args, sha)
		done(args, cx)
	end)
end

-- Commits ------------------------------------------------------------------------------------------------

-- Undoes the commits after this one and keeps their changes in the files, while no remote has them.
function acts.reset(sha: string, cx: any)
	local r = free()
	if not r then
		return
	end
	local later = sha .. "..HEAD"
	count(r.root, { later }, function(all)
		count(r.root, { later, "--not", "--remotes" }, function(own, cx)
			if own < all then
				cx:toast("error", t("desk.failed"), t("dock.undo_pushed"))
				return
			end
			acts.ask({
				title = t("desk.reset_title", { branch = r.branch or "HEAD", name = string.sub(sha, 1, 8) }),
				text = t("desk.commits", { count = all }),
				go = t("desk.reset_go"),
				answer = function(_, _, cx)
					act(r, { "reset", "-q", sha }, cx)
				end,
			})
		end)
	end)
end

function acts.checkout(sha: string, _cx: any)
	local r = free()
	if r then
		acts.ask({
			title = t("desk.checkout"),
			text = `{t("dock.detached")}. {t("dock.detached_hint")}.`,
			go = t("desk.checkout_go"),
			answer = function(_, _, cx)
				act(r, { "switch", "--detach", sha }, cx)
			end,
		})
	end
end

-- Moves the commit at `from` in `shas`, newest first, to the place `to`; only while no remote has any of
-- those between.
function acts.reorder(shas: { string }, from: number, to: number, cx: any)
	local r = free()
	local last = math.max(from, to)
	if not r or from == to or not shas[from] or not shas[to] then
		return
	end
	git(r.root, { "rev-list", "--parents", "-n", tostring(last), "HEAD" }, function(chain, cx)
		local lines = string.split(trim(chain.stdout), "\n")
		local base = ""
		for i = 1, last do
			local ids = string.split(trim(lines[i] or ""), " ")
			if ids[1] ~= shas[i] or #ids > 2 then
				cx:toast("error", t("desk.failed"), t("dock.undo_merge"))
				return
			end
			base = ids[2] or ""
		end
		local range = if base ~= "" then { base .. "..HEAD", "--not", "--remotes" } else { "HEAD", "--not", "--remotes" }
		count(r.root, range, function(own, cx)
			if own < last then
				cx:toast("error", t("desk.failed"), t("dock.undo_pushed"))
				return
			end
			local order = table.move(shas, 1, last, 1, {})
			table.insert(order, to, table.remove(order, from) :: string)
			local picks = ""
			for i = last, 1, -1 do
				picks ..= " " .. order[i]
			end
			-- Changes not committed yet wait aside: the files end up as they were, so they fit again.
			act(r, { "rebase", "-i", "-q", "--autostash", if base ~= "" then base else "--root" }, cx, {
				-- Git runs its editor through a shell, with the list to edit as the last word.
				env = { GIT_SEQUENCE_EDITOR = `printf 'pick %s\\n'{picks} >`, GIT_EDITOR = ":" },
				back = { "rebase", "--abort" },
			})
		end)
	end)
end

function acts.revert(sha: string, cx: any)
	local r = free()
	if r then
		with_mainline(r.root, { "revert", "--no-edit" }, sha, function(args, cx)
			act(r, args, cx, { back = { "revert", "--abort" } })
		end)
	end
end

-- Takes a commit to a branch and stays there.
function acts.cherry_pick(sha: string, to: string, remote: boolean, cx: any)
	local r = free()
	if not r then
		return
	end
	local home = if r.branch then { "switch", r.branch } else { "switch", "--detach", r.head :: string }
	begin(r, cx)
	local function pick(moved: boolean)
		with_mainline(r.root, { "cherry-pick" }, sha, function(args)
			git(r.root, args, function(result, cx)
				if result.status == 0 then
					finish(r, cx)
					return
				elseif string.find(result.stdout .. result.stderr, "is now empty", 1, true) then
					cx:toast("info", t("desk.cherry_none"))
				else
					fail(result, cx)
				end
				git(r.root, { "cherry-pick", "--abort" }, function(_, cx)
					if not moved then
						finish(r, cx)
						return
					end
					git(r.root, home, function(_, cx)
						finish(r, cx)
					end)
				end)
			end)
		end)
	end
	if to == r.branch then
		pick(false)
		return
	end
	git(r.root, if remote then { "switch", "--track", to } else { "switch", to }, function(result, cx)
		if result.status == 0 then
			pick(true)
		else
			fail(result, cx)
			finish(r, cx)
		end
	end)
end

function acts.tag(sha: string, _cx: any)
	local r = free()
	if r then
		acts.ask({
			title = t("desk.create_tag"),
			go = t("desk.create_tag"),
			fields = { { label = t("desk.name_tag"), value = "" } },
			answer = function(values, _, cx)
				act(r, { "tag", "-a", "-m", "", ref_name(values[1]), sha }, cx)
			end,
		})
	end
end

function acts.push_tag(name: string, cx: any)
	local r = free()
	if r then
		act(r, { "push", "origin", "refs/tags/" .. name }, cx, {
			done = function(cx)
				cx:toast("success", t("dock.pushed", { branch = name }))
			end,
		})
	end
end

function acts.delete_tag(name: string, _cx: any)
	local r = free()
	if r then
		acts.ask({
			title = t("desk.tag_delete_title", { name = name }),
			text = t("desk.tag_delete_text"),
			go = t("desk.delete_go"),
			danger = true,
			answer = function(_, _, cx)
				act(r, { "tag", "-d", name }, cx)
			end,
		})
	end
end

-- Branches -----------------------------------------------------------------------------------------------

function acts.switch(name: string, remote: boolean, cx: any)
	local r = free()
	if r then
		act(r, if remote then { "switch", "--track", name } else { "switch", name }, cx)
	end
end

-- A new branch from a commit; without one, from `default`, where the others start, or from where the
-- repository is, as the user picks.
function acts.new_branch(name: string, sha: string?, default: any, _cx: any)
	local r = free()
	if not r then
		return
	end
	local options = {}
	if default and r.branch and default.name ~= r.branch then
		options = {
			{ id = default.name, label = default.name, hint = t("desk.based_default") },
			{ id = "", label = r.branch, hint = t("desk.based_current") },
		}
	end
	acts.ask({
		title = t("desk.branch_title"),
		go = t("desk.create_branch"),
		fields = { { label = t("desk.name_branch"), value = name } },
		options = options,
		options_label = t("desk.based_on"),
		answer = function(values, _, cx, picked)
			local args = { "switch", "-q", "-c", ref_name(values[1]) }
			local from = sha or if picked ~= "" then picked else nil
			if from then
				table.insert(args, "--no-track")
				table.insert(args, from)
			end
			act(r, args, cx)
		end,
	})
end

function acts.rename(name: string, _cx: any)
	local r = free()
	if r then
		acts.ask({
			title = t("desk.rename_title"),
			go = t("desk.rename_go"),
			fields = { { label = t("desk.name_branch"), value = name } },
			answer = function(values, _, cx)
				local new = ref_name(values[1])
				if new ~= name then
					act(r, { "branch", "-m", name, new }, cx)
				end
			end,
		})
	end
end

-- Deletes a branch here, and on the server too if the user says so. One that is only there needs no more.
-- Nobody can stand on a branch that is gone, so from the one checked out git goes to `default` first.
function acts.delete(branch: any, default: string?, _cx: any)
	local r = free()
	local name = branch.name
	if not r or (name == r.branch and (not default or default == name)) then
		return
	end
	if branch.remote then
		local remote, short = string.match(name, "^([^/]+)/(.+)$")
		acts.ask({
			title = t("desk.delete_title", { name = name }),
			text = t("desk.delete_remote_text", { remote = remote, name = short }),
			go = t("desk.delete_go"),
			danger = true,
			answer = function(_, _, cx)
				act(r, { "push", remote :: string, "--delete", short :: string }, cx)
			end,
		})
		return
	end
	local remote, short = string.match(branch.upstream, "^([^/]+)/(.+)$")
	-- What would be on no branch any more.
	local range = { "refs/heads/" .. name, "--not", "--exclude=" .. name, "--branches", "--remotes", "--tags" }
	count(r.root, range, function(lost)
		acts.ask({
			title = t("desk.delete_title", { name = name }),
			text = if lost > 0 then t("desk.lost", { count = lost }) else t("desk.delete_text"),
			go = t("desk.delete_go"),
			danger = true,
			check = if remote then t("desk.delete_server") else nil,
			answer = function(_, server, cx)
				local function delete(cx: any)
					act(r, { "branch", "-D", name }, cx, {
						done = function(cx)
							if server and remote then
								tern.timer(0, function(cx)
									act(r, { "push", remote, "--delete", short :: string }, cx)
								end)
							end
						end,
					})
				end
				if name ~= r.branch then
					delete(cx)
					return
				end
				begin(r, cx)
				git(r.root, { "switch", default :: string }, function(result, cx)
					if result.status == 0 then
						delete(cx)
					else
						fail(result, cx)
						finish(r, cx)
					end
				end)
			end,
		})
	end)
end

-- Another folder with a branch of the same repository. A branch that is in some folder already can't be in
-- two, so there a new one starts from it.
function acts.worktree(branch: any, _cx: any)
	local r = free()
	if not r then
		return
	end
	local name = branch.name
	local short = if branch.remote then string.match(name, "^[^/]+/(.+)$") :: string else name
	local new = if branch.used then short .. "-2" else short
	local folder = `{projects.parent(r.root) or r.root}/{projects.base(r.root)}-{(string.gsub(new, "[^%w%-_%.]+", "-"))}`
	local fields = { { label = t("desk.folder"), value = projects.native(folder) } }
	if branch.used then
		table.insert(fields, 1, { label = t("desk.name_branch"), value = new })
	end
	acts.ask({
		title = t("desk.worktree"),
		go = t("desk.checkout_go"),
		fields = fields,
		answer = function(values, _, cx)
			local path = projects.normal(values[#values])
			local args = { "worktree", "add", "-q" }
			if branch.used then
				table.insert(args, "-b")
				table.insert(args, ref_name(values[1]))
			elseif branch.remote then
				for _, word in { "--track", "-b", short } do
					table.insert(args, word)
				end
			end
			table.insert(args, path)
			table.insert(args, name)
			act(r, args, cx, {
				done = function()
					tern.timer(0, function(cx)
						acts.made(path, cx)
					end)
				end,
			})
		end,
	})
end

-- Puts the commits of `branch`, the one checked out, on top of `name`.
local function rebase(r: Repo, name: string, branch: string)
	local own = name .. "..HEAD"
	count(r.root, { own }, function(all)
		count(r.root, { own, "--not", "--remotes" }, function(new, cx)
			git(r.root, { "rev-parse", "-q", "--verify", "@{upstream}" }, function(upstream, cx)
				local shared = new < all and upstream.status == 0
				local function go(cx: any)
					act(r, { "rebase", "-q", name }, cx, {
						back = { "rebase", "--abort" },
						done = function(cx)
							if shared then
								commit.rewritten[r.root] = { branch = branch, from = trim(upstream.stdout) }
							end
							cx:toast("success", t("desk.rebased", { name = name, branch = branch }))
						end,
					})
				end
				if not shared then
					go(cx)
					return
				end
				acts.ask({
					title = t("desk.rebase_title", { name = name, branch = branch }),
					text = t("desk.force_text"),
					go = t("desk.how_rebase"),
					danger = true,
					answer = function(_, _, cx)
						go(cx)
					end,
				})
			end)
		end)
	end)
end

-- Brings the commits of another branch into the one checked out: as a merge, as one commit, or with the
-- branch's own commits put on top of them.
function acts.merge(name: string, how: string, _cx: any)
	local r = free()
	if not r then
		return
	end
	local branch = r.branch or "HEAD"
	if how == "rebase" then
		rebase(r, name, branch)
		return
	end
	local function ended(result: Result, cx: any)
		if result.status == 0 then
			cx:toast("success", t("desk.merged", { name = name, branch = branch }))
		elseif string.find(result.stdout, "CONFLICT", 1, true) then
			-- It waits: the files are for the user or an agent to settle.
			cx:toast("warning", t("dock.conflicts"))
		else
			fail(result, cx)
		end
		finish(r, cx)
	end
	begin(r, _cx)
	if how == "squash" then
		git(r.root, { "merge", "--squash", name }, function(result, cx)
			if result.status == 0 then
				git(r.root, { "commit", "-q", "--no-edit" }, ended)
			else
				ended(result, cx)
			end
		end)
	else
		git(r.root, { "merge", "--no-edit", name }, ended)
	end
end

-- What waits for the user in a repository; a merge into one commit leaves only the files that conflict.
function acts.waiting(r: Repo): string?
	return r.operation or if r.conflicts > 0 then "merge" else nil
end

-- Leaves a merge, a rebase or the like that waits for something.
function acts.abort(_cx: any)
	local r = repo.shown
	local what = r and acts.waiting(r)
	if r and what and not commit.busy[r.root] then
		acts.ask({
			title = t("desk.abort", { name = what }),
			go = t("desk.abort", { name = what }),
			danger = true,
			answer = function(_, _, cx)
				act(r, if r.operation then { r.operation, "--abort" } else { "reset", "-q", "--merge" }, cx)
			end,
		})
	end
end

-- Pull requests ------------------------------------------------------------------------------------------

function acts.checkout_request(number: string, cx: any)
	local r = free()
	if not r then
		return
	end
	begin(r, cx)
	process.run(r.root, { "gh", "pr", "checkout", number }, 600000, function(result, cx)
		if result.status ~= 0 then
			fail(result, cx)
		end
		finish(r, cx)
	end)
end

-- The page to open a pull request on, once the server has the branch.
function acts.new_request(cx: any)
	local r = free()
	local base, web = r and repo.base(r), r and repo.web(r)
	if not r or not base or not web then
		return
	end
	local function visit(cx: any)
		cx:open(`{web}/compare/{base}...{r.branch}?expand=1`)
	end
	if r.upstream and r.ahead == 0 then
		visit(cx)
	else
		commit.push(cx, visit)
	end
end

-- Files --------------------------------------------------------------------------------------------------

local function last_stash(root: string, done: (string, any) -> ())
	git(root, { "rev-parse", "-q", "--verify", "refs/stash" }, function(result, cx)
		done(trim(result.stdout), cx)
	end)
end

-- A command for the files whose names come through stdin.
local function with_paths(words: { string }): { string }
	local args = { "--literal-pathspecs" }
	for _, word in words do
		table.insert(args, word)
	end
	table.insert(args, "--pathspec-from-file=-")
	table.insert(args, "--pathspec-file-nul")
	return args
end

-- Brings files back to the last commit; without `path`, all of them. Git keeps what they held for a while,
-- so it can be brought back.
function acts.discard(path: string?, cx: any)
	local r = free()
	if not r or not r.head then
		return
	end
	local paths: { string } = {}
	local names: { string } = {}
	local renamed: { string } = {} -- both names of each
	local files = 0
	for _, change: index.Change in repo.changes(r) do
		if not path or change.path == path then
			files += 1
			table.insert(names, change.path)
			table.insert(paths, change.path)
			if change.old_path and change.state == "renamed" then
				table.insert(paths, change.old_path)
				table.insert(renamed, change.old_path)
				table.insert(renamed, change.path)
			end
		end
	end
	local function from_stdin(list: { string }): More
		return { stdin = table.concat(list, "\0") .. "\0" }
	end
	if files == 0 then
		return
	end
	local function discard(cx: any)
		begin(r, cx)
		local function stash()
			last_stash(r.root, function(before)
				git(r.root, with_paths({ "stash", "push", "-q", "-u" }), function(result, cx)
					last_stash(r.root, function(now, cx)
						if result.status ~= 0 or now == before then
							fail(result, cx)
							finish(r, cx)
							return
						end
						git(r.root, { "stash", "drop", "-q" }, function(_, cx)
							acts.discarded[r.root] = { sha = now, count = files, head = r.head :: string }
							finish(r, cx)
						end)
					end)
				end, from_stdin(paths))
			end)
		end
		if #renamed == 0 then
			stash()
			return
		end
		-- Git doesn't find the old name of a file whose move is staged.
		git(r.root, with_paths({ "reset", "-q" }), stash, from_stdin(renamed))
	end
	if not settings.get("ask_discard") then
		discard(cx)
		return
	end
	acts.ask({
		title = t("desk.discard_title"),
		text = t("desk.discard_ask", { count = files }),
		files = names,
		note = t("desk.discard_note"),
		go = t("desk.discard_go"),
		danger = true,
		check = t("desk.discard_never"),
		answer = function(_, never, cx)
			if never then
				settings.set("ask_discard", false)
			end
			discard(cx)
		end,
	})
end

-- Brings back what was discarded last.
function acts.restore(cx: any)
	local r = free()
	local gone = r and acts.discarded[r.root]
	if not r or not gone then
		return
	end
	begin(r, cx)
	git(r.root, { "stash", "apply", "-q", "--index", gone.sha }, function(result, cx)
		if result.status == 0 then
			acts.discarded[r.root] = nil
			finish(r, cx)
			return
		end
		-- What is staged now may not go with what was staged then.
		git(r.root, { "stash", "apply", "-q", gone.sha }, function(result, cx)
			if result.status == 0 then
				acts.discarded[r.root] = nil
			else
				fail(result, cx)
			end
			finish(r, cx)
		end)
	end)
end

local function escaped(text: string): string
	return (string.gsub(string.gsub(text, "[%[%]%*%?\\]", "\\%0"), " $", "\\ "))
end

-- Adds a file, or every file of its type, to the repository's `.gitignore`.
function acts.ignore(path: string, kind: string?, cx: any)
	local r = repo.shown
	if not r then
		return
	end
	local rule = if kind then "*." .. escaped(kind) else "/" .. escaped(path)
	local file = r.root .. "/.gitignore"
	local ok, old = true, ""
	if tern.fs.exists(file) then
		ok, old = pcall(tern.fs.read, file)
	end
	local why = old
	if ok then
		local eol = if string.find(old, "\r\n", 1, true) then "\r\n" else "\n"
		if old ~= "" and string.sub(old, -1) ~= "\n" then
			old ..= eol
		end
		ok, why = pcall(tern.fs.write, file, old .. rule .. eol)
	end
	if not ok then
		cx:toast("error", t("desk.failed"), tostring(why))
	end
	repo.reread(cx)
end

return acts
