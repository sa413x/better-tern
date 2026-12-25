--!strict
-- What goes into a commit, and putting it into an index: the repository's own, or a copy to look at.
local process = require("./run")
local run = process.run

export type Change = {
	path: string, old_path: string?, staged: boolean, added: number, removed: number,
	state: string, -- "modified", "untracked", …
}

-- How the index has to change before the commit.
export type Plan = {
	all: boolean, -- takes everything uncommitted
	add: { string },
	drop: { string }, -- staged, but left out
}

local index = {}

-- Each changed file once, the staged ones first. One staged in part counts with that part, which is what
-- a commit takes of it.
function index.changes(status: any): { Change }
	local list: { Change } = {}
	local function insert(files: { any }, staged: boolean)
		for _, file in files do
			if staged or not file.staged then
				local stat = (if staged then file.staged_stat else file.unstaged_stat) or { 0, 0 }
				table.insert(list, {
					path = file.path, old_path = file.old_path, staged = staged, added = stat[1], removed = stat[2],
					state = if staged then file.staged else file.unstaged,
				})
			end
		end
	end
	insert(status.staged, true)
	insert(status.unstaged, false)
	return list
end

-- The way from what is staged to `picked`.
function index.plan(changes: { Change }, picked: (Change) -> boolean): Plan
	local plan: Plan = { all = true, add = {}, drop = {} }
	for _, change in changes do
		local on = picked(change)
		if change.staged or not on then
			plan.all = false
		end
		if on ~= change.staged then
			local list = if on then plan.add else plan.drop
			table.insert(list, change.path)
			if change.old_path then
				table.insert(list, change.old_path)
			end
		end
	end
	return plan
end

function index.is_ready(plan: Plan): boolean
	return not plan.all and #plan.add == 0 and #plan.drop == 0
end

-- Carries out the plan in the repository's index, or in the one `env` names.
function index.apply(root: string, plan: Plan, env: { [string]: string }?, done: (process.Result, any) -> ())
	local function paths(command: { string }, list: { string }, next: (process.Result, any) -> ())
		local argv = { "git", "--literal-pathspecs" }
		for _, word in command do
			table.insert(argv, word)
		end
		table.insert(argv, "--pathspec-from-file=-")
		table.insert(argv, "--pathspec-file-nul")
		run(root, argv, 300000, next, { stdin = table.concat(list, "\0") .. "\0", env = env })
	end
	local function add(result: process.Result?, cx: any)
		if result and (result.status ~= 0 or #plan.add == 0) then
			done(result, cx)
		else
			paths({ "add", "-A" }, plan.add, done)
		end
	end
	if plan.all then
		run(root, { "git", "add", "-A" }, 300000, done, { env = env })
	elseif #plan.drop > 0 then
		paths({ "reset", "-q" }, plan.drop, add)
	else
		add(nil, nil)
	end
end

local copies = 0

-- `next` gets the environment in which the plan is carried out, while the repository's own index stays
-- as it is, and a function to call when done with it.
function index.aside(root: string, plan: Plan, next: ({ [string]: string }, () -> ()) -> ())
	copies += 1
	local copy = `{tern.plugin.data}/index-{copies}`
	run(root, { "git", "rev-parse", "--path-format=absolute", "--git-path", "index" }, 10000, function(result)
		tern.fs.mkdir(tern.plugin.data)
		-- A copy keeps what git knows of unchanged files; without an index yet, git starts one.
		local ok, bytes = pcall(tern.fs.read, (string.gsub(result.stdout, "%s+$", "")))
		if ok then
			tern.fs.write(copy, bytes)
		end
		local env = { GIT_INDEX_FILE = copy }
		index.apply(root, plan, env, function()
			next(env, function()
				pcall(tern.fs.remove, copy)
			end)
		end)
	end)
end

return index
