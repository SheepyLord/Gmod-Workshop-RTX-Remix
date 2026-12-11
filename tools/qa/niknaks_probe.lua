-- Asks NikNaks and the RTX fixes' own map reader (ADR 0388) the same questions about the current map, the ones the
-- fixes' Lua asks, and writes each one's answers to data/niknaks_probe/<map>-<impl>.json for niknaks_compare.py.
-- Run in a client realm of an RTX start, after the map has loaded (poc_session.py --lua with --lua-shots, or
-- lua_openscript_cl). Prints NL_NIKNAKS_PROBE lines and NL_SHOT_DONE at the end. Documented in niknaks_probe.lua.md.
local function round(n, places)
    if type(n) ~= "number" then return n end
    if n ~= n then return "nan" end
    local m = 10 ^ (places or 3)
    return math.floor(n * m + 0.5) / m
end

local function plain(value, depth)
    depth = depth or 0
    local kind = type(value)
    if isvector(value) then return { "Vector", round(value.x), round(value.y), round(value.z) } end
    if isangle(value) then return { "Angle", round(value.p), round(value.y), round(value.r) } end
    if IsColor and IsColor(value) then return { "Color", value.r, value.g, value.b, value.a } end
    if kind == "number" then return round(value) end
    if kind == "string" or kind == "boolean" or kind == "nil" then return value end
    if kind == "table" then
        if depth > 1 then return "table" end
        local out = {}
        for k, v in pairs(value) do
            if type(k) ~= "string" or k:sub(1, 2) ~= "__" then
                if type(v) ~= "function" then out[tostring(k)] = plain(v, depth + 1) end
            end
        end
        return out
    end
    if kind == "IMaterial" then return { "IMaterial", value:GetName() } end
    if kind == "Entity" then return { "Entity", IsValid(value) and value:GetClass() or "invalid" } end
    return kind
end

local function keyRange(t)
    local low, high, count = math.huge, -math.huge, 0
    for k in pairs(t or {}) do
        count = count + 1
        if type(k) == "number" then
            low, high = math.min(low, k), math.max(high, k)
        end
    end
    return { count = count, low = count > 0 and low or nil, high = count > 0 and high or nil }
end

local function timed(record, name, fn)
    local start = SysTime()
    local ok, a, b, c = pcall(fn)
    record.ms[name] = round((SysTime() - start) * 1000, 2)
    if not ok then
        record.errors[name] = tostring(a)
        return nil
    end
    return a, b, c
end

