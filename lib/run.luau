--!strict
local t = require("./text")

export type Result = { status: number, stdout: string, stderr: string, timed_out: boolean }

-- Runs a program in `cwd`; one that can't be started ends like one that failed.
local function run(cwd: string, argv: { string }, timeout_ms: number, done: (Result, any) -> (), stdin: string?)
	local options = { cwd = cwd, stdin = stdin or "", env = { GIT_TERMINAL_PROMPT = "0" }, timeout_ms = timeout_ms }
	if not pcall(tern.process.run, argv, options, done) then
		tern.timer(0, function(cx)
			done({ status = -1, stdout = "", stderr = t("run.not_started", { program = argv[1] }), timed_out = false }, cx)
		end)
	end
end

-- The line of a failed command's output that says why: git's own verdict, else the last one.
local function reason(result: Result): string
	if result.timed_out then
		return t("run.timeout")
	end
	local text = if string.match(result.stderr, "%S") then result.stderr else result.stdout
	if string.find(text, "(fetch first)", 1, true) or string.find(text, "(non-fast-forward)", 1, true) then
		return t("run.pull_first")
	end
	local last = ""
	for line in string.gmatch(text, "[^\r\n]+") do
		if string.match(line, "^fatal: ") or string.match(line, "^error: ") or string.find(line, "rejected]", 1, true) then
			return line
		elseif string.match(line, "%S") and not string.match(line, "^hint:") then
			last = line
		end
	end
	return last
end

return { run = run, reason = reason }
