-- Execute the shipped autoruns up to the handoff to NikNaks. No game or native DLL is loaded.
local root = assert((...))
local base = root .. "/packages/fixes/"
local addons = base .. "garrysmod/garrysmod/addons/"
local fixes = addons .. "remixbinary/lua/autorun/cl_rtx.lua"
local water = addons .. "rtx_water/lua/rtx_water/cl_native.lua"
local debugAddon = base .. "source/debug/addon/lua/autorun/client/rtx_debug.lua"
local x, classic = "RTXFixesBinary", "RTXFixesBinaryMain"
local mismatch = "RTXFixesBinary: engine line mismatch (test)"
local handoff = {}

local function run(path, env)
    return pcall(setfenv(assert(loadfile(path)), env))
end

local function selection(layout, installed, failures, single)
    local calls, messages = {}, {}
    local env = setmetatable({
        -- Public build 25375506 reports this same value as the x86-64 beta.
        CLIENT = true, BRANCH = "x86-64", NativeLoaderRTXStart = function() return true end,
        file = { Exists = function(name, realm)
            assert(realm == "BASE_PATH")
            if name == "garrysmod/bin/win64/lua_shared.dll" then return layout == "classic" or layout == "both" end
            assert(name == "bin/win64/lua_shared.dll")
            return layout == "x" or layout == "both"
        end },
        game = { SinglePlayer = function() return single == true end },
        util = { IsBinaryModuleInstalled = function(name) return installed[name] == true end },
        print = function(message) messages[#messages + 1] = message end,
        require = function(name)
            if name == "niknaks" then error(handoff, 0) end
            calls[#calls + 1] = name
            if failures[name] then error(failures[name], 0) end
            if not installed[name] then error("missing " .. name, 0) end
        end
    }, {__index = _G})
    local ok, reason = run(fixes, env)
    return table.concat(calls, ","), reason, env, messages, ok
end

local both = {[x] = true, [classic] = true}
for _, layout in ipairs({"x", "classic", "both", "neither"}) do
    local trace, result, env, messages = selection(layout, both, {})
    local expectX = layout == "x" or layout == "neither"
    assert(trace == (expectX and x or classic) and #messages == 0)
    assert(result == handoff and env.NATIVELOADER_RTX_NORMAL_LOAD)
    assert(env.RTXFixesXNativeReady == expectX)
end
for _, layout in ipairs({"x", "classic"}) do
    local first = layout == "x" and x or classic
    local other = first == x and classic or x
    for _, message in ipairs({mismatch, mismatch .. " detail:17: extra", "lua/autorun/cl_rtx.lua:17: " .. mismatch}) do
        local trace, result, env, messages = selection(layout, both, {[first] = message})
        assert(trace == first .. "," .. other and result == handoff and #messages == 0)
        assert(env.RTXFixesXNativeReady == (other == x))
    end
    for _, failure in ipairs({"unresolved import", "another error: " .. mismatch, {}}) do
        local trace, result, env, messages = selection(layout, both, {[first] = failure})
        assert(trace == first and result == failure and not env.NATIVELOADER_RTX_NORMAL_LOAD and #messages == 0)
        trace, result, env, messages = selection(layout, both, {[first] = mismatch, [other] = failure})
        assert(trace == first .. "," .. other and result == failure and #messages == 0)
    end
    local last = "lua/autorun/cl_rtx.lua:19: " .. mismatch .. " (second)"
    local trace, result, env, messages = selection(layout, both, {[first] = mismatch, [other] = last})
    assert(trace == first .. "," .. other and result == last and not env.RTXFixesXNativeReady)
    assert(#messages == 1 and messages[1]:find(first .. " then " .. other, 1, true))
end
local trace, result, env, messages, ok = selection("classic", {}, {})
assert(ok and trace == "" and #messages == 1 and not env.NATIVELOADER_RTX_NORMAL_LOAD)
assert(messages[1] == "[gmRTX-cl] RTX Fixes binary module not installed, skipping client side code load.")
trace, result = selection("classic", {}, {}, true)
assert(trace == classic and result == "missing " .. classic)
trace, result = selection("classic", {[x]=true}, {})
assert(trace == classic and result == "missing " .. classic)

-- On classic, including a misidentified classic engine, neither optional binary may even be queried.
local function waterRealm(ready)
    return setmetatable({
        RTXFixesXNativeReady = ready, RTXWater = {cv = {}}, RTXWater_Data = {}, CONTENTS_WATER = 1, CONTENTS_SLIME = 2,
        bit = bit, CreateClientConVar = function(name) return {GetName = function() return name end} end,
        cvars = {AddChangeCallback = function() end}, NativeLoaderRTXStart = function() return true end,
        require = function() error("unexpected native load") end,
        ErrorNoHalt = function() error("unexpected error notice") end,
    }, {__index = _G})
end
for _, layout in ipairs({"classic", "x"}) do
    local _, _, ctx = selection(layout, both, layout == "x" and {[x] = mismatch} or {})
    local quiet = waterRealm(ctx.RTXFixesXNativeReady)
    assert(run(debugAddon, quiet))
    assert(run(water, quiet))
    assert(quiet.RTXWater.Native.Load() == false and not quiet.RTXWater.Native.tried)
end
local beta = waterRealm(true)
beta.util = {IsBinaryModuleInstalled = function() return false end}
assert(run(water, beta))
assert(not beta.RTXWater.Native.Load() and beta.RTXWater.Native.error == "not installed")
beta.util.IsBinaryModuleInstalled = function() return true end
assert(not beta.RTXWater.Native.Load() and beta.RTXWater.Native.tried)
print("PASS fixes selection, mismatch recovery and optional module gates")
