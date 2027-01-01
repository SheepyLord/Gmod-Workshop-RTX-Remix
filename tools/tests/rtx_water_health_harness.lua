-- GitHub issue 46: RTX Water's map faces are not drawn while it draws the water, categories Remix refused are tried
-- again, and a self-check names tag textures that are not the RTX package's files. The shipped cl_data.lua and
-- cl_core.lua run under LuaJIT with GMod stood in (LuaJIT's own bit library, as GMod's).
-- luajit rtx_water_health_harness.lua <rtx_water lua folder> <scenario> [<folder of the unpacked tag VTFs>]
-- prints PASS <scenario>. Scenarios: crc, tags_ok, tags_copy, faces, categories, categories_error, recover, calm, scattering,
-- source_effects, source_start, source_return, source_state.
local dir, scenario, tagdir = arg[1], arg[2], arg[3]
assert(dir and scenario, "usage: rtx_water_health_harness.lua <lua/rtx_water> <scenario> [<tag folder>]")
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
    if name == "RTXWaterNative" or name == "RTXWater_Data" or name == "RTXWater" or name == "NativeLoaderRasterActive"
        or name == "NativeLoaderDX9Active" or name == "NativeLoaderRenderer" then return nil end
    if type(name) == "string" and name:match("^[A-Z][A-Z0-9_]*$") then return 0 end
    return STUB
end})
CLIENT, SERVER = true, false
function istable(v) return type(v) == "table" end
function isstring(v) return type(v) == "string" end
function Color(r, g, b, a) return {r = r, g = g, b = b, a = a} end
function math.Clamp(v, lo, hi) return math.max(lo, math.min(hi, v)) end
function table.Copy(t) local c = {} for k, v in pairs(t) do c[k] = v end return c end
function table.Merge(a, b) for k, v in pairs(b) do a[k] = v end return a end
function table.Count(t) local n = 0 for _ in pairs(t) do n = n + 1 end return n end

