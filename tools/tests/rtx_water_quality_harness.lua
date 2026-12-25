-- GitHub issue 32 (ADR 0374): RTX Water's simulation quality. The shipped cl_data.lua, cl_core.lua and cl_ripples.lua
-- run under LuaJIT with GMod stood in; the native core is a stand-in that records what Lua asks of it.
-- luajit rtx_water_quality_harness.lua <rtx_water lua folder> <scenario>; prints PASS <scenario>.
-- Scenarios: defaults, old_defaults, chosen, ultra, ultra_old_core, high, lua_path.
local dir, scenario = arg[1], arg[2]
assert(dir and scenario, "usage: rtx_water_quality_harness.lua <lua/rtx_water> <scenario>")
local function eq(a, b, why) if a ~= b then error((why or "") .. ": " .. tostring(a) .. " ~= " .. tostring(b), 2) end end

-- Anything not stood in below: a callable, indexable nothing.
local STUB = newproxy(true)
do
    local mt = getmetatable(STUB)
    mt.__index = function() return STUB end
    mt.__call = function() return STUB end
    mt.__concat = function(a, b) return tostring(a) .. tostring(b) end
end
setmetatable(_G, {__index = function(_, name)
    if name == "RTXWaterNative" or name == "RTXWater_Data" or name == "RTXWater" then return nil end
    if type(name) == "string" and name:match("^[A-Z][A-Z0-9_]*$") then return 0 end
    return STUB
end})
CLIENT, SERVER = true, false
function istable(v) return type(v) == "table" end
function isstring(v) return type(v) == "string" end
function isnumber(v) return type(v) == "number" end
function tobool(v) return v ~= nil and v ~= false and v ~= 0 and v ~= "0" end
function Color(r, g, b, a) return {r = r, g = g, b = b, a = a} end
function math.Clamp(v, lo, hi) return math.max(lo, math.min(hi, v)) end
bit = {lshift = function(a, b) return a * 2 ^ b end, bor = function(a, b) return a + b end, band = function() return 0 end}
string.Explode = function(sep, s) local t = {} for w in (s .. sep):gmatch("(.-)" .. sep) do t[#t + 1] = w end return t end
local saved = {}
if scenario == "old_defaults" then saved = {rtx_water_interaction_quality = "2", rtx_water_interaction_rate = "30"} end
if scenario == "chosen" then saved = {rtx_water_interaction_quality = "1", rtx_water_interaction_rate = "45"} end
local convars, defaults = {}, {}
function CreateClientConVar(name, default)
    defaults[name] = default
    if convars[name] == nil then convars[name] = saved[name] or default end
    local c = {}
    function c:GetName() return name end
    function c:GetString() return convars[name] end
    function c:GetInt() return math.floor(tonumber(convars[name]) or 0) end
    function c:GetFloat() return tonumber(convars[name]) or 0 end
    function c:GetBool() return (tonumber(convars[name]) or 0) ~= 0 end
    function c:GetDefault() return default end
    function c:SetString(v) convars[name] = tostring(v) end
    function c:SetInt(v) convars[name] = tostring(v) end
    return c
end
function GetConVar(name) if convars[name] ~= nil then return CreateClientConVar(name, defaults[name]) end end
function RunConsoleCommand(name, v) convars[name] = tostring(v) end
cvars = {AddChangeCallback = function() end}
concommand = {Add = function() end}
hook = {Add = function() end, Remove = function() end, Run = function() end}
timer = {Create = function() end, Remove = function() end, Simple = function() end}
local now, real, frame = 100, 100, 1
function CurTime() return now end
function RealTime() return real end
function FrameNumber() return frame end
function EyePos() return {x = 0, y = 0, z = 64} end
function EyeVector() return {x = 1, y = 0, z = 0} end
render = {GetViewSetup = function() return {fov = 90} end}
function Material() return {IsError = function() return true end} end

-- The native core: what Lua asked of it.
local native = {updates = {}, waves = {}}
local function core(maxDetail)
    RTXWaterNative = {
        MaxDetail = maxDetail,
        SetWaves = function(t) native.waves[#native.waves + 1] = t end,
        Update = function(time, ex, ey, ez, fx, fy, fz, cos, n, budget, near, far)
            native.updates[#native.updates + 1] = {n = n, budget = budget, near = near, far = far, frame = frame}
            return 0, 0, 0
        end,
        ClearRipples = function() end,
        Stats = function() return {bodies = 0} end,
    }
end

RTXWater = {}
dofile(dir .. "/cl_data.lua")
dofile(dir .. "/cl_core.lua")
local W = RTXWater
W.Surface = {TILE = 64, tileKey = function() end, built = true, repeatUnits = 256, LuaFits = function() return true end}
W.Splash = {Think = function() end, Busy = function() return false end}
W.Bodies = {Step = function() end}
dofile(dir .. "/cl_ripples.lua")
local R = W.Ripples

local function configure(native_, quality)
    convars.rtx_water_interaction_quality = tostring(quality)
    local s = W.Resolve()
    s.native, s.interaction = native_, true
    R.Configure(s)
    return s
end
local function frames(count)
    native.updates = {}
    for _ = 1, count do frame = frame + 1 real = real + 1 / 144 now = now + 1 / 144 R.Wake() R.Update() end -- somebody is at the water all the time
    return native.updates
end

if scenario == "defaults" then
    -- A new player: High and 60 wave updates a second, the simulation quality reaching Ultra.
    eq(defaults.rtx_water_interaction_quality, "3", "the default quality")
    eq(defaults.rtx_water_interaction_rate, "60", "the default update rate")
    eq(W.Resolve().quality, 3, "resolved quality")
    convars.rtx_water_interaction_quality = "4"
    eq(W.Resolve().quality, 4, "Ultra is clamped away")
    eq(W.MoveOldDefaults(), true, "the first start did not record the defaults")
    eq(convars.rtx_water_defaults, tostring(W.DEFAULTS_VERSION), "the defaults version")
elseif scenario == "old_defaults" then
    -- A game that kept the old defaults is moved to the new ones once; later choices stay.
    eq(W.MoveOldDefaults(), true, "not moved")
    eq(convars.rtx_water_interaction_quality, "3", "Medium kept")
    eq(convars.rtx_water_interaction_rate, "60", "30 updates kept")
    convars.rtx_water_interaction_quality = "2"
    eq(W.MoveOldDefaults(), false, "moved twice")
    eq(convars.rtx_water_interaction_quality, "2", "a later choice of Medium was undone")
elseif scenario == "chosen" then
    W.MoveOldDefaults()
    eq(convars.rtx_water_interaction_quality, "1", "a chosen Low was changed")
    eq(convars.rtx_water_interaction_rate, "45", "a chosen rate was changed")
elseif scenario == "ultra" then
    -- A core that draws between its nodes: 32 a tile side out to the far water, 120 steps a second, every frame.
    core(32)
    configure(true, 4)
    eq(native.waves[#native.waves].step, 1 / 120, "Ultra's simulation step")
    local u = frames(4)
    eq(#u, 4, "Ultra did not update every frame at 144 frames a second")
    eq(u[1].n, 32, "Ultra's nodes a tile side")
    eq(u[1].near, 1400, "Ultra's full-detail distance") eq(u[1].far, 3200, "Ultra's far distance")
    assert(u[1].budget >= 100000 and u[1].budget <= 150000, "Ultra's vertex budget within the core's check")
elseif scenario == "ultra_old_core" then
    -- An older core never gets 32 nodes or a step it does not know.
    core(nil)
    configure(true, 4)
    eq(native.waves[#native.waves].step, nil, "a step sent to a core that does not know it")
    local u = frames(1)
    eq(u[1].n, 16, "32 nodes asked of an older core")
    eq(u[1].far, 3200, "Ultra's far distance with an older core")
elseif scenario == "high" then
    -- High on the new core: its 60 steps a second (a step told), 16 nodes, 60 updates a second.
    core(32)
    configure(true, 3)
    eq(native.waves[#native.waves].step, 1 / 60, "High's simulation step")
    local u = frames(144)
    eq(u[1].n, 16, "High's nodes a tile side")
    eq(u[1].near, 900, "High's full-detail distance") eq(u[1].far, 2200, "High's far distance")
    assert(#u >= 58 and #u <= 61, "High did not update 60 times a second: " .. #u)
elseif scenario == "lua_path" then
    -- Without the native core: Ultra is High's 16 cells a tile out to farther water.
    configure(false, 4)
    eq(R.quality.n, 16, "the Lua path's Ultra cells")
    eq(R.far, 3200, "the Lua path's Ultra far distance")
    configure(false, 3)
    eq(R.far, 2200, "High's far distance on the Lua path")
else
    error("unknown scenario " .. tostring(scenario))
end
print("PASS " .. scenario)
