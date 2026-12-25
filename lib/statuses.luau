--!strict
-- How many files are changed and commits wait in each repository of the Git panel's list.
local run = require("./run").run

export type Status = { branch: string, files: number, ahead: number, behind: number }

local AT_ONCE = 4 -- repositories read side by side
-- All are reread at least this often while they are watched, and rest twenty times as long as that took.
local REST_MS = 10000

local statuses = {
	known = {} :: { [string]: Status }, -- by root
	changed = (nil :: any) :: () -> (), -- the panel's part
	watched = (nil :: any) :: () -> { string }?, -- the roots to go on with; the panel's part
}

local waiting: { string } = {}
local reading, started = 0, 0
local rest: any = nil

local next_read: () -> ()

local function finish(root: string, status: Status?)
	statuses.known[root] = status :: any
	reading -= 1
	next_read()
	if reading > 0 then
		return
	end
	statuses.changed()
	if rest then
		rest:cancel()
	end
	rest = tern.timer(math.max(REST_MS, (tern.now() - started) * 20), function()
		local roots = statuses.watched()
		if roots then
			statuses.read(roots)
		end
	end)
end

local function read(root: string)
	-- A look must not take the lock an agent's commit needs.
	local argv = {
		"git", "--no-optional-locks", "status", "--porcelain=v2", "--branch", "--untracked-files=all",
	}
	run(root, argv, 60000, function(result)
		if result.status ~= 0 then
			finish(root, nil)
			return
		end
		local status: Status = { branch = "", files = 0, ahead = 0, behind = 0 }
		-- Patterns that go letter by letter are too slow for the megabytes that thousands of files make.
		for _, line in string.split(result.stdout, "\n") do
			if line ~= "" and string.sub(line, 1, 1) ~= "#" then
				status.files += 1
			end
		end
		-- What is said of the branch comes first; a search for what isn't there would go through all the files.
		local top = string.sub(result.stdout, 1, 1000)
		local head = string.match(top, "# branch%.head (%S+)") or ""
		status.branch = if head == "(detached)" then "" else head
		local ahead, behind = string.match(top, "# branch%.ab %+(%d+) %-(%d+)")
		if ahead then
			status.ahead, status.behind = tonumber(ahead) :: number, tonumber(behind) :: number
		end
		if ahead or status.branch == "" then
			finish(root, status)
			return
		end
		-- A branch not pushed yet: what no branch of the remote has.
		run(root, { "git", "config", "--get", "remote.origin.url" }, 10000, function(url)
			if url.stdout == "" then
				finish(root, status)
				return
			end
			run(root, { "git", "rev-list", "--count", "HEAD", "--not", "--remotes=origin" }, 30000, function(count)
				status.ahead = tonumber(count.stdout) or 0
				finish(root, status)
			end)
		end)
	end)
end

function next_read()
	while reading < AT_ONCE and #waiting > 0 do
		reading += 1
		read(table.remove(waiting, 1) :: string)
	end
end

function statuses.read(roots: { string })
	if reading == 0 then
		started = tern.now()
	end
	for _, root in roots do
		if not table.find(waiting, root) then
			table.insert(waiting, root)
		end
	end
	next_read()
end

return statuses
