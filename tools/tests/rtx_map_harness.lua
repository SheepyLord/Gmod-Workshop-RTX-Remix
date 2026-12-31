-- Runs the RTX fixes' map interface (remixlua/rtx_map.lua, ADR 0390) in plain LuaJIT, once against a stand-in
-- RTXMapReader and once against a stand-in NikNaks map that has only NikNaks' public methods, and checks the answers
-- the fixes rely on: their shapes, the same from both sources; fresh lists where callers change them; how the source
-- is chosen (a missing NikNaks method, the test override, the setting); that no NikNaks global is ever set.
local root = assert((...), "usage: luajit rtx_map_harness.lua <repo>")
local path = root .. "/packages/fixes/garrysmod/garrysmod/addons/remixbinary/lua/remixlua/rtx_map.lua"

local failures, checks = 0, 0
local function check(condition, message)
    checks = checks + 1
    if not condition then
        failures = failures + 1
        print("FAIL " .. message)
    end
end

-- GMod's value types, as far as the interface uses them.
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
-- Only turns about the vertical axis (yaw), which is all the stand-in map's brush entity has.
function VectorMeta:Rotate(a)
    local r = math.rad(a.y or 0)
    local c, s = math.cos(r), math.sin(r)
    self.x, self.y = self.x * c - self.y * s, self.x * s + self.y * c
end
local AngleMeta = {}
AngleMeta.__eq = function(a, b) return a.p == b.p and a.y == b.y and a.r == b.r end
local function Angle(p, y, r)
    if type(p) == "table" then p, y, r = p.p, p.y, p.r end
    return setmetatable({ p = p or 0, y = y or 0, r = r or 0, __angle = true }, AngleMeta)
end
local function Color(r, g, b, a) return { r = r, g = g, b = b, a = a or 255, __color = true } end
local function near(a, b) return math.abs(a - b) < 1e-6 end
local function vnear(a, b) return a ~= nil and near(a.x, b.x) and near(a.y, b.y) and near(a.z, b.z) end
local function placeLocal(pos) -- the stand-in brush entity: origin 100 0 0, angles 0 90 0
    local v = Vector(pos)
    v:Rotate(Angle(0, 90, 0))
    return v + Vector(100, 0, 0)
end

-- The stand-in native reader -------------------------------------------------------------------------------------
local loads = 0
local reader = {}
local mapFile = { size = 4096 }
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
        { { "classname", "light" }, { "origin", "1 2 3" }, { "_light", "255 255 255 200" }, { "pitch", "-60" },
          { "OnTrigger", "a" }, { "OnTrigger", "b" } },
        { { "classname", "light_spot" }, { "origin", "4 5 6" }, { "angles", "-90 0 0" } },
        { { "classname", "info_player_start" }, { "origin", "bad" } },
        { { "classname", "func_brush" }, { "model", "*1" }, { "origin", "100 0 0" }, { "angles", "0 90 0" } },
    }
end
function reader.Textures() return { "CONCRETE/FLOOR", "TOOLS/TOOLSSKYBOX" } end
function reader.Models()
    return {
        { index = 0, mins = Vector(-512, -512, -64), maxs = Vector(512, 512, 2048), origin = Vector(), headnode = 0,
          firstface = 0, numfaces = 3 },
        { index = 1, mins = Vector(0, 0, 0), maxs = Vector(8, 8, 8), origin = Vector(), headnode = 9, firstface = 3,
          numfaces = 2 },
    }
end
local function face(index, texinfo, dispinfo, flags, texture)
    return { index = index, planenum = 0, side = 0, onNode = 1, firstedge = 0, numedges = 4, texinfo = texinfo,
             dispinfo = dispinfo, flags = flags, texture = texture, normal = Vector(0, 0, 1), dist = 0 }
end
function reader.Faces()
    return { face(0, 0, -1, 0, "CONCRETE/FLOOR"), face(1, 1, -1, 0x4, "TOOLS/TOOLSSKYBOX"),
             face(2, 0, 0, 0, "CONCRETE/FLOOR"), face(3, 0, -1, 0x10, "GLASS/WINDOW"),
             face(4, 0, -1, 0x80, "TOOLS/TOOLSNODRAW") }
