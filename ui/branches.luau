--!strict
-- The branches and the pull requests under the panel's branch button. The same list also asks for the
-- branch to compare with or to take a commit to.
local kit = require("kit")
local merge = require("merge")
local part, trim = kit.part, kit.trim

local MOST = 100 -- rows to pick from; more of them are found by typing

local branches = {
	open = nil :: string?, -- what the branch is picked for: "switch", "compare" or "cherry"
}

local m: any = nil
local w: any = nil
local about = "" -- the commit to take to the branch
local tab = "branches" -- or "requests"
local query = ""

local function draw(ui: any)
	local open = branches.open
	local requests = open == "switch" and tab == "requests"
	ui.classes("fold", if open then "fold" else "gone")
	if not open then
		return
	end
	local titles = { compare = w.compare, cherry = w.cherry }
	ui.text("fold:title", titles[open] or "")
	ui.classes("fold:title", if titles[open] then "fold-title" else "gone")
	ui.classes("fold:tabs", if open == "switch" then "tabs" else "gone")
	ui.text("fold:branches", w.branches)
	ui.text("fold:requests", w.requests)
	ui.classes("fold:branches", if requests then "tab" else "tab on")
	ui.classes("fold:requests", if requests then "tab on" else "tab")
	ui.attr("fold:q", "placeholder", w.filter)
	ui.text("fold:new", w.new_branch)
	ui.classes("fold:new", if open == "switch" and not requests then "quiet" else "gone")

	local rows: { any } = {}
	if not requests then
		for _, row in m.branches or {} do
			-- The branch one is on isn't compared with itself.
			if not row.on or open ~= "compare" then
				row.lit = row.on
				table.insert(rows, row)
			end
		end
	end
	kit.branches(ui, "b", "blist", kit.found(rows, query, MOST))
	kit.list(ui, "r", if requests then kit.found(m.requests or {}, query, MOST) else {}, function(key)
		part(ui, "blist", key, "request", "div")
		ui.attr(key, "role", "option")
		part(ui, key, key .. ":icon", "glyph")
		ui.svg(key .. ":icon", kit.icons.request)
		part(ui, key, key .. ":text", "stack")
		part(ui, key .. ":text", key .. ":name", "value")
		part(ui, key .. ":text", key .. ":detail", "label")
		ui.bind(key, "click")
		ui.bind(key, "contextmenu")
	end, function(key, row)
		ui.text(key .. ":name", row.name)
		ui.attr(key, "title", row.name)
		ui.text(key .. ":detail", row.detail)
		ui.classes(key, if row.on then "request on" elseif row.draft then "request draft" else "request")
	end)
	local note = if requests then m.requests_note else nil
	ui.text("fold:note", note or "")
	ui.classes("fold:note", if note then "none" else "gone")
	ui.insert("fold:note", "blist")

	local foot = if requests then m.can_request else open == "switch" and m.can_merge
	ui.classes("fold:foot", if foot then "fold-foot" else "gone")
	ui.svg("fold:foot:icon", if requests then kit.icons.request else kit.icons.merge)
	kit.rich(ui, "fold:foot:name", if requests then w.new_request else w.merge_pick)
end

function branches.mount(ui: any, parent: string)
	branches.open, m, about, tab, query = nil, nil, "", "branches", ""
	part(ui, parent, "fold", "gone", "div")
	part(ui, "fold", "fold:title", "gone", "div")
	part(ui, "fold", "fold:tabs", "tabs", "div")
	for _, name in { "branches", "requests" } do
		part(ui, "fold:tabs", "fold:" .. name, "tab", "button")
		ui.bind("fold:" .. name, "click")
	end
	part(ui, "fold", "fold:top", "fold-top", "div")
	part(ui, "fold:top", "fold:q", "field", "input")
	ui.bind("fold:q", "input")
	part(ui, "fold:top", "fold:new", "quiet", "button")
	ui.bind("fold:new", "click")
	part(ui, "fold", "blist", "list", "div")
	ui.el("fold:note", "blist", "div")
	part(ui, "fold", "fold:foot", "fold-foot", "div")
	part(ui, "fold:foot", "fold:go", "wide", "button")
	part(ui, "fold:go", "fold:foot:icon", "glyph")
	part(ui, "fold:go", "fold:foot:name", "name")
	ui.bind("fold:go", "click")
	ui.shortcut("fold:q", "enter", "fold:first")
	ui.shortcut("fold", "escape", "fold:leave")
