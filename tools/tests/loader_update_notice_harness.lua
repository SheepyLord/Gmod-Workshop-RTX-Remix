-- Runs the companion's real nativeloader/menu/loader_update.lua (ADR 0394) in a mocked menu realm: the RTX client
-- module's loader_update_* API, the loader's status.json, cookies, timers and the menu page's Call.
-- Usage: luajit <this> <repo> <scenario>. See the adjacent .md.
local root, scenario = ...
local SCRIPT = root .. "/companion/nativeloader/lua/nativeloader/menu/loader_update.lua"
local COOKIE = "nativeloader.loader-update-ignored"

local function eq(a, b, what) if a ~= b then error((what or "value") .. ": expected " .. tostring(b) .. ", got " .. tostring(a), 2) end end
local function check(value, what) if not value then error(what or "check failed", 2) end end

function istable(v) return type(v) == "table" end
function isstring(v) return type(v) == "string" end
function isfunction(v) return type(v) == "function" end
function IsValid(v) return v ~= nil end
function CompileString(source, name) return loadstring(source, name) end

local state
local function reset()
    state = {
        work = { work = "idle", version = "", message = "" },
        report = { why_not = "", no_offer = "", journal = "none", journal_version = "", loader = "1.0.5", offered = "1.1.0",
                   can_install = true },
        choices = { automatic = true, declined = {} },
        installs = 0, withdraws = 0, chosen = {}, calls = {}, configs = {}, timers = {}, commands = {}, logs = {},
        cookies = {}, convars = { gmod_language = "en" }, inGame = false,
    }
    MENU_DLL = true
    NativeLoaderUpdateNotice = nil
    NativeLoaderUpdateSession = nil
    NativeLoaderRTXClient = { ReviewUpdate = function() state.reviewed = true end }
    pnlMainMenu = {
        Call = function(_, js) state.calls[#state.calls + 1] = js end,
        HTML = { IsLoading = function() return false end },
    }
end

function MsgN(text) state.logs[#state.logs + 1] = text end
function GetConVar(name)
    if state.convars[name] == nil then return nil end
    return { GetString = function() return state.convars[name] end }
end
file = { Read = function(path, realm)
    if realm == "DATA" and path == "native-loader/status.json" then return "STATUS" end
end }
util = {
    JSONToTable = function(text) if text == "STATUS" then return { schema = 1, session_token = "TOKEN-1" } end end,
    TableToJSON = function(value) state.configs[#state.configs + 1] = value return "{}" end,
}
cookie = { GetString = function(key, default) local v = state.cookies[key] if v == nil then return default end return v end,
           Set = function(key, value) state.cookies[key] = value end }
timer = { Create = function(name, delay, reps, fn) state.timers[name] = fn end,
          Remove = function(name) state.timers[name] = nil end }
function IsInGame() return state.inGame end
concommand = { Add = function(name, fn) state.commands[name] = fn end }

local function copy(t) local out = {} for k, v in pairs(t) do out[k] = v end return out end
local function run(catalog)
    local api = {
        read = function(name)
            if name == "nativeloader/nativeloader/i18n_data.lua" then return catalog end
        end,
        loader_update_state = function()
            local out = copy(state.report)
            for k, v in pairs(state.work) do out[k] = v end
            return out
        end,
        loader_update_install = function()
            state.installs = state.installs + 1
            state.work = { work = "installing", version = state.report.offered, message = "" }
            return true
        end,
        loader_update_withdraw = function()
            state.withdraws = state.withdraws + 1
            state.work = { work = "withdrawing", version = state.report.journal_version, message = "" }
            return true
        end,
        loader_update_choices = function()
            if state.noChoices then return end
            return { automatic = state.choices.automatic, declined = state.choices.declined, known = not state.unreadable }
        end,
        loader_update_choose = function(automatic, version)
            state.chosen[#state.chosen + 1] = { automatic = automatic, version = version }
            if state.unreadable then return false end
            state.choices.automatic = automatic
            if version then state.choices.declined[#state.choices.declined + 1] = version end
            return true
        end,
    }
    __NATIVELOADER_MENU_API = api
    local source = assert(io.open(SCRIPT, "rb")):read("*a")
    assert(loadstring(source, "@loader_update.lua"))()
    __NATIVELOADER_MENU_API = nil
end
local function last() return state.configs[#state.configs] end
local function hiddenOnPage() return (state.calls[#state.calls] or ""):find("off: true", 1, true) ~= nil end
local function tick() if state.timers.NativeLoaderUpdateNotice then state.timers.NativeLoaderUpdateNotice() end end
local function ids(config)
    local out = {}
    for _, b in ipairs(config.buttons) do out[#out + 1] = b.id end
    return table.concat(out, ",")
end

local S = {}

-- Skipping a previous version is not a permanent opt-out. A player who
-- turned automatic installs off must still be asked for the new version.
function S.offer111()
    reset()
    state.report.loader, state.report.offered = "1.1.0", "1.1.1"
    state.cookies[COOKIE] = "1.1.0"
    state.choices.declined = { "1.1.0" }
    state.choices.automatic = false
    run()
    local c = last()
    eq(c.title, "RTX Remix loader update: 1.1.1", "current title")
    eq(state.installs, 0, "no automatic approval")
    eq(ids(c), "install,ok,skip", "offer choices")
    eq(#c.news, 4, "current summary")
    check(c.news[1]:find("Workshop", 1, true), "where the data stays")
    check(c.news[2]:find("first check", 1, true), "the first check")
    check(c.news[3]:find("ReShade", 1, true), "layer fix")
    check(c.news[4]:find("updates", 1, true), "reliability")
    NativeLoaderUpdateNotice.Open("install")
    eq(state.installs, 1, "single approval")
    eq(state.work.version, "1.1.1", "chosen version")
    reset()
    state.report.loader, state.report.offered = "1.1.0", "1.1.1"
    state.choices.declined = { "1.1.1" }
    run()
    eq(state.installs, 0, "current decline honored")
    eq(#state.configs, 0, "current decline keeps notice closed")
end

-- The default: a newer delivered loader installs by itself, the box says so with what is new, the loader's own
-- reminder stays away for this start.
function S.automatic()
    reset()
    run()
    eq(state.installs, 1, "installs started")
    eq(NativeLoaderUpdateSession, "TOKEN-1", "the reminder's session flag")
    local c = last()
    eq(c.title, "RTX Remix loader update: 1.1.0", "title")
    eq(c.status, "Getting the update ready...", "status while preparing")
    eq(#c.news, 4, "what is new in 1.1.0")
    eq(c.news_title, "What's new", "what's new heading")
    eq(ids(c), "dont", "buttons while preparing")
    eq(c.automatic, true, "the automatic tick")
    state.work = { work = "approved", version = "1.1.0", message = "" }
    tick()
    c = last()
    eq(c.status, "It will be installed when you close Garry's Mod.", "status once approved")
    eq(ids(c), "ok,dont", "buttons once approved")
    NativeLoaderUpdateNotice.Open("ok")
    check(hiddenOnPage(), "OK hides the box")
end

-- Declined before (the module's own record or the loader's cookie): nothing installs, nothing shows.
function S.declined()
    reset()
    state.choices.declined = { "1.1.0" }
    run()
    eq(state.installs, 0, "installs")
    eq(#state.configs, 0, "no box")
    eq(NativeLoaderUpdateSession, nil, "the reminder is left alone")
    reset()
    state.cookies[COOKIE] = "1.1.0"
    run()
    eq(state.installs, 0, "installs after the reminder's own choice")
    eq(#state.configs, 0, "no box after the reminder's own choice")
end

-- The file that holds the player's choices is there and does not say what they are (ADR 0454), or the module says
-- nothing about them: nothing installs by itself. The box offers Install; a choice that cannot be saved is said on the
-- console, and Skip still keeps the version away through the reminder's cookie.
function S.unreadable()
    reset()
    state.choices, state.unreadable = { automatic = false, declined = {} }, true
    run()
    eq(state.installs, 0, "nothing installs by itself")
    eq(ids(last()), "install,ok,skip", "buttons of the offer")
    eq(last().automatic, false, "the automatic tick is off")
    local _, _, why = NativeLoaderUpdateNotice.Status()
    check(why:find("does not say what the player chose", 1, true), "the status says why")
    NativeLoaderUpdateNotice.Open("automatic-on")
    check((state.logs[#state.logs] or ""):find("update-choices.json", 1, true), "the console names the file")
    NativeLoaderUpdateNotice.Open("skip")
    eq(state.cookies[COOKIE], "1.1.0", "Skip is kept in the cookie")
    reset()
    state.choices, state.unreadable = { automatic = false, declined = {} }, true
    run()
    NativeLoaderUpdateNotice.Open("install")
    eq(state.installs, 1, "Install starts the consent")
    reset()
    state.noChoices = true
    run()
    eq(state.installs, 0, "without an answer nothing installs by itself")
    eq(ids(last()), "install,ok,skip", "and the box offers it")
end

-- Automatic installs off: the box offers Install, Not now and Skip this version; Install starts the same consent.
function S.manual()
    reset()
    state.choices.automatic = false
    run()
    eq(state.installs, 0, "nothing installs by itself")
    local c = last()
    eq(c.status, "A new loader is ready to install. It is installed when you close Garry's Mod.", "offer")
    eq(ids(c), "install,ok,skip", "buttons of the offer")
    eq(c.automatic, false, "the automatic tick is off")
    NativeLoaderUpdateNotice.Open("install")
    eq(state.installs, 1, "Install starts the consent")
    eq(last().status, "Getting the update ready...", "status after Install")
    reset()
    state.choices.automatic = false
    run()
    NativeLoaderUpdateNotice.Open("skip")
    eq(state.chosen[1].version, "1.1.0", "Skip declines the version")
    eq(state.chosen[1].automatic, false, "Skip keeps the automatic choice")
    eq(state.cookies[COOKIE], "1.1.0", "Skip also quiets the loader's own reminder")
    check(hiddenOnPage(), "Skip hides the box")
end

-- An approval already waits: the box says so; Don't install withdraws it and declines the version for good.
function S.pending()
    reset()
    state.report.journal, state.report.journal_version = "pending", "1.1.0"
    state.report.can_install, state.report.no_offer, state.report.offered = false, "the RTX package delivers no newer loader", ""
    run()
    eq(state.installs, 0, "no second consent")
    eq(ids(last()), "ok,dont", "buttons of a waiting approval")
    NativeLoaderUpdateNotice.Open("dont")
    eq(state.withdraws, 1, "Don't install withdraws the approval")
    eq(state.chosen[1].version, "1.1.0", "and declines the version")
    eq(state.cookies[COOKIE], "1.1.0", "and quiets the loader's own reminder")
    eq(last().status, "Not installed. You can install it later with Check for a loader update in the RTX Remix diagnostics.", "withdrawn")
    eq(#last().news, 0, "no news once withdrawn")
end

-- Don't install while the consent is still being written: the withdrawal waits for it.
function S.dont_while_preparing()
    reset()
    run()
    NativeLoaderUpdateNotice.Open("dont")
    eq(state.withdraws, 0, "not withdrawn while the consent is written")
    check(state.timers["NativeLoaderUpdateNotice.Withdraw"], "a timer waits for the consent")
    state.work = { work = "approved", version = "1.1.0", message = "" }
    state.report.journal, state.report.journal_version = "pending", "1.1.0"
    state.timers["NativeLoaderUpdateNotice.Withdraw"]()
    eq(state.withdraws, 1, "withdrawn once the consent is written")
end

-- The consent could not be made: the loader's sentence, Review update (the loader's own window) and OK.
function S.failed()
    reset()
    run()
    state.work = { work = "failed", version = "1.1.0", message = "The release asset is missing." }
    tick()
    local c = last()
    eq(c.status, "The update could not be prepared: The release asset is missing.", "failure")
    eq(ids(c), "review,ok", "buttons after a failure")
    NativeLoaderUpdateNotice.Open("review")
    eq(state.reviewed, true, "Review update opens the loader's own window")
end

-- Not this module's loader (0.16.0, an unknown one): no box, the loader's own reminder as before.
function S.not_eligible()
    reset()
    state.report.why_not = "this loader cannot update itself"
    run()
    eq(state.installs, 0, "installs")
    eq(#state.configs, 0, "no box")
    eq(NativeLoaderUpdateSession, nil, "the reminder is left alone")
end

-- The tick changes the stored choice.
function S.choice()
    reset()
    run()
    NativeLoaderUpdateNotice.Open("automatic-off")
    eq(state.chosen[1].automatic, false, "turned off")
    eq(state.chosen[1].version, nil, "no version declined")
    eq(last().automatic, false, "the tick follows")
end

-- In the player's language, from the companion's catalog; a version without lines shows none.
function S.language()
    reset()
    state.convars.gmod_language = "zh-CN"
    run('return { ["zh-CN"] = { ["RTX Remix loader update: %s"] = "RTX Remix 加载器更新：%s", ["What\'s new"] = "更新内容" } }')
    eq(last().title, "RTX Remix 加载器更新：1.1.0", "translated title")
    eq(last().news_title, "更新内容", "translated heading")
    reset()
    state.report.offered = "9.9.9"
    run()
    eq(#last().news, 0, "no lines for an unknown version")
    eq(last().news_title, "", "no heading without lines")
end

-- The preview shows the box for a screenshot whatever the start decided, and installs, withdraws and stores nothing.
function S.preview()
    reset()
    state.report.can_install, state.report.no_offer, state.report.offered = false, "the RTX package delivers no newer loader", ""
    run()
    eq(#state.configs, 0, "no box before the preview")
    state.commands.nativeloader_loader_update_preview(nil, nil, { "1.1.0", "offered" })
    local c = last()
    eq(c.title, "RTX Remix loader update: 1.1.0", "preview title")
    eq(ids(c), "install,ok,skip", "the offer's buttons")
    eq(#c.news, 4, "what is new")
    NativeLoaderUpdateNotice.Open("install")
    eq(state.installs, 0, "a preview installs nothing")
    eq(#state.chosen, 0, "a preview stores nothing")
    check(hiddenOnPage(), "a preview's button hides it")
    eq(NativeLoaderUpdateSession, nil, "the reminder is left alone")
end

local fn = S[scenario]
if not fn then error("unknown scenario " .. tostring(scenario)) end
fn()
print("PASS " .. scenario)
