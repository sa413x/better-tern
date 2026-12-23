--!strict
-- The border of the Files pane on the right. The track ends where the pane does and is `TRACK` px wide, so a
-- pointer's place in it tells the pane's width.
local TRACK = 600 -- as in `styles/place.css`

local held = false

return {
	mount = function(ui: any)
		ui.el("track", "", "div")
		ui.classes("track", "bt-grip")
		ui.el("grip", "track", "div")
		ui.classes("grip", "grip")
		for _, event in { "pointerdown", "pointermove", "pointerup", "pointercancel", "dblclick" } do
			ui.bind("track", event)
		end
	end,
	event = function(ui: any, ev: any)
		if ev.ev == "dblclick" then
			ui.send("track", "reset", "")
		elseif ev.ev == "pointerdown" then
			held = ev.button == "primary"
		elseif not held then
			return
		elseif ev.ev == "pointermove" then
			ui.send("track", "width", tostring(math.round(TRACK - ev.x)))
		else
			held = false
			ui.send("track", if ev.ev == "pointerup" then "done" else "cancel", "")
		end
		ui.classes("grip", if held then "grip held" else "grip")
	end,
}