end

function branches.draw(ui: any, model: any, words: any)
	m, w = model, words
	draw(ui)
end

function branches.close(ui: any)
	if branches.open then
		branches.open = nil
		draw(ui)
		ui.focus("card")
	end
end

function branches.show(ui: any, purpose: string, commit: string?)
	branches.open, about, tab = purpose, commit or "", "branches"
	-- A field given the text it was given before keeps what is typed.
	ui.field("fold:q", query)
	ui.field("fold:q", "")
	query = ""
	draw(ui)
	ui.send("card", "branches", "")
	ui.focus("fold:q")
end

local function choose(ui: any, row: any)
	local purpose = branches.open
	if purpose == "switch" and row.on then
		branches.close(ui)
		return
	end
	branches.close(ui)
	if purpose == "cherry" then
		ui.send("card", "cherry", about .. "\t" .. row.id)
	else
		ui.send("card", purpose :: string, row.id)
	end
end

-- A new branch is asked for by name; what is typed is the first guess.
local function name_new(ui: any)
	local typed = trim(query)
	branches.close(ui)
	ui.send("card", "new_branch", typed)
end

local function menu(ui: any, ev: any, row: any)
	local rows: { any } = {}
	if not row.remote then
		table.insert(rows, { id = "rename=" .. row.id, label = w.rename, disabled = m.locked })
	end
	table.insert(rows, { id = "copy=" .. row.id, label = w.copy_name })
	table.insert(rows, { id = "worktree=" .. row.id, label = w.worktree, disabled = m.locked })
	table.insert(rows, "-")
	table.insert(rows, { id = "delete=" .. row.id, label = w.delete, disabled = m.locked or row.keep })
	kit.menu(ui, ev, rows)
end

-- Whether the event was the list's.
function branches.event(ui: any, ev: any): boolean
	local key = ev.key
	local act = if ev.ev == "shortcut" then ev.value elseif ev.ev == "click" then key else ""
	local branch, request = kit.row(key, "b"), kit.row(key, "r")
	if ev.ev == "input" and key == "fold:q" then
		query = ev.value
		draw(ui)
	elseif act == "fold:leave" then
		branches.close(ui)
	elseif act == "fold:first" then
		local first = (kit.rows.b or {})[1]
		if first then
			choose(ui, first)
		elseif branches.open == "switch" and tab == "branches" and trim(query) ~= "" then
			name_new(ui)
		end
	elseif act == "fold:new" then
		name_new(ui)
	elseif act == "fold:branches" or act == "fold:requests" then
		tab = string.sub(act, 6)
		draw(ui)
		if tab == "requests" then
			ui.send("card", "requests", "")
		end
	elseif act == "fold:go" then
		if tab == "requests" then
			ui.send("card", "new_request", "")
		else
			branches.close(ui)
			merge.show(ui, "")
		end
	elseif branch and ev.ev == "click" then
		choose(ui, branch)
	elseif branch and ev.ev == "contextmenu" then
		menu(ui, ev, branch)
	elseif request and ev.ev == "click" then
		branches.close(ui)
		ui.send("card", "request", request.id)
	elseif request and ev.ev == "contextmenu" then
		kit.menu(ui, ev, { { id = "visit=" .. request.url, label = w.web } })
	else
		return false
	end
	return true
end

return branches
