--!strict
-- The Git panel over the window, laid out as GitHub Desktop: the repository, its branch and its remote on
-- top, the changes or the commits on the left, and the lines of the file picked. While it is open the
-- repository picked in it is the one the plugin works on (`repo.shown`), whatever pane has the focus.
local acts = require("./acts")
local commit = require("./commit")
local form = require("./form")
local history = require("./history")
local index = require("./index")
local programs = require("./programs")
local projects = require("./projects")
local repo = require("./repo")
local repos = require("./repos")
local statuses = require("./statuses")
local touched = require("./touched")
local t = require("./text")
local writer = require("./writer")

local PANEL = "desk"
local PAGE = 100 -- commits read at a time
local MOST_FILES = 300 -- in a list; the rest is only counted
local MOST_RECENT = 5 -- branches
local MOST_ASKED = 10 -- files named in a question

local desk = {
	shown = false,
	choose = (nil :: any) :: () -> (), -- asks for a folder; the window's part
	changed = (nil :: any) :: () -> (), -- `shown` did; the window's part
}

-- Another branch beside the one checked out.
type Against = {
	branch: string,
	side: string, -- "behind": the commits only there; "ahead": those only here
	lists: { [string]: { history.Commit } }, -- by side
	counts: { [string]: number },
}

-- The repository picked, and what is shown of it.
type View = {
	root: string,
	mark: string, -- of what the commits were read for
	commits: { history.Commit }?, -- of the branch checked out
	own: { [string]: boolean }, -- commits only here
	count: number, -- of commits asked for
	against: Against?,
	sha: string?,
	files: history.Files?, -- of that commit
	paths: { [string]: string }, -- the file picked, by tab
	path: string?, -- the one whose lines are shown
	diff: string,
	cut: boolean,
	asked: number, -- grows with each file asked for
	branches: { history.Branch }?,
	recent: { string }, -- names of branches
	requests: { history.Request }?,
	requests_note: string?,
	look: Look?,
}

-- The branch picked in the merge dialog, and what its merge would bring once that is known.
type Look = { name: string, ahead: number?, behind: number?, conflicts: number? }

local view: View = nil :: any
local tab = "changes" -- or "history"
local by: writer.Writer = nil :: any -- writes messages here unless another is picked
local question: acts.Ask? = nil
local questions = 0
local looked_back = false -- at what the agents did before this window half started
local widths = { side = 0, list = 0 } -- of the columns, in px; 0 until the user drags their borders

-- Git's word on the repository picked, once it is there.
local function here(): repo.Repo?
	local r = repo.shown
	return if r and view and projects.same(r.root, view.root) then r else nil
end

local function draft(): commit.Draft?
	local r = here()
	if not r or not r.branch then
		return nil
	end
	local d = commit.drafts[r.root]
	return if d and d.kind == "commit" then d else commit.quiet(r, by)
end

local function ago(seconds: number): string
	return tern.i18n.ago(0, { form = "prose", now = math.floor(seconds) })
end

local function since(at: number): string
	return tern.i18n.ago(at, { form = "prose" })
end

local function repo_rows(): { any }
	local rows: { any } = {}
	local roots = repos.all()
	local names: { [string]: number } = {}
	for _, root in roots do
		local name = string.lower(projects.base(root))
		names[name] = (names[name] or 0) + 1
	end
	for _, busy in { true, false } do
		for _, root in roots do
			local s = statuses.known[root]
			local work = s ~= nil and s.files + s.ahead + s.behind > 0
			if work == busy then
				local name = projects.base(root)
				local outer = projects.find(root)
				-- What tells it from others of its name: the project it lies in, or its folder.
				local where = if outer and not projects.same(outer, root)
					then projects.base(outer)
					elseif names[string.lower(name)] > 1 then projects.base(projects.parent(root) or "")
					else ""
				table.insert(rows, {
					id = root,
					group = t(if busy then "desk.busy" else "desk.idle"),
					name = name,
					detail = where,
					words = where,
					title = projects.native(root),
					on = projects.same(root, view.root),
					files = if s and s.files > 0 then tern.i18n.number(s.files) else "",
					sync = if not s
						then ""
						else (if s.behind > 0 then "↓" .. tern.i18n.number(s.behind) else "")
							.. (if s.ahead > 0 then "↑" .. tern.i18n.number(s.ahead) else ""),
				})
			end
		end
	end
	return rows
