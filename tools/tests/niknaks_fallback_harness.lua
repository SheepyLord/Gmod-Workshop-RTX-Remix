-- Runs the RTX fixes' NikNaks fallback (remixlua/niknaks_fallback.lua, ADR 0388) in plain LuaJIT against a stand-in
-- RTXMapReader and checks what the fixes' Lua relies on: fresh lists where callers change them, 0-based tables where
-- they index from 0, entity origins and angles, leaf and face methods, displacements found per leaf, the PVS as a set,
-- the trace result, static props, model materials, and that NikNaks itself is never replaced.
local root = assert((...), "usage: luajit niknaks_fallback_harness.lua <repo>")
local path = root .. "/packages/fixes/garrysmod/garrysmod/addons/remixbinary/lua/remixlua/niknaks_fallback.lua"

local failures = 0
local function check(condition, message)
    if not condition then
        failures = failures + 1
        print("FAIL " .. message)
    end
end

-- GMod's value types, as far as the fallback uses them.
local VectorMeta = {}
VectorMeta.__index = VectorMeta
local function Vector(x, y, z)
    if type(x) == "table" then x, y, z = x.x, x.y, x.z end
    return setmetatable({ x = x or 0, y = y or 0, z = z or 0, __vector = true }, VectorMeta)
end
VectorMeta.__add = function(a, b) return Vector(a.x + b.x, a.y + b.y, a.z + b.z) end
VectorMeta.__sub = function(a, b) return Vector(a.x - b.x, a.y - b.y, a.z - b.z) end
VectorMeta.__mul = function(a, b)
    if type(a) == "number" then a, b = b, a end
    return Vector(a.x * b, a.y * b, a.z * b)
end
VectorMeta.__eq = function(a, b) return a.x == b.x and a.y == b.y and a.z == b.z end
function VectorMeta:DistToSqr(o) return (self.x - o.x) ^ 2 + (self.y - o.y) ^ 2 + (self.z - o.z) ^ 2 end
local function Angle(p, y, r) return { p = p, y = y, r = r, __angle = true } end
local function Color(r, g, b, a) return { r = r, g = g, b = b, a = a } end

local loads, materialCalls = 0, 0
local reader = {}
local mapFile = { size = 4096 }
RTXMapReader = reader
function reader.Load(size, read)
    loads = loads + 1
    assert(size == mapFile.size and read(0, 4) == "VBSP")
    reader.loaded = true
    return true
end
function reader.IsLoaded() return reader.loaded == true end
function reader.Header() return { version = 20, revision = 9, staticPropVersion = 6 } end
function reader.Entities()
    return {
        { { "classname", "worldspawn" }, { "skyname", "sky_day01_01" } },
        { { "classname", "sky_camera" }, { "origin", "100 0 1000" }, { "scale", "16" } },
        { { "classname", "light" }, { "origin", "1 2 3" }, { "_light", "255 255 255 200" },
          { "OnTrigger", "a" }, { "OnTrigger", "b" } },
        { { "classname", "light_spot" }, { "origin", "4 5 6" }, { "angles", "-90 0 0" } },
        { { "classname", "info_player_start" }, { "origin", "bad" } },
    }
end
function reader.Textures() return { "CONCRETE/FLOOR", "TOOLS/TOOLSSKYBOX" } end
function reader.Models()
    return {
        { index = 0, mins = Vector(-512, -512, -64), maxs = Vector(512, 512, 2048), origin = Vector(), headnode = 0,
          firstface = 0, numfaces = 3 },
        { index = 1, mins = Vector(0, 0, 0), maxs = Vector(8, 8, 8), origin = Vector(), headnode = 9, firstface = 3,
          numfaces = 1 },
    }
end
local function face(index, texinfo, dispinfo, flags, texture)
    return { index = index, planenum = 0, side = 0, onNode = 1, firstedge = 0, numedges = 4, texinfo = texinfo,
             dispinfo = dispinfo, flags = flags, texture = texture, normal = Vector(0, 0, 1), dist = 0 }
end
function reader.Faces()
    return { face(0, 0, -1, 0, "CONCRETE/FLOOR"), face(1, 1, -1, 0x4, "TOOLS/TOOLSSKYBOX"),
             face(2, 0, 0, 0, "CONCRETE/FLOOR"), face(3, 0, -1, 0x10, "CONCRETE/FLOOR"),
             face(4, 0, -1, 0x80, "TOOLS/TOOLSNODRAW") }
