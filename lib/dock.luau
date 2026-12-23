--!strict
-- The changed lines and the commit button at the window's top right, the button's menu, and the card
-- below it where a message is written.
local commit = require("./commit")
local projects = require("./projects")
local repo = require("./repo")
local settings = require("./settings")
local t = require("./text")

local DOCK = "dock"

local dock = {
	settings = (nil :: any) :: (cx: any) -> (), -- opens the settings; the window's part
}

local dock_on = false
local card_on: commit.Draft? = nil
-- Its mount. Every card gets one of its own: put in the place of another, it would show the text typed there.
local card, cards = "", 0

-- What the button does with changes.
function dock.action(): string
	return t(if settings.get("push") then "dock.commit_push" else "dock.commit")
end

-- What the button does now. A pull request is never it.
local function leading(r: repo.Repo): string
	return if r.files > 0 then "commit" elseif r.behind > 0 then "pull" elseif r.ahead > 0 then "push" else ""
end

local function pull_label(r: repo.Repo): string
	return t("dock.pull") .. (if r.behind > 0 then ` ↓{tern.i18n.number(r.behind)}` else "")
end

local function push_label(r: repo.Repo): string
	return `{t("dock.push")} ↑{tern.i18n.number(r.ahead)}`
end

local function menu(r: repo.Repo): { any }
	local rows: { any } = {}
	if r.files > 0 then
		table.insert(rows, { id = "commit_push", label = t("dock.commit_push") })
		table.insert(rows, { id = "commit", label = t("dock.commit_only") })
	end
	if r.ahead > 0 then
		table.insert(rows, { id = "push", label = push_label(r) })
	end
	if r.upstream and not r.operation then
		table.insert(rows, { id = "pull", label = pull_label(r) })
	end
	if repo.base(r) then
		table.insert(rows, "-")
		table.insert(rows, { id = "pr", label = t("dock.pr") .. "…" })
	end
	table.insert(rows, "-")
	table.insert(rows, { id = "settings", label = t("settings.title") .. "…" })
	return rows
end

local function press(cx: any)
	local r = repo.shown
	local what = r and leading(r)
	if what == "commit" then
		commit.start(cx, settings.get("push"))
	elseif what == "pull" then
		commit.pull(cx)
	elseif what == "push" then
		commit.push(cx)
	elseif r then
		commit.submit(r.root, cx)
	end
end
dock.press = press

local function choose(id: string, cx: any)
	if id == "commit_push" or id == "commit" then
		commit.start(cx, id == "commit_push")
	elseif id == "push" then
		commit.push(cx)
	elseif id == "pull" then
		commit.pull(cx)
	elseif id == "pr" then
		commit.pull_request(cx)
	elseif id == "settings" then
		dock.settings(cx)
	end
end

local function draw_dock(r: repo.Repo?, draft: commit.Draft?)
	local running = r and commit.busy[r.root]
	if not running and draft and draft.writing then
		running = { key = "dock.writing", args = { name = draft.by.name } }
	end
	local what = r and leading(r) or ""
	if not r or (what == "" and not running and not draft) then
		dock_on = false
		tern.ui.unmount(DOCK)
		return
	end
	local model = {
		added = "+" .. tern.i18n.number(r.added),
		removed = "−" .. tern.i18n.number(r.removed),
		dirty = r.files > 0,
		changes = t("dock.changes"),
		behind = if r.behind > 0 and what ~= "pull" then tern.i18n.number(r.behind) else nil,
		behind_hint = t("dock.behind", { count = r.behind }),
		action = if running
			then t(running.key, running.args)
			elseif what == "pull" then pull_label(r)
			elseif what == "push" then push_label(r)
			elseif what == "" then t("dock.pr")
			else dock.action(),
		-- The other labels bring an arrow with their count.
		arrow = what == "commit",
		busy = running ~= nil,
		hint = if r.branch then t("dock.branch", { name = r.branch }) else t("dock.detached"),
		more = t("dock.more"),
		menu = menu(r),
	}
	dock_on = true
	-- Whether it is mounted is Tern's to say: a handler cut off for running too long may never have got there.
	if pcall(tern.ui.update, DOCK, model) then
		return
	end
	tern.ui.mount(DOCK, {
		ui = "dock",
		slot = "overlay.panel",
		model = model,
		event = function(ev, cx)
			if ev.ev == "changes" then
				cx:command("review_changes")
			elseif ev.ev == "press" then
				press(cx)
			elseif ev.ev == "choose" then
				choose(ev.value, cx)
			end
		end,
	})
end

local function card_model(d: commit.Draft): any
	local r, name = d.repo, d.by.name
	local request = d.kind == "pr"
	local go = t(if request then "dock.pr" elseif d.push then "dock.commit_push" else "dock.commit")
	return {
		project = projects.base(r.root),
		branch = r.branch .. (if d.base then ` → {d.base}` else ""),
		request = request,
		files = if request
			then ""
			elseif r.staged > 0 then t("dock.staged", { count = r.staged })
			else t("dock.files", { count = r.files }),
		subject = d.subject,
		body = d.body,
		filled = d.filled,
		fresh = d.fresh,
		writing = d.writing,
		status = t("dock.writing", { name = name }),
		placeholder = if request then t("dock.pr_title") else t("dock.message", { name = name }),
		details = t("dock.details"),
		close = t("add.close"),
		-- With nothing written yet, the button asks the agent; it says so when a look comes first.
		write = if request or settings.get("preview") then t("dock.write", { name = name }) else go,
		go = go,
	}
end

local function draw_card(draft: commit.Draft?)
	if draft == card_on and (not draft or pcall(tern.ui.update, card, card_model(draft))) then
		return
	end
	tern.ui.unmount(card)
	card_on = draft
	if not draft then
		return
	end
	cards += 1
	card = "commit-" .. cards
	tern.ui.mount(card, {
		ui = "commit",
		slot = "overlay.panel",
		model = card_model(draft),
		event = function(ev, cx)
			if ev.ev == "subject" then
				draft.subject = ev.value
			elseif ev.ev == "body" then
				draft.body = ev.value
			elseif ev.ev == "submit" then
				commit.submit(draft.repo.root, cx)
			elseif ev.ev == "close" then
				commit.close(draft.repo.root)
			end
		end,
	})
	-- Coming back to this repository later must not take the keys from the terminal.
	draft.fresh = false
end

function dock.draw()
	local r = repo.shown
	local draft = r and not commit.busy[r.root] and commit.drafts[r.root] or nil
	draw_dock(r, draft)
	draw_card(draft)
end

function dock.is_shown(): boolean
	return dock_on
end

return dock
