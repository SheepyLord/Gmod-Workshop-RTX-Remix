-- Runs the companion's real nativeloader/menu/branch_notice.lua (ADR 0322) in a mocked menu realm: BRANCH, the game's
-- files on disk (BASE_PATH), the deployed release record, the loader's status.json, the module's read API, timers, the
-- menu page's Call and gui.OpenURL. Usage: luajit <this> <repo> <scenario>. See the adjacent .md.
local root, scenario = ...
local SCRIPT = root .. "/companion/nativeloader/lua/nativeloader/menu/branch_notice.lua"
local URL = "https://github.com/SheepyLord/Gmod-Workshop-RTX-Remix/releases/tag/v"
local RECORD = "garrysmod/addons/nativeloader/resource/loader-release.json"
local OLD_LAYOUT = "bin/win64/lua_shared.dll"
local WSOCK32 = "bin/win64/wsock32.dll" -- the loader's second file (ADR 0308)
local NEW_LAYOUT = "garrysmod/bin/win64/lua_shared.dll"

local function eq(a, b, what) if a ~= b then error((what or "value") .. ": expected " .. tostring(b) .. ", got " .. tostring(a), 2) end end
local function check(value, what) if not value then error(what or "check failed", 2) end end

function istable(v) return type(v) == "table" end
function isstring(v) return type(v) == "string" end
function isfunction(v) return type(v) == "function" end
function IsValid(v) return v ~= nil end
function CompileString(source, name) return loadstring(source, name) end

