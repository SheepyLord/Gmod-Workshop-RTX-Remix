-- The RTX fixes read the map with NikNaks (a library by Nak2, Steam Workshop item 2861839844). Where NikNaks does not
-- load in this realm (it is not installed, a server's client Lua does not carry it, a test install without the
-- Workshop), this file gives the fixes' Lua the part of NikNaks it uses, read from the map by the fixes' binary module
-- (its RTXMapReader table, ADR 0388). NikNaks itself is used whenever it loads; cl_rtx.lua decides. Written from
-- Valve's map format and the calls the fixes make, not from NikNaks' code. Documented in niknaks_fallback.lua.md.
if not CLIENT then return end

local R = RTXMapReader
RTXNikNaksFallback = RTXNikNaksFallback or {}
local F = RTXNikNaksFallback
F.Available = istable(R) and isfunction(R.Load)

local CONTENTS_SOLID = 1
local SURF_NODRAW = 0x80
local SURF_TRANS = 0x10

local MapMeta, FaceMeta, LeafMeta, PropMeta = {}, {}, {}, {}
MapMeta.__index, FaceMeta.__index, LeafMeta.__index, PropMeta.__index = MapMeta, FaceMeta, LeafMeta, PropMeta

-- The native reader holds one map: the name it holds.
local readerHolds = nil

local function toVector(text)
    if isvector(text) then return text end
    local x, y, z = string.match(tostring(text or ""), "^%s*(%S+)%s+(%S+)%s+(%S+)")
    x, y, z = tonumber(x), tonumber(y), tonumber(z)
    if not (x and y and z) then return nil end
    return Vector(x, y, z)
end

local function toColor(text)
    local r, g, b = string.match(tostring(text or ""), "^%s*(%S+)%s+(%S+)%s+(%S+)")
    r, g, b = tonumber(r), tonumber(g), tonumber(b)
    if not (r and g and b) then return nil end
    return Color(r, g, b)
end

local function toAngle(text)
    if isangle(text) then return text end
    local p, y, r = string.match(tostring(text or ""), "^%s*(%S+)%s+(%S+)%s+(%S+)")
    p, y, r = tonumber(p), tonumber(y), tonumber(r)
    if not (p and y and r) then return nil end
    return Angle(p, y, r)
end

-- Loads the map into the native reader once; false when it cannot be read (said once in the console).
local function ready(self)
    if self._failed then return false end
    if readerHolds == self.name and R.IsLoaded() then return true end
    local path = "maps/" .. self.name .. ".bsp"
    local handle = file.Open(path, "rb", "GAME")
    if not handle then
        self._failed = "cannot open " .. path
    else
        local size = handle:Size()
        local ok, err = R.Load(size, function(offset, length)
            handle:Seek(offset)
            return handle:Read(length)
        end)
        handle:Close()
        if ok then
            readerHolds = self.name
            return true
        end
        self._failed = tostring(err)
    end
    readerHolds = nil
    MsgN("[gmRTX] The RTX fixes' map reader could not read " .. path .. ": " .. self._failed)
    return false
end

local function cached(self, key, build)
    local value = self._cache[key]
    if value == nil then
        if not ready(self) then return nil end
        value = build()
        self._cache[key] = value
    end
    return value
end

-- An entity's value as NikNaks gives it: `origin` a Vector, `angles` an Angle, `rendercolor` a Color, a number where
-- the text is one, the text otherwise.
local function entityValue(key, value)
    if key == "origin" then return toVector(value) end
    if key == "angles" then return toAngle(value) end
    if key == "rendercolor" then return toColor(value) or value end
    local number = tonumber(value)
    if number ~= nil then return number end
    return value
end

-- Entities, keyed from 0 in map order: each a table of its keys (the first value of a key that repeats), every entity
-- with an origin and angles (0 when the map gives none).
local function entities(self)
    return cached(self, "entities", function()
        local out = {}
        for i, pairsList in ipairs(R.Entities()) do
            local entity = {}
            for _, kv in ipairs(pairsList) do
                if entity[kv[1]] == nil then entity[kv[1]] = entityValue(kv[1], kv[2]) end
            end
            if entity.origin == nil then entity.origin = Vector(0, 0, 0) end
            if entity.angles == nil then entity.angles = Angle(0, 0, 0) end
            out[i - 1] = entity
        end
        return out
    end) or {}
