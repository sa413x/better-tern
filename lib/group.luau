--!strict
-- Moves tabs into the session of their project.
local projects = require("./projects")
local t = require("./text")

local function first(node: any): number
	while not node.pane do
		node = node[1]
	end
	return node.pane
end

-- `first(node)` already stands in the new tab; brings the rest of the tree beside it.
local function regrow(cx: any, node: any)
	if node.pane then
		return
	end
	cx.layout:move(first(node[2]), first(node[1]), node.split, { focus = false })
	regrow(cx, node[1])
	regrow(cx, node[2])
end

local function copy_ratios(cx: any, tab: number, from: any, to: any)
	if from.pane or to.pane then
		return
	end
	cx.layout:set_ratio(tab, to.id, from.ratio)
	copy_ratios(cx, tab, from[1], to[1])
	copy_ratios(cx, tab, from[2], to[2])
end

local function move_tab(cx: any, tab: any, layout: any, session: number): string?
	local root = layout.root
	local moved, why = cx.layout:move_to_new_tab(first(root), session, { focus = false })
	if not moved then
		return why or "?"
	end
	regrow(cx, root)
	copy_ratios(cx, moved, root, cx.session:layout(moved).root)
	if tab.name then
		cx.layout:name_tab(moved, tab.name)
	end
	if tab.color then
		cx.layout:color_tab(moved, tab.color)
	end
	-- Each arriving pane takes its tab's focus, and the tab is titled after the focused one.
	if layout.focus and not root.pane then
		cx.layout:focus(layout.focus)
	end
	return nil
end

local function leaves(node: any, into: { number }): { number }
	if node.pane then
		table.insert(into, node.pane)
	else
		leaves(node[1], into)
		leaves(node[2], into)
	end
	return into
end

-- The session a tab should move to: its focused pane's project, else its first pane's that has one.
-- nil leaves the tab, as one pane still in the session's own project does.
local function target(cx: any, layout: any, panes: { number }, home: string): string?
	local function name_of(pane: number): string?
		local info = cx.session:pane(pane)
		local root = info and projects.find(info.cwd)
		return root and projects.name(root)
	end
	local name = name_of(layout.focus)
	for _, pane in panes do
		local at = name_of(pane)
		if at and string.lower(at) == home then
			return nil
		end
		name = name or at
	end
	return name
end

type Run = {
	only: { [number]: boolean }?, -- panes whose tabs may move; nil for every tab
	left: { [number]: boolean }, -- sessions a tab was moved out of
	failed: { [number]: string }, -- tabs left behind, and why
	count: number,
}

local function wanted(run: Run, panes: { number }): boolean
	if not run.only then
		return true
	end
	for _, pane in panes do
		if run.only[pane] then
			return true
		end
	end
	return false
end

-- Moving a full window's tabs outlasts a handler's 500 ms budget, so each step moves one.
local function step(cx: any, run: Run)
	local homes: { [number]: string } = {}
	for _, s in cx.session:sessions() do
		-- A locked session keeps the tabs it has.
		if not s.locked then
			homes[s.id] = string.lower(s.name)
		end
	end

	local pick, pick_name, pick_layout = nil :: any, "", nil :: any
	for _, tab in cx.session:tabs() do
		local home = homes[tab.session]
		local layout = home and not run.failed[tab.id] and cx.session:layout(tab.id)
		if layout then
			local panes = leaves(layout.root, {})
			local name = wanted(run, panes) and target(cx, layout, panes, home)
			if name and #layout.floats > 0 then
				run.failed[tab.id] = t("group.floats")
			elseif name and (not pick or string.lower(name) < string.lower(pick_name)) then
				pick, pick_name, pick_layout = tab, name, layout
			end
		end
	end

	if pick then
		local shown = cx.session:focused()
		local session = cx.session:find_session(pick_name)
		local starter: number? = nil
		if not session then
			session = cx.sessions:create({ name = pick_name, cwd = pick.cwd }).id
			-- A new session opens with a shell of its own.
			for _, tab in cx.session:tabs() do
				if tab.session == session then
					starter = tab.pane
				end
			end
		end
		local why = move_tab(cx, pick, pick_layout, session)
		if why then
			run.failed[pick.id] = why
		else
			run.left[pick.session] = true
			run.count += 1
		end
		if starter then
			cx.layout:close(starter)
		end
		-- Creating a session shows it; go back before a key can land there.
		if shown and cx.session:focused() ~= shown then
			cx.layout:focus(shown)
		end
		tern.timer(0, function(later)
			step(later, run)
		end)
		return
	end

	-- Closing a session ends its parked programs too, so any parked pane keeps them all.
	local parked = false
	for _, pane in cx.session:panes() do
		parked = parked or pane.parked == true
	end
	if not parked then
		local tabs: { [number]: boolean } = {}
		for _, tab in cx.session:tabs() do
			tabs[tab.session] = true
		end
		for _, s in cx.session:sessions() do
			if run.left[s.id] and not tabs[s.id] and not s.locked then
				cx.sessions:close(s.id)
			end
		end
	end

	if run.only then
		return
	end
	local skipped, reason = 0, nil :: string?
	for _, why in run.failed do
		skipped += 1
		reason = why
	end
	if skipped > 0 then
		cx:toast("warning", t("group.skipped", { count = run.count, skipped = skipped }), reason)
	else
		cx:toast("success", t("group.moved", { count = run.count }))
	end
end

return { step = step }