end
function reader.FaceVertices(index)
    assert(index >= 0 and index <= 4)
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
function reader.LeafFaces(index)
    return index == 0 and { 4 } or index == 1 and { 0, 1 } or index == 2 and { 0, 3 } or {}
end
function reader.LeafDisplacements() return { [2] = { 2 } } end
function reader.LeafAt(pos) return pos.x < 0 and 0 or (pos.x < 100 and 1 or (pos.z > 500 and 3 or 2)) end
function reader.ContentsAt(pos) return pos.x < 0 and 1 or 0 end
function reader.LeafsInBox() return { 0, 1, 2 } end
function reader.VisibleClusters(cluster)
    return cluster == 0 and { 0, 1 } or { cluster }
end
function reader.BoxOutside(mins) return mins.x < 0 end
function reader.StaticProps()
    return {
        { index = 0, model = "models/a.mdl", origin = Vector(10, 0, 0), angles = Angle(0, 90, 0), skin = 1, solid = 6,
          firstLeaf = 0, leafCount = 1, flags = 0, fadeMinDist = 0, fadeMaxDist = 0, lightingOrigin = Vector(10, 0, 0),
          forcedFadeScale = 1, minDXLevel = 0, maxDXLevel = 0, diffuseModulation = { 255, 255, 255, 255 },
          uniformScale = 2, leafs = { 1 } },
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
local displacementReads = 0
function reader.Displacement(index)
    assert(index == 0)
    displacementReads = displacementReads + 1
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

-- The game -----------------------------------------------------------------------------------------------------------
local hdrEnabled = false
local modelOpens = 0
local setting = "auto"
local said = {}
local now, letGo = 0, nil
local env = setmetatable({
    RealTime = function() return now end,
    timer = { Create = function(name, delay, times, fn)
        assert(name == "RTXMap_LetGo" and delay == 10 and times == 0)
        letGo = fn
    end },
    CLIENT = true, Vector = Vector, Angle = Angle, Color = Color,
    isvector = function(v) return type(v) == "table" and v.__vector == true end,
    isangle = function(v) return type(v) == "table" and v.__angle == true end,
    IsColor = function(v) return type(v) == "table" and v.__color == true end,
    isstring = function(v) return type(v) == "string" end,
    isnumber = function(v) return type(v) == "number" end,
    istable = function(v) return type(v) == "table" end,
    isfunction = function(v) return type(v) == "function" end,
    bit = require("bit"),
    game = { GetMap = function() return "gm_test" end },
    render = { GetHDREnabled = function() return hdrEnabled end },
    LocalToWorld = function(pos, ang, origin, angles)
        local v = Vector(pos)
        v:Rotate(angles)
        return v + origin, Angle(angles)
    end,
    CreateClientConVar = function(name, default)
        assert(name == "rtx_map_source" and default == "auto")
        return { GetString = function() return setting end }
    end,
    util = { GetModelMeshes = function(model, lod, body)
        assert(lod == 0 and body == 0)
        if model ~= "models/props/x.mdl" then return nil end
        return { { material = "models/props/crate" }, { material = "models/props/crate" },
                 { material = "models/props/missing" } }
    end },
    MsgN = function(text) said[#said + 1] = text end,
    Material = function(name)
        return { name = string.lower(name), GetName = function(self) return self.name end,
                 IsError = function(self) return self.name == "models/props/missing" end }
    end,
    file = {
        Open = function(name, mode, realm)
            assert(mode == "rb" and realm == "GAME")
            if name == "maps/gm_test.bsp" then
                return { Size = function() return mapFile.size end, Seek = function() end,
                         Read = function(_, n) return ("VBSP"):sub(1, n) end, Close = function() end }
            end
            if name == "models/a.mdl" then
                modelOpens = modelOpens + 1
                return { Size = function() return 11 end, Read = function() return "IDST-header" end,
                         Close = function() end }
            end
            return nil
        end,
    },
    RTXMapReader = reader,
}, { __index = _G })
env._G = env

local chunk = assert(loadfile(path))
setfenv(chunk, env)
chunk()
local M = env.RTXMap
check(type(M) == "table", "RTXMap is the interface's global")

-- What every source must answer alike (the stand-ins describe the same small map) ---------------------------------
local function common(source)
    local tag = "[" .. source .. "] "
    check(M.Source() == source and M.Ready(), tag .. "the source")
    check(env.NikNaks == nil or env.NikNaks.CurrentMap ~= nil, tag .. "no NikNaks global of the interface's making")

    local lights = M.Entities("light")
    check(#lights == 1 and lights[1].classname == "light", tag .. "Entities matches the class exactly")
    local light = lights[1]
    check(light.origin == Vector(1, 2, 3), tag .. "an entity's origin is a Vector")
    check(light.angles == Angle(0, 0, 0), tag .. "an entity without angles has 0 0 0")
    check(light._light == "255 255 255 200", tag .. "key values are text")
    check(light.pitch == "-60", tag .. "a number in the map stays text: " .. tostring(light.pitch))
    check(M.Entities("light") ~= lights, tag .. "a new list each call")
    check(#M.Entities() == 6, tag .. "every entity without a class")
    local spot = M.Entities("light_spot")[1]
    check(spot.angles == Angle(-90, 0, 0), tag .. "an entity's angles are an Angle")
    check(M.Entities("info_player_start")[1].origin == Vector(0, 0, 0), tag .. "an unreadable origin is 0 0 0")

    local sky = M.Sky()
    check(sky and sky.origin == Vector(100, 0, 1000) and sky.scale == 16, tag .. "the sky camera")
    check(sky and sky.mins == Vector(300, 0, 0) and sky.maxs == Vector(350, 50, 50), tag .. "the 3D sky box")
    check(M.Sky() ~= sky, tag .. "Sky gives a new table each call")

    local mins, maxs = M.Bounds()
    check(mins == Vector(-500, -500, -60) and maxs == Vector(500, 500, 900), tag .. "the map's bounds")

    local names = M.MaterialNames()
    check(#names == 2 and names[1] == "concrete/floor" and names[2] == "tools/toolsskybox", tag .. "material names")
    names[3] = "x"
    check(#M.MaterialNames() == 2, tag .. "MaterialNames gives a new list each call")
    local models = M.StaticPropModels()
    check(#models == 2 and models[1] == "models/a.mdl", tag .. "static prop models")

    local props = M.StaticProps()
    check(#props == 2, tag .. "two static props")
    local a = props[1]
    check(a.model == "models/a.mdl" and a.origin == Vector(10, 0, 0) and a.angles == Angle(0, 90, 0), tag .. "prop a")
    check(a.skin == 1 and a.scale == 2 and a.index == 0, tag .. "prop a's skin, scale and index")
    check(a.mins == Vector(-8, -8, 0) and a.maxs == Vector(8, 8, 32), tag .. "prop a's scaled box")
    check(props[2].mins == Vector(-16, -16, -16), tag .. "an unreadable model's box is 16 each way")
    check(a.color and a.color.r == 255 and a.color.a == 255, tag .. "prop colour")
    check(#M.StaticPropsNear(Vector(0, 0, 0), 20) == 1, tag .. "props near a point")

    local ldr = M.WorldLights()
    check(#ldr == 1 and ldr[1].type == 1 and ldr[1].origin == Vector(1, 2, 3), tag .. "LDR world lights")
    check(ldr[1].quadratic_attn == 1 and ldr[1].intensity == Vector(1, 1, 1), tag .. "world light fields")
    hdrEnabled = true
    check(M.WorldLights()[1].type == 3, tag .. "HDR world lights when HDR is on")
    hdrEnabled = false

    check(M.Contents(Vector(-1, 0, 0)) == 1 and M.Contents(Vector(10, 0, 0)) == 0, tag .. "contents")
    check(M.Cluster(Vector(-1, 0, 0)) == -1 and M.Cluster(Vector(10, 0, 0)) == 0, tag .. "clusters")
    check(M.Leaf(Vector(10, 0, 0)) == 1 and M.Leaf(Vector(150, 0, 0)) == 2, tag .. "leaf numbers")
    local seen = M.Visible(Vector(10, 0, 0))
    check(seen and seen[0] and seen[1] and not seen[2], tag .. "the clusters seen from cluster 0")
    check(M.Visible(Vector(20, 0, 0)) == seen, tag .. "one shared set per cluster")
    check(M.Visible(Vector(-1, 0, 0)) == nil, tag .. "nothing is seen from outside the map")
    for key in pairs(seen) do check(type(key) == "number", tag .. "the set holds only clusters") end
    local box = M.ClustersInBox(Vector(0, 0, 0), Vector(200, 50, 50))
    check(box[0] and box[1] and box[-1] == nil, tag .. "clusters in a box, none outside the map")
    check(M.IsBoxOutside(Vector(-1, 0, 0), Vector(1, 1, 1)) and not M.IsBoxOutside(Vector(1, 0, 0), Vector(2, 1, 1)),
        tag .. "boxes outside the map")

    local surfaces = M.Surfaces()
    local order = {}
    for i, s in ipairs(surfaces) do order[i] = s.index end
    check(table.concat(order, ",") == "0,1,3,2", tag .. "surfaces once each, leafs inside the map: " .. table.concat(order, ","))
    local byIndex = {}
    for _, s in ipairs(surfaces) do byIndex[s.index] = s end
    check(byIndex[1].material == "TOOLS/TOOLSSKYBOX", tag .. "a surface's material is the map's name")
    check(byIndex[2].displacement and not byIndex[0].displacement, tag .. "displacement surfaces")
    check(byIndex[0].world and not byIndex[3].world, tag .. "a brush entity's face is not the world's")
    check(byIndex[3].translucent and not byIndex[0].translucent, tag .. "translucent surfaces")
    check(byIndex[0].drawn and byIndex[4] == nil, tag .. "drawn surfaces; a leaf outside the map adds none")
    check(byIndex[0].normal == Vector(0, 0, 1), tag .. "a surface's normal")
    local glass = byIndex[3]
    check(glass.model == 1 and byIndex[0].model == 0, tag .. "a surface names its brush model")
    local gc = M.Corners(glass)
    check(vnear(gc[2], Vector(36, 0, 0)) and vnear(gc[3], Vector(36, 64, 0)),
        tag .. "a brush entity's corners are placed by its entity")
    local gt = M.Triangles(glass)
    check(gt and vnear(gt[2].pos, Vector(36, 0, 0)) and near(gt[2].u, 0) and near(gt[2].v, 0.75),
        tag .. "and its triangles, texture coordinates from the model's own space")

    local corners = M.Corners(byIndex[0])
    check(#corners == 4 and corners[3] == Vector(64, 64, 0), tag .. "corners")
    corners[1].x = 999
    check(M.Corners(byIndex[0])[1].x == 0, tag .. "Corners gives new Vectors")
    local tris = M.Triangles(byIndex[0])
    check(tris and #tris == 6, tag .. "a quad is two triangles")
    check(tris and near(tris[3].u, 1) and near(tris[3].v, 0.75), tag .. "texture coordinates over the material's size")
    local dtris = M.Triangles(byIndex[2])
    check(dtris and #dtris == 6 and dtris[2].pos == Vector(6, 0, 10), tag .. "a displacement's triangles")

    local disps = M.Displacements()
    check(#disps == 1 and disps[1].index == 2 and disps[1].power == 2 and disps[1].size == 5, tag .. "one displacement")
    local v = disps[1].vertices
    check(#v == 25 and v[3].pos == Vector(3, 0, 10) and v[3].alpha == 3, tag .. "displacement vertices and alphas")
    check(near(v[3].u, 3 / 64) and near(v[3].v, 0.25), tag .. "displacement coordinates of the surface before it")
    check(disps[1].material == "CONCRETE/FLOOR", tag .. "a displacement's material")
end

-- The reader ---------------------------------------------------------------------------------------------------------
check(M.Start() == "reader", "without NikNaks the reader is the source")
local lazy = M.StaticProps()
check(modelOpens == 0, "a prop's model is not read before its box is asked for")
check(lazy[1].maxs == Vector(8, 8, 32) and modelOpens == 1, "and is read once when it is")
check(lazy[1].mins == Vector(-8, -8, 0) and modelOpens == 1, "the box is kept")
local listed = M.Displacements()
check(#listed == 1 and listed[1].material == "CONCRETE/FLOOR" and displacementReads == 0,
    "listing displacements builds no vertices")
check(#listed[1].vertices == 25 and displacementReads == 1 and #listed[1].vertices == 25 and displacementReads == 1,
    "a displacement's vertices are built once, when first read")
common("reader")
check(worldFaceBoundsArgs and worldFaceBoundsArgs[1] == Vector(300, 0, 0), "the bounds leave the 3D sky box out")
check(loads == 1, "the map is read once: " .. loads)
local mats = M.ModelMaterials("models/props/x.mdl")
check(#mats == 1 and mats[1] == "models/props/crate", "a model's materials, once each, none in error")
mats[2] = "y"
check(#M.ModelMaterials("models/props/x.mdl") == 1, "ModelMaterials gives a new list each call")
check(#M.ModelMaterials("") == 0, "no model, no materials")
check(next(M.Leafs()) ~= nil, "the reader's leafs")
-- A face whose edges name no vertex, as only a damaged or crafted map has it (ADR 0512): the reader gives it no corners.
do
    local vertices, displacement, faces = reader.FaceVertices, reader.Displacement, {}
    for _, s in ipairs(M.Surfaces()) do faces[s.index] = s end
    reader.FaceVertices = function() return {} end
    reader.Displacement = function() return nil, "a displacement's face is not a quad" end
    check(#M.Corners(faces[0]) == 0 and M.Triangles(faces[0]) == nil, "a face without corners is an empty surface")
    check(M.Triangles(faces[2]) == nil, "and so is a displacement on one")
    reader.FaceVertices, reader.Displacement = vertices, displacement
end

-- The stand-in NikNaks map, with NikNaks' public methods only ------------------------------------------------------
local function object(fields, methods)
    local meta = { __index = methods }
    return setmetatable(fields, meta)
end
local FaceMethods = {}
function FaceMethods:GetIndex() return self._i end
function FaceMethods:GetTexture() return self._tex end
function FaceMethods:IsDisplacement() return self._disp end
function FaceMethods:IsWorld() return self._world end
function FaceMethods:ShouldRender() return self._drawn end
function FaceMethods:IsTranslucent() return self._trans end
function FaceMethods:GetNormal() return Vector(0, 0, 1) end
function FaceMethods:GetBModel() return self._world and 0 or 1 end
function FaceMethods:GetVertexs() return { Vector(0, 0, 0), Vector(0, 64, 0), Vector(64, 64, 0), Vector(64, 0, 0) } end
function FaceMethods:GenerateVertexTriangleData()
    if self._disp then
        return { { pos = Vector(1, 0, 10), normal = Vector(0, 0.6, 0.8), u = 0, v = 0 },
                 { pos = Vector(6, 0, 10), normal = Vector(0, 0.6, 0.8), u = 0, v = 0 },
                 { pos = Vector(2, 0, 10), normal = Vector(0, 0.6, 0.8), u = 0, v = 0 },
                 { pos = Vector(2, 0, 10), normal = Vector(0, 0.6, 0.8), u = 0, v = 0 },
                 { pos = Vector(6, 0, 10), normal = Vector(0, 0.6, 0.8), u = 0, v = 0 },
                 { pos = Vector(7, 0, 10), normal = Vector(0, 0.6, 0.8), u = 0, v = 0 } }
    end
    local c = self:GetVertexs()
    local out = {}
    for _, i in ipairs({ 1, 2, 3, 1, 3, 4 }) do
        local pos = self._world and c[i] or placeLocal(c[i])
        out[#out + 1] = { pos = pos, normal = Vector(0, 0, 1), u = c[i].x / 64, v = (c[i].y + 32) / 128 }
    end
    return out
end
function FaceMethods:GenerateVertexData()
    local out = {}
    for i = 1, 25 do out[i] = { pos = Vector(i, 0, 10), normal = Vector(0, 0.6, 0.8), u = i / 64, v = 0.25 } end
    return out
end
function FaceMethods:GetDisplacementInfo() return { power = 2, DispVertStart = 0 } end
local function nkFace(i, tex, disp, world, drawn, trans)
    return object({ _i = i, _tex = tex, _disp = disp, _world = world, _drawn = drawn, _trans = trans }, FaceMethods)
end
local nkFaces = { [0] = nkFace(0, "CONCRETE/FLOOR", false, true, true, false),
                  nkFace(1, "TOOLS/TOOLSSKYBOX", false, true, true, false),
                  nkFace(2, "CONCRETE/FLOOR", true, true, true, false),
                  nkFace(3, "GLASS/WINDOW", false, false, true, true),
                  nkFace(4, "TOOLS/TOOLSNODRAW", false, false, false, false) }
local LeafMethods = {}
function LeafMethods:GetIndex() return self._i end
function LeafMethods:GetCluster() return self._c end
function LeafMethods:IsOutsideMap() return self._c < 0 end
function LeafMethods:GetFaces(withDisplacements)
    assert(withDisplacements == true)
    local list = { [0] = { 4 }, { 0, 1 }, { 0, 3, 2 }, {} }
    local out = {}
    for n, f in ipairs(list[self._i]) do out[n] = nkFaces[f] end
    return out
end
local nkLeafs = { [0] = object({ _i = 0, _c = -1 }, LeafMethods), object({ _i = 1, _c = 0 }, LeafMethods),
                  object({ _i = 2, _c = 1 }, LeafMethods), object({ _i = 3, _c = 2 }, LeafMethods) }
local PropMethods = {}
for _, name in ipairs({ "GetIndex", "GetModel", "GetPos", "GetAngles", "GetSkin", "GetScale", "GetSolid", "GetFlags",
                        "GetLightingOrigin", "GetFadeMinDist", "GetFadeMaxDist", "GetColor" }) do
    PropMethods[name] = function(self) return self["_" .. name] end
end
function PropMethods:GetModelBounds() return self._mins, self._maxs end
local function nkProp(i, model, pos, ang, skin, scale, mins, maxs)
    return object({ _GetIndex = i, _GetModel = model, _GetPos = pos, _GetAngles = ang, _GetSkin = skin,
        _GetScale = scale, _GetSolid = 6, _GetFlags = 0, _GetLightingOrigin = pos, _GetFadeMinDist = 0,
        _GetFadeMaxDist = 0, _GetColor = Color(255, 255, 255, 255), _mins = mins, _maxs = maxs }, PropMethods)
end
local LightMethods = {}
function LightMethods:GetPos() return self.origin end
function LightMethods:GetIntensity() return self.intensity end
function LightMethods:GetNormal() return self.normal end
function LightMethods:GetCluster() return self.cluster end
function LightMethods:GetType() return self.type end
function LightMethods:GetStyle() return self.style end
function LightMethods:GetRadius() return self.radius end
function LightMethods:GetAttenuation() return self.constant_attn, self.linear_attn, self.quadratic_attn end
local function nkLight(kind)
    return object({ origin = Vector(1, 2, 3), intensity = Vector(1, 1, 1), normal = Vector(0, 0, -1), cluster = 0,
        type = kind, style = 0, radius = 0, constant_attn = 0, linear_attn = 0, quadratic_attn = 1 }, LightMethods)
end
local MapMethods = {}
function MapMethods:GetEntities()
    return { [0] = { classname = "worldspawn", skyname = "sky_day01_01" },
             { classname = "sky_camera", origin = Vector(100, 0, 1000), angles = Angle(0, 0, 0), scale = 16 },
             { classname = "light", origin = Vector(1, 2, 3), _light = "255 255 255 200", pitch = -60, OnTrigger = "a" },
             { classname = "light_spot", origin = Vector(4, 5, 6), angles = Angle(-90, 0, 0) },
             { classname = "info_player_start", origin = Vector(0, 0, 0) },
             { classname = "func_brush", model = "*1", origin = Vector(100, 0, 0), angles = Angle(0, 90, 0) } }
end
function MapMethods:GetBrushBounds() return Vector(-500, -500, -60), Vector(500, 500, 900) end
function MapMethods:IsAABBOutsideMap(mins) return mins.x < 0 end
function MapMethods:PointContents(pos) return pos.x < 0 and 1 or 0 end
function MapMethods:ClusterFromPoint(pos) return pos.x < 0 and -1 or (pos.x < 100 and 0 or 1) end
function MapMethods:PointInLeaf(node, pos)
    assert(node == 0)
    return nkLeafs[pos.x < 0 and 0 or (pos.x < 100 and 1 or 2)]
end
function MapMethods:PVSForOrigin(pos)
    return pos.x < 100 and { [0] = true, [1] = true, cluster = "not a cluster" } or { [1] = true }
end
function MapMethods:AABBInLeafs(node) assert(node == 0) return { nkLeafs[0], nkLeafs[1], nkLeafs[2] } end
function MapMethods:HasSkyBox() return true end
function MapMethods:GetSkyBoxPos() return Vector(100, 0, 1000) end
function MapMethods:GetSkyBoxScale() return 16 end
function MapMethods:GetSkyboxSize() return Vector(300, 0, 0), Vector(350, 50, 50) end
function MapMethods:GetTextures() return { "concrete/floor", "tools/toolsskybox" } end
function MapMethods:GetStaticPropModels() return { "models/a.mdl", "models/b.mdl" } end
function MapMethods:GetStaticProps()
    return { [0] = nkProp(0, "models/a.mdl", Vector(10, 0, 0), Angle(0, 90, 0), 1, 2, Vector(-8, -8, 0), Vector(8, 8, 32)),
             nkProp(1, "models/b.mdl", Vector(500, 0, 0), Angle(0, 0, 0), 0, 1, Vector(-16, -16, -16), Vector(16, 16, 16)) }
end
function MapMethods:GetWorldLights() return { [0] = nkLight(1) } end
function MapMethods:GetWorldLightsHDR() return { [0] = nkLight(3) } end
function MapMethods:GetLeafs() return nkLeafs end
function MapMethods:GetFaces() return nkFaces end
function MapMethods:GetDispVerts()
    local out = {}
    for i = 0, 24 do out[i] = { alpha = i + 1 } end
    return out
end
local nkMap = object({}, MapMethods)
local nkMaterialCalls = 0
env.NikNaks = { CurrentMap = nkMap, VERSION = 9.99, ModelMaterials = function(model)
    nkMaterialCalls = nkMaterialCalls + 1
    return { env.Material("models/props/crate") }
end }

check(M.Start() == "niknaks", "with NikNaks loaded NikNaks is the source")
common("niknaks")
check(loads == 1, "the NikNaks source never reads the map itself")
local nkMats = M.ModelMaterials("models/props/y.mdl")
check(#nkMats == 1 and nkMats[1] == "models/props/crate" and nkMaterialCalls == 1, "a model's materials from NikNaks, as names")
check(next(M.Leafs()) == nil, "Leafs is the reader's alone")
check(env.NikNaks.CurrentMap == nkMap and env.NikNaks.VERSION == 9.99, "NikNaks itself is left as it is")

-- Lists made of every face, leaf or displacement are let go of -----------------------------------------------------------
do
    check(M.Start(nil, "reader") == "reader", "the reader for the lists")
    local reads, native = { Faces = 0, Leafs = 0 }, { Faces = reader.Faces, Leafs = reader.Leafs }
    for name, fn in pairs(native) do reader[name] = function(...) reads[name] = reads[name] + 1 return fn(...) end end
    local spots = { Vector(-5, 0, 0), Vector(50, 0, 0), Vector(200, 0, 0), Vector(200, 0, 900) }
    local function answers()
        local out = {}
        for _, pos in ipairs(spots) do
            local seen = M.Visible(pos)
            local list = {}
            for cluster in pairs(seen or {}) do list[#list + 1] = cluster end
            table.sort(list)
            out[#out + 1] = M.Contents(pos) .. "/" .. M.Cluster(pos) .. "/" .. table.concat(list, "+")
        end
        local box = {}
        for cluster in pairs(M.ClustersInBox(Vector(), Vector())) do box[#box + 1] = cluster end
        table.sort(box)
        return table.concat(out, " ") .. " box " .. table.concat(box, "+")
    end
    check(answers() == "1/-1/ 0/0/0+1 0/1/1 0/2/2 box 0+1", "leafs answer as before: " .. answers())
    local function told()
        local out = {}
        for _, s in ipairs(M.Surfaces()) do out[#out + 1] = s.index .. s.material .. tostring(s.world) .. tostring(s.drawn) .. s.normal.z end
        for _, d in ipairs(M.Displacements()) do out[#out + 1] = d.index .. d.material .. d.size .. #d.vertices end
        return table.concat(out, " ")
    end
    local first = told()
    local kept = M.Surfaces()[1]
    local weak = setmetatable({ surfaces = M.Surfaces(), displacements = M.Displacements(), leafs = M.Leafs() }, { __mode = "v" })
    local facesRead, leafsRead = reads.Faces, reads.Leafs
    now = now + 25 letGo()
    check(M.Surfaces() == weak.surfaces and reads.Faces == facesRead, "a list asked for a while ago is still the same one")
    now = now + 25 letGo()
    check(M.Surfaces() == weak.surfaces, "asking for it keeps it")
    now = now + 31 letGo()
    collectgarbage() collectgarbage()
    check(weak.surfaces == nil and weak.displacements == nil and weak.leafs == nil, "after half a minute without a question the lists are gone")
    check(answers() == "1/-1/ 0/0/0+1 0/1/1 0/2/2 box 0+1" and reads.Leafs == leafsRead, "what is asked of a leaf needs none of them")
    check(#M.Corners(kept) == 4 and #M.Triangles(kept) == 6, "a surface somebody kept still tells its corners and triangles")
    check(told() == first and reads.Faces == facesRead + 1, "asked for again, they are read again and are the same")
    for name, fn in pairs(native) do reader[name] = fn end
end

-- How the source is chosen ---------------------------------------------------------------------------------------------
check(M.Start(nil, "reader") == "reader", "the test override takes the reader with NikNaks loaded")
setting = "reader"
check(M.Start() == "reader", "rtx_map_source reader takes the reader")
setting = "auto"
MapMethods.GetDispVerts = nil
said = {}
check(M.Start() == "reader", "a NikNaks without a method the interface calls is not used")
check(said[1] and said[1]:find("has no GetDispVerts", 1, true), "and the console says why: " .. tostring(said[1]))
env.NikNaks = nil
env.RTXMapReader = nil
check(M.Start() == nil and not M.Ready(), "without NikNaks or the reader there is no source")
check(#M.Entities() == 0 and #M.Surfaces() == 0 and M.Sky() == nil and M.Cluster(Vector()) == -1,
    "without a source every answer is empty")
check(env.NikNaks == nil, "the interface never sets a NikNaks global")

if failures > 0 then
    print(string.format("FAIL rtx map: %d check(s)", failures))
    os.exit(1)
end
print(string.format("PASS rtx map (%d checks)", checks))