end

-- The button for what the remote and the repository have to tell each other.
local function sync(r: repo.Repo?): any
	local running = commit.busy[view.root]
	if running then
		return { kind = "fetch", label = t(running.key, running.args), hint = "", count = "", busy = true, off = true }
	elseif not r then
		return { kind = "fetch", label = t("desk.fetch"), hint = "", count = "", busy = false, off = true }
	end
	local age = repo.age(r.root)
	local kind, label, count = "fetch", t("desk.fetch"), ""
	if not repo.has_remote(r) then
		label = t("desk.no_remote")
	elseif r.branch and not r.upstream then
		kind, label = "push", t("desk.publish")
	elseif commit.is_rewritten(r) then
		kind, label, count = "push", t("desk.force_push"), tern.i18n.number(r.ahead) .. " ↑"
	elseif r.behind > 0 then
		kind, label, count = "pull", t("dock.pull"), tern.i18n.number(r.behind) .. " ↓"
	elseif r.ahead > 0 then
		kind, label, count = "push", t("dock.push"), tern.i18n.number(r.ahead) .. " ↑"
	end
	return {
		kind = kind, label = label, count = count, busy = false, off = not repo.has_remote(r),
		hint = if age then t("desk.fetched", { when = ago(age) }) else r.upstream or "",
	}
end

-- The commits in the list: the branch's, or those it is apart from another one by.
local function listed(): { history.Commit }?
	local against = view.against
	if against then
		return against.lists[against.side]
	end
	return view.commits
end

local function commit_rows(): { any }
	local rows: { any } = {}
	local own_run = 0 -- how many of the newest are only here
	for i, c in view.commits or {} do
		if not view.own[c.sha] then
			break
		end
		own_run = i
	end
	for i, c in listed() or {} do
		table.insert(rows, {
			id = c.sha,
			subject = c.subject,
			by = `{c.author} • {since(c.at)}`,
			on = c.sha == view.sha,
			own = view.own[c.sha] == true,
			tags = table.concat(c.tags, "\n"),
			reset = not view.against and i > 1 and i <= own_run + 1,
			move = not view.against and own_run > 1 and i <= own_run,
			here = not view.against or view.against.side == "ahead",
		})
	end
	return rows
end

local function against_model(): any
	local against = view.against
	if not against then
		return nil
	end
	return {
		branch = against.branch,
		side = against.side,
		behind = t("desk.behind", { count = against.counts.behind or 0 }),
		ahead = t("desk.ahead", { count = against.counts.ahead or 0 }),
		merge = (against.counts.behind or 0) > 0,
	}
end

local function commit_model(): any
	for _, c in listed() or {} do
		if c.sha == view.sha then
			local rows: { any } = {}
			local files = view.files
			for _, file in if files then files.list else {} do
				local row = form.file(file)
				row.state, row.runs = file.state, programs.runs(file.path)
				table.insert(rows, row)
			end
			return {
				subject = c.subject, body = c.body, by = c.author, when = since(c.at), id = c.sha,
				sha = string.sub(c.sha, 1, 8),
				added = if files then "+" .. tern.i18n.number(files.added) else "",
				removed = if files then "−" .. tern.i18n.number(files.removed) else "",
				count = if files then t("dock.files", { count = tern.i18n.number(files.count) }) else "",
				rows = rows,
				more = if files and files.count > #rows then `… +{tern.i18n.number(files.count - #rows)}` else "",
			}
		end
	end
	return nil