local function probe(map, impl)
    local r = { impl = impl, map = game.GetMap(), ms = {}, errors = {}, missing = {} }
    -- A method this NikNaks does not have is recorded as missing and answers nil (the fixes check for it too).
    local function call(name, ...)
        local method = map and map[name]
        if type(method) ~= "function" then
            r.missing[name] = true
            return nil
        end
        local ok, a, b = pcall(method, map, ...)
        if not ok then
            r.errors[name] = tostring(a)
            return nil
        end
        return a, b
    end
    if not map then
        r.errors.map = "no map object"
        return r
    end
    if impl == "niknaks" then
        r.version = NikNaks.VERSION or NikNaks.Version
        local info = debug.getinfo(map.GetFaces or function() end, "S")
        r.source = info and info.short_src
        r.util_GetModelMaterials = util.GetModelMaterials and (debug.getinfo(util.GetModelMaterials, "S").short_src) or false
    end

    -- Entities.
    local all = timed(r, "GetEntities", function() return call("GetEntities") end) or {}
    r.entities = keyRange(all)
    local byClass = {}
    for _, e in pairs(all) do
        local c = e.classname or "?"
        byClass[c] = (byClass[c] or 0) + 1
    end
    r.entityClasses = byClass
    r.entitySamples = {}
    for _, class in ipairs({ "worldspawn", "light", "light_spot", "light_environment", "info_player_start",
                             "sky_camera", "env_cubemap", "func_brush", "prop_physics" }) do
        local found = timed(r, "FindByClass." .. class, function() return call("FindByClass", class) end) or {}
        r.entitySamples[class] = { count = #found, first = found[1] and plain(found[1]) or nil,
                                   firstTypes = {} }
        if found[1] then
            for k, v in pairs(found[1]) do r.entitySamples[class].firstTypes[tostring(k)] = type(v) end
        end
    end

    -- Textures and static prop models.
    local textures = timed(r, "GetTextures", function() return call("GetTextures") end) or {}
    r.textures = { range = keyRange(textures), first = {} }
    for i = 1, math.min(#textures, 12) do r.textures.first[i] = textures[i] end
    local models = timed(r, "GetStaticPropModels", function() return call("GetStaticPropModels") end) or {}
    r.staticPropModels = { range = keyRange(models), first = { models[1], models[2], models[3] } }

    -- Static props.
    local props = timed(r, "GetStaticProps", function() return call("GetStaticProps") end) or {}
    r.staticProps = { range = keyRange(props), samples = {} }
    local ordered = {}
    for k, p in pairs(props) do ordered[#ordered + 1] = { k = k, p = p } end
    table.sort(ordered, function(a, b) return tostring(a.k) < tostring(b.k) end)
    for i = 1, math.min(3, #ordered) do
        local p = ordered[i].p
        local mins, maxs = nil, nil
        if p.GetModelBounds then mins, maxs = p:GetModelBounds() end
        r.staticProps.samples[i] = { key = ordered[i].k, fields = plain(p), pos = p.GetPos and plain(p:GetPos()),
                                     bounds = { plain(mins), plain(maxs) } }
    end
    local sphere = {}
    for i = 1, math.min(20, #ordered) do
        local p = ordered[i].p
        local near = call("FindStaticInSphere", p.Origin + Vector(3, 0, 0), 8) or {}
        local wide = call("FindStaticInSphere", p.Origin + Vector(30, 0, 0), 48) or {}
        sphere[i] = { #near, #wide }
    end
    r.staticProps.sphere = sphere

    -- Leafs and faces.
    local leafs = timed(r, "GetLeafs", function() return call("GetLeafs") end) or {}
    local outside, faceRefs, faceRefsDisp, clusters, outsideNonSolid = 0, 0, 0, {}, 0
    for _, leaf in pairs(leafs) do
        if leaf:IsOutsideMap() then outside = outside + 1 end
        local c = leaf:GetCluster()
        clusters[c] = true
        faceRefs = faceRefs + #(leaf:GetFaces(false) or {})
        faceRefsDisp = faceRefsDisp + #(leaf:GetFaces(true) or {})
    end
    local clusterCount = 0
    for _ in pairs(clusters) do clusterCount = clusterCount + 1 end
    r.leafs = { range = keyRange(leafs), outside = outside, faceRefs = faceRefs, faceRefsWithDisp = faceRefsDisp,
                clusters = clusterCount }
    local firstLeaf = leafs[0] or leafs[1]
    r.leafs.first = firstLeaf and plain(firstLeaf) or nil

    local faces = timed(r, "GetFaces", function() return call("GetFaces") end) or {}
    local stats = { render = 0, translucent = 0, disp = 0, bmodel = 0, parent = 0, nomaterial = 0 }
    for _, f in pairs(faces) do
        if f:ShouldRender() then stats.render = stats.render + 1 end
        if f:IsTranslucent() then stats.translucent = stats.translucent + 1 end
        if f:IsDisplacement() then stats.disp = stats.disp + 1 end
        if (f.__bmodel or 0) > 0 then stats.bmodel = stats.bmodel + 1 end
        if f.__parent ~= nil then stats.parent = stats.parent + 1 end
        if not f:GetMaterial() then stats.nomaterial = stats.nomaterial + 1 end
    end
    r.faces = { range = keyRange(faces), stats = stats, samples = {} }
    local sampleIdx = {}
    for k in pairs(faces) do sampleIdx[#sampleIdx + 1] = k end
    table.sort(sampleIdx)
    for i = 1, math.min(6, #sampleIdx) do
        local f = faces[sampleIdx[i]]
        local tris = f:GenerateVertexTriangleData() or {}
        local verts = f:GetVertexs() or {}
        local mat = f:GetMaterial()
        r.faces.samples[i] = { key = sampleIdx[i], index = f:GetIndex(), material = mat and mat:GetName(),
            texture = plain(f.GetTexture and f:GetTexture()), verts = #verts, firstVert = plain(verts[1]),
            tris = #tris, tri1 = plain(tris[1]), tri2 = plain(tris[2]), tri3 = plain(tris[3]),
            render = f:ShouldRender(), translucent = f:IsTranslucent(), bmodel = f.__bmodel }
    end
    -- The first displacement.
    for _, k in ipairs(sampleIdx) do
        local f = faces[k]
        if f:IsDisplacement() then
            local grid = f.GenerateVertexData and f:GenerateVertexData() or {}
            local info = f.GetDisplacementInfo and f:GetDisplacementInfo() or nil
            local tris = f:GenerateVertexTriangleData() or {}
            r.displacement = { key = k, index = f:GetIndex(), grid = #grid, first = plain(grid[1]),
                               second = plain(grid[2]), last = plain(grid[#grid]), info = plain(info),
                               tris = #tris, tri1 = plain(tris[1]) }
            break
        end
    end
    local dispVerts = timed(r, "GetDispVerts", function() return call("GetDispVerts") end) or {}
    r.dispVerts = { range = keyRange(dispVerts), first = plain(dispVerts[0] or dispVerts[1]) }

    -- Sky box, bounds, models.
    r.sky = { has = call("HasSkyBox") }
    if r.sky.has then
        local mins, maxs = call("GetSkyboxSize")
        r.sky.size = { plain(mins), plain(maxs) }
        r.sky.pos = plain(call("GetSkyBoxPos"))
        r.sky.scale = call("GetSkyBoxScale")
    end
    local bmin, bmax = call("GetBrushBounds")
    r.brushBounds = { plain(bmin), plain(bmax) }
    local brushModels = call("GetModels") or {}
    r.models = { range = keyRange(brushModels), world = plain(brushModels[0]), model0 = plain(call("GetModel", 0)) }

    -- World lights.
    for _, which in ipairs({ "GetWorldLights", "GetWorldLightsHDR" }) do
        local lights = timed(r, which, function() return call(which) end) or {}
        r[which] = { range = keyRange(lights), first = plain(lights[0]) }
    end

    -- Points: spawns, lights, the sky camera, the origin, the player's eye.
    local points = {}
    for _, e in ipairs(call("FindByClass", "info_player_start") or {}) do
        if #points < 3 and isvector(e.origin) then points[#points + 1] = e.origin end
    end
    for _, class in ipairs({ "light", "light_spot" }) do
        for _, e in ipairs(call("FindByClass", class) or {}) do
            if #points < 10 and isvector(e.origin) then points[#points + 1] = e.origin end
        end
    end
    local camera = (call("FindByClass", "sky_camera") or {})[1]
    if camera and isvector(camera.origin) then points[#points + 1] = camera.origin end
    points[#points + 1] = Vector(0, 0, 0)
    if IsValid(LocalPlayer()) then points[#points + 1] = LocalPlayer():EyePos() end
    r.points = {}
    for i, p in ipairs(points) do
        local pvs = call("PVSForOrigin", p) or {}
        local pvsCount, pvsSum = 0, 0
        for c, v in pairs(pvs) do
            if v and type(c) == "number" then
                pvsCount = pvsCount + 1
                pvsSum = pvsSum + c
            end
        end
        local leaf, changed = nil, nil
        leaf, changed = call("PointInLeafCache", 0, p, nil)
        local box = call("AABBInLeafs", 0, p - Vector(64, 64, 64), p + Vector(64, 64, 64)) or {}
        r.points[i] = { at = plain(p), cluster = call("ClusterFromPoint", p), contents = call("PointContents", p),
            outside = call("IsAABBOutsideMap", p - Vector(2, 2, 2), p + Vector(2, 2, 2)),
            near48 = #(call("FindStaticInSphere", p, 48) or {}), pvs = { pvsCount, pvsSum },
            leafCluster = leaf and leaf:GetCluster(), changed = changed, box = #box }
    end
    -- Traces down and ahead from each point.
    r.traces = {}
    for i, p in ipairs(points) do
        local down = call("SurfaceTraceLine", p, p - Vector(0, 0, 4096))
        local ahead = call("SurfaceTraceLine", p, p + Vector(4096, 0, 0))
        local function summary(t)
            if type(t) ~= "table" then return type(t) end
            local m = t.Face and t.Face:GetMaterial()
            return { hit = t.Hit, face = t.Face and t.Face:GetIndex(), material = m and m:GetName(),
                     pos = plain(t.HitPos) }
        end
        r.traces[i] = { down = summary(down), ahead = summary(ahead) }
    end

    -- Model materials.
    local mm = NikNaks.ModelMaterials
    if impl == "fallback" then mm = RTXNikNaksFallback.ModelMaterials end
    r.modelMaterials = {}
    for _, model in ipairs({ models[1], models[2], "models/props_c17/oildrum001.mdl", "models/props_junk/wood_crate001a.mdl" }) do
        if isstring(model) and mm then
            local ok, list = pcall(mm, model)
            local names = {}
            for _, m in pairs(ok and list or {}) do names[#names + 1] = m.GetName and m:GetName() or tostring(m) end
            table.sort(names)
            r.modelMaterials[model] = ok and names or ("error: " .. tostring(list))
        end
    end
    return r
end

local function write(r)
    file.CreateDir("niknaks_probe")
    local name = "niknaks_probe/" .. game.GetMap() .. "-" .. r.impl .. ".json"
    file.Write(name, util.TableToJSON(r, true))
    print("NL_NIKNAKS_PROBE wrote data/" .. name .. " errors=" .. table.Count(r.errors))
end

local function run()
    if NikNaks and not NikNaks.RTXFallback and NikNaks.CurrentMap then
        write(probe(NikNaks.CurrentMap, "niknaks"))
    else
        print("NL_NIKNAKS_PROBE NikNaks is not loaded" .. (NikNaks and NikNaks.RTXFallback and " (the fallback is)" or ""))
    end
    if not RTXNikNaksFallback then include("remixlua/niknaks_fallback.lua") end
    local fallback = RTXNikNaksFallback and RTXNikNaksFallback.NewMap(game.GetMap())
    write(probe(fallback, "fallback"))
    print("NL_SHOT_DONE")
end

timer.Simple(1, function()
    local ok, err = pcall(run)
    if not ok then print("NL_NIKNAKS_PROBE failed: " .. tostring(err)) print("NL_SHOT_DONE") end
end)
