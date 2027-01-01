-- Runs the add-on's liquid blood (fluid/addon/lua/nlfluid/blood.lua) beside the companion's real blood files, with small doubles of GMod's functions and a
-- stand-in for the client module that writes down what it is told. See fluid_blood_harness.lua.md.
local root, scenario = arg[1], arg[2]
local clock, real, calls = 100, 0, { decals = {}, effects = {}, traces = {} }
CLIENT, SERVER = true, false
function CurTime() return clock end
function SysTime() return real end
math.Clamp = function(v, a, b) return math.max(a, math.min(v, b)) end
math.Rand = function(a, b) return (a + b) / 2 end
function math.AngleDifference(a, b) return (a - b + 180) % 360 - 180 end
local V = {} V.__index = V
function Vector(x, y, z) return setmetatable({ x = x or 0, y = y or 0, z = z or 0 }, V) end
function V.__add(a, b) return Vector(a.x + b.x, a.y + b.y, a.z + b.z) end
function V.__sub(a, b) return Vector(a.x - b.x, a.y - b.y, a.z - b.z) end
function V.__mul(a, b) return Vector(a.x * b, a.y * b, a.z * b) end
function V:SetUnpacked(x, y, z) self.x, self.y, self.z = x, y, z end
function V:Dot(b) return self.x * b.x + self.y * b.y + self.z * b.z end
function V:LengthSqr() return self:Dot(self) end
function V:Length() return math.sqrt(self:Dot(self)) end
function V:DistToSqr(b) return (self - b):LengthSqr() end
function V:Distance(b) return (self - b):Length() end
function V:GetNormalized() local n = self:Length() return n > 0 and self * (1 / n) or Vector() end
function V:Cross(b) return Vector(self.y * b.z - self.z * b.y, self.z * b.x - self.x * b.z, self.x * b.y - self.y * b.x) end
function VectorRand() return Vector(0, .2, .1) end
local eye = Vector(-100, 0, 50)
function EyePos() return eye end
function ScrH() return 2160 end
function LocalPlayer() return { GetFOV = function() return 90 end } end
function Color(r, g, b, a) return { r = r, g = g, b = b, a = a or 255 } end
function IsColor(c) return type(c) == "table" and c.r ~= nil end
function HSVToColor(h, s, v) return Color(h % 255, s * 255, v * 255) end
color_white = Color(255, 255, 255)
function IsValid(v) return v ~= nil and v ~= false and not v.gone end
local cvs, changed, hooks, commands, timers = {}, {}, {}, {}, {}
function CreateClientConVar(name, default)
    if cvs[name] then return cvs[name] end
    local cv = { value = tostring(default) }
    function cv:GetString() return self.value end
    function cv:GetFloat() return tonumber(self.value) or 0 end
    function cv:GetInt() return math.floor(self:GetFloat()) end
    function cv:GetBool() return self:GetFloat() ~= 0 end
    function cv:GetName() return name end
    function cv:GetDefault() return tostring(default) end
    cvs[name] = cv
    return cv
end
cvars = { AddChangeCallback = function(name, fn, id) changed[name] = changed[name] or {} changed[name][id] = fn end }
function RunConsoleCommand(name, value)
    if not cvs[name] then return end
    local old = cvs[name].value
    cvs[name].value = tostring(value)
    for _, fn in pairs(changed[name] or {}) do fn(name, old, tostring(value)) end
end
hook = {
    Add = function(event, id, fn) hooks[event] = hooks[event] or {} hooks[event][id] = fn end,
    Remove = function(event, id) if hooks[event] then hooks[event][id] = nil end end,
    Run = function(event, ...) for _, fn in pairs(hooks[event] or {}) do local r = fn(...) if r ~= nil then return r end end end,
}
timer = {
    Simple = function() end,
    Create = function(id, after, times, fn) timers[id] = { after = after, times = times, fn = fn } end,
    Remove = function(id) timers[id] = nil end,
}
concommand = { Add = function(name, fn) commands[name] = fn end }
local mats = {}
function Material(name)
    if mats[name] then return mats[name] end
    local mat = { name = name }
    function mat:GetName() return self.name end
    function mat:IsError() return false end
    function mat:GetShader() return self.name:find("_model", 1, true) and "VertexLitGeneric" or "LightmappedGeneric" end
    function mat:GetTexture(key) return { GetName = function() return self[key] or name end } end
    function mat:GetVector(key) return self[key] or Vector(1, 1, 1) end
    function mat:SetTexture(key, value) self[key] = value end
    function mat:SetVector(key, value) self[key] = value end
    mats[name] = mat
    return mat
