--!strict
-- The repositories an agent worked in, whatever directory its chat is open in: read from the files its
-- tools changed and the paths in its commands, as the chat shows them.
local projects = require("./projects")
local repos = require("./repos")

local WINDOWS = tern.runtime.os == "windows"
local HOME = tern.getenv("USERPROFILE") or tern.getenv("HOME") or ""

-- Reading a file somewhere is no work there.
local WORK = { edit = true, write = true, bash = true }

local END = "%s'\"`;|&<>()"

local touched = {}

local function absolute(path: string, cwd: string): string
	local clean = projects.normal(path)
	if WINDOWS then
		-- As Git Bash spells it.
		clean = string.gsub(clean, "^/(%a)/", "%1:/")
	end
	if string.sub(clean, 1, 2) == "~/" then
		return projects.normal(HOME) .. string.sub(clean, 2)
	elseif string.match(clean, if WINDOWS then "^%a:/" else "^/") then
		return clean
	end
	return `{projects.normal(cwd)}/{clean}`
end

local function from_link(link: string): string?
	local path = string.match(link, "^file://(/?.+)$")
	if not path then
		return nil
	end
	path = string.gsub(path, "%%(%x%x)", function(code)
		return string.char(tonumber(code, 16) :: number)
	end)
	-- Tern spells some with the drive twice: file://C:/C:/…
	return if WINDOWS then string.match(path :: string, "^.*(%a:/.*)$") else path
end

-- Calls `found` with each path a tool of an agent in `cwd` names.
local function paths(tool: any, cwd: string, found: (string) -> ())
	local link = type(tool.href) == "string" and from_link(tool.href)
	if link then
		found(link)
	elseif tool.targetKind == "path" and type(tool.target) == "string" then
		found(absolute((string.gsub(tool.target, ":%d[%d,-]*$", "")), cwd))
	end
	if type(tool.command) ~= "string" then
		return
	end
	local command = " " .. tool.command
	local start = if WINDOWS then "%a:[/\\]" else "/"
	for _, pattern in {
		`'({start}[^']+)'`, `"({start}[^"]+)"`, `[%s=(]({start}[^{END}]+)`, `[%s=(](~/[^{END}]+)`,
		`%f[%w]cd%s+['"]?([^{END}]+)`, if WINDOWS then `[%s=(](/%a/[^{END}]+)` else nil :: any,
	} do
		for path in string.gmatch(command, pattern) do
			found(absolute(path, cwd))
		end
	end
end

-- Puts the repositories the agent in `pane` worked in during its last messages into the list. Returns them.
function touched.read(cx: any, pane: number, messages: number): { string }
	local cwd: string? = nil
	for _, agent in cx.agents:list() do
		if agent.pane == pane then
			cwd = agent.cwd or ""
		end
	end
	if not cwd then
		return {}
	end
	local looked: { [string]: boolean }, roots: { string } = {}, {}
	local seen: { [string]: boolean } = {}
	for _, message in cx.agents:transcript(pane, { last = messages }) do
		for _, tool in message.tools do
			if WORK[string.match(tool.role or "", "(%w+)$") or ""] then
				paths(tool, cwd :: string, function(path)
					if looked[path] then
						return
					end
					looked[path] = true
					local root = projects.nearest(path)
					if root and not seen[root] then
						seen[root] = true
						table.insert(roots, root)
					end
				end)
			end
		end
	end
	for _, root in roots do
		repos.touch(root)
	end
	return roots
end

return touched
