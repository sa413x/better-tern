--!strict
-- The fields of a message and the buttons below them, for the commit card and the Git panel.
local function line(size: number, path: string): string
	return `<svg viewBox="0 0 {size} {size}" fill="none" stroke="currentColor" stroke-width="1.5" stroke-linecap="round" stroke-linejoin="round"><path d="{path}"/></svg>`
end
local TICK = line(12, "M2.8 6.4 5 8.6l4.2-5")
local DASH = line(12, "M3 6h6")
local AGAIN = line(16, "M13 8a5 5 0 1 1-1.6-3.7M13 2.6v2.9h-2.9")
local MORE = line(16, "M5 6.5 8 9.5 11 6.5")

local form = { MORE = MORE }

local m: any = nil
local text = { subject = "", body = "" }

function form.box(ui: any, key: string, state: string)
	ui.attr(key, "aria-checked", state)
	ui.classes(key .. ":box", if state == "false" then "box" else "box on")
	ui.svg(key .. ":box", if state == "mixed" then DASH else TICK)
end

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

function form.fields(ui: any, parent: string)
	ui.el("subject", parent, "input")
	ui.classes("subject", "field")
	ui.el("body", parent, "textarea")
	ui.classes("body", "field body")
	ui.attr("body", "rows", "4")
	for _, key in { "subject", "body" } do
		ui.bind(key, "input")
		ui.shortcut(key, "ctrl+enter", "submit")
		ui.shortcut(key, "cmd+enter", "submit")
	end
	ui.shortcut("subject", "enter", "submit")
	m = nil
end

function form.foot(ui: any, parent: string)
	ui.el("foot", parent, "div")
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
	ui.el("stop", "status", "button")
	ui.classes("stop", "quiet")
	ui.el("go", "foot", "button")
	for _, key in { "by", "again", "go", "stop" } do
		ui.bind(key, "click")
	end
end

-- `anew` says that the model is of another draft, whose text replaces the one typed.
function form.draw(ui: any, model: any, anew: boolean?)
	local new = m == nil or anew or model.filled ~= m.filled
	m = model
	ui.attr("subject", "placeholder", m.placeholder)
	ui.attr("body", "placeholder", m.details)
	ui.text("writing", m.status)
	ui.text("stop", m.stop)
	for _, option in m.writers do
		if option.id == m.by then
			ui.text("who", option.label)
		end
	end
	ui.attr("by", "title", m.ask)
	ui.text("anew", m.again)
	if new then
		for key in text do
			ui.field(key, m[key])
			text[key] = m[key]
		end
	end
	draw_buttons(ui)
end

-- Whether the event was the form's.
function form.event(ui: any, ev: any): boolean
	if ev.ev == "input" and text[ev.key] then
		text[ev.key] = ev.value
		ui.send("card", ev.key, ev.value)
		draw_buttons(ui)
	elseif ev.ev == "menu" and ev.key == "by" then
		if ev.value ~= "" then
			ui.send("card", "rewrite", ev.value)
		end
	elseif ev.ev == "click" and ev.key == "by" then
		ui.menu("by", m.writers, { select = m.by })
	elseif ev.ev == "click" and ev.key == "again" then
		ui.send("card", "rewrite", m.by)
	elseif ev.ev == "click" and ev.key == "stop" then
		ui.send("card", "stop", "")
	elseif ev.ev == "click" and ev.key == "go" then
		ui.send("card", "submit", "")
	else
		return false
	end
	return true
end

return form
