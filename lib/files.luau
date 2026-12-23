--!strict
-- Tern's Files pane on the right of the blocks. Tern keeps it on the left and has no setting for the
-- side, so this leans on the classes of its window: `.ft` is the pane, `.tn-stage` holds the blocks, and
-- `ft-over` is set while a narrow window lays the pane over them.
local settings = require("./settings")

local WIDTH = "file_tree.width"

-- Tern gives the pane at most 45% of the window. Its border is hidden, as a drag there goes the wrong way.
local SHEET = [[
html:has(.tn-stage > .ft.on) { --bt-files: min(WIDTH, 45vw); }
html:not(.ft-over) .tn-stage:has(> .ft.on) { margin-left: 0 !important; margin-right: var(--bt-files) !important; }
.tn-stage > .ft { left: auto !important; right: calc(-1 * var(--ft-w)) !important; }
html.ft-over .tn-stage > .ft { right: 0 !important; }
.tn-stage > .ft > .ft-grip { display: none !important; }
]]

local files = { width = 0 } -- in px, as last read
local drawn = ""

-- Tern doesn't say when its width changes, so this runs again whenever something happens in the window.
function files.draw(cx: any)
	files.width = cx.settings:get(WIDTH)
	local sheet = if settings.get("files_right") then (string.gsub(SHEET, "WIDTH", `{files.width}px`)) else ""
	if sheet ~= drawn then
		drawn = sheet
		tern.css("files", sheet)
	end
end

function files.resize(cx: any, width: number)
	cx.settings:set(WIDTH, width)
	files.draw(cx)
end

return files
