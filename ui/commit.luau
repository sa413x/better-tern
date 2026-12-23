--!strict
local function line(size: number, path: string): string
	return `<svg viewBox="0 0 {size} {size}" fill="none" stroke="currentColor" stroke-width="1.5" stroke-linecap="round" stroke-linejoin="round"><path d="{path}"/></svg>`
end
local TICK = line(12, "M2.8 6.4 5 8.6l4.2-5")
local DASH = line(12, "M3 6h6")
local AGAIN = line(16, "M13 8a5 5 0 1 1-1.6-3.7M13 2.6v2.9h-2.9")
local MORE = line(16, "M5 6.5 8 9.5 11 6.5")

type File = { path: string, folder: string, name: string, on: boolean, added: string, removed: string }

local m: any = nil
local text = { subject = "", body = "" }
local drawn: { File } = {} -- the rows as they are shown

local function draw_buttons(ui: any)
	local blank = not string.find(text.subject .. text.body, "%S")
	ui.text("go", if blank then m.write else m.go)
	ui.classes("go", if m.writing then "go gone" elseif m.empty then "go off" else "go")
	ui.attr("go", "aria-disabled", tostring(m.empty))
	ui.classes("status", if m.writing then "status" else "status gone")
	ui.classes("by", if m.writing or #m.writers < 2 then "gone" else "quiet")
	-- A text of the user's own is not the agent's to replace.
	ui.classes("again", if m.writing or m.filled == 0 or blank then "gone" else "quiet")
end

local function draw_box(ui: any, key: string, state: string)
	ui.attr(key, "aria-checked", state)
	ui.classes(key .. ":box", if state == "false" then "box" else "box on")
	ui.svg(key .. ":box", if state == "mixed" then DASH else TICK)
end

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
	draw_box(ui, "all", list.all)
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
			draw_box(ui, key, tostring(row.on))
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

local function fill(ui: any)
	for key, field in text do
		ui.field(key, m[key])
		text[key] = m[key]
	end
end

local function draw(ui: any, model: any)
	local new = m == nil or model.filled ~= m.filled
	m = model
	ui.text("project", m.project)
	ui.text("branch", m.branch)
	ui.text("files", m.files)
	ui.classes("body", if m.request then "field body tall" else "field body")
	ui.attr("close", "title", m.close)
	ui.attr("subject", "placeholder", m.placeholder)
	ui.attr("body", "placeholder", m.details)
	ui.text("writing", m.status)
	for _, option in m.writers do
		if option.id == m.by then
			ui.text("who", option.label)
		end
	end
	ui.attr("by", "title", m.ask)
	ui.text("anew", m.again)
	if new then
		fill(ui)
	end
	draw_list(ui)
	draw_buttons(ui)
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
		ui.el("subject", "card", "input")
		ui.classes("subject", "field")
		ui.el("body", "card", "textarea")
		ui.attr("body", "rows", "4")
		ui.el("list", "card", "div")
		add_row(ui, "all")
		ui.el("rest", "list", "div")
		ui.el("foot", "card", "div")
		ui.classes("foot", "foot")
		ui.el("by", "foot", "button")
		ui.attr("by", "aria-haspopup", "menu")
		ui.el("who", "by", "span")
		ui.el("more", "by", "span")
		ui.classes("more", "icon")
		ui.svg("more", MORE)
		ui.el("again", "foot", "button")
		ui.el("round", "again", "span")
		ui.classes("round", "icon")
		ui.svg("round", AGAIN)
		ui.el("anew", "again", "span")
		ui.el("gap", "foot", "span")
		ui.classes("gap", "gap")
		ui.el("status", "foot", "div")
		ui.el("spin", "status", "span")
		ui.classes("spin", "spin")
		ui.el("writing", "status", "span")
		ui.el("go", "foot", "button")
		for _, key in { "subject", "body" } do
			ui.bind(key, "input")
			ui.shortcut(key, "ctrl+enter", "submit")
			ui.shortcut(key, "cmd+enter", "submit")
		end
		ui.shortcut("subject", "enter", "submit")
		ui.shortcut("card", "escape", "close")
		for _, key in { "close", "by", "again", "go" } do
			ui.bind(key, "click")
		end
		m, drawn = nil, {}
		draw(ui, model)
		if model.fresh then
			ui.layer("card", "popover", { trap = "none", focus = "subject" })
		end
	end,
	update = draw,
	event = function(ui: any, ev: any)
		if ev.ev == "input" then
			text[ev.key] = ev.value
			ui.send("card", ev.key, ev.value)
			draw_buttons(ui)
		elseif ev.ev == "shortcut" then
			ui.send("card", ev.value, "")
		elseif ev.ev == "menu" then
			if ev.value ~= "" then
				ui.send("card", "rewrite", ev.value)
			end
		elseif ev.ev ~= "click" then
			return
		elseif ev.key == "by" then
			ui.menu("by", m.writers, { select = m.by })
		elseif ev.key == "again" then
			ui.send("card", "rewrite", m.by)
		elseif ev.key == "all" then
			ui.send("card", if m.list.all == "true" then "untick" else "tick", "")
		elseif ev.key == "go" then
			ui.send("card", "submit", "")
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
