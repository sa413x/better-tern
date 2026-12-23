--!strict
-- One question to an agent over the Agent Client Protocol, for one whose one-shot mode approves its own
-- actions. Here it has to ask before it acts, whatever its settings say, and is ended the moment it
-- reaches for a tool: the answer needs none.
local t = require("./text")

local TIMEOUT_MS = 180000

type Done = (text: string?, why: string?, cx: any) -> ()

local function ask(argv: { string }, cwd: string, prompt: string, done: Done)
	local child: any, timer: any = nil, nil
	local session, over = "", false
	local deletes = false -- whether the agent can remove a conversation it kept
	local text: { string } = {}

	local function finish(answer: string?, why: string?, cx: any)
		if over then
			return
		end
		over = true
		timer:cancel()
		if child then
			child:kill()
		end
		done(answer, why, cx)
	end

	local function send(id: number, method: string, params: any)
		-- An agent that ended meanwhile takes no more; its exit is heard below.
		pcall(function()
			child:write(tern.json.encode({ jsonrpc = "2.0", id = id, method = method, params = params }) .. "\n")
		end)
	end

	-- What follows the answer to each request, by its id.
	local answered = {
		function(result: any)
			local sessions = result.agentCapabilities and result.agentCapabilities.sessionCapabilities
			deletes = sessions ~= nil and sessions.delete ~= nil
			send(2, "session/new", { cwd = cwd, mcpServers = tern.json.array({}) })
		end,
		function(result: any)
			session = result.sessionId
			send(3, "session/set_mode", { sessionId = session, modeId = "default" })
		end,
		function()
			send(4, "session/prompt", { sessionId = session, prompt = { { type = "text", text = prompt } } })
		end,
		function(_result: any, cx: any)
			if deletes then
				send(5, "session/delete", { sessionId = session })
			else
				finish(table.concat(text), nil, cx)
			end
		end,
		function(_result: any, cx: any)
			finish(table.concat(text), nil, cx)
		end,
	}

	local function hear(line: string, cx: any)
		local ok, message = pcall(tern.json.decode, line)
		if over or not ok or type(message) ~= "table" then
			return
		elseif message.method == "session/update" then
			local update = message.params.update
			if update.sessionUpdate == "tool_call" then
				finish(nil, t("run.empty"), cx)
			elseif update.sessionUpdate == "agent_message_chunk" and update.content.type == "text" then
				table.insert(text, update.content.text)
			end
		elseif message.method then
			return
		elseif message.error and message.id ~= 5 then
			finish(nil, message.error.message, cx)
		elseif answered[message.id] then
			answered[message.id](message.result, cx)
		end
	end

	timer = tern.timer(TIMEOUT_MS, function(cx)
		finish(nil, t("run.timeout"), cx)
	end)
	local started, spawned = pcall(tern.process.spawn, argv, {
		cwd = cwd,
		stdout = hear,
		exit = function(result, cx)
			child = nil
			finish(nil, string.match(result.stderr, "([^\r\n]+)%s*$") or t("run.empty"), cx)
		end,
	})
	if not started then
		tern.timer(0, function(cx)
			finish(nil, t("run.not_started", { program = argv[1] }), cx)
		end)
		return
	end
	child = spawned
	send(1, "initialize", { protocolVersion = 1, clientCapabilities = {} })
end

return ask