end
function CreateMaterial(name) return Material(name) end
function FindMetaTable() end
bit = require("bit")
MASK_SOLID, CONTENTS_MONSTER, CONTENTS_WATER, CONTENTS_SLIME = 33570827, 33554432, 32, 16
game = { GetWorld = function() return "the map" end }
file = { Exists = function() return false end }
local registered, all_effects = nil, {}
effects = { Register = function(t, name) all_effects[name] = t if name == "BloodImpact" then registered = t end end, Create = function() end }
local sprites = {}
function ParticleEmitter()
    return {
        Add = function(_, mat, pos)
            local p = setmetatable({ material = mat, at = pos }, { __index = function(_, key)
                if key:sub(1, 1) ~= "_" then return function(s, ...) rawset(s, "_" .. key, { ... }) end end
            end })
            sprites[#sprites + 1] = p
            return p
        end,
        Finish = function() end,
    }
end
-- The map: a function that a scenario may change. By default a floor at 0.
local floor = Vector(0, 0, 1)
local function ground(t)
    local a, b = t.start, t.endpos
    if a.z <= 0 then return { StartSolid = true, Hit = true, HitWorld = true, Fraction = 0, HitPos = a * 1, HitNormal = Vector() } end
    if b.z > 0 then return { Hit = false, Fraction = 1, HitPos = b * 1, HitNormal = Vector() } end
    local share = a.z / (a.z - b.z)
    return { Hit = true, HitWorld = true, Fraction = share, HitPos = a + (b - a) * share, HitNormal = floor * 1, HitTexture = "concrete" }
end
local map, wet = ground, 0
util = {
    DecalEx = function(mat, ent, at, normal, colour, w, h) calls.decals[#calls.decals + 1] = { mat = mat:GetName(), ent = ent, at = at, normal = normal, w = w, h = h } end,
    Effect = function(...) calls.effects[#calls.effects + 1] = { ... } end,
    PointContents = function() return wet end,
    GetSurfaceData = function() return { material = 70 } end,
    TraceLine = function(t)
        calls.traces[#calls.traces + 1] = { mask = t.mask, filter = t.filter, from = t.start * 1, to = t.endpos * 1, output = t.output }
        local r = map(t)
        if not t.output then return r end
        for k in pairs(t.output) do t.output[k] = nil end
        for k, v in pairs(r) do t.output[k] = v end
        return t.output
    end,
}
function EffectData()
    local d = {}
    for _, key in ipairs({ "Origin", "Normal", "Color", "Scale" }) do
        d["Set" .. key] = function(self, v) self[key] = v end
        d["Get" .. key] = function(self) return self[key] end
    end
    return d
end
include = function(path)
    if path:find("^nlblood/") then return dofile(root .. "/packages/blood-overhaul-rtx/nlblood/lua/" .. path) end
    return dofile(root .. "/companion/nativeloader/lua/" .. path)
end
BloodOverhaul = { Packaged = true, Shapes = include("nlblood/shapes.lua") }
include("nlblood/schemes.lua") include("nativeloader/blood_core.lua") include("nativeloader/blood_impacts.lua")
local BO = BloodOverhaul
-- The stand-in for the client module. native.busy, native.landings, native.asks and native.rests are what its next pictures answer.
local native = { told = {}, landings = {}, asks = {}, rests = 1e9, busy = true, opens = true }
local function tell(name, answer)
    return function(...)
        native.told[#native.told + 1] = { name, ... }
        if answer then return answer(...) end
        return true
    end
end
local module = {
    BloodOpen = tell("open", function() if native.opens then return true end return false, "the renderer is an older one" end),
    BloodColour = tell("colour"), BloodAnswer = tell("answer"), BloodLanded = tell("landed"), BloodMissed = tell("missed"), BloodLetGo = tell("let_go"),
    BloodClear = tell("clear"), BloodStream = tell("stream"), BloodEnd = tell("end"),
    BloodHit = tell("hit", function(_, _, _, _, _, _, _, drops) return native.full and 0 or native.limit or drops end),
    BloodStep = function()
        if native.mask then return native.busy, #native.landings, #native.asks, native.rests, native.mask end
        return native.busy, #native.landings, #native.asks, native.rests -- installed module before live-slot reporting
    end, BloodGo = tell("go"),
    BloodAsk = function(i) return unpack(native.asks[i]) end,
    BloodLanding = function(i) return unpack(native.landings[i]) end,
    BloodStats = function() return { hits = 1, drops = 2, pools = 3, triangles = 4, lying = 5, ms = .1 } end,
}
local function told(name)
    local out = {}
    for _, t in ipairs(native.told) do if t[1] == name then out[#out + 1] = t end end
    return out
end
local function near(a, b, off) return math.abs(a - b) < (off or 1e-4) end
local code, amount, place, way = 0, 35, Vector(0, 0, 50), Vector(1, 0, 0)
local data = { GetColor = function() return code end, GetOrigin = function() return place end, GetNormal = function() return way end, GetScale = function() return amount end }
local function hit() registered:Init(data) end
local function picture(seconds)
    clock = clock + (seconds or 1 / 60)
    hook.Run("Think")
end
local function flows() return hooks.Think ~= nil and hooks.Think["RTXFluid.Blood"] ~= nil end
local function fluid() dofile(root .. "/fluid/addon/lua/nlfluid/blood.lua") end
-- A landing: kind, colour, radius, place, normal, velocity, thing.
local function drop(radius, x, y, z, vx, vy, vz, nx, ny, nz) return { 1, 0, radius, x, y, z, nx or 0, ny or 0, nz or 1, vx, vy, vz, 0, .05 } end

hit()
local without = #sprites -- what is drawn without the part
assert(without > 15 and BO.ImpactStats.impacts == 1)
clock, sprites = clock + 5, {}

if scenario == "fallback" then
    fluid()
    assert(not hooks.Think or not next(hooks.Think), "nothing hangs on each picture")
    hit() -- the module is not there
    assert(#sprites == without and RTXFluidBlood.reason == "the fluid module is not there")
    native.opens = false
    RTXFluid = { Open = function() RTXFluidNative = module end } -- (nothing else of the add-on wanted the module yet)
    hit() assert(#told("open") == 0 and not RTXFluidNative, "asked again only after some seconds")
    real = 20 clock = clock + 5 sprites = {}
    hit() assert(#told("open") == 1 and #sprites == without and RTXFluidBlood.reason == "the renderer is an older one")
    hit() assert(#told("open") == 1)
    real, native.opens = 40, true
    for _, case in ipairs({ { "rtx_fluid_blood", function() RunConsoleCommand("rtx_fluid_blood", "0") end, function() RunConsoleCommand("rtx_fluid_blood", "1") end },
        { "Source draws", function() NativeLoaderRasterActive = true end, function() NativeLoaderRasterActive = false end },
        { "Source still draws", function() NativeLoaderDX9Active = true end, function() NativeLoaderDX9Active = false end },
        { "under water", function() wet = 32 end, function() wet = 0 end },
        { "far away", function() eye = Vector(-1600, 0, 50) end, function() eye = Vector(-100, 0, 50) end },
        { "no room", function() native.full = true end, function() native.full = false end } }) do
        case[2]() clock, sprites, calls.effects = clock + 5, {}, {}
        hit()
        if case[1]:find("Source") then
            assert(#sprites == 0 and #calls.effects == 1 and calls.effects[1][1] == "BloodImpact" and calls.effects[1][2] == data
                and calls.effects[1][3] == false and not flows() and BO.ImpactStats.provider == "source", case[1])
        else
            assert(#sprites >= 1 and (#sprites == without or case[1] == "far away") and not flows() and #calls.effects == 0, case[1])
            assert(sprites[1]._SetCollideCallback, case[1] .. ": the drops of before")
        end
        case[3]()
    end
    clock, sprites = clock + 5, {}
    hit() assert(flows() and #sprites < without)
elseif scenario == "handover" then
    fluid() RTXFluidNative = module
    local count, gain = BO.ImpactPlan(amount, 100, 1)
    hit()
    local h = told("hit")
    assert(#h == 1)
    h = h[1]
    assert(h[2] == 0 and h[4] == 50 and h[5] == 1 and h[6] == 0 and near(h[8], gain))
    local mist = math.floor(count / 5)
    assert(h[9] == (count - mist) * 7, "seven of its drops for each of the sprites', but for the mist")
    assert(h[10] == 0 and h[11] >= 1 and h[11] == math.floor(h[11]))
    assert(#sprites == mist)
    for _, p in ipairs(sprites) do assert(not p._SetCollideCallback and p._SetDieTime[1] < .25, "the mist alone") end
    assert(BO.ImpactStats.liquid == 1 and #BO.ImpactBudgets.particles.live == count, "it takes as much of the budget as the sprites did")
    -- The same limits: events a second, drops a second and at once.
    for _ = 1, 200 do hit() end
    assert(#told("hit") <= 80 and BO.ImpactStats.culled > 0 and BO.ImpactStats.denied > 0)
    assert(#BO.ImpactBudgets.particles.recent <= 640 and #BO.ImpactBudgets.particles.live <= 512)
    -- Whoever knows the water there answers first.
    clock = clock + 5
    local before = #told("hit")
    hook.Add("NativeLoaderBloodImpact", "test", function() return true end)
    hit() assert(#told("hit") == before)
elseif scenario == "rest" then
    fluid() RTXFluidNative = module
    assert(not flows())
    hit() assert(flows())
    native.busy = false -- (the picture before was none: the first one begins all the same)
    picture()
    native.busy = true
    picture()
    local steps = told("go")
    local s = steps[#steps]
    assert(#steps == 2 and near(s[2], 1 / 60) and s[3] == -100 and s[5] == 50 and near(s[6], 1080 / .75) and s[7] == 40, "time, eye, pixels of a unit, questions")
    picture(0) assert(#told("go") == 2, "the game stands still")
    native.busy, native.rests = false, 12
    picture()
    assert(not flows() and near(timers["RTXFluid.Blood"].after, 12.05) and #told("go") == 2)
    clock = clock + 12.1 timers["RTXFluid.Blood"].fn() -- what lies begins to dry
    assert(flows() and not timers["RTXFluid.Blood"])
    native.rests = 1e9
    picture()
    steps = told("go")
    assert(#steps == 3 and near(steps[#steps][2], 12.1 + 2 / 60), "all the time that passed is told")
    picture() assert(not flows() and not timers["RTXFluid.Blood"], "nothing lies there any more")
    -- After a long rest the first picture of a hit tells of all of it.
    clock = clock + 30
    hit() picture()
    steps = told("go")
    assert(near(steps[#steps][2], 30 + 2 / 60) and flows())
elseif scenario == "questions" then
    fluid() RTXFluidNative = module
    hit()
    for i = 1, 60 do native.asks[i] = { i, 0, 50, i, 0, i % 2 == 0 and -10 or 20 } end
    for i = 1, 5 do native.landings[i] = drop(.02, i, 0, 0, 0, 0, -300) end
    calls.traces, native.told = {}, {}
    picture()
    assert(#calls.traces == 40, "landings and questions together: " .. #calls.traces)
    local answers = told("answer")
    assert(#answers == 35)
    assert(answers[1][2] == 1 and answers[1][3] == 1 and #answers[1] == 3, "all of the way is free")
    assert(answers[2][2] == 2 and near(answers[2][3], 50 / 60) and answers[2][6] == 1, "its share and what stands there")
    for _, t in ipairs(calls.traces) do
        assert(bit.band(t.mask, CONTENTS_MONSTER) == 0 and bit.band(t.mask, 1) == 1 and bit.band(t.mask, CONTENTS_WATER) ~= 0 and not t.filter and t.output)
    end
    native.asks, native.landings, native.told = { { 0, 0, -5, 0, 0, -9 } }, {}, {}
    picture() assert(told("answer")[1][3] == -1, "it began in something solid")
    -- No longer than its time.
    for i = 1, 40 do native.asks[i] = { i, 0, 50, i, 0, 20 } end
    native.told = {}
    map = function(t) real = real + .0001 return ground(t) end
    picture() assert(#told("answer") < 10 and #told("answer") >= 3, #told("answer"))
elseif scenario == "marks" then
    fluid() RTXFluidNative = module
    math.random = function(a, b) return b and a or a and 1 or 0 end
    hit()
    local function land(l, count)
        calls.decals, native.told, native.landings = {}, {}, { l }
        picture()
        native.landings = {}
        for _ = 1, 80 do hook.Run("PostRender") end -- (patterns are loaded one after the other, one material a picture)
        assert(#calls.decals == count, "marks: " .. #calls.decals)
        return calls.decals[1]
    end
    -- Straight down: a round one, as the engine turns it, some three times as wide as the drop.
    local d = land(drop(.2, 5, 6, .1, 0, 0, -300), 1)
    assert(d.ent == "the map" and d.normal.z == 1 and d.w == d.h and d.at.x == 5 and d.at.z == 0)
    assert(d.mat == "decals/bloodoverhaul/red/bo_blood8")
    local l = told("landed")[1]
    assert(l[2] == 1 and l[3] == 5 and l[5] == 0 and l[8] == 1 and l[9] == 0 and l[10] == true)
    -- In flat along x: a long one whose body lies that way: the pattern's own body goes down to the right, so its width is turned by half a right angle.
    d = land(drop(.2, 0, 0, .05, 300, 0, -100), 1)
    assert(d.mat == "decals/bloodoverhaul/red/long_swipe" and near(d.normal.x, math.sqrt(.5)) and near(d.normal.y, math.sqrt(.5)) and near(d.normal.z, 0) and near(d.w, d.h))
    assert(d.at.x > .3, "its thick end is where the drop came down")
    d = land(drop(.2, 0, 0, .05, 200, 0, -100), 1)
    assert(d.mat == "decals/bloodoverhaul/red/directional_spray" and near(d.normal.x, math.sqrt(.5)) and near(d.normal.y, -math.sqrt(.5)))
    -- A little aslant: the round one drawn out.
    d = land(drop(.2, 0, 0, .05, 0, 100, -100), 1)
    assert(d.mat == "decals/bloodoverhaul/red/bo_blood8" and near(d.normal.y, 1) and near(d.w / d.h, math.sqrt(2)))
    -- One pattern for all, when the player wants that.
    RunConsoleCommand("bloodoverhaul_variety", "0")
    d = land(drop(.2, 0, 0, .05, 300, 0, -100), 1)
    assert(d.mat == "decals/bloodoverhaul/red/bo_blood1" and near(d.w / d.h, 2.5))
    RunConsoleCommand("bloodoverhaul_variety", "1")
    -- On one of the map's models a decal cannot be turned.
    map = function(t) local r = ground(t) r.HitTexture = "**studio**" return r end
    d = land(drop(.2, 0, 0, .05, 0, 100, -100), 1)
    assert(d.normal.z == 1 and near(d.w, d.h))
    -- Asked for along its own way; from just above the surface if that began in a wall.
    local ways = {}
    map = function(t) ways[#ways + 1] = { t.start * 1, t.endpos * 1 } local r = ground(t) r.StartSolid = #ways == 1 return r end
    land(drop(.2, 0, 0, 0, 200, 0, -100), 1)
    assert(near(ways[1][1].x, -10) and near(ways[1][1].z, 5) and near(ways[1][2].x, 6) and near(ways[1][2].z, -3))
    assert(near(ways[2][1].x, 0) and near(ways[2][1].z, 2) and near(ways[2][2].z, -3))
    -- Sky, water and nothing at all.
    map = function(t) local r = ground(t) r.HitSky = true return r end
    land(drop(.2, 0, 0, 0, 0, 0, -300), 0) assert(told("landed")[1][10] == false)
    map = function(t) local r = ground(t) r.Contents = CONTENTS_WATER return r end
    local ring RTXWater = { Touch = function(at, radius, speed) ring = { at.z, radius, speed } end }
    land(drop(.2, 0, 0, 0, 0, 0, -300), 0) assert(told("landed")[1][10] == false and ring and ring[2] == .2 and ring[3] == 300, "a ring on the water, no mark")
    map = function(t) return { Hit = false, Fraction = 1, HitPos = t.endpos * 1, HitNormal = Vector() } end
    land(drop(.2, 0, 0, 0, 0, 0, -300), 0) assert(#told("missed") == 1 and #told("landed") == 0)
    map = ground
    -- Small ones leave few.
    math.random = function(a) return a and 1 or .5 end
    land(drop(.05, 0, 0, 0, 0, 0, -300), 0) land(drop(.1, 0, 0, 0, 0, 0, -300), 1)
    -- A run that ended on a wall leaves one, all along its way.
    map = function(t) return { Hit = true, HitWorld = true, Fraction = .5, HitPos = Vector(0, t.start.y, t.start.z), HitNormal = Vector(-1, 0, 0), HitTexture = "plaster" } end
    d = land({ 2, 0, .25, 0, 3, 20, -1, 0, 0, 0, 0, -16, 0 }, 1)
    assert(d.mat == "decals/bloodoverhaul/red/heavy_splash" and near(d.normal.z, -1) and near(d.at.z, 28) and d.w > d.h * 4)
    assert(#told("landed") == 0)
    -- The same budgets: no more of them a second, and none when they are used up.
    calls.decals, map = {}, ground
    for _ = 1, 20 do
        for i = 1, 16 do native.landings[i] = drop(.2, i, 0, 0, 0, 0, -300) end
        picture(.001)
    end
    assert(#calls.decals <= 48)
elseif scenario == "things" then
    fluid() RTXFluidNative = module
    hit()
    local crate = { EntIndex = function() return 77 end, IsRagdoll = function() return false end, IsPlayer = function() return false end, IsNPC = function() return false end,
        at = Vector(9, 0, 0), turn = { p = 0, y = 0, r = 0 }, speed = Vector() }
    function crate:GetPos() return self.at * 1 end
    function crate:GetAngles() return { p = self.turn.p, y = self.turn.y, r = self.turn.r } end
    function crate:GetVelocity() return self.speed * 1 end
    map = function(t) local r = ground(t) r.HitWorld, r.Entity = false, crate return r end
    native.landings = { drop(.2, 0, 0, 0, 0, 0, -300) }
    picture()
    assert(told("landed")[1][9] == 77 and told("landed")[1][10] == true and timers["RTXFluid.BloodThings"])
    native.landings, native.busy = {}, false
    picture() assert(not flows())
    timers["RTXFluid.BloodThings"].fn() assert(#told("let_go") == 0 and timers["RTXFluid.BloodThings"])
    crate.at, crate.speed = Vector(12, 0, 0), Vector(40, 0, 0)
    timers["RTXFluid.BloodThings"].fn()
    local l = told("let_go")
    assert(#l == 1 and l[1][2] == 77 and l[1][3] == 40 and not timers["RTXFluid.BloodThings"] and flows(), "it moved: its blood comes off")
    -- One that is moving keeps nothing, one that is gone lets go.
    native.busy, native.landings = true, { drop(.2, 0, 0, 0, 0, 0, -300) }
    picture() assert(told("landed")[2][9] == 0 and told("landed")[2][10] == false and not timers["RTXFluid.BloodThings"])
    crate.speed = Vector()
    picture() assert(told("landed")[3][9] == 77)
    crate.gone = true timers["RTXFluid.BloodThings"].fn()
    assert(#told("let_go") == 2 and not timers["RTXFluid.BloodThings"])
    crate.gone = nil crate.IsRagdoll = function() return true end
    picture() assert(told("landed")[#told("landed")][10] == false, "on a body there is a mark and nothing that lies")
elseif scenario == "colours" then
    fluid() RTXFluidNative = module
    hit()
    local c = told("colour")
    assert(#c == 1 and c[1][2] == 0 and near(c[1][3], ((150 / 255 + .055) / 1.055) ^ 2.4) and c[1][4] < .006, "the stock red, in linear light")
    code = 1 hit()
    assert(told("hit")[2][10] == 1 and #told("colour") == 2 and told("colour")[2][3] > .5)
    native.told = {}
    RunConsoleCommand("bloodoverhaul_scheme", "blue")
    c = told("colour")
    assert(#c == 2 and c[1][5] > .7 and c[2][5] > .7, "what is in the air changes its colour with the scheme")
    -- A single sample owns the whole rainbow hit, including the retained mist, query and model pattern.
    clock, native.told, sprites = clock + 5, {}, {}
    local turn = 0
    math.random = function(a, b) if b then return a end if not a then return 0 end turn = turn + 1 return (turn + 1) % a + 1 end
    RunConsoleCommand("bloodoverhaul_scheme", "rainbow")
    local query
    hook.Add("NativeLoaderBloodImpact", "colour", function(_, _, _, c) query = c end)
    code = 0 hit()
    local h = told("hit")
    assert(#h == 1 and turn == 1 and #sprites == math.floor(without / 5))
    local sample = BO.Colour(code, 3)
    local expected = ((sample.r / 255 + .055) / 1.055)^2.4
    assert(near(query.r, sample.r) and near(told("colour")[3][3], expected))
    for _, s in ipairs(sprites) do assert(near(s.material["$color"].x, query.r / 255)) end
    native.landings = { { 1, h[1][10], .2, 0, 0, 0, 0, 0, 1, 200, 0, -100, 0, .05 } }
    picture()
    for _ = 1, 160 do hook.Run("PostRender") end
    assert(calls.decals[1].mat == "decals/bloodoverhaul/red/" .. BO.Shapes[3].key, calls.decals[1].mat)
    assert(near(mats[calls.decals[1].mat]["$color"].x, query.r / 255))
    assert(near(mats[calls.decals[1].mat .. "_model"]["$color2"].x, query.r / 255))
    -- The same sample with a refused liquid and with no mixture.
    native.full, sprites, turn = true, {}, 0
    hit()
    assert(#sprites == without and turn == 1)
    for _, s in ipairs(sprites) do assert(near(s.material["$color"].x, query.r / 255)) end
    RunConsoleCommand("bloodoverhaul_variety", "0")
    native.full, sprites, turn = false, {}, 0
    hit()
    assert(turn == 0 and near(query.r, BO.Colour(code, 1).r))
    RunConsoleCommand("bloodoverhaul_droplets", "0")
    hit()
    assert(query.r == BO.StockColour(0).r and near(sprites[#sprites].material["$color"].x, query.r / 255))
elseif scenario == "pressure" or scenario == "old_module" then
    fluid() RTXFluidNative = module
    RunConsoleCommand("bloodoverhaul_scheme", "rainbow")
    local chosen
    math.random = function(a, b) return b and a or a and chosen or 0 end
    local function fire(family, index)
        code, chosen, sprites, clock = family, index, {}, clock + 2
        hit()
    end
    for i = 1, 26 do fire(0, i) end
    for i = 1, 6 do fire(1, i) end
    assert(#told("colour") == 32 and #told("hit") == 32 and told("hit")[32][10] == 31)
    if scenario == "pressure" then native.mask = 0 end
    picture() -- worker knows none of the 32 outstanding submissions yet
    fire(2, 7)
    assert(#sprites == without and #told("colour") == 32 and #told("hit") == 32 and RTXFluidBlood.pressure == 1)
    assert(#calls.effects == 0 and BO.ImpactStats.provider == "sprites")
    -- A delayed landing of the very first hit still has that hit's pattern and family.
    native.landings = { drop(.2, 0, 0, 0, 0, 0, -300) }
    if scenario == "pressure" then native.mask = 4294967295 end
    picture()
    for _ = 1, 90 do hook.Run("PostRender") end
    assert(calls.decals[1].mat == "decals/bloodoverhaul/red/bo_blood1")
    native.landings = {}
    fire(4, 6) -- yellow and antlion use the same palette, reusing slot 31 even under pressure
    assert(#told("hit") == 33 and #told("colour") == 32 and told("hit")[33][10] == 31)
    if scenario == "pressure" then
        native.mask = 2147483647 -- pending hit still owns the high bit, despite this old report
        picture()
        fire(2, 7) assert(#sprites == without and #told("hit") == 33)
        picture() -- no pending reference any more
        fire(2, 7)
        assert(told("hit")[34][10] == 31 and #told("colour") == 33)
    else
        native.busy, native.rests = false, 30
        picture() -- no movement, still wet patches
        fire(2, 7) assert(#sprites == without and #told("hit") == 33)
        native.rests = 1e9
        timers["RTXFluid.Blood"].fn() picture() picture()
        fire(2, 7)
        assert(told("hit")[34][10] == 0 and #told("colour") == 33)
    end
    commands.bloodoverhaul_clear()
    assert(not flows() and RTXFluidBlood.Status():find("colours=0/32", 1, true))
    fire(6, 4)
    assert(told("hit")[35][10] == 0)
elseif scenario == "samples" then
    fluid() RTXFluidNative = module
    local sample
    hook.Add("NativeLoaderBloodImpact", "observe", function(_, _, _, c) sample = c end)
    local function linear(x)
        return x <= 10 and x / 3294.6 or ((x / 255 + .055) / 1.055)^2.4
    end
    RunConsoleCommand("bloodoverhaul_red_r", "10")
    RunConsoleCommand("bloodoverhaul_red_g", "11")
    RunConsoleCommand("bloodoverhaul_red_b", "255")
    for _, scheme in ipairs(BO.Schemes) do
        RunConsoleCommand("bloodoverhaul_scheme", scheme.id)
        for _, kind in ipairs({ 0, 1, 2, 4, 5, 6 }) do
            commands.bloodoverhaul_clear()
            code, native.told, sprites = kind, {}, {}
            hit()
            local c = told("colour")
            assert(#c == 1 and #told("hit") == 1 and sample and #sprites > 0)
            local tint = sprites[1].material["$color"]
            assert(near(tint.x, sample.r / 255) and near(tint.y, sample.g / 255) and near(tint.z, sample.b / 255))
            assert(near(c[1][3], linear(sample.r)) and near(c[1][4], linear(sample.g)) and near(c[1][5], linear(sample.b)))
        end
    end
    native.busy, native.rests = false, 33
    picture() picture() assert(not flows())
    RunConsoleCommand("bloodoverhaul_scheme", "gold")
    assert(flows() and not timers["RTXFluid.Blood"], "a resting wet spot needs one refresh with the new colour")
    picture() picture() assert(not flows(), "palette update returns to rest")
elseif scenario == "limits" then
    fluid() RTXFluidNative = module
    local fn = module.BloodColour
    module.BloodColour = nil
    hit()
    assert(#sprites == without and #told("hit") == 0 and RTXFluidBlood.reason:find("BloodColour"))
    real, module.BloodColour, clock = 11, fn, clock + 2
    native.full = true
    hit()
    assert(RTXFluidBlood.Status():find("colours=0/32", 1, true), "rejected hit must release its provisional slot")
    clock, native.full, native.limit, sprites = clock + 2, false, 9, {}
    hit()
    assert(#BO.ImpactBudgets.particles.live == 2 + math.floor(without / 5) and #sprites == math.floor(without / 5),
        "only the two accepted sprite equivalents and the mist count")
    local n = #told("hit")
    BO.ImpactBudgets.particles:TakeMany(clock, 1, 512 - #BO.ImpactBudgets.particles.live)
    ParticleEmitter = function() return nil end
    hit()
    assert(BO.ImpactStats.provider == "culled" and #calls.effects == 0 and #told("hit") == n)
    clock = clock + 2 hit()
    assert(BO.ImpactStats.provider == "liquid" and #calls.effects == 0, "missing mist cannot undo a liquid hit")
    RunConsoleCommand("nativeloader_blood_amount", "0")
    assert(not BO.Liquid.Stream(7, place, way, .8, 1, 0), "an external stream must respect Off")
elseif scenario == "receivers" then
    fluid() RTXFluidNative = module
    hit()
    local function land()
        calls.traces = {}
        picture()
        for _ = 1, 80 do hook.Run("PostRender") end
    end
    native.landings = { drop(.2, 0, 0, .05, 300, 0, -100) }
    map = function(t)
        local r = ground(t)
        if not t.output then r.HitWorld, r.Entity = false, {} end
        return r
    end
    land()
    assert(#calls.decals == 1 and calls.decals[1].ent == "the map" and not calls.decals[1].mat:find("long_swipe"))
    map = function(t)
        local r = ground(t)
        if not t.output then r.HitPos.z = -1 end -- a second parallel receiver
        return r
    end
    land() assert(#calls.decals == 2 and calls.decals[2].at.z == 0)
    for _, normal in ipairs({ Vector(0, 0, -1), Vector() }) do
        map = function(t) local r = ground(t) r.HitNormal = normal return r end
        land()
    end
    assert(#calls.decals == 2 and #told("missed") == 2, "back faces and degenerate normals")
    map = function(t)
        local r = ground(t)
        if t.start.x < -3 then r.StartSolid = true end
        return r
    end
    for i = 1, 16 do native.landings[i] = drop(.2, 0, 0, .05, 300, 0, -100) end
    for i = 1, 40 do native.asks[i] = { i, 0, 50, i, 0, -10 } end
    land()
    assert(#calls.traces <= 40 and #told("landed") == 18, "retry and projected-offset traces share the full budget")
    local prop = { EntIndex = function() return 7 end, IsRagdoll = function() return false end, IsPlayer = function() return false end,
        IsNPC = function() return false end, GetVelocity = function() return Vector() end, GetPos = function() return Vector() end,
        GetAngles = function() return {p=0,y=0,r=0} end,
        generation = 1, GetCreationID = function(self) return self.generation end }
    map = function(t) local r = ground(t) r.HitWorld, r.Entity = false, prop return r end
    native.landings, native.asks = { drop(.2, 0, 0, 0, 0, 0, -300) }, {}
    land()
    prop.generation = 2
    land()
    assert(#told("let_go") == 1 and told("let_go")[1][2] == 7)
elseif scenario == "world" then
    GetConVar = function(key) return cvs[key] end
    MASK_SOLID_BRUSHONLY, CONTENTS_GRATE = 16395, 8
    RENDERMODE_NORMAL, RENDERMODE_TRANSALPHA = 0, 4
    local frame, chosen, listener, installs = 1, 19, nil, 0
    FrameNumber = function() return frame end
    math.random = function(a,b) return b and a or (a == #BO.Shapes and chosen or 1) end
    module.OnBloodDecal = function(fn) listener = fn if fn then installs = installs + 1 end return true end
    fluid() RTXFluidNative = module
    local npc = { code = 0, mode = 0, id = 10 }
    function npc:IsRagdoll() return false end
    function npc:IsNPC() return true end
    function npc:IsWorld() return false end
    function npc:GetClass() return "npc_citizen" end
    function npc:GetBloodColor() return self.code end
    function npc:GetRenderMode() return self.mode end
    function npc:SetRenderMode(m) self.mode = m end
    function npc:GetCreationID() return self.id end
    local tr = { GetDamageType = function() return 2 end, GetStart = function() return place - Vector(100,0,0) end,
        GetEntity = function() return npc end, GetOrigin = function() return place end, GetSurfaceProp = function() return 39 end,
        GetScale = function() return 1 end }
    local function impact() all_effects.Impact.Init({}, tr) end
    local function step() frame, clock = frame + 1, clock + 2 end
    local function pair() step() hit() impact() end
    local world, obstruction, sky = true, 0, false
    map = function(t)
        assert(t.mask == bit.band(MASK_SOLID_BRUSHONLY, bit.bnot(CONTENTS_GRATE)))
        local dir = (t.endpos - t.start):GetNormalized()
        return {Hit=true, HitWorld=world, HitSky=sky, HitPos=t.endpos-dir*(2+obstruction), HitNormal=Vector(-1,0,0)}
    end
    BO.Apply()
    pair()
    assert(not listener, "the matching stock red palette needs no observer")
    RunConsoleCommand("bloodoverhaul_scheme", "rainbow")
    Material("decals/blood4_subrect").GetShader = function() return "LightmappedGeneric_DX6" end
    pair()
    assert(listener and installs == 1 and npc.mode == 0 and #calls.effects == 2)
    local at, second = place + Vector(50,7,-2), place + Vector(50,7,-8)
    local projected = #calls.decals
    assert(listener(at,0,6) and listener(second,0,4), "two independently chosen marks from the same hit")
    assert(BO.ImpactStats.world_marks == 2 and #calls.decals == projected + 2)
    local mark = calls.decals[#calls.decals]
    assert(mark.ent == "the map" and mark.mat == "decals/bloodoverhaul/red/mist_cloud")
    assert(near(mark.w, BO.Shapes[4].units / BO.Shapes[19].units) and near(mats[mark.mat]["$color"].x, BO.Colour(0,19).r/255))
    assert(not listener(at,1,1) and not listener(place + Vector(-50,0,0),0,1) and not listener(place + Vector(173,0,0),0,1))
    assert(not listener(place + Vector(40,20,0),0,1), "another direction")
    obstruction=1 assert(not listener(at,0,1), "parallel faces") obstruction=0
    sky=true assert(not listener(at,0,1), "sky") sky=false
    world=false assert(not listener(at,0,1), "moving prop") world=true
    npc.id=11 assert(not listener(at,0,1), "recycled entity")
    frame=frame+1 assert(not listener(at,0,1), "same simulation time, different frame")
    step() hit() frame=frame+1 impact()
    assert(not listener(at,0,4), "the burst and the surface must also share a frame")
    step() chosen=3 hit() frame=frame+1 chosen=19 hit() impact()
    assert(listener(at,0,4) and calls.decals[#calls.decals].mat:find("mist_cloud",1,true),
        "an anonymous burst cannot consume a later frame's matched surface")
    data.GetEntity=function() return npc end
    step() chosen=3 hit() frame=frame+1 chosen=19 hit() impact()
    assert(listener(at,0,4) and calls.decals[#calls.decals].mat:find("mist_cloud",1,true),
        "a prior frame's identified NPC also cannot own this surface")
    data.GetEntity=nil
    pair() hit() impact()
    assert(not listener(at,0,4) and BO.ImpactStats.world_ambiguous == 1, "ambiguous coincident pellets keep the native visual")
    pair()
    place = Vector(0,120,50)
    hit() impact()
    assert(listener(at,0,4) and listener(place + Vector(50,0,0),0,4), "non-overlapping shots in one frame")
    place = Vector(0,0,50)
    step() hit()
    assert(not listener(at,0,1), "missing actor confirmation")
    step() impact()
    assert(not listener(at,0,1), "missing burst")
    hook.Add("NativeLoaderBloodImpact","foreign",function() return true end)
    pair() assert(not listener(at,0,1), "external claim") hook.Remove("NativeLoaderBloodImpact","foreign")
    pair()
    local draw = CreateClientConVar("r_decals","0")
    assert(not listener(at,0,1)) draw.value="1"
    local blood = CreateClientConVar("violence_hblood","0")
    assert(not listener(at,0,1)) blood.value="1"
    npc.code=-1 assert(not listener(at,0,1)) npc.code=0
    local old=util.DecalEx
    local budget=BO.ImpactBudgets.stains
    local live,total,attempts=#budget.live,budget.total,#budget.recent
    util.DecalEx=function() return false end
    assert(not listener(at,0,1), "rejected projection")
    util.DecalEx=function() error("test refusal") end
    assert(not listener(at,0,1), "throwing projection")
    util.DecalEx=old
    assert(#budget.live==live and budget.total==total and #budget.recent==attempts+2,
        "refused projections use rate allowance without occupying live slots")
    local foreign=Material("decals/blood1_subrect")
    local oldColour=foreign:GetVector("$color")
    foreign:SetVector("$color",Vector(.09,.81,.9))
    assert(not listener(at,0,1), "a later material tint owns this mark")
    foreign:SetVector("$color",oldColour)
    foreign:SetTexture("$basetexture","some_other_material")
    assert(not listener(at,0,1), "foreign material") BO.Apply()
    foreign.GetShader=function() return "Subrect" end
    assert(not listener(at,0,1), "foreign shared shader")
    foreign.GetShader=function() return "LightmappedGeneric_DX6" end
    local name = "decals/bloodoverhaul/red/mist_cloud"
    local prior = BO.Pattern
    BO.Pattern = function() return nil end
    assert(not listener(at,0,1), "missing projection material") BO.Pattern = prior
    assert(mats[name] and listener(at,0,1))
    pair()
    for i=1,4 do assert(listener(place + Vector(50,i,0),0,1)) end
    assert(not listener(place + Vector(50,5,0),0,1), "bounded number of compatible marks per shot")
    chosen=4
    pair() assert(not listener(at,0,4), "native already has the correct colour")
    chosen=19
    local alien=CreateClientConVar("violence_ablood","0")
    local alienGibs=CreateClientConVar("violence_agibs","0")
    pair() assert(listener(at,0,4), "alien choices cannot disable a human colour")
    alien.value="1" alienGibs.value="1"
    code,npc.code=6,6
    pair() assert(not listener(at,0,4) and listener(at,1,4), "only compatible alien materials")
    local humanGibs=CreateClientConVar("violence_hgibs","0")
    blood.value="0"
    pair() assert(listener(at,1,4), "human choices cannot disable an alien colour")
    blood.value="1" humanGibs.value="1"
    code,npc.code=0,0
    NativeLoaderRasterActive=true assert(not listener(at,0,1)) NativeLoaderRasterActive=false
    local old_listener=listener
    hook.Run("NativeLoaderRendererChanged",false)
    assert(not listener and not old_listener(at,0,1))
    RunConsoleCommand("rtx_fluid_blood","0")
    pair() assert(listener and listener(at,0,4) and BO.ImpactStats.provider=="sprites", "sprite provider retains the colour")
    BO.ImpactBudgets.stains:TakeMany(clock,math.huge,48)
    assert(not listener(at,0,1) and BO.ImpactStats.world_denied>0, "no room leaves the original decal")
    commands.bloodoverhaul_clear()
    assert(not listener and not old_listener(at,0,4))
    module.OnBloodDecal=nil
    pair() assert(not listener and BO.ImpactStats.provider=="sprites", "older module")
elseif scenario == "live_off" then
    GetConVar = function(key) return cvs[key] end
    for _,key in ipairs({"violence_hblood", "violence_ablood", "r_drawparticles"}) do CreateClientConVar(key, "1") end
    fluid() RTXFluidNative = module
    module.BloodRetire = tell("retire")
    native.mask = 1
    hit()
    assert(BO.Liquid.Stream(7, place, way, .8, 45, 0))
    picture()
    RunConsoleCommand("violence_hblood", "0")
    for i = 1, 8 do picture(.1) end
    assert(not flows() and #told("clear") == 1 and #told("go") == 1 and not BO.BloodEnabled(0))
    RunConsoleCommand("violence_hblood", "1")
    native.mask, sprites, code = 3, {}, 0
    hit()
    local red = sprites[1]
    code, sprites = 2, {}
    hit()
    local green = sprites[1]
    assert(BO.Liquid.Stream(8, place, way, .8, 45, 2))
    picture()
    RunConsoleCommand("violence_hblood", "0")
    assert(told("retire")[1][2] == 1 and #told("clear") == 1 and flows() and BO.BloodEnabled(2))
    assert(red._SetDieTime[1] == 0 and green._SetDieTime[1] > 0)
    native.landings = { drop(.2, 0, 0, 0, 0, 0, -300) }
    picture()
    assert(#told("landed") == 0, "an old landing of the disabled colour makes no mark")
    native.landings, native.mask = {}, 2
    picture()
    RunConsoleCommand("violence_hblood", "1")
    code = 0 hit()
    assert(told("hit")[4][10] == 0, "slot can be re-used after retirement")
    RunConsoleCommand("violence_ablood", "0")
    assert(told("retire")[2][2] == 2 and green._SetDieTime[1] == 0 and BO.BloodEnabled(0))
    RunConsoleCommand("r_drawparticles", "0")
    assert(not flows() and #told("clear") == 2 and not BO.BloodEnabled(0))
    -- Older native modules do not accept a mask. Clear the entire pool instead of leaving a disabled stream.
    RunConsoleCommand("r_drawparticles", "1") RunConsoleCommand("violence_ablood", "1")
    module.BloodRetire = nil
    hit() code = 6 hit()
    RunConsoleCommand("violence_ablood", "0")
    assert(not flows() and #told("clear") == 3 and BO.BloodEnabled(0))
elseif scenario == "retry" then
    fluid() RTXFluidNative = module
    native.mask = 1
    hit() picture()
    local normal = module.BloodColour
    module.BloodColour = function() return false, "queue full" end
    RunConsoleCommand("bloodoverhaul_scheme", "blue")
    clock, sprites = clock + 2, {}
    hit()
    assert(#told("hit") == 1 and #sprites == without, "a refused colour cannot submit stale liquid")
    assert(near(sprites[1].material["$color"].z, 232 / 255))
    module.BloodColour = normal
    picture()
    local c = told("colour")
    assert(#c == 2 and c[2][2] == 0 and near(c[2][5], .80695226), "active frame retries the missed blue")
    clock = clock + 2 hit()
    assert(#told("hit") == 2 and #told("colour") == 2, "no redundant colour upload")
    module.BloodColour = function() return false, "queue full" end
    RunConsoleCommand("bloodoverhaul_scheme", "gold")
    module.BloodColour = normal
    hit()
    assert(#told("hit") == 3 and near(told("colour")[3][3], .80695226), "the next admission can also retry before a step")
elseif scenario == "filters" then
    fluid() RTXFluidNative = module
    local function actor(id)
        return { GetClass = function() return "prop_ragdoll" end, IsRagdoll = function() return true end,
            IsWorld = function() return false end, GetCreationID = function(self) return self.id end,
            GetBloodColor = function() return 0 end, id = id }
    end
    local a, b = actor(7), actor(8)
    local subject = a
    data.GetEntity = function() return subject end
    hit()
    subject, place = b, Vector(110, 0, 50)
    hit()
    subject, place = nil, Vector(60, 0, 50)
    hit()
    native.asks = { {0,0,50,10,0,51}, {110,0,50,120,0,51}, {-.3,0,50,10,0,51}, {110.3,0,50,120,0,51},
        {0,.3,50,10,0,51}, {60,0,50,65,0,51} }
    picture()
    assert(calls.traces[1].filter == a and calls.traces[2].filter == b, "simultaneous sources should not overwrite one another")
    assert(calls.traces[3].filter == a and calls.traces[4].filter == b, "thread axes use their own 0.3 unit start offset")
    assert(not calls.traces[5].filter and not calls.traces[6].filter, "a different direction and a fresh world impact remain visible")
    a.id, calls.traces = 9, {}
    picture()
    assert(not calls.traces[1].filter and calls.traces[2].filter == b, "recycled body")
    subject, place, calls.traces = a, Vector(110, 0, 50), {}
    hit() picture()
    assert(not calls.traces[2].filter, "coincident sources leave an ambiguous ray alone")
    calls.traces = {}
    picture(.3)
    for _, tr in ipairs(calls.traces) do assert(not tr.filter, "no stale filter on subsequent flights") end
elseif scenario == "clear" then
    fluid() RTXFluidNative = module
    local function gone(what, how)
        clock = clock + 5
        hit() assert(flows(), what)
        native.told = {}
        how()
        assert(#told("clear") >= 1 and not flows() and not timers["RTXFluid.Blood"], what)
    end
    gone("rtx_fluid_blood", function() RunConsoleCommand("rtx_fluid_blood", "0") end) RunConsoleCommand("rtx_fluid_blood", "1")
    gone("impacts off", function() RunConsoleCommand("nativeloader_blood_impacts", "0") end) RunConsoleCommand("nativeloader_blood_impacts", "1")
    gone("amount 0", function() RunConsoleCommand("nativeloader_blood_amount", "0") end) RunConsoleCommand("nativeloader_blood_amount", "1")
    gone("all of it off", function() RunConsoleCommand("bloodoverhaul_enable", "0") end) RunConsoleCommand("bloodoverhaul_enable", "1")
    gone("cleanup", function() hook.Run("PostCleanupMap") end)
    gone("the command", function() commands.bloodoverhaul_clear() end)
    gone("Source is chosen", function() hook.Run("NativeLoaderRendererChanged", false) end)
    gone("Source draws", function() hook.Run("NativeLoaderShaderChanged", true) end)
    clock = clock + 5 hit() native.told = {}
    hook.Run("NativeLoaderRendererChanged", true) hook.Run("NativeLoaderShaderChanged", false)
    assert(#told("clear") == 0 and flows())
    commands.nativeloader_blood_status()
    -- An error of the module ends it, and says why.
    module.BloodGo = function() return false, "a number is out of its range" end
    picture() assert(not flows() and RTXFluidBlood.reason == "a number is out of its range")
elseif scenario == "stream" then
    fluid() RTXFluidNative = module
    assert(BO.Liquid.Stream(5, Vector(0, 0, 40), Vector(0, 3, 0), .8, 2, 0))
    local s = told("stream")[1]
    assert(s[2] == 5 and s[5] == 40 and s[7] == 1 and s[9] == .8 and s[10] == 2 and s[11] == 1.6 and s[12] == 0 and flows())
    assert(not BO.Liquid.Stream(5, Vector(), Vector(0, 0, 1), 1, 1, 3), "what does not bleed")
    BO.Liquid.End(5) assert(told("end")[1][2] == 5)
    -- A ragdoll is solid itself: its blood's ways do not end at it.
    local rag = { IsRagdoll = function() return true end, GetClass = function() return "prop_ragdoll" end, IsWorld = function() return false end, GetBloodColor = function() return 0 end }
    data.GetEntity, data.GetStart = function() return rag end, function() return Vector(-100, 0, 50) end
    data.GetDamageType, data.GetSurfaceProp = function() return 2 end, function() return 39 end
    all_effects.Impact.Init({}, data)
    assert(#told("hit") == 1)
    native.asks, calls.traces = { { 0, 0, 50, 5, 0, 50 } }, {}
    picture() assert(calls.traces[1].filter == rag)
    native.busy = false picture() native.busy = true
    data.GetEntity = nil
    clock = clock + 5 hit() calls.traces = {} picture() assert(calls.traces[1].filter == nil, "only while its blood flies")
else
    error("unknown scenario " .. tostring(scenario))
end
print("PASS " .. scenario)
