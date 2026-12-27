--!strict
-- The Git tab's button, the changed lines and the commit button at the window's top right, the latter's
-- menu, and the card below it where a message is written.
local commit = require("./commit")
local desk = require("./desk")
local form = require("./form")
local projects = require("./projects")
local repo = require("./repo")
local settings = require("./settings")
local t = require("./text")
local update = require("./update")
local writer = require("./writer")

-- Escape closes a panel in `overlay.panel` before a review or another block shown over the tab, as that slot
-- lies above them. So the buttons have a second mount, drawn from the sidebar in a layer Escape passes by; it
-- is the one shown while they sit in the toolbar's row (`styles/place.css`).
local DOCKS = { dock = "overlay.panel", ["dock-row"] = "sidebar.panel" }
local BACK_MS = 1000 -- until buttons Escape took come back; a second Escape gets past them meanwhile
local MOST_FILES = 100 -- in the card's list; the rest is only counted

local dock = {
	settings = (nil :: any) :: (cx: any) -> (), -- opens the settings; the window's part
}

local at_work = false -- whether the button has something to do
local card_on: commit.Draft? = nil
-- Its mount. Every card gets one of its own: put in the place of another, it would show the text typed there.
local card, cards = "", 0

-- How many new commits the server has. After a rebase here, those it has are the branch's own old ones.
local function news(r: repo.Repo): number
	return if commit.is_rewritten(r) then 0 else r.behind
end

-- What the button does now. A pull request is never it.
local function leading(r: repo.Repo): string
	return if r.files > 0 then "commit" elseif news(r) > 0 then "pull" elseif r.ahead > 0 then "push" else ""
end

local function pull_label(r: repo.Repo): string
	return t("dock.pull") .. (if news(r) > 0 then ` ↓{tern.i18n.number(news(r))}` else "")
end

local function push_label(r: repo.Repo): string
	return `{t(if commit.is_rewritten(r) then "desk.force_push" else "dock.push")} ↑{tern.i18n.number(r.ahead)}`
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
	if repo.has_own_commit(r) and not r.operation then
		table.insert(rows, { id = "undo", label = t("dock.undo") })
	end
	if repo.base(r) then
		table.insert(rows, "-")
		table.insert(rows, { id = "pr", label = t("dock.pr") .. "…" })
	end
	table.insert(rows, "-")
	table.insert(rows, { id = "settings", label = t("settings.title") .. "…" })
	local version = update.version()
	if version then
		table.insert(rows, { id = "update", label = t("update.command", { version = version }) })
	end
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
	elseif id == "undo" then
		commit.undo(cx)
	elseif id == "pr" then
		commit.pull_request(cx)
	elseif id == "settings" then
		dock.settings(cx)
	elseif id == "update" then
		update.install(cx)
	end
end

-- The part beside the Git tab's button; nil without anything to do.
local function work_model(r: repo.Repo, draft: commit.Draft?): any
	local running = commit.busy[r.root]
	if not running and draft and draft.writing then
		running = { key = "dock.writing", args = { name = draft.by.name } }
	end
	local what = leading(r)
	if what == "" and not running and not draft then
		return nil
	end
	return {
		added = "+" .. tern.i18n.number(r.added),
		removed = "−" .. tern.i18n.number(r.removed),
		dirty = r.files > 0,
		changes = t("dock.changes"),
		behind = if news(r) > 0 and what ~= "pull" then tern.i18n.number(news(r)) else nil,
		behind_hint = t("dock.behind", { count = news(r) }),
		action = if running
			then t(running.key, running.args)
			elseif what == "pull" then pull_label(r)
			elseif what == "push" then push_label(r)
			elseif what == "" then t("dock.pr")
			else form.action(settings.get("push")),
		-- The other labels bring an arrow with their count.
		arrow = what == "commit",
		busy = running ~= nil,
		hint = if r.branch then t("dock.branch", { name = r.branch }) else t("dock.detached"),
		more = t("dock.more"),
		menu = menu(r),
	}
end

local function dock_event(ev: any, cx: any)
	if ev.ev == "git" then
		desk.open(cx)
	elseif ev.ev == "changes" then
		cx:command("review_changes")
	elseif ev.ev == "press" then
		press(cx)
	elseif ev.ev == "choose" then
		choose(ev.value, cx)
	end
end

local function draw_dock(r: repo.Repo?, draft: commit.Draft?)
	local work = r and work_model(r, draft)
	at_work = work ~= nil
	for id, slot in DOCKS do
		local model = { git = t("desk.command"), work = work, row = slot == "sidebar.panel" }
		-- Whether it is mounted is Tern's to say: a handler cut off for running too long may never have got there.
		if not pcall(tern.ui.update, id, model) then
			tern.ui.mount(id, {
				ui = "dock",
				slot = slot,
				model = model,
				event = dock_event,
				closed = function(reason)
					if reason == "dismissed" then
						tern.timer(BACK_MS, dock.draw)
					end
				end,
			})
		end
	end
end

local function card_model(d: commit.Draft): any
	local r = d.repo
	local model = form.model(d)
	model.project = projects.base(r.root)
	model.branch = r.branch :: string .. (if d.base then ` → {d.base}` else "")
	model.request = d.kind == "pr"
	model.list = if commit.can_pick(d) then form.files(d, MOST_FILES) else nil
	model.files = if model.request
		then ""
		else t("dock.files", { count = if model.list then model.list.count else tern.i18n.number(r.files) })
	model.fresh = d.fresh
	model.close = t("add.close")
	return model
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
			elseif ev.ev == "tick" or ev.ev == "untick" then
				commit.tick(draft.repo.root, if ev.value ~= "" then ev.value else nil, ev.ev == "tick")
			elseif ev.ev == "rewrite" then
				commit.rewrite(draft.repo.root, writer.named(ev.value))
			elseif ev.ev == "stop" then
				commit.stop(draft.repo.root)
			elseif ev.ev == "submit" then
				commit.submit(draft.repo.root, cx)
			elseif ev.ev == "close" then
				commit.close(draft.repo.root)
			end
		end,
		closed = function(reason)
			if reason == "dismissed" then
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
	if r and r.branch and draft and draft.kind == "commit" then
		draft.repo = r -- its files as git last told them
	end
	draw_dock(r, draft)
	draw_card(if draft and not draft.quiet and not desk.shown then draft else nil)
end

function dock.is_shown(): boolean
	return at_work
end

return dock
