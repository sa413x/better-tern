--!strict
-- What git says about the repository of the focused pane.
local index = require("./index")
local projects = require("./projects")
local process = require("./run")
local run = process.run

export type Repo = {
	root: string, branch: string?, upstream: string?, operation: string?, ahead: number, behind: number,
	added: number, removed: number, files: number, staged: number, conflicts: number,
	head: string?, -- the last commit, if there is one
	status: any, -- git's lists of files, as Tern gives them
	changes: { index.Change }?, -- made of them once a card shows them
}

-- Git is reread at least this often, and rests twenty times as long as a read took.
local REST_MS = 10000
-- Asking the remote in the background may not put a sign-in on the screen.
local QUIET = { GCM_INTERACTIVE = "never", SSH_ASKPASS_REQUIRE = "never" }

local repo = {
	shown = nil :: Repo?,
	changed = (nil :: any) :: () -> (), -- the window's part
	place = (nil :: any) :: (info: any) -> string, -- the directory to look at, given the focused pane; the window's part
}

local read_id = 0
local reading: string? = nil
local missed = false -- something happened during the read under way
local rest: any = nil
local fetched: { [string]: number } = {} -- by root: when its remote was last asked
local heard: { [string]: number } = {} -- by root: when it last answered
type Remote = { exists: boolean, web: string?, default: string? } -- `web` is its page on GitHub
local remotes: { [string]: Remote } = {} -- by root and upstream

function repo.changes(r: Repo): { index.Change }
	local changes = r.changes or index.changes(r.status)
	r.changes = changes
	return changes
end

local function sum(files: { any }, side: string): (number, number)
	local added, removed = 0, 0
	for _, file in files do
		local stat = file[side]
		if stat then
			added += stat[1]
			removed += stat[2]
		end
	end
	return added, removed
end

-- Asks the remote of `root` for news; `quiet` when nobody waits for it. Tern and other programs ask on their
-- own at any moment, so `FETCH_HEAD`, which all of them add to, is neither written nor read here: with two
-- answers in it a `git pull` sees two branches to merge.
function repo.ask(root: string, quiet: boolean, done: (process.Result, any) -> ())
	local function try(again: boolean)
		run(root, { "git", "fetch", "-q", "--no-write-fetch-head" }, 600000, function(result, cx)
			local raced = string.find(result.stderr, "cannot lock ref", 1, true)
				or string.find(result.stderr, "incorrect old value", 1, true)
			if result.status ~= 0 and raced and again then
				-- Another program has just moved the same branch.
				try(false)
				return
			elseif result.status == 0 then
				fetched[root], heard[root] = tern.now(), tern.now()
			end
			done(result, cx)
		end, if quiet then { env = QUIET } else nil)
	end
	try(true)
end

-- Learns of new commits as often as Tern's own setting for that says.
local function fetch(root: string, cx: any)
	local minutes, last = cx.settings:get("git.auto_fetch_minutes"), fetched[root]
	if minutes <= 0 or (last and tern.now() - last < minutes * 60000) then
		return
	end
	fetched[root] = tern.now()
	repo.ask(root, true, function(result, cx)
		if result.status == 0 then
			repo.reread(cx)
		end
	end)
end

-- How many seconds ago the remote answered; nil when it hasn't since the plugin started.
function repo.age(root: string): number?
	return if heard[root] then (tern.now() - heard[root]) / 1000 else nil
end

local function remote_of(root: string, upstream: string?): Remote
	local key = root .. "\n" .. (upstream or "")
	local known = remotes[key]
	if not known then
		known = { exists = false, web = nil, default = nil }
		remotes[key] = known
		run(root, { "git", "config", "--get", "remote.origin.url" }, 10000, function(url, cx)
			known.exists = url.stdout ~= ""
			local name = string.match(url.stdout, "github%.com:%d+/([^/%s]+/[^/%s]+)")
				or string.match(url.stdout, "github%.com[:/]([^/%s]+/[^/%s]+)")
			known.web = name and "https://github.com/" .. string.gsub(name, "%.git$", "")
			if known.exists and not upstream then
				repo.reread(cx) -- its commits can be counted now
			else
				repo.changed()
			end
		end)
		run(root, { "git", "symbolic-ref", "--short", "refs/remotes/origin/HEAD" }, 10000, function(head)
			known.default = string.match(head.stdout, "^origin/(%S+)")
			repo.changed()
		end)
	end
	return known
