--!strict
-- A commit's draft as `ui/form.luau` and the lists of files beside it show it.
local commit = require("./commit")
local index = require("./index")
local repo = require("./repo")
local settings = require("./settings")
local t = require("./text")
local writer = require("./writer")

local form = {}

-- What the button does with changes.
function form.action(push: boolean): string
	return t(if push then "dock.commit_push" else "dock.commit")
end

local function count(sign: string, lines: number): string
	return if lines > 0 then sign .. tern.i18n.number(lines) else ""
end

-- A file by its name, folder and changed lines.
function form.file(file: any): any
	local folder, name = string.match(file.path, "^(.*/)([^/]+/?)$")
	return {
		path = file.path,
		folder = folder or "",
		name = name or file.path,
		added = count("+", file.added),
		removed = count("−", file.removed),
	}
end

-- The files to choose from, at most `most` of them.
function form.files(d: commit.Draft, most: number): any
	local rows: { any } = {}
	local all, picked = 0, 0
	for _, change: index.Change in repo.changes(d.repo) do
		local on = commit.picked(d, change)
		all += 1
		picked += if on then 1 else 0
		if all <= most then
			local row = form.file(change)
			row.on, row.state = on, change.state
			table.insert(rows, row)
		end
	end
	local total = tern.i18n.number(all)
	return {
		rows = rows,
		title = t("dock.all_files"),
		all = if picked == all then "true" elseif picked == 0 then "false" else "mixed",
		count = if picked == all then total else `{tern.i18n.number(picked)}/{total}`,
		more = if all > most then `… +{tern.i18n.number(all - most)}` else nil,
	}
end

function form.model(d: commit.Draft): any
	local name = d.by.name
	local request = d.kind == "pr"
	local go = if request then t("dock.pr") else form.action(d.push)
	return {
		empty = not commit.has_files(d),
		by = d.by.id,
		writers = writer.options(d.by.id),
		ask = t("dock.write", { name = name }),
		again = t("dock.again"),
		subject = d.subject,
		body = d.body,
		filled = d.filled,
		writing = d.writing,
		status = t("dock.writing", { name = name }),
		stop = t("desk.cancel"),
		placeholder = if request then t("dock.pr_title") else t("dock.message", { name = name }),
		details = t("dock.details"),
		-- With nothing written yet, the button asks the agent; it says so when a look comes first.
		write = if request or settings.get("preview") then t("dock.write", { name = name }) else go,
		go = go,
	}
end

return form
