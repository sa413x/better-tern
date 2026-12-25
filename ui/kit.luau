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
		warning = line("M8 2.2 14.4 13.4H1.6L8 2.2ZM8 6.4v3.2M8 11.5v.1"),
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

local pieces: { [string]: number } = {} -- by key: how many a text was drawn in

function kit.reset()
	kit.rows, pieces = {}, {}
end

-- A text with what is between two pairs of asterisks in bold.
function kit.rich(ui: any, key: string, text: string)
	local parts = string.split(text, "**")
	local old = pieces[key] or 0
	for i, piece in parts do
		local one = `{key}:t{i}`
		if i > old then
			ui.el(one, key, "span")
			ui.classes(one, if i % 2 == 0 then "strong" else "")
		end
		ui.text(one, piece)
	end
	for i = #parts + 1, old do
		ui.remove(`{key}:t{i}`)
	end
	pieces[key] = #parts
end

-- The rows whose name has what is typed, each group named above its first; at most `most` of them.
function kit.found(rows: { any }, query: string, most: number): { any }
	local low = string.lower(kit.trim(query))
	local shown: { any } = {}
	local group = ""
	for _, row in rows do
		if #shown < most and string.find(string.lower(row.name .. " " .. (row.words or "")), low, 1, true) then
			local one = table.clone(row)
			one.group = if row.group ~= group then row.group else ""
			group = row.group
			table.insert(shown, one)
		end
	end
	return shown
end

-- Branches as rows of `parent`; those that are `lit` stand out.
function kit.branches(ui: any, name: string, parent: string, rows: { any })
	kit.list(ui, name, rows, function(key)
		kit.part(ui, parent, key, "", "div")
		kit.part(ui, key, key .. ":group", "group", "div")
		kit.part(ui, key, key .. ":row", "pick", "div")
		ui.attr(key .. ":row", "role", "option")
		kit.part(ui, key .. ":row", key .. ":icon", "glyph")
		kit.part(ui, key .. ":row", key .. ":name", "name")
		kit.part(ui, key .. ":row", key .. ":detail", "date")
		ui.bind(key .. ":row", "click")
		ui.bind(key .. ":row", "contextmenu")
	end, function(key, row)
		ui.text(key .. ":group", row.group)
		ui.classes(key .. ":group", if row.group ~= "" then "group" else "gone")
		ui.classes(key .. ":row", if row.lit then "pick on" else "pick")
		ui.attr(key .. ":row", "title", row.name)
		-- Tern ends a program that puts an icon of its own in the place of a drawn one.
		ui.svg(key .. ":icon", if row.on then kit.icons.tick else kit.icons.branch)
		ui.text(key .. ":name", row.name)
		ui.text(key .. ":detail", row.detail)
	end)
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
