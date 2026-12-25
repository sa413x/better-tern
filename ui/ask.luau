--!strict
-- A question over the Git panel: names to type, or a yes to something that can't be missed.
local form = require("form")
local kit = require("kit")
local part, trim = kit.part, kit.trim

local FIELDS = 2 -- at most

local ask = {}

local m: any = nil
local typed: { string } = {}
local checked = false

local function is_ready(): boolean
	for i in m.fields do
		if trim(typed[i]) == "" then
			return false
		end
	end
	return true
end

local function draw_go(ui: any)
	local ready = is_ready()
	ui.classes("ask:go", if not ready then "go off" elseif m.danger then "go bad" else "go")
	ui.attr("ask:go", "aria-disabled", tostring(not ready))
end

function ask.mount(ui: any)
	m = nil
	part(ui, "card", "veil", "gone", "div")
	part(ui, "veil", "ask", "ask", "div")
	ui.attr("ask", "role", "alertdialog")
	ui.attr("ask", "tabindex", "-1")
	part(ui, "ask", "ask:title", "title", "div")
	part(ui, "ask", "ask:text", "text", "div")
	for i = 1, FIELDS do
		part(ui, "ask", "ask:label" .. i, "label", "div")
		part(ui, "ask", "ask:field" .. i, "field", "input")
		ui.bind("ask:field" .. i, "input")
	end
	part(ui, "ask", "ask:check", "check", "div")
	ui.attr("ask:check", "role", "checkbox")
	ui.el("ask:check:box", "ask:check", "span")
	ui.el("ask:check:name", "ask:check", "span")
	part(ui, "ask", "ask:foot", "ask-foot", "div")
	part(ui, "ask:foot", "ask:cancel", "quiet", "button")
	part(ui, "ask:foot", "ask:go", "go", "button")
	for _, key in { "ask:check", "ask:cancel", "ask:go" } do
		ui.bind(key, "click")
	end
	ui.shortcut("ask", "enter", "ask:go")
	ui.shortcut("ask", "escape", "ask:cancel")
end

function ask.draw(ui: any, model: any, words: any)
	local before = m
	m = model
	ui.classes("veil", if m then "veil" else "gone")
	if not m then
		if before then
			ui.focus("card")
		end
		return
	elseif before and before.id == m.id then
		return
	end
	ui.text("ask:title", m.title)
	ui.text("ask:text", m.text)
	ui.classes("ask:text", if m.text ~= "" then "text" else "gone")
	typed, checked = {}, false
	for i = 1, FIELDS do
		local field = m.fields[i]
		ui.classes("ask:label" .. i, if field then "label" else "gone")
		ui.classes("ask:field" .. i, if field then "field" else "gone")
		if field then
			typed[i] = field.value
			ui.text("ask:label" .. i, field.label)
			ui.field("ask:field" .. i, field.value)
		end
	end
	ui.classes("ask:check", if m.check then "check" else "gone")
	if m.check then
		ui.text("ask:check:name", m.check)
		form.box(ui, "ask:check", "false")
	end
	ui.text("ask:cancel", words.cancel)
	ui.text("ask:go", m.go)
	draw_go(ui)
	ui.focus(if m.fields[1] then "ask:field1" else "ask")
end

-- Whether the event was the question's.
function ask.event(ui: any, ev: any): boolean
	local place = string.match(ev.key, "^ask:field(%d)$")
	local act = if ev.ev == "shortcut" then ev.value elseif ev.ev == "click" then ev.key else ""
	if place and ev.ev == "input" then
		typed[tonumber(place) :: number] = ev.value
		draw_go(ui)
	elseif act == "ask:cancel" then
		ui.send("card", "answer", "")
	elseif act == "ask:check" then
		checked = not checked
		form.box(ui, "ask:check", tostring(checked))
	elseif act == "ask:go" then
		if m and is_ready() then
			local values = { tostring(checked) }
			for i in m.fields do
				table.insert(values, trim(typed[i]))
			end
			ui.send("card", "answer", table.concat(values, "\n"))
		end
	else
		return false
	end
	return true
end

return ask
