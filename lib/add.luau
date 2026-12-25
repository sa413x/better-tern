--!strict
-- The "add a project" dialog: a new repository, a folder on disk, a Git URL or a GitHub repository,
-- opened in its own session with the coding agent picked in the dialog's foot.
local agents = require("./agents")
local process = require("./run")
local projects = require("./projects")
local run, reason = process.run, process.reason
local t = require("./text")

local DIALOG, PLUS = "add", "plus"
local WINDOWS = tern.runtime.os == "windows"

type Row = { id: string, label: string, detail: string?, icon: string, group: string?, fixed: boolean? }

local agent = "omp"
local opened = false
local level = "root"
local browsing: string? = nil -- the folder listed; nil lists the drives
local place_for: string? = nil -- the level a new place was asked from, "settings", or "desk" for a repository
local note: string? = nil
local repos: { any }? = nil
local cloning: { [string]: string } = {} -- by target folder: its name
local close: () -> ()

local function busy_label(): string?
	local names = {}
	for _, name in cloning do
		table.insert(names, name)
	end
	return if #names > 0 then t("add.cloning", { names = table.concat(names, ", ") }) else nil
end

local add = {
	settings = (nil :: any) :: (cx: any) -> (), -- opens the settings; the window's part
	chosen = (nil :: any) :: (root: string, cx: any) -> (), -- takes the repository asked for; the window's part
}

local function plus_model(): any
	return { label = busy_label() or t("add.plus"), title = t("add.title"), busy = next(cloning) ~= nil }
end

local function draw_plus()
	tern.ui.update(PLUS, plus_model())
end

local function place_row(): Row
	return {
		id = "place", label = t("add.place"), detail = projects.native(projects.place()),
		icon = "folder", fixed = true,
	}
end

local function root_rows(): { Row }
	local rows: { Row } = {
		{ id = "new", label = t("add.new"), detail = t("add.new_detail"), icon = "folder-plus", group = t("add.add") },
		{ id = "folder", label = t("add.folder"), detail = t("add.folder_detail"), icon = "folder-open", group = t("add.add") },
		{ id = "url", label = "Git URL", detail = t("add.url_detail"), icon = "link", group = t("add.add") },
		{ id = "github", label = t("add.github"), detail = t("add.github_detail"), icon = "@github", group = t("add.add") },
	}
	for _, project in projects.all() do
		if tern.fs.exists(project.root) then
			table.insert(rows, {
				id = "p:" .. project.root, label = project.name, detail = projects.native(project.root),
				icon = "folder", group = t("add.projects"),
			})
		end
	end
	return rows
end

local function browse_rows(): { Row }
	local rows: { Row } = {}
	local at = browsing
	if not at then
		for byte = string.byte("A"), string.byte("Z") do
			local drive = string.char(byte) .. ":/"
			if tern.fs.exists(drive) then
				table.insert(rows, { id = "d:" .. drive, label = projects.native(drive), icon = "database" })
			end
		end
		return rows
	end
	table.insert(rows, {
		id = "here", label = t(if place_for then "add.use_here" else "add.open_here"),
		detail = projects.native(at), icon = "check", fixed = true,
	})
	if projects.parent(at) or WINDOWS then
		table.insert(rows, { id = "up", label = "..", icon = "corner-down-right", fixed = true })
	end
	local ok, names = pcall(tern.fs.list, at)
	if not ok then
		note = t("add.unreadable")
		return rows
	end
	local prefix = if string.sub(at, -1) == "/" then at else at .. "/"
	for _, name in names do
		-- A file's path doesn't exist with a slash at its end.
		if string.sub(name, 1, 1) ~= "." and string.sub(name, 1, 1) ~= "$" and tern.fs.exists(prefix .. name .. "/") then
			table.insert(rows, { id = "d:" .. prefix .. name, label = name, icon = "folder" })
		end
	end
	return rows
end

local function github_rows(): { Row }
	local rows: { Row } = { place_row() }
	if not repos then
		table.insert(rows, { id = "", label = t("add.loading"), icon = "clock", fixed = true })
		return rows
	end
	for _, repo in repos do
		table.insert(rows, {
			id = "g:" .. repo.nameWithOwner, label = repo.nameWithOwner,
			detail = if repo.description ~= "" and type(repo.description) == "string" then repo.description else nil,
			icon = if repo.visibility == "PUBLIC" then "globe" else "lock", group = t("add.repos"),
		})
	end
	return rows
end

