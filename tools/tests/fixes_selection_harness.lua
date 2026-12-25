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

local function selection(layout, installed, failures, single, autorun)
    local calls, messages = {}, {}
    local env = setmetatable({
        -- Public build 25375506 reports this same value as the x86-64 beta.
        CLIENT = true, BRANCH = "x86-64", NativeLoaderRTXStart = function() return true end,
        file = { Exists = function(name, realm)
            if realm == "LUA" then
                assert(name == "includes/modules/niknaks.lua" or name == "includes/modules/niknaks/init.lua")
                return false
            end
            assert(realm == "BASE_PATH")
            if name == "garrysmod/bin/win64/lua_shared.dll" then return layout == "classic" or layout == "both" end
            assert(name == "bin/win64/lua_shared.dll")
            return layout == "x" or layout == "both"
        end },
        game = { SinglePlayer = function() return single == true end },
        util = { IsBinaryModuleInstalled = function(name) return installed[name] == true end },
        print = function(message) messages[#messages + 1] = message end,
        -- ADR 0390: NikNaks' require does not stop the autorun; the fixes' map interface is included next, which is
        -- where this harness stops now.
        CreateClientConVar = function() return { GetBool = function() return false end } end,
        include = function(name)
            if name == "remixlua/rtx_map.lua" then error(handoff, 0) end
            error("unexpected include " .. tostring(name), 0)
        end,
        require = function(name)
            if name == "niknaks" then error(handoff, 0) end
            calls[#calls + 1] = name
            if failures[name] then error(failures[name], 0) end
            if not installed[name] then error("missing " .. name, 0) end
        end
    }, {__index = _G})
    local ok, reason = run(autorun or fixes, env)
    return table.concat(calls, ","), reason, env, messages, ok, calls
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
    for _, message in ipairs({mismatch, mismatch .. " detail:17: extra", "lua/autorun/cl_rtx.lua:17: " .. mismatch,
                              (root:match("^%a:") or "T:") .. "/fixture.lua:17: " .. mismatch}) do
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

-- Every optional load uses the helper actually published by this fixes autorun.
local function optionalEnv(env, messages)
    env.RTXWater, env.RTXWater_Data = {cv = {}}, {}
    env.CONTENTS_WATER, env.CONTENTS_SLIME = 1, 2
    env.CreateClientConVar = function(name)
        return {GetName = function() return name end, GetBool = function() return true end}
    end
    env.include = function(name)
        assert(name == "rtx_water/previous_native.lua")
        return setfenv(assert(loadfile(addons .. "rtx_water/lua/" .. name)), env)()
    end
    env.cvars = {AddChangeCallback = function() end}
    env.RTXWaterNative = {Init = function() return true end}
    env.RTXDebug = {Status = function() return {process_id = 1} end}
    env.hook = {Add = function() end}
    env.file.CreateDir = function() end
    env.MsgN = function() end
    env.ErrorNoHalt = function(message) messages[#messages + 1] = message end
end

local function openOptional(name, env)
    if name == "rtxdebug" then return run(debugAddon, env) end
    assert(run(water, env))
    return pcall(env.RTXWater.Native.Load)
end

for _, name in ipairs({"rtxwater", "rtxdebug"}) do
    for _, layout in ipairs({"x", "classic"}) do
        local first = layout == "x" and name or name .. "Main"
        local second = layout == "x" and name .. "Main" or name
        local installed = {[x]=true, [classic]=true, [first]=true, [second]=true}
        local mismatch = "lua/autorun/test.lua:3: " .. name .. ": engine line mismatch (fixture)"
        for _, scenario in ipairs({"success", "retry", "unrelated", "retry error", "double mismatch", "absent"}) do
            local failures = {}
            if scenario == "retry" or scenario == "retry error" or scenario == "double mismatch" then failures[first] = mismatch end
            if scenario == "unrelated" then failures[first] = "other: " .. mismatch end
            if scenario == "retry error" then failures[second] = "link failure" end
            if scenario == "double mismatch" then failures[second] = mismatch end
            if scenario == "absent" then installed[first], installed[second] = nil, nil end
            local _, _, env, messages, _, calls = selection(layout, installed, failures)
            optionalEnv(env, messages)
            local ok, value = openOptional(name, env)
            if scenario == "absent" then
                assert(ok and #calls == 1)
                if name == "rtxwater" then
                    assert(not value and not env.RTXWater.Native.tried and env.RTXWater.Native.error == "not installed")
                    installed[first] = true
                    assert(env.RTXWater.Native.Load() and calls[2] == first)
                else
                    assert(#messages == 1 and messages[1]:find("require failed", 1, true))
                end
            else
                assert(calls[2] == first)
                local retry = failures[first] == mismatch
                assert(#calls == (retry and 3 or 2) and (not retry or calls[3] == second))
                if scenario == "success" or scenario == "retry" then
                    assert(ok and (name == "rtxdebug" and env.RTXDebug.DispatchRequest or value))
                else
                    assert(not ok and value == (retry and failures[second] or failures[first]))
                    if name == "rtxwater" then assert(not env.RTXWater.Native.Wanted()) end
                end
            end
        end
    end
end
for _, pair in ipairs({{{}, {}}, {both, {[x]=mismatch, [classic]=mismatch}}, {both, {[x]="refused"}}}) do
    local _, _, env, messages, _, calls = selection("x", pair[1], pair[2])
    optionalEnv(env, messages)
    local before = #calls
    assert(run(debugAddon, env))
    assert(run(water, env))
    assert(not env.RTXWater.Native.Wanted() and not env.RTXWater.Native.tried and #calls == before)
end

local _, _, env, messages = selection("classic", {[classic]=true, rtxwaterMain=true}, {})
optionalEnv(env, messages)
env.RTXWaterNative.Init = function() return false, "unrecognised render queue" end
assert(run(water, env))
assert(not env.RTXWater.Native.Wanted() and env.RTXWater.Native.error == "unrecognised render queue")
local _, _, env, messages = selection("x", {[x]=true, rtxwater=true}, {rtxwater="missing dependency"})
optionalEnv(env, messages)
assert(run(water, env))
assert(not env.RTXWater.Native.Wanted() and env.RTXWater.Native.error == "missing dependency")
assert(#messages == 1 and messages[1]:find("missing dependency", 1, true))
assert(not env.RTXWater.Native.Wanted() and #messages == 1)
local previous = base .. "licenses/rtxdebug/client-layout/tests/previous/"
for _, autorun in ipairs({previous .. "fixes.lua.txt", fixes}) do
    for _, oldAdapters in ipairs({true, false}) do
        local _, result, env, messages, _, calls = selection("x", {[x]=true,rtxwater=true,rtxdebug=true}, {}, false, autorun)
        assert(result == handoff and env.RTXFixesXNativeReady and env.NATIVELOADER_RTX_NORMAL_LOAD)
        optionalEnv(env, messages)
        assert(run(oldAdapters and previous .. "water.lua.txt" or water, env))
        assert(env.RTXWater.Native.Load())
        assert(run(oldAdapters and previous .. "debug.lua.txt" or debugAddon, env))
        assert(table.concat(calls,",") == "RTXFixesBinary,rtxwater,rtxdebug" and env.RTXDebug.DispatchRequest)
    end
end

-- A rendering refusal leaves a separate draw hook until even delayed retirements finish.
local _, _, ctx, msg = selection("x",{[x]=true,rtxwater=true},{})
optionalEnv(ctx,msg)
local hooks, frame, shutdowns, flushes, marker = {}, 0, 0, 0, false
ctx.CreateClientConVar = function(name)
    return {GetName=function() return name end, GetBool=function() return name ~= "rtx_water_cleanup_pending" or marker end,
            SetBool=function(_, b) marker=b end}
end
ctx.hook={Add=function(_,n,fn) hooks[n]=fn end,Remove=function(_,n) hooks[n]=nil end}
ctx.FrameNumber=function() frame=frame+1 return frame end
local clock=0 ctx.RealTime=function() return clock end
ctx.RTXWater.ScheduleRefresh=function() ctx.RTXWater.Native.Stop() end
ctx.RTXWaterNative.Shutdown=function() shutdowns=shutdowns+1 end
ctx.RTXWaterNative.Flush=function()
    flushes=flushes+1
    return flushes>2,flushes>=5
end
assert(run(water,ctx) and ctx.RTXWater.Native.Load())
-- One refused picture is not the end; only when it stays so for some seconds.
ctx.RTXWater.Native.Frame()
assert(ctx.RTXWater.Native.ok and shutdowns==0 and not marker)
flushes, clock = 0, 60
ctx.RTXWater.Native.Frame()
assert(not ctx.RTXWater.Native.ok and shutdowns==1 and marker)
for i=2,5 do
    assert(hooks.RTXWater_NativeStop)
    hooks.RTXWater_NativeStop(false,false)
    assert(marker == (i<5))
end
assert(not hooks.RTXWater_NativeStop and flushes==5)
marker=true
ctx.RTXWaterNative=nil
local core={Flush=function() return true,true end}
ctx.RTXFixesLoadNative=function(name) assert(name=="rtxwater"); ctx.RTXWaterNative=core; return name end
hooks.RTXWater_ResumeRetirement()
assert(hooks.RTXWater_NativeStop)
hooks.RTXWater_NativeStop(false,false)
assert(not marker and not hooks.RTXWater_NativeStop)
print("PASS fixes selection, mismatch recovery and optional module gates")
