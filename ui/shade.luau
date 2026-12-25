--!strict
-- The shade behind a dialog. It closes the dialog only when a press began on it too: letting go of the
-- button there after marking text in a field is no click beside the dialog.
local shade = {}

local pressed = false

function shade.bind(ui: any)
	pressed = false
	ui.bind("scrim", "pointerdown")
	ui.bind("scrim", "click")
end

-- Whether the event is a click beside the dialog.
function shade.clicked(ev: any): boolean
	if ev.key ~= "scrim" then
		return false
	elseif ev.ev == "pointerdown" then
		pressed = ev.target == "scrim"
		return false
	end
	return ev.ev == "click" and pressed and ev.target == "scrim"
end

return shade
