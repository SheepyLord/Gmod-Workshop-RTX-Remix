-- ADR 0336, ADR 0360 and ADR 0343: read-only reports and unsigned probes in a game this player hosts.
-- The two console commands are documented in nativeloader_debug.lua.md beside this file:
--   nativeloader_debug_report [all|session|sky|lights|remix]
--       Read-only reports, written to data/nativeloader_debug/reports/<name>.txt. Of other players only a count.
--   nativeloader_debug_run <name>
--       Runs data/nativeloader_debug/probes/<name>.txt once. The unsigned file must have
--       been written while the game runs (a probe kept from an earlier start is
--       refused), it comes from that folder alone (never from addons/ or a Lua path), and it runs only when the
--       command is typed or sent, never by itself. What it prints while it runs, and what it passes to debugout()
--       later (timers, hooks), goes to data/nativeloader_debug/out/<name>.txt.
-- Neither command is registered on another player's server: the client realm there has no console command a
-- server-side Lua probe could list, run through ConCommand or read from the command table (ADR 0343).
-- ADR 0206: nothing in a start where this machine's loader did not activate RTX (NativeLoaderRTXStart, set by
-- !!!!nativeloader_engine_guard.lua, which runs first).
if NativeLoaderRTXStart and not NativeLoaderRTXStart() then return end

local FOLDER = "nativeloader_debug"
local PROBES, OUT, REPORTS = FOLDER .. "/probes/", FOLDER .. "/out/", FOLDER .. "/reports/"
local MAX_PROBE = 1024 * 1024

-- ADR 0343: a game this player hosts is single-player or a listen server. Only there do the commands exist; the
-- check is repeated when one runs, since a realm can outlive its host state.
local function hostedHere()
    if game.SinglePlayer() then return true end
    local me = LocalPlayer()
    if not IsValid(me) then return false end
    local ok, host = pcall(function() return me:IsListenServerHost() end)
    return ok and host == true
end
-- When this game started, in file-time seconds: RealTime counts from the game's start. A probe written earlier is
-- refused; SLACK allows for file-time rounding.
local GAME_STARTED = os.time() - math.floor(RealTime())
local SLACK = 5

local function validName(name)
    name = string.lower(tostring(name or ""))
    if #name == 0 or #name > 48 or not name:match("^[%w_%-]+$") then return nil end
    return name
end

