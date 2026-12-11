-- Asks the RTX fixes' map interface (RTXMap, ADR 0390) the same questions of the current map from each source it can
-- use (NikNaks when it is loaded, the fixes' own reader always), writes each source's answers to
-- data/rtx_map_probe/<map>-<source>.json for rtx_map_compare.py, and leaves the interface on the source it had. Run in
-- a client realm of an RTX start after the map has loaded (poc_session.py --lua with --lua-shots, or
-- lua_openscript_cl). Prints NL_RTXMAP_PROBE lines and NL_SHOT_DONE at the end. Documented in rtx_map_probe.lua.md.
local function r(n, places)
    if type(n) ~= "number" then return n end
    if n ~= n then return "nan" end
    local m = 10 ^ (places or 3)
    return math.floor(n * m + 0.5) / m
end
local function vec(v) return isvector(v) and { r(v.x), r(v.y), r(v.z) } or nil end
local function ang(a) return isangle(a) and { r(a.p), r(a.y), r(a.r) } or nil end

local function text(entity)
    local out = {}
    for key, value in pairs(entity) do
        if key == "origin" then out[key] = vec(value)
        elseif key == "angles" then out[key] = ang(value)
        else out[key] = tostring(value) end
    end
    return out
end

local function collect()
    local M = RTXMap
    local out = { map = game.GetMap(), source = M.Source() }

    local all = M.Entities()
    out.entityCount = #all
    out.entityClasses = {}
    for _, e in ipairs(all) do
        local class = e.classname or "?"
        out.entityClasses[class] = (out.entityClasses[class] or 0) + 1
    end
    out.entities = {}
    for _, class in ipairs({ "worldspawn", "light", "light_spot", "light_environment", "light_dynamic",
                             "point_spotlight", "info_player_start", "sky_camera", "env_fog_controller" }) do
        for i, e in ipairs(M.Entities(class)) do out.entities[class .. "#" .. i] = text(e) end
    end

    local sky = M.Sky()
    out.sky = sky and { origin = vec(sky.origin), scale = sky.scale, mins = vec(sky.mins), maxs = vec(sky.maxs) } or false
    local mins, maxs = M.Bounds()
    out.bounds = { vec(mins), vec(maxs) }

    local names = M.MaterialNames()
    table.sort(names)
    out.materialNames = names
    local models = M.StaticPropModels()
    table.sort(models)
    out.propModels = models

    out.props = {}
    for _, p in ipairs(M.StaticProps()) do
        out.props[tostring(p.index)] = { model = p.model, origin = vec(p.origin), angles = ang(p.angles), skin = p.skin,
            solid = p.solid, flags = p.flags, scale = r(p.scale), color = { p.color.r, p.color.g, p.color.b, p.color.a },
            mins = vec(p.mins), maxs = vec(p.maxs) }
    end

    out.worldLights = {}
    for i, l in ipairs(M.WorldLights()) do
        out.worldLights[i] = { origin = vec(l.origin), intensity = vec(l.intensity), normal = vec(l.normal),
            cluster = l.cluster, type = l.type, style = l.style, radius = r(l.radius),
            attn = { r(l.constant_attn), r(l.linear_attn), r(l.quadratic_attn) } }
    end

    out.surfaces = {}
    for _, s in ipairs(M.Surfaces()) do
        local tris = M.Triangles(s) or {}
        local sx, sy, sz, su, sv = 0, 0, 0, 0, 0
        for _, v in ipairs(tris) do
            sx, sy, sz = sx + v.pos.x, sy + v.pos.y, sz + v.pos.z
            su, sv = su + v.u, sv + v.v
        end
        out.surfaces[tostring(s.index)] = { material = string.lower(s.material), displacement = s.displacement,
            world = s.world, drawn = s.drawn, translucent = s.translucent, normal = vec(s.normal),
            corners = #M.Corners(s), triangles = #tris, sum = { r(sx, 1), r(sy, 1), r(sz, 1) }, uv = { r(su, 2), r(sv, 2) } }
    end

    out.displacements = {}
    for _, d in ipairs(M.Displacements()) do
        local sx, sy, sz, sa, su, sv = 0, 0, 0, 0, 0, 0
        for _, v in ipairs(d.vertices) do
            sx, sy, sz = sx + v.pos.x, sy + v.pos.y, sz + v.pos.z
            sa, su, sv = sa + v.alpha, su + v.u, sv + v.v
        end
        local first = d.vertices[1] or {}
        out.displacements[tostring(d.index)] = { material = string.lower(d.material), power = d.power, size = d.size,
            count = #d.vertices, sum = { r(sx, 1), r(sy, 1), r(sz, 1) }, alpha = r(sa, 1), uv = { r(su, 2), r(sv, 2) },
            first = { pos = vec(first.pos), normal = vec(first.normal), u = r(first.u), v = r(first.v), alpha = r(first.alpha) } }
    end

    -- Places: the player, the lights and the props.
    local points = { LocalPlayer():GetPos() }
    for _, e in ipairs(all) do
        if #points >= 120 then break end
        if e.classname and e.classname:find("^light") then points[#points + 1] = e.origin end
    end
    local props = M.StaticProps()
    for i = 1, math.min(80, #props) do points[#points + 1] = props[i].origin end
    out.places = {}
    for i, p in ipairs(points) do
        local seen = M.Visible(p)
        local n, sum = 0, 0
        if seen then for c in pairs(seen) do n, sum = n + 1, sum + c end end
        out.places[i] = { pos = vec(p), contents = M.Contents(p), cluster = M.Cluster(p), leaf = M.Leaf(p),
            visible = seen and { n, sum } or false }
    end
    out.boxes = {}
    for i = 1, math.min(80, #props) do
        local p = props[i]
        local bmins, bmaxs = p.origin + p.mins, p.origin + p.maxs
        local set = M.ClustersInBox(bmins, bmaxs)
        local n, sum = 0, 0
        for c in pairs(set) do n, sum = n + 1, sum + c end
        out.boxes[i] = { clusters = { n, sum }, outside = M.IsBoxOutside(bmins, bmaxs) }
    end

    out.modelMaterials = {}
    for i = 1, math.min(20, #models) do
        local list = M.ModelMaterials(models[i])
        table.sort(list)
        out.modelMaterials[models[i]] = list
    end
    return out
end

local function dump(source)
    local started = SysTime()
    local ok, data = pcall(collect)
    if not ok then
        print("NL_RTXMAP_PROBE " .. source .. " failed: " .. tostring(data))
        return
    end
    data.seconds = r(SysTime() - started)
    file.CreateDir("rtx_map_probe")
    local name = "rtx_map_probe/" .. game.GetMap() .. "-" .. source .. ".json"
    file.Write(name, util.TableToJSON(data, true))
    local surfaces = 0
    for _ in pairs(data.surfaces) do surfaces = surfaces + 1 end
    print(string.format("NL_RTXMAP_PROBE wrote data/%s: %d entities, %d surfaces, %d props, %d world lights, %.2f s",
        name, data.entityCount, surfaces, table.Count(data.props), #data.worldLights, data.seconds))
end

local function run()
    if not (istable(RTXMap) and RTXMap.Ready()) then
        print("NL_RTXMAP_PROBE the map interface has no source on this map")
        return
    end
    local original = RTXMap.Source()
    print("NL_RTXMAP_PROBE source in use: " .. tostring(original))
    if original == "niknaks" then dump("niknaks") end
    RTXMap.Start(nil, "reader")
    dump("reader")
    if original ~= "reader" then RTXMap.Start() end
    print("NL_RTXMAP_PROBE source after: " .. tostring(RTXMap.Source()))
end

local ok, err = pcall(run)
if not ok then print("NL_RTXMAP_PROBE failed: " .. tostring(err)) end
print("NL_SHOT_DONE")