end

-- What can be taken back: the files discarded last, else the last commit.
local function last_model(r: repo.Repo): any
	local gone = acts.discarded[r.root]
	local last = view.commits and view.commits[1]
	if r.operation then
		return nil
	elseif gone and gone.head == r.head then
		return { event = "restore", subject = t("desk.discarded", { count = gone.count }), when = "" }
	elseif last and repo.has_own_commit(r) then
		return { event = "undo", subject = last.subject, when = t("desk.last", { when = since(last.at) }) }
	end
	return nil
end

local function changes_model(r: repo.Repo?): any
	local d = draft()
	if not r then
		return nil
	end
	local list = if d and commit.can_pick(d) then form.files(d, MOST_FILES) else nil
	if not list then
		-- No choice in the middle of a merge or away from a branch.
		list = { rows = {}, title = "", all = "", count = tern.i18n.number(r.files) }
		for i, change: index.Change in repo.changes(r) do
			if i <= MOST_FILES then
				local row = form.file(change)
				row.state = change.state
				table.insert(list.rows, row)
			end
		end
	end
	local waiting = acts.waiting(r)
	for _, row in list.rows do
		row.runs = programs.runs(row.path)
	end
	return {
		list = list,
		form = if d then form.model(d) else nil,
		round = commit.rounds[r.root] or 0,
		note = if r.conflicts > 0
			then t("dock.conflict_files", { count = r.conflicts })
			elseif not r.branch then t("dock.detached")
			else nil,
		abort = if waiting then t("desk.abort", { name = waiting }) else nil,
		can_discard = r.head ~= nil and not waiting,
		last = last_model(r),
	}
end

-- The branch the others start from: what the server says, else the usual name.
local function default_branch(r: repo.Repo): string?
	local default = repo.default(r)
	for _, b in view.branches or {} do
		if not default and (b.name == "main" or b.name == "master") then
			default = b.name
		end
	end
	return default
end

local function branch_rows(r: repo.Repo?): { any }?
	local branches = view.branches
	if not branches or not r then
		return nil
	end
	local default = default_branch(r)
	local groups: { [string]: { any } } = { default = {}, recent = {}, other = {} }
	for _, b in branches do
		local place = table.find(view.recent, b.name)
		local is_default = b.name == default or (b.remote and string.match(b.name, "^[^/]+/(.+)$") == default)
		local group = if is_default
			then "default"
			elseif b.current or (place and not b.remote) then "recent"
			else "other"
		table.insert(groups[group], {
			id = b.name, name = b.name, detail = since(b.at), on = b.current, remote = b.remote,
			keep = is_default or (b.current and not default), -- there is no other one to go to
			place = if b.current then 0 else place or 0,
			group = t("desk.group_" .. group),
		})
	end
	table.sort(groups.recent, function(a, b)
		return a.place < b.place
	end)
	while #groups.recent > MOST_RECENT do
		local row = table.remove(groups.recent)
		row.group = t("desk.group_other")
		table.insert(groups.other, 1, row)
	end
	local rows: { any } = {}
	for _, name in { "default", "recent", "other" } do
		for _, row in groups[name] do
			table.insert(rows, row)
		end
	end
	return rows
end

