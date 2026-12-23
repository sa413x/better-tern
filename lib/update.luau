--!strict
-- Looks for a newer version on GitHub once a day, and installs it when asked to.
local process = require("./run")
local settings = require("./settings")
local t = require("./text")

local REPOSITORY = "sa413x/better-tern"
local DAY = 24 * 60 * 60
local HOUR_MS = 60 * 60 * 1000

-- Shared by all windows and kept over reloads.
type Known = {
	checked: number?, -- when GitHub was last asked
	latest: string?,
	told: string?, -- the version a toast already announced
	installing: string?, -- until a window loads with it
}

local update = {
	changed = (nil :: any) :: () -> (), -- the window's part
}

local function known(): Known
	return tern.kv.get("update") or {}
end

local function note(name: string, value: any)
	local all: any = known()
	all[name] = value
	tern.kv.set("update", all)
end

local function own(): string
	return string.match(tern.fs.read(tern.plugin.dir .. "/plugin.toml"), '\nversion = "([^"]+)"') or ""
end
local OWN = own()

local function is_newer(a: string, b: string): boolean
	local left, right = string.gmatch(a, "%d+"), string.gmatch(b, "%d+")
	for _ = 1, 3 do
		local x, y = tonumber(left()) or 0, tonumber(right()) or 0
		if x ~= y then
			return x > y
		end
	end
	return false
end

-- The version there is to update to.
function update.version(): string?
	local latest = known().latest
	return if latest and settings.get("updates") and is_newer(latest, OWN) then latest else nil
end

local function check()
	note("checked", os.time())
	local url = `https://api.github.com/repos/{REPOSITORY}/releases/latest`
	tern.fetch(url, { timeout_ms = 20000 }, function(result, cx)
		local ok, release = pcall(tern.json.decode, result.body)
		local latest = result.status == 200 and ok and string.match(tostring(release.tag_name), "^v?(%d[%d%.]*)$")
		if not latest then
			return
		end
		note("latest", latest)
		update.changed()
		if update.version() and known().told ~= latest then
			note("told", latest);
			(cx :: any):toast("info", t("update.out", { version = latest }), t("update.hint"))
		end
	end)
end

function update.watch()
	local checked = known().checked
	if settings.get("updates") and (not checked or os.time() - checked >= DAY) then
		check()
	end
	tern.timer(HOUR_MS, update.watch)
end

-- Tern loads the plugin anew once its files are replaced, so the new version reports the success.
function update.install(cx: any)
	local version = update.version()
	if not version then
		return
	end
	note("installing", version)
	cx:toast("info", t("update.running"))
	tern.fs.mkdir(tern.plugin.data)
	local argv = { "tern", "plugin", "install", "github.com/" .. REPOSITORY, "--force" }
	process.run(tern.plugin.data, argv, 300000, function(result, cx)
		if result.status ~= 0 then
			note("installing", nil)
			cx:toast("error", t("update.failed"), process.reason(result))
		end
	end)
end

function update.report(cx: any)
	local installing = known().installing
	if installing and not is_newer(installing, OWN) then
		note("installing", nil)
		cx:toast("success", t("update.done", { version = OWN }))
	end
end

return update
