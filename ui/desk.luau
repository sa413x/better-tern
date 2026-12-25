--!strict
local ask = require("ask")
local branches = require("branches")
local form = require("form")
local kit = require("kit")
local shade = require("shade")
local part, trim, ICONS = kit.part, kit.trim, kit.icons

local MOST = 100 -- repositories to pick from; more of them are found by typing
local COLUMNS = { "side", "list" } -- those whose width the user drags

local function mark(path: string): string
	return `<svg viewBox="0 0 16 16" fill="none" stroke="currentColor" stroke-width="1.5" stroke-linecap="round" stroke-linejoin="round"><path d="M4 2.5h8A1.5 1.5 0 0 1 13.5 4v8a1.5 1.5 0 0 1-1.5 1.5H4A1.5 1.5 0 0 1 2.5 12V4A1.5 1.5 0 0 1 4 2.5Z"/><path d="{path}"/></svg>`
end
local ADDED = { mark = mark("M8 5.4v5.2M5.4 8h5.2"), class = "state good" }
local CHANGED = { mark = mark("M8 8.4a.4.4 0 1 0 0-.8.4.4 0 0 0 0 .8Z"), class = "state warn" }
local STATES: { [string]: { mark: string, class: string } } = {
	added = ADDED, untracked = ADDED, copied = ADDED, A = ADDED, C = ADDED,
	modified = CHANGED, typechanged = CHANGED, M = CHANGED, T = CHANGED,
	deleted = { mark = mark("M5.4 8h5.2"), class = "state bad" },
	renamed = { mark = mark("M5.2 8h5.4M8.6 6l2 2-2 2"), class = "state warn" },
	conflicted = { mark = mark("M8 5v3.2M8 10.9v.1"), class = "state bad" },
}
STATES.D, STATES.R = STATES.deleted, STATES.renamed

local m: any = nil
local w: any = nil -- its words
local root, round = "", 0 -- the repository drawn, and which of its messages
local open = false -- the list of repositories
local query = ""
local moving: { id: string, from: number, to: number }? = nil -- the commit being given another place
local held: string? = nil -- the column whose border is dragged

local function add_file(ui: any, parent: string, ticks: boolean): (key: string) -> ()
	return function(key)
		part(ui, parent, key, "file", "div")
		ui.attr(key, "role", "option")
		ui.attr(key, "tabindex", "-1")
		if ticks then
			part(ui, key, key .. ":tick", "tick")
			ui.attr(key .. ":tick", "role", "checkbox")
			ui.el(key .. ":tick:box", key .. ":tick", "span")
			ui.bind(key .. ":tick", "click")
		end
		part(ui, key, key .. ":text", "path")
		part(ui, key .. ":text", key .. ":folder", "folder")
		part(ui, key .. ":text", key .. ":name", "name")
		part(ui, key, key .. ":state", "state")
		ui.bind(key, "click")
		ui.bind(key, "contextmenu")
	end
end

local function fill_file(ui: any): (key: string, row: any) -> ()
	return function(key, row)
		ui.text(key .. ":folder", row.folder)
		ui.text(key .. ":name", row.name)
		ui.attr(key, "title", row.path)
		local state = STATES[row.state] or CHANGED
		ui.svg(key .. ":state", state.mark)
		ui.classes(key .. ":state", state.class)
		ui.classes(key, if row.on_view then "file on" else "file")
		if row.on ~= nil then
			form.box(ui, key .. ":tick", tostring(row.on))
		end
	end
end

