--!strict
-- A question over the Git panel: names to type, one of several to pick, or a yes to something that can lose
-- work. Of such a one, the answer at hand is no.
local form = require("form")
local kit = require("kit")
local part, trim = kit.part, kit.trim

local FIELDS, OPTIONS = 2, 2 -- at most

local ask = {}

local m: any = nil
local typed: { string } = {}
local picked = "" -- the option's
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
	ui.classes("ask:go", if m.danger then "plain" elseif ready then "go" else "go off")
	ui.attr("ask:go", "aria-disabled", tostring(not ready))
end

local function draw_options(ui: any)
	for i = 1, OPTIONS do
		local option = m.options[i]
		local key = "ask:option" .. i
		ui.classes(key, if option then "option" else "gone")
		if option then
			ui.text(key .. ":label", option.label)
			ui.text(key .. ":hint", option.hint)
			ui.classes(key .. ":radio", if option.id == picked then "radio on" else "radio")
			ui.attr(key, "aria-checked", tostring(option.id == picked))
		end
	end
end

function ask.mount(ui: any)
	m = nil
	part(ui, "card", "veil", "gone", "div")
	part(ui, "veil", "ask", "ask", "div")
	ui.attr("ask", "role", "alertdialog")
	-- A press on any part of it keeps the keys in it.
	ui.attr("ask", "tabindex", "-1")
	part(ui, "ask", "ask:head", "ask-head", "div")
	part(ui, "ask:head", "ask:title", "ask-title", "div")
	part(ui, "ask:head", "ask:close", "close", "button")
	ui.icon("ask:close", "x")
	part(ui, "ask", "ask:body", "ask-body", "div")
	part(ui, "ask:body", "ask:icon", "gone")
	ui.svg("ask:icon", kit.icons.warning)
	part(ui, "ask:body", "ask:main", "ask-main", "div")
	part(ui, "ask:main", "ask:text", "text", "div")
	part(ui, "ask:main", "ask:files", "ask-files", "div")
	part(ui, "ask:main", "ask:note", "text", "div")
	for i = 1, FIELDS do
		part(ui, "ask:main", "ask:label" .. i, "ask-label", "div")
		part(ui, "ask:main", "ask:field" .. i, "field", "input")
		ui.bind("ask:field" .. i, "input")
		ui.shortcut("ask:field" .. i, "enter", "ask:go")
	end
	part(ui, "ask:main", "ask:options:label", "ask-label", "div")
	part(ui, "ask:main", "ask:options", "options", "div")
	ui.attr("ask:options", "role", "radiogroup")
	for i = 1, OPTIONS do
		local key = "ask:option" .. i
		part(ui, "ask:options", key, "option", "div")
		ui.attr(key, "role", "radio")
		ui.el(key .. ":radio", key, "span")
		part(ui, key, key .. ":text", "stack")
		part(ui, key .. ":text", key .. ":label", "way-label")
		part(ui, key .. ":text", key .. ":hint", "way-hint")
		ui.bind(key, "click")
	end
	part(ui, "ask:main", "ask:check", "check", "div")
	ui.attr("ask:check", "role", "checkbox")
	ui.el("ask:check:box", "ask:check", "span")
	ui.el("ask:check:name", "ask:check", "span")
	part(ui, "ask", "ask:foot", "ask-foot", "div")
	part(ui, "ask:foot", "ask:go", "go", "button")
	part(ui, "ask:foot", "ask:cancel", "plain", "button")
	for _, key in { "ask:close", "ask:check", "ask:cancel", "ask:go" } do
		ui.bind(key, "click")
	end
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
	ui.attr("ask:close", "title", words.close)
	ui.classes("ask:icon", if m.danger then "ask-icon" else "gone")
	for name, class in { text = "text", files = "ask-files", note = "text" } do
		ui.text("ask:" .. name, m[name])
		ui.classes("ask:" .. name, if m[name] ~= "" then class else "gone")
	end
	typed, checked = {}, false
	for i = 1, FIELDS do
		local field = m.fields[i]
		ui.classes("ask:label" .. i, if field then "ask-label" else "gone")
		ui.classes("ask:field" .. i, if field then "field" else "gone")
		if field then
			typed[i] = field.value
			ui.text("ask:label" .. i, field.label)
			ui.field("ask:field" .. i, field.value)
		end
	end
	local options = #m.options > 0
	picked = if options then m.options[1].id else ""
	ui.text("ask:options:label", m.options_label)
	ui.classes("ask:options:label", if options then "ask-label" else "gone")
	ui.classes("ask:options", if options then "options" else "gone")
	draw_options(ui)
	ui.classes("ask:check", if m.check then "check" else "gone")
	if m.check then
		ui.text("ask:check:name", m.check)
		form.box(ui, "ask:check", "false")
	end
	ui.classes("ask:cancel", if m.danger then "go" else "plain")
	ui.text("ask:cancel", words.cancel)
	ui.text("ask:go", m.go)
	draw_go(ui)
	ui.focus(if m.fields[1] then "ask:field1" elseif m.danger then "ask:cancel" else "ask:go")
end

-- Whether the event was the question's.
function ask.event(ui: any, ev: any): boolean
	local field = string.match(ev.key, "^ask:field(%d)$")
	local act = if ev.ev == "shortcut" then ev.value elseif ev.ev == "click" then ev.key else ""
	local option = string.match(act, "^ask:option(%d)$")
	if field and ev.ev == "input" then
		typed[tonumber(field) :: number] = ev.value
		draw_go(ui)
	elseif act == "ask:cancel" or act == "ask:close" then
		ui.send("card", "answer", "")
	elseif act == "ask:check" then
		checked = not checked
		form.box(ui, "ask:check", tostring(checked))
	elseif option then
		picked = m.options[tonumber(option) :: number].id
		draw_options(ui)
	elseif act == "ask:go" then
		if m and is_ready() then
			local answer = { tostring(checked), picked }
			for i in m.fields do
				table.insert(answer, trim(typed[i]))
			end
			ui.send("card", "answer", table.concat(answer, "\n"))
		end
	else
		return false
	end
	return true
end

return ask
