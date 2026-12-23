--!strict
-- Filters and steps through the rows itself; what a choice does is the window's part.
local MOST = 200

local m: any = nil
local query = ""
local shown: { any } = {}
local at = 1

local GITHUB = '<svg viewBox="0 0 16 16" fill="currentColor"><path d="M8 .7a7.5 7.5 0 0 0-2.4 14.6c.4.1.5-.2.5-.4v-1.3c-2.1.5-2.5-1-2.5-1-.3-.9-.8-1.1-.8-1.1-.7-.5.1-.5.1-.5.8.1 1.2.8 1.2.8.7 1.1 1.8.8 2.2.6.1-.5.3-.8.5-1-1.7-.2-3.4-.8-3.4-3.7 0-.8.3-1.5.8-2-.1-.2-.4-1 .1-2 0 0 .6-.2 2 .8a7 7 0 0 1 3.8 0c1.4-1 2-.8 2-.8.5 1 .2 1.8.1 2 .5.5.8 1.2.8 2 0 2.9-1.8 3.5-3.4 3.7.3.2.5.7.5 1.4v2c0 .2.1.5.5.4A7.5 7.5 0 0 0 8 .7z"/></svg>'

local function glyph(ui: any, key: string, name: string)
	if name == "@github" then
		ui.svg(key, GITHUB)
	else
		ui.icon(key, name)
	end
end

local function trim(text: string): string
	return (string.gsub(text, "^%s*(.-)%s*$", "%1"))
end

local function matches(row: any, words: { string }): boolean
	local text = string.lower(row.label .. " " .. (row.detail or ""))
	for _, word in words do
		if not string.find(text, word, 1, true) then
			return false
		end
	end
	return true
end