end
function reader.FaceVertices(index)
    assert(index >= 0 and index <= 3)
    return { Vector(0, 0, 0), Vector(0, 64, 0), Vector(64, 64, 0), Vector(64, 0, 0) }
end
function reader.TexInfo(index)
    return { textureVecs = { { 1, 0, 0, 0 }, { 0, 1, 0, 32 } }, lightmapVecs = { { 0, 0, 0, 0 }, { 0, 0, 0, 0 } },
             flags = index == 1 and 0x4 or 0, texdata = 0, width = 64, height = 128 }
end
local function leaf(index, contents, cluster)
    return { index = index, contents = contents, cluster = cluster, area = 1, flags = 0,
             mins = Vector(index * 100, 0, 0), maxs = Vector(index * 100 + 50, 50, 50) }
end
function reader.Leafs() return { leaf(0, 1, -1), leaf(1, 0, 0), leaf(2, 0, 1), leaf(3, 0, 2) } end
function reader.LeafFaces(index) return index == 1 and { 0, 1 } or index == 2 and { 0 } or {} end
function reader.LeafDisplacements() return { [2] = { 2 } } end
function reader.LeafAt(pos) return pos.x < 0 and 0 or (pos.x < 100 and 1 or (pos.z > 500 and 3 or 2)) end
function reader.ContentsAt(pos) return pos.x < 0 and 1 or 0 end
function reader.LeafsInBox() return { 1, 2 } end
function reader.VisibleClusters(cluster, pas)
    if pas then return { cluster } end
    return cluster == 0 and { 0, 1 } or { cluster }
end
function reader.BoxOutside(mins) return mins.x < 0 end
function reader.TraceFaces(start, finish)
    if finish.z < 0 then
        return { fraction = 0.5, position = Vector(1, 1, 0), normal = Vector(0, 0, 1), face = 2, dispinfo = 0,
                 texture = "CONCRETE/FLOOR", flags = 0 }
    end
    return nil
end
function reader.StaticProps()
    return {
        { index = 0, model = "models/a.mdl", origin = Vector(10, 0, 0), angles = Angle(0, 90, 0), skin = 1, solid = 6,
          firstLeaf = 0, leafCount = 1,
          flags = 0, fadeMinDist = 0, fadeMaxDist = 0, lightingOrigin = Vector(10, 0, 0), forcedFadeScale = 1,
          minDXLevel = 0, maxDXLevel = 0, diffuseModulation = { 255, 255, 255, 255 }, uniformScale = 2, leafs = { 1 } },
        { index = 1, model = "models/b.mdl", origin = Vector(500, 0, 0), angles = Angle(0, 0, 0), skin = 0, solid = 0,
          flags = 0, fadeMinDist = 0, fadeMaxDist = 0, lightingOrigin = Vector(500, 0, 0), forcedFadeScale = 1,
          minDXLevel = 0, maxDXLevel = 0, diffuseModulation = { 255, 255, 255, 255 }, uniformScale = 1, leafs = { 2 } },
    }
end
function reader.StaticPropModels() return { "models/a.mdl", "models/b.mdl" } end
function reader.WorldLights(hdr)
    return { { index = 0, type = hdr and 3 or 1, origin = Vector(1, 2, 3), intensity = Vector(1, 1, 1),
               normal = Vector(0, 0, -1), cluster = 0, style = 0, radius = 0, constant_attn = 0, linear_attn = 0,
               quadratic_attn = 1 } }
end
function reader.DispInfos()
    return { { index = 0, power = 2, dispVertStart = 0, dispTriStart = 0, startPosition = Vector(), minTess = 0,
               smoothingAngle = 0, contents = 1, mapFace = 2 } }
end
function reader.DispVerts()
    local out = {}
    for i = 1, 25 do out[i] = { vec = Vector(0, 0, 1), dist = 10, alpha = i } end
    return out
end
function reader.Displacement(index)
    assert(index == 0)
    local positions, normals = {}, {}
    for i = 1, 25 do
        positions[i] = Vector(i, 0, 10)
        normals[i] = Vector(0, 0.6, 0.8)
    end
    return { side = 5, positions = positions, normals = normals, alphas = {}, triangles = { { 1, 6, 2 }, { 2, 6, 7 } } }