local function draw_changes(ui: any)
	local c = m.changes
	local rows = if c then c.list.rows else {}
	for _, row in rows do
		row.on_view = row.path == m.picked
	end
	local choice = c ~= nil and c.list.all ~= "" and #rows > 0
	ui.classes("all", if choice then "all" else "gone")
	if choice then
		form.box(ui, "all", c.list.all)
		ui.text("all:name", c.list.title)
		ui.text("all:count", c.list.count)
	end
	-- Rows with a tick and those without one are built differently.
	local old = kit.rows.f and kit.rows.f[1]
	if old and rows[1] and (old.on == nil) ~= (rows[1].on == nil) then
		kit.clear(ui, "f")
	end
	kit.list(ui, "f", rows, add_file(ui, "flist", rows[1] ~= nil and rows[1].on ~= nil), fill_file(ui))
	ui.text("frest", if c then c.list.more or "" else "")
	ui.classes("frest", if c and c.list.more then "rest" else "gone")
	ui.insert("frest", "flist")
	ui.classes("clean", if m.ready and #rows == 0 then "none" else "gone")
	ui.text("clean", w.clean)

	local f = c and c.form
	ui.classes("form", if f then "form" else "gone")
	if f then
		form.draw(ui, f, m.root ~= root or c.round ~= round)
		root, round = m.root, c.round
		ui.attr("how", "title", f.go)
		ui.classes("how", if f.writing or f.empty then "gone" else "how")
	end
	local note, abort = c and c.note, c and c.abort
	ui.classes("note", if note or abort then "note" else "gone")
	ui.text("note:text", note or "")
	ui.text("abort", abort or "")
	ui.classes("abort", if abort then "quiet" else "gone")
	local last = c and c.last
	ui.classes("last", if last then "last" else "gone")
	if last then
		ui.text("last:when", last.when)
		ui.classes("last:when", if last.when ~= "" then "label" else "gone")
		ui.text("last:subject", last.subject)
		ui.text("undo", w.undo)
		ui.attr("undo", "title", if last.event == "undo" then w.undo_hint else w.undo)
	end
end

local function movable(): number
	local count = 0
	for i, row in m.commits or {} do
		count = if row.move then i else count
	end
	return count
end

local function draw_history(ui: any)
	local rows: { any } = m.commits or {}
	local move = moving
	if move and (not rows[move.from] or rows[move.from].id ~= move.id) then
		moving, move = nil, nil -- the commits changed meanwhile
	end
	if move then
		rows = table.move(rows, 1, #rows, 1, {})
		local row = table.clone(table.remove(rows, move.from))
		row.moving = true
		table.insert(rows, move.to, row)
	end
	kit.list(ui, "c", rows, function(key)
		part(ui, "clist", key, "commit", "div")
		ui.attr(key, "role", "option")
		ui.attr(key, "tabindex", "-1")
		part(ui, key, key .. ":text", "stack")
		part(ui, key .. ":text", key .. ":subject", "subject")
		part(ui, key .. ":text", key .. ":by", "by")
		part(ui, key, key .. ":tag", "chip")
		part(ui, key, key .. ":own", "own")
		ui.svg(key .. ":own", ICONS.push)
		ui.bind(key, "click")
		ui.bind(key, "contextmenu")
	end, function(key, row)
		ui.text(key .. ":subject", row.subject)
		ui.attr(key, "title", row.subject)
		ui.text(key .. ":by", row.by)
		local tags = string.split(row.tags, "\n")
		ui.text(key .. ":tag", tags[1] .. (if #tags > 1 then ` +{#tags - 1}` else ""))
		ui.attr(key .. ":tag", "title", table.concat(tags, ", "))
		ui.classes(key .. ":tag", if row.tags ~= "" then "chip" else "gone")
		ui.attr(key .. ":own", "title", w.own)
		ui.classes(key .. ":own", if row.own then "own" else "gone")
		ui.classes(key, "commit"
			.. (if row.on then " on" else "")
			.. (if row.moving then " moving" else "")
			.. (if row.move then " movable" else ""))
		-- The list takes only commits that can move.
		ui.drag(key, (if row.move and not m.locked then "move:" else "stay:") .. key, { axis = "y", threshold = 6 })
	end)
	ui.classes("uncommitted", if m.read and #rows == 0 then "none" else "gone")
	ui.text("uncommitted", if m.against then w.clean else w.no_commits)
	ui.insert("uncommitted", "clist")

	ui.classes("strip", if move then "strip" else "gone")
	ui.text("strip:name", w.reorder)
	ui.attr("strip:up", "title", w.move_up)
	ui.attr("strip:down", "title", w.move_down)
	ui.text("strip:cancel", w.cancel)
	ui.text("strip:apply", w.apply)

	local against = m.against
	ui.classes("versus", if move then "gone" else "versus")
	ui.text("versus:name", if against then against.branch else w.compare)
	ui.classes("versus:name", if against then "name" else "folder")
	ui.classes("versus:end", if against then "close" else "gone")
	ui.classes("sides", if against then "tabs" else "gone")
	ui.classes("versus:foot", if against and against.merge and m.can_merge then "fold-foot" else "gone")
	if against then
		ui.text("side:behind", against.behind)
		ui.text("side:ahead", against.ahead)
		ui.classes("side:behind", if against.side == "behind" then "tab on" else "tab")
		ui.classes("side:ahead", if against.side == "ahead" then "tab on" else "tab")
		ui.text("versus:merge:name", (string.gsub(w.merge_from, "%%s", function()
			return against.branch
		end)))
	end
end

local function draw_commit(ui: any)
	local c = m.commit
	ui.classes("detail", if c then "detail" else "gone")
	ui.classes("files", if c then "files" else "gone")
	ui.classes("track:list", if c then "track" else "gone")
	if not c then
		return
	end
	ui.text("detail:subject", c.subject)
	ui.text("detail:body", c.body)
	ui.classes("detail:body", if c.body ~= "" then "text" else "gone")
	ui.text("detail:by", c.by)
	ui.text("detail:when", c.when)
	ui.text("detail:sha", c.sha)
	ui.attr("detail:sha", "title", w.copy)
	ui.text("detail:added", c.added)
	ui.text("detail:removed", c.removed)
	ui.text("files:count", c.count)
	for _, row in c.rows do
		row.on_view = row.path == m.picked
	end
	kit.list(ui, "h", c.rows, add_file(ui, "hlist", false), fill_file(ui))
	ui.text("hrest", c.more)
	ui.classes("hrest", if c.more ~= "" then "rest" else "gone")
	ui.insert("hrest", "hlist")
end

local function draw_picker(ui: any)
	ui.classes("picker", if open then "picker" else "gone")
	ui.classes("head:repo", if open then "cell open" else "cell")
	if not open then
		return
	end
	local low = string.lower(trim(query))
	local rows: { any } = {}
	local group = ""
	for _, row in m.repos do
		if #rows < MOST and string.find(string.lower(row.name .. " " .. row.detail), low, 1, true) then
			local shown = table.clone(row)
			shown.group = if row.group ~= group then row.group else ""
			group = row.group
			table.insert(rows, shown)
		end
	end
	ui.attr("q", "placeholder", w.search)
	kit.list(ui, "p", rows, function(key)
		part(ui, "plist", key, "", "div")
		part(ui, key, key .. ":group", "group", "div")
		part(ui, key, key .. ":row", "pick", "div")
		ui.attr(key .. ":row", "role", "option")
		ui.icon(key .. ":row", "branch")
		part(ui, key .. ":row", key .. ":name", "name")
		part(ui, key .. ":row", key .. ":detail", "folder")
		part(ui, key .. ":row", key .. ":sync", "sync")
		part(ui, key .. ":row", key .. ":files", "count")
		ui.bind(key .. ":row", "click")
		ui.bind(key .. ":row", "contextmenu")
	end, function(key, row)
		ui.text(key .. ":group", row.group)
		ui.classes(key .. ":group", if row.group ~= "" then "group" else "gone")
		ui.classes(key .. ":row", if row.on then "pick on" else "pick")
		ui.attr(key .. ":row", "title", row.title)
		ui.text(key .. ":name", row.name)
		ui.text(key .. ":detail", row.detail)
		ui.text(key .. ":sync", row.sync)
		ui.text(key .. ":files", row.files)
	end)
	ui.text("make:label", w.add)
end

local function draw(ui: any, model: any)
	m, w = model, model.words
	ui.attr("card", "aria-label", w.title)
	ui.attr("close", "title", w.close)
	ui.text("head:repo:label", w.repository)
	ui.text("head:repo:value", m.name or "")
	ui.attr("head:repo", "title", m.name or "")
	ui.text("head:branch:label", w.branch)
	ui.text("head:branch:value", m.branch or "")
	ui.attr("head:branch", "title", m.branch or "")
	ui.classes("empty", if m.empty then "empty" else "gone")
	ui.text("empty:text", w.empty)
	ui.text("empty:add", w.add)
	ui.classes("main", if m.empty then "gone" else "main")
	ui.classes("side", if m.empty then "gone" else "side")
	ui.classes("head:sync", if m.empty then "gone" elseif m.sync.off then "cell off" else "cell")
	if m.empty then
		return
	end
	ui.classes("head:sync:icon", if m.sync.busy then "spin" else "glyph")
	ui.svg("head:sync:icon", ICONS[m.sync.kind])
	ui.text("head:sync:label", m.sync.label)
	ui.text("head:sync:value", m.sync.hint)
	ui.classes("head:sync:value", if m.sync.hint ~= "" then "label" else "gone")
	ui.text("head:sync:count", m.sync.count)
	ui.classes("head:sync:count", if m.sync.count ~= "" then "count" else "gone")

	local past = m.tab == "history"
	ui.text("tab:changes:name", w.changes)
	ui.text("tab:changes:count", m.files)
	ui.text("tab:history:name", w.history)
	ui.classes("tab:changes", if past then "tab" else "tab on")
	ui.classes("tab:history", if past then "tab on" else "tab")
	ui.classes("changes", if past then "gone" else "pane")
	ui.classes("history", if past then "pane" else "gone")
	draw_changes(ui)
	if past then
		draw_history(ui)
	end
	draw_commit(ui)

	local folder, name = string.match(m.path or "", "^(.*/)([^/]+/?)$")
	ui.text("view:folder", folder or "")
	ui.text("view:name", name or m.path or "")
	ui.classes("view:head", if m.path then "file-head" else "gone")
	ui.text("view:note", m.note or "")
	ui.classes("view:note", if m.note then "none" else "gone")
	ui.classes("diff", if m.path and m.nativeLeaves.diff.text ~= "" then "diff" else "gone")
	draw_picker(ui)
	branches.draw(ui, m, w)
	ui.classes("head:branch", if branches.open then "cell open" else "cell")
	ask.draw(ui, m.ask, w)
end

local function show_repos(ui: any, on: boolean)
	branches.close(ui)
	open = on
	-- A field given the text it was given before keeps what is typed.
	ui.field("q", query)
	ui.field("q", "")
	query = ""
	draw_picker(ui)
	ui.focus(if on then "q" else "card")
end

local function show_branches(ui: any, purpose: string, commit: string?)
	if open then
		show_repos(ui, false)
	end
	branches.show(ui, purpose, commit)
end

local function named(text: string, name: string): string
	return (string.gsub(text, "%%s", function()
		return name
	end))
end

local function commit_menu(row: any): { any }
	local id, off = row.id, m.locked
	local rows: { any } = {
		{ id = "reset=" .. id, label = w.reset, disabled = off or not row.reset },
		{ id = "checkout=" .. id, label = w.checkout, disabled = off },
		{ id = "move=" .. id, label = w.reorder, disabled = off or not row.move },
		{ id = "revert=" .. id, label = w.revert, disabled = off or not row.here },
		"-",
		{ id = "branch_at=" .. id, label = w.branch_at, disabled = off },
		{ id = "tag=" .. id, label = w.tag, disabled = off },
		{ id = "to=" .. id, label = w.cherry, disabled = off },
	}
	local tags = if row.tags ~= "" then string.split(row.tags, "\n") else {}
	for i, tag in tags do
		if i <= 5 then
			table.insert(rows, { id = "tag_push=" .. tag, label = named(w.tag_push, tag), disabled = off })
			table.insert(rows, { id = "tag_delete=" .. tag, label = named(w.tag_delete, tag), disabled = off })
		end
	end
	for _, more: any in {
		"-",
		{ id = "copy=" .. id, label = w.copy },
		{ id = "copy=" .. table.concat(tags, " "), label = w.copy_tag, disabled = #tags == 0 },
		{ id = "web=" .. id, label = w.web, disabled = not m.web or row.own },
	} do
		table.insert(rows, more)
	end
	return rows
end

local function file_menu(row: any, changed: boolean): { any }
	local path = row.path
	local kind = string.match(path, "[^/]%.([^./]+)$")
	local gone = row.state == "deleted" or row.state == "D"
	local rows: { any } = {}
	if changed then
		rows = {
			{ id = "discard=" .. path, label = w.discard, disabled = m.locked or not m.changes.can_discard },
			"-",
			{ id = "ignore=" .. path, label = w.ignore, disabled = row.name == ".gitignore" },
		}
		if kind then
			table.insert(rows, { id = "ignore_type=" .. kind, label = named(w.ignore_type, kind) })
		end
		table.insert(rows, "-")
	end
	table.insert(rows, { id = "copy_path=" .. path, label = w.copy_path })
	table.insert(rows, { id = "copy_relative=" .. path, label = w.copy_relative })
	table.insert(rows, "-")
	table.insert(rows, { id = "reveal=" .. path, label = w.reveal })
	if m.code then
		table.insert(rows, { id = "edit=" .. path, label = w.edit, disabled = gone })
	end
	table.insert(rows, { id = "open_default=" .. path, label = w.open_default, disabled = gone or row.runs })
	return rows
end

local function move_to(ui: any, to: number)
	local move = moving
	if move then
		move.to = math.clamp(to, 1, movable())
		draw_history(ui)
		ui.scroll_into_view("c" .. move.to, "nearest")
	end
end

local function end_move(ui: any, apply: boolean)
	local move = moving
	moving = nil
	draw_history(ui)
	if move and apply and move.from ~= move.to then
		ui.send("card", "reorder", `{move.from} {move.to}`)
	end
end

local function menu_answer(ui: any, answer: string)
	local what, value = string.match(answer, "^([%a_]+)=(.*)$")
	if what == "move" then
		for i, row in m.commits or {} do
			if row.id == value then
				moving = { id = row.id, from = i, to = i }
				draw_history(ui)
				ui.focus("clist")
			end
		end
	elseif what == "to" then
		show_branches(ui, "cherry", value)
	elseif what then
		ui.send("card", what, value :: string)
	end
end

-- Up or down from the row picked.
local function step(ui: any, prefix: string, by: number)
	if prefix == "c" and moving then
		move_to(ui, moving.to + by)
		return
	end
	local rows = kit.rows[prefix] or {}
	for i, row in rows do
		if (if prefix == "c" then row.on else row.on_view) then
			local to = rows[i + by]
			if to then
				ui.focus(prefix .. (i + by))
				ui.scroll_into_view(prefix .. (i + by), "nearest")
				ui.send("card", if prefix == "c" then "commit" else "file", if prefix == "c" then to.id else to.path)
			end
			return
		end
	end
end

-- A commit let go of in the list; `value` says which one and before which row.
local function dropped(ui: any, value: string)
	local from, before = string.match(value, "^move:c(%d+)\t%d+\t(.*)$")
	if not from then
		return
	end
	local at = tonumber(from) :: number
	local next = tonumber(string.match(before :: string, "^c(%d+)$") or "") or #(m.commits or {}) + 1
	local to = if next > at then next - 1 else next
	if to ~= at then
		ui.send("card", "reorder", `{at} {to}`)
	end
end

local function drag_border(ui: any, ev: any)
	local name = string.match(ev.key, "^track:(%a+)$") :: string
	if ev.ev == "pointerdown" then
		held = if ev.button == "primary" then name else nil
	elseif ev.ev == "dblclick" then
		ui.send("card", "width_done", name .. " 0")
	elseif held == name then
		ui.send("card", if ev.ev == "pointermove" then "width" else "width_done", `{name} {math.max(1, math.round(ev.x))}`)
		if ev.ev ~= "pointermove" then
			held = nil
		end
	end
	for _, column in COLUMNS do
		ui.classes("grip:" .. column, if held == column then "grip held" else "grip")
	end
end

local function cell(ui: any, key: string)
	part(ui, "head", key, "cell", "button")
	part(ui, key, key .. ":icon", "glyph")
	part(ui, key, key .. ":text", "stack")
	part(ui, key, key .. ":count", "gone")
	ui.bind(key, "click")
end

local function track(ui: any, parent: string, name: string)
	part(ui, parent, "track:" .. name, "track", "div")
	part(ui, "track:" .. name, "grip:" .. name, "grip", "div")
	for _, event in { "pointerdown", "pointermove", "pointerup", "pointercancel", "dblclick" } do
		ui.bind("track:" .. name, event)
	end
end

local function button(ui: any, parent: string, key: string, class: string)
	part(ui, parent, key, class, "button")
	ui.bind(key, "click")
end

local clicks: { [string]: (ui: any) -> () } = {
	close = function(ui)
		ui.send("card", "close", "")
	end,
	["head:repo"] = function(ui)
		show_repos(ui, not open)
	end,
	["head:branch"] = function(ui)
		if branches.open then
			branches.close(ui)
			ui.classes("head:branch", "cell")
		else
			show_branches(ui, "switch")
			ui.classes("head:branch", "cell open")
		end
	end,
	["head:sync"] = function(ui)
		if not m.sync.off then
			ui.send("card", "sync", m.sync.kind)
		end
	end,
	make = function(ui)
		show_repos(ui, false)
		ui.send("card", "add", "")
	end,
	["empty:add"] = function(ui)
		ui.send("card", "add", "")
	end,
	["tab:changes"] = function(ui)
		ui.send("card", "tab", "changes")
	end,
	["tab:history"] = function(ui)
		ui.send("card", "tab", "history")
	end,
	all = function(ui)
		ui.send("card", if m.changes.list.all == "true" then "untick" else "tick", "")
	end,
	how = function(ui)
		ui.menu("how", { { id = "land=push", label = w.push }, { id = "land=plain", label = w.plain } })
	end,
	undo = function(ui)
		ui.send("card", m.changes.last.event, "")
	end,
	abort = function(ui)
		ui.send("card", "abort", "")
	end,
	["detail:sha"] = function(ui)
		ui.send("card", "copy", m.commit.id)
	end,
	["versus:name"] = function(ui)
		show_branches(ui, "compare")
	end,
	["versus:end"] = function(ui)
		ui.send("card", "compare", "")
	end,
	["versus:merge"] = function(ui)
		ui.send("card", "merge", m.against.branch)
	end,
	["side:behind"] = function(ui)
		ui.send("card", "side", "behind")
	end,
	["side:ahead"] = function(ui)
		ui.send("card", "side", "ahead")
	end,
	["strip:up"] = function(ui)
		step(ui, "c", -1)
	end,
	["strip:down"] = function(ui)
		step(ui, "c", 1)
	end,
	["strip:cancel"] = function(ui)
		end_move(ui, false)
	end,
	["strip:apply"] = function(ui)
		end_move(ui, true)
	end,
}

local shortcuts: { [string]: (ui: any, key: string) -> () } = {
	submit = function(ui)
		ui.send("card", "submit", "")
	end,
	leave = function(ui)
		show_repos(ui, false)
	end,
	first = function(ui)
		local first = (kit.rows.p or {})[1]
		if first then
			show_repos(ui, false)
			ui.send("card", "repo", first.id)
		end
	end,
	up = function(ui, key)
		step(ui, string.sub(key, 1, 1), -1)
	end,
	down = function(ui, key)
		step(ui, string.sub(key, 1, 1), 1)
	end,
	apply = function(ui)
		if moving then
			end_move(ui, true)
		end
	end,
	stay = function(ui)
		if moving then
			end_move(ui, false)
		else
			ui.send("card", "close", "")
		end
	end,
}

return {
	mount = function(ui: any, model: any)
		kit.rows, open, query, root, round, moving, held = {}, false, "", "", 0, nil, nil
		part(ui, "", "scrim", "scrim", "div")
		part(ui, "scrim", "card", "card", "div")
		ui.attr("card", "role", "dialog")
		ui.attr("card", "tabindex", "-1")

		part(ui, "card", "head", "head", "div")
		for _, name in { "repo", "branch" } do
			local key = "head:" .. name
			cell(ui, key)
			part(ui, key .. ":text", key .. ":label", "label")
			part(ui, key .. ":text", key .. ":value", "value")
			part(ui, key, key .. ":more", "glyph")
			ui.svg(key .. ":more", form.MORE)
		end
		ui.icon("head:repo:icon", "folder")
		ui.icon("head:branch:icon", "branch")
		cell(ui, "head:sync")
		part(ui, "head:sync:text", "head:sync:label", "value")
		part(ui, "head:sync:text", "head:sync:value", "label")
		part(ui, "head", "gap0", "gap")
		button(ui, "head", "close", "close")
		ui.icon("close", "x")

		part(ui, "card", "room", "room", "div")
		part(ui, "room", "side", "side", "div")
		part(ui, "side", "tabs", "tabs", "div")
		for _, name in { "changes", "history" } do
			local key = "tab:" .. name
			button(ui, "tabs", key, "tab")
			ui.el(key .. ":name", key, "span")
		end
		part(ui, "tab:changes", "tab:changes:count", "count")

		ui.el("changes", "side", "div")
		part(ui, "changes", "all", "all", "div")
		ui.attr("all", "role", "checkbox")
		ui.el("all:box", "all", "span")
		part(ui, "all", "all:name", "stack")
		ui.el("all:count", "all", "span")
		ui.bind("all", "click")
		ui.bind("all", "contextmenu")
		part(ui, "changes", "flist", "list", "div")
		ui.el("frest", "flist", "div")
		ui.el("clean", "flist", "div")
		ui.el("note", "changes", "div")
		part(ui, "note", "note:text", "stack")
		button(ui, "note", "abort", "quiet")
		ui.el("form", "changes", "div")
		form.fields(ui, "form")
		form.foot(ui, "form")
		button(ui, "foot", "how", "how")
		ui.svg("how", form.MORE)
		ui.el("last", "changes", "div")
		part(ui, "last", "last:text", "stack")
		part(ui, "last:text", "last:when", "label")
		part(ui, "last:text", "last:subject", "value")
		button(ui, "last", "undo", "quiet")

		ui.el("history", "side", "div")
		part(ui, "history", "versus", "versus", "div")
		part(ui, "versus", "versus:icon", "glyph")
		ui.icon("versus:icon", "branch")
		button(ui, "versus", "versus:name", "folder")
		button(ui, "versus", "versus:end", "close")
		ui.icon("versus:end", "x")
		part(ui, "history", "sides", "tabs", "div")
		button(ui, "sides", "side:behind", "tab")
		button(ui, "sides", "side:ahead", "tab")
		part(ui, "history", "strip", "gone", "div")
		part(ui, "strip", "strip:name", "stack")
		for _, name in { "up", "down" } do
			button(ui, "strip", "strip:" .. name, "close")
			ui.svg("strip:" .. name, ICONS[name])
		end
		button(ui, "strip", "strip:cancel", "quiet")
		button(ui, "strip", "strip:apply", "go")
		part(ui, "history", "clist", "list", "div")
		ui.attr("clist", "tabindex", "-1")
		ui.attr("clist", "data-drop-accept", "move:")
		ui.el("uncommitted", "clist", "div")
		ui.bind("clist", "scroll")
		ui.bind("clist", "drop")
		part(ui, "history", "versus:foot", "fold-foot", "div")
		button(ui, "versus:foot", "versus:merge", "wide")
		part(ui, "versus:merge", "versus:merge:icon", "glyph")
		ui.svg("versus:merge:icon", ICONS.merge)
		part(ui, "versus:merge", "versus:merge:name", "name")

		ui.el("picker", "side", "div")
		part(ui, "picker", "q", "field", "input")
		ui.bind("q", "input")
		ui.shortcut("q", "enter", "first")
		ui.shortcut("picker", "escape", "leave")
		part(ui, "picker", "plist", "list", "div")
		button(ui, "picker", "make", "make")
		part(ui, "make", "make:icon", "glyph")
		ui.icon("make:icon", "folder-plus")
		ui.el("make:label", "make", "span")

		part(ui, "room", "main", "main", "div")
		part(ui, "main", "detail", "detail", "div")
		part(ui, "detail", "detail:subject", "title", "div")
		part(ui, "detail", "detail:body", "text", "div")
		part(ui, "detail", "facts", "facts", "div")
		part(ui, "facts", "detail:by", "who")
		part(ui, "facts", "detail:when", "label")
		button(ui, "facts", "detail:sha", "sha")
		part(ui, "facts", "gap1", "gap")
		part(ui, "facts", "detail:added", "added")
		part(ui, "facts", "detail:removed", "removed")
		part(ui, "main", "split", "split", "div")
		part(ui, "split", "files", "files", "div")
		part(ui, "files", "files:count", "file-head", "div")
		part(ui, "files", "hlist", "list", "div")
		ui.el("hrest", "hlist", "div")
		part(ui, "split", "view", "view", "div")
		part(ui, "view", "view:head", "file-head", "div")
		part(ui, "view:head", "view:folder", "folder")
		part(ui, "view:head", "view:name", "name")
		ui.el("view:note", "view", "div")
		part(ui, "view", "diff", "diff", "div")
		ui.embed("diff", "native", "diff")
		track(ui, "split", "list")

		part(ui, "room", "empty", "empty", "div")
		ui.el("empty:text", "empty", "div")
		button(ui, "empty", "empty:add", "go")
		track(ui, "room", "side")
		branches.mount(ui, "room")
		ask.mount(ui)

		for _, key in { "flist", "clist", "hlist" } do
			ui.shortcut(key, "up", "up")
			ui.shortcut(key, "down", "down")
		end
		ui.shortcut("clist", "enter", "apply")
		ui.shortcut("history", "escape", "stay")
		shade.bind(ui)
		draw(ui, model)
		ui.layer("scrim", "modal", { trap = "modal", focus = "card" })
	end,
	update = draw,
	event = function(ui: any, ev: any)
		local key = ev.key
		local file = kit.row(key, "f") or kit.row(key, "h")
		local commit, place = kit.row(key, "c"), kit.row(key, "p")
		if form.event(ui, ev) or ask.event(ui, ev) then
			return
		elseif shade.clicked(ev) then
			ui.send("card", "close", "")
		elseif branches.event(ui, ev) then
			ui.classes("head:branch", if branches.open then "cell open" else "cell")
		elseif ev.ev == "input" then
			query = ev.value
			draw_picker(ui)
		elseif ev.ev == "scroll" then
			if m.more and ev.scrollHeight - ev.clientHeight - ev.scrollTop < 400 then
				ui.send("card", "more", "")
			end
		elseif ev.ev == "drop" then
			dropped(ui, ev.value)
		elseif string.sub(key, 1, 6) == "track:" then
			drag_border(ui, ev)
		elseif ev.ev == "shortcut" then
			shortcuts[ev.value](ui, key)
		elseif ev.ev == "menu" then
			menu_answer(ui, ev.value)
		elseif ev.ev == "contextmenu" then
			if commit and not moving then
				ui.send("card", "commit", commit.id)
				kit.menu(ui, ev, commit_menu(commit))
			elseif file then
				ui.send("card", "file", file.path)
				kit.menu(ui, ev, file_menu(file, string.sub(key, 1, 1) == "f"))
			elseif place then
				kit.menu(ui, ev, { { id = "forget=" .. place.id, label = w.remove } })
			elseif key == "all" then
				kit.menu(ui, ev, {
					{ id = "discard=", label = w.discard_all, disabled = m.locked or not m.changes.can_discard },
				})
			end
		elseif ev.ev ~= "click" then
			return
		elseif clicks[key] then
			clicks[key](ui)
		elseif file and string.find(key, ":tick", 1, true) then
			ui.send("card", if file.on then "untick" else "tick", file.path)
		elseif place then
			show_repos(ui, false)
			ui.send("card", "repo", place.id)
		elseif commit and not moving then
			ui.focus(key)
			ui.send("card", "commit", commit.id)
		elseif file and ev.target ~= key .. ":tick" and ev.target ~= key .. ":tick:box" then
			ui.focus(key)
			ui.send("card", "file", file.path)
		end
	end,
}
