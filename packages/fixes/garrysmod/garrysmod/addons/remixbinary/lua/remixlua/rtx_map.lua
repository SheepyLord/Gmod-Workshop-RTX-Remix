-- The RTX fixes' map interface (ADR 0390): what the fixes' Lua asks of the current map, as plain tables of this
-- file's own making. Two sources give the same answers: NikNaks (a library by Nak2, Steam Workshop item 2861839844),
-- through its public methods, when it is loaded; otherwise the fixes' binary module, which reads Valve's map format
-- itself (RTXMapReader, ADR 0388). Nothing here stands in for NikNaks or answers in its shapes. Documented in
-- rtx_map.lua.md.
if not CLIENT then return end

RTXMap = RTXMap or {}
local M = RTXMap

local CONTENTS_SOLID = 1
local SURF_TRANS = 0x10
local SURF_NODRAW = 0x80
local SURF_SKIP = 0x200

local sourceSetting = CreateClientConVar("rtx_map_source", "auto", true, false,
    "Where the RTX fixes read the map: auto (NikNaks when it is loaded, else their own reader) or reader.")

-- The methods of NikNaks' map that the NikNaks source calls: checked by name, never by NikNaks' version.
local NIKNAKS_METHODS = {
    "GetEntities", "GetBrushBounds", "IsAABBOutsideMap", "PointContents", "ClusterFromPoint", "PointInLeaf",
    "PVSForOrigin", "AABBInLeafs", "HasSkyBox", "GetSkyBoxPos", "GetSkyBoxScale", "GetSkyboxSize", "GetTextures",
    "GetStaticPropModels", "GetStaticProps", "GetWorldLights", "GetWorldLightsHDR", "GetLeafs", "GetFaces",
    "GetDispVerts",
}

local state = { cache = {} }

local function say(text)
    MsgN("[gmRTX] " .. text)
end

-- Values ---------------------------------------------------------------------------------------------------------

local function parseVector(text)
    if isvector(text) then return Vector(text) end
    local x, y, z = string.match(tostring(text or ""), "^%s*(%S+)%s+(%S+)%s+(%S+)")
    x, y, z = tonumber(x), tonumber(y), tonumber(z)
    if not (x and y and z) then return nil end
    return Vector(x, y, z)
end

local function parseAngle(text)
    if isangle(text) then return Angle(text) end
    local p, y, r = string.match(tostring(text or ""), "^%s*(%S+)%s+(%S+)%s+(%S+)")
    p, y, r = tonumber(p), tonumber(y), tonumber(r)
    if not (p and y and r) then return nil end
    return Angle(p, y, r)
end

-- A value as text, whatever the source made of it.
local function asText(value)
    if isstring(value) then return value end
    if isnumber(value) then return tostring(value) end
    if isvector(value) then return string.format("%g %g %g", value.x, value.y, value.z) end
    if isangle(value) then return string.format("%g %g %g", value.p, value.y, value.r) end
    if IsColor and IsColor(value) then return string.format("%d %d %d", value.r, value.g, value.b) end
    return tostring(value)
end

local function copyVector(v) return isvector(v) and Vector(v) or nil end

