-- RTX Water on a map with a whole sea of water (gm_thermae, Workshop 3855408641: 464 faces on two planes, 352,240
-- tiles). The shipped cl_data.lua, cl_core.lua, cl_surface.lua and cl_native.lua run under LuaJIT with GMod stood in.
-- luajit rtx_water_large_harness.lua <rtx_water lua folder> <scenario>; prints PASS <scenario>.
-- Scenarios: discover, small, native_large, native_old_core, no_core.
local dir, scenario = arg[1], arg[2]
assert(dir and scenario, "usage: rtx_water_large_harness.lua <lua/rtx_water> <scenario>")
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
function istable(v) return type(v) == "table" end
function isstring(v) return type(v) == "string" end
function Color(r, g, b, a) return {r = r, g = g, b = b, a = a} end
function math.Clamp(v, lo, hi) return math.max(lo, math.min(hi, v)) end
function table.Copy(t) local c = {} for k, v in pairs(t) do c[k] = v end return c end
bit = {lshift = function(a, b) return a * 2 ^ b end, bor = function(a, b) return a + b end, band = function() return 0 end}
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

-- The map's water: faces as the engine gives them, wound clockwise seen from above (the top of the water).
local faces = {}
local function face(x0, y0, x1, y1, z)
    faces[#faces + 1] = {x0 = x0, y0 = y0, x1 = x1, y1 = y1, z = z}
end
if scenario == "small" then
    face(-1024, -832, -384, -448, -150)      -- 10 x 6 tiles, on the grid
    face(-1300, 100, -1000.5, 333.25, -150)  -- off the grid: 6 x 5 tiles, 4 x 3 of them whole
else
    -- gm_thermae's two water planes, in faces of 2048 units: the sea at 0, the lower sea at -6400.
    for x = -15360, 15360 - 2048, 2048 do
        for y = -14848, 14848 - 2048, 2048 do face(x, y, x + 2048, y + 2048, 0) end
    end
    for x = -12800, 12800 - 2048, 2048 do
        for y = -10560, 10560 - 2048, 2048 do face(x, y, x + 2048, y + 2048, -6400) end
    end
end
local surfaces = {}
for _, f in ipairs(faces) do
    local verts = {Vector(f.x0, f.y0, f.z), Vector(f.x0, f.y1, f.z), Vector(f.x1, f.y1, f.z), Vector(f.x1, f.y0, f.z)}
    surfaces[#surfaces + 1] = {
        IsWater = function() return true end,
        GetMaterial = function() return {IsError = function() return false end, GetName = function() return "tianxi/sea" end} end,
        GetVertices = function() return verts end,
    }
end
game = {GetWorld = function() return {GetBrushSurfaces = function() return surfaces end} end, GetMap = function() return "gm_thermae" end}

RTXWater = {}
dofile(dir .. "/cl_data.lua")
dofile(dir .. "/cl_core.lua")
local W = RTXWater
dofile(dir .. "/cl_surface.lua")
dofile(dir .. "/cl_native.lua")
local S, N = W.Surface, W.Native

local t0 = os.clock()
local found = S.Discover()
local seconds = os.clock() - t0

if scenario == "discover" then
    -- No tiles until Lua draws the water itself; their count estimated from the faces' area.
    eq(found.faces, #faces, "faces found")
    eq(found.planes, 2, "planes")
    eq(found.tiles, 15 * 14 * 1024 + 12 * 10 * 1024, "tiles estimated")
    for _, plane in ipairs(S.planes) do eq(plane.tiles, nil, "tiles built at discovery") end
    assert(seconds < 1, "discovery took " .. seconds .. " s")
    eq(S.LuaFits(), false, "Lua meshes for a whole sea")
    -- Which water lies under a point, without tiles.
    local sea, lower = S.planes[2], S.planes[1]
    eq(sea.z, 0, "the sea's height") eq(lower.z, -6400, "the lower sea's height")
    eq(S.PlaneAt(100, 100, -10, 10), sea, "the sea under a point")
    eq(S.PlaneAt(-12000, -9000, -6410, -6390), lower, "the lower sea under a point")
    eq(S.PlaneAt(15000, 14000, -6410, -6390), nil, "the lower sea past its edge")
    eq(S.PlaneAt(16000, 0, -10, 10), nil, "the sea past its edge")
    local hit = S.RayHit({x = 0, y = 0, z = 100}, {x = 0.6, y = 0, z = -0.8}, 1000)
    assert(hit and hit.plane == sea and math.abs(hit.t - 125) < 1e-6 and math.abs(hit.x - 75) < 1e-6, "a ray into the sea")
    eq(S.RayHit({x = 0, y = 0, z = 100}, {x = 0, y = 0, z = 1}, 1000), nil, "a ray away from the water")
elseif scenario == "small" then
    -- A pool's tiles are built when Lua draws it: the faces cut on the grid, each tile once.
    eq(found.tiles, math.ceil((640 * 384 + 299.5 * 233.25) / 4096), "tiles estimated")
    eq(S.LuaFits(), true, "Lua meshes for a pool")
    local count = S.EnsureTiles()
    -- 10 x 6 on the grid; x -1300..-1000.5 crosses gx -21..-16 (6), y 100..333.25 crosses gy 1..5 (5)
    eq(count, 60 + 30, "tiles built")
    eq(S.EnsureTiles(), count, "tiles built twice")
    local plane = S.planes[1]
    local full = 0
    for _, tile in pairs(plane.tiles) do if tile.full then full = full + 1 end end
    eq(full, 60 + 4 * 3, "full tiles")
    eq(S.PlaneAt(-700, -600, -151, -149), plane, "the pool under a point")
    eq(S.PlaneAt(-1100, 334, -151, -149), nil, "past the cut face")
elseif scenario == "native_large" then
    -- A core with the large-water patch takes the whole sea and counts its tiles itself.
    RTXWaterNative = {MaxTiles = 1048576}
    local planes, why = N.SurfaceTable()
    assert(planes, "the sea refused: " .. tostring(why))
    eq(#planes, 2, "planes sent") eq(#planes[2].polys, 15 * 14, "faces of the sea sent")
    eq(S.planes[2].index, 2, "the plane's index for impulses")
elseif scenario == "native_old_core" then
    -- An older core is sent no more than before: 8,192 tiles.
    RTXWaterNative = {}
    local planes, why = N.SurfaceTable()
    eq(planes, nil, "the sea sent to an older core")
    eq(why, "native water tile limit", "the reason")
elseif scenario == "no_core" then
    -- Without a native core a whole sea keeps the map's own faces (RTX Water's material, no waves from bodies).
    W.Native.Wanted = function() return false end
    local s = W.Resolve()
    eq(s.native, false, "native") eq(s.mesh, false, "Lua meshes for a whole sea") eq(s.interaction, false, "interaction")
    convars.rtx_water_mesh = "1"
    W.Native.Wanted = function() return true end
    s = W.Resolve()
    eq(s.native, true, "native with a core") eq(s.mesh, true, "the core's surface")
else
    error("unknown scenario " .. tostring(scenario))
end
print("PASS " .. scenario)
