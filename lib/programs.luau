--!strict
-- Files handed to the programs of the computer.
local projects = require("./projects")

local OS = tern.runtime.os

local programs = {
	-- What the system calls the program its folders are shown in.
	manager = if OS == "windows" then "windows" elseif OS == "macos" then "mac" else "other",
}

-- Runs a program that may stay open; what it says is nobody's business.
local function start(argv: { string }, cx: any)
	local ok, why = pcall(tern.process.run, argv, {}, function() end)
	if not ok then
		cx:toast("error", tostring(why))
	end
end

function programs.open(path: string, cx: any)
	start({ if OS == "windows" then "explorer.exe" elseif OS == "macos" then "open" else "xdg-open", projects.native(path) }, cx)
end

function programs.reveal(path: string, cx: any)
	if OS == "windows" and tern.fs.exists(path) then
		-- As one argument, quoted for its spaces, Explorer wouldn't know it.
		start({ "explorer.exe", "/select,", projects.native(path) }, cx)
	elseif OS == "macos" and tern.fs.exists(path) then
		start({ "open", "-R", path }, cx)
	else
		programs.open(projects.parent(path) or path, cx)
	end
end

-- A file the system would run rather than show.
function programs.runs(path: string): boolean
	local kind = string.lower(string.match(path, "%.([^./]+)$") or "")
	return kind == "exe" or kind == "cmd" or kind == "bat" or kind == "com" or kind == "ps1" or kind == "sh" or kind == "command"
end

local code: string? = nil -- the command of Visual Studio Code; empty when it isn't here

function programs.code(): string?
	if not code then
		code = ""
		local name = if OS == "windows" then "/code.cmd" else "/code"
		local places = string.split(tern.getenv("PATH") or "", if OS == "windows" then ";" else ":")
		table.insert(places, (tern.getenv("LOCALAPPDATA") or "") .. "/Programs/Microsoft VS Code/bin")
		table.insert(places, "/Applications/Visual Studio Code.app/Contents/Resources/app/bin")
		for _, place in places do
			if place ~= "" and tern.fs.exists(place .. name) then
				code = place .. name
				break
			end
		end
	end
	return if code ~= "" then code else nil
end

function programs.edit(path: string, cx: any)
	local command = programs.code()
	if command then
		start({ command, projects.native(path) }, cx)
	end
end

return programs
