-- What kind of water a body is (cl_kinds.lua), in a world made of boxes: the shipped files with a stand-in game.
-- luajit rtx_water_kinds_harness.lua <rtx_water lua folder> <scenario>; prints PASS <scenario>.
local dir, scenario = arg[1], arg[2]
assert(dir and scenario, "usage: rtx_water_kinds_harness.lua <lua/rtx_water> <scenario>")
local function eq(a, b, why) if a ~= b then error((why or "") .. ": " .. tostring(a) .. " ~= " .. tostring(b), 2) end end

local STUB = newproxy(true)
do
    local mt = getmetatable(STUB)
    mt.__index = function() return STUB end
    mt.__call = function() return STUB end
end
setmetatable(_G, {__index = function(_, name)
    if name == "RTXWater" or name == "RTXWater_Data" then return nil end
    if type(name) == "string" and name:match("^[A-Z][A-Z0-9_]*$") then return 0 end
    return STUB
end})
local VEC = {}
VEC.__index = VEC
VEC.__add = function(a, b) return Vector(a.x + b.x, a.y + b.y, a.z + b.z) end
VEC.__mul = function(a, k) return Vector(a.x * k, a.y * k, a.z * k) end
function VEC:DistToSqr(o) return (self.x - o.x) ^ 2 + (self.y - o.y) ^ 2 + (self.z - o.z) ^ 2 end
function Vector(x, y, z) return setmetatable({x = x or 0, y = y or 0, z = z or 0}, VEC) end
function istable(v) return type(v) == "table" end
function IsValid(e) return e ~= nil and e ~= STUB end
function math.Round(x) return math.floor(x + .5) end
function table.Copy(t) local c = {} for k, v in pairs(t) do c[k] = v end return c end
function ErrorNoHalt(text) error(text) end
local NOW, hooks, files, sky = 0, {}, {}, nil
function SysTime() NOW = NOW + 1e-5 return NOW end -- each look at the clock is a hundredth of a millisecond
hook = {Add = function(e, id, fn) hooks[e] = hooks[e] or {} hooks[e][id] = fn end, Remove = function(e, id) if hooks[e] then hooks[e][id] = nil end end, Run = function() end}
file = {Read = function(p) return files[p] end, Write = function(p, t) files[p] = t end, Delete = function(p) files[p] = nil end, CreateDir = function() end,
    Open = function(path)
        if not sky then return nil end
        local text = '{\n"classname" "worldspawn"\n}\n{\n"origin" "' .. sky .. '"\n"classname" "sky_camera"\n}\n'
        local at, parts, long = 1, {"VBSP"}, {20, #text}
        return {Read = function(_, n) if n == 4 then return "VBSP" end return text end, Skip = function() end, ReadLong = function() return table.remove(long, 1) end, Seek = function(_, o) eq(o, 20, "the entities") end, Close = function() end}
    end}
util = {GetSurfacePropName = function(p) return p end, TableToJSON = function(t) return t end, JSONToTable = function(t) return t ~= "" and t or nil end}

-- The world: boxes { x0, y0, z0, x1, y1, z1, material, sound }, and the sky wherever nothing is.
local solid, faces, traces = {}, {}, 0
local function box(x0, y0, z0, x1, y1, z1, material, sound) solid[#solid + 1] = {lo = {x0, y0, z0}, hi = {x1, y1, z1}, material = material, sound = sound} end
function util.TraceLine(q)
    traces = traces + 1
    local S, E = {q.start.x, q.start.y, q.start.z}, {q.endpos.x, q.endpos.y, q.endpos.z}
    local best, hit, axis, side = 1, nil, nil, 0
    for _, b in ipairs(solid) do
        local t0, t1, a, s, out = 0, 1, nil, 0, false
        for x = 1, 3 do
            local d = E[x] - S[x]
            if S[x] < b.lo[x] or S[x] > b.hi[x] then out = true end
            if d == 0 then
                if S[x] < b.lo[x] or S[x] > b.hi[x] then t0 = 2 end
            else
                local n, f = (b.lo[x] - S[x]) / d, (b.hi[x] - S[x]) / d
                if n > f then n, f = f, n end
                if n > t0 then t0, a, s = n, x, d > 0 and -1 or 1 end
                t1 = math.min(t1, f)
            end
        end
        if not out then return {Hit = true, StartSolid = true, HitPos = q.start, HitNormal = Vector(), HitTexture = "**empty**"} end
        if t0 <= t1 and t0 < best and a then best, hit, axis, side = t0, b, a, s end
    end
    local n = {0, 0, 0}
    if hit then n[axis] = side end
    return {Hit = hit ~= nil or E[3] > 4000, HitSky = hit == nil and E[3] > 4000, HitTexture = hit and hit.material or "tools/toolsskybox", SurfaceProps = hit and hit.sound,
        HitNormal = Vector(n[1], n[2], n[3]), HitPos = q.start + Vector(E[1] - S[1], E[2] - S[2], E[3] - S[3]) * best}
end
local function water(x0, y0, x1, y1, z, material)
    -- (clockwise from above, as the game gives the top of a water)
    faces[#faces + 1] = {IsWater = function() return true end, GetVertices = function() return {Vector(x0, y0, z), Vector(x0, y1, z), Vector(x1, y1, z), Vector(x1, y0, z)} end,
        GetMaterial = function() return {IsError = function() return false end, GetName = function() return material or "nature/water_canals03" end} end}
end
-- A basin: a floor, four walls round the water that stand `rim` over it, and a ceiling if it has one.
local function basin(x0, y0, x1, y1, z, depth, floor, wall, rim, ceiling, material)
    water(x0, y0, x1, y1, z, material)
    box(x0 - 32, y0 - 32, z - depth - 16, x1 + 32, y1 + 32, z - depth, floor)
    for _, w in ipairs {{x0 - 32, y0 - 32, x0, y1 + 32}, {x1, y0 - 32, x1 + 32, y1 + 32}, {x0, y0 - 32, x1, y0}, {x0, y1, x1, y1 + 32}} do box(w[1], w[2], z - depth, w[3], w[4], z + rim, wall) end
    if ceiling then box(x0 - 32, y0 - 32, z + ceiling, x1 + 32, y1 + 32, z + ceiling + 16, "plaster/plasterceiling") end
end

local W, K, told
local function map(name, profile)
    RTXWater = {running = true, cv = {poolsCalm = {GetBool = function() return CALM ~= false end}}, profile = profile, log = function() end}
    W = RTXWater
    W.SetOption = function(option, text) eq(option, "rtx.gmod.water.kinds", "the option") told = text return true end
    game = {GetMap = function() return name end, GetWorld = function() return {GetBrushSurfaces = function() return faces end} end}
    ents = {GetAll = function() return {} end}
    Material = function() return {IsError = function() return false end, GetString = function() end} end
    dofile(dir .. "/cl_surface.lua")
    dofile(dir .. "/cl_kinds.lua")
    K = W.Kinds
    W.Surface.Discover()
    hooks, traces = {}, 0
    K.Start()
    eq(told, "none", "a new map starts with nothing said")
    local frames = 0
    while hooks.Think and hooks.Think.RTXWater_Kinds do
        hooks.Think.RTXWater_Kinds()
        frames = frames + 1
        assert(frames < 10000, "it never ends")
    end
    return frames
end
local function at(x, y, z) return K.At(x, y, z or 0) end
local function kind(x, y, z) local b = at(x, y, z) return b and K.Of(b) end

local S = {}

S.kinds = function()
    -- a tiled pool in a garden; a lake whose ground is terrain; a flooded cellar; a river between rocks; a fountain
    basin(0, 0, 1300, 700, 0, 120, "tile/tilefloor013a", "tile/tilewall009a", 12)
    water(4000, -3000, 9000, 3000, 0)
    box(3000, -4000, -400, 10000, 4000, -200, "**displacement**")
    for _, b in ipairs {{3000, -4000, 4000, 4000}, {9000, -4000, 10000, 4000}, {4000, -4000, 9000, -3000}, {4000, 3000, 9000, 4000}} do box(b[1], b[2], -200, b[3], b[4], 30, "**displacement**") end
    basin(-3000, 0, -2000, 800, -300, 60, "custom/thing_03", "custom/thing_04", 90, 100)
    basin(0, 9000, 16000, 9900, 0, 90, "nature/rockfloor005a", "nature/rockwall011a", 200)
    basin(0, -2000, 150, -1850, 0, 20, "stone/marblefloor", "stone/marblewall", 6, nil, "maps/gm_lakeside/fountain/water_dirty")
    map("gm_lakeside")
    eq(#K.bodies, 5, "bodies")
    eq(kind(600, 300), "pool", "the pool") eq(at(600, 300).roof, false, "under the sky")
    eq(kind(6000, 0), "lake", "the lake") eq(kind(-2500, 400, -300), "pool", "the cellar") eq(at(-2500, 400, -300).roof, true, "under a roof")
    eq(kind(8000, 9400), "river", "the river") eq(kind(75, -1925), "pool", "the fountain, whatever the map is called")
    eq(kind(2000, 0), nil, "no water there") eq(kind(600, 300, 50), nil, "nor above it")
    local places = {} for p in told:gmatch("[^;]+") do places[#places + 1] = p end
    table.sort(places)
    eq(table.concat(places, ";"), "1 650 350 0.00 0 0 1300 700;1 75 -1925 0.00 0 -2000 150 -1850;3 -2500 400 -300.00 -3000 0 -2000 800", "what the renderer is told")
    local n = K.Count() eq(n.pool, 3, "pools") eq(n.lake, 1, "lakes") eq(n.river, 1, "rivers") eq(n.sea, nil, "no sea")
    assert(K.Lines()[1]:find("river", 1, true) or K.Lines()[1]:find("lake", 1, true), "the largest first") assert(table.concat(K.Lines(), "\n"):find("floor of tile", 1, true), "the reasons are said")
end

-- Where the signs do not agree, or there are none, the water is calm.
S.unsure = function()
    basin(0, 0, 3600, 3400, 0, 200, "dev/dev_measuregeneric01b", "dev/dev_measurewall01a", 40)
    map("a") eq(kind(100, 100), "pool", "large, and nothing has grown there")
    solid, faces = {}, {}
    basin(0, 0, 1500, 900, 0, 100, "nature/dirtfloor005c", "concrete/concretewall001a", 40)
    map("b") eq(kind(100, 100), "pool", "dirt between concrete walls")
    solid, faces = {}, {}
    water(0, 0, 900, 900, 0) map("c") eq(kind(100, 100), "pool", "water over nothing")
    solid, faces = {}, {}
    water(0, 0, 9000, 9000, 0, "custom/city_pool_water") map("d") eq(kind(100, 100), "pool", "endless, but its name says pool")
end

S.sea = function()
    water(-8000, -8000, 8000, 8000, 0) box(-9000, -9000, -900, 9000, 9000, -800, "tools/toolsnodraw")
    map("a") eq(kind(0, 0), "sea", "no ground and no shore")
    faces = {} water(-8000, -8000, 8000, 8000, 0, "custom/ocean_blue") solid = {} box(-9000, -9000, -900, 9000, 9000, -800, "custom/tilefloor")
    map("b") eq(kind(0, 0), "sea", "its name says so")
end

-- Faces that touch are one body, also where a corner meets the middle of an edge. A wall between them makes two.
S.bodies = function()
    water(0, 0, 512, 512, 0) water(512, 0, 1024, 256, 0) water(512, 256, 1024, 512, 0) water(600, 512, 700, 900, 0)
    water(1040, 0, 1500, 512, 0) water(0, 0, 512, 512, 64)
    map("a") eq(#K.bodies, 3, "bodies") eq(at(10, 10), at(650, 890), "one body round the corner") assert(at(10, 10) ~= at(1100, 10), "the wall") assert(at(10, 10) ~= at(10, 10, 64), "the one above")
    local b = at(10, 10) eq(math.floor(b.area), 512 * 1024 + 100 * 388, "its area") eq(b.bounds[4], 900, "its box") assert(math.abs(b.perimeter - 3072 - 2 * 388) < 60, "its shore, without the seams: " .. b.perimeter)
end

-- The player's word counts more than the map's, and that more than what it looks like. It is kept for the map.
S.words = function()
    basin(0, 0, 1300, 700, 0, 120, "tile/tilefloor013a", "tile/tilewall009a", 12) basin(3000, 0, 4000, 700, 0, 120, "tile/tilefloor013a", "tile/tilewall009a", 12)
    map("Gm_A", {kinds = {{600, 300, 0, "lake"}, {9, 9, 9, "lake"}, {600, 300, 0, "nonsense"}}}) eq(kind(600, 300), "lake", "the map says so") eq(kind(3500, 300), "pool", "and nothing of the other")
    assert(not told:find("^1 650"), "a lake is alive")
    K.Choose(at(600, 300), "pool") eq(kind(600, 300), "pool", "the player says so") assert(told:find("1 650 350", 1, true), "told at once") assert(files["rtx_water/kinds/gm_a.json"], "kept")
    map("Gm_A") eq(kind(600, 300), "pool", "after a new start") K.Choose(at(600, 300), "sea") K.Choose(at(600, 300), "") eq(kind(600, 300), "pool", "automatic again") eq(files["rtx_water/kinds/gm_a.json"], nil, "and nothing is kept")
    map("b", {kinds = "river"}) eq(kind(600, 300), "river", "all of it") eq(told, "none", "and all of it alive")
end

-- The water in the middle of the view, unless a wall is before it.
S.seen = function()
    basin(0, 0, 1300, 700, 0, 120, "tile/tilefloor013a", "tile/tilewall009a", 12) basin(3000, 0, 4000, 700, 0, 120, "tile/tilefloor013a", "tile/tilewall009a", 12)
    map("a")
    -- as in the game: only while a picture is drawn does it say where the view is
    local dir, drawing
    EyePos = function() assert(drawing, "not while nothing is drawn") return Vector(-300, 350, 300) end EyeAngles = function() assert(drawing) return {Forward = function() return dir end} end
    local function seen() K.Ask() drawing = true hooks.PreDrawTranslucentRenderables.RTXWater_Kinds(false, true) hooks.PreDrawTranslucentRenderables.RTXWater_Kinds(false, false) drawing = false eq(next(hooks.PreDrawTranslucentRenderables), nil, "asked once") return K.seen end
    dir = Vector(.8, 0, -.4) eq(seen(), at(300, 350), "the near one") dir = Vector(.8, 0, .4) eq(seen(), nil, "the sky") dir = Vector(.996, 0, -.0833) eq(seen(), at(3500, 350), "the far one")
    box(2000, -500, 0, 2020, 1200, 400, "brick/brickwall001a") eq(seen(), nil, "a wall is before it") dir = Vector(.8, 0, -.4) eq(seen(), at(300, 350), "not before the near one")
end

S.switch = function()
    basin(0, 0, 1300, 700, 0, 120, "tile/tilefloor013a", "tile/tilewall009a", 12) basin(3000, 0, 4000, 700, 0, 120, "tile/tilefloor013a", "tile/tilewall009a", 90, 100)
    map("a") assert(told:find("^1 650") or told:find(";1 650"), "calm") CALM = false K.Tell() eq(told, "2 3500 350 0.00 3000 0 4000 700", "no wind under a roof all the same") CALM = true
    W.source, told = true, "x" K.Tell() eq(told, "x", "nothing is told while Source draws") eq(K.told, nil, "it waits for RTX, which tells what has no answer yet")
end

-- Water in the 3D skybox is not the map's, and what the camera there cannot see is.
S.skybox = function()
    sky = "9000 9000 40" water(8800, 8800, 9300, 9300, 0) basin(0, 0, 1300, 700, 0, 120, "tile/tilefloor013a", "tile/tilewall009a", 12)
    box(8000, 8000, -200, 8010, 10000, 900, "tools/toolsskybox") box(8000, 8000, -200, 10000, 8010, 900, "tools/toolsskybox")
    map("a") eq(#K.bodies, 1, "bodies") eq(kind(600, 300), "pool", "the pool") eq(kind(9000, 9000), nil, "the skybox's")
end

-- A map with hundreds of waters: a little in each frame, and nothing after it.
S.spread = function()
    for i = 0, 299 do basin((i % 20) * 400, math.floor(i / 20) * 400, (i % 20) * 400 + 200, math.floor(i / 20) * 400 + 200, 0, 50, "tile/tilefloor013a", "tile/tilewall009a", 12) end
    local frames = map("a") eq(#K.bodies, 300, "bodies") assert(frames > 20, "it took " .. frames .. " frames") eq(next(hooks.Think), nil, "no hook is left")
    assert(traces < K.BODIES * 110, traces .. " traces") local n = select(2, told:gsub(";", ";")) + 1 eq(n, 300, "all of them are told")
end

assert(S[scenario], "no such scenario")()
print("PASS " .. scenario)
