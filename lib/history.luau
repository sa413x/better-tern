--!strict
-- What git tells of a repository's commits, their files and changed lines, and its branches.
local index = require("./index")
local process = require("./run")

export type Commit = { sha: string, author: string, at: number, tags: { string }, subject: string, body: string }
export type File = { path: string, old_path: string?, state: string, added: number, removed: number }
export type Files = { list: { File }, count: number, added: number, removed: number }
export type Branch = {
	name: string,
	current: boolean,
	remote: boolean, -- only on the server
	at: number,
	upstream: string, -- the branch of its name on the server; empty when there is none
	used: boolean, -- some folder is on it
}
export type Request = { number: number, title: string, author: string, at: number, draft: boolean, url: string, branch: string }

-- Tern draws no diff longer than 256 KiB.
local MOST_TEXT = 200 * 1024

local MOST_LIST = 4 * 1024 * 1024 -- of a list of commits, files or branches

local history = {}

-- `done` gets at most `most` bytes of what git says, whether there was more, and how it ended.
local function git(root: string, args: { string }, most: number, done: (string, any, boolean, string) -> ())
	local argv = { "git", "--no-optional-locks", "--literal-pathspecs", "-c", "core.quotepath=off" }
	for _, arg in args do
		table.insert(argv, arg)
	end
	process.run(root, argv, 60000, function(result, cx)
		-- Status 1 of a comparison only says that there are differences.
		local ok = result.status == 0 or result.status == 1
		done(if ok then process.utf8(result.stdout, most) else "", cx, ok and #result.stdout > most, string.sub(result.stdout, -200))
	end)
end

-- The newest commits of a range, at most `count`.
function history.log(root: string, count: number, range: string, done: ({ Commit }, any) -> ())
	local format = "--format=%H%x00%an%x00%at%x00%D%x00%s%x00%b%x1e"
	git(root, { "log", "-n", tostring(count), format, range, "--" }, MOST_LIST, function(out, cx)
		local commits: { Commit } = {}
		for _, record in string.split(out, "\30") do
			local part = string.split(record, "\0")
			if #part >= 6 then
				local tags: { string } = {}
				for tag in string.gmatch(part[4], "tag: ([^,]+)") do
					table.insert(tags, tag)
				end
				local body = part[6]
				while string.sub(body, -1) == "\n" do
					body = string.sub(body, 1, -2)
				end
				table.insert(commits, {
					-- Every record but the first comes after the end of a line.
					sha = string.match(part[1], "%x+") or "", author = part[2], at = tonumber(part[3]) or 0, tags = tags,
					subject = part[5], body = body,
				})
			end
		end
		done(commits, cx)
	end)
end

-- Which commits no branch of the remote has.
function history.own(root: string, done: ({ [string]: boolean }, any) -> ())
	git(root, { "rev-list", "-n", "1000", "HEAD", "--not", "--remotes" }, MOST_LIST, function(out, cx)
		local own: { [string]: boolean } = {}
		for sha in string.gmatch(out, "%x+") do
			own[sha] = true
		end
		done(own, cx)
	end)
end

-- A merge counts with what it brought to the branch it was made on.
local SHOW = { "show", "--format=", "--diff-merges=first-parent", "-M", "--no-ext-diff", "--no-color" }

local function show(args: { string }): { string }
	local all = table.clone(SHOW)
	for _, arg in args do
		table.insert(all, arg)
	end
	return all
end

-- The first `most` files of a commit, and how much changed in all of them.
function history.files(root: string, sha: string, most: number, done: (Files, any) -> ())
	git(root, show({ "-z", "--raw", "--numstat", "--shortstat", sha }), MOST_LIST, function(out, cx, _, ending)
		local list: { File } = {}
		local by_path: { [string]: File } = {}
		local tokens = string.split(out, "\0")
		local i = 1
		-- First each file with its state, then each with its lines; a renamed or copied one has both its paths.
		while tokens[i] and string.sub(tokens[i], 1, 1) == ":" do
			-- Only a renamed or copied file has a number after the letter.
			local state = string.sub(tokens[i], -1)
			local two = tonumber(state) ~= nil
			if two then
				state = string.match(tokens[i], "(%a)%d+$") or "R"
			end
			local path = tokens[i + (if two then 2 else 1)]
			if path and #list < most then
				local file: File = { path = path, old_path = if two then tokens[i + 1] else nil, state = state, added = 0, removed = 0 }
				table.insert(list, file)
				by_path[path] = file
			end
			i += if two then 3 else 2
		end
		for _ = 1, #list do
			local added, removed, path = string.match(tokens[i] or "", "^%s*(%S+)\t(%S+)\t(.*)$")
			if not path then
				break
			end
			local two = path == ""
			local file = by_path[if two then tokens[i + 2] else path :: string]
			if file then
				file.added, file.removed = tonumber(added) or 0, tonumber(removed) or 0
			end
			i += if two then 3 else 1
		end
		done({
			list = list,
			count = tonumber(string.match(ending, "(%d+) files? changed")) or #list,
			added = tonumber(string.match(ending, "(%d+) insertion")) or 0,
			removed = tonumber(string.match(ending, "(%d+) deletion")) or 0,
		}, cx)
	end)
end

-- `done` gets the changed lines, whether they were cut, and nothing at all for a file that isn't text.
local function lines(root: string, args: { string }, file: any, done: (string, boolean, any) -> ())
	table.insert(args, "--")
	if file.old_path then
		table.insert(args, file.old_path)
	end
	table.insert(args, file.path)
	git(root, args, MOST_TEXT, function(out, cx, cut)
		if not string.find(out, "\n@@ ", 1, true) then
			done("", false, cx)
			return
		end
		done(if cut then string.match(out, "^(.*\n)") or "" else out, cut, cx)
	end)
end

function history.commit_diff(root: string, sha: string, file: File, done: (string, boolean, any) -> ())
	lines(root, show({ sha }), file, done)
end

-- Of a file not committed yet, against the last commit if there is one.
function history.diff(root: string, change: index.Change, born: boolean, done: (string, boolean, any) -> ())
	local args = { "diff", "-M", "--no-ext-diff", "--no-color" }
	if change.state == "untracked" then
		table.insert(args, "--no-index")
		lines(root, args, { old_path = "/dev/null", path = change.path }, done)
	else
		table.insert(args, if born then "HEAD" else "--cached")
		lines(root, args, change, done)
	end
end

-- How many commits the branch checked out has that `other` doesn't, and the other way round.
function history.apart(root: string, other: string, done: (number, number, any) -> ())
	git(root, { "rev-list", "--left-right", "--count", "HEAD..." .. other, "--" }, MOST_LIST, function(out, cx)
		local ahead, behind = string.match(out, "(%d+)%s+(%d+)")
		done(tonumber(ahead) or 0, tonumber(behind) or 0, cx)
	end)
end

-- How many files a merge of `other` would leave in conflict; none when this git can't tell.
function history.conflicts(root: string, other: string, done: (number, any) -> ())
	local argv = { "git", "merge-tree", "--write-tree", "--name-only", "--no-messages", "HEAD", other }
	process.run(root, argv, 60000, function(result, cx)
		-- The tree comes first, then the files that conflict.
		local _, lines = string.gsub(result.stdout, "[^\n]+", "")
		done(if result.status == 1 then math.max(0, lines - 1) else 0, cx)
	end)
end

-- The latest used first. One that is only on the remote carries that remote's name.
function history.branches(root: string, done: ({ Branch }, any) -> ())
	local format = "--format=%(refname)%00%(HEAD)%00%(committerdate:unix)%00%(upstream:short)%00%(worktreepath)"
	git(root, { "for-each-ref", "--sort=-committerdate", format, "refs/heads", "refs/remotes" }, MOST_LIST, function(out, cx)
		local branches: { Branch }, here: { [string]: boolean } = {}, {}
		local there: { [string]: number } = {} -- by name with the remote's: when it was used
		local order: { string } = {}
		for _, line in string.split(out, "\n") do
			local part = string.split(line, "\0")
			local name = string.match(part[1], "^refs/heads/(.+)$")
			local far = string.match(part[1], "^refs/remotes/(.+)$")
			if name then
				here[name] = true
				table.insert(branches, {
					name = name, current = part[2] == "*", remote = false, at = tonumber(part[3]) or 0, upstream = part[4],
					used = part[5] ~= "",
				})
			elseif far and not string.find(far, "^[^/]+/HEAD$") then
				there[far] = tonumber(part[3]) or 0
				table.insert(order, far)
			end
		end
		for _, branch in branches do
			-- One started from another branch may follow that one, which isn't its own.
			if not there[branch.upstream] or string.match(branch.upstream, "^[^/]+/(.+)$") ~= branch.name then
				branch.upstream = ""
			end
		end
		for _, name in order do
			if not here[string.match(name, "^[^/]+/(.+)$") or name] then
				table.insert(branches, {
					name = name, current = false, remote = true, at = there[name], upstream = "", used = false,
				})
			end
		end
		done(branches, cx)
	end)
end

-- The names of the branches one was on lately, the last first.
function history.recent(root: string, done: ({ string }, any) -> ())
	git(root, { "reflog", "-n", "500", "--format=%gs" }, MOST_LIST, function(out, cx)
		local names: { string }, seen: { [string]: boolean } = {}, {}
		for from, to in string.gmatch(out, "checkout: moving from (%S+) to (%S+)") do
			for _, name in { to, from } do
				if not seen[name] then
					seen[name] = true
					table.insert(names, name)
				end
			end
		end
		done(names, cx)
	end)
end

-- The open pull requests on GitHub; without them, why.
function history.requests(root: string, done: ({ Request }?, string?) -> ())
	local argv = {
		"gh", "pr", "list", "--limit", "100", "--json", "number,title,author,createdAt,isDraft,url,headRefName",
		"--jq", "map({number, title, author: .author.login, at: (.createdAt | fromdateiso8601), draft: .isDraft, url, "
			.. "branch: .headRefName})",
	}
	process.run(root, argv, 60000, function(result)
		local ok, list = pcall(tern.json.decode, result.stdout)
		if result.status == 0 and ok then
			done(list, nil)
		else
			done(nil, process.reason(result))
		end
	end)
end

return history