-- A JSON encoder for what the script hands the page (strings, booleans, numbers, lists and records).
local function encode(value)
    local kind = type(value)
    if kind == "string" then
        return '"' .. value:gsub('[%c"\\]', function(c) return string.format("\\u%04x", c:byte()) end) .. '"'
    elseif kind == "boolean" or kind == "number" then
        return tostring(value)
    elseif kind == "table" then
        if #value > 0 or next(value) == nil then
            local parts = {}
            for _, item in ipairs(value) do parts[#parts + 1] = encode(item) end
            return "[" .. table.concat(parts, ",") .. "]"
        end
        local keys = {}
        for key in pairs(value) do keys[#keys + 1] = key end
        table.sort(keys)
        local parts = {}
        for _, key in ipairs(keys) do parts[#parts + 1] = encode(tostring(key)) .. ":" .. encode(value[key]) end
        return "{" .. table.concat(parts, ",") .. "}"
    end
    error("cannot encode " .. kind)
end

local state
local function reset()
    state = { disk = {}, data = {}, tables = {}, calls = {}, opened = {}, timers = {}, commands = {}, logs = {},
              convars = { gmod_language = "en" }, loading = false, configs = {}, existsFails = false, cookies = {} }
    state.disk[OLD_LAYOUT] = true
    MENU_DLL = true
    BRANCH = "x86-64"
    NativeLoaderBranchNotice = nil
    pnlMainMenu = {
        Call = function(_, js) state.calls[#state.calls + 1] = js end,
        HTML = { IsLoading = function() return state.loading end },
    }
end
local function record(value, url, extra)
    local bytes = extra or ('{\n  "version": "' .. value .. '",\n  "url": "' .. (url or URL .. value) .. '"\n}\n')
    state.disk[RECORD] = bytes
end
local function loader(value)
    state.data["native-loader/status.json"] = "STATUS"
    state.tables.STATUS = { schema = 1, loader_version = value }
end

function MsgN(text) state.logs[#state.logs + 1] = text end
function GetConVar(name)
    if state.convars[name] == nil then return nil end
    return { GetString = function() return state.convars[name] end }
end
file = {
    Exists = function(path, realm)
        if state.existsFails then error("file.Exists is unavailable") end
        eq(realm, "BASE_PATH", "realm")
        return state.disk[path] == true
    end,
    Open = function(path, mode, realm)
        eq(mode, "rb", "mode")
        eq(realm, "BASE_PATH", "realm")
        local bytes = state.disk[path]
        if type(bytes) ~= "string" then return nil end
        return { Size = function() return #bytes end, Close = function() end, Read = function(_, n) eq(n, #bytes, "read size") return bytes end }
    end,
    Read = function(path, realm)
        if realm == "DATA" then return state.data[path] end
        return nil
    end,
}
util = {
    JSONToTable = function(text) return state.tables[text] end,
    TableToJSON = function(value) state.configs[#state.configs + 1] = value return encode(value) end,
}
cookie = { GetString = function(key, default) local v = state.cookies[key] if v == nil then return default end return v end,
           Set = function(key, value) state.cookies[key] = value end }
timer = { Create = function(name, delay, reps, fn) state.timers[name] = fn end,
          Remove = function(name) state.timers[name] = nil end }
function IsInGame() return state.inGame == true end
local LATEST = "https://github.com/SheepyLord/Gmod-Workshop-RTX-Remix/releases/latest"
local READY_EN = "Your loader (%s) already runs on the Default Public Version: there is nothing to download."
concommand = { Add = function(name, fn) state.commands[name] = fn end }
gui = { OpenURL = function(url) state.opened[#state.opened + 1] = url end }

local function run(mirror)
    local source = assert(io.open(SCRIPT, "rb")):read("*a")
    -- The scenario's own Baidu link (none by default), whatever the shipped constant holds: empty, or the link filled
    -- in at a release.
    local replaced, count = source:gsub('local MIRROR_CN = "[^"\n]*"', function() return 'local MIRROR_CN = "' .. (mirror or "") .. '"' end)
    eq(count, 1, "MIRROR_CN constant")
    source = replaced
    __NATIVELOADER_MENU_API = { read = function(name)
        if name == "nativeloader/nativeloader/i18n_data.lua" then
            -- The Japanese ready line has a stray "%" that string.format refuses (scenario format).
            return 'return { ja = { ["RTX Remix for Garry\'s Mod: moving to the Default Public Version"] = "JA-TITLE", ' ..
                '["' .. READY_EN .. '"] = "JA-READY %s 100 %" } }'
        end
    end }
    local chunk = assert(loadstring(source, "@branch_notice.lua"))
    chunk()
    __NATIVELOADER_MENU_API = nil
end
local function config() return state.configs[#state.configs] end
local function silent(what)
    eq(#state.calls, 0, what .. ": calls to the page")
    eq(state.timers.NativeLoaderBranchNotice, nil, what .. ": timer")
    check(NativeLoaderBranchNotice and not NativeLoaderBranchNotice.Status(), what .. ": status")
end

local scenarios = {}

scenarios["shown"] = function()
    reset(); record("1.0.4"); loader("0.16.0"); run()
    eq(#state.calls, 1, "the page's half is installed at once")
    check(state.calls[1]:find("native-loader-branch-notice", 1, true), "the page's half is the notice's")
    check(state.timers.NativeLoaderBranchNotice, "installed again every two seconds")
    local c = config()
    eq(c.off, false, "off")
    eq(#c.steps, 3, "three steps")
    check(c.steps[1]:find("bin\\win64", 1, true), "the download step names bin\\win64")
    check(c.steps[2]:find("Beta Participation", 1, true), "the branch step uses Steam's words")
    check(c.steps[3]:find("64-bit", 1, true), "the start step")
    eq(c.ready, "", "no ready line")
    eq(#c.buttons, 1, "only the GitHub button without a Baidu link")
    eq(c.buttons[1].id, "release", "button id")
    eq(c.buttons[1].primary, true, "primary")
    NativeLoaderBranchNotice.Open("release")
    eq(state.opened[1], LATEST, "the latest release on GitHub")
    NativeLoaderBranchNotice.Open("mirror")
    NativeLoaderBranchNotice.Open("https://evil.test/")
    eq(#state.opened, 1, "nothing else opens")
    state.timers.NativeLoaderBranchNotice()
    eq(#state.calls, 2, "the timer installs again")
    state.commands.nativeloader_branch_notice_status()
    check(state.logs[#state.logs]:find("shown", 1, true), "status line: " .. state.logs[#state.logs])
end

scenarios["newer-record"] = function()
    reset(); record("1.2.0"); run()
    eq(#state.calls, 1, "a newer release shows it too")
    reset(); record("1.0.4-rc.1"); run()
    silent("a prerelease of the first loader is before it")
    reset(); record("10.0.0"); run()
    eq(#state.calls, 1, "versions compare as numbers")
    reset(); record("1.0.10"); run()
    eq(#state.calls, 1, "1.0.10 is after 1.0.4")
end

scenarios["old-record"] = function()
    for _, value in ipairs({ "0.16.0", "0.17.0", "1.0.3", "0.99.99" }) do
        reset(); record(value); loader("0.16.0"); run()
        silent("record " .. value)
    end
end

scenarios["shipped-record"] = function()
    -- The record this tree ships names a released loader that runs on the Default Public Version (1.0.4 since its
    -- release on 2026-12-03; before, it named 0.16.0 and the notice stayed off): with it the notice shows to a player
    -- on the x86-64 beta, with the download step for a loader older than that.
    reset()
    state.disk[RECORD] = assert(io.open(root .. "/companion/nativeloader/resource/loader-release.json", "rb")):read("*a")
    loader("0.16.0"); run()
    eq(#state.calls, 1, "the shipped record shows the notice")
    check(state.timers.NativeLoaderBranchNotice, "and keeps it")
    eq(#config().steps, 3, "with the download step")
end

scenarios["other-branches"] = function()
    for _, branch in ipairs({ "unknown", "dev", "prerelease", "chromium", "main", "X86-64", "", 42, false }) do
        reset(); record("1.0.4"); BRANCH = branch; run()
        silent("branch " .. tostring(branch))
    end
    reset(); record("1.0.4"); BRANCH = nil; run()
    silent("no BRANCH")
end

scenarios["layouts"] = function()
    -- The Default Public Version's 64-bit game says "x86-64" too: its layout keeps it out.
    reset(); record("1.0.4"); state.disk[OLD_LAYOUT] = nil; state.disk[NEW_LAYOUT] = true; run()
    silent("the default branch's 64-bit game")
    reset(); record("1.0.4"); state.disk[NEW_LAYOUT] = true; run()
    silent("both layouts")
    reset(); record("1.0.4"); state.disk[OLD_LAYOUT] = nil; run()
    silent("neither layout")
    reset(); record("1.0.4"); state.existsFails = true; run()
    silent("file.Exists raising")
end

scenarios["bad-record"] = function()
    reset(); run(); silent("no record")
    reset(); record("1.0.4", "https://evil.test/v1.0.4"); run(); silent("a foreign URL")
    reset(); record("1.0.4", URL .. "1.0.5"); run(); silent("another release's URL")
    reset(); record(nil, nil, '{"version":"1.0.4","url":"' .. URL .. '1.0.4","mirror_cn":"https://pan.baidu.com/s/1x"}'); run()
    silent("three fields (the loader's own reader refuses them)")
    reset(); record(nil, nil, '{"version":"1.0.4","version":"1.0.4"}'); run(); silent("duplicate keys")
    reset(); record(nil, nil, string.rep(" ", 1025)); run(); silent("too large")
    reset(); record(nil, nil, "not json"); run(); silent("not JSON")
    reset(); record("01.0.4"); run(); silent("leading zero")
    reset(); record("1.0.4+build"); run(); silent("build metadata")
end

scenarios["mirror"] = function()
    local link = "https://pan.baidu.com/s/1AbC-d_E?pwd=x1y2"
    reset(); record("1.0.4"); loader("0.16.0"); run(link)
    local c = config()
    eq(#c.buttons, 2, "the Baidu button with a link")
    eq(c.buttons[1].id, "release", "GitHub first, the main one")
    eq(c.buttons[2].id, "mirror", "then Baidu")
    eq(c.buttons[2].primary, false, "Baidu is the second")
    NativeLoaderBranchNotice.Open("mirror")
    eq(state.opened[1], link, "the Baidu link")
    for _, bad in ipairs({ "http://pan.baidu.com/s/1x", "https://pan.baidu.com.evil.test/s/1x", "https://evil.test/",
                           "https://pan.baidu.com/s/1x\" onload=\"x", "https://pan.baidu.com/" .. string.rep("a", 600) }) do
        reset(); record("1.0.4"); loader("0.16.0"); run(bad:gsub('"', '\\"'))
        eq(#config().buttons, 1, "no Baidu button for " .. bad)
        NativeLoaderBranchNotice.Open("mirror")
        eq(#state.opened, 0, "nothing opens for " .. bad)
    end
end

scenarios["ready"] = function()
    reset(); record("1.0.4"); loader("1.0.4"); state.disk[WSOCK32] = true; run()
    local c = config()
    eq(#c.steps, 2, "no download step with a loader that already runs there")
    eq(#c.buttons, 0, "no download buttons")
    check(c.ready:find("1.0.4", 1, true), "the ready line names the loader")
    NativeLoaderBranchNotice.Open("release")
    eq(#state.opened, 0, "no button, nothing to open")
    reset(); record("1.0.4"); state.data["native-loader/status.json"] = "BROKEN"; run()
    eq(#config().steps, 3, "an unreadable status shows the download step")
    -- Windows Defender removed loader 1.0.4's wsock32.dll: that loader runs on the x86-64 beta only (ADR 0324).
    reset(); record("1.0.4"); loader("1.0.4"); run()
    eq(#config().steps, 3, "without wsock32.dll the download step")
    eq(#config().buttons, 1, "and the download button")
    eq(config().ready, "", "no ready line")
end

-- ADR 0324: a whole 1.0.4 need not take 1.0.5. Its own reminder's "Don't remind me about 1.0.5" choice is made for it.
scenarios["not-needed"] = function()
    local IGNORED = "nativeloader.loader-update-ignored"
    reset(); record("1.0.5"); loader("1.0.4"); state.disk[WSOCK32] = true; run()
    eq(state.cookies[IGNORED], "1.0.5", "the reminder's own choice, made")
    eq(#config().steps, 2, "the notice: nothing to download")
    state.commands.nativeloader_branch_notice_status()
    check(state.logs[#state.logs]:find("1.0.4 is not reminded of 1.0.5", 1, true), "status line: " .. state.logs[#state.logs])
    -- On the default branch's game too: the reminder shows on both.
    reset(); record("1.0.5"); loader("1.0.4"); state.disk[WSOCK32] = true; state.disk[OLD_LAYOUT] = nil
    state.disk[NEW_LAYOUT] = true; run()
    eq(state.cookies[IGNORED], "1.0.5", "made on the default branch")
    silent("no notice there")
    -- A choice already made stays; an older one is replaced.
    reset(); state.cookies[IGNORED] = "1.0.4"; record("1.0.5"); loader("1.0.4"); state.disk[WSOCK32] = true; run()
    eq(state.cookies[IGNORED], "1.0.5", "replaced")
    -- Not for a 1.0.4 without its wsock32.dll, not for 0.16.0, not for a release after 1.0.5, not without a record.
    for _, case in ipairs({ { "1.0.4", "1.0.5", false }, { "0.16.0", "1.0.5", true }, { "1.0.4", "1.0.6", true },
                            { "1.0.5", "1.0.5", true }, { "1.0.4", nil, true } }) do
        reset(); if case[2] then record(case[2]) end; loader(case[1]); state.disk[WSOCK32] = case[3]; run()
        eq(state.cookies[IGNORED], nil, "no choice for " .. case[1] .. " and " .. tostring(case[2]))
    end
    -- Without the cookie library: nothing, no error.
    local saved = cookie; cookie = nil
    reset(); record("1.0.5"); loader("1.0.4"); state.disk[WSOCK32] = true; run()
    cookie = saved
    eq(#config().steps, 2, "the notice as ever")
end

scenarios["hide"] = function()
    reset(); record("1.0.4"); run()
    local timerFn = state.timers.NativeLoaderBranchNotice
    NativeLoaderBranchNotice.Open("hide")
    eq(state.timers.NativeLoaderBranchNotice, nil, "the periodic work stops")
    eq(#state.calls, 2, "the page is told once")
    check(state.calls[2]:find(".hidden = true", 1, true), "the page keeps it hidden: " .. state.calls[2])
    timerFn() -- a tick already queued when the click arrived sends nothing
    eq(#state.calls, 2, "nothing is sent after hide")
    eq(#state.opened, 0, "hide opens nothing")
    state.commands.nativeloader_branch_notice_status()
    check(state.logs[#state.logs]:find("hidden until the next start", 1, true), "status line: " .. state.logs[#state.logs])
end

scenarios["in-game"] = function()
    reset(); record("1.0.4"); state.inGame = true; run()
    eq(#state.calls, 0, "nothing while a game runs")
    check(state.timers.NativeLoaderBranchNotice, "the timer waits")
    state.timers.NativeLoaderBranchNotice()
    eq(#state.calls, 0, "still nothing in game")
    state.inGame = false
    state.timers.NativeLoaderBranchNotice()
    eq(#state.calls, 1, "back in the main menu")
end

scenarios["panel-late"] = function()
    reset(); record("1.0.4"); local panel = pnlMainMenu; pnlMainMenu = nil; run()
    eq(#state.calls, 0, "no menu panel yet")
    pnlMainMenu = { HTML = panel.HTML }
    state.timers.NativeLoaderBranchNotice()
    eq(#state.calls, 0, "a panel without Call: nothing, no error")
    pnlMainMenu = panel
    state.timers.NativeLoaderBranchNotice()
    eq(#state.calls, 1, "the timer installs once the panel is there")
end

scenarios["format"] = function()
    reset(); record("1.0.4"); loader("1.0.4"); state.disk[WSOCK32] = true; state.convars.gmod_language = "ja"; run()
    eq(config().ready, string.format(READY_EN, "1.0.4"), "a translation format refuses falls back to English")
    eq(config().title, "JA-TITLE", "the other lines stay translated")
    for _ = 1, 3 do state.timers.NativeLoaderBranchNotice() end
    state.convars.gmod_language = "en"; state.timers.NativeLoaderBranchNotice()
    state.convars.gmod_language = "ja"; state.timers.NativeLoaderBranchNotice()
    local said = 0
    for _, line in ipairs(state.logs) do if line:find("cannot be formatted", 1, true) then said = said + 1 end end
    eq(said, 1, "said once")
    eq(#state.calls, 6, "the notice is still shown")
end

scenarios["preview"] = function()
    reset(); record("0.16.0"); loader("0.16.0"); run()
    silent("an older record")
    state.commands.nativeloader_branch_notice_preview()
    eq(#state.calls, 1, "the preview shows it")
    check(state.timers.NativeLoaderBranchNotice, "and keeps it")
    eq(#config().steps, 3, "with the download step")
    NativeLoaderBranchNotice.Open("release")
    eq(state.opened[1], LATEST, "the same button")
    state.commands.nativeloader_branch_notice_preview()
    eq(#state.calls, 1, "a second preview adds nothing")
    reset(); record("0.16.0"); state.disk[OLD_LAYOUT] = nil; state.disk[NEW_LAYOUT] = true; run()
    state.commands.nativeloader_branch_notice_preview()
    silent("no preview in the default version's game")
end

scenarios["loading-page"] = function()
    reset(); record("1.0.4"); state.loading = true; run()
    eq(#state.calls, 0, "nothing queued while the page loads")
    state.loading = false
    state.timers.NativeLoaderBranchNotice()
    eq(#state.calls, 1, "installed once the page has loaded")
end

scenarios["translation"] = function()
    reset(); record("1.0.4"); state.convars.gmod_language = "ja"; run()
    eq(config().title, "JA-TITLE", "translated title")
    reset(); record("1.0.4"); state.data["nativeloader_companion/language.txt"] = "ja"; run()
    eq(config().title, "JA-TITLE", "the companion's saved language")
end

scenarios["not-menu"] = function()
    reset(); record("1.0.4"); MENU_DLL = nil; run()
    eq(#state.calls, 0, "outside the menu realm nothing")
    eq(NativeLoaderBranchNotice, nil, "no global")
end

local fn = scenarios[scenario]
if not fn then error("unknown scenario " .. tostring(scenario)) end
fn()
print("PASS " .. scenario)
