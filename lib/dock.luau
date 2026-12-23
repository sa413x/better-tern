--!strict
-- The changed lines and the commit button at the window's top right.
local process = require("./run")
local settings = require("./settings")
local writer = require("./writer")
local run, reason = process.run, process.reason
local t = require("./text")

local MOUNT = "dock"
-- The dock rereads git at least this often, and rests twenty times as long as a read took.
local REST_MS = 10000

type Dock = {
	root: string, branch: string?, upstream: string?, operation: string?, ahead: number,
	added: number, removed: number, files: number, staged: number, conflicts: number,
}

local shown: Dock? = nil
local mounted = false
local busy: { [string]: { key: string, args: any } } = {} -- by repository root: the message saying what runs there
local read_id = 0
local reading: string? = nil
local rest: any = nil

local dock = {}

-- What the button does with changes.
function dock.action(): string
	return t(if settings.get("push") then "dock.commit_push" else "dock.commit")
end

function dock.draw()
	local d = shown
	local dirty = d ~= nil and d.files > 0
	local running = d and busy[d.root]
	if not d or not (dirty or d.ahead > 0 or running) then
		if mounted then
			tern.ui.unmount(MOUNT)
			mounted = false
		end
		return
	end
	local model = {
		added = "+" .. tern.i18n.number(d.added),
		removed = "−" .. tern.i18n.number(d.removed),
		dirty = dirty,
		changes = t("dock.changes"),
		action = if running
			then t(running.key, running.args)
			elseif dirty then dock.action()
			else `{t("dock.push")} ↑{tern.i18n.number(d.ahead)}`,
		busy = running ~= nil,
		hint = if d.branch then t("dock.branch", { name = d.branch }) else t("dock.detached"),
	}
	if mounted then
		tern.ui.update(MOUNT, model)
		return
	end
	mounted = true
	tern.ui.mount(MOUNT, {
		ui = "dock",
		slot = "overlay.panel",
		model = model,
		event = function(ev, cx)
			if ev.ev ~= "click" then
				return
			elseif ev.key == "changes" then
				cx:command("review_changes")
			elseif ev.key == "commit" then
				dock.commit(cx)
			end
		end,
		closed = function()
			mounted = false
		end,
	})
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

local function finish(id: number, started: number, found: Dock?)
	if id ~= read_id then
		return
	end
	reading = nil
	shown = found
	dock.draw()
	rest = tern.timer(math.max(REST_MS, (tern.now() - started) * 20), dock.refresh)
end

function dock.refresh(cx: any)
	local pane = cx.session:focused()
	local info = pane and cx.session:pane(pane)
	-- A page or a note beside the project has no directory: stay with the repository shown.
	local at = if info and info.cwd ~= "" then info.cwd else shown and shown.root
	if not at or reading == at then
		return
	end
	if rest then
		rest:cancel()
	end
	read_id += 1
	reading = at
	local id, started = read_id, tern.now()
	cx.git:repo(at):next(function(repo, err, cx)
		if err or not cx then
			finish(id, started, nil)
			return
		end
		cx.git:status(repo):next(function(status, err)
			if err then
				finish(id, started, nil)
				return
			end
			local a1, r1 = sum(status.staged, "staged_stat")
			local a2, r2 = sum(status.unstaged, "unstaged_stat")
			finish(id, started, {
				root = repo.root,
				branch = repo.branch,
				upstream = repo.upstream,
				operation = repo.operation,
				ahead = repo.ahead,
				added = a1 + a2,
				removed = r1 + r2,
				files = #status.staged + #status.unstaged + #status.conflicts,
				staged = #status.staged,
				conflicts = #status.conflicts,
			})
		end)
	end)
end

-- `key` names the message for what starts in `root`; nil when it is over.
local function settle(root: string, key: string?, cx: any, args: any)
	busy[root] = (if key then { key = key, args = args } else nil) :: any
	dock.draw()
	if not key then
		reading = nil
		dock.refresh(cx)
	end
end