end

function MapMeta:GetEntities()
    return entities(self)
end

-- The entities whose class name contains `class` (as NikNaks finds them: "light" also finds light_spot and
-- point_spotlight), in map order, in a new list each call (callers sort and add to it).
function MapMeta:FindByClass(class)
    local found = {}
    local all = entities(self)
    for i = 0, table.maxn(all) do
        local entity = all[i]
        local name = entity and entity.classname
        if isstring(name) then
            local ok, at = pcall(string.find, name, class)
            if ok and at then found[#found + 1] = entity end
        end
    end
    return found
end

local function skyCamera(self)
    local all = entities(self)
    for i = 0, table.maxn(all) do
        local entity = all[i]
        if entity and entity.classname == "sky_camera" then return entity end
    end
    return nil
end

function MapMeta:HasSkyBox()
    return skyCamera(self) ~= nil
end

function MapMeta:GetSkyBoxPos()
    local camera = skyCamera(self)
    return camera and camera.origin and Vector(camera.origin) or nil
end

function MapMeta:GetSkyBoxScale()
    local camera = skyCamera(self)
    return camera and tonumber(camera.scale) or 16
end

-- The 3D sky box's bounds: the leafs of the sky camera's area in the clusters its cluster can see, its own included.
function MapMeta:GetSkyboxSize()
    local camera = skyCamera(self)
    if not (camera and camera.origin) then return nil end
    local box = cached(self, "skybox", function()
        local leaf = self:PointInLeaf(0, camera.origin)
        local cluster = leaf and leaf.cluster or -1
        if cluster < 0 then return false end
        local camera_area = leaf.area
        local seen = { [cluster] = true }
        for _, c in ipairs(R.VisibleClusters(cluster)) do seen[c] = true end
        local mins, maxs
        for _, leaf in pairs(self:GetLeafs()) do
            if seen[leaf.cluster] and leaf.area == camera_area then
                if not mins then
                    mins, maxs = Vector(leaf.mins), Vector(leaf.maxs)
                else
                    mins.x, mins.y, mins.z = math.min(mins.x, leaf.mins.x), math.min(mins.y, leaf.mins.y), math.min(mins.z, leaf.mins.z)
                    maxs.x, maxs.y, maxs.z = math.max(maxs.x, leaf.maxs.x), math.max(maxs.y, leaf.maxs.y), math.max(maxs.z, leaf.maxs.z)
                end
            end
        end
        return mins and { mins, maxs } or false
    end)
    if not box then return nil end
    return Vector(box[1]), Vector(box[2])
end

local function models(self)
    return cached(self, "models", function()
        local out = {}
        for _, m in ipairs(R.Models()) do
            out[m.index] = { min = m.mins, max = m.maxs, origin = m.origin, headnode = m.headnode,
                firstface = m.firstface, numfaces = m.numfaces, index = m.index }
        end
        return out
    end) or {}
end

-- The box of the map's own geometry: worldspawn's world_mins and world_maxs, as vbsp writes them; for a map without
-- them the same box worked out from the world's faces that are not sky, leaving out the 3D sky box.
-- (NikNaks 0.73, the version the package carries, has no GetModels or GetModel; the fixes check for them, so they are
-- left out here too, and the fixes go the way they go with that NikNaks.)
function MapMeta:GetBrushBounds()
    local world = entities(self)[0]
    local mins = world and toVector(world.world_mins)
    local maxs = world and toVector(world.world_maxs)
    if mins and maxs then return mins, maxs end
    if not ready(self) then return nil end
    local skyMins, skyMaxs = self:GetSkyboxSize()
    if skyMins then return R.WorldFaceBounds(skyMins, skyMaxs) end
    return R.WorldFaceBounds()
end

function MapMeta:GetMapName()
    return self.name
end

function MapMeta:GetMapRevision()
    if not ready(self) then return nil end
    return R.Header().revision
end

function MapMeta:GetVersion()
    if not ready(self) then return nil end
    return R.Header().version
end

-- Textures: the map's material names in lower case, in the map's order, in a new list each call (callers add to it).
function MapMeta:GetTextures()
    local names = cached(self, "textures", function() return R.Textures() end)
    if not names then return {} end
    local out = {}
    for i = 1, #names do out[i] = string.lower(names[i]) end
    return out
end

-- Faces -------------------------------------------------------------------------------------------------------

local function faceOwner(self)
    -- The model each face belongs to: 0 for the world, a brush entity's model otherwise.
    return cached(self, "faceOwner", function()
        local owner = {}
        for index, m in pairs(models(self)) do
            for f = m.firstface, m.firstface + m.numfaces - 1 do owner[f] = index end
        end
        return owner
    end) or {}
end

local function faces(self)
    return cached(self, "faces", function()
        local owner = faceOwner(self)
        local out = {}
        for _, raw in ipairs(R.Faces()) do
            raw.__map = self
            raw.__bmodel = owner[raw.index] or 0
            out[raw.index] = setmetatable(raw, FaceMeta)
        end
        return out
    end) or {}
end

function MapMeta:GetFaces()
    return faces(self)
end

local texinfoCache = setmetatable({}, { __mode = "k" })
local function texinfo(self, index)
    local byMap = texinfoCache[self]
    if not byMap then
        byMap = {}
        texinfoCache[self] = byMap
    end
    local t = byMap[index]
    if t == nil then
        t = R.TexInfo(index) or false
        byMap[index] = t
    end
    return t or nil
end

local materials = {}
function FaceMeta:GetMaterial()
    local name = self.texture
    if not name or name == "" then return nil end
    local material = materials[name]
    if material == nil then
        material = Material(name)
        materials[name] = material
    end
    return material
end

function FaceMeta:GetTexture() return self.texture end
function FaceMeta:GetIndex() return self.index end
function FaceMeta:IsDisplacement() return self.dispinfo >= 0 end
function FaceMeta:GetNormal() return Vector(self.normal) end
function FaceMeta:GetFlags() return self.flags end
function FaceMeta:IsTranslucent() return bit.band(self.flags, SURF_TRANS) ~= 0 end
function FaceMeta:ShouldRender() return bit.band(self.flags, SURF_NODRAW) == 0 end
function FaceMeta:IsWorld() return self.__bmodel == 0 end

function FaceMeta:GetVertexs()
    if not ready(self.__map) then return {} end
    return R.FaceVertices(self.index)
end

local function uvOf(info, pos)
    if not info then return 0, 0 end
    local s, t = info.textureVecs[1], info.textureVecs[2]
    local w, h = info.width or 0, info.height or 0
    local u = pos.x * s[1] + pos.y * s[2] + pos.z * s[3] + s[4]
    local v = pos.x * t[1] + pos.y * t[2] + pos.z * t[3] + t[4]
    if w > 0 then u = u / w end
    if h > 0 then v = v / h end
    return u, v
end

-- A face's triangles as a flat list of {pos, normal, u, v}, three per triangle (a fan from the first corner), or
-- for a displacement its surface's triangles.
function FaceMeta:GenerateVertexTriangleData()
    local map = self.__map
    if not ready(map) then return nil end
    local info = texinfo(map, self.texinfo)
    local out = {}
    if self.dispinfo >= 0 then
        local grid = self:GenerateVertexData()
        local surface = R.Displacement(self.dispinfo)
        if not (grid and surface) then return nil end
        for _, tri in ipairs(surface.triangles) do
            for c = 1, 3 do
                local g = grid[tri[c]]
                out[#out + 1] = { pos = Vector(g.pos), normal = Vector(g.normal), u = g.u, v = g.v }
            end
        end
        return out
    end
    local corners = R.FaceVertices(self.index)
    if #corners < 3 then return nil end
    -- Each vertex has its own vectors: a caller may change one in place.
    for c = 2, #corners - 1 do
        for _, pos in ipairs({ corners[1], corners[c], corners[c + 1] }) do
            local u, v = uvOf(info, pos)
            out[#out + 1] = { pos = Vector(pos), normal = Vector(self.normal), u = u, v = v }
        end
    end
    return out
end

-- A displacement's vertex grid in the map's own vertex order, rows of 2^power + 1: {pos, normal, u, v} each, the
-- texture coordinates of the undisplaced surface. For a face that is not a displacement, its corners.
function FaceMeta:GenerateVertexData()
    local map = self.__map
    if not ready(map) then return nil end
    local info = texinfo(map, self.texinfo)
    local out = {}
    if self.dispinfo < 0 then
        for i, pos in ipairs(R.FaceVertices(self.index)) do
            local u, v = uvOf(info, pos)
            out[i] = { pos = pos, normal = Vector(self.normal), u = u, v = v }
        end
        return out
    end
    local surface = R.Displacement(self.dispinfo)
    if not surface then return nil end
    local dispVerts = map:GetDispVerts()
    local d = self:GetDisplacementInfo()
    local start = d and d.DispVertStart or 0
    for i, pos in ipairs(surface.positions) do
        local dv = dispVerts[start + i - 1]
        -- The texture coordinates follow the surface before its displacement.
        local base = dv and (pos - dv.vec * dv.dist) or pos
        local u, v = uvOf(info, base)
        out[i] = { pos = pos, normal = surface.normals[i] or Vector(self.normal), u = u, v = v }
    end
    return out
end

function FaceMeta:GetDisplacementInfo()
    if self.dispinfo < 0 then return nil end
    local map = self.__map
    local infos = cached(map, "dispinfos", function()
        local out = {}
        for _, d in ipairs(R.DispInfos()) do
            out[d.index] = { power = d.power, DispVertStart = d.dispVertStart, DispTriStart = d.dispTriStart,
                startPosition = d.startPosition, minTess = d.minTess, smoothingAngle = d.smoothingAngle,
                contents = d.contents, MapFace = d.mapFace }
        end
        return out
    end)
    return infos and infos[self.dispinfo] or nil
end

function MapMeta:GetDispVerts()
    return cached(self, "dispverts", function()
        local out = {}
        for i, v in ipairs(R.DispVerts()) do out[i - 1] = v end
        return out
    end) or {}
end

-- Leafs --------------------------------------------------------------------------------------------------------

local function leafs(self)
    return cached(self, "leafs", function()
        local out = {}
        for _, raw in ipairs(R.Leafs()) do
            raw.__map = self
            out[raw.index] = setmetatable(raw, LeafMeta)
        end
        return out
    end) or {}
end

function MapMeta:GetLeafs()
    return leafs(self)
end

function LeafMeta:GetIndex() return self.index end
function LeafMeta:GetCluster() return self.cluster end
function LeafMeta:GetContents() return self.contents end
function LeafMeta:GetArea() return self.area end
function LeafMeta:GetBounds() return Vector(self.mins), Vector(self.maxs) end
function LeafMeta:IsOutsideMap() return self.cluster < 0 and bit.band(self.contents, CONTENTS_SOLID) ~= 0 end

-- A leaf's faces; with `includeDisplacements` also the displacements whose surface reaches into the leaf (the map's
-- leaf face lists hold none).
function LeafMeta:GetFaces(includeDisplacements)
    local map = self.__map
    local all = faces(map)
    local out = {}
    if not ready(map) then return out end
    for _, index in ipairs(R.LeafFaces(self.index)) do
        local face = all[index]
        if face then out[#out + 1] = face end
    end
    if includeDisplacements then
        local byLeaf = cached(map, "leafDisplacements", function() return R.LeafDisplacements() end)
        for _, index in ipairs(byLeaf and byLeaf[self.index] or {}) do
            local face = all[index]
            if face then out[#out + 1] = face end
        end
    end
    return out
end

function MapMeta:PointInLeaf(node, pos)
    if not ready(self) then return nil end
    return leafs(self)[R.LeafAt(pos, node or 0)]
end

function MapMeta:PointInLeafCache(node, pos, lastLeaf)
    local leaf = self:PointInLeaf(node, pos)
    return leaf, leaf ~= lastLeaf
end

function MapMeta:AABBInLeafs(node, mins, maxs)
    local out = {}
    if not ready(self) then return out end
    local all = leafs(self)
    for _, index in ipairs(R.LeafsInBox(mins, maxs, node or 0)) do out[#out + 1] = all[index] end
    return out
end

function MapMeta:ClusterFromPoint(pos)
    if not ready(self) then return -1 end
    local leaf = leafs(self)[R.LeafAt(pos, 0)]
    return leaf and leaf.cluster or -1
end

function MapMeta:PointContents(pos)
    if not ready(self) then return 0 end
    return R.ContentsAt(pos)
end

function MapMeta:IsOutsideMap(pos)
    if not ready(self) then return false end
    local leaf = leafs(self)[R.LeafAt(pos, 0)]
    return leaf == nil or leaf:IsOutsideMap()
end

function MapMeta:IsAABBOutsideMap(mins, maxs)
    if not ready(self) then return false end
    return R.BoxOutside(mins, maxs)
end

-- The clusters seen (or heard) from a position's cluster, as a table keyed by cluster number; empty outside the map.
local function clusterSet(self, pos, pas)
    local cluster = self:ClusterFromPoint(pos)
    if cluster < 0 then return {} end
    local key = pas and "pas" or "pvs"
    local sets = self._cache[key]
    if not sets then
        sets = {}
        self._cache[key] = sets
    end
    local set = sets[cluster]
    if not set then
        set = { [cluster] = true }
        for _, c in ipairs(R.VisibleClusters(cluster, pas)) do set[c] = true end
        sets[cluster] = set
    end
    return set
end

function MapMeta:PVSForOrigin(pos) return clusterSet(self, pos, false) end
function MapMeta:PASForOrigin(pos) return clusterSet(self, pos, true) end

-- World lights: a list from 0, as the map stores them.
local function worldLights(self, hdr)
    return cached(self, hdr and "lightsHDR" or "lights", function()
        local out = {}
        for i, light in ipairs(R.WorldLights(hdr)) do out[i - 1] = light end
        return out
    end) or {}
end

function MapMeta:GetWorldLights() return worldLights(self, false) end
function MapMeta:GetWorldLightsHDR() return worldLights(self, true) end

-- The first face a line meets, displacements included: {Hit, HitPos, HitNormal, Fraction, Face, HitTexture}; `Hit` is
-- unset when the line meets nothing, as NikNaks leaves it.
function MapMeta:SurfaceTraceLine(start, endpos)
    local result = { Fraction = 1, HitPos = endpos, StartPos = start }
    if not ready(self) then return result end
    local hit = R.TraceFaces(start, endpos)
    if not hit then return result end
    result.Hit = true
    result.Fraction = hit.fraction
    result.HitPos = hit.position
    result.HitNormal = hit.normal
    result.HitTexture = hit.texture
    result.Face = faces(self)[hit.face]
    return result
end

-- Static props --------------------------------------------------------------------------------------------------

local modelBoxes = {}
-- A model's hull box from its file's header, model space; nil when the file cannot be read.
local function modelBox(model)
    local box = modelBoxes[model]
    if box == nil then
        box = false
        local handle = file.Open(model, "rb", "GAME")
        if handle then
            local header = handle:Read(256)
            handle:Close()
            if header then
                local hullMin, hullMax, viewMin, viewMax = R.ModelBoxes(header)
                if hullMin then
                    if hullMin == hullMax and viewMin ~= viewMax then hullMin, hullMax = viewMin, viewMax end
                    box = { hullMin, hullMax }
                end
            end
        end
        modelBoxes[model] = box
    end
    return box or nil
end

function PropMeta:GetPos() return self.Origin end
function PropMeta:GetAngles() return self.Angles end
function PropMeta:GetModel() return self.PropType end
function PropMeta:GetSkin() return self.Skin end
function PropMeta:GetSolid() return self.Solid end
function PropMeta:GetFlags() return self.Flags end
function PropMeta:GetModelScale() return self.__scale end
function PropMeta:GetLightingOrigin() return self.LightingOrigin end

-- The model's box in its own space (not turned), scaled as the map scales the prop.
function PropMeta:GetModelBounds()
    local box = modelBox(self.PropType)
    if not box then return Vector(-16, -16, -16), Vector(16, 16, 16) end
    local scale = self.__scale or 1
    return box[1] * scale, box[2] * scale
end

local function staticProps(self)
    return cached(self, "staticProps", function()
        local out = {}
        -- Only records from version 7 on carry a colour.
        local version = R.Header().staticPropVersion or 0
        for _, raw in ipairs(R.StaticProps()) do
            local d = version >= 7 and raw.diffuseModulation or nil
            out[raw.index] = setmetatable({
                Index = raw.index,
                version = version,
                PropType = raw.model,
                Origin = raw.origin,
                Angles = raw.angles,
                Skin = raw.skin,
                Solid = raw.solid,
                Flags = raw.flags,
                FadeMinDist = raw.fadeMinDist,
                FadeMaxDist = raw.fadeMaxDist,
                LightingOrigin = raw.lightingOrigin,
                ForcedFadeScale = raw.forcedFadeScale,
                MinDXLevel = raw.minDXLevel,
                MaxDXLevel = raw.maxDXLevel,
                First_leaf = raw.firstLeaf,
                LeafCount = raw.leafCount,
                DiffuseModulation = d and Color(d[1], d[2], d[3], d[4]) or nil,
                __scale = raw.uniformScale,
                __leafs = raw.leafs,
                __map = self,
            }, PropMeta)
        end
        return out
    end) or {}
end

function MapMeta:GetStaticProps()
    return staticProps(self)
end

function MapMeta:GetStaticPropModels()
    local names = cached(self, "staticPropModels", function() return R.StaticPropModels() end)
    if not names then return {} end
    local out = {}
    for i = 1, #names do out[i] = names[i] end
    return out
end

-- The static props whose origin lies within `radius` of `pos`.
function MapMeta:FindStaticInSphere(pos, radius)
    local found = {}
    local limit = (radius or 0) * (radius or 0)
    for _, prop in pairs(staticProps(self)) do
        if prop.Origin:DistToSqr(pos) <= limit then found[#found + 1] = prop end
    end
    return found
end

-- Models' materials ---------------------------------------------------------------------------------------------

local modelMaterialCache = {}
-- The materials a model draws with its first skin and its default body groups, from the engine's own meshes of it.
function F.ModelMaterials(model)
    if not isstring(model) or model == "" then return {} end
    local cachedList = modelMaterialCache[model]
    if cachedList then return table.Copy(cachedList) end
    local out, seen = {}, {}
    local ok, meshes = false, nil
    if istable(util) and isfunction(util.GetModelMeshes) then ok, meshes = pcall(util.GetModelMeshes, model, 0, 0) end
    for _, part in ipairs(ok and istable(meshes) and meshes or {}) do
        local name = istable(part) and part.material
        if isstring(name) and name ~= "" and not seen[name] then
            seen[name] = true
            local material = Material(name)
            if material and not material:IsError() then out[#out + 1] = material end
        end
    end
    modelMaterialCache[model] = out
    return table.Copy(out)
end

-- Installing ----------------------------------------------------------------------------------------------------

function F.NewMap(name)
    if not F.Available then return nil end
    return setmetatable({ name = name or game.GetMap(), _cache = {} }, MapMeta)
end

-- Puts the fallback in NikNaks' place when NikNaks is not loaded; returns true when it did.
function F.Install()
    if NikNaks ~= nil or not F.Available then return false end
    NikNaks = {
        CurrentMap = F.NewMap(game.GetMap()),
        ModelMaterials = F.ModelMaterials,
        RTXFallback = true,
        -- NikNaks' loader compares its version with NikNaks.VERSION before it replaces this table; with none it
        -- stopped with an error. 0 lets a real NikNaks loaded later take over (ADR 0389).
        VERSION = 0,
        Version = 0,
    }
    F.Installed = true
    return true
end
