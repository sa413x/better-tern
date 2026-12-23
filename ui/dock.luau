--!strict
local DIFF = '<svg viewBox="0 0 16 16" fill="none" stroke="currentColor" stroke-width="1.4" stroke-linecap="round" stroke-linejoin="round"><path d="M3.5 2.5h6l3 3v8h-9z"/><path d="M8 5.8v3.4M6.3 7.5h3.4M6.3 11.3h3.4"/></svg>'
local PUSH = '<svg viewBox="0 0 16 16" fill="none" stroke="currentColor" stroke-width="1.4" stroke-linecap="round" stroke-linejoin="round"><path d="M8 13V3.5M4.5 7 8 3.5 11.5 7"/></svg>'

type Model = {
	added: string, removed: string, dirty: boolean, changes: string, action: string, busy: boolean, hint: string,
}

local function draw(ui: any, m: Model)
	ui.classes("changes", if m.dirty then "part" else "part gone")
	ui.classes("rule", if m.dirty then "rule" else "rule gone")
	ui.attr("changes", "title", m.changes)
	ui.text("added", m.added)
	ui.text("removed", m.removed)
	ui.text("label", m.action)
	ui.attr("commit", "title", m.hint)
	ui.classes("commit", if m.busy then "part busy" else "part")
	ui.attr("commit", "aria-disabled", tostring(m.busy))
end

return {
	mount = function(ui: any, m: Model)
		ui.el("dock", "", "div")
		ui.classes("dock", "gd-dock")
		-- Not button elements: a press would take the keys from the terminal, and after Escape in the
		-- message field Space would open it again.
		ui.el("changes", "dock", "div")
		ui.attr("changes", "role", "button")
		ui.el("diff", "changes", "span")
		ui.classes("diff", "icon")
		ui.svg("diff", DIFF)
		ui.el("added", "changes", "span")
		ui.classes("added", "added")
		ui.el("removed", "changes", "span")
		ui.classes("removed", "removed")
		ui.el("rule", "dock", "span")
		ui.el("commit", "dock", "div")
		ui.attr("commit", "role", "button")
		ui.el("push", "commit", "span")
		ui.classes("push", "icon")
		ui.svg("push", PUSH)
		ui.el("label", "commit", "span")
		ui.bind("changes", "click")
		ui.bind("commit", "click")
		draw(ui, m)
	end,
	update = draw,
}