local function done(d: Dock, title: string)
	run(d.root, { "git", "log", "-1", "--format=%h %s" }, 10000, function(last, cx)
		cx:toast("success", t(title, { branch = d.branch :: string }), (string.gsub(last.stdout, "%s+$", "")))
		settle(d.root, nil, cx)
	end)
end

local function push(d: Dock, committed: boolean, cx: any)
	settle(d.root, "dock.pushing", cx)
	local argv = if d.upstream then { "git", "push" } else { "git", "push", "-u", "origin", "HEAD" }
	run(d.root, argv, 600000, function(pushed, cx)
		if pushed.status ~= 0 then
			cx:toast("error", t(if committed then "dock.kept" else "dock.push_failed"), reason(pushed))
			settle(d.root, nil, cx)
			return
		end
		done(d, "dock.pushed")
	end)
end

local function omp(): string
	local managed = (tern.getenv("LOCALAPPDATA") or "") .. "/Tern/omp/bin/omp.exe"
	return if tern.fs.exists(managed) then managed else "omp"
end

local function commit_all(d: Dock, message: string, by: writer.Writer, cx: any)
	settle(d.root, if message == "" then "dock.writing" else "dock.committing", cx, { name = by.name })
	run(d.root, { "git", "diff", "--cached", "--quiet" }, 60000, function(index)
		local nothing_staged = index.status == 0
		local function failed(title: string, why: string, cx: any)
			cx:toast("error", title, why)
			-- Leave the index as it was. Mid-merge a reset would drop the merge itself.
			if nothing_staged and not d.operation then
				run(d.root, { "git", "reset", "-q" }, 60000, function(_, cx)
					settle(d.root, nil, cx)
				end)
			else
				settle(d.root, nil, cx)
			end
		end
		local function committed(result: process.Result, cx: any)
			if result.status ~= 0 then
				failed(t("dock.commit_failed"), reason(result), cx)
			elseif settings.get("push") then
				push(d, true, cx)
			else
				done(d, "dock.committed")
			end
		end
		local function commit_with(text: string)
			run(d.root, { "git", "commit", "-F", "-" }, 600000, committed, text)
		end
		local function write()
			if message ~= "" then
				commit_with(message)
			elseif by.id == "omp" then
				local argv = { omp(), "commit", "--no-changelog" }
				local language = writer.language()
				if language then
					table.insert(argv, "--context=" .. language)
				end
				run(d.root, argv, 600000, committed)
			else
				writer.write(by, d.root, function(text, why, cx)
					if text then
						settle(d.root, "dock.committing", cx)
						commit_with(text)
					else
						failed(t("dock.no_message", { name = by.name }), why or "", cx)
					end
				end)
			end
		end
		if not nothing_staged then
			write()
			return
		end
		run(d.root, { "git", "add", "-A" }, 300000, function(added, cx)
			if added.status == 0 then
				write()
			else
				committed(added, cx)
			end
		end)
	end)
end

function dock.commit(cx: any)
	local d = shown
	if not d or busy[d.root] then
		return
	elseif not d.branch then
		cx:toast("warning", t("dock.detached"), t("dock.detached_hint"))
		return
	elseif d.conflicts > 0 then
		cx:toast("warning", t("dock.conflicts"), t("dock.conflict_files", { count = d.conflicts }))
		return
	elseif d.files == 0 then
		push(d, false, cx)
		return
	end
	local by = writer.of(cx)
	local what = if d.staged > 0 then t("dock.staged", { count = d.staged }) else t("dock.files", { count = d.files })
	cx:prompt({
		placeholder = `{t("dock.message", { name = by.name })} → {d.branch}, {what}`,
		icon = "git-commit",
		action = dock.action(),
	}):next(function(text, _err, cx)
		if text and cx and not busy[d.root] then
			commit_all(d, (string.gsub(text, "^%s*(.-)%s*$", "%1")), by, cx)
		end
	end)
end

function dock.is_shown(): boolean
	return mounted
end

return dock
