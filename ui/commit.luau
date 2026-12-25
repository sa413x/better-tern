--!strict
local form = require("form")

type File = { path: string, folder: string, name: string, on: boolean, added: string, removed: string }

local m: any = nil
local drawn: { File } = {} -- the rows as they are shown

local function add_row(ui: any, key: string)
	ui.el(key, "list", "button")
	ui.classes(key, "row")
	ui.attr(key, "role", "checkbox")
	ui.bind(key, "click")
	ui.el(key .. ":box", key, "span")
	ui.el(key .. ":name", key, "span")
	ui.classes(key .. ":name", "name")
end

local function draw_list(ui: any)
	local list = m.list
	local rows: { File } = if list then list.rows else {}
	-- A single file needs no choice beyond closing the card.
	local shown = #rows > 1 or (list and list.all ~= "true")
	ui.classes("list", if not shown then "gone" elseif m.writing then "list locked" else "list")
	if not shown then
		return
	end
	ui.text("all:name", list.title)
	form.box(ui, "all", list.all)
	for i, row in rows do
		local key, old = "f" .. i, drawn[i]
		if not old then
			add_row(ui, key)
			ui.el(key .. ":folder", key, "span")
			ui.classes(key .. ":folder", "folder")
			ui.el(key .. ":added", key, "span")
			ui.classes(key .. ":added", "added")
			ui.el(key .. ":removed", key, "span")
			ui.classes(key .. ":removed", "removed")
		end
		if not old or old.path ~= row.path then
			ui.text(key .. ":name", row.name)
			ui.text(key .. ":folder", row.folder)
			ui.attr(key, "title", row.path)
		end
		if not old or old.added ~= row.added or old.removed ~= row.removed then
			ui.text(key .. ":added", row.added)
			ui.text(key .. ":removed", row.removed)
		end
		if not old or old.on ~= row.on then
			form.box(ui, key, tostring(row.on))
		end
	end
	for i = #rows + 1, #drawn do
		ui.remove("f" .. i)
	end
	if #rows > #drawn then
		ui.insert("rest", "list") -- after the new ones
	end
	drawn = rows
	ui.text("rest", list.more or "")
	ui.classes("rest", if list.more then "rest" else "gone")
end

local function draw(ui: any, model: any)
	m = model
	ui.text("project", m.project)
	ui.text("branch", m.branch)
	ui.text("files", m.files)
	ui.attr("close", "title", m.close)
	form.draw(ui, m)
	ui.classes("body", if m.request then "field body tall" else "field body")
	draw_list(ui)
end

return {
	mount = function(ui: any, model: any)
		ui.el("card", "", "div")
		ui.classes("card", "bt-commit")
		ui.attr("card", "role", "dialog")
		ui.el("head", "card", "div")
		ui.classes("head", "head")
		ui.el("project", "head", "span")
		ui.classes("project", "project")
		ui.el("branch", "head", "span")
		ui.classes("branch", "branch")
		ui.el("files", "head", "span")
		ui.classes("files", "files")
		ui.el("close", "head", "button")
		ui.classes("close", "close")
		ui.icon("close", "x")
		form.fields(ui, "card")
		ui.el("list", "card", "div")
		add_row(ui, "all")
		ui.el("rest", "list", "div")
		form.foot(ui, "card")
		ui.shortcut("card", "escape", "close")
		ui.bind("close", "click")
		drawn = {}
		draw(ui, model)
		if model.fresh then
			ui.layer("card", "popover", { trap = "none", focus = "subject" })
		end
	end,
	update = draw,
	event = function(ui: any, ev: any)
		if form.event(ui, ev) then
			return
		elseif ev.ev == "shortcut" then
			ui.send("card", ev.value, "")
		elseif ev.ev ~= "click" then
			return
		elseif ev.key == "all" then
			ui.send("card", if m.list.all == "true" then "untick" else "tick", "")
		elseif ev.key == "close" then
			ui.send("card", "close", "")
		else
			local row = drawn[tonumber(string.match(ev.key, "^f(%d+)$")) or 0]
			if row then
				ui.send("card", if row.on then "untick" else "tick", row.path)
			end
		end
	end,
}
