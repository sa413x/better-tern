--!strict
-- Which project a directory belongs to, and the projects seen so far, newest first.
export type Project = {
	root: string,
	name: string, -- its session's
	manual: boolean?, -- opened by hand, so it counts without being a repository
}

local WINDOWS = tern.runtime.os == "windows"
local projects = {}

function projects.normal(path: string): string
	local clean = if WINDOWS then string.gsub(path, "\\", "/") else path
	clean = string.gsub(clean, "/+$", "")
	return if WINDOWS and string.match(clean, "^%a:$") then clean .. "/" else clean
end

function projects.native(path: string): string
	return if WINDOWS then (string.gsub(path, "/", "\\")) else path
end

function projects.parent(path: string): string?
	local parent = string.match(projects.normal(path), "^(.+)/[^/]+$")
	return parent and projects.normal(parent)
end

function projects.base(path: string): string
	return string.match(path, "([^/]+)/*$") or path
end

local function key(path: string): string
	return if WINDOWS then string.lower(path) else path
end

function projects.same(a: string, b: string): boolean
	return key(a) == key(b)
end

local HOME = projects.normal(tern.getenv("USERPROFILE") or tern.getenv("HOME") or "")

function projects.all(): { Project }
	return tern.kv.get("projects") or {}
end

local function index_of(list: { Project }, root: string): number?
	for i, project in list do
		if key(project.root) == key(root) then
			return i
		end
	end
	return nil
end

-- The outermost repository holding `path`, so vendored clones and submodules stay in their project.
-- Dotfiles kept in the home directory don't make everything under it one project.
local function repository(path: string): string?
	local found: string? = nil
	local at: string? = path
	while at do
		if key(at) ~= key(HOME) and tern.fs.exists(at .. "/.git") then
			found = at
		end
		at = projects.parent(at)
	end
	if not found then
		return nil
	end
	-- A linked worktree's `.git` is a file that names the main checkout.
	local ok, link = pcall(tern.fs.read, found .. "/.git", 4096)
	local main = ok and string.match(projects.normal(link), "^gitdir: (.+)/%.git/worktrees/")
	return main or found
end

-- The innermost repository holding `path`, which may have `..` in it: the one a commit there goes to.
function projects.nearest(path: string): string?
	local clean = projects.normal(path)
	local parts: { string } = {}
	for part in string.gmatch(clean, "[^/]+") do
		if part == ".." then
			table.remove(parts)
		elseif part ~= "." then
			table.insert(parts, part)
		end
	end
	if WINDOWS and parts[1] then
		parts[1] = string.gsub(parts[1], "^%l:$", string.upper)
	end
	local at: string? = projects.normal((string.match(clean, "^/*") :: string) .. table.concat(parts, "/"))
	while at do
		if key(at) ~= key(HOME) and tern.fs.exists(at .. "/.git") then
			return at
		end
		at = projects.parent(at)
	end
	return nil
end

-- The root of the project `cwd` lies in: its repository, or a folder opened by hand if that is nearer.
function projects.find(cwd: string?): string?
	if not cwd or cwd == "" then
		return nil
	end
	local path = projects.normal(cwd)
	local root = repository(path)
	for _, project in projects.all() do
		local inside = key(string.sub(path .. "/", 1, #project.root + 1)) == key(project.root) .. "/"
		if project.manual and inside and #project.root > #(root or "") then
			root = project.root
		end
	end
	return root
end

-- Its session's name: the folder's, with the parent's when another project has that one.
local function free_name(list: { Project }, root: string): string
	local taken: { [string]: boolean } = {}
	for _, project in list do
		taken[string.lower(project.name)] = true
	end
	local name = projects.base(root)
	if taken[string.lower(name)] then
		name = `{name} ({projects.base(projects.parent(root) or root)})`
	end
	local unique, n = name, 2
	while taken[string.lower(unique)] do
		unique, n = `{name} {n}`, n + 1
	end
	return unique
end

function projects.name(root: string): string
	local list = projects.all()
	local at = index_of(list, root)
	if at then
		return list[at].name
	end
	local name = free_name(list, root)
	table.insert(list, { root = root, name = name })
	tern.kv.set("projects", list)
	return name
end

-- Puts the project first in the list.
function projects.touch(root: string, manual: boolean?)
	projects.name(root)
	local list = projects.all()
	local at = index_of(list, root) :: number
	local project = list[at]
	if at == 1 and (project.manual or not manual) then
		return
	end
	project.manual = project.manual or manual
	table.remove(list, at)
	table.insert(list, 1, project)
	tern.kv.set("projects", list)
end

-- Where new projects go: the folder chosen for them, else the one most projects are in.
function projects.place(): string
	local chosen = tern.kv.get("place")
	if chosen and tern.fs.exists(chosen) then
		return chosen
	end
	local count: { [string]: number } = {}
	local best, most = HOME, 0
	for _, project in projects.all() do
		local parent = projects.parent(project.root)
		if parent then
			count[parent] = (count[parent] or 0) + 1
			if count[parent] > most then
				best, most = parent, count[parent]
			end
		end
	end
	return best
end

function projects.set_place(path: string)
	tern.kv.set("place", projects.normal(path))
end

return projects
