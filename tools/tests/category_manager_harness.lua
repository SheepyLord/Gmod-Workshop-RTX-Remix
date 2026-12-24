-- Regression for the RTX fixes' automatic categorization (ADR 0213), without a game: the packaged
-- cl_remix_category_0_manager.lua against stand-ins for GMod, the fixes' map interface (RTXMap) and the native
-- RemixMaterial API.
-- Usage: luajit tools/tests/category_manager_harness.lua <cl_remix_category_0_manager.lua>
local path = assert(arg[1], "usage: category_manager_harness.lua <cl_remix_category_0_manager.lua>")

BRANCH, CLIENT = "x86-64", true
bit = require("bit")
local clock = 0
function SysTime() clock = clock + 0.0005 return clock end -- every look at the clock costs half a millisecond
function CurTime() return clock end
function RealTime() return clock end
function Color(...) return {...} end
local log = {}
function MsgC(...) local parts = {...} log[#log + 1] = tostring(parts[#parts]) end
function print() end
function isstring(v) return type(v) == "string" end
function istable(v) return type(v) == "table" end
function isfunction(v) return type(v) == "function" end
function IsValid(v) return v ~= nil end
function string.EndsWith(s, e) return e == "" or s:sub(-#e) == e end
function string.StartsWith(s, p) return s:sub(1, #p) == p end
function string.Trim(s) return (s:gsub("^%s+", ""):gsub("%s+$", "")) end
function string.Explode(sep, s)
    local out, at = {}, 1
    while true do
        local i, j = s:find(sep, at, true)
        if not i then out[#out + 1] = s:sub(at) return out end
        out[#out + 1] = s:sub(at, i - 1)
        at = j + 1
    end
end
function table.Count(t) local n = 0 for _ in pairs(t) do n = n + 1 end return n end

-- VMT files on the GAME path, and how often each is read.
local vmts, reads = {}, {}
file = {Exists = function() return false end,
    Read = function(name) reads[name] = (reads[name] or 0) + 1 return vmts[name] end}

local values, callbacks, commands, hooks, timers = {}, {}, {}, {}, {}
function GetConVar(name)
    return {GetBool = function() return values[name] ~= nil and values[name] ~= "0" end,
        GetFloat = function() return tonumber(values[name]) or 0 end,
        GetInt = function() return tonumber(values[name]) or 0 end,
        GetString = function() return values[name] or "" end}
end
function CreateClientConVar(name, default) if values[name] == nil then values[name] = default end return GetConVar(name) end
cvars = {AddChangeCallback = function(name, fn) callbacks[name] = callbacks[name] or {} table.insert(callbacks[name], fn) end}
local function Set(name, value)
    local old = values[name]
    values[name] = value
    for _, fn in ipairs(callbacks[name] or {}) do fn(name, old, value) end
end
concommand = {Add = function(name, fn) commands[name] = fn end}
hook = {Add = function(event, name, fn) hooks[event] = hooks[event] or {} hooks[event][name] = fn end,
    Remove = function(event, name) if hooks[event] then hooks[event][name] = nil end end}
timer = {Simple = function(_, fn) timers[#timers + 1] = fn end, Create = function() end}
local mapName = "gm_test"
game = {GetMap = function() return mapName end}
local entities, rounds = {}, 0
ents = {Iterator = function() rounds = rounds + 1 return ipairs({}), entities, 0 end}
function FindMetaTable(name)
    assert(name == "Entity")
    return {IsValid = function(ent) return ent.valid end, GetModel = function(ent) ent.looks = ent.looks + 1 return ent.model end}
end
function RealFrameTime() return 1 / 60 end
local propMaterials = {["models/props/crate.mdl"] = {"models/props/crate_sheet"}}
util = {} -- no GetModelMaterials, as in the game: static props' materials come from RTXMap.ModelMaterials

-- Materials: name -> {shader, kv (key values), ints, throws}. Unknown names are error materials.
local mats = {}
local materialCalls = 0
function Material(name)
    materialCalls = materialCalls + 1
    local m = mats[name]
    if m and m.throws then error("unreadable material " .. name) end
    return {IsError = function() return not m end,
        GetShader = function() return m and m.shader or "LightmappedGeneric" end,
        GetKeyValues = function() return m and m.kv or {} end,
        GetInt = function(_, key) return m and m.ints and m.ints[key] end,
        GetFloat = function() return nil end,
        GetString = function(_, key) return m and m.kv and m.kv[key] end,
        GetTexture = function() return nil end,
        GetVector = function() return nil end,
        GetName = function() return name end}
end

-- The native side: hashes of materials drawn so far, categories, and every write with its automatic flag.
local hashes, categories, writes = {}, {}, {}
local lookups, worldList, clears, registered = 0, nil, 0, {}
local cached = {}
RemixMaterial = {
    GetAllTextureHashes = function(name) lookups = lookups + 1 return hashes[name] end,
    GetHashCategory = function(h) return categories[h] end,
    SetHashCategory = function(h, flags, automatic)
        writes[#writes + 1] = {hash = h, flags = flags, automatic = automatic}
        categories[h] = bit.bor(categories[h] or 0, flags)
        return true
    end,
    RemoveHashCategory = function(h) categories[h] = nil return true end,
    TrackMaterial = function() end,
    SetWorldTextureList = function(list) worldList = list end,
    ClearWorldTextureList = function() worldList = false clears = clears + 1 end,
    RegisterBSPWorldMaterial = function(name) registered[name] = true end,
    GetCachedMaterials = function() return cached end,
    ClearTextureCache = function() end, ClearBSPWorldMaterials = function() end, ClearForceAlbedoHashes = function() end,
    SetAutoCategorization = function() end, SetParticleCategorization = function() end,
    SetDecalCategorization = function() end, SetEmissiveCategorization = function() end, SetDebugOutput = function() end,
}

-- The map, through the fixes' map interface: two brushes, a $decal overlay, glass, a material that cannot be read, two
-- blended displacements with one material (its runtime patch material's name) and a static prop.
local VectorMeta = {}
function Vector(x, y, z) return setmetatable({x = x or 0, y = y or 0, z = z or 0}, VectorMeta) end
VectorMeta.__add = function(a, b) return Vector(a.x + b.x, a.y + b.y, a.z + b.z) end
VectorMeta.__mul = function(a, b)
    if type(a) == "number" then a, b = b, a end
    return Vector(a.x * b, a.y * b, a.z * b)
end
-- A displacement: a flat 3 by 3 grid over a 64-unit square at height z; its vertices count their reads.
local vertexReads = {}
local function displacement(index, material, x0, z)
    vertexReads[index] = 0
    local vertices = {}
    for row = 0, 2 do
        for column = 0, 2 do
            local pos = Vector(x0 + column * 32, row * 32, z)
            vertices[#vertices + 1] = setmetatable({}, {__index = function(_, key)
                if key == "pos" then vertexReads[index] = vertexReads[index] + 1 return pos end
            end})
        end
    end
    return {index = index, material = material, power = 1, size = 3, vertices = vertices}
end
local displacements = {displacement(1, "maps/gm_test/nature/blend_grass_wvt_patch", 0, 0),
    displacement(2, "maps/gm_test/nature/blend_grass_wvt_patch", 64, 0)}
RTXMap = {
    Ready = function() return true end,
    MaterialNames = function() return {"concrete/wall", "concrete/wall", "decals/poster", "glass/window01", "broken/material", "tile/floor"} end,
    Displacements = function() return displacements end,
    StaticProps = function() return {{index = 0, model = "models/props/crate.mdl", skin = 0}} end,
    ModelMaterials = function(model) return propMaterials[model] or {} end,
}
mats["concrete/wall"] = {kv = {["$basetexture"] = "concrete/wall"}}
mats["tile/floor"] = {kv = {}}
mats["decals/poster"] = {kv = {["$decal"] = "1"}, ints = {["$decal"] = 1}}
mats["glass/window01"] = {kv = {["$basetexture"] = "glass/window01"}}
mats["broken/material"] = {throws = true}
mats["nature/blend_grass"] = {kv = {["$basetexture"] = "nature/grass"}}
mats["models/props/crate_sheet"] = {kv = {["$basetexture"] = "models/props/crate_sheet"}}
vmts["materials/tile/floor.vmt"] = '"LightmappedGeneric"\n{\n"$basetexture" "tile/floor"\n}\n'
for name, h in pairs({["concrete/wall"] = "0xA1", ["decals/poster"] = "0xA2", ["glass/window01"] = "0xA3",
        ["tile/floor"] = "0xA4", ["nature/blend_grass"] = "0xA5", ["models/props/crate_sheet"] = "0xA6"}) do
    hashes[name] = {h}
end

dofile(path)
assert(RemixCategoryManager and RemixCategoryManager.StartWorldScan, "the packaged manager has the scan job")
Set("rtx_auto_categorize_emissive", "0")

if arg[2] == "queue_bench" then
    -- Like the native API, an undrawn material returns a fresh empty table. Measure
    -- Lua work only. The game also has to ask the tracker on the other side of the call.
    RemixMaterial.GetAllTextureHashes = function()
        lookups = lookups + 1
        return {}
    end
    jit.off(RemixMaterial.GetAllTextureHashes)
    local drain = hooks.Think.RemixCategoryManager_DrainPending
    for _, size in ipairs({256, 2048, 8192, 16384}) do
        hooks.InitPostEntity.RemixCategoryManager_InitFlags()
        for i = 1, size do RemixCategoryManager.SetMaterialCategory("absent/m" .. i, 0x1000, nil, true) end
        collectgarbage("collect")
        local start = collectgarbage("count")
        for i = 1, size / 64 do drain() end
        collectgarbage("collect")
        local kept = collectgarbage("count") - start
        lookups = 0
        local frames = 2048
        start = os.clock()
        for i = 1, frames do drain() end
        local ms = (os.clock() - start) * 1000 / frames
        collectgarbage("collect")
        collectgarbage("stop")
        start = collectgarbage("count")
        for i = 1, 32 do drain() end
        local heap = (collectgarbage("count") - start) / 32
        collectgarbage("restart")
        assert(RemixCategoryManager.GetPendingCount() == size and lookups == (frames + 32) * 128)
        io.write(string.format("%d entries, %.6f ms/frame, %.2f KiB/frame, %+.2f KiB retained after a lap\n",
            size, ms, heap, kept))
    end
    return
end

local function Think()
    for _, fn in pairs(hooks.Think) do fn() end
end
local function RunScan()
    local steps = 0
    repeat
        local before = materialCalls
        Think()
        steps = steps + 1
        assert(materialCalls - before <= 12, "a frame's step stays small: " .. (materialCalls - before) .. " material lookups")
        assert(steps < 500, "the scan ends")
    until not RemixCategoryManager.IsWorldScanRunning()
    return steps
end
local function FlagsFor(h)
    local flags = 0
    for _, w in ipairs(writes) do if w.hash == h then flags = bit.bor(flags, w.flags) end end
    return flags
end

-- 1. A map load: the delayed timer starts the scan as a job that takes several frames.
hooks.InitPostEntity.RemixCategoryManager_InitFlags()
assert(#timers == 1, "the map load sets one delayed start")
timers[1]()
assert(RemixCategoryManager.IsWorldScanRunning())
local steps = RunScan()
assert(steps > 2, "the scan is spread over frames, not one: " .. steps)
for _, w in ipairs(writes) do assert(w.automatic == true, "automatic writes say so: " .. w.hash) end
assert(FlagsFor("0xA1") == 0x1000 and FlagsFor("0xA4") == 0x1000, "brushes are world decals")
assert(FlagsFor("0xA2") == 0x1000, "the overlay is a decal")
assert(FlagsFor("0xA3") == 0x1000, "glass brushes keep the world rule")
assert(FlagsFor("0xA5") == 0x1000, "the blended displacement is found under the name the tracker uses")
assert(FlagsFor("0xA6") == 0x1000, "static props are world decals")
assert(type(worldList) == "table", "the C++ side gets the world list")
local seen = {}
for _, name in ipairs(worldList) do assert(not seen[name], "listed once: " .. name) seen[name] = true end
assert(seen["nature/blend_grass"] and not seen["maps/gm_test/nature/blend_grass_wvt_patch"])
assert(seen["models/props/crate_sheet"] and seen["concrete/wall"])
local unreadable = false
for _, line in ipairs(log) do if line:find("Unreadable: 1", 1, true) then unreadable = true end end
assert(unreadable, "a material that cannot be read is counted and the scan goes on")
assert((reads["materials/tile/floor.vmt"] or 0) == 1, "each VMT is read once a scan")

-- 2. Idempotence: Scan Now again gives the same categories and no second queue entry per material.
local pendingBefore = RemixCategoryManager.GetPendingCount()
local categoriesBefore = {}
for h, f in pairs(categories) do categoriesBefore[h] = f end
commands.rtx_smart_mark_world(nil, nil, {"force"})
RunScan()
assert(RemixCategoryManager.GetPendingCount() == pendingBefore, "no duplicate queue entries")
for h, f in pairs(categories) do assert(categoriesBefore[h] == f, "same categories: " .. h) end

-- 3. World Geometry off: map geometry is no longer marked, the C++ world list goes, overlays still are decals.
categories, writes = {}, {}
Set("rtx_auto_categorize_world", "0")
assert(worldList == false and clears >= 1, "switching World Geometry off empties the C++ world list")
commands.rtx_smart_mark_world(nil, nil, {"force"})
RunScan()
assert(worldList == false, "no world list is sent while World Geometry is off")
assert(FlagsFor("0xA1") == 0 and FlagsFor("0xA3") == 0 and FlagsFor("0xA4") == 0, "brushes stay as they are")
assert(FlagsFor("0xA5") == 0 and FlagsFor("0xA6") == 0, "displacements and props stay as they are")
assert(FlagsFor("0xA2") == 0x1000, "Overlay Decals still marks the overlay")
assert(registered["concrete/wall"], "world brushes still guard their hashes against particle tags")

-- 4. Overlay Decals off too: nothing is marked.
categories, writes = {}, {}
Set("rtx_auto_categorize_decals", "0")
commands.rtx_smart_mark_world(nil, nil, {"force"})
RunScan()
assert(#writes == 0, "with both switches off the scan marks nothing")
Set("rtx_auto_categorize_decals", "1")
Set("rtx_auto_categorize_world", "1")
assert(RemixCategoryManager.IsWorldScanRunning(), "World Geometry on scans the map again")
RunScan()

-- 5. The queue: one entry per material, merged; a frame looks at a bounded number of entries.
hooks.InitPostEntity.RemixCategoryManager_InitFlags()
timers = {}
RemixCategoryManager.SetMaterialCategory("unseen/a", 0x1000, nil, true)
RemixCategoryManager.SetMaterialCategory("unseen/a", 0x400, nil, true)
assert(RemixCategoryManager.GetPendingCount() == 1, "one entry per material")
for i = 1, 300 do RemixCategoryManager.SetMaterialCategory("unseen/m" .. i, 0x1000, nil, true) end
assert(RemixCategoryManager.GetPendingCount() == 301)
lookups = 0
hooks.Think.RemixCategoryManager_DrainPending()
assert(lookups <= 2 * 64, "a frame checks at most 64 entries: " .. lookups)
-- Drawn now: the merged entry applies both bits.
hashes["unseen/a"] = {"0xB1"}
writes = {}
for _ = 1, 10 do hooks.Think.RemixCategoryManager_DrainPending() end
assert(FlagsFor("0xB1") == 0x1400 and writes[1].automatic == true, "the merged entry applies both bits, automatically")

-- 6. A manual command is not automatic.
writes = {}
hashes["manual/m"] = {"0xC1"}
commands.rtx_set_material_category(nil, nil, {"manual/m", "0x400"})
assert(#writes == 1 and writes[1].hash == "0xC1" and not writes[1].automatic, "manual categories are the player's")

-- 7. Automatic categorization off: the scan stops and its queue goes; a manual entry stays.
RemixCategoryManager.SetMaterialCategory("unseen/manual", 0x1000)
RemixCategoryManager.StartWorldScan(true)
Think()
assert(RemixCategoryManager.IsWorldScanRunning())
Set("rtx_auto_categorize", "0")
assert(not RemixCategoryManager.IsWorldScanRunning(), "switching automatic categorization off stops the scan")
-- The two manual entries stay: the command's watch entry for manual/m and unseen/manual.
assert(RemixCategoryManager.GetPendingCount() == 2, "only the manual entries stay queued: " .. RemixCategoryManager.GetPendingCount())
Set("rtx_auto_categorize", "1")

-- 8. A map change stops the old map's scan, forgets its queue, and its pending timer starts nothing.
hooks.InitPostEntity.RemixCategoryManager_InitFlags()
local oldTimer = timers[#timers]
RemixCategoryManager.StartWorldScan(true)
Think()
assert(RemixCategoryManager.IsWorldScanRunning())
mapName = "gm_other"
hooks.InitPostEntity.RemixCategoryManager_InitFlags()
assert(not RemixCategoryManager.IsWorldScanRunning(), "the new map stops the old scan")
assert(RemixCategoryManager.GetPendingCount() == 0, "the old map's queue is gone")
oldTimer()
assert(not RemixCategoryManager.IsWorldScanRunning(), "the old map's delayed start does nothing")
timers[#timers]()
assert(RemixCategoryManager.IsWorldScanRunning(), "the new map's own start runs")
RunScan()

-- 9. rtx_look_hash on a displacement (GMod names none): the first of the map's displacements the line from the eye
-- meets names it, under the tracker's name; a later look reads the vertices of only the displacements the line can
-- reach; a line that meets none says so.
table.insert(displacements, 1, displacement(3, "maps/gm_test/nature/blend_rock_wvt_patch", 0, -2)) -- below, listed first
local eye, hit = Vector(20, 13, 64), Vector(20, 13, 0)
function LocalPlayer()
    return {GetEyeTrace = function() return {Hit = true, HitTexture = "**displacement**", HitPos = hit} end,
        EyePos = function() return eye end, GetAimVector = function() return Vector(0, 0, -1) end}
end
local function Look()
    log = {}
    for index in pairs(vertexReads) do vertexReads[index] = 0 end
    commands.rtx_look_hash(nil, nil, {})
    for i, line in ipairs(log) do
        if line == "[RTX Look Hash] Surface: " then return log[i + 1] end
    end
end
assert(Look() == "nature/blend_grass\n", "the displacement the line meets first, under the tracker's name")
assert(vertexReads[1] > 0 and vertexReads[2] > 0 and vertexReads[3] > 0, "the first look reads every displacement")
assert(Look() == "nature/blend_grass\n")
assert(vertexReads[2] == 0, "a later look reads only the displacements the line can reach: " .. vertexReads[2])
eye, hit = Vector(500, 500, 64), Vector(500, 500, 0)
assert(Look() == nil, "no surface is named when no displacement meets the line")
local said = false
for _, line in ipairs(log) do if line:find("met none of the map's displacements", 1, true) then said = true end end
assert(said, "the look says that no displacement met the line")

-- 10. Expire entries throughout the list. The cursor still advances in registration order,
-- without copying the whole waiting list into a new table every tick.
hooks.InitPostEntity.RemixCategoryManager_InitFlags()
local requested, fired, lookup = {}, {}, RemixMaterial.GetAllTextureHashes
local drain = hooks.Think.RemixCategoryManager_DrainPending
for i = 1, 141 do
    local name = "queue/" .. i
    RemixCategoryManager.SetMaterialCategory(name, 0x1000, function(success, hash)
        assert(success and not fired[hash], "one callback per late hash")
        fired[hash] = name
    end, true)
    if i % 3 ~= 0 then hashes[name] = {string.format("0xB%04X", i)} end
end
RemixMaterial.GetAllTextureHashes = function(name)
    if not name:find("_stage1", 1, true) then requested[#requested + 1] = name end
    return lookup(name)
end
local function lap(every)
    requested = {}
    for _ = 1, math.ceil(141 / every / 64) do drain() end
    assert(#requested == 141 / every)
    for i = 1, #requested do assert(requested[i] == "queue/" .. i * every, "material order at " .. i) end
end
local inserted, insert = 0, table.insert
table.insert = function(list, value, ...)
    if type(value) == "table" and value.materialsToTry then inserted = inserted + 1 end
    return insert(list, value, ...)
end
lap(1)
table.insert = insert
assert(inserted == 0, "unchanged queue copied " .. inserted .. " entries")
assert(table.Count(fired) == 94)
clock = clock + 9
hashes["queue/64_stage1"] = {"0xD100"}
lap(1)
assert(fired["0xD100"] == "queue/64")
clock = clock + 2
lap(1)
assert(RemixCategoryManager.GetPendingCount() == 48, "a late displacement extended its watch")
clock = clock + 9
drain()
assert(RemixCategoryManager.GetPendingCount() == 47, "only unseen materials remain")
lap(3)
hashes["queue/141"] = {"0xD101"}
lap(3)
assert(fired["0xD101"] == "queue/141" and table.Count(fired) == 96, "the last late hash still arrives")

-- 11. A callback can register another material while older entries expire in the same window.
hooks.InitPostEntity.RemixCategoryManager_InitFlags()
hashes["append/expired"] = {"0xD200"}
RemixCategoryManager.SetMaterialCategory("append/expired", 0x1000, nil, true)
RemixCategoryManager.SetMaterialCategory("append/source", 0x1000, function()
    RemixCategoryManager.SetMaterialCategory("append/late", 0x1000, nil, true)
end, true)
clock = clock + 11
hashes["append/source"] = {"0xD201"}
drain()
assert(RemixCategoryManager.GetPendingCount() == 2)
hashes["append/late"] = {"0xD202"}
drain()
assert(FlagsFor("0xD202") == 0x1000, "appended material survived compaction")

-- A callback that disables automatic work replaces the queue. The old drain must stop there.
hooks.InitPostEntity.RemixCategoryManager_InitFlags()
RemixCategoryManager.SetMaterialCategory("switch/first", 0x1000, function() Set("rtx_auto_categorize", "0") end, true)
RemixCategoryManager.SetMaterialCategory("switch/second", 0x1000, nil, true)
RemixCategoryManager.SetMaterialCategory("switch/manual", 0x1000)
hashes["switch/first"], hashes["switch/second"] = {"0xD300"}, {"0xD301"}
drain()
assert(FlagsFor("0xD301") == 0 and RemixCategoryManager.GetPendingCount() == 1, "automatic switch wins during drain")

-- Expired watches still have a slot until this window closes. Switching off from
-- a later callback must not carry a dead manual entry into the replacement queue.
hooks.InitPostEntity.RemixCategoryManager_InitFlags()
Set("rtx_auto_categorize", "1")
hashes["expired/manual"] = {"0xF100"}
RemixCategoryManager.SetMaterialCategory("expired/manual", 0x1000)
RemixCategoryManager.SetMaterialCategory("flip/off", 0x1000, function() Set("rtx_auto_categorize", "0") end, true)
clock = clock + 11
hashes["flip/off"] = {"0xF101"}
drain()
assert(RemixCategoryManager.GetPendingCount() == 0, "a switch revived an expired manual watch")
hashes["expired/manual"] = {"0xF102"}
drain()
assert(FlagsFor("0xF102") == 0)

-- The converse: an expired automatic watch must not delete the index for a fresh
-- manual entry of the same name. Here the callback runs with the bits already set.
hooks.InitPostEntity.RemixCategoryManager_InitFlags()
Set("rtx_auto_categorize", "1")
hashes["expired/automatic"] = {"0xF110"}
RemixCategoryManager.SetMaterialCategory("expired/automatic", 0x1000, nil, true)
RemixCategoryManager.SetMaterialCategory("flip/world", 0x1000, function()
    hashes["expired/automatic"] = nil
    RemixCategoryManager.SetMaterialCategory("expired/automatic", 0x400)
    Set("rtx_auto_categorize_world", "0")
end, true)
clock = clock + 11
hashes["flip/world"], categories["0xF111"] = {"0xF111"}, 0x1000
drain()
RemixCategoryManager.SetMaterialCategory("EXPIRED/AUTOMATIC", 0x800)
assert(RemixCategoryManager.GetPendingCount() == 1, "a dead watch removed a replacement's index")
hashes["expired/automatic"] = {"0xF112"}
drain()
assert(FlagsFor("0xF112") == 0xC00)

-- A map reset in a callback stops the old drain before its next hash or next
-- material, and anything queued by the new map must keep its own cursor.
hooks.InitPostEntity.RemixCategoryManager_InitFlags()
RemixCategoryManager.SetMaterialCategory("flip/map", 0x1000, function()
    hooks.InitPostEntity.RemixCategoryManager_InitFlags()
    RemixCategoryManager.SetMaterialCategory("map/same", 0x400)
end, true)
RemixCategoryManager.SetMaterialCategory("map/same", 0x1000)
hashes["flip/map"], hashes["map/same"] = {"0xF120", "0xF121"}, {"0xF122"}
drain()
assert(FlagsFor("0xF121") == 0 and FlagsFor("0xF122") == 0x400, "a reset let old work through")
assert(RemixCategoryManager.GetPendingCount() == 1)

-- An exception still reaches the caller, but it cannot leave a dead watch to
-- claim a new hash if the player resumes the game after the error.
hooks.InitPostEntity.RemixCategoryManager_InitFlags()
hashes["failed/expired"] = {"0xF130"}
RemixCategoryManager.SetMaterialCategory("failed/expired", 0x1000)
local token = {}
RemixCategoryManager.SetMaterialCategory("failed/callback", 0x400, function() error(token, 0) end, true)
clock = clock + 11
hashes["failed/callback"] = {"0xF131"}
local ok, why = pcall(drain)
assert(not ok and why == token, "the callback's error must propagate")
assert(RemixCategoryManager.GetPendingCount() == 1, "a failed callback retained an earlier expiration")
hashes["failed/expired"] = {"0xF132"}
drain()
assert(FlagsFor("0xF132") == 0)

-- A nested Think during a callback cannot compact the queue out from under
-- its caller. The tail still runs once, in the original window.
hooks.InitPostEntity.RemixCategoryManager_InitFlags()
hashes["nested/expired"] = {"0xF140"}
RemixCategoryManager.SetMaterialCategory("nested/expired", 0x1000)
RemixCategoryManager.SetMaterialCategory("nested/first", 0x400, function() drain() end, true)
RemixCategoryManager.SetMaterialCategory("nested/last", 0x800)
clock = clock + 11
hashes["nested/first"], hashes["nested/last"] = {"0xF141"}, {"0xF142"}
lookups = 0
drain()
assert(lookups == 6 and FlagsFor("0xF142") == 0x800 and RemixCategoryManager.GetPendingCount() == 2)

-- A manual entry can survive its own callback's switch. A newly applied variant
-- must extend the watch before that callback hands the slot to a new queue.
hooks.InitPostEntity.RemixCategoryManager_InitFlags()
Set("rtx_auto_categorize", "1")
RemixCategoryManager.SetMaterialCategory("active/manual", 0x1000, function(_, hash)
    if hash == "0xF151" then Set("rtx_auto_categorize", "0") end
end)
hashes["active/manual"] = {"0xF150"}
drain()
clock = clock + 9.5
hashes["active/manual"][2] = "0xF151"
drain()
clock = clock + 1
drain()
assert(RemixCategoryManager.GetPendingCount() == 1, "a switch cut short the manual watch extension")
hashes["active/manual"][3] = "0xF152"
drain()
assert(FlagsFor("0xF152") == 0x1000, "a variant after the switch was missed")

-- An existing category also starts its first watch at discovery time, even if
-- the callback changes the setting before the tick ends.
hooks.InitPostEntity.RemixCategoryManager_InitFlags()
Set("rtx_auto_categorize", "1")
RemixCategoryManager.SetMaterialCategory("active/already", 0x1000, function() Set("rtx_auto_categorize", "0") end)
hashes["active/already"], categories["0xF160"] = {"0xF160"}, 0x1000
drain()
clock = clock + 11
drain()
assert(RemixCategoryManager.GetPendingCount() == 0, "the first watch started after its callback")

-- An exception on either side of the tracker boundary must close the same
-- gaps as a callback error. The active entry can be retried once the API works.
for i, method in ipairs({"GetAllTextureHashes", "GetHashCategory", "SetHashCategory"}) do
    hooks.InitPostEntity.RemixCategoryManager_InitFlags()
    local expired, live = "tracker/expired" .. i, "tracker/live" .. i
    local initial, current, late = "0xF17" .. i, "0xF18" .. i, "0xF19" .. i
    hashes[expired] = {initial}
    RemixCategoryManager.SetMaterialCategory(expired, 0x1000)
    RemixCategoryManager.SetMaterialCategory(live, 0x400)
    clock = clock + 11
    hashes[live] = {current}
    local original = RemixMaterial[method]
    RemixMaterial[method] = function(key, ...)
        if key == live or key == current then error(token, 0) end
        return original(key, ...)
    end
    local success, reason = pcall(drain)
    RemixMaterial[method] = original
    assert(not success and reason == token and RemixCategoryManager.GetPendingCount() == 1, method)
    hashes[expired] = {late}
    drain()
    assert(FlagsFor(late) == 0 and FlagsFor(current) == 0x400, method)
end

-- The tracker can also intentionally decline a category. No new
-- attempt is made for that hash until the material is requested again.
hooks.InitPostEntity.RemixCategoryManager_InitFlags()
local tries, original = 0, RemixMaterial.SetHashCategory
RemixCategoryManager.SetMaterialCategory("tracker/declined", 0x400)
hashes["tracker/declined"] = {"0xF200"}
RemixMaterial.SetHashCategory = function() tries = tries + 1 return false end
drain()
drain()
RemixMaterial.SetHashCategory = original
assert(tries == 1)

-- 12. With the tracker's revision a queue at rest asks for nothing. What wakes it: a revision, a request, the end of a
-- watch and, all the same, five seconds.
hooks.InitPostEntity.RemixCategoryManager_InitFlags()
local revision = 7
RemixMaterial.GetMaterialHashRevision = function() return revision end
Set("rtx_auto_categorize", "1")
hashes["rest/watched"] = {"0xF300"}
RemixCategoryManager.SetMaterialCategory("rest/watched", 0x1000)
for i = 1, 200 do RemixCategoryManager.SetMaterialCategory("rest/" .. i, 0x1000, nil, true) end
local function drains(count) for _ = 1, count do clock = clock + 1 / 60 drain() end end
drains(20)
lookups = 0
drains(120)
assert(lookups == 0, "a queue at rest asked for " .. lookups .. " materials")
hashes["rest/150"] = {"0xF301"}
revision = 8
drains(12)
assert(FlagsFor("0xF301") == 0x1000 and lookups == 402, "one pass for one change: " .. lookups)
lookups = 0
RemixCategoryManager.SetMaterialCategory("rest/watched", 0x400)
drains(6)
assert(FlagsFor("0xF300") == 0x1400, "a request for more bits wakes the queue")
hashes["rest/20"] = {"0xF302"} -- nobody says so
drains(5 * 60 + 10)
assert(FlagsFor("0xF302") == 0x1000, "the safety pass")
assert(RemixCategoryManager.GetPendingCount() == 201)
clock = clock + 4
drains(60)
assert(RemixCategoryManager.GetPendingCount() == 199, "watches end without a revision: " .. RemixCategoryManager.GetPendingCount())
RemixMaterial.GetMaterialHashRevision = nil

-- 13. Every entity's model is looked at once a second, never all of them in one frame.
MaterialPipeline = {ToPBR = {RegisterChromeMaterial = function() return true end}}
for i = 1, 1200 do entities[i] = {valid = i % 100 ~= 0, model = "models/m" .. i % 7 .. ".mdl", looks = 0,
    GetMaterials = function() return {} end} end
local most = 0
rounds = 0
for _ = 1, 180 do
    clock = clock + 1 / 60
    local before = 0 for i = 1, 1200 do before = before + entities[i].looks end
    hooks.Think.RemixCategoryManager_ChromeDrain()
    local after = 0 for i = 1, 1200 do after = after + entities[i].looks end
    most = math.max(most, after - before)
end
assert(most <= 30 and rounds <= 4, "a frame looked at " .. most .. " models, " .. rounds .. " rounds")
for i = 1, 1200 do assert(entities[i].looks == 0 == not entities[i].valid and entities[i].looks <= 4, i) end

print = io.write
print("PASS category manager: scan job in steps, switches obeyed, tracker names, one VMT read, unreadable material skipped, idempotent, bounded merged queue, manual vs automatic, master switch and map change, the look at a displacement\n")