-- The values of a list keyed by number (from 0 or from 1), in key order.
local function inOrder(list)
    local out = {}
    if not istable(list) then return out end
    for i = 0, table.maxn(list) do
        if list[i] ~= nil then out[#out + 1] = list[i] end
    end
    return out
end

-- The sources ------------------------------------------------------------------------------------------------------

local function niknaksMap()
    local nk = NikNaks
    if not istable(nk) then return nil end
    local map = nk.CurrentMap
    if not istable(map) then return nil end
    for _, name in ipairs(NIKNAKS_METHODS) do
        if not isfunction(map[name]) then return nil, name end
    end
    return map
end

local R = nil
local readerHolds = nil   -- the map the native reader holds (it holds one at a time)

local function readerReady()
    R = RTXMapReader
    if not (istable(R) and isfunction(R.Load)) then return false end
    if state.readerFailed then return false end
    if readerHolds == state.map and R.IsLoaded() then return true end
    local path = "maps/" .. state.map .. ".bsp"
    local handle = file.Open(path, "rb", "GAME")
    if not handle then
        state.readerFailed = "cannot open " .. path
    else
        local size = handle:Size()
        local ok, err = R.Load(size, function(offset, length)
            handle:Seek(offset)
            return handle:Read(length)
        end)
        handle:Close()
        if ok then
            readerHolds = state.map
            return true
        end
        state.readerFailed = tostring(err)
    end
    readerHolds = nil
    say("The RTX fixes' map reader could not read " .. path .. ": " .. state.readerFailed)
    return false
end

-- Picks the source for this map; cl_rtx.lua calls it once NikNaks has had its chance to load. Returns the source's
-- name, or nil when neither can read the map. `force` "reader" takes the reader even with NikNaks loaded (tests).
function M.Start(name, force)
    state = { map = name or game.GetMap(), cache = {} }
    local note
    if force ~= "reader" and sourceSetting:GetString() ~= "reader" then
        local map, missing = niknaksMap()
        if map then
            state.source, state.nk = "niknaks", map
            return state.source
        end
        if missing then note = "the loaded NikNaks has no " .. missing end
    else
        note = force == "reader" and "asked for" or "rtx_map_source is reader"
    end
    if readerReady() then
        state.source = "reader"
        if note then say("The RTX fixes read the map with their own reader: " .. note .. ".") end
        return state.source
    end
    state.source = nil
    return nil
end

function M.Source() return state.source end
function M.Ready() return state.source ~= nil end

-- Lists of every face, leaf or displacement of the map serve whoever builds something of them: the category scan at
-- the map's start, a renderer that is switched on, a console command. Kept for good they were 12 of the client's 50 MB
-- of Lua on gm_construct, more on a larger map, and the collector's longest step, which falls into one frame, took
-- 1.6 to 2.9 ms with them and 0.4 to 0.6 without. So they are let go of once nobody has asked for one for HOLD_SECONDS,
-- and read again when somebody does.
local HOLD_SECONDS = 30
local BUILDING = { faces = true, surfaces = true, leafs = true, dispInfos = true, dispVerts = true, displacements = true }

local function cached(key, build)
    local value = state.cache[key]
    if value == nil then
        value = build() or false
        state.cache[key] = value
    end
    if BUILDING[key] then
        state.asked = state.asked or {}
        state.asked[key] = RealTime()
    end
    return value or nil
end

timer.Create("RTXMap_LetGo", 10, 0, function()
    if not state.asked then return end
    local now = RealTime()
    for key, at in pairs(state.asked) do
        if now - at >= HOLD_SECONDS then state.cache[key], state.asked[key] = nil, nil end
    end
end)

local function fromReader() return state.source == "reader" and readerReady() end

-- Entities -------------------------------------------------------------------------------------------------------

-- Every entity of the map, in map order: its keys as text (the first value of a key that repeats), `origin` a Vector
-- and `angles` an Angle (0 when the map gives none).
local function allEntities()
    return cached("entities", function()
        local out = {}
        local function add(fields)
            local entity = {}
            for key, value in pairs(fields) do
                if key == "origin" then entity.origin = parseVector(value)
                elseif key == "angles" then entity.angles = parseAngle(value)
                else entity[key] = asText(value) end
            end
            entity.origin = entity.origin or Vector(0, 0, 0)
            entity.angles = entity.angles or Angle(0, 0, 0)
            out[#out + 1] = entity
        end
        if state.source == "niknaks" then
            for _, fields in ipairs(inOrder(state.nk:GetEntities())) do
                if istable(fields) then add(fields) end
            end
        elseif fromReader() then
            for _, pairsList in ipairs(R.Entities()) do
                local fields = {}
                for _, kv in ipairs(pairsList) do
                    if fields[kv[1]] == nil then fields[kv[1]] = kv[2] end
                end
                add(fields)
            end
        end
        return out
    end) or {}
end

-- The entities of one class (all when `class` is nil), in map order, in a new list each call. Entries are shared:
-- do not change them.
function M.Entities(class)
    local out = {}
    for _, entity in ipairs(allEntities()) do
        if class == nil or entity.classname == class then out[#out + 1] = entity end
    end
    return out
end

-- The 3D sky box: { origin = the sky camera's position, scale, mins, maxs = the box of the leafs of the sky camera's
-- area that its cluster sees }; nil for a map without one.
function M.Sky()
    local sky = cached("sky", function()
        if state.source == "niknaks" then
            local map = state.nk
            if not map:HasSkyBox() then return false end
            local mins, maxs = map:GetSkyboxSize()
            local origin = map:GetSkyBoxPos()
            if not (mins and maxs and origin) then return false end
            return { origin = Vector(origin), scale = tonumber(map:GetSkyBoxScale()) or 16, mins = Vector(mins), maxs = Vector(maxs) }
        end
        if not fromReader() then return false end
        local camera = M.Entities("sky_camera")[1]
        if not camera then return false end
        local leafs = M.Leafs()
        local leaf = leafs[R.LeafAt(camera.origin, 0)]
        if not leaf or leaf.cluster < 0 then return false end
        local seen = { [leaf.cluster] = true }
        for _, c in ipairs(R.VisibleClusters(leaf.cluster)) do seen[c] = true end
        local mins, maxs
        for _, other in pairs(leafs) do
            if seen[other.cluster] and other.area == leaf.area then
                if not mins then
                    mins, maxs = Vector(other.mins), Vector(other.maxs)
                else
                    mins.x, mins.y, mins.z = math.min(mins.x, other.mins.x), math.min(mins.y, other.mins.y), math.min(mins.z, other.mins.z)
                    maxs.x, maxs.y, maxs.z = math.max(maxs.x, other.maxs.x), math.max(maxs.y, other.maxs.y), math.max(maxs.z, other.maxs.z)
                end
            end
        end
        if not mins then return false end
        return { origin = Vector(camera.origin), scale = tonumber(camera.scale) or 16, mins = mins, maxs = maxs }
    end)
    if not sky then return nil end
    return { origin = Vector(sky.origin), scale = sky.scale, mins = Vector(sky.mins), maxs = Vector(sky.maxs) }
end

-- The box of the map's own geometry, the 3D sky box left out: worldspawn's world_mins and world_maxs as vbsp writes
-- them, or for a map without them the box of the world's faces that are not sky.
function M.Bounds()
    if state.source == "niknaks" then
        local mins, maxs = state.nk:GetBrushBounds()
        return copyVector(mins), copyVector(maxs)
    end
    if not fromReader() then return nil end
    local world = allEntities()[1]
    local mins = world and parseVector(world.world_mins)
    local maxs = world and parseVector(world.world_maxs)
    if mins and maxs then return mins, maxs end
    local sky = M.Sky()
    if sky then return R.WorldFaceBounds(sky.mins, sky.maxs) end
    return R.WorldFaceBounds()
end

-- The map's material names in lower case, in a new list each call.
function M.MaterialNames()
    local names = cached("materialNames", function()
        local list
        if state.source == "niknaks" then list = state.nk:GetTextures()
        elseif fromReader() then list = R.Textures() end
        local out = {}
        for _, name in ipairs(list or {}) do out[#out + 1] = string.lower(asText(name)) end
        return out
    end) or {}
    local out = {}
    for i = 1, #names do out[i] = names[i] end
    return out
end

-- The models of the map's static props, in a new list each call.
function M.StaticPropModels()
    local names = cached("propModels", function()
        local list
        if state.source == "niknaks" then list = state.nk:GetStaticPropModels()
        elseif fromReader() then list = R.StaticPropModels() end
        local out = {}
        for _, name in ipairs(list or {}) do out[#out + 1] = asText(name) end
        return out
    end) or {}
    local out = {}
    for i = 1, #names do out[i] = names[i] end
    return out
end

-- Lights -----------------------------------------------------------------------------------------------------------

-- The lights the map was compiled with (the HDR set when HDR is on and the map has one), in map order: origin,
-- intensity (a Vector), normal, cluster, type, style, stopdot, stopdot2, exponent, radius, constant_attn,
-- linear_attn, quadratic_attn, flags, texinfo, owner, as Valve's map format names them. Shared: do not change them.
function M.WorldLights()
    local hdr = render and isfunction(render.GetHDREnabled) and render.GetHDREnabled() or false
    local function build(useHdr)
        local out = {}
        if state.source == "niknaks" then
            local list = useHdr and state.nk:GetWorldLightsHDR() or state.nk:GetWorldLights()
            for _, l in ipairs(inOrder(list)) do
                if istable(l) then
                    local constant, linear, quadratic
                    if isfunction(l.GetAttenuation) then constant, linear, quadratic = l:GetAttenuation() end
                    out[#out + 1] = {
                        origin = copyVector(isfunction(l.GetPos) and l:GetPos() or l.origin),
                        intensity = copyVector(isfunction(l.GetIntensity) and l:GetIntensity() or l.intensity),
                        normal = copyVector(isfunction(l.GetNormal) and l:GetNormal() or l.normal),
                        cluster = isfunction(l.GetCluster) and l:GetCluster() or l.cluster,
                        type = isfunction(l.GetType) and l:GetType() or l.type,
                        style = isfunction(l.GetStyle) and l:GetStyle() or l.style,
                        radius = isfunction(l.GetRadius) and l:GetRadius() or l.radius,
                        constant_attn = constant or l.constant_attn,
                        linear_attn = linear or l.linear_attn,
                        quadratic_attn = quadratic or l.quadratic_attn,
                        stopdot = l.stopdot, stopdot2 = l.stopdot2, exponent = l.exponent,
                        flags = l.flags, texinfo = l.texinfo,
                        owner = isfunction(l.GetOwner) and l:GetOwner() or l.owner,
                    }
                end
            end
        elseif fromReader() then
            for _, l in ipairs(R.WorldLights(useHdr) or {}) do out[#out + 1] = l end
        end
        return out
    end
    if hdr then
        local lights = cached("lightsHDR", function() return build(true) end) or {}
        if #lights > 0 then return lights end
    end
    return cached("lights", function() return build(false) end) or {}
end

-- Places -----------------------------------------------------------------------------------------------------------

-- The map's leafs by number, from the reader: { index, cluster, area, contents, mins, maxs }. The reader source only.
function M.Leafs()
    if not fromReader() then return {} end
    return cached("leafs", function()
        local out = {}
        for _, raw in ipairs(R.Leafs()) do out[raw.index] = raw end
        return out
    end) or {}
end

local function leafOutside(leaf)
    return leaf.cluster < 0 and bit.band(leaf.contents, CONTENTS_SOLID) ~= 0
end

-- What is asked of the leafs all the time, as plain numbers by leaf number: the list of leafs itself is not kept.
local function leafNumbers()
    return cached("leafNumbers", function()
        local leafs, clusters, contents = M.Leafs(), {}, {}
        for index = 0, table.maxn(leafs) do
            local leaf = leafs[index]
            if leaf then clusters[index], contents[index] = leaf.cluster, leaf.contents end
        end
        return { clusters = clusters, contents = contents }
    end)
end

-- The CONTENTS_ flags of the leaf a position is in (a detail brush, which splits no leaf, does not count).
function M.Contents(pos)
    if state.source == "niknaks" then return state.nk:PointContents(pos) or 0 end
    if not fromReader() then return 0 end
    return leafNumbers().contents[R.LeafAt(pos, 0)] or 0
end

-- The visibility cluster of a position; -1 outside the map.
function M.Cluster(pos)
    if state.source == "niknaks" then return tonumber(state.nk:ClusterFromPoint(pos)) or -1 end
    if not fromReader() then return -1 end
    return leafNumbers().clusters[R.LeafAt(pos, 0)] or -1
end

-- The number of the leaf a position is in, to tell when a position moves into another leaf; nil without a map.
function M.Leaf(pos)
    if state.source == "niknaks" then
        local leaf = state.nk:PointInLeaf(0, pos)
        return istable(leaf) and isfunction(leaf.GetIndex) and leaf:GetIndex() or nil
    end
    if not fromReader() then return nil end
    return R.LeafAt(pos, 0)
end

-- The clusters seen from a position's cluster, its own included, as { [cluster] = true }; nil outside the map. The
-- same table comes back for every position in one cluster while it is kept (the last 128 clusters asked about): do
-- not change it.
function M.Visible(pos)
    local cluster = M.Cluster(pos)
    if cluster < 0 then return nil end
    local sets = state.cache.visible
    if not sets or (state.cache.visibleCount or 0) >= 128 then
        sets = {}
        state.cache.visible, state.cache.visibleCount = sets, 0
    end
    local set = sets[cluster]
    if set then return set end
    set = { [cluster] = true }
    if state.source == "niknaks" then
        local pvs = state.nk:PVSForOrigin(pos)
        if istable(pvs) then
            for c, on in pairs(pvs) do
                if isnumber(c) and on then set[c] = true end
            end
        end
    elseif fromReader() then
        for _, c in ipairs(R.VisibleClusters(cluster)) do set[c] = true end
    end
    sets[cluster] = set
    state.cache.visibleCount = state.cache.visibleCount + 1
    return set
end

-- The clusters of the leafs a box touches, as { [cluster] = true }.
function M.ClustersInBox(mins, maxs)
    local set = {}
    if state.source == "niknaks" then
        for _, leaf in ipairs(inOrder(state.nk:AABBInLeafs(0, mins, maxs))) do
            local c = istable(leaf) and isfunction(leaf.GetCluster) and leaf:GetCluster() or -1
            if c >= 0 then set[c] = true end
        end
    elseif fromReader() then
        local clusters = leafNumbers().clusters
        for _, index in ipairs(R.LeafsInBox(mins, maxs, 0)) do
            local cluster = clusters[index]
            if cluster and cluster >= 0 then set[cluster] = true end
        end
    end
    return set
end

-- True when a box reaches into solid space outside every cluster (outside the map).
function M.IsBoxOutside(mins, maxs)
    if state.source == "niknaks" then return state.nk:IsAABBOutsideMap(mins, maxs) == true end
    if not fromReader() then return false end
    return R.BoxOutside(mins, maxs) == true
end

-- Surfaces ---------------------------------------------------------------------------------------------------------

-- A brush entity's model is stored in its own space; the entity that names it ("*N" in its model key) places it with
-- its origin and angles, as the engine draws it.
local function placements()
    return cached("placements", function()
        local out = {}
        for _, e in ipairs(allEntities()) do
            local n = isstring(e.model) and tonumber(string.match(e.model, "^%*(%d+)$"))
            if n and n > 0 and out[n] == nil then out[n] = { origin = e.origin, angles = e.angles } end
        end
        return out
    end) or {}
end

local function placed(model, pos)
    local p = model and model > 0 and placements()[model]
    if not p then return Vector(pos) end
    return (LocalToWorld(pos, Angle(0, 0, 0), p.origin, p.angles))
end

local function placedNormal(model, normal)
    local n = Vector(normal)
    local p = model and model > 0 and placements()[model]
    if p then n:Rotate(p.angles) end
    return n
end

local surfaceFace = setmetatable({}, { __mode = "k" })   -- a surface record -> NikNaks' face (the NikNaks source)
local surfaceRaw = setmetatable({}, { __mode = "k" })    -- a surface record -> the reader's face record

local function readerFaces()
    return cached("faces", function()
        local owner = {}
        for _, m in ipairs(R.Models()) do
            for f = m.firstface, m.firstface + m.numfaces - 1 do owner[f] = m.index end
        end
        local out = {}
        for _, raw in ipairs(R.Faces()) do
            raw.model = owner[raw.index] or 0
            out[raw.index] = raw
        end
        return out
    end) or {}
end

local function surfaceFromReader(raw)
    local s = {
        index = raw.index,
        material = raw.texture or "",
        displacement = raw.dispinfo >= 0,
        world = raw.model == 0,
        model = raw.model,
        drawn = bit.band(raw.flags, SURF_NODRAW + SURF_SKIP) == 0,
        translucent = bit.band(raw.flags, SURF_TRANS) ~= 0,
        normal = Vector(raw.normal),
    }
    surfaceRaw[s] = raw
    return s
end

local function surfaceFromNikNaks(face)
    local s = {
        index = face:GetIndex(),
        material = asText(face:GetTexture() or ""),
        displacement = face:IsDisplacement() == true,
        world = face:IsWorld() == true,
        model = isfunction(face.GetBModel) and tonumber(face:GetBModel()) or 0,
        drawn = face:ShouldRender() == true,
        translucent = face:IsTranslucent() == true,
        normal = copyVector(face:GetNormal()) or Vector(0, 0, 1),
    }
    surfaceFace[s] = face
    return s
end

-- The faces of the leafs inside the map, displacements included, each once, in leaf order: { index, material (the
-- map's name for it), displacement, world (false for a brush entity's face), drawn (false for nodraw), translucent,
-- normal }. Shared: do not change them.
function M.Surfaces()
    return cached("surfaces", function()
        local out, seen = {}, {}
        if state.source == "niknaks" then
            for _, leaf in ipairs(inOrder(state.nk:GetLeafs())) do
                if istable(leaf) and not leaf:IsOutsideMap() then
                    for _, face in ipairs(inOrder(leaf:GetFaces(true))) do
                        local index = istable(face) and face:GetIndex()
                        if index and not seen[index] then
                            seen[index] = true
                            out[#out + 1] = surfaceFromNikNaks(face)
                        end
                    end
                end
            end
        elseif fromReader() then
            local faces = readerFaces()
            local byLeaf = R.LeafDisplacements()
            local leafs = M.Leafs()
            for index = 0, table.maxn(leafs) do
                local leaf = leafs[index]
                if leaf and not leafOutside(leaf) then
                    local list = R.LeafFaces(index)
                    for _, d in ipairs(byLeaf[index] or {}) do list[#list + 1] = d end
                    for _, f in ipairs(list) do
                        local raw = faces[f]
                        if raw and not seen[f] then
                            seen[f] = true
                            out[#out + 1] = surfaceFromReader(raw)
                        end
                    end
                end
            end
        end
        return out
    end) or {}
end

-- A surface's corners in the world (a brush entity's placed by its entity), in a new list of new Vectors.
function M.Corners(surface)
    local face = surfaceFace[surface]
    local list
    if face then
        list = face:GetVertexs() or {}
    else
        local raw = surfaceRaw[surface]
        if not (raw and fromReader()) then return {} end
        list = R.FaceVertices(raw.index)
    end
    local out = {}
    for i, v in ipairs(list) do out[i] = placed(surface.model, v) end
    return out
end

local texinfos = {}
local function texinfo(index)
    local t = texinfos[index]
    if t == nil then
        t = R.TexInfo(index) or false
        texinfos[index] = t
    end
    return t or nil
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

local function readerGrid(raw)
    local surface = R.Displacement(raw.dispinfo)
    if not surface then return nil end
    local infos = cached("dispInfos", function()
        local out = {}
        for _, d in ipairs(R.DispInfos()) do out[d.index] = d end
        return out
    end) or {}
    local verts = cached("dispVerts", function() return R.DispVerts() end) or {}
    local d = infos[raw.dispinfo]
    local start = d and d.dispVertStart or 0
    local info = texinfo(raw.texinfo)
    local grid = {}
    for i, pos in ipairs(surface.positions) do
        local dv = verts[start + i]
        -- The texture coordinates follow the surface before its displacement.
        local base = dv and (pos - dv.vec * dv.dist) or pos
        local u, v = uvOf(info, base)
        grid[i] = { pos = pos, normal = surface.normals[i] or Vector(raw.normal), u = u, v = v,
            alpha = surface.alphas and surface.alphas[i] or (dv and dv.alpha) or 0 }
    end
    return grid, surface, d
end

-- A surface's triangles as a new flat list of { pos, normal, u, v }, three per triangle, in the world (a brush
-- entity's placed by its entity; texture coordinates over the material's size); nil when it has none.
function M.Triangles(surface)
    local face = surfaceFace[surface]
    if face then
        local list = face:GenerateVertexTriangleData()
        if not istable(list) then return nil end
        local out = {}
        for i, v in ipairs(list) do
            out[i] = { pos = Vector(v.pos), normal = copyVector(v.normal) or Vector(surface.normal), u = v.u or 0, v = v.v or 0 }
        end
        return out
    end
    local raw = surfaceRaw[surface]
    if not (raw and fromReader()) then return nil end
    local out = {}
    if raw.dispinfo >= 0 then
        local grid, disp = readerGrid(raw)
        if not grid then return nil end
        for _, tri in ipairs(disp.triangles) do
            for c = 1, 3 do
                local g = grid[tri[c]]
                out[#out + 1] = { pos = Vector(g.pos), normal = Vector(g.normal), u = g.u, v = g.v }
            end
        end
        return out
    end
    local corners = R.FaceVertices(raw.index)
    if #corners < 3 then return nil end
    local info = texinfo(raw.texinfo)
    local normal = placedNormal(raw.model, raw.normal)
    for c = 2, #corners - 1 do
        for _, pos in ipairs({ corners[1], corners[c], corners[c + 1] }) do
            -- Texture coordinates follow the model's own space; the position is placed in the world.
            local u, v = uvOf(info, pos)
            out[#out + 1] = { pos = placed(raw.model, pos), normal = Vector(normal), u = u, v = v }
        end
    end
    return out
end

-- A displacement's vertices are built when a caller first reads them, so listing a map's displacements (their
-- materials) costs nothing more.
local dispVertices = setmetatable({}, { __mode = "k" })
local DispRecord = { __index = function(record, key)
    if key ~= "vertices" then return nil end
    local build = dispVertices[record]
    dispVertices[record] = nil
    local vertices = build and build() or {}
    rawset(record, "vertices", vertices)
    return vertices
end }

-- The map's displacements, each once: { index, material, power, size (vertices per row), vertices = { pos, normal,
-- u, v, alpha (the blend the mapper painted, 0-255) } in the map's vertex order, rows of `size`, built when first
-- read }. Shared: do not change them.
function M.Displacements()
    return cached("displacements", function()
        local out = {}
        if state.source == "niknaks" then
            local map = state.nk
            local dispVerts
            local seen = {}
            for _, face in ipairs(inOrder(map:GetFaces())) do
                if istable(face) and face:IsDisplacement() then
                    local index = face:GetIndex()
                    if not seen[index] then
                        seen[index] = true
                        local info = face:GetDisplacementInfo() or {}
                        local power = tonumber(info.power) or 2
                        local start = tonumber(info.DispVertStart) or 0
                        local record = setmetatable({ index = index, material = asText(face:GetTexture() or ""),
                            power = power, size = 2 ^ power + 1 }, DispRecord)
                        dispVertices[record] = function()
                            dispVerts = dispVerts or map:GetDispVerts() or {}
                            local vertices = {}
                            for i, g in ipairs(face:GenerateVertexData() or {}) do
                                local dv = dispVerts[start + i - 1]
                                vertices[i] = { pos = Vector(g.pos), normal = copyVector(g.normal) or copyVector(face:GetNormal()),
                                    u = g.u or 0, v = g.v or 0, alpha = dv and tonumber(dv.alpha) or 0 }
                            end
                            return vertices
                        end
                        out[#out + 1] = record
                    end
                end
            end
        elseif fromReader() then
            local faces = readerFaces()
            for index = 0, table.maxn(faces) do
                local raw = faces[index]
                if raw and raw.dispinfo >= 0 then
                    local infos = cached("dispInfos", function()
                        local list = {}
                        for _, d in ipairs(R.DispInfos()) do list[d.index] = d end
                        return list
                    end) or {}
                    local d = infos[raw.dispinfo]
                    local power = d and d.power or 2
                    local record = setmetatable({ index = index, material = raw.texture or "", power = power,
                        size = 2 ^ power + 1 }, DispRecord)
                    dispVertices[record] = function() return readerGrid(raw) or {} end
                    out[#out + 1] = record
                end
            end
        end
        table.sort(out, function(a, b) return a.index < b.index end)
        return out
    end) or {}
end

-- Static props -----------------------------------------------------------------------------------------------------

local modelBoxes = {}

-- A prop's box (`mins`, `maxs`) is read from its model only when a caller first asks for it, so a map's thousands of
-- props cost nothing until one is looked at.
local propBox = setmetatable({}, { __mode = "k" })
local PropRecord = { __index = function(record, key)
    if key ~= "mins" and key ~= "maxs" then return nil end
    local get = propBox[record]
    propBox[record] = nil
    local mins, maxs
    if get then mins, maxs = get() end
    mins, maxs = mins or Vector(-16, -16, -16), maxs or Vector(16, 16, 16)
    rawset(record, "mins", mins)
    rawset(record, "maxs", maxs)
    return key == "mins" and mins or maxs
end }
-- A model's box from its file's header (the hull, or the view box when the hull is empty), model space.
local function modelBox(model)
    local box = modelBoxes[model]
    if box == nil then
        box = false
        local handle = file.Open(model, "rb", "GAME")
        if handle then
            local header = handle:Read(256)
            handle:Close()
            if header and istable(R) and isfunction(R.ModelBoxes) then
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

-- The map's static props, in map order: { index, model, origin, angles, skin, solid, flags, scale, color,
-- lighting_origin, fade_min, fade_max, mins, maxs (the model's box in its own space, scaled, read when first asked
-- for) }. Shared: do not change them.
function M.StaticProps()
    return cached("props", function()
        local out = {}
        if state.source == "niknaks" then
            for i, p in ipairs(inOrder(state.nk:GetStaticProps())) do
                if istable(p) then
                    local color = isfunction(p.GetColor) and p:GetColor() or nil
                    local record = setmetatable({
                        index = isfunction(p.GetIndex) and p:GetIndex() or i - 1,
                        model = asText(p:GetModel() or ""),
                        origin = copyVector(p:GetPos()) or Vector(0, 0, 0),
                        angles = Angle(p:GetAngles() or Angle(0, 0, 0)),
                        skin = tonumber(p:GetSkin()) or 0,
                        solid = isfunction(p.GetSolid) and p:GetSolid() or 0,
                        flags = isfunction(p.GetFlags) and p:GetFlags() or 0,
                        scale = isfunction(p.GetScale) and tonumber(p:GetScale()) or 1,
                        color = (IsColor and IsColor(color)) and Color(color.r, color.g, color.b, color.a) or Color(255, 255, 255),
                        lighting_origin = copyVector(isfunction(p.GetLightingOrigin) and p:GetLightingOrigin() or nil),
                        fade_min = isfunction(p.GetFadeMinDist) and p:GetFadeMinDist() or 0,
                        fade_max = isfunction(p.GetFadeMaxDist) and p:GetFadeMaxDist() or 0,
                    }, PropRecord)
                    propBox[record] = function()
                        if not isfunction(p.GetModelBounds) then return nil end
                        local mins, maxs = p:GetModelBounds()
                        return copyVector(mins), copyVector(maxs)
                    end
                    out[#out + 1] = record
                end
            end
        elseif fromReader() then
            local version = R.Header().staticPropVersion or 0
            for _, raw in ipairs(R.StaticProps()) do
                local scale = raw.uniformScale or 1
                local d = version >= 7 and raw.diffuseModulation or nil
                local record = setmetatable({
                    index = raw.index,
                    model = raw.model,
                    origin = Vector(raw.origin),
                    angles = Angle(raw.angles),
                    skin = raw.skin or 0,
                    solid = raw.solid or 0,
                    flags = raw.flags or 0,
                    scale = scale,
                    color = d and Color(d[1], d[2], d[3], d[4]) or Color(255, 255, 255),
                    lighting_origin = copyVector(raw.lightingOrigin),
                    fade_min = raw.fadeMinDist or 0,
                    fade_max = raw.fadeMaxDist or 0,
                }, PropRecord)
                local model = raw.model
                propBox[record] = function()
                    local box = modelBox(model)
                    if not box then return nil end
                    return box[1] * scale, box[2] * scale
                end
                out[#out + 1] = record
            end
        end
        return out
    end) or {}
end

-- The static props whose origin lies within `radius` of `pos`, in a new list.
function M.StaticPropsNear(pos, radius)
    local found = {}
    local limit = (radius or 0) * (radius or 0)
    for _, prop in ipairs(M.StaticProps()) do
        if prop.origin:DistToSqr(pos) <= limit then found[#found + 1] = prop end
    end
    return found
end

-- Models -----------------------------------------------------------------------------------------------------------

local modelMaterials = {}
-- The names of the materials a model draws with its first skin and default body groups, in a new list.
function M.ModelMaterials(model)
    if not isstring(model) or model == "" then return {} end
    local names = modelMaterials[model]
    if not names then
        names = {}
        local seen = {}
        local function add(name)
            if isstring(name) and name ~= "" and not seen[name] then
                seen[name] = true
                names[#names + 1] = name
            end
        end
        if state.source == "niknaks" and istable(NikNaks) and isfunction(NikNaks.ModelMaterials) then
            for _, mat in pairs(NikNaks.ModelMaterials(model) or {}) do
                add(isstring(mat) and mat or (mat and isfunction(mat.GetName) and mat:GetName()) or nil)
            end
        else
            local ok, meshes = false, nil
            if istable(util) and isfunction(util.GetModelMeshes) then ok, meshes = pcall(util.GetModelMeshes, model, 0, 0) end
            for _, part in ipairs(ok and istable(meshes) and meshes or {}) do
                local name = istable(part) and part.material
                if isstring(name) and name ~= "" then
                    local material = Material(name)
                    if material and not material:IsError() then add(material:GetName()) end
                end
            end
        end
        modelMaterials[model] = names
    end
    local out = {}
    for i = 1, #names do out[i] = names[i] end
    return out
end