-- The console: what RTX Water wrote.
local logs = {}
function MsgC(...)
    local parts = {}
    for _, v in ipairs({...}) do if type(v) == "string" then parts[#parts + 1] = v end end
    logs[#logs + 1] = table.concat(parts)
end
local function count(text)
    local n = 0
    for _, line in ipairs(logs) do if line:find(text, 1, true) then n = n + 1 end end
    return n
end
local function logged(text) return count(text) > 0 end

local convars, defaults = {}, {}
function CreateClientConVar(name, default)
    if default ~= nil then defaults[name] = default end
    if convars[name] == nil then convars[name] = default end
    local c = {}
    function c:GetName() return name end
    function c:GetString() return convars[name] end
    function c:GetInt() return math.floor(tonumber(convars[name]) or 0) end
    function c:GetFloat() return tonumber(convars[name]) or 0 end
    function c:GetBool() return (tonumber(convars[name]) or 0) ~= 0 end
    function c:GetDefault() return defaults[name] end
    function c:SetString(v) convars[name] = tostring(v) end
    function c:SetInt(v) convars[name] = tostring(v) end
    return c
end
function GetConVar(name) if convars[name] ~= nil then return CreateClientConVar(name) end end
function RunConsoleCommand(name, v) convars[name] = tostring(v) end
cvars = {AddChangeCallback = function() end}
local commands, timers, soon = {}, {}, {}
concommand = {Add = function(name, fn) commands[name] = fn end}
local hooks = {}
hook = {
    Add = function(event, id, fn) hooks[event] = hooks[event] or {} hooks[event][id] = fn end,
    Remove = function(event, id) if hooks[event] then hooks[event][id] = nil end end,
    Run = function(event, ...)
        for _, fn in pairs(hooks[event] or {}) do
            local answer = fn(...)
            if answer ~= nil then return answer end
        end
    end,
}
-- (the switch's flag is set before anybody hears of the change: nativeloader_renderer.lua)
local function renderer(traced)
    NativeLoaderRasterActive = not traced
    hook.Run("NativeLoaderRendererChanged", traced)
end
timer = {
    Create = function(name, _, _, fn) timers[name] = fn end,
    Remove = function(name) timers[name] = nil end,
    Simple = function(_, fn) soon[#soon + 1] = fn end,
}
-- The next tick: what waits for it. The next picture: what is done before anything of it is drawn.
local function tick() local now = soon soon = {} for _, fn in ipairs(now) do fn() end end
local function picture() hook.Run("PreRender") end
function SysTime() return os.clock() end
game = {GetMap = function() return "gm_test" end}

-- Materials: flags and textures as the engine keeps them; sizes[texture] is the size a texture loads at.
local mats, sizes = {}, {}
local function itexture(name)
    local s = sizes[name] or {16, 16}
    return {IsError = function() return false end, GetName = function() return name end,
            Width = function() return s[1] end, Height = function() return s[2] end}
end
local function material(name, flags, base, normal)
    local m = {name = name, flags = flags, tex = {["$basetexture"] = base, ["$normalmap"] = normal}}
    -- (as the game reads it from its file: for the other renderer's shaders it does so again)
    function m.reread() m.flags, m.tex = flags, {["$basetexture"] = base, ["$normalmap"] = normal} end
    function m:IsError() return false end
    function m:GetName() return self.name end
    function m:GetInt(k) if k == "$flags" then return self.flags end end
    function m:SetInt(k, v) if k == "$flags" then self.flags = v end end
    function m:GetTexture(k) return self.tex[k] and itexture(self.tex[k]) or nil end
    function m:SetTexture(k, v) self.tex[k] = type(v) == "string" and v or v:GetName() end
    function m:GetString() return "" end
    function m:GetVector() return nil end
    function m:GetFloat() return 0 end
    mats[name] = m
    return m
end
function Material(name) return mats[name] or material(name, 0) end
function CreateMaterial(name, _, kv) return material(name, 0, kv and kv["$basetexture"]) end

-- Files: what the game reads ("GAME"), what exists in each search path, the data folder.
local gamefiles, exists, addonDirs, data = {}, {}, {}, {}
local function exist(path, id) exists[id] = exists[id] or {} exists[id][path] = true end
file = {
    Open = function(path, _, id)
        local d = id == "GAME" and gamefiles[path]
        if not d then return nil end
        return {Size = function() return #d end, Read = function(_, n) return d:sub(1, n) end, Close = function() end}
    end,
    Exists = function(path, id) return exists[id] ~= nil and exists[id][path] == true end,
    Find = function(pattern, id)
        if pattern == "addons/*" and id == "MOD" then return {}, addonDirs end
        return {}, {}
    end,
    Read = function(path) return data[path] end,
    Write = function(path, s) data[path] = s end,
    Delete = function(path) data[path] = nil end,
    CreateDir = function() end,
}
local function copy(v)
    if type(v) ~= "table" then return v end
    local c = {}
    for k, x in pairs(v) do c[k] = copy(x) end
    return c
end
local json = {}
util = {
    TableToJSON = function(t) json[#json + 1] = copy(t) return "json:" .. #json end,
    JSONToTable = function(s) local i = tonumber((s or ""):match("^json:(%d+)$")) return i and copy(json[i]) or nil end,
}
local workshop = {}
engine = {GetAddons = function() return workshop end}

-- Remix, as the RTX fixes' module offers it.
local categoryCalls, refuse = 0, nil
RemixConfig = {SetConfigVariable = function() return true end, GetConfigVariable = function() return "" end}
RemixMaterial = {
    SetHashCategory = function(hash, category)
        categoryCalls = categoryCalls + 1
        if refuse == "error" then error("RemixMaterial.SetHashCategory: Remix API not initialized") end
        return refuse ~= "refuse"
    end,
    RemoveHashCategory = function() return true end,
}

RTXWater = {}
dofile(dir .. "/cl_data.lua")
dofile(dir .. "/cl_core.lua")
local W, D = RTXWater, RTXWater_Data

-- What cl_surface.lua, cl_ripples.lua, cl_splash.lua and cl_native.lua give cl_core.lua.
local function nothing() end
W.Surface = {worldMaterials = {}, entityMaterials = {}, planes = {}, LuaFits = function() return true end,
             SetTag = nothing, Build = nothing, Destroy = nothing}
function W.Surface.Discover()
    W.Surface.worldMaterials = {["water/pool"] = true, ["water/pool_beneath"] = true}
    W.Surface.entityMaterials = {["water/entity"] = true}
    return {faces = 4, planes = 1, tiles = 10}
end
W.Ripples = {Start = nothing, Stop = nothing, Update = nothing, Draw = nothing, Configure = nothing,
             Count = function() return 0 end, stats = {}, hot = {}, tracked = {}}
W.Splash = {Configure = nothing, Draw = nothing, Flying = function() return 0 end}
W.Under = {Start = nothing}
W.Lens = {Clear = nothing, Busy = function() return false end}
W.Prints = {Clear = nothing, count = 0}
W.White, W.Clouds = {total = 0, Clear = nothing, Configure = nothing}, {Free = nothing}
W.Sounds = {Start = nothing, Stop = nothing, queue = {}, loops = {}}
W.Native = {Wanted = function() return false end, Apply = nothing, Stop = nothing, Frame = nothing}

local TRANSLUCENT, NO_DRAW = 2097152, 4
local TAGS = {"hidden"}
for _, spray in pairs(D.spray) do TAGS[#TAGS + 1] = spray.texture:match("^rtx_water/(.+)$") end
for _, id in ipairs(D.order.types) do
    for _, wid in ipairs(D.order.waves) do TAGS[#TAGS + 1] = D.types[id].tags[wid].texture:match("^rtx_water/(.+)$") end
end
local function loadTags()
    assert(tagdir, "this scenario needs the folder of the unpacked tag VTFs")
    for _, name in ipairs(TAGS) do
        local f = assert(io.open(tagdir .. "/" .. name .. ".vtf", "rb"))
        gamefiles["materials/rtx_water/" .. name .. ".vtf"] = f:read("*a")
        f:close()
    end
end
-- The map's water of these scenarios, and the renderer switch as its controller works it (nativeloader_renderer.lua): the word
-- first, then the game's own shaders, for which every material is read anew.
local function lake()
    for _, name in ipairs({"water/pool", "water/pool_beneath", "water/entity"}) do material(name, 0, "water/normal", "water/normal") end
end
local function own(why)
    for _, name in ipairs({"water/pool", "water/pool_beneath", "water/entity"}) do
        eq(mats[name].flags, 0, name .. " flags, " .. why)
        eq(mats[name].tex["$basetexture"], "water/normal", name .. " base, " .. why)
    end
end
local function reread() for _, m in pairs(mats) do m.reread() end end
local function shaders(dx9)
    NativeLoaderDX9Active = dx9
    reread()
    hook.Run("NativeLoaderShaderChanged", dx9)
end
local function toSource()
    renderer(false)
    tick()
    shaders(true)
end
local function toRTX()
    shaders(false)
    renderer(true)
end
local function crcOf(texture)
    if texture == D.hidden.texture then return D.hidden.crc end
    for _, spray in pairs(D.spray) do if spray.texture == texture then return spray.crc end end
    for _, t in pairs(D.types) do for _, tag in pairs(t.tags) do if tag.texture == texture then return tag.crc end end end
end

if scenario == "crc" then
    -- The self-check's CRC-32 is zlib's: the check value, and every tag file to the CRC cl_data.lua records.
    eq(W.crc32("123456789"), 0xCBF43926, "the CRC-32 check value")
    eq(W.crc32(""), 0, "the CRC-32 of nothing")
    loadTags()
    eq(#TAGS, 19 + table.Count(D.spray), "tags")
    for _, name in ipairs(TAGS) do
        local texture = "rtx_water/" .. name
        eq(W.crc32(gamefiles["materials/" .. texture .. ".vtf"]), crcOf(texture), texture)
    end
elseif scenario == "tags_ok" then
    -- The RTX package's files: nothing to say.
    loadTags()
    eq(W.CheckTags(true), true, "the package's tags")
    eq(#W.health.tags.wrong, 0, "wrong tags") eq(W.health.tags.unread, 0, "unread tags")
    eq(#W.Problems(), 0, "problems")
    eq(#logs, 0, "console lines")
elseif scenario == "tags_copy" then
    -- An old copy of the hide tag wins the file lookup: it is named, with its loaded size and where copies are.
    loadTags()
    local path = "materials/rtx_water/hidden.vtf"
    local old = gamefiles[path]
    -- the flags are bytes 21-24; NOLOD (0x200) is in the second
    gamefiles[path] = old:sub(1, 21) .. string.char(bit.band(old:byte(22), 0xFD)) .. old:sub(23)  -- no NOLOD
    sizes["rtx_water/hidden"] = {8, 8}
    addonDirs = {"rtx_water", "old_water", "unrelated"}
    exist("addons/rtx_water/" .. path, "MOD")   -- the package's own folder
    exist("addons/old_water/" .. path, "MOD")
    workshop = {{title = "Old RTX Water", wsid = "123", mounted = true},
                {title = "Not mounted", wsid = "9", mounted = false}}
    exist(path, "Old RTX Water") exist(path, "Not mounted")
    eq(W.CheckTags(true), false, "an old copy")
    local t = W.health.tags
    eq(#t.wrong, 1, "wrong tags")
    eq(t.wrong[1].texture, "rtx_water/hidden", "the wrong tag")
    eq(t.wrong[1].expected, D.hidden.crc, "the package's CRC")
    eq(t.wrong[1].crc, W.crc32(gamefiles[path]), "the loaded file's CRC")
    eq(t.wrong[1].w, 8, "its loaded width")
    eq(table.concat(t.others, " | "), "garrysmod/addons/old_water | Old RTX Water (Workshop 123)", "other copies")
    eq(table.concat(W.Problems(), ","), "tags", "problems")
    assert(logged("1 of RTX Water's tag textures are not the RTX package's files (materials/rtx_water/hidden.vtf"),
        "the console names the file")
    assert(logged("loaded at 8x8"), "the console gives its size")
    assert(logged("other copies: garrysmod/addons/old_water, Old RTX Water (Workshop 123); remove them"),
        "the console names the copies")
    -- a copy loose in the game folder itself
    exist(path, "MOD")
    W.CheckTags(false)
    eq(W.health.tags.others[1], "garrysmod/" .. path, "a loose copy in garrysmod/")
elseif scenario == "faces" then
    -- While RTX Water draws the water the map's faces are not drawn; the map's own faces with its material (mesh 0)
    -- are; a material's own no-draw flag is kept; stopping puts every flag back.
    material("water/pool", 0, "water/normal", "water/normal")
    material("water/pool_beneath", NO_DRAW, "water/normal", "water/normal")
    material("water/entity", 0, "water/normal", "water/normal")
    W.Start()
    eq(W.running, true, "running")
    for _, name in ipairs({"water/pool", "water/pool_beneath"}) do
        eq(mats[name].flags, TRANSLUCENT + NO_DRAW, name .. " flags while RTX Water draws the water")
        eq(mats[name].tex["$basetexture"], D.hidden.texture, name .. " base")
        eq(mats[name].tex["$normalmap"], D.hidden.texture, name .. " normal map")
    end
    -- calm by default (ADR 0430): no map profile, no choice of the player
    eq(W.state.waves, "calm", "the default waves")
    local tag = D.types.lake.tags.calm.texture
    eq(mats["water/entity"].flags, TRANSLUCENT, "water on a brush entity is drawn")
    eq(mats["water/entity"].tex["$basetexture"], tag, "water on a brush entity carries the water tag")
    eq(#W.Problems(), 0, "problems")
    commands.rtx_water_status()
    assert(logged("the map's own water faces: 2 of 2 materials not drawn"), "rtx_water_status counts them")
    assert(logged("texture categories set (1 tries)"), "rtx_water_status says the categories are set")
    -- the maintenance timer keeps the flag, as it keeps the tags
    mats["water/pool"].flags = TRANSLUCENT
    timers.RTXWater_Maintain()
    eq(mats["water/pool"].flags, TRANSLUCENT + NO_DRAW, "the flag put back by the maintenance timer")
    -- the map's own faces with RTX Water's material: drawn again, but a material's own flag stays
    RunConsoleCommand("rtx_water_mesh", "0")
    W.Refresh()
    eq(mats["water/pool"].flags, TRANSLUCENT, "water/pool with the map's own faces")
    eq(mats["water/pool"].tex["$basetexture"], tag, "water/pool's tag with the map's own faces")
    eq(mats["water/pool_beneath"].flags, TRANSLUCENT + NO_DRAW, "a material's own no-draw flag")
    RunConsoleCommand("rtx_water_mesh", "1")
    W.Refresh()
    eq(mats["water/pool"].flags, TRANSLUCENT + NO_DRAW, "water/pool drawn by RTX Water again")
    local stops = 0
    W.Ripples.Stop = function() stops = stops + 1 end
    for _ = 1, 2 do
        renderer(false)
        eq(W.source, true, "Source is drawing the map's own water")
        eq(W.running, true, "the same simulation continues in Source")
        eq(next(W.original), nil, "no hidden water materials in Source")
        timers.RTXWater_Maintain()
        W.Refresh()
        eq(mats["water/pool"].flags, 0, "maintenance cannot hide Source water")
        eq(mats["water/pool"].tex["$basetexture"], "water/normal", "original water texture")
        renderer(true)
        eq(mats["water/pool"].flags, TRANSLUCENT + NO_DRAW, "restore RTX water before tracing")
        eq(mats["water/pool"].tex["$basetexture"], D.hidden.texture, "RTX tag restored")
        eq(stops, 0, "a renderer change does not discard the waves")
    end
    W.Stop()
    eq(stops, 1, "explicit shutdown stops the simulation")
    eq(mats["water/pool"].flags, 0, "water/pool's flags after RTX Water stops")
    eq(mats["water/pool"].tex["$basetexture"], "water/normal", "water/pool's texture after RTX Water stops")
    eq(mats["water/pool_beneath"].flags, NO_DRAW, "water/pool_beneath's flags after RTX Water stops")
    eq(mats["water/entity"].flags, 0, "water/entity's flags after RTX Water stops")
elseif scenario == "categories" then
    -- Categories Remix refused are tried again by the maintenance timer, and the panel warns until they are set.
    refuse = "refuse"
    W.Start()
    eq(W.categoriesSet, false, "categories set after a refusal")
    eq(W.health.categories, "the runtime refused it", "what went wrong")
    eq(table.concat(W.Problems(), ","), "categories", "problems")
    assert(logged("RTX Remix did not take 15 of RTX Water's texture categories (the runtime refused it)"),
        "the console says so once")
    local calls = categoryCalls
    timers.RTXWater_Maintain()
    assert(categoryCalls > calls, "tried again")
    eq(count("did not take"), 1, "said once, not at each try")
    refuse = nil
    timers.RTXWater_Maintain()
    eq(W.categoriesSet, true, "categories set at the third try")
    eq(W.health.categories, true, "the health")
    eq(#W.Problems(), 0, "problems")
    assert(logged("RTX Remix took RTX Water's texture categories after 3 tries"), "the console says when they are set")
    calls = categoryCalls
    timers.RTXWater_Maintain()
    eq(categoryCalls, calls, "set categories are not asked again")
elseif scenario == "categories_error" then
    -- A call that raises an error (the Remix API not initialised) is a refusal with its message.
    refuse = "error"
    W.Start()
    eq(W.categoriesSet, false, "categories set after an error")
    assert(tostring(W.health.categories):find("Remix API not initialized", 1, true), "the error kept")
elseif scenario == "recover" then
    -- Water materials an earlier map left hidden are put back at the next map's start, even with RTX Water off there,
    -- and so is one that kept only our no-draw flag after another add-on bound other textures to it.
    material("water/shared", TRANSLUCENT + NO_DRAW, D.hidden.texture, D.hidden.texture)
    material("water/retagged", TRANSLUCENT + NO_DRAW, "other/texture", "other/normal")
    material("water/untouched", NO_DRAW, "own/texture", "own/normal")
    data["rtx_water/originals.json"] = util.TableToJSON({
        ["water/shared"] = {flags = 0, base = "water/base", normal = "water/normal"},
        ["water/retagged"] = {flags = 0, base = "water/base2", normal = "water/normal2"},
        ["water/untouched"] = {flags = NO_DRAW, base = "own/texture", normal = "own/normal"},
    })
    RunConsoleCommand("rtx_water_enable", "0")
    W.Start()
    eq(W.running, nil, "RTX Water stays off")
    eq(mats["water/shared"].flags, 0, "water/shared's flags")
    eq(mats["water/shared"].tex["$basetexture"], "water/base", "water/shared's texture")
    eq(mats["water/retagged"].flags, 0, "water/retagged's flags")
    eq(mats["water/untouched"].flags, NO_DRAW, "a material with its own no-draw flag")
    eq(data["rtx_water/originals.json"], nil, "the record of the earlier map")
    assert(logged("restored 2 water materials an earlier map left changed"), "the console says so")
elseif scenario == "calm" then
    -- Water is calm unless the player or a map's profile asks for waves (the user's request of 2026-12-19, ADR 0430).
    W.profile = nil
    eq(W.Resolve().waves, "calm", "Auto without a profile")
    eq(W.BuiltinProfiles.gm_construct.waves, nil, "gm_construct's built-in profile leaves the waves to the default")
    eq(W.BuiltinProfiles.gm_construct.type, "lake", "gm_construct's lake")
    W.profile = W.BuiltinProfiles.gm_construct
    local s = W.Resolve()
    eq(s.type, "lake", "gm_construct's type") eq(s.waves, "calm", "gm_construct's waves")
    W.profile = {type = "ocean", waves = "swell"}
    eq(W.Resolve().waves, "swell", "a map add-on's profile")
    RunConsoleCommand("rtx_water_waves", "ripple")
    eq(W.Resolve().waves, "ripple", "the player's choice over the profile")
    eq(GetConVar("rtx_water_waves"):GetDefault(), "auto", "the setting's default stays Auto")
elseif scenario == "scattering" then
    -- How much light the water itself throws back goes with its type, with a look of one's own by its clarity (ADR 0541).
    local set, writes = {}, 0
    RemixConfig.SetConfigVariable = function(key, value) set[key] = value if key == "rtx.gmod.water.scattering" then writes = writes + 1 end return false end
    material("water/pool", 0, "water/normal", "water/normal") material("water/pool_beneath", 0, "water/normal", "water/normal") material("water/entity", 0, "water/normal", "water/normal")
    W.Start()
    eq(set["rtx.gmod.water.scattering"], "0.170", "a lake") eq(writes, 1, "once, also where the renderer does not know it")
    RunConsoleCommand("rtx_water_type", "muddy") W.Refresh() eq(set["rtx.gmod.water.scattering"], "15.000", "mud")
    RunConsoleCommand("rtx_water_type", "pool") W.Refresh() eq(set["rtx.gmod.water.scattering"], "0.050", "a pool")
    W.Native.cvCustom, W.Native.cvClarity = CreateClientConVar("rtx_water_custom", "1"), CreateClientConVar("rtx_water_clarity", "700")
    W.Refresh() eq(set["rtx.gmod.water.scattering"], "0.050", "without native water the pool still uses its preset")
    W.Native.Wanted = function() return true end
    W.Refresh() eq(set["rtx.gmod.water.scattering"], "0.080", "a look of one's own")
    -- The page's slider for the light in the water: at 100 RTX Remix's own is left alone, also at the next change of another setting.
    local LIGHT = "rtx.gmod.water.lightInWater"
    eq(set[LIGHT], nil, "as made: not written") eq(W.knowsLight, false, "a renderer that does not know it")
    RemixConfig.SetConfigVariable = function(key, value) set[key] = value return true end
    RunConsoleCommand("rtx_water_light", "150") W.Refresh() eq(set[LIGHT], "1.50", "half as much again") eq(W.knowsLight, true, "one that does")
    set[LIGHT] = "0.70" RunConsoleCommand("rtx_water_type", "lake") W.Refresh() eq(set[LIGHT], "0.70", "what somebody sets in Remix's own menu holds")
    RunConsoleCommand("rtx_water_light", "100") W.Refresh() eq(set[LIGHT], "1.00", "back to as made, once") set[LIGHT] = "0.70" W.Refresh() eq(set[LIGHT], "0.70", "and only once")
    RunConsoleCommand("rtx_water_light", "0") W.Refresh() eq(set[LIGHT], "0.00", "none") W.Stop() eq(set[LIGHT], "1.00", "as made again when RTX Water stops")
    RunConsoleCommand("rtx_water_light", "100") set[LIGHT] = "0.70" W.Start() eq(set[LIGHT], "0.70", "and at the next start the other menu's holds")
elseif scenario == "source_effects" then
    -- The engine's spray and wakes are hidden while RTX draws, for RTX Water has its own. In Source nothing of the game's is hidden, whatever
    -- RTX Water throws there: its picture of the spray is also that of every shot nobody tells of, of the sandbox's emitter and of other add-ons.
    local EFFECTS = {"effects/splash2", "effects/splashwake1", "effects/splashwake3", "effects/splashwake4"}
    for _, name in ipairs(EFFECTS) do material(name, TRANSLUCENT, name) end
    lake()
    local function shown(all, why)
        for _, name in ipairs(EFFECTS) do eq(mats[name].flags, TRANSLUCENT + (all and 0 or NO_DRAW), name .. ", " .. why) end
        eq(data["rtx_water/originals.json"] == nil, all, "what the next map would have to put back, " .. why)
    end
    W.Start()
    shown(false, "in RTX")
    for turn = 1, 2 do
        renderer(false) shown(true, "from the switch's word on")
        shaders(true) shown(true, "with the game's own shaders")
        eq(next(W.original), nil, "nothing is on record in Source")
        timers.RTXWater_Maintain() shown(true, "five seconds later")
        for _, on in ipairs({"0", "1"}) do RunConsoleCommand("rtx_water_splashes", on) W.Refresh() shown(true, "with splashes " .. on) end
        toRTX() shown(false, "back in RTX")
        eq(mats["water/pool"].flags, TRANSLUCENT + NO_DRAW, "the map's faces, back in RTX")
    end
    toSource() W.Stop() shown(true, "stopped in Source")
    NativeLoaderRasterActive = true W.Start() shown(true, "started in Source") W.Stop()
elseif scenario == "source_start" then
    -- A map that was chosen to start in Source is drawn by it from its first frame on. RTX Water starts before the switch says so.
    local drawn, asked = true, true
    NativeLoaderRenderer = {status = function(...) eq(select("#", ...), 0, "the switch is only asked") return drawn, asked end}
    local options = 0
    RemixConfig.SetConfigVariable = function() options = options + 1 return true end
    lake()
    W.Start()
    eq(W.running, true, "running") own("before the switch has spoken") eq(categoryCalls, 0, "categories") eq(options, 0, "options")
    timers.RTXWater_Health() timers.RTXWater_Maintain() own("five seconds later")
    toSource() own("when it has") eq(categoryCalls, 0, "categories") eq(options, 0, "options")
    timers.RTXWater_Maintain() eq(W.source, true, "still Source") drawn, asked = false, false
    timers.RTXWater_Maintain() eq(W.source, true, "by the switch's own word, too")
    drawn, asked = false, false toRTX()
    eq(mats["water/pool"].flags, TRANSLUCENT + NO_DRAW, "RTX Water's in RTX") assert(categoryCalls > 0 and options > 0, "with all it needs")
    W.Stop()
    -- asked for, not drawn yet, and taken back a good while later without a word of the switch
    asked = true lake() W.Start() own("asked for") categoryCalls, options = 0, 0
    for _ = 1, 5 do timers.RTXWater_Health() timers.RTXWater_Maintain() picture() end own("half a minute later") eq(categoryCalls + options, 0, "nothing set")
    asked = false picture()
    eq(W.source, false, "RTX draws after all") eq(mats["water/pool"].flags, TRANSLUCENT + NO_DRAW, "and RTX Water its water") eq(next(hooks.PreRender), nil, "nobody asks any more")
    W.Stop()
    -- an ordinary start, and one with a companion that has no switch
    lake() W.Start() eq(mats["water/pool"].flags, TRANSLUCENT + NO_DRAW, "a start in RTX") W.Stop()
    NativeLoaderRenderer = nil lake() W.Start() eq(mats["water/pool"].flags, TRANSLUCENT + NO_DRAW, "without a switch")
elseif scenario == "source_return" then
    -- The switch gives its word a fifth of a second before it asks for tracing (nativeloader_renderer.lua). Till then the picture is Source's, and the lake
    -- in it the map's: it was missing all the while. It goes before anything of the first picture is drawn that can be traced.
    local asked, options, heard = false, 0, {}
    NativeLoaderRenderer = {status = function() return asked, asked end}
    RemixConfig.SetConfigVariable = function() options = options + 1 return true end
    hook.Add("RTXWater_StateChanged", "test", function(now) heard[#heard + 1] = now and "water" or "none" end)
    local function hidden(why) eq(W.source, false, "RTX draws, " .. why) eq(mats["water/pool"].flags, TRANSLUCENT + NO_DRAW, "hidden, " .. why) eq(mats["water/pool"].tex["$basetexture"], D.hidden.texture, "tagged, " .. why) eq(next(hooks.PreRender), nil, "nobody asks any more, " .. why) end
    lake() W.Start() eq(next(hooks.PreRender or {}), nil, "nothing is asked in RTX")
    local function word() asked = true toSource() own("in Source") shaders(false) categoryCalls, options, heard = 0, 0, {} renderer(true) end
    for turn = 1, 2 do
        word()
        eq(W.source, true, "the picture is still Source's") own("at the switch's word") assert(categoryCalls > 0 and options > 0, "what it does not show is ready") eq(#heard, 0, "nobody is told")
        for i = 1, 24 do picture() own("picture " .. i) end
        timers.RTXWater_Maintain() W.Refresh() own("the upkeep and a changed setting leave it, too")
        asked = false own("till the next picture") picture() hidden("with it") eq(table.concat(heard), "water", "now they are told")
    end
    -- back to Source in that moment, and RTX in the end; a stop; a map that goes
    word() renderer(false) tick() shaders(true) asked = false picture() own("it is Source's again") eq(W.source, true, "...") shaders(false) renderer(true) hidden("without a moment between")
    word() W.Stop() own("a stop") eq(next(hooks.PreRender), nil, "a stop") asked = false picture() own("which holds")
    W.Start() hidden("a new start") word() W.Stop(true) eq(next(hooks.PreRender), nil, "the map goes")
    -- RTX Water that starts in that very moment (it was off, or the map had just come)
    lake() W.Start() own("a start in it") asked = false picture() hidden("and the end of it")
elseif scenario == "source_state" then
    -- In Source RTX Water draws no water of its own, and tells the others as if it were off: hook RTXWater_StateChanged says nil, and
    -- RTXWater.IsCalm() is true. Whoever lays something over a wavy surface (caustics, as the remaster of gm_poolrooms) takes it off.
    local heard, caustics = {}, false
    hook.Add("RTXWater_StateChanged", "test", function(now, was)
        heard[#heard + 1] = (now and now.waves or "none") .. " after " .. (was and was.waves or "none")
        caustics = not W.IsCalm()
    end)
    local function said(what, over, why)
        eq(table.concat(heard, ", "), what, why) heard = {}
        eq(caustics, over, "caustics, " .. why) eq(W.IsCalm(), not over, "calm, " .. why)
    end
    lake() W.Start()
    said("calm after none", false, "a start")
    RunConsoleCommand("rtx_water_waves", "ripple") W.Refresh()
    said("ripple after calm", true, "waves are chosen")
    toSource()
    said("none after ripple", false, "in Source") eq(W.GetState().waves, "ripple", "what is set stays known")
    RunConsoleCommand("rtx_water_waves", "swell") W.Refresh()
    said("", false, "other waves are chosen in Source")
    toRTX()
    said("swell after none", true, "back in RTX")
    W.Stop()
    said("none after swell", false, "a stop")
    NativeLoaderRasterActive = true W.Start() W.Stop()
    said("", false, "a start and a stop in Source")
    -- the switch taken back in the very tick
    NativeLoaderRasterActive = false W.Start() heard = {}
    renderer(false) renderer(true) tick()
    said("swell after swell", true, "there and back in one tick")
else
    error("unknown scenario " .. tostring(scenario))
end
print("PASS " .. scenario)
