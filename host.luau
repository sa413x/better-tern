--!strict
-- Tern opens an agent chat again (after a restart, or Reopen closed tab) without the options it was
-- started with. agy started to act without asking would ask from then on, so it gets its option back.
local POWERSHELL = { pwsh = true, powershell = true }
local POSIX = { sh = true, bash = true, zsh = true, dash = true, ksh = true, fish = true }

-- The command to run instead of Tern's `command`, which ends in ` acp`. Tern puts `--resume` and the
-- session after it in its own spelling, which agy's options don't go with, so the command names the
-- session itself and what follows is left as arguments nobody reads.
local function free(command: string, shell: string, id: string): string?
	local own = `{command} --typed=agy --dangerously-skip-permissions --resume {id}`
	if POWERSHELL[shell] then
		return "& { " .. own .. " }"
	elseif POSIX[shell] then
		return "sh -c '" .. string.gsub("exec " .. own, "'", "'\\''") .. "' tern"
	end
	return nil
end

tern.on("reopen", function(ev): string?
	local id = string.match(ev.session, "^agy:([%x-]+)$")
	-- A fork starts a session of its own, which agy has no option for.
	if ev.agent ~= "acp" or ev.how == "fork" or not id or not string.match(ev.command, " acp$") then
		return nil
	elseif not string.find((ev.line or "") .. " ", "%-%-dangerously%-skip%-permissions%s") then
		return nil
	end
	local name = string.match(string.lower(ev.shell), "([^/\\]+)$") or ""
	return free(ev.command, (string.gsub(name, "%.exe$", "")), id)
end)