local function model(): any
	local offered = {}
	-- A folder for the settings or the Git tab opens in no agent.
	local opens = level ~= "browse" or (place_for ~= "settings" and place_for ~= "desk")
	for _, a in agents.all do
		if opens and agents.installed[a.id] then
			table.insert(offered, { id = a.id, icon = a.icon, title = t("add.open_in", { name = a.name }) })
		end
	end
	local m: any = {
		level = level .. (browsing or ""),
		agents = offered,
		agent = agent,
		back = level ~= "root",
		text = {
			title = t("add.title"), back = t("add.back"), settings = t("settings.title"),
			select = t("add.select"), open = t("add.open"), close = t("add.close"),
		},
	}
	-- The dialog puts what is typed in place of the %s.
	if level == "root" then
		m.placeholder, m.rows = t("add.search"), root_rows()
	elseif level == "new" then
		m.placeholder, m.rows = t("add.name"), { place_row() }
		m.action = { label = t("add.create", { name = "%s" }), icon = "folder-plus" }
	elseif level == "url" then
		m.placeholder, m.rows = t("add.url_hint"), { place_row() }
		m.action = { label = t("add.clone", { name = "%s" }), icon = "download" }
	elseif level == "github" then
		m.placeholder, m.rows = t("add.github_hint"), github_rows()
		m.action = { label = t("add.clone", { name = "%s" }), icon = "download", needs = "^[%w_.-]+/[%w_.-]+$" }
	else
		local place = place_for and place_for ~= "desk"
		m.placeholder, m.rows = t(if place then "add.place_hint" else "add.folder_hint"), browse_rows()
	end
	m.note = note
	return m
end

local function show()
	if opened then
		tern.ui.update(DIALOG, model())
	end
end

local function go(to: string)
	level, note = to, nil
	show()
end

local function fail(text: string)
	note = text
	show()
end

-- Types the agent's command once the new shell shows its prompt, or after a while in a shell that
-- doesn't report one.
local function start(pane: number, command: string, waited: number)
	tern.timer(100, function(cx)
		local info = cx.session:pane(pane)
		if not info then
			return
		elseif info.at_prompt or waited >= 8000 then
			cx:run(pane, command .. "\r")
		else
			start(pane, command, waited + 100)
		end
	end)
end

local function open_project(cx: any, root: string, with: string)
	projects.touch(root, projects.find(root) ~= root)
	local name, cwd = projects.name(root), projects.native(root)
	local session = cx.session:find_session(name)
	local pane: number? = nil
	if session then
		cx.sessions:switch(session)
		pane = cx.layout:new_tab({ cwd = cwd })
	else
		session = cx.sessions:create({ name = name, cwd = cwd }).id
		for _, tab in cx.session:tabs() do
			if tab.session == session then
				pane = tab.pane
			end
		end
	end
	if pane then
		start(pane, agents.command(with), 0)
	end
end

local function under(place: string, name: string): string
	return if string.sub(place, -1) == "/" then place .. name else `{place}/{name}`
end

local function bad_name(name: string): boolean
	return name == "" or string.match(name, '[<>:"/\\|?*%c]') ~= nil or string.match(name, "^%.+$") ~= nil
		or string.match(name, "[. ]$") ~= nil
end

local function create(name: string)
	local place, with = projects.place(), agent
	local root = under(place, name)
	if bad_name(name) then
		fail(t("add.bad_name"))
		return
	elseif tern.fs.exists(root) then
		fail(t("add.exists", { path = projects.native(root) }))
		return
	end
	local ok = pcall(tern.fs.mkdir, root)
	if not ok then
		fail(t("add.not_created", { path = projects.native(root) }))
		return
	end
	close()
	run(root, { "git", "init", "-q" }, 60000, function(result, cx)
		if result.status ~= 0 then
			cx:toast("warning", t("add.no_git"), reason(result))
		end
		open_project(cx, root, with)
	end)
end

local function clone(name: string, argv_for: (string) -> { string })
	local place, with = projects.place(), agent
	local root = under(place, name)
	if bad_name(name) then
		fail(t("add.bad_url"))
		return
	elseif cloning[root] or tern.fs.exists(root) then
		fail(t("add.exists", { path = projects.native(root) }))
		return
	end
	close()
	cloning[root] = name
	draw_plus()
	run(projects.native(place), argv_for(projects.native(root)), 3600000, function(result, cx)
		cloning[root] = nil
		draw_plus()
		if result.status == 0 then
			open_project(cx, root, with)
		else
			cx:toast("error", t("add.not_cloned", { name = name }), reason(result))
		end
	end)
end

