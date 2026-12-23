--!strict
-- The coding agents a project can open in, and which of them this machine has.
local projects = require("./projects")
local run = require("./run").run
local settings = require("./settings")

export type Agent = { id: string, name: string, icon: string }

local agents = {}

agents.all = {
	{ id = "omp", name = "omp", icon = "app-omp" },
	{ id = "agy", name = "Antigravity", icon = "provider-google-antigravity" },
	{ id = "claude", name = "Claude Code", icon = "app-claude" },
	{ id = "codex", name = "Codex", icon = "provider-openai" },
	{ id = "kimi", name = "Kimi", icon = "provider-kimi-code" },
} :: { Agent }

agents.installed = { omp = true } :: { [string]: boolean } -- Tern brings omp itself

-- Looks for the agents again, then calls `done`.
function agents.find(done: () -> ())
	local argv = { if tern.runtime.os == "windows" then "where.exe" else "which" }
	for _, a in agents.all do
		table.insert(argv, a.id)
	end
	run(tern.plugin.dir, argv, 10000, function(result)
		local found: { [string]: boolean } = { omp = true }
		for line in string.gmatch(result.stdout, "[^\r\n]+") do
			found[string.lower(string.match(projects.base(projects.normal(line)), "^[^.]+") or "")] = true
		end
		agents.installed = found
		done()
	end)
end

-- The one new projects open in unless another is picked.
function agents.default(): string
	local chosen = settings.get("agent")
	return if agents.installed[chosen] then chosen else "omp"
end

function agents.command(id: string): string
	return if id == "agy" and settings.get("agy_free") then "agy --dangerously-skip-permissions" else id
end

return agents
