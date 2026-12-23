--!strict
local m: any = nil
local text = { subject = "", body = "" }

local function draw_button(ui: any)
	local empty = not string.find(text.subject .. text.body, "%S")
	ui.text("go", if empty then m.write else m.go)
	ui.classes("go", if m.writing then "go gone" else "go")
	ui.classes("status", if m.writing then "status" else "status gone")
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
	if new then
		fill(ui)
	end
	draw_button(ui)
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
		ui.el("foot", "card", "div")
		ui.classes("foot", "foot")
		ui.el("status", "foot", "div")
		ui.el("spin", "status", "span")
		ui.classes("spin", "spin")
		ui.el("writing", "status", "span")
		ui.el("go", "foot", "button")
		for _, key in { "subject", "body" } do
			ui.bind(key, "input")
			ui.shortcut(key, "escape", "close")
			ui.shortcut(key, "ctrl+enter", "submit")
			ui.shortcut(key, "cmd+enter", "submit")
		end
		ui.shortcut("subject", "enter", "submit")
		ui.bind("close", "click")
		ui.bind("go", "click")
		m = nil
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
			draw_button(ui)
		elseif ev.ev == "shortcut" then
			ui.send("card", ev.value, "")
		elseif ev.ev == "click" then
			ui.send("card", if ev.key == "go" then "submit" else "close", "")
		end
	end,
}
