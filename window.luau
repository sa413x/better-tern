--!strict
local add = require("./lib/add")
local agents = require("./lib/agents")
local commit = require("./lib/commit")
local desk = require("./lib/desk")
local dock = require("./lib/dock")
local files = require("./lib/files")
local form = require("./lib/form")
local group = require("./lib/group")
local prefs = require("./lib/prefs")
local projects = require("./lib/projects")
local repo = require("./lib/repo")
local settings = require("./lib/settings")
local t = require("./lib/text")
local update = require("./lib/update")

-- How long a tab's directory has to settle before the tab moves by itself.
local SETTLE_MS = 1000

local changed: { [number]: boolean } = {}
local settle: any = nil

local function settle_pane(pane: number)
	changed[pane] = true
	if settle then
		settle:cancel()
	end
	settle = tern.timer(SETTLE_MS, function(cx)
		local only = changed
		changed, settle = {}, nil
		for pane in only do
			local info = cx.session:pane(pane)
			local root = info and projects.find(info.cwd)
			if root then
				projects.touch(root)
			end
		end
		if settings.get("group") then
			group.step(cx, { only = only, left = {}, failed = {}, count = 0 })
		end
	end)
end

tern.on("pane_created", function(ev, _cx)
	settle_pane(ev.pane)
end)
tern.on("cwd", function(ev, _cx)
	settle_pane(ev.pane)
end)

-- Everything with words on it, drawn again when the language or a setting changes.
local function draw()
	tern.command({
		id = "add",
		title = t("add.title") .. "…",
		icon = "folder-plus",
		keys = { "ctrl+shift+u" },
		run = add.open,
	})
	tern.command({
		id = "group",
		title = t("group.command"),
		icon = "folder",
		run = function(cx)
			group.step(cx, { only = nil, left = {}, failed = {}, count = 0 })
		end,
	})
	tern.command({
		id = "git",
		title = t("desk.command"),
		icon = "branch",
		run = desk.open,
	})
	tern.command({
		id = "commit",
		title = form.action(settings.get("push")),
		icon = "git-commit",
		available = dock.is_shown,
		run = dock.press,
	})
	tern.command({
		id = "pull",
		title = t("dock.pull"),
		icon = "download",
		available = function()
			return repo.shown ~= nil and repo.shown.upstream ~= nil
		end,
		run = commit.pull,
	})
	tern.command({
		id = "undo",
		title = t("dock.undo"),
		icon = "git-commit",
		available = function()
			return repo.shown ~= nil and not repo.shown.operation and repo.has_own_commit(repo.shown)
		end,
		run = commit.undo,
	})
	tern.command({
		id = "pull_request",
		title = t("dock.pr") .. "…",
		icon = "branch",
		available = function()
			return repo.shown ~= nil and repo.base(repo.shown) ~= nil
		end,
		run = commit.pull_request,
	})
	tern.command({
		id = "update",
		title = t("update.command", { version = update.version() or "" }),
		icon = "download",
		available = function()
			return update.version() ~= nil
		end,
		run = update.install,
	})
	tern.command({
		id = "settings",
		title = t("settings.command"),
		icon = "gear",
		run = prefs.open,
	})
	add.draw()
	dock.draw()
	prefs.draw()
end

add.settings = prefs.open
prefs.choose_place = add.choose_place
desk.choose = add.choose_repository
desk.changed = dock.draw
add.chosen = desk.add
prefs.changed = draw
update.changed = draw
dock.settings = prefs.open
commit.changed = function()
	dock.draw()
	desk.draw()
end
repo.place = desk.place
repo.changed = function()
	dock.draw()
	desk.follow()
end
add.show_plus()
draw()
tern.on("locale", function()
	draw()
	desk.draw()
end)
agents.find(prefs.draw)
tern.timer(0, files.draw)
tern.timer(0, update.report)
-- Off the start's way.
tern.timer(20000, update.watch)

tern.on("agent_finished", function(ev, cx)
	desk.agent_finished(ev.pane, cx)
end)
tern.on("window_start", repo.refresh)
-- A reload runs no `window_start` in a window that had one.
tern.timer(0, repo.refresh)
for _, event in { "focus", "cwd", "command_finished", "agent_finished" } do
	tern.on(event :: any, function(_ev, cx)
		files.draw(cx)
		repo.refresh(cx)
	end)
end

-- The tabs already open are the first projects known.
tern.timer(0, function(cx)
	for _, pane in cx.session:panes() do
		local root = projects.find(pane.cwd)
		if root then
			projects.name(root)
		end
	end
end)

-- omp titles read "<icon> <CODE>: <title>", the code up to six characters, no lowercase.
tern.chrome.tab_title(function(tab)
	if tab.name then
		return nil
	end
	local icon, code, title = string.match(tab.title, "^([^%w%s]*) ?([%u%d][^%s%l:]*): (.+)$")
	if not title or #code > 6 then
		return nil
	end
	return if icon == "" then title else `{icon} {title}`
end)
