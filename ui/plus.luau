--!strict
local function draw(ui: any, m: { label: string, title: string, busy: boolean })
	ui.attr("plus", "title", m.title)
	ui.text("label", m.label)
	ui.classes("plus", if m.busy then "plus busy" else "plus")
end

return {
	mount = function(ui: any, m: any)
		-- Not a button element: a press would take the keys from the terminal, and Space would open
		-- the dialog again after it closed. The command has a key of its own.
		ui.el("plus", "", "div")
		ui.attr("plus", "role", "button")
		ui.el("icon", "plus", "span")
		ui.classes("icon", "icon")
		ui.icon("icon", "plus")
		ui.el("label", "plus", "span")
		ui.classes("label", "label")
		ui.bind("plus", "click")
		draw(ui, m)
	end,
	update = draw,
}
