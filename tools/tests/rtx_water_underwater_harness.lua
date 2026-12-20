-- RTX Water's view from under the water (GitHub issue 46, the RTX package's ADR 0440): what cl_native.lua's N.Frame
-- tells the native core each drawn frame. The shipped cl_data.lua, cl_core.lua, cl_surface.lua and cl_native.lua run
-- under LuaJIT with GMod stood in.
-- luajit rtx_water_underwater_harness.lua <rtx_water lua folder> <scenario>; prints PASS <scenario>.
-- Scenarios: in_water, in_slime, out_of_water, once_a_frame, switch_off, older_core, core_off.
local dir, scenario = arg[1], arg[2]
assert(dir and scenario, "usage: rtx_water_underwater_harness.lua <lua/rtx_water> <scenario>")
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
    if name == "RTXWaterNative" or name == "RTXWater_Data" or name == "RTXWater" or name == "RTXFixesLoadNative"
        or name == "RTXFixesXNativeReady" then return nil end
    if type(name) == "string" and name:match("^[A-Z][A-Z0-9_]*$") then return 0 end
    return STUB
end})
CLIENT, SERVER = true, false
-- Source's contents bits (bspflags.h): the engine answers util.PointContents with these.
CONTENTS_SLIME, CONTENTS_WATER = 0x10, 0x20
bit = require("bit")
function istable(v) return type(v) == "table" end
function isstring(v) return type(v) == "string" end
function Color(r, g, b, a) return {r = r, g = g, b = b, a = a} end
function math.Clamp(v, lo, hi) return math.max(lo, math.min(hi, v)) end
function table.Copy(t) local c = {} for k, v in pairs(t) do c[k] = v end return c end
string.Explode = function(sep, s) local t = {} for w in (s .. sep):gmatch("(.-)" .. sep) do t[#t + 1] = w end return t end
local convars = {}
function CreateClientConVar(name, default)
    if convars[name] == nil then convars[name] = default end
    local c = {}
    function c:GetName() return name end
    function c:GetString() return convars[name] end
    function c:GetInt() return math.floor(tonumber(convars[name]) or 0) end
    function c:GetFloat() return tonumber(convars[name]) or 0 end
    function c:GetBool() return (tonumber(convars[name]) or 0) ~= 0 end
    function c:GetDefault() return default end
    function c:SetString(v) convars[name] = tostring(v) end
    function c:SetInt(v) convars[name] = tostring(v) end
    function c:SetBool(v) convars[name] = v and "1" or "0" end
    return c
end
function GetConVar() return nil end
function RunConsoleCommand(name, v) convars[name] = tostring(v) end
cvars = {AddChangeCallback = function() end}
concommand = {Add = function() end}
hook = {Add = function() end, Remove = function() end, Run = function() end}
timer = {Create = function() end, Remove = function() end, Simple = function() end}
function Vector(x, y, z) return {x = x or 0, y = y or 0, z = z or 0, SetUnpacked = function() end} end
function Material() return {IsError = function() return false end, GetString = function() return "" end} end
ents = {GetAll = function() return {} end}
game = {GetWorld = function() return {GetBrushSurfaces = function() return {} end} end, GetMap = function() return "gm_construct" end}

-- The view: where it is, what the engine says is there, and the frame being drawn.
local frame, contents = 1, 0
local eye = Vector(0, 0, -100)
function FrameNumber() return frame end
function EyePos() return eye end
util = {PointContents = function(pos) assert(pos == eye, "asked about the view origin") return contents end}

RTXWater = {}
dofile(dir .. "/cl_data.lua")
dofile(dir .. "/cl_core.lua")
local W = RTXWater
dofile(dir .. "/cl_surface.lua")
dofile(dir .. "/cl_native.lua")
local N = W.Native

-- A core with the camera patch: what it was told, and its flushes.
local told, flushes = {}, 0
RTXWaterNative = {
    Version = 5,
    SetCameraInWater = function(inWater) told[#told + 1] = inWater end,
    Flush = function() flushes = flushes + 1 return true, true end,
}
N.ok = true

eq(convars.rtx_water_underwater_camera, "1", "the switch's default")
if scenario == "in_water" then
    contents = CONTENTS_WATER + 1 -- solid flags beside the water's
    N.Frame()
    eq(#told, 1, "calls") eq(told[1], true, "in the water")
    eq(flushes, 1, "flushed after")
elseif scenario == "in_slime" then
    contents = CONTENTS_SLIME
    N.Frame()
    eq(told[1], true, "slime is water to the camera")
elseif scenario == "out_of_water" then
    contents = 1 -- solid, no liquid
    N.Frame()
    eq(#told, 1, "calls") eq(told[1], false, "in air")
elseif scenario == "once_a_frame" then
    -- The draw hook can run more than once a frame (other views); the core is told once, flushed each time.
    contents = CONTENTS_WATER
    N.Frame() N.Frame()
    eq(#told, 1, "calls in one frame") eq(flushes, 2, "flushes")
    frame = frame + 1 contents = 0
    N.Frame()
    eq(#told, 2, "calls in two frames") eq(told[2], false, "out of the water the next frame")
elseif scenario == "switch_off" then
    -- rtx_water_underwater_camera 0 leaves the camera in air, as before the camera patch; 1 again puts it back.
    contents = CONTENTS_WATER
    convars.rtx_water_underwater_camera = "0"
    N.Frame()
    eq(told[1], false, "switched off")
    frame = frame + 1 convars.rtx_water_underwater_camera = "1"
    N.Frame()
    eq(told[2], true, "switched on again")
elseif scenario == "older_core" then
    -- A core without SetCameraInWater (Version 4) is only flushed.
    RTXWaterNative.SetCameraInWater = nil
    contents = CONTENTS_WATER
    N.Frame()
    eq(#told, 0, "calls") eq(flushes, 1, "flushes")
elseif scenario == "core_off" then
    N.ok = false
    contents = CONTENTS_WATER
    N.Frame()
    eq(#told, 0, "calls") eq(flushes, 0, "flushes")
else
    error("unknown scenario " .. tostring(scenario))
end
print("PASS " .. scenario)
