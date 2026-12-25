--!strict
-- The settings dialog.
local agents = require("./agents")
local files = require("./files")
local languages = require("./languages")
local projects = require("./projects")
local settings = require("./settings")
local writer = require("./writer")
local t = require("./text")

local DIALOG = "settings"

-- `on` makes a row a switch, `options` a menu; one with neither asks outside the dialog.
type Option = { id: string, label: string }
type Row = {
	id: string, label: string, hint: string?,
	on: boolean?, value: string?, options: { Option }?, icon: string?,
}

local opened = false

local prefs = {
	-- The window's part: what follows a change, and the choice of a folder.
	changed = (nil :: any) :: () -> (),
	choose_place = (nil :: any) :: () -> (),
}

local function switch(id: string): Row
	return { id = id, label = t("settings." .. id), hint = t(`settings.{id}_hint`), on = settings.get(id) }
end

local function choice(id: string, options: { Option }): Row
	return {
		id = id, label = t("settings." .. id), hint = t(`settings.{id}_hint`),
		value = settings.get(id), options = options, icon = "chev",
	}
end

-- What the message language can be, that of Tern before the others.
local function spoken(): { any }
	local chosen, own = settings.get("language"), tern.i18n.fallback_chain()
	local items = { { id = "log", label = t("settings.language_log"), current = chosen == "log" } }
	for _, language in languages do
		local at = if table.find(own, language.tag) == 1 then 2 else #items + 1
		table.insert(items, at, {
			id = language.tag, label = language.name, detail = language.english, current = chosen == language.tag,
		} :: any)
	end
	return items
end

local function language_row(): Row
	local value = ""
	for _, item in spoken() do
		value = if item.current then item.label else value
	end
	return {
		id = "language", label = t("settings.language"), hint = t("settings.language_hint"),
		value = value, icon = "chev",
	}
end

local function model(): any
	-- An agent chosen and since removed stays in its menu.
	local openers: { Option } = {}
	for _, a in agents.all do
		if agents.installed[a.id] or a.id == settings.get("agent") then
			table.insert(openers, { id = a.id, label = a.name })
		end
	end
	local writers: { Option } = writer.options(settings.get("writer"))
	table.insert(writers, 1, { id = "tab", label = t("settings.writer_tab") })

	local opening: { Row } = {
		{ id = "place", label = t("settings.place"), value = projects.native(projects.place()), icon = "folder" },
		choice("agent", openers),
	}
	if agents.installed.agy then
		table.insert(opening, switch("agy_free"))
	end
	table.insert(opening, switch("group"))
	local pane: { Row } = {
		{ id = "files_right", label = t("settings.files_right"), on = settings.get("files_right") },
	}
	return {
		title = "Better Tern",
		close = t("add.close"),
		sections = {
			{ id = "projects", title = t("add.projects"), rows = opening },
			{
				id = "commits",
				title = t("settings.commits"),
				rows = {
					choice("writer", writers),
					language_row(),
					{
						-- A name and its own notation, the same in every language.
						id = "conventional", label = "Conventional Commits", hint = "feat: …, fix: …, docs: …",
						on = settings.get("conventional"),
					},
					switch("details"),
					switch("preview"),
					switch("push"),
					{ id = "ask_discard", label = t("settings.ask_discard"), on = settings.get("ask_discard") },
				},
			},
			{ id = "files", title = t("settings.files"), rows = pane },
			{ id = "news", title = t("settings.news"), rows = { switch("updates") } },
		},
	}
end

local function close()
	opened = false
	tern.ui.unmount(DIALOG)
end

function prefs.draw()
	if opened then
		tern.ui.update(DIALOG, model())
	end
end

-- Tern's menus don't scroll, so the languages go to its picker.
local function ask_language(cx: any)
	cx:pick({ items = spoken(), placeholder = t("settings.language"), icon = "globe" }):next(function(item, _err, cx)
		if item then
			settings.set("language", item.id)
		end
		prefs.open(cx)
	end)
end

function prefs.open(cx: any)
	if opened then
		close()
		return
	end
	tern.ui.mount(DIALOG, {
		ui = "settings",
		slot = "overlay.modal",
		model = model(),
		event = function(ev, cx)
			if ev.ev == "choose" then
				settings.set(ev.key, ev.value)
				prefs.changed()
			elseif ev.ev == "switch" then
				settings.set(ev.key, ev.value == "true")
				files.draw(cx)
				prefs.changed()
			elseif ev.ev == "ask" then
				close()
				if ev.key == "language" then
					ask_language(cx)
				else
					prefs.choose_place()
				end
			elseif ev.ev == "close" then
				close()
			end
		end,
		closed = function()
			opened = false
		end,
	})
	opened = true
	agents.find(prefs.draw)
end

return prefs