local function clone_url(url: string)
	local name = string.match((string.gsub(string.gsub(url, "/+$", ""), "%.git$", "")), "([^/:\\]+)$") or ""
	clone(name, function(target)
		return { "git", "clone", "-q", "--", url, target }
	end)
end

local function clone_github(repo: string)
	clone(string.match(repo, "/(.+)$") or "", function(target)
		return { "gh", "repo", "clone", repo, target, "--", "-q" }
	end)
end

local function load_repos()
	local argv = { "gh", "repo", "list", "--limit", "200", "--json", "nameWithOwner,description,visibility" }
	run(tern.plugin.dir, argv, 30000, function(result)
		repos = {}
		local ok, list = pcall(tern.json.decode, result.stdout)
		if result.status == 0 and ok then
			repos = list
		elseif level == "github" then
			note = t("add.repos_failed", { reason = reason(result) })
		end
		if level == "github" then
			show()
		end
	end)
end

local function browse(from: string, for_level: string?)
	browsing, place_for = from, for_level
	go("browse")
end

-- From the folders back to where a new place was asked.
local function return_to(asked: string, cx: any)
	if asked == "settings" then
		close()
		add.settings(cx)
	elseif asked == "desk" then
		close()
	else
		go(asked)
	end
end

local function pick(id: string, cx: any)
	local kind, rest = string.match(id, "^(%a):(.+)$")
	if kind == "p" then
		close()
		open_project(cx, rest, agent)
	elseif kind == "g" then
		clone_github(rest)
	elseif kind == "d" then
		browsing = projects.normal(rest)
		local repository = tern.fs.exists(browsing .. "/.git")
		if repository and place_for == "desk" then
			close()
			add.chosen(browsing :: string, cx)
		elseif repository and not place_for then
			close()
			open_project(cx, browsing :: string, agent)
		else
			go("browse")
		end
	elseif id == "up" then
		browsing = projects.parent(browsing :: string)
		go("browse")
	elseif id == "here" then
		if place_for == "desk" then
			local root = projects.nearest(browsing :: string)
			if root then
				close()
				add.chosen(root, cx)
			else
				fail(t("desk.none_here"))
			end
		elseif place_for then
			projects.set_place(browsing :: string)
			return_to(place_for, cx)
		else
			close()
			open_project(cx, browsing :: string, agent)
		end
	elseif id == "place" then
		browse(projects.place(), level)
	elseif id == "folder" then
		browse(projects.place(), nil)
	elseif id == "github" then
		repos = nil
		go("github")
		load_repos()
	elseif id == "new" or id == "url" then
		go(id)
	end
end

local function act(text: string)
	if level == "new" then
		create(text)
	elseif level == "url" then
		clone_url(text)
	elseif level == "github" then
		clone_github(text)
	end
end

function close()
	opened = false
	tern.ui.unmount(DIALOG)
end

local function open()
	note, repos, agent = nil, nil, agents.default()
	tern.ui.mount(DIALOG, {
		ui = "add",
		slot = "overlay.modal",
		model = model(),
		event = function(ev, cx)
			if ev.ev == "pick" then
				pick(ev.value, cx)
			elseif ev.ev == "act" then
				act(ev.value)
			elseif ev.ev == "agent" then
				agent = ev.value
				show()
			elseif ev.ev == "back" then
				if level == "browse" and place_for then
					return_to(place_for, cx)
				else
					go("root")
				end
			elseif ev.ev == "settings" then
				close()
				add.settings(cx)
			elseif ev.ev == "close" then
				close()
			end
		end,
		closed = function()
			opened = false
		end,
	})
	opened = true
	agents.find(function()
		if not agents.installed[agent] then
			agent = "omp"
		end
		show()
	end)
end

function add.open(_cx: any)
	if opened then
		close()
		return
	end
	level, browsing, place_for = "root", nil, nil
	open()
end

local function choose(for_level: string)
	close()
	level, browsing, place_for = "browse", projects.place(), for_level
	open()
end

-- Asks for the folder new projects go to, then opens the settings again.
function add.choose_place()
	choose("settings")
end

-- Asks for a repository on disk.
function add.choose_repository()
	choose("desk")
end

function add.show_plus()
	tern.ui.mount(PLUS, {
		ui = "plus",
		slot = "sidebar.panel",
		model = plus_model(),
		event = function(ev, cx)
			if ev.ev == "click" then
				add.open(cx)
			end
		end,
	})
end

-- In the language and with the settings of now.
function add.draw()
	draw_plus()
	show()
end

return add
