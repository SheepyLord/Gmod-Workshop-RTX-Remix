-- The gm_poolrooms remaster while the RTX path tracing box goes off and on: Source shows the map as its author made it,
-- and the path tracer finds everything of the remaster's again in the event that brings it back. The shipped scripts run
-- under LuaJIT with GMod stood in.
-- luajit poolrooms_renderer_harness.lua <folder of the scripts as plain Lua> <gm_poolrooms_rtx folder> <scenario> [last]
-- prints PASS <scenario>. `last`: hooks run in the reverse order (GMod promises none).
local scripts, addon, scenario, reversed = arg[1], arg[2], arg[3], arg[4] == "last"
assert(scripts and addon and scenario, "usage: poolrooms_renderer_harness.lua <scripts> <add-on> <scenario> [last]")
local function eq(a, b, why) if a ~= b then error((why or "") .. ": " .. tostring(a) .. " ~= " .. tostring(b), 2) end end

local NO_DRAW, TRANSLUCENT = 4, 2097152
local TILE, VOID = "poolrooms/pooltile_noreflect_stretchy", "poolrooms/nothingness"
local WATER = "maps/gm_poolrooms/poolrooms/poolroomswater_1"

CLIENT, SERVER = true, false
MATERIAL_QUADS, MATERIAL_TRIANGLES = 7, 2
function NativeLoaderRTXStart() return true end
function Color() return {} end
function MsgC() end
function Vector(x, y, z) return { x, y, z } end
function IsValid(e) return e ~= nil and not e.gone end
function string.Explode(sep, text)
    local parts, at = {}, 1
    while true do
        local from, to = text:find(sep, at, true)
        parts[#parts + 1] = text:sub(at, from and from - 1)
        if not from then return parts end
        at = to + 1
    end
end

-- Hooks and timers. No frame of a traced session may cost more than before, so every event with a listener is counted.
local hooks = {}
hook = {
    Add = function(event, id, fn)
        local list = hooks[event] or {}
        hooks[event] = list
        for _, h in ipairs(list) do if h.id == id then h.fn = fn return end end
        list[#list + 1] = { id = id, fn = fn }
    end,
    Remove = function(event, id)
        for i, h in ipairs(hooks[event] or {}) do if h.id == id then table.remove(hooks[event], i) return end end
    end,
    Run = function(event, ...)
        local list = {}
        for i, h in ipairs(hooks[event] or {}) do list[i] = h end
        for i = 1, #list do
            local answer = list[reversed and #list + 1 - i or i].fn(...)
            if answer ~= nil then return answer end
        end
    end,
}
local function listeners(event) return #(hooks[event] or {}) end

local now, timers = 0, {}
timer = {
    Create = function(name, delay, times, fn) timers[name] = { at = now + delay, delay = delay, left = times, fn = fn } end,
    Simple = function(delay, fn) timers[{}] = { at = now + delay, delay = delay, left = 1, fn = fn } end,
    Remove = function(name) timers[name] = nil end,
}
local function pass(seconds)
    local till = now + seconds
    while true do
        local id, due
        for name, t in pairs(timers) do if t.at <= till and (not due or t.at < due.at) then id, due = name, t end end
        if not due then break end
        now = math.max(now, due.at)
        due.at, due.left = due.at + due.delay, due.left - 1
        if due.left == 0 then timers[id] = nil end -- (0 at the start: again and again)
        due.fn()
    end
    now = till
end

-- Materials: what their .vmt says, and what is loaded. A switch loads every one of them anew, and the shaders of either family
-- set flags of their own.
local family, unloading, writes, DX9_OWN = "fixed", false, 0, 65536
local vmt, loaded = {
    [TILE] = { shader = "LightmappedGeneric", flags = 2048, ["$basetexture"] = "poolrooms/pooltile" },
    [VOID] = { shader = "UnlitGeneric", flags = 0, ["$basetexture"] = "poolrooms/nothingness" },
    [WATER] = { shader = "Water", flags = 64, ["$normalmap"] = "gm_construct/water_13_normal",
        ["$basetexture"] = "poolrooms/water" },
    ["models/props/poolrooms/pooltile"] = { shader = "VertexLitGeneric", flags = 0, ["$basetexture"] = "poolrooms/pooltile" },
}, {}
local function flagsOf(name) return vmt[name].flags + (family == "dx9" and DX9_OWN or 0) end
local function load(m)
    m.values = {}
    for k, v in pairs(vmt[m.name]) do m.values[k] = k == "flags" and flagsOf(m.name) or v end
end
local function written(m)
    assert(not unloading, "a material changed while the map is going away: " .. m.name)
    writes = writes + 1
end
function Material(name)
    local m = loaded[name]
    if m then return m end
    m = { name = name }
    loaded[name] = m
    function m:IsError() return vmt[self.name] == nil end
    function m:GetShader() return self.values.shader end
    function m:GetInt(key) assert(key == "$flags") return self.values.flags end
    function m:SetInt(key, value) assert(key == "$flags") written(self) self.values.flags = value end
    function m:GetTexture(key)
        local texture = self.values[key]
        return texture and { IsError = function() return false end, GetName = function() return texture end } or nil
    end
    function m:SetTexture(key, value) written(self) self.values[key] = value end
    if vmt[name] then load(m) end
    return m
end
function CreateMaterial(name, shader, keys)
    vmt[name] = { shader = shader, flags = 0, ["$basetexture"] = keys["$basetexture"] }
    return Material(name)
end
local function reload(to) family = to for name, m in pairs(loaded) do if vmt[name] then load(m) end end end

-- Meshes. One that was drawn a moment ago may still be in the render queue, so a switch may not free it.
local current, building, drawn, alive, made, freed = nil, nil, {}, 0, 0, 0
render = { SetMaterial = function(m) current = m end }
function Mesh(material)
    local m = { material = material, family = family, vertices = 0 }
    alive, made = alive + 1, made + 1
    function m:Draw()
        assert(not self.gone, "a freed mesh drawn")
        eq(current, self.material, "the material a mesh is drawn with")
        eq(self.family, "fixed", "the shaders a drawn mesh was made for")
        drawn[#drawn + 1] = self
    end
    function m:Destroy() assert(not self.gone, "a mesh freed twice") self.gone, alive, freed = true, alive - 1, freed + 1 end
    return m
end
mesh = {
    Begin = function(m, kind, count) building = { mesh = m, want = count * (kind == MATERIAL_QUADS and 4 or 3) } end,
    Position = function(v) assert(#v == 3) end,
    Normal = function() end, TexCoord = function() end, Color = function() end,
    AdvanceVertex = function() building.mesh.vertices = building.mesh.vertices + 1 end,
    End = function() eq(building.mesh.vertices, building.want, "a mesh's vertices") building = nil end,
}

-- Entities: the map's light shafts and a prop that is none.
local entities, SHAFTS = {}, { "models/effects/vol_light.mdl", "models/jimonions/effects/vol_light_smallgrate.mdl" }
ents = { GetAll = function() local list = {} for i, e in ipairs(entities) do list[i] = e end return list end }
local function spawn(model)
    local e = { model = model, hidden = false }
    function e:GetModel() return self.model end
    function e:SetNoDraw(b) self.hidden = b end
    entities[#entities + 1] = e
    return e
end
local function arrive(model) local e = spawn(model) hook.Run("NetworkEntityCreated", e) return e end
local shafts, prop = { spawn(SHAFTS[1]), spawn(SHAFTS[2]:upper()), spawn(SHAFTS[2]) }, spawn("models/props_junk/watermelon01.mdl")

game = { GetMap = function() return "gm_poolrooms" end,
    GetWorld = function() return { GetMaterials = function() return { TILE, VOID, WATER } end } end }
file = { Read = function(path, where)
    eq(where, "GAME", "where a mesh is read from")
    local f = assert(io.open(addon .. "/" .. path, "rb"), path)
    local text = f:read("*a")
    f:close()
    return text
end }
function include(path) dofile(scripts .. "/" .. path:match("[^/]+$")) end

-- RTX Remix: options and lights.
local options, lights, nextLight = { ["rtx.volumetrics.anisotropy"] = "0.55" }, 0, 100
local told = 0 -- options written so far
RemixConfig = {
    GetConfigVariable = function(key) return options[key] or "" end,
    SetConfigVariable = function(key, value) options[key], told = value, told + 1 end,
}
local function light() lights, nextLight = lights + 1, nextLight + 1 return nextLight end
RemixLight = { CreateSphere = light, CreateRect = light, CreateDisk = light, CreateCylinder = light,
    DestroyLight = function() lights = lights - 1 end }

-- RTX Water as far as the caustics follow it. None of its waves are to be seen while Source draws: it says so a tick after the
-- switch, and on the way back in the switch's own event, before or after the remaster has heard of it.
local waves, ownWater = "calm", scenario == "own_water" or scenario == "no_flags"
if not ownWater then
    RTXWater_Data = {}
    RTXWater = { GetState = function() return waves and {} end,
        IsCalm = function() return NativeLoaderRasterActive == true or not waves or waves == "calm" end }
    hook.Add("NativeLoaderRendererChanged", "RTXWater_Renderer", function(traced)
        local function tell() hook.Run("RTXWater_StateChanged") end
        if traced then tell() else timer.Simple(0, tell) end
    end)
end
local function setWaves(w) waves = w hook.Run("RTXWater_StateChanged") end
local HAZE, SCATTER = "rtx.volumetrics.transmittanceMeasurementDistanceMeters", "rtx.volumetrics.anisotropy"
local skySent = {} -- what the companion's sky last gave Remix
NATIVELOADER_SKY = { sentOptions = function() return skySent end }

---------------------------------------------------------------- the switch, as nativeloader_renderer.lua does it

nlengineguard = { SourceShadersV1 = function() end } -- the engine guard can change the shaders of a running game
local function announce(traced) NativeLoaderRasterActive = not traced hook.Run("NativeLoaderRendererChanged", traced) end
local function source()
    announce(false)
    pass(0.05)
    reload("dx9")
    NativeLoaderDX9Active = true
    hook.Run("NativeLoaderShaderChanged", true)
end
local function traced()
    NativeLoaderDX9Active = false
    reload("fixed")
    hook.Run("NativeLoaderShaderChanged", false)
    announce(true)
end

---------------------------------------------------------------- what is on the screen

-- The remaster's draws of one frame, as "<material> <vertices>".
local function frame()
    local seen = {}
    for _, view in ipairs({ { true, false }, { false, true }, { false, false } }) do
        drawn = {}
        hook.Run("PreDrawTranslucentRenderables", view[1], view[2])
        if view[1] or view[2] then eq(#drawn, 0, "draws in the depth or the sky pass") end
        for _, m in ipairs(drawn) do seen[m.material.name] = (seen[m.material.name] or 0) + m.vertices end
    end
    return seen
end
local function count(t) local n = 0 for _ in pairs(t) do n = n + 1 end return n end
local function hidden(e) return e.hidden and "hidden" or "shown" end

-- The map's own look: nothing drawn, hidden, or bound to it by the remaster. `tiles`: but for the curved tiles, for which its
-- mesh still stands in.
local function mapLook(when, tiles)
    local seen = frame()
    eq(count(seen), tiles and 1 or 0, when .. ": draws of the remaster")
    eq(seen["models/props/poolrooms/pooltile"], tiles and 6008 * 3 or nil, when .. ": the curved tiles")
    for name, m in pairs(loaded) do
        if vmt[name] then for k, v in pairs(vmt[name]) do
            if k == "flags" then v = flagsOf(name) + (tiles and name == TILE and NO_DRAW or 0) end
            eq(m.values[k], v, when .. ": " .. name .. " " .. k)
        end end
    end
    for i, e in ipairs(entities) do eq(hidden(e), "shown", when .. ": prop " .. i) end
end
-- Source's picture with the fixed-function shaders. They ignore the curved tiles' $seamless_scale and would draw most of them
-- four or seventeen times too large.
local function fixedLook(when) mapLook(when, true) end
-- The remaster's look, whole: the panels, the curved tiles in place of the map's, the caustics with waves.
local function remasterLook(when, wavy)
    local seen = frame()
    eq(seen.PoolRTX_Panel, 28 * 4, when .. ": the ceiling panels")
    eq(seen["models/props/poolrooms/pooltile"], 6008 * 3, when .. ": the curved tiles")
    local caustics = 0
    for name, n in pairs(seen) do if name:find("^PoolRTX_Caustic_") then caustics = caustics + n end end
    eq(caustics, wavy and 11093 * 3 or 0, when .. ": the caustics")
    eq(count(seen), wavy and 10 or 2, when .. ": materials drawn")
    eq(Material(TILE):GetInt("$flags"), 2048 + NO_DRAW, when .. ": the map's curved tiles")
    eq(Material(VOID).values["$basetexture"], "poolrooms_rtx/void_tag", when .. ": the openings' tag")
    for i, e in ipairs(entities) do
        eq(hidden(e), e.model:lower():find("vol_light", 1, true) and "hidden" or "shown", when .. ": prop " .. i)
    end
end
local function settings(when)
    for key, value in pairs(PoolRTX_Config.remix) do eq(options[key], value, when .. ": " .. key) end
end

-- The map starts; the remaster three seconds after it.
local function start(before)
    include("autorun/poolrooms_rtx.lua")
    hook.Run("InitPostEntity")
    if before then before() end
    pass(3)
    eq(lights, #PoolRTX_Lights.lights, "lights")
end

local S = {}

-- Nobody touches the box: as before the switch existed, and no event of every frame is listened to but the draws.
function S.traced()
    start()
    remasterLook("traced")
    settings("traced")
    for event in pairs(hooks) do
        assert(({ InitPostEntity = 1, RTXWater_MapProfile = 1, PopulateMenuBar = 1, NativeLoaderRendererChanged = 1,
            RTXWater_StateChanged = 1, RTXWater_PoolRulesChanged = 1, NetworkEntityCreated = 1, ShutDown = 1, PreDrawTranslucentRenderables = 1 })[event],
            "a listener for " .. event)
    end
    eq(listeners("PreDrawTranslucentRenderables"), 2, "draw hooks in calm water")
    local before = writes
    pass(60)
    eq(writes, before, "materials written by the maintenance while nothing is wrong")
    loaded[TILE].values.flags = 2048
    pass(5)
    remasterLook("after the maintenance")
    setWaves("swell")
    remasterLook("with waves", true)
    setWaves("calm")
    remasterLook("calm again")
    hook.Run("NativeLoaderRendererChanged", true) -- a second listener's repetition changes nothing
    remasterLook("told again")
end

-- Off and on, twice, with waves: Source has the map's look, the curved tiles as soon as its own shaders are in, and the
-- way back the remaster's at once.
function S.visit()
    start()
    setWaves("ripple")
    local meshes = made
    for i = 1, 2 do
        NativeLoaderRasterActive = true
        hook.Run("NativeLoaderRendererChanged", false)
        fixedLook("Source announced " .. i)
        pass(0.05)
        fixedLook("the picture that stands while Source's shaders are loaded " .. i)
        reload("dx9")
        mapLook("the first picture of Source's shaders " .. i)
        hook.Run("NativeLoaderShaderChanged", true)
        mapLook("Source " .. i)
        local before = writes
        pass(120) -- the maintenance and the last settings timer
        mapLook("Source for two minutes " .. i)
        eq(writes, before, "materials written while Source is shown")
        eq(listeners("PreDrawTranslucentRenderables"), 0, "draw hooks in Source")
        eq(lights, #PoolRTX_Lights.lights, "lights while Source is shown")
        traced()
        remasterLook("back " .. i, true)
        settings("back " .. i)
        pass(30)
        remasterLook("back for half a minute " .. i, true)
    end
    eq(made, meshes, "meshes made for a switch")
    eq(freed, 0, "meshes freed by a switch")
end

-- The map starts in Source (the main menu's choice, or a level change in Source): nothing of the remaster's until the
-- path tracer comes, and then all of it, with meshes made for the fixed shaders.
function S.source_start()
    start(function() NativeLoaderRasterActive = true pass(2.8) hook.Run("NativeLoaderRendererChanged", false) reload("dx9") end)
    mapLook("started in Source")
    eq(made, 0, "meshes made in Source")
    eq(options[HAZE], "10", "the settings are Remix's and wait there")
    pass(200)
    setWaves("ripple")
    mapLook("still in Source")
    traced()
    remasterLook("the first traced view", true)
    settings("the first traced view")
end

-- A guard that cannot change the shaders (a DirectX level below 90, or the game was updated): Source keeps the fixed-function
-- ones, and the curved tiles their stand-in, for the whole visit and on a map that starts there.
function S.fixed_only()
    nlengineguard = {}
    start()
    local meshes = made
    for i = 1, 2 do
        announce(false)
        fixedLook("Source " .. i)
        pass(120)
        fixedLook("Source for two minutes " .. i)
        announce(true)
        remasterLook("back " .. i)
    end
    eq(made, meshes, "meshes made for a switch")
    PoolRTX.Shutdown()
    mapLook("without the remaster")
    NativeLoaderRasterActive = true
    include("poolrooms_rtx/cl_main.lua")
    pass(3)
    fixedLook("started in Source")
    announce(false) -- the controller's word can come after the remaster's start
    fixedLook("announced later")
    announce(true)
    remasterLook("the first traced view")
    announce(false)
    unloading = true
    hook.Run("ShutDown")
    eq(alive, 0, "meshes after leaving in Source")
end

-- A material that nothing has drawn since all of them were loaded can have no flags yet (RTX Water has met one).
function S.no_flags()
    start()
    announce(false)
    reload("dx9")
    loaded[TILE].values.flags = nil
    eq(count(frame()), 0, "draws of the remaster in Source")
    reload("fixed")
    loaded[TILE].values.flags, loaded[WATER].values.flags = nil, nil
    announce(true)
    eq(count(frame()), 2, "materials drawn on the way back")
    eq(Material(TILE):GetInt("$flags"), NO_DRAW, "the map's curved tiles")
    eq(Material(WATER):GetInt("$flags"), TRANSLUCENT, "the map's water")
end

-- The box goes off before the remaster has started, and on again before or after it.
function S.early()
    start(function() pass(1) source() pass(1) traced() end)
    remasterLook("switched twice before the start")
    PoolRTX.Shutdown()
    eq(alive, 0, "meshes after a shutdown")
    pass(1)
    include("poolrooms_rtx/cl_main.lua")
    pass(1)
    announce(false) -- while the remaster waits for its start
    pass(2)
    mapLook("Source during the wait")
    announce(true) -- and the player changes their mind before any material was loaded
    remasterLook("a reversal without a material reload")
    announce(false)
    fixedLook("Source, once started")
    announce(true)
    remasterLook("a second reversal")
    source()
    mapLook("Source's shaders after it")
end

-- Light shafts that come while the renderer changes. The game tells about a new entity a tick before it is looked at.
function S.arrivals()
    start()
    shafts[4] = arrive(SHAFTS[1])
    source()
    mapLook("a shaft came just before Source")
    shafts[5] = arrive(SHAFTS[2])
    pass(1)
    mapLook("a shaft came in Source")
    entities[2].gone = true
    table.remove(entities, 2)
    traced()
    remasterLook("the shafts of both")
    shafts[6] = arrive(SHAFTS[2])
    pass(0.1)
    remasterLook("a shaft came later")
end

-- Waves switched on and off while Source is shown, and RTX Water that stops there and is back after the path tracer.
function S.waves()
    start()
    source()
    setWaves("swell")
    pass(1)
    mapLook("waves turned on in Source")
    traced()
    remasterLook("waves turned on in Source, back", true)
    source()
    setWaves("calm")
    mapLook("waves turned off in Source")
    traced()
    remasterLook("waves turned off in Source, back")
    setWaves("swell")
    source()
    setWaves(nil)
    mapLook("RTX Water stopped in Source")
    traced()
    remasterLook("before RTX Water is back")
    setWaves("swell")
    remasterLook("RTX Water is back", true)
end

-- A visit leaves Remix's options alone. The remaster's go out in the map's first minute; what the player has chosen since then
-- (a weather, a fog, the light updater) is still there afterwards.
function S.settings()
    start()
    pass(70)
    settings("after the first minute")
    for _, haze in ipairs({ "10", "9.85835" }) do
        options[HAZE] = haze
        local before = told
        source()
        pass(70)
        traced()
        pass(30)
        eq(options[HAZE], haze, "the haze after a visit")
        eq(told, before, "options written for a visit")
    end
    PoolRTX.Shutdown()
    pass(1)
    eq(options[SCATTER], "0.55", "the player's own value after the remaster has gone")
end

-- "Remix fog near you": the companion's Enhanced sky has Remix draw its mist, whose colour is measured over kilometres. Over
-- the map's ten metres it would be thick fog, so the haze stays the sky's. With another mist it is the map's.
function S.near_fog()
    options[HAZE], options[SCATTER], skySent["rtx.atmosphere.numos.volumetrics"] = "10498.7", "0.3", "1"
    start()
    pass(45)
    eq(options[HAZE], "10498.7", "the sky's fog distance")
    eq(options[SCATTER], "0.3", "the sky's fog direction")
    eq(options["rtx.ignoreGamePointLights"], "True", "the map's own lights stay off")
    skySent["rtx.atmosphere.numos.volumetrics"] = "0"
    pass(20)
    settings("the next push, with the Enhanced mist")
end

-- Leaving the map writes no material, in either renderer, and nothing of the remaster's comes back afterwards.
function S.leaving()
    start()
    source()
    unloading = true
    hook.Run("ShutDown")
    eq(alive, 0, "meshes after leaving in Source")
    eq(lights, 0, "lights after leaving in Source")
    announce(true)
    pass(30)
    eq(count(frame()), 0, "draws after leaving")
end
function S.leaving_traced()
    start()
    local late = arrive(SHAFTS[1])
    unloading = true
    hook.Run("ShutDown")
    pass(30)
    eq(alive, 0, "meshes after leaving")
    eq(hidden(late), "shown", "a prop that came in the last tick")
    eq(listeners("PreDrawTranslucentRenderables"), 0, "draw hooks after leaving")
end

-- "Reload Poolrooms RTX" in the menu bar while Source is shown.
function S.menu_reload()
    start()
    source()
    local bar, option = {}, {}
    function bar:AddOrGetMenu() return { AddOption = function() return option end } end
    hook.Run("PopulateMenuBar", bar)
    option.DoClick()
    mapLook("reloading in Source")
    pass(4)
    mapLook("reloaded in Source")
    eq(lights, #PoolRTX_Lights.lights, "lights after the reload")
    traced()
    remasterLook("back after the reload")
end

-- Without RTX Water the remaster makes the map's water see-through itself, with a tag texture.
function S.own_water()
    local function tagged(when)
        local v = Material(WATER).values
        eq(v["$normalmap"], "poolrooms_rtx/water_tag", when .. ": the water's normal map")
        eq(v["$basetexture"], "poolrooms_rtx/water_tag", when .. ": the water's base texture")
        eq(v.flags, 64 + TRANSLUCENT, when .. ": the water's flags")
    end
    start()
    tagged("traced")
    for i = 1, 2 do
        source()
        pass(12)
        mapLook("Source " .. i)
        traced()
        tagged("back " .. i)
        remasterLook("back " .. i)
    end
end

-- A guest of a host with this add-on. The host's copy runs as any server's Lua does. This computer's own runs after it: its
-- hooks are in a table of its own behind one hook of the game's for each event, its hook.Remove reaches the game's table only
-- for what is not in that one, and both copies share PoolRTX (loader/client/bootstrap.lua).
local function ownCopy()
    local private, scoped = {}, setmetatable({}, { __index = hook })
    function scoped.Add(event, id, fn)
        if not private[event] then
            private[event] = {}
            hook.Add(event, "NLPrivateCarrier_" .. event, function(...)
                for _, f in pairs(private[event]) do
                    local answer = f(...)
                    if answer ~= nil then return answer end
                end
            end)
        end
        private[event][id] = fn
    end
    function scoped.Remove(event, id)
        if private[event] and private[event][id] ~= nil then private[event][id] = nil else hook.Remove(event, id) end
    end
    local globals = setmetatable({ hook = scoped, NATIVELOADER_VERIFIED_MULTIPLAYER = true }, { __index = _G })
    function globals.include(path)
        local env = setmetatable({}, { __index = globals, __newindex = globals })
        setfenv(assert(loadfile(scripts .. "/" .. path:match("[^/]+$"))), env)()
    end
    globals.include("autorun/poolrooms_rtx.lua")
    private.InitPostEntity.PoolRTX_Boot() -- the event was over before this copy came: the loader repeats it
end
local function guest(after)
    include("autorun/poolrooms_rtx.lua")
    hook.Run("InitPostEntity")
    pass(after)
    if after > 3 then setWaves("ripple") end
    ownCopy()
    pass(4)
    setWaves("ripple")
    remasterLook("a guest's picture", true)
    eq(lights, #PoolRTX_Lights.lights, "a guest's lights")
    for i = 1, 2 do
        source()
        mapLook("a guest's Source " .. i)
        traced()
        remasterLook("a guest is back " .. i, true)
    end
    unloading = true
    hook.Run("ShutDown")
    eq(alive, 0, "meshes after leaving")
    eq(count(frame()), 0, "draws after leaving")
end
function S.guest() guest(0.2) end       -- the usual order: the own copy comes before the host's has started
function S.guest_late() guest(4) end    -- and after it

-- Run the real body resolver with two adjacent pools and one stacked above the first.
-- The four caustic cells are under the first pool, its neighbour, the higher pool, and no known face.
function S.per_body()
    local W = RTXWater
    W.running, W.source, W.cv = true, false, {}
    local protected, changes, reads = true, 0, 0
    W.cv.poolsCalm = {GetBool = function() return protected end}
    W.SetOption = function(name) eq(name, "rtx.gmod.water.kinds") return true end
    dofile(addon .. "/../rtx_water/lua/rtx_water/cl_surface.lua")
    dofile(addon .. "/../rtx_water/lua/rtx_water/cl_kinds.lua")
    local S, K = W.Surface, W.Kinds
    local function face(x0, x1) return {x0, 0, x1, 0, x1, 40, x0, 40} end
    local a, b, c, d = face(0, 40), face(48, 96), face(0, 40), face(150, 190)
    local function plane(z, polys) return {z = z, grid = {[S.tileKey(0, 0)] = polys}} end
    S.planes = {plane(0, {a, b, d}), plane(48, {c})}
    local function basin(z, p)
        return {kind = "pool", roof = true, x = (p[1] + p[3]) * 0.5, y = 20, z = z, polys = {p}, bounds = {p[1], 0, p[3], 40}}
    end
    local first, second, high, remote = basin(0, a), basin(0, b), basin(48, c), basin(0, d)
    second.named = "pool"
    second.kind = "lake"
    hook.Add("RTXWater_PoolRulesChanged", "Count", function(bodies)
        eq(bodies, K.bodies, "current discovery only")
        changes = changes + 1
    end)
    local read = file.Read
    local function patch(cls, x, z)
        return string.format("%d ; %d 10 %d 0 0 ; %d 11 %d 0 1 ; %d 10 %d 1 0", cls, x, z, x, z, x + 1, z)
    end
    file.Read = function(path, where)
        if path == "data_static/poolrooms_rtx/caustic_mesh.txt" then
            reads = reads + 1
            return table.concat({patch(1, 10, -24), patch(2, 60, -24), patch(3, 10, 20), patch(4, 130, -24)}, "\n")
        end
        return read(path, where)
    end
    file.CreateDir, file.Write, file.Delete = function() end, function() end, function() end
    util = {TableToJSON = function() return "[]" end}
    local function expect(cells, why)
        local seen = frame()
        for i = 1, 4 do
            eq(seen["PoolRTX_Caustic_" .. i] or 0, cells:find(tostring(i), 1, true) and 3 or 0, why .. " cell " .. i)
        end
        eq(listeners("PreDrawTranslucentRenderables"), cells == "" and 2 or 3, why .. " draw hooks")
    end
    setWaves("swell")
    start()
    expect("", "still classifying")
    K.bodies = {first, second, high, remote}
    K.Tell()
    expect("", "all pools protected")
    eq(reads, 0, "no mesh parse for calm water")
    eq(changes, 1)
    K.Tell()
    K.Choose(first, "pool")
    eq(changes, 1, "unchanged effective rule")
    K.Choose(second, "sea")
    expect("2", "player overrides map")
    eq(changes, 2)
    local madeBefore = made
    K.Choose(second, "river")
    K.Tell()
    setWaves("ripple")
    eq(changes, 2, "still permits waves")
    eq(made, madeBefore, "no duplicate build")
    K.Choose(first, "lake")
    expect("12", "lower floor follows the nearest surface above it")
    K.Choose(second, "")
    K.Choose(high, "sea")
    expect("13", "map choice restored and high pool changed separately")
    K.Choose(first, "")
    expect("3", "only the higher pool is still moving")
    protected = false
    K.Tell()
    expect("1234", "unrestricted global waves keep the authored overlay")
    setWaves("calm")
    expect("", "global calm")
    setWaves("swell")
    expect("1234", "global waves restored")
    source()
    W.source, protected = true, true
    K.Tell()
    local before = changes
    K.Choose(high, "pool")
    eq(changes, before, "wait for the renderer")
    mapLook("no caustics through Source")
    W.source = false
    traced()
    K.Tell()
    expect("", "first return respects the new override")
    eq(changes, before + 1, "one notification on return")
    K.Choose(remote, "lake")
    expect("", "no draw when the moving pool has no authored cells")
    local beforeRefresh = reads
    setWaves("ripple")
    eq(reads, beforeRefresh, "empty selection also cached")
    setWaves(nil)
    expect("", "water off")
    PoolRTX.Shutdown()
    eq(alive, 0, "all meshes released")
end

assert(S[scenario], "no scenario " .. scenario)()
eq(hidden(prop), "shown", "a prop that is no light shaft")
print("PASS " .. scenario)
