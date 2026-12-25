--!strict
-- The dialog that merges a branch into the one checked out: which one, what that would bring, and how.
local kit = require("kit")
local part = kit.part

local MOST = 100 -- rows to pick from; more of them are found by typing

local merge = {}

local m: any = nil
local w: any = nil
local open = false
local query = ""
local how = "merge" -- or "squash" or "rebase"
local choosing = false -- between them

local function draw(ui: any)
	ui.classes("merge:veil", if open then "veil" else "gone")
	if not open then
		return
	end
	local look = m.look
	kit.rich(ui, "merge:title", w.merge_into)
	ui.attr("merge:close", "title", w.close)
	ui.attr("merge:q", "placeholder", w.filter)
	local rows: { any } = {}
	for _, row in m.branches or {} do
		row.lit = look ~= nil and row.id == look.name
		table.insert(rows, row)
	end
	kit.branches(ui, "m", "mlist", kit.found(rows, query, MOST))

	local status = look and look.status[how]
	ui.classes("merge:status", if status then "merge-status " .. status.tone else "gone")
	ui.classes("merge:spin", if status and status.tone == "wait" then "spin" else "gone")
	ui.classes("merge:mark", if status and status.tone ~= "wait" then "merge-mark" else "gone")
	if status then
		ui.svg("merge:mark", if status.tone == "warn" then kit.icons.warning else kit.icons.tick)
		kit.rich(ui, "merge:text", status.text)
	end
	local ready = look ~= nil and look.ready
	ui.classes("merge:go", if ready then "go" else "go off")
	ui.attr("merge:go", "aria-disabled", tostring(not ready))
	ui.classes("merge:more", if look then "go merge-more" else "go merge-more off")
	ui.text("merge:go", w.how_merge)
	ui.classes("ways", if choosing and look then "ways" else "gone")
	for i, way in if look then look.ways else {} do
		local key = "way" .. i
		ui.text(key .. ":label", way.label)
		ui.text(key .. ":hint", way.hint)
		ui.classes(key, if way.id == how then "way on" else "way")
		ui.attr(key, "aria-checked", tostring(way.id == how))
		if way.id == how then
			ui.text("merge:go", way.label)
		end
	end
end

function merge.mount(ui: any)
	m, open, query, how, choosing = nil, false, "", "merge", false
	part(ui, "card", "merge:veil", "gone", "div")
	part(ui, "merge:veil", "merge:box", "ask merge", "div")
	ui.attr("merge:box", "role", "dialog")
	-- A press on any part of it keeps the keys in it.
	ui.attr("merge:box", "tabindex", "-1")
	part(ui, "merge:box", "merge:head", "ask-head", "div")
	part(ui, "merge:head", "merge:title", "ask-title", "div")
	part(ui, "merge:head", "merge:close", "close", "button")
	ui.icon("merge:close", "x")
	part(ui, "merge:box", "merge:top", "fold-top", "div")
	part(ui, "merge:top", "merge:q", "field", "input")
	ui.bind("merge:q", "input")
	part(ui, "merge:box", "mlist", "list", "div")
	part(ui, "merge:box", "merge:foot", "merge-foot", "div")
	part(ui, "merge:foot", "merge:status", "gone", "div")
	ui.el("merge:spin", "merge:status", "span")
	ui.el("merge:mark", "merge:status", "span")
	part(ui, "merge:status", "merge:text", "", "div")
	part(ui, "merge:foot", "merge:both", "merge-both", "div")
	part(ui, "merge:both", "merge:go", "go off", "button")
	part(ui, "merge:both", "merge:more", "go merge-more", "button")
	ui.svg("merge:more", kit.icons.down)
	part(ui, "merge:foot", "ways", "gone", "div")
	for i = 1, 3 do
		local key = "way" .. i
		part(ui, "ways", key, "way", "div")
		ui.attr(key, "role", "menuitemradio")
		part(ui, key, key .. ":tick", "glyph")
		ui.svg(key .. ":tick", kit.icons.tick)
		part(ui, key, key .. ":text", "stack")
		part(ui, key .. ":text", key .. ":label", "way-label")
		part(ui, key .. ":text", key .. ":hint", "way-hint")
		ui.bind(key, "click")
	end
	for _, key in { "merge:close", "merge:go", "merge:more" } do
		ui.bind(key, "click")
	end
	ui.shortcut("merge:box", "escape", "merge:leave")
	ui.shortcut("merge:q", "enter", "merge:go")
	ui.shortcut("merge:q", "up", "merge:up")
	ui.shortcut("merge:q", "down", "merge:down")
end

function merge.draw(ui: any, model: any, words: any)
	m, w = model, words
	draw(ui)
end

-- Opens it on a branch; on the one the others start from when `name` is empty.
function merge.show(ui: any, name: string)
	open, how, choosing = true, "merge", false
	-- A field given the text it was given before keeps what is typed.
	ui.field("merge:q", query)
	ui.field("merge:q", "")
	query = ""
	draw(ui)
	ui.send("card", "merging", name)
	ui.focus("merge:q")
end

local function close(ui: any)
	open = false
	draw(ui)
	ui.focus("card")
end

-- Up or down from the branch picked, past the one checked out.
local function step(ui: any, by: number)
	local rows = kit.rows.m or {}
	local at = if by > 0 then 0 else #rows + 1
	for i, row in rows do
		at = if row.lit then i else at
	end
	at += by
	while rows[at] and rows[at].on do
		at += by
	end
	if rows[at] then
		ui.scroll_into_view("m" .. at, "nearest")
		ui.send("card", "look", rows[at].id)
	end
end

-- Whether the event was the dialog's.
function merge.event(ui: any, ev: any): boolean
	local act = if ev.ev == "shortcut" then ev.value elseif ev.ev == "click" then ev.key else ""
	local row = kit.row(ev.key, "m")
	local way = string.match(act, "^way(%d)$")
	if ev.ev == "input" and ev.key == "merge:q" then
		query = ev.value
		draw(ui)
	elseif act == "merge:close" then
		close(ui)
	elseif act == "merge:leave" then
		if choosing then
			choosing = false
			draw(ui)
		else
			close(ui)
		end
	elseif act == "merge:more" then
		choosing = not choosing and m.look ~= nil
		draw(ui)
	elseif way then
		how, choosing = m.look.ways[tonumber(way) :: number].id, false
		draw(ui)
		ui.focus("merge:q")
	elseif act == "merge:go" then
		if m.look and m.look.ready then
			ui.send("card", "merge", how .. "\t" .. m.look.name)
			close(ui)
		end
	elseif act == "merge:up" or act == "merge:down" then
		step(ui, if act == "merge:up" then -1 else 1)
	elseif row then
		if ev.ev == "click" and not row.on then
			choosing = false
			ui.send("card", "look", row.id)
		end
		ui.focus("merge:q")
	else
		return false
	end
	return true
end

return merge