-- What the merge dialog says of the branch picked, for each way to bring it in.
local function look_model(r: repo.Repo?): any
	local look = view.look
	if not look or not r then
		return nil
	end
	local args = { name = look.name, branch = r.branch or "HEAD", count = look.behind or 0 }
	local merge, rebase = { tone = "wait", text = t("desk.merge_check") }, { tone = "wait", text = t("desk.merge_check") }
	if look.behind == 0 then
		merge = { tone = "good", text = t("desk.merge_same", args) }
		rebase = { tone = "good", text = t("desk.rebase_same", args) }
	elseif look.conflicts then
		merge = if look.conflicts > 0
			then { tone = "warn", text = t("desk.merge_conflicts", { name = args.name, branch = args.branch, count = look.conflicts }) }
			else { tone = "good", text = t("desk.merge_clean", args) }
		rebase = {
			tone = "good", text = t("desk.rebase_clean", { name = args.name, branch = args.branch, count = look.ahead }),
		}
	end
	return {
		name = look.name,
		ready = look.conflicts ~= nil and look.behind ~= 0,
		status = { merge = merge, squash = merge, rebase = rebase },
		ways = {
			{ id = "merge", label = t("desk.how_merge"), hint = t("desk.how_merge_hint", args) },
			{ id = "squash", label = t("desk.how_squash"), hint = t("desk.how_squash_hint", args) },
			{ id = "rebase", label = t("desk.how_rebase"), hint = t("desk.how_rebase_hint", args) },
		},
	}
end

local function request_rows(r: repo.Repo?): { any }
	local rows: { any } = {}
	for _, request in view.requests or {} do
		table.insert(rows, {
			id = tostring(request.number),
			name = request.title,
			detail = t("desk.opened", { number = tostring(request.number), when = since(request.at), name = request.author }),
			url = request.url,
			draft = request.draft,
			on = r ~= nil and r.branch == request.branch,
			group = "",
		})
	end
	return rows
end

local function words(): any
	local branch = if repo.shown then repo.shown.branch or "HEAD" else ""
	local all: any = {
		reset = t("desk.reset", { branch = branch }), close = t("add.close"), search = t("add.search"), undo_hint = t("dock.undo"), push = t("dock.commit_push"),
		plain = t("dock.commit_only"), new_request = t("dock.pr"), reveal = t("desk.reveal_" .. programs.manager),
		edit = t("desk.open_in", { name = "Visual Studio Code" }), ignore_type = t("desk.ignore_type", { name = "%s" }),
		tag_push = t("desk.tag_push", { name = "%s" }), tag_delete = t("desk.tag_delete", { name = "%s" }),
		merge_from = t("desk.merge_title", { name = "%s", branch = branch }),
		merge_pick = t("desk.merge_pick", { branch = branch }), merge_into = t("desk.merge_into", { branch = branch }),
		how_merge = t("desk.how_merge"),
	}
	for _, name in {
		"title", "repository", "branch", "changes", "history", "add", "remove", "clean", "no_commits", "empty", "own",
		"undo", "checkout", "reorder", "revert", "branch_at", "tag", "cherry", "copy", "copy_tag", "web",
		"branches", "requests", "filter", "new_branch", "rename", "copy_name", "worktree", "delete", "cancel", "apply",
		"move_up", "move_down", "discard", "discard_all", "ignore", "copy_path", "copy_relative", "open_default",
		"compare",
	} do
		all[name] = t("desk." .. name)
	end
	return all
end