local function joined(...)
    local parts = {}
    for i = 1, select("#", ...) do
        local value = select(i, ...)
        if not (IsColor and IsColor(value)) then parts[#parts + 1] = tostring(value) end
    end
    return table.concat(parts, "\t")
end

local function utc() return os.date("!%Y-%m-%dT%H:%M:%SZ") end

---------------------------------------------------------------- reports (read-only)

local function convars(add, names)
    for _, name in ipairs(names) do
        local c = GetConVar(name)
        add("%s = %s", name, c and c:GetString() or "<none>")
    end
end

local reports = {}
reports.session = function(add)
    add("map: %s", game.GetMap())
    add("single player: %s; max players %d; players now %d", tostring(game.SinglePlayer()), game.MaxPlayers(),
        #player.GetAll())
    local me = LocalPlayer()
    add("listen server host: %s", tostring(IsValid(me) and me:IsListenServerHost() or false))
    add("gamemode: %s", engine.ActiveGamemode and engine.ActiveGamemode() or "?")
    add("RTX start: %s", NativeLoaderRTXStart and tostring(NativeLoaderRTXStart()) or "unknown")
    convars(add, {"sv_allowcslua", "sv_cheats", "r_novis", "r_3dsky", "mat_queue_mode", "gmod_mcore_test", "mat_dxlevel"})
    local payload = NATIVELOADER_CLIENT_PAYLOAD
    if not istable(payload) then
        add("verified multiplayer payload: none (single-player and listen games load the add-ons normally)")
        return
    end
    local errors = istable(payload.errors) and payload.errors or {}
    add("verified multiplayer payload: %d scripts loaded, %d errors", tonumber(payload.loaded) or 0, #errors)
    for _, reason in ipairs(errors) do add("  error: %s", tostring(reason)) end
    local packages = istable(payload.packages) and payload.packages or {}
    add("other RTX packages' Lua (ADR 0336): %s", #packages > 0 and table.concat(packages, ", ") or "none")
    local normal = istable(payload.normally_loaded) and payload.normally_loaded or {}
    add("loaded by the server instead: %s", #normal > 0 and table.concat(normal, ", ") or "none")
    local missing = {}
    for channel in pairs(istable(payload.missing_server_channels) and payload.missing_server_channels or {}) do
        missing[#missing + 1] = tostring(channel)
    end
    table.sort(missing)
    add("net channels the server lacks: %s", #missing > 0 and table.concat(missing, ", ") or "none")
    local delivered = istable(payload.server_entities) and payload.server_entities or {}
    add("entities the server delivered: %s", #delivered > 0 and table.concat(delivered, ", ") or "none")
end

reports.sky = function(add)
    local sky = NATIVELOADER_SKY
    if not istable(sky) or not isfunction(sky.status) then add("the companion's sky is not running") return end
    for _, line in ipairs(sky.status()) do add("%s", line) end
    local sent = isfunction(sky.sentOptions) and sky.sentOptions() or {}
    local options = {}
    for option in pairs(sent) do options[#options + 1] = option end
    table.sort(options)
    add("options this sky last gave Remix (%d):", #options)
    for _, option in ipairs(options) do add("  %s = %s", option, tostring(sent[option])) end
end

reports.lights = function(add)
    convars(add, {"rtx_lightupdater", "rtx_api_map_lights_autospawn", "rtx_api_map_lights_env_brightness_mult"})
    local library = istable(Light2RTX) and Light2RTX or nil
    if not library then add("Light2RTX: not loaded") return end
    for _, class in ipairs({"light", "light_spot", "light_environment", "env_projectedtexture", "light_dynamic"}) do
        local ok, list = pcall(library.GetEntriesByClassname, class)
        add("Light2RTX %s: %s", class, ok and istable(list) and tostring(#list) or "unknown")
    end
    add("Light2RTX map sun muted: %s", isfunction(library.EnvMuted) and tostring(library.EnvMuted()) or "unknown")
end

reports.remix = function(add)
    if not istable(RemixConfig) or not isfunction(RemixConfig.GetConfigVariable) then
        add("RemixConfig: not available")
        return
    end
    add("rtx.conf values (RemixConfig reads the file, not the live value; the sky report lists what the sky set):")
    for _, option in ipairs({"rtx.skyMode", "rtx.ignoreGameDirectionalLights", "rtx.ignoreGamePointLights",
        "rtx.ignoreGameSpotLights", "rtx.fallbackLightMode", "rtx.atmosphere.sunElevation",
        "rtx.atmosphere.numos.groundLevelAuto", "rtx.atmosphere.numos.groundLevelWorldUnits", "rtx.graphicsPreset",
        "rtx.upscalerType", "rtx.enableRaytracing"}) do
        local ok, value = pcall(RemixConfig.GetConfigVariable, option)
        add("  %s = %s", option, ok and tostring(value) or "error")
    end
    local debugRemix = istable(RTXDebug) and istable(RTXDebug.Remix) and RTXDebug.Remix or nil
    if debugRemix and isfunction(debugRemix.Vram) then
        local ok, vram = pcall(debugRemix.Vram)
        if ok and istable(vram) then
            for key, value in SortedPairs(vram) do add("  vram %s = %s", tostring(key), tostring(value)) end
        end
    end
end

local ORDER = {"session", "sky", "lights", "remix"}

-- A listen host may not have a LocalPlayer yet when autoruns run. Keep the callbacks private until that player
-- exists, and remove them if this client realm later belongs to another player's server.
local debugCommands, commandsRegistered, hostHooks, paused = {}, false, false, false
local function addDebugCommand(name, fn)
    debugCommands[name] = fn
end

addDebugCommand("nativeloader_debug_report", function(_, _, args)
    if not hostedHere() then
        print("[nativeloader] debug report: this is another player's server; reports run only in a game you host")
        return
    end
    local wanted = string.lower(tostring(args[1] or "all"))
    local names = wanted == "all" and ORDER or (reports[wanted] and {wanted}) or nil
    if not names then
        print("[nativeloader] debug report: one of all, " .. table.concat(ORDER, ", "))
        return
    end
    file.CreateDir(FOLDER .. "/reports")
    for _, name in ipairs(names) do
        local out = {string.format("-- %s report, %s, map %s", name, utc(), game.GetMap())}
        local function add(format, ...) out[#out + 1] = string.format(format, ...) end
        local ok, problem = pcall(reports[name], add)
        if not ok then out[#out + 1] = "error: " .. tostring(problem) end
        file.Write(REPORTS .. name .. ".txt", table.concat(out, "\n") .. "\n")
    end
    print(string.format("[nativeloader] debug report: data/%s%s.txt", REPORTS,
        #names == 1 and names[1] or ("{" .. table.concat(names, ",") .. "}")))
end)

---------------------------------------------------------------- unsigned probes

local running = false

local function refuse(name, why)
    print(string.format("[nativeloader] debug probe %s: not run: %s", name or "?", why))
end

addDebugCommand("nativeloader_debug_run", function(_, _, args)
    local name = validName(args[1])
    if not hostedHere() then
        refuse(name, "unsigned probes run only in a game this player hosts (single-player or a listen server)")
        return
    end
    if not name then
        refuse(nil, "give a name of letters, digits, _ or - (the file data/" .. PROBES .. "<name>.txt)")
        return
    end
    if running then refuse(name, "a probe is running") return end
    local path = PROBES .. name .. ".txt"
    if not file.Exists(path, "DATA") then refuse(name, "there is no data/" .. path) return end
    local written = tonumber(file.Time(path, "DATA")) or 0
    if written < GAME_STARTED - SLACK then
        refuse(name, "data/" .. path .. " was written before this game started; write it again while the game runs")
        return
    end
    local size = tonumber(file.Size(path, "DATA")) or 0
    if size <= 0 or size > MAX_PROBE then refuse(name, "it is empty or larger than 1 MiB") return end
    local code = file.Read(path, "DATA")
    if not isstring(code) or code:find("%z") then refuse(name, "it could not be read as text") return end
    file.CreateDir(FOLDER .. "/out")
    local outPath = OUT .. name .. ".txt"
    file.Write(outPath, string.format("-- probe %s, %s, map %s\n", name, utc(), game.GetMap()))
    local function debugout(...) file.Append(outPath, joined(...) .. "\n") end
    local chunk = CompileString(code, "nativeloader_debug/" .. name, false)
    if not isfunction(chunk) then
        debugout("compile error: " .. tostring(chunk))
        refuse(name, "it does not compile: " .. tostring(chunk))
        return
    end
    setfenv(chunk, setmetatable({debugout = debugout, DEBUG_PROBE = name}, {__index = _G, __newindex = _G}))
    -- What the probe prints while it runs also goes to its output.
    local saved = {print = print, Msg = Msg, MsgN = MsgN, MsgC = MsgC}
    _G.print = function(...) debugout(...) return saved.print(...) end
    _G.Msg = function(...) debugout(...) return saved.Msg(...) end
    _G.MsgN = function(...) debugout(...) return saved.MsgN(...) end
    _G.MsgC = function(...) debugout(...) return saved.MsgC(...) end
    running = true
    local began = SysTime()
    local ok, problem = xpcall(chunk, debug.traceback)
    local ms = (SysTime() - began) * 1000
    running = false
    for name_, fn in pairs(saved) do _G[name_] = fn end
    if ok then debugout(string.format("-- done in %.1f ms", ms)) else debugout("error: " .. tostring(problem)) end
    saved.print(string.format("[nativeloader] debug probe %s (unsigned, data/%s): %s in %.1f ms; output in data/%s",
        name, path, ok and "ran" or "failed", ms, outPath))
end)

local function removeDebugCommands()
    if not commandsRegistered then return end
    for name in pairs(debugCommands) do concommand.Remove(name) end
    commandsRegistered = false
end

local function syncDebugCommands()
    if paused then return end
    if not hostedHere() then
        removeDebugCommands()
        if hostHooks then
            hook.Remove("ShutDown", "nativeloader_debug_host")
            hook.Remove("InitPostEntity", "nativeloader_debug_host")
            hostHooks = false
        end
        return
    end
    if not hostHooks then
        hook.Add("ShutDown", "nativeloader_debug_host", function()
            paused = true
            removeDebugCommands()
        end)
        hook.Add("InitPostEntity", "nativeloader_debug_host", function()
            paused = false
            syncDebugCommands()
        end)
        hostHooks = true
    end
    if commandsRegistered then return end
    for name, fn in pairs(debugCommands) do concommand.Add(name, fn) end
    commandsRegistered = true
end

syncDebugCommands()
timer.Create("nativeloader_debug_host", 0.25, 0, syncDebugCommands)
