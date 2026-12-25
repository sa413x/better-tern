--!strict
-- The repositories of the Git tab, newest first: those agents worked in, those added by hand, and the
-- projects that are repositories.
local projects = require("./projects")

type Known = { root: string, hidden: boolean? } -- hidden once the user took it off the list

local MOST = 100

local repos = {}

local function index_of(list: { Known }, root: string): number?
	for i, known in list do
		if projects.same(known.root, root) then
			return i
		end
	end
	return nil
end

function repos.all(): { string }
	local list: { Known } = tern.kv.get("repos") or {}
	local roots: { string } = {}
	local function insert(root: string)
		if tern.fs.exists(root .. "/.git") then
			table.insert(roots, root)
		end
	end
	for _, known in list do
		if not known.hidden then
			insert(known.root)
		end
	end
	for _, project in projects.all() do
		if not index_of(list, project.root) then
			insert(project.root)
		end
	end
	return roots
end

local function put_first(root: string, hidden: boolean?)
	local list: { Known } = tern.kv.get("repos") or {}
	local at = index_of(list, root)
	if at then
		table.remove(list, at)
	end
	table.insert(list, 1, { root = root, hidden = hidden })
	list[MOST + 1] = nil
	tern.kv.set("repos", list)
end

function repos.add(root: string)
	put_first(root, nil)
end

function repos.remove(root: string)
	put_first(root, true)
end

-- An agent worked there. One taken off the list stays off.
function repos.touch(root: string)
	local list: { Known } = tern.kv.get("repos") or {}
	local at = index_of(list, root)
	if at ~= 1 and not (at and list[at].hidden) then
		put_first(root, nil)
	end
end

return repos