end
local worldFaceBoundsArgs
function reader.WorldFaceBounds(mins, maxs)
    worldFaceBoundsArgs = { mins, maxs }
    return Vector(-500, -500, -60), Vector(500, 500, 900)
end
function reader.ModelBoxes(header)
    assert(header == "IDST-header")
    return Vector(-4, -4, 0), Vector(4, 4, 16), Vector(-1, -1, -1), Vector(1, 1, 1)
end

local handles = {}
local env = setmetatable({
    CLIENT = true, Vector = Vector, Angle = Angle, Color = Color,
    isvector = function(v) return type(v) == "table" and v.__vector == true end,
    isangle = function(v) return type(v) == "table" and v.__angle == true end,
    isstring = function(v) return type(v) == "string" end,
    istable = function(v) return type(v) == "table" end,
    isfunction = function(v) return type(v) == "function" end,
    bit = require("bit"),
    game = { GetMap = function() return "gm_test" end },
    util = { GetModelMeshes = function(model, lod, body)
        assert(lod == 0 and body == 0)
        if model ~= "models/props/x.mdl" then return nil end
        return { { material = "models/props/crate" }, { material = "models/props/crate" },
                 { material = "models/props/missing" } }
    end },
    MsgN = function() end,
    Material = function(name)
        materialCalls = materialCalls + 1
        return { name = string.lower(name), GetName = function(self) return self.name end,
                 IsError = function() return false end }
    end,
    file = {
        Open = function(name, mode, realm)
            assert(mode == "rb" and realm == "GAME")
            if name == "maps/gm_test.bsp" then
                local h = { Size = function() return mapFile.size end, Seek = function() end,
                            Read = function(_, n) return ("VBSP"):sub(1, n) end, Close = function() end }
                handles[#handles + 1] = h
                return h
            end
            if name == "models/a.mdl" then
                return { Size = function() return 11 end, Read = function() return "IDST-header" end,
                         Close = function() end }
            end
            return nil
        end,
        Exists = function(name, realm)
            assert(realm == "GAME")
            return name == "materials/models/props/crate.vmt"
        end,
    },
    table = setmetatable({ Copy = function(t)
        local c = {}
        for k, v in pairs(t) do c[k] = v end
        return c
    end }, { __index = table }),
}, { __index = _G })
env._G = env

local chunk = assert(loadfile(path))
setfenv(chunk, env)
chunk()
local F = env.RTXNikNaksFallback
check(F and F.Available, "the fallback sees the native reader")

-- NikNaks loaded: never replaced.
env.NikNaks = { CurrentMap = "real" }
check(F.Install() == false and env.NikNaks.CurrentMap == "real", "a loaded NikNaks is kept")
env.NikNaks = nil
check(F.Install() == true and env.NikNaks.RTXFallback == true, "installed in NikNaks' place")
local map = env.NikNaks.CurrentMap
check(loads == 0, "the map is read at the first call, not at install")

-- Entities.
local lights = map:FindByClass("light")
check(#lights == 2 and lights[1].origin == Vector(1, 2, 3) and lights[2].classname == "light_spot",
      "FindByClass finds the class names that contain the name, in map order, origins as Vectors")
check(lights[1].OnTrigger == "a" and lights[1]._light == "255 255 255 200", "text stays text, the first of a repeat")
check(#map:FindByClass("light_spot") == 1 and #map:FindByClass("%") == 0, "a pattern that does not parse finds none")
check(loads == 1, "the first call reads the map once")
local again = map:FindByClass("light")
check(again ~= lights and again[1] == lights[1], "FindByClass returns a new list of the same entities")
local spot = map:FindByClass("light_spot")[1]
check(spot.angles and spot.angles.p == -90, "angles become an Angle")
check(map:FindByClass("info_player_start")[1].origin == Vector(0, 0, 0), "an origin that is not three numbers is 0")
local all = map:GetEntities()
check(all[0] and all[0].classname == "worldspawn" and all[4] and all[5] == nil, "GetEntities from 0")
check(all[0].origin == Vector(0, 0, 0) and all[0].angles and all[0].angles.p == 0, "every entity has an origin and angles")
check(all[1].scale == 16 and type(all[1].scale) == "number", "a value that is a number becomes one")

-- Sky box.
check(map:HasSkyBox() and map:GetSkyBoxPos() == Vector(100, 0, 1000) and map:GetSkyBoxScale() == 16, "the sky camera")
local mins, maxs = map:GetSkyboxSize()
check(mins == Vector(300, 0, 0) and maxs == Vector(350, 50, 50), "the sky box is the sky camera's visible leafs")

-- Textures and static prop models: new lists each call.
local textures = map:GetTextures()
check(textures[1] == "concrete/floor" and textures[2] == "tools/toolsskybox", "texture names in lower case")
textures[#textures + 1] = "added"
check(#map:GetTextures() == 2, "GetTextures returns a new list")
check(#map:GetStaticPropModels() == 2, "static prop models")

-- Faces and leafs.
local faces = map:GetFaces()
check(faces[0] and faces[3] and faces[3].__bmodel == 1 and faces[0].__bmodel == 0, "faces by index with their model")
check(faces[0]:GetIndex() == 0 and not faces[0]:IsDisplacement() and faces[2]:IsDisplacement(), "face index and kind")
check(faces[0]:ShouldRender() and faces[1]:ShouldRender() and not faces[4]:ShouldRender(), "only nodraw faces are not")
check(faces[3]:IsTranslucent() and not faces[0]:IsTranslucent(), "translucent by texinfo")
check(faces[0]:GetMaterial():GetName() == "concrete/floor" and faces[0]:GetTexture() == "CONCRETE/FLOOR", "material")
local calls = materialCalls
faces[3]:GetMaterial()
check(materialCalls == calls, "materials are looked up once per name")
local tris = faces[0]:GenerateVertexTriangleData()
check(#tris == 6 and tris[1].pos == Vector(0, 0, 0) and tris[2].pos == Vector(0, 64, 0), "a fan of triangles")
check(tris[2].u == 0 and tris[2].v == 0.75, "texture coordinates over the texture's size")
check(rawequal(tris[1].pos, tris[4].pos) == false and rawequal(tris[1].normal, tris[2].normal) == false,
      "every vertex has its own vectors")
local grid = faces[2]:GenerateVertexData()
check(#grid == 25 and grid[1].pos == Vector(1, 0, 10) and grid[1].normal == Vector(0, 0.6, 0.8),
      "a displacement's grid with its vertex normals")
check(grid[1].v == (32 / 128), "a displacement's texture coordinates from its undisplaced surface")
local info = faces[2]:GetDisplacementInfo()
check(info.power == 2 and info.DispVertStart == 0, "displacement info names")
check(map:GetDispVerts()[0].alpha == 1 and map:GetDispVerts()[24].alpha == 25, "displacement vertices from 0")
check(#faces[2]:GenerateVertexTriangleData() == 6, "a displacement's triangles")
local leafs = map:GetLeafs()
check(leafs[0]:IsOutsideMap() and not leafs[1]:IsOutsideMap(), "solid leafs outside any cluster are outside")
check(#leafs[2]:GetFaces(false) == 1 and #leafs[2]:GetFaces(true) == 2, "a leaf's displacements only when asked")
check(leafs[2]:GetFaces(true)[2] == faces[2] and leafs[1]:GetCluster() == 0, "the same face objects")

-- Points, boxes and visibility.
local first, changed = map:PointInLeafCache(0, Vector(10, 0, 0), nil)
check(first == leafs[1] and changed == true, "PointInLeafCache: a first leaf changes")
local same, changedAgain = map:PointInLeafCache(0, Vector(20, 0, 0), first)
check(same == first and changedAgain == false, "PointInLeafCache: the same leaf does not")
check(map:ClusterFromPoint(Vector(-5, 0, 0)) == -1 and map:ClusterFromPoint(Vector(10, 0, 0)) == 0, "clusters")
local pvs = map:PVSForOrigin(Vector(10, 0, 0))
check(pvs[0] and pvs[1] and not pvs[2] and map:PVSForOrigin(Vector(20, 0, 0)) == pvs, "the PVS as a cached set")
check(next(map:PVSForOrigin(Vector(-5, 0, 0))) == nil, "outside the map: an empty PVS")
check(map:PASForOrigin(Vector(10, 0, 0))[0] == true, "the PAS")
check(map:PointContents(Vector(-5, 0, 0)) == 1, "contents")
check(map:IsAABBOutsideMap(Vector(-3, 0, 0), Vector(-1, 1, 1)) and not map:IsAABBOutsideMap(Vector(1, 0, 0), Vector(2, 1, 1)),
      "boxes outside the map")
check(#map:AABBInLeafs(0, Vector(), Vector(1, 1, 1)) == 2, "AABBInLeafs")
local hit = map:SurfaceTraceLine(Vector(0, 0, 10), Vector(0, 0, -10))
check(hit.Hit and hit.Face == faces[2] and hit.Face:GetMaterial(), "a trace meets a displacement")
local miss = map:SurfaceTraceLine(Vector(0, 0, 10), Vector(0, 0, 20))
check(type(miss) == "table" and miss.Hit == nil and miss.Face == nil, "a trace that meets nothing is a table without Hit")
check(map.GetModels == nil and map.GetModel == nil, "no GetModels or GetModel, as the package's NikNaks")
local low, high = map:GetBrushBounds()
check(low == Vector(-500, -500, -60) and high == Vector(500, 500, 900), "the world's faces' box without world_mins")
check(worldFaceBoundsArgs[1] == Vector(300, 0, 0) and worldFaceBoundsArgs[2] == Vector(350, 50, 50),
      "leaving out the 3D sky box")

-- World lights from 0.
local wl = map:GetWorldLights()
check(wl[0] and wl[0].type == 1 and wl[1] == nil and map:GetWorldLightsHDR()[0].type == 3, "world lights from 0")

-- Static props.
local props = map:GetStaticProps()
check(props[0] and props[1] and props[0].PropType == "models/a.mdl" and props[0].Skin == 1, "static props from 0")
check(props[0]:GetPos() == Vector(10, 0, 0) and props[0].Angles.y == 90, "a prop's place")
check(props[0].First_leaf == 0 and props[0].LeafCount == 1 and props[0].version == 6 and props[0].Leafs == nil,
      "NikNaks' field names")
check(props[0].DiffuseModulation == nil, "no colour before static prop version 7")
local pmins, pmaxs = props[0]:GetModelBounds()
check(pmins == Vector(-8, -8, 0) and pmaxs == Vector(8, 8, 32), "model bounds from the header, scaled")
local bmins = props[1]:GetModelBounds()
check(bmins == Vector(-16, -16, -16), "a model that cannot be read gets a default box")
local near = map:FindStaticInSphere(Vector(12, 0, 0), 8)
check(#near == 1 and near[1] == props[0] and #map:FindStaticInSphere(Vector(12, 0, 0), 1) == 0, "props by origin")

-- Model materials: the engine's meshes of the first skin and default body groups, each material once.
local mats = env.NikNaks.ModelMaterials("models/props/x.mdl")
check(#mats == 2 and mats[1]:GetName() == "models/props/crate" and mats[2]:GetName() == "models/props/missing",
      "each mesh's material once")
check(#env.NikNaks.ModelMaterials("models/none.mdl") == 0, "a model without meshes has none")

-- worldspawn's world_mins and world_maxs come first.
local entitiesWithBounds = reader.Entities
reader.Entities = function()
    local list = entitiesWithBounds()
    list[1][#list[1] + 1] = { "world_mins", "-10 -20 -30" }
    list[1][#list[1] + 1] = { "world_maxs", "10 20 30" }
    return list
end
local bounded = F.NewMap("gm_test")
local bmin, bmax = bounded:GetBrushBounds()
check(bmin == Vector(-10, -20, -30) and bmax == Vector(10, 20, 30), "the world's bounds from worldspawn")
reader.Entities = entitiesWithBounds

-- A map that cannot be opened: empty answers, no errors.
local broken = F.NewMap("gm_missing")
check(#broken:FindByClass("light") == 0 and next(broken:GetEntities()) == nil and broken:ClusterFromPoint(Vector()) == -1,
      "an unreadable map answers empty")
check(type(broken:SurfaceTraceLine(Vector(), Vector(0, 0, -1))) == "table", "an unreadable map's trace is a table")

if failures > 0 then
    print(failures .. " failure(s)")
    os.exit(1)
end
print("PASS niknaks fallback")
