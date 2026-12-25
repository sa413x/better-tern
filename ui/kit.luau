--!strict
-- What the parts of the Git panel are drawn with.
local function line(path: string): string
	return `<svg viewBox="0 0 16 16" fill="none" stroke="currentColor" stroke-width="1.4" stroke-linecap="round" stroke-linejoin="round"><path d="{path}"/></svg>`
end

local kit = {
	rows = {} :: { [string]: { any } }, -- by list: its rows as they are shown
	icons = {
		fetch = line("M13 8a5 5 0 0 1-9 3M3 8a5 5 0 0 1 9-3M12.2 2.4V5H9.6M3.8 13.6V11h2.6"),
		pull = line("M8 3v9.5M4.5 9 8 12.5 11.5 9"),
		push = line("M8 13V3.5M4.5 7 8 3.5 11.5 7"),
		tick = line("M3.5 8.5 6.5 11.5 12.5 4.8"),
		branch = line("M10 4a6 6 0 0 0-6 6V2M12 6a2 2 0 1 0 0-4 2 2 0 0 0 0 4ZM4 14a2 2 0 1 0 0-4 2 2 0 0 0 0 4Z"),
		merge = line("M4.5 5.6v4.8M4.5 5.6a1.8 1.8 0 1 0 0-3.6 1.8 1.8 0 0 0 0 3.6ZM4.5 14a1.8 1.8 0 1 0 0-3.6 1.8 1.8 0 0 0 0 3.6ZM11.5 9.8a1.8 1.8 0 1 0 0-3.6 1.8 1.8 0 0 0 0 3.6ZM4.7 5.6C5 7.4 7 8 9.7 8"),
		request = line("M4 5.6v4.8M4 5.6A1.8 1.8 0 1 0 4 2a1.8 1.8 0 0 0 0 3.6ZM4 14a1.8 1.8 0 1 0 0-3.6A1.8 1.8 0 0 0 4 14ZM12 14a1.8 1.8 0 1 0 0-3.6 1.8 1.8 0 0 0 0 3.6ZM12 10.4V6a2 2 0 0 0-2-2H7.8M9.4 2.4 7.8 4l1.6 1.6"),
		up = line("M4.5 9.5 8 6l3.5 3.5"),
		down = line("M4.5 6.5 8 10l3.5-3.5"),
	},
}

local function same(a: any, b: any): boolean
	for name, value in a do
		if b[name] ~= value then
			return false
		end
	end
	for name in b do
		if a[name] == nil then
			return false
		end
	end
	return true
end

-- Rows are keyed by their place, so the one at a place is filled anew when it changes.
function kit.list(ui: any, name: string, rows: { any }, add: (key: string) -> (), fill: (key: string, row: any) -> ())
	local old = kit.rows[name] or {}
	for i, row in rows do
		local key = name .. i
		if not old[i] then
			add(key)
		end
		if not old[i] or not same(old[i], row) then
			fill(key, row)
		end
	end
	for i = #rows + 1, #old do
		ui.remove(name .. i)
	end
	kit.rows[name] = rows
end

function kit.clear(ui: any, name: string)
	kit.list(ui, name, {}, function() end, function() end)
end

-- The row an event came from, if it is one of the list's.
function kit.row(key: string, name: string): any
	local prefix, place = string.match(key, "^(%a)(%d+)")
	return if prefix == name then (kit.rows[name] or {})[tonumber(place) :: number] else nil
end

function kit.part(ui: any, parent: string, key: string, class: string, tag: string?)
	ui.el(key, parent, tag or "span")
	ui.classes(key, class)
end

function kit.trim(text: string): string
	return (string.gsub(text, "^%s*(.-)%s*$", "%1"))
end

-- A menu at the pointer.
function kit.menu(ui: any, ev: any, rows: { any })
	ui.menu(ev.key, rows, { x = ev.clientX, y = ev.clientY })
end

return kit
