-- Run the packaged client autorun until its first map read. Simulate require reporting a missing
-- Lua file to the host before raising the catchable error returned to the caller.
local source, server, files = ...
local moduleFile = "includes/modules/niknaks.lua"
local moduleInit = "includes/modules/niknaks/init.lua"
local atMap = {}

local function run(o)
    local report = {lookups = 0, attempts = 0, networkErrors = 0, binaries = 0}
    local env = setmetatable({
        CLIENT = true,
        NativeLoaderRTXStart = function() return o.normal end,
        NATIVELOADER_VERIFIED_MULTIPLAYER = o.verified,
        NikNaks = o.loaded and {} or nil,
        util = {IsBinaryModuleInstalled = function() return true end},
        game = {SinglePlayer = function() return false end},
        file = {Exists = function(path, mount)
            if mount == "BASE_PATH" then return false end
            assert(mount == "LUA" and (path == moduleFile or path == moduleInit), path)
            report.lookups = report.lookups + 1
            return path == o.available
        end},
    }, {__index = _G})
    env.require = function(which)
        if which == "RTXFixesBinary" then report.binaries = report.binaries + 1 return end
        assert(which == "niknaks", which)
        report.attempts = report.attempts + 1
        if not o.available then
            report.networkErrors = report.networkErrors + 1
            error("missing optional module")
        end
        if o.broken then error("failed to initialise") end
        env.NikNaks = {}
    end
    env.include = function(path)
        assert(path == "remixlua/rtx_map.lua", path)
        env.RTXMap = {Start = function()
            report.atMap = env.NikNaks and "niknaks" or "reader"
            error(atMap, 0)
        end}
    end

    local ok, why = pcall(setfenv(assert(loadfile(source)), env))
    if not (o.normal or o.verified) then
        assert(ok and report.binaries == 0 and not report.atMap, "off switch")
    else
        assert(not ok and why == atMap and report.binaries == 1, tostring(why))
        assert((env.NATIVELOADER_RTX_NORMAL_LOAD == true) == (o.normal == true), "normal load marker")
    end
    return report
end

local off = run({})
assert(off.lookups == 0 and off.attempts == 0)
for _, mode in ipairs({"verified", "normal"}) do
    local absent = run({[mode] = true})
    assert(absent.atMap == "reader" and absent.networkErrors == 0 and absent.attempts == 0, "missing module reported")
    for _, path in ipairs({moduleFile, moduleInit}) do
        local supplied = run({[mode] = true, available = path})
        assert(supplied.atMap == "niknaks" and supplied.attempts == 1 and supplied.networkErrors == 0, path)
    end
    local broken = run({[mode] = true, available = moduleFile, broken = true})
    assert(broken.atMap == "reader" and broken.attempts == 1, "broken module blocked fallback")
    local loaded = run({[mode] = true, loaded = true})
    assert(loaded.lookups == 0 and loaded.attempts == 0 and loaded.atMap == "niknaks", "loaded module replaced")
end

local expected = {}
for path in assert(files):gmatch("[^|]+") do expected[path] = true end
assert(expected["remixlua/rtx_map.lua"] and expected["patcher/cl_init.lua"])

local function host(active, allow, provider, broken)
    local sent, included, loaded = {}, {}, 0
    local function unchanged() error("server settings were changed") end
    local env = setmetatable({
        SERVER = true,
        NativeLoaderRTXStart = function() return active end,
        RunConsoleCommand = unchanged,
        GetConVar = function(name)
            assert(name == "sv_allowcslua")
            return {GetBool = function() return allow end, SetBool = unchanged, SetInt = unchanged}
        end,
        CreateConVar = function(name)
            assert(name == "rtx_rt_debug_sv")
            return {GetBool = function() return false end}
        end,
        require = function(name)
            assert(name == "niknaks")
            loaded = loaded + 1
            if broken then error("installed but unavailable") end
        end,
        file = {
            Exists = function(path, realm)
                assert(realm == "LUA" and (path == moduleFile or path == moduleInit))
                return path == provider
            end,
            Find = function(pattern)
                if pattern == "remixlua/sh/*.lua" then return {"sh_flashlight_override.lua"} end
                if pattern == "remixlua/sv/*.lua" then return {"sv_skybox_fix.lua"} end
                return {"unrelated_addon.lua"}
            end
        },
        AddCSLuaFile = function(path)
            assert(not sent[path], "duplicate registration: " .. path)
            sent[path] = true
        end,
        include = function(path) included[path] = true end,
        print = function() end,
        util = {AddNetworkString = function() end},
        hook = {Add = function() end},
        net = {Receive = function() end}
    }, {__index = _G})
    setfenv(assert(loadfile(server)), env)()
    if not active then
        assert(not next(sent) and not next(included) and loaded == 0, "server ran despite off switch")
        return
    end
    assert(loaded == (provider and 1 or 0), "wrong optional server lookup")
    assert(included["remixlua/sh/sh_flashlight_override.lua"] and included["remixlua/sv/sv_skybox_fix.lua"])
    for path in pairs(expected) do assert(sent[path], "missing on guest: " .. path) end
    for path in pairs(sent) do assert(expected[path], "unexpected file sent: " .. path) end
end

for _, allow in ipairs({false, true}) do
    host(false, allow, moduleFile)
    host(true, allow)
    host(true, allow, moduleFile)
    host(true, allow, moduleInit)
    host(true, allow, moduleFile, true)
end
print("PASS verified map reader")