end

function repo.has_remote(r: Repo): boolean
	return r.upstream ~= nil or remote_of(r.root, nil).exists
end

-- Whether the last commit is only here, as far as is known: `commit.undo` asks git again.
function repo.has_own_commit(r: Repo): boolean
	return r.ahead > 0 or (r.head ~= nil and not repo.has_remote(r))
end

-- The branch a pull request from `r` would go to; nil on that branch itself and away from GitHub.
function repo.base(r: Repo): string?
	local remote = remote_of(r.root, r.upstream)
	if not remote.web or not r.branch then
		return nil
	elseif remote.default then
		return if r.branch ~= remote.default then remote.default else nil
	end
	return if r.branch ~= "main" and r.branch ~= "master" then "main" else nil
end

-- The page of the repository on GitHub, if it is there.
function repo.web(r: Repo): string?
	return remote_of(r.root, r.upstream).web
end

-- The branch the others start from, as far as the remote says.
function repo.default(r: Repo): string?
	return remote_of(r.root, r.upstream).default
end

local function finish(id: number, started: number, found: Repo?, cx: any)
	if id ~= read_id then
		return
	end
	reading = nil
	repo.shown = found
	repo.changed()
	if missed and cx then
		repo.refresh(cx)
		return
	end
	rest = tern.timer(math.max(REST_MS, (tern.now() - started) * 20), repo.refresh)
	if found and found.upstream and cx then
		fetch(found.root, cx)
	end
end

function repo.refresh(cx: any)
	local pane = cx.session:focused()
	local info = pane and cx.session:pane(pane)
	-- A page or a note beside the project has no directory: stay with the repository shown.
	local place = repo.place(info)
	local at = if place ~= "" then projects.normal(place) else repo.shown and repo.shown.root
	if not at then
		return
	elseif reading == at then
		missed = true
		return
	end
	missed = false
	if rest then
		rest:cancel()
	end
	read_id += 1
	reading = at
	local id, started = read_id, tern.now()
	cx.git:repo(at):next(function(found, err, cx)
		if err or not cx then
			finish(id, started, nil, cx)
			return
		end
		cx.git:status(found):next(function(status, err, cx)
			if err then
				finish(id, started, nil, cx)
				return
			end
			local a1, r1 = sum(status.staged, "staged_stat")
			local a2, r2 = sum(status.unstaged, "unstaged_stat")
			local both = 0
			for _, file in status.staged do
				both += if file.unstaged then 1 else 0
			end
			local read: Repo = {
				root = found.root,
				branch = found.branch,
				upstream = found.upstream,
				operation = found.operation,
				ahead = found.ahead,
				behind = found.behind,
				added = a1 + a2,
				removed = r1 + r2,
				files = #status.staged + #status.unstaged + #status.conflicts - both,
				staged = #status.staged,
				conflicts = #status.conflicts,
				head = found.head,
				status = status,
				changes = nil,
			}
			if read.upstream or not read.branch or not remote_of(read.root, nil).exists then
				finish(id, started, read, cx)
				return
			end
			-- A branch not pushed yet: what no branch of the remote has.
			run(read.root, { "git", "rev-list", "--count", "HEAD", "--not", "--remotes=origin" }, 30000, function(count, cx)
				read.ahead = tonumber(count.stdout) or 0
				finish(id, started, read, cx)
			end)
		end)
	end)
end

-- After something changed the repository, whatever a read under way saw.
function repo.reread(cx: any)
	reading = nil
	repo.refresh(cx)
end

-- The remote turned out to have more than was known.
function repo.ask_again(root: string)
	fetched[root] = nil
end

return repo