-- The first of the files a question is about, a line each.
local function listing(files: { string }): string
	local more = #files - MOST_ASKED
	return table.concat(files, "\n", 1, math.min(#files, MOST_ASKED))
		.. (if more > 0 then `\n… +{tern.i18n.number(more)}` else "")
end

local function model(): any
	if not view then
		return { words = words(), repos = {}, empty = true, nativeLeaves = { diff = { kind = "diff", text = "" } } }
	end
	local r = here()
	local past = tab == "history"
	local shown = listed()
	return {
		words = words(),
		root = view.root,
		name = projects.base(view.root),
		branch = if r then r.branch or t("dock.detached") else "",
		sync = sync(r),
		locked = not r or acts.waiting(r) ~= nil or commit.busy[view.root] ~= nil,
		web = r ~= nil and repo.web(r) ~= nil,
		code = programs.code() ~= nil,
		tab = tab,
		ready = r ~= nil,
		files = if r and r.files > 0 then tern.i18n.number(r.files) else "",
		changes = changes_model(r),
		commits = if past then commit_rows() else nil,
		against = if past then against_model() else nil,
		read = shown ~= nil,
		more = shown ~= nil and #shown == view.count,
		commit = if past then commit_model() else nil,
		picked = view.paths[tab],
		path = view.path,
		note = if view.path and view.diff == "" then t("desk.no_lines") elseif view.cut then t("desk.cut") else nil,
		repos = repo_rows(),
		branches = branch_rows(r),
		requests = request_rows(r),
		requests_note = view.requests_note,
		can_merge = r ~= nil and r.branch ~= nil and not acts.waiting(r),
		look = look_model(r),
		can_request = r ~= nil and repo.base(r) ~= nil,
		ask = if question
			then {
				id = questions, title = question.title, text = question.text or "", go = question.go,
				danger = question.danger == true, fields = question.fields or {}, check = question.check,
				files = listing(question.files or {}), note = question.note or "",
				options = question.options or {}, options_label = question.options_label or "",
			}
			else nil,
		nativeLeaves = { diff = { kind = "diff", text = view.diff } },
	}
end

function desk.draw()
	if desk.shown then
		tern.ui.update(PANEL, model())
	end
end

local function show_file(path: string?)
	local at = view
	at.asked += 1
	local asked = at.asked
	if path then
		at.paths[tab] = path
	end
	local function got(text: string, cut: boolean)
		if view == at and at.asked == asked and (at.path ~= path or at.diff ~= text) then
			at.path, at.diff, at.cut = path, text, cut
			desk.draw()
		end
	end
	local r = here()
	if tab == "history" then
		for _, file in if at.files then at.files.list else {} do
			if file.path == path then
				history.commit_diff(at.root, at.sha :: string, file, got)
				return
			end
		end
	elseif r then
		for _, change in repo.changes(r) do
			if change.path == path then
				history.diff(at.root, change, r.head ~= nil, got)
				return
			end
		end
	end
	path = nil
	got("", false)
end

-- The file picked before, or the first one when that is gone.
local function show_picked()
	local r = here()
	local files: { any } = if tab == "history" then (if view.files then view.files.list else {}) elseif r then repo.changes(r) else {}
	for _, file in files do
		if file.path == view.paths[tab] then
			show_file(file.path)
			return
		end
	end
	show_file(if files[1] then files[1].path else nil)
end

local function show_commit(sha: string?)
	local at = view
	at.sha, at.files = sha, nil
	if not sha then
		show_file(nil)
		return
	end
	history.files(at.root, sha, MOST_FILES, function(files)
		if view == at and at.sha == sha then
			at.files = files
			if tab == "history" then
				show_picked()
			end
			desk.draw()
		end
	end)
	desk.draw()
end

-- The commit picked before, or the first one when the list has it no more.
local function show_listed()
	local commits = listed() or {}
	for _, c in commits do
		if c.sha == view.sha then
			desk.draw()
			return
		end
	end
	show_commit(if commits[1] then commits[1].sha else nil)
	desk.draw()
end

local function read_against()
	local at, against = view, view.against
	if not against then
		return
	end
	history.apart(at.root, against.branch, function(ahead, behind)
		against.counts = { ahead = ahead, behind = behind }
		desk.draw()
	end)
	for side, range in { behind = "HEAD.." .. against.branch, ahead = against.branch .. "..HEAD" } do
		history.log(at.root, at.count, range, function(commits)
			against.lists[side] = commits
			if view == at and at.against == against and against.side == side then
				show_listed()
			end
		end)
	end
end

local function read_commits()
	local at = view
	history.log(at.root, at.count, "HEAD", function(commits)
		at.commits = commits
		if view == at and not at.against then
			show_listed()
		end
	end)
	history.own(at.root, function(own)
		at.own = own
		desk.draw()
	end)
	read_against()
end

local function read_branches(after: (() -> ())?)
	local at = view
	history.recent(at.root, function(recent)
		at.recent = recent
		history.branches(at.root, function(branches)
			at.branches = branches
			if after and view == at then
				after()
			end
			desk.draw()
		end)
	end)
end

-- Finds out what a merge of the branch would bring.
local function look_at(name: string)
	local at = view
	local look: Look = { name = name, ahead = nil, behind = nil, conflicts = nil }
	at.look = look
	desk.draw()
	history.apart(at.root, name, function(ahead, behind)
		look.ahead, look.behind = ahead, behind
		history.conflicts(at.root, name, function(conflicts)
			look.conflicts = conflicts
			if at.look == look then
				desk.draw()
			end
		end)
	end)
end

-- Git was asked about the repository picked.
function desk.follow()
	local r = here()
	if not desk.shown or not r then
		return
	end
	for _, root in repos.all() do
		if projects.same(root, r.root) then
			statuses.known[root] = { branch = r.branch or "", files = r.files, ahead = r.ahead, behind = r.behind }
		end
	end
	local mark = `{r.head} {r.branch} {r.ahead} {r.upstream}`
	if mark ~= view.mark then
		view.mark, view.requests, view.requests_note = mark, nil, nil
		read_commits()
		if view.branches then
			read_branches()
		end
		if view.look then
			look_at(view.look.name)
		end
	end
	if tab == "changes" then
		show_picked()
	end
	desk.draw()
end

-- Goes through the agents of the window one by one, as each chat takes a moment to read.
local function look_back(cx: any)
	looked_back = true
	local agents = cx.agents:list()
	local function step(cx: any)
		local agent = table.remove(agents)
		if agent then
			touched.read(cx, agent.pane, 40)
			tern.timer(0, step)
		else
			statuses.read(repos.all())
		end
	end
	tern.timer(0, step)
end

function desk.agent_finished(pane: number, cx: any)
	local roots = touched.read(cx, pane, 12)
	if desk.shown and #roots > 0 then
		statuses.read(roots)
	end
end

local function pick(root: string, cx: any)
	question = nil
	view = {
		root = root, mark = "", commits = nil, own = {}, count = PAGE, against = nil, sha = nil, files = nil, paths = {},
		path = nil, diff = "", cut = false, asked = 0, branches = nil, recent = {}, requests = nil, requests_note = nil,
		look = nil,
	}
	local d = commit.drafts[root]
	if d and d.kind == "commit" then
		d.quiet = true
	end
	desk.draw()
	repo.refresh(cx)
end

local function close(cx: any)
	desk.shown, question = false, nil
	-- What was typed waits for the next time.
	for root, d in commit.drafts do
		if d.quiet and commit.is_blank(d) and not d.writing then
			commit.drafts[root] = nil
		end
	end
	desk.changed()
	repo.refresh(cx)
end

-- The draft, now that something is put into it.
local function touch(): commit.Draft?
	local d = draft()
	if d then
		commit.drafts[d.repo.root] = d
	end
	return d
end

local function draw_widths()
	local rules = ""
	for name, width in widths do
		if width > 0 then
			rules ..= `--bt-{name}: {width}px;`
		end
	end
	tern.css("desk", if rules ~= "" then `:root \{ {rules} }` else "")
end

local function full(path: string): string
	return view.root .. "/" .. path
end

local function branch_of(name: string): history.Branch?
	for _, b in view.branches or {} do
		if b.name == name then
			return b
		end
	end
	return nil
end

-- The branch the others start from, here or else on the server.
local function default_row(): history.Branch?
	local r = here()
	local name = r and default_branch(r)
	for _, b in view.branches or {} do
		if name and (b.name == name or (b.remote and string.match(b.name, "^[^/]+/(.+)$") == name)) then
			return b
		end
	end
	return nil
end

-- What the user does in the panel, by name. Those that need a repository come after `view` is there.
local on: { [string]: (value: string, cx: any) -> () } = {
	tab = function(value)
		tab = value
		if value == "history" and view.sha == nil then
			show_listed()
		end
		show_picked()
		desk.draw()
	end,
	file = function(value)
		show_file(value)
		desk.draw()
	end,
	commit = show_commit,
	more = function()
		view.count += PAGE
		read_commits()
	end,
	copy = function(value, cx)
		cx:copy(value)
	end,
	sync = function(value, cx)
		if value == "push" then
			commit.push(cx)
		elseif value == "pull" then
			commit.pull(cx)
		else
			commit.fetch(cx)
		end
	end,
	undo = function(_, cx)
		commit.undo(cx)
	end,

	-- A commit.
	reset = acts.reset,
	checkout = acts.checkout,
	revert = acts.revert,
	branch_at = function(sha, cx)
		acts.new_branch("", sha, nil, cx)
	end,
	tag = acts.tag,
	tag_push = acts.push_tag,
	tag_delete = acts.delete_tag,
	cherry = function(value, cx)
		local sha, name = string.match(value, "^(%x+)\t(.+)$")
		local branch = name and branch_of(name)
		if branch then
			acts.cherry_pick(sha :: string, branch.name, branch.remote, cx)
		end
	end,
	reorder = function(value, cx)
		local from, to = string.match(value, "^(%d+) (%d+)$")
		local shas: { string } = {}
		for i, c in view.commits or {} do
			shas[i] = c.sha
		end
		acts.reorder(shas, tonumber(from) :: number, tonumber(to) :: number, cx)
	end,
	web = function(sha, cx)
		local r = here()
		local page = r and repo.web(r)
		if page then
			cx:open(`{page}/commit/{sha}`)
		end
	end,

	-- Branches and pull requests.
	branches = function()
		read_branches()
	end,
	switch = function(name, cx)
		local branch = branch_of(name)
		if branch then
			acts.switch(name, branch.remote, cx)
		end
	end,
	new_branch = function(name, cx)
		acts.new_branch(name, nil, default_row(), cx)
	end,
	rename = acts.rename,
	delete = function(name, cx)
		local r = here()
		if r then
			acts.delete(branch_of(name), default_branch(r), cx)
		end
	end,
	worktree = function(name, cx)
		acts.worktree(branch_of(name), cx)
	end,
	-- Opens the merge dialog on a branch, or on the one the others start from.
	merging = function(name)
		view.look = nil
		read_branches(function()
			local first = if name ~= "" then branch_of(name) else default_row()
			if first and not first.current then
				look_at(first.name)
			end
		end)
	end,
	look = look_at,
	merge = function(value, cx)
		local how, name = string.match(value, "^(%a+)\t(.+)$")
		view.look = nil
		acts.merge(name :: string, how :: string, cx)
	end,
	abort = function(_, cx)
		acts.abort(cx)
	end,
	compare = function(name)
		tab, view.sha = "history", nil
		view.against = if name ~= "" then { branch = name, side = "behind", lists = {}, counts = {} } else nil
		if view.against then
			read_against()
		else
			show_listed()
		end
		desk.draw()
	end,
	side = function(value)
		if view.against then
			view.against.side, view.sha = value, nil
			show_listed()
		end
	end,
	requests = function()
		local at = view
		if at.requests then
			return
		end
		at.requests_note = t("desk.working")
		desk.draw()
		history.requests(at.root, function(requests, why)
			at.requests = requests
			at.requests_note = why or if requests and #requests == 0 then t("desk.no_requests") else nil
			desk.draw()
		end)
	end,
	request = acts.checkout_request,
	new_request = function(_, cx)
		acts.new_request(cx)
	end,
	visit = function(url, cx)
		cx:open(url)
	end,

	-- A file.
	discard = function(path, cx)
		acts.discard(if path ~= "" then path else nil, cx)
	end,
	restore = function(_, cx)
		acts.restore(cx)
	end,
	ignore = function(path, cx)
		acts.ignore(path, nil, cx)
	end,
	ignore_type = function(kind, cx)
		acts.ignore("", kind, cx)
	end,
	copy_path = function(path, cx)
		cx:copy(projects.native(full(path)))
	end,
	copy_relative = function(path, cx)
		cx:copy(projects.native(path))
	end,
	reveal = function(path, cx)
		programs.reveal(full(path), cx)
	end,
	edit = function(path, cx)
		programs.edit(full(path), cx)
	end,
	open_default = function(path, cx)
		programs.open(full(path), cx)
	end,
}

-- What is put into the message, on the draft there is then.
local on_draft: { [string]: (d: commit.Draft, value: string, cx: any) -> () } = {
	subject = function(d, value)
		d.subject = value
	end,
	body = function(d, value)
		d.body = value
	end,
	tick = function(d, value)
		commit.tick(d.repo.root, if value ~= "" then value else nil, true)
	end,
	untick = function(d, value)
		commit.tick(d.repo.root, if value ~= "" then value else nil, false)
	end,
	rewrite = function(d, value)
		commit.rewrite(d.repo.root, writer.named(value))
	end,
	stop = function(d)
		commit.stop(d.repo.root)
	end,
	submit = function(d, _, cx)
		commit.submit(d.repo.root, cx)
	end,
	land = function(d, value, cx)
		d.push = value == "push"
		commit.submit(d.repo.root, cx)
	end,
}

local function event(ev: any, cx: any)
	local what, value = ev.ev, ev.value
	if what == "close" then
		tern.ui.unmount(PANEL)
		close(cx)
	elseif what == "add" then
		desk.choose()
	elseif what == "repo" then
		pick(value, cx)
	elseif what == "forget" then
		repos.remove(value)
		desk.draw()
	elseif what == "width" or what == "width_done" then
		local name, width = string.match(value, "^(%a+) (%d+)$")
		widths[name] = tonumber(width)
		draw_widths()
		if what == "width_done" then
			tern.kv.set("desk_widths", widths)
		end
	elseif what == "answer" then
		local asked = question
		question = nil
		desk.draw()
		if asked and value ~= "" then
			local values = string.split(value, "\n")
			local checked = table.remove(values, 1) == "true"
			local picked = table.remove(values, 1) :: string
			asked.answer(values, checked, cx, picked)
		end
	elseif view and on[what] then
		on[what](value, cx)
	elseif view and on_draft[what] then
		local d = touch()
		if d then
			on_draft[what](d, value, cx)
		end
	end
end

function desk.open(cx: any)
	by = writer.of(cx)
	local root = if repo.shown then projects.nearest(repo.shown.root) else nil
	if root then
		repos.touch(root)
	end
	root = root or (if view then view.root else nil) or repos.all()[1]
	desk.shown = true
	desk.changed()
	widths = tern.kv.get("desk_widths") or widths
	draw_widths()
	tern.ui.mount(PANEL, {
		ui = "desk",
		slot = "overlay.modal",
		model = model(),
		event = event,
		closed = function(_reason, _error, cx)
			close(cx)
		end,
	})
	if root then
		pick(root, cx)
	end
	statuses.read(repos.all())
	if not looked_back then
		look_back(cx)
	end
end

function desk.add(root: string, cx: any)
	repos.add(root)
	statuses.read({ root })
	pick(root, cx)
end

-- The directory to work in, given the focused pane.
function desk.place(info: any): string
	return if desk.shown and view then view.root elseif info then info.cwd else ""
end

statuses.changed = desk.draw
statuses.watched = function()
	return if desk.shown then repos.all() else nil
end
acts.made = desk.add
acts.changed = function(root)
	if view and projects.same(root, view.root) then
		view.mark = ""
	end
end
acts.ask = function(ask)
	if desk.shown then
		question = ask
		questions += 1
		desk.draw()
	end
end

return desk
