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
    function mat:GetTexture() return { GetName = function() return name end } end
    function mat:GetVector() return Vector(1, 1, 1) end
    function mat:SetTexture() end
    function mat:SetVector() end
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
    BloodHit = tell("hit", function(_, _, _, _, _, _, _, drops) return native.full and 0 or drops end),
    BloodStep = function() return native.busy, #native.landings, #native.asks, native.rests end, BloodGo = tell("go"),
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
        case[2]() clock, sprites = clock + 5, {}
        hit()
        assert(#sprites >= 1 and (#sprites == without or case[1] == "far away") and not flows(), case[1])
        assert(sprites[1]._SetCollideCallback, case[1] .. ": the drops of before")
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
    -- The rainbow: a hit has four of its patterns' colours, and each drop's mark is the pattern of its own.
    clock, native.told = clock + 5, {}
    local turn = 0
    math.random = function(a, b) if b then return a end if not a then return 0 end turn = turn + 1 return (turn - 1) % a + 1 end
    RunConsoleCommand("bloodoverhaul_scheme", "rainbow")
    code = 0 hit()
    local h = told("hit")
    assert(#h == 4 and h[1][10] ~= h[2][10] and h[2][10] ~= h[3][10])
    native.landings = { { 1, h[3][10], .2, 0, 0, 0, 0, 0, 1, 200, 0, -100, 0, .05 } }
    picture()
    for _ = 1, 160 do hook.Run("PostRender") end
    assert(calls.decals[1].mat == "decals/bloodoverhaul/red/" .. BO.Shapes[3].key, calls.decals[1].mat)
    -- There are 32 numbers: with more colours the one that rested longest is given again.
    native.landings = {}
    for _, kind in ipairs({ 0, 1, 2, 6 }) do for _ = 1, 8 do code, clock = kind, clock + 1 hit() end end
    for _, t in ipairs(told("hit")) do assert(t[10] >= 0 and t[10] < 32) end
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
    clock = clock + 5 hit() calls.traces = {} picture() assert(calls.traces[1].filter == nil, "only while its blood flies")
else
    error("unknown scenario " .. tostring(scenario))
end
print("PASS " .. scenario)
