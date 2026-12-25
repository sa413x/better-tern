--!strict
local t = require("./text")

export type Result = { status: number, stdout: string, stderr: string, timed_out: boolean }

local MOST_SAID = 50000 -- bytes of a failed command's output to look for the reason in

type More = { stdin: string?, env: { [string]: string }? }

-- Runs a program in `cwd`; one that can't be started ends like one that failed.
local function run(cwd: string, argv: { string }, timeout_ms: number, done: (Result, any) -> (), more: More?)
	-- `reason` knows git's words in English only.
	local env = { GIT_TERMINAL_PROMPT = "0", LANGUAGE = if argv[1] == "git" then "en" else nil }
	for name, value in more and more.env or {} do
		env[name] = value
	end
	local options = { cwd = cwd, stdin = more and more.stdin or "", env = env, timeout_ms = timeout_ms }
	if not pcall(tern.process.run, argv, options, done) then
		tern.timer(0, function(cx)
			done({ status = -1, stdout = "", stderr = t("run.not_started", { program = argv[1] }), timed_out = false }, cx)
		end)
	end
end

-- The beginning of what a program wrote, at most `most` bytes, as UTF-8: it can hold anything, and JSON takes
-- nothing else. It is cut before it is looked through, as a handler that takes too long for that is ended
-- half way and whoever waits for it waits forever.
local function utf8_only(text: string, most: number): string
	local part = string.sub(text, 1, most)
	if utf8.len(part) then
		return part
	end
	return (string.gsub(part, "[\128-\255]+", function(bytes)
		return if utf8.len(bytes) then bytes else string.rep("?", #bytes)
	end))
end

-- The line of a failed command's output that says why: git's own verdict, else the last one.
local function reason(result: Result): string
	if result.timed_out then
		return t("run.timeout")
	end
	local text = if string.match(result.stderr, "%S") then result.stderr else result.stdout
	if string.find(text, "(fetch first)", 1, true) or string.find(text, "(non-fast-forward)", 1, true) then
		return t("run.pull_first")
	elseif string.find(text, "stash them", 1, true) or string.find(text, "would be overwritten by", 1, true) then
		return t("run.commit_first")
	elseif string.find(text, "could not apply", 1, true) then
		return t("run.conflict")
	end
	local last = ""
	-- A hook can say megabytes before the verdict.
	for line in string.gmatch(string.sub(text, -MOST_SAID), "[^\r\n]+") do
		if string.match(line, "^fatal: ") or string.match(line, "^error: ") or string.find(line, "rejected]", 1, true) then
			return line
		elseif string.match(line, "%S") and not string.match(line, "^hint:") then
			last = line
		end
	end
	return last
end

return { run = run, reason = reason, utf8 = utf8_only }
