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

-- The widths Tern allows, and the one it has.
local function width_row(): Row
	local widths, options = { files.width }, {} :: { Option }
	for width = 200, 560, 40 do
		if width ~= files.width then
			table.insert(widths, width)
		end
	end
	table.sort(widths)
	for _, width in widths do
		table.insert(options, { id = tostring(width), label = `{width} px` })
	end
	return {
		id = "files_width", label = t("settings.files_width"),
		value = tostring(files.width), options = options, icon = "chev",
	}
end

local function model(): any
	-- An agent chosen and since removed stays in its menu.
	local function has(id: string, chosen: string): boolean
		return agents.installed[id] or id == chosen
	end
	local openers: { Option } = {}
	for _, a in agents.all do
		if has(a.id, settings.get("agent")) then
			table.insert(openers, { id = a.id, label = a.name })
		end
	end
	local writers: { Option } = { { id = "tab", label = t("settings.writer_tab") } }
	for _, w in writer.all do
		if has(w.id, settings.get("writer")) then
			table.insert(writers, { id = w.id, label = w.name })
		end
	end

	local opening: { Row } = {
		{ id = "place", label = t("settings.place"), value = projects.native(projects.place()), icon = "folder" },
		choice("agent", openers),
	}
	if agents.installed.agy then
		table.insert(opening, switch("agy_free"))
	end
	table.insert(opening, switch("group"))
	local pane = { switch("files_right") }
	if settings.get("files_right") then
		table.insert(pane, width_row())
	end
	return {
		title = "Better Tern",
		close = t("add.close"),
		sections = {
			{ id = "projects", title = t("add.projects"), rows = opening },
			{
				id = "commits",
				title = t("settings.commits"),
				rows = { choice("writer", writers), language_row(), switch("preview"), switch("push") },
			},
			{ id = "files", title = t("settings.files"), rows = pane },
		},
	}
end

local function close()
	if opened then
		opened = false
		tern.ui.unmount(DIALOG)
	end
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
	opened = true
	files.draw(cx)
	tern.ui.mount(DIALOG, {
		ui = "settings",
		slot = "overlay.modal",
		model = model(),
		event = function(ev, cx)
			if ev.ev == "choose" then
				if ev.key == "files_width" then
					files.resize(cx, tonumber(ev.value) :: number)
				else
					settings.set(ev.key, ev.value)
				end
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
	agents.find(prefs.draw)
end

return prefs
