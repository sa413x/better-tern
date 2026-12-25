--!strict
-- What the user chose in the settings dialog. Only choices that differ from the defaults are stored.
local DEFAULTS: { [string]: any } = {
	agent = "omp", -- opens a new project
	agy_free = true, -- agy acts without asking
	group = true, -- tabs move to their project by themselves
	writer = "tab", -- of a message left empty: the tab's agent, or always the one named
	language = "log", -- of a written message: that of the recent commits, or a language tag
	conventional = false, -- written messages follow Conventional Commits, whatever the recent ones do
	details = true, -- a written message may say more below its subject
	preview = true, -- a written message waits for a look before it is committed
	push = true, -- after each commit
	ask_discard = true, -- before files go back to the last commit
	files_right = false, -- the Files pane's side
	updates = true, -- asks GitHub for a newer version once a day
}

local settings = {}

function settings.get(name: string): any
	local chosen = (tern.kv.get("settings") or {})[name]
	return if chosen == nil then DEFAULTS[name] else chosen
end

function settings.set(name: string, value: any)
	local chosen = tern.kv.get("settings") or {}
	chosen[name] = if value == DEFAULTS[name] then nil else value
	tern.kv.set("settings", if next(chosen) then chosen else nil)
end

return settings