local function mark(ui: any, to: number)
	if shown[at] then
		ui.classes("r" .. at, "row")
	end
	at = math.min(to, #shown)
	if shown[at] then
		ui.classes("r" .. at, "row on")
		ui.scroll_into_view("r" .. at, "nearest")
	end
end

local function list(ui: any)
	local typed = trim(query)
	local words = string.split(string.lower(typed), " ")
	shown = {}
	if m.action and typed ~= "" and (not m.action.needs or string.match(typed, m.action.needs)) then
		table.insert(shown, { id = "=", icon = m.action.icon, label = (string.gsub(m.action.label, "%%s", function()
			return typed
		end)) })
	end
	for _, row in m.rows do
		if #shown < MOST and (row.fixed or typed == "" or matches(row, words)) then
			table.insert(shown, row)
		end
	end
	ui.remove("rows")
	ui.el("rows", "list", "div")
	local group: string? = nil
	for i, row in shown do
		if row.group and row.group ~= group then
			group = row.group
			ui.el("g" .. i, "rows", "div")
			ui.classes("g" .. i, "group")
			ui.text("g" .. i, row.group)
		end
		local key = "r" .. i
		ui.el(key, "rows", "div")
		ui.classes(key, "row")
		ui.attr(key, "role", "option")
		ui.el(key .. "i", key, "span")
		ui.classes(key .. "i", "icon")
		glyph(ui, key .. "i", row.icon)
		ui.el(key .. "l", key, "span")
		ui.classes(key .. "l", "label")
		ui.text(key .. "l", row.label)
		if row.detail then
			ui.el(key .. "d", key, "span")
			ui.classes(key .. "d", "detail")
			ui.text(key .. "d", row.detail)
		end
		ui.bind(key, "click")
	end
	-- What was typed picks its first match, past the rows that always show; without one, nothing.
	local start = 1
	if typed ~= "" and shown[1] and shown[1].id ~= "=" then
		start = 0
		for i, row in shown do
			if not row.fixed then
				start = i
				break
			end
		end
	end
	at = 1
	mark(ui, start)
end

local function agents(ui: any)
	ui.remove("agents")
	ui.el("agents", "foot", "div")
	ui.classes("agents", "agents")
	for _, a in m.agents do
		local key = "a:" .. a.id
		ui.el(key, "agents", "button")
		ui.classes(key, if a.id == m.agent then "agent on" else "agent")
		-- A provider's logo fills its box where a program's mark leaves a margin.
		ui.el(key .. ":i", key, "span")
		ui.classes(key .. ":i", if string.match(a.icon, "^provider") then "logo" else "mark")
		glyph(ui, key .. ":i", a.icon)
		ui.attr(key, "title", a.title)
		ui.attr(key, "aria-pressed", tostring(a.id == m.agent))
		ui.bind(key, "click")
	end
end

local function head(ui: any)
	ui.attr("q", "placeholder", m.placeholder)
	ui.classes("back", if m.back then "tool" else "tool gone")
	ui.text("note", m.note or "")
	ui.classes("note", if m.note then "note" else "note gone")
	ui.classes("gear", if m.back then "tool gone" else "tool")
	ui.attr("card", "aria-label", m.text.title)
	ui.attr("back", "title", m.text.back)
	ui.attr("gear", "title", m.text.settings)
	ui.text("movet", m.text.select)
	ui.text("okt", m.text.open)
	ui.text("bkt", m.text.back)
	ui.text("esct", m.text.close)
end

local function choose(ui: any)
	local row = shown[at]
	if not row then
		return
	elseif row.id == "=" then
		ui.send("card", "act", trim(query))
	elseif row.id ~= "" then
		ui.send("card", "pick", row.id)
	end
end

local function hint(ui: any, key: string, keys: { string })
	ui.el(key, "foot", "span")
	ui.classes(key, "hint")
	for i, name in keys do
		ui.el(key .. i, key, "kbd")
		ui.text(key .. i, name)
	end
	ui.el(key .. "t", key, "span")
end

return {
	mount = function(ui: any, model: any)
		m = model
		ui.el("scrim", "", "div")
		ui.classes("scrim", "scrim")
		ui.el("card", "scrim", "div")
		ui.classes("card", "card")
		ui.attr("card", "role", "dialog")
		ui.el("head", "card", "div")
		ui.classes("head", "head")
		ui.el("back", "head", "button")
		ui.icon("back", "arrow-left")
		ui.el("q", "head", "input")
		ui.el("gear", "head", "button")
		ui.icon("gear", "gear")
		ui.el("note", "card", "div")
		ui.el("list", "card", "div")
		ui.classes("list", "list")
		ui.el("rows", "list", "div")
		ui.el("foot", "card", "div")
		ui.classes("foot", "foot")
		hint(ui, "move", { "↑", "↓" })
		hint(ui, "ok", { "Enter" })
		hint(ui, "bk", { "Backspace" })
		hint(ui, "esc", { "Esc" })
		ui.el("agents", "foot", "div")
		ui.bind("scrim", "click")
		ui.bind("back", "click")
		ui.bind("gear", "click")
		ui.bind("q", "input")
		ui.bind("q", "keydown")
		ui.shortcut("q", "up", "up")
		ui.shortcut("q", "down", "down")
		ui.shortcut("q", "enter", "enter")
		head(ui)
		list(ui)
		agents(ui)
		ui.layer("scrim", "modal", { trap = "modal", focus = "q" })
	end,
	update = function(ui: any, model: any)
		local moved = model.level ~= m.level
		m = model
		if moved then
			-- Setting the field to what this program last set would leave the typed text.
			ui.field("q", query)
			ui.field("q", "")
			query = ""
			ui.focus("q")
		end
		head(ui)
		local kept = at
		list(ui)
		if not moved and shown[kept] then
			mark(ui, kept)
		end
		agents(ui)
	end,
	event = function(ui: any, ev: any)
		if ev.ev == "input" then
			query = ev.value
			list(ui)
		elseif ev.ev == "shortcut" then
			if ev.value == "enter" then
				choose(ui)
			else
				mark(ui, math.max(at + (if ev.value == "down" then 1 else -1), 1))
			end
		elseif ev.ev == "keydown" then
			if ev.value == "Backspace" and query == "" and m.back then
				ui.send("card", "back", "")
			end
		elseif ev.ev == "click" then
			local agent = string.match(ev.key, "^a:(.+)$")
			local row = tonumber((string.match(ev.key, "^r(%d+)$")))
			if agent then
				ui.send("card", "agent", agent)
				ui.focus("q")
			elseif row then
				mark(ui, row)
				choose(ui)
			elseif ev.key == "back" then
				ui.send("card", "back", "")
			elseif ev.key == "gear" then
				ui.send("card", "settings", "")
			elseif ev.key == "scrim" and ev.target == "scrim" then
				ui.send("card", "close", "")
			end
		end
	end,
}
