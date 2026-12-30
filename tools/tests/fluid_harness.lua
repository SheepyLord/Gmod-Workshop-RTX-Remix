-- The add-on that tells the renderer of fire, smoke, steam and explosions (fluid/addon/lua), all of its files as they ship, in a game that is hardly there.
-- luajit fluid_harness.lua <repository root> <scenario>; prints PASS <scenario>. The module is a table that writes down what it is told.
local repo, scenario = arg[1], arg[2]
assert(repo and scenario, "usage: fluid_harness.lua <repository root> <scenario>")
local ADDON, COMPANION = repo .. "/fluid/addon/lua/", repo .. "/companion/nativeloader/lua/"
local function eq(a, b, why) if a ~= b then error((why or "") .. ": " .. tostring(a) .. " ~= " .. tostring(b), 2) end end
local function near(a, b, why, by) if math.abs(a - b) > (by or 1e-3) then error((why or "") .. ": " .. tostring(a) .. " ~= " .. tostring(b), 2) end end

---------------------------------------------------------------- numbers and vectors
CLIENT, SERVER = true, false
bit = require("bit")
MASK_SOLID_BRUSHONLY, MASK_WATER, CONTENTS_WATER, MOVETYPE_VPHYSICS = 16395, 16432, 32, 6
MAT_CONCRETE, MAT_METAL, MAT_GRATE, MAT_VENT, MAT_GLASS, MAT_COMPUTER, MAT_SLOSH = 67, 77, 71, 86, 89, 80, 83
function math.Clamp(v, lo, hi) return math.max(lo, math.min(hi, v)) end
function table.Empty(t) for k in pairs(t) do t[k] = nil end end
function table.Copy(t) local c = {} for k, v in pairs(t) do c[k] = v end return c end
function table.Add(t, more) for _, v in ipairs(more) do t[#t + 1] = v end return t end
function istable(v) return type(v) == "table" and not getmetatable(v) end
function isfunction(v) return type(v) == "function" end
function isstring(v) return type(v) == "string" end
local V = {} V.__index = V
function Vector(x, y, z) return setmetatable({x = x or 0, y = y or 0, z = z or 0}, V) end
function isvector(v) return getmetatable(v) == V end
V.__add = function(a, b) return Vector(a.x + b.x, a.y + b.y, a.z + b.z) end
V.__sub = function(a, b) return Vector(a.x - b.x, a.y - b.y, a.z - b.z) end
V.__mul = function(a, b) if type(a) == "number" then a, b = b, a end return Vector(a.x * b, a.y * b, a.z * b) end
V.__div = function(a, b) return Vector(a.x / b, a.y / b, a.z / b) end
V.__eq = function(a, b) return a.x == b.x and a.y == b.y and a.z == b.z end
function V:LengthSqr() return self.x ^ 2 + self.y ^ 2 + self.z ^ 2 end
function V:Length() return math.sqrt(self:LengthSqr()) end
function V:DistToSqr(o) return (self - o):LengthSqr() end
function V:Set(o) assert(isvector(o), "Set wants a vector") self.x, self.y, self.z = o.x, o.y, o.z end
function V:SetUnpacked(x, y, z) assert(x and y and z) self.x, self.y, self.z = x, y, z end
function V:Zero() self.x, self.y, self.z = 0, 0, 0 end
angle_zero = {}
-- (nothing here turns)
function LocalToWorld(at, _, origin) return at + origin, angle_zero end

---------------------------------------------------------------- time, hooks, settings
local REAL, CUR = 1000, 50
function RealTime() return REAL end
function CurTime() return CUR end
local hooks, timers, soon = {}, {}, {}
hook = {Add = function(event, id, fn) assert(isfunction(fn)) hooks[event] = hooks[event] or {} hooks[event][id] = fn end, Remove = function(event, id) if hooks[event] then hooks[event][id] = nil end end}
function hook.Run(event, ...) for _, fn in pairs(hooks[event] or {}) do local answer = fn(...) if answer ~= nil then return answer end end end
local function hung(event) return next(hooks[event] or {}) ~= nil end
timer = {Create = function(id, every, times, fn) timers[id] = {every = every, times = times, fn = fn, next = REAL + every} end, Remove = function(id) timers[id] = nil end, Exists = function(id) return timers[id] ~= nil end,
    Simple = function(after, fn) soon[#soon + 1] = {at = REAL + after, fn = fn} end}
local FRAME = 1 / 64
local function frames(seconds)
    for _ = 1, math.max(1, math.floor(seconds / FRAME + 0.5)) do
        REAL, CUR = REAL + FRAME, CUR + FRAME
        local due = soon soon = {}
        for _, s in ipairs(due) do if s.at <= REAL then s.fn() else soon[#soon + 1] = s end end
        local now = {} for id, t in pairs(timers) do if t.next <= REAL then now[#now + 1] = id end end
        for _, id in ipairs(now) do
            local t = timers[id]
            if t then
                t.next = REAL + t.every
                if t.times > 0 then t.times = t.times - 1 if t.times == 0 then timers[id] = nil end end
                t.fn()
            end
        end
        hook.Run("Think") hook.Run("PostRender")
        FRAMES = (FRAMES or 0) + 1
    end
end
-- Single-player's menu: the clock of the game, Think and the timers stand still, and pictures go on (docs/RESEARCH.md).
local function menu(seconds) for _ = 1, math.floor(seconds / FRAME + 0.5) do REAL = REAL + FRAME hook.Run("PostRender") end end
local values, info, callbacks, commands = {}, {}, {}, {}
local function convar(name)
    return {GetName = function() return name end, GetString = function() return values[name] end, GetDefault = function() return info[name].default end, GetFloat = function() return tonumber(values[name]) or 0 end,
        GetInt = function() return math.floor(tonumber(values[name]) or 0) end, GetBool = function() return (tonumber(values[name]) or 0) ~= 0 end}
end
function CreateClientConVar(name, default, save, userinfo, help, lo, hi)
    assert(save == true and userinfo == false and #help > 10 and lo and hi, name)
    info[name] = {default = default, lo = lo, hi = hi} if values[name] == nil then values[name] = default end return convar(name)
end
function GetConVar(name) if values[name] ~= nil then return convar(name) end end
function RunConsoleCommand(name, value)
    if commands[name] then return commands[name]() end
    assert(info[name], "no such setting: " .. tostring(name))
    value = tostring(math.Clamp(tonumber(value), info[name].lo, info[name].hi))
    if tonumber(values[name]) == tonumber(value) then return end
    values[name] = value for _, fn in pairs(callbacks[name] or {}) do fn(name, nil, value) end
end
cvars = {AddChangeCallback = function(name, fn, id) callbacks[name] = callbacks[name] or {} callbacks[name][id] = fn end}
concommand = {Add = function(name, fn) commands[name] = fn end}
local printed = {}
function MsgN(...) local t = {} for i = 1, select("#", ...) do t[i] = tostring((select(i, ...))) end printed[#printed + 1] = table.concat(t) end
function ErrorNoHalt(text) error("the add-on reports: " .. text, 0) end
local files = {}
file = {Exists = function(path, where) if path:find("^nativeloader/") then return NOCOMPANION ~= true end if path:find("^autorun/client/nativeloader") then return NOCOMPANION ~= true end return files[path] ~= nil or path:find("^nlfluid/") ~= nil and io.open(ADDON .. path, "rb") ~= nil end,
    Read = function(path) return files[path] end, Size = function(path) return files[path] and #files[path] or -1 end, CreateDir = function() end, Write = function(path, text) files[path] = text end}
util = {JSONToTable = function(text) return JSON and JSON[text] end, IsBinaryModuleInstalled = function() return not NOMODULE end}
local remix = {}
RemixConfig = {SetConfigVariable = function(option, text) remix[option] = text return true end}

---------------------------------------------------------------- the world
local EYE = Vector(0, 0, 64)
function EyePos() return EYE end
local entities, index = {}, 0
local E = {} E.__index = E
function IsValid(e) return type(e) == "table" and e.valid == true end
local function entity(class, at, more)
    index = index + 1
    local e = setmetatable({valid = true, class = class, at = at or Vector(), index = index, parent = nil}, E)
    for k, v in pairs(more or {}) do e[k] = v end
    entities[#entities + 1] = e
    return e
end
function E:IsValid() return self.valid end
function E:GetClass() return self.class end
function E:EntIndex() return self.index end
function E:GetPos() return Vector(self.at.x, self.at.y, self.at.z) end
function E:GetParent() return self.parent end
function E:IsDormant() return self.dormant == true end
function E:GetModel() return self.model end
function E:IsPlayer() return self.player == true end
function E:IsNPC() return self.npc == true end
function E:IsRagdoll() return self.ragdoll == true end
function E:IsNextBot() return false end
function E:IsVehicle() return false end
function E:Alive() return self.dead ~= true end
function E:GetNoDraw() return false end
function E:GetMoveType() return self.physics and MOVETYPE_VPHYSICS or 0 end
function E:ShouldDrawLocalPlayer() return self.third == true end
function E:OBBMins() return self.mins or Vector(-16, -16, 0) end
function E:OBBMaxs() return self.maxs or Vector(16, 16, 72) end
function E:LocalToWorld(p) return self.at + p end
function E:GetForward() return self.forward or Vector(1, 0, 0) end
function E:GetUp() return Vector(0, 0, 1) end
function E:GetColor() return self.color or {r = 255, g = 255, b = 255, a = 255} end
function E:GetHitboxSet() return 0 end
function E:GetHitBoxCount() return self.boxes and #self.boxes or 0 end
function E:GetHitBoxBone(i) return self.boxes[i + 1].bone end
function E:GetHitBoxBounds(i) local b = self.boxes[i + 1] return b.mins, b.maxs end
function E:GetBoneMatrix(bone) local at = self.at + (self.bones and self.bones[bone] or Vector()) if not self.nobones then return setmetatable({}, {__mul = function(_, p) return at + p end}) end end
function E:GetBonePosition() return self.at, angle_zero end
function E:GetAttachment(n) return self.attachments and self.attachments[n] end
function Entity(n) for _, e in ipairs(entities) do if e.index == n then return e end end return {valid = false} end
ents = {GetAll = function() local t = {} for _, e in ipairs(entities) do if e.valid then t[#t + 1] = e end end return t end}
function ents.FindInSphere(at, reach) SPHERES = (SPHERES or 0) + 1 local t = {} for _, e in ipairs(ents.GetAll()) do if e.at:DistToSqr(at) <= reach * reach then t[#t + 1] = e end end return t end
local ME = entity("player", Vector(0, 0, 0), {player = true})
function LocalPlayer() return ME end
local function appears(class, at, vars, more)
    local e = entity(class, at, more) e.vars = vars
    hook.Run("OnEntityCreated", e) hook.Run("NetworkEntityCreated", e)
    return e
end
local function goes(e) hook.Run("EntityRemoved", e) e.valid = false end
-- Ground at z = 0 of concrete, unless a scenario says otherwise.
local ground, water = {mat = MAT_CONCRETE}, nil
util.PointContents = function(p) return water and p.z < water and CONTENTS_WATER or 0 end
util.TraceLine = function(t)
    TRACES = (TRACES or 0) + 1
    assert(t.mask == bit.bor(MASK_SOLID_BRUSHONLY, MASK_WATER), "sees the map and the water")
    local function hits(level, normal, mat, contents) return {Hit = true, HitPos = Vector(t.start.x, t.start.y, level), HitNormal = normal, MatType = mat, Contents = contents} end
    if water and t.start.z >= water and t.endpos.z < water then return hits(water, Vector(0, 0, 1), MAT_SLOSH, CONTENTS_WATER) end
    if ground and t.start.z >= 0 and t.endpos.z < 0 then return hits(0, Vector(0, 0, 1), ground.mat, 1) end
    if WALL and t.start.x <= WALL and t.endpos.x > WALL then return {Hit = true, HitPos = Vector(WALL, 0, 0), HitNormal = Vector(-1, 0, 0), MatType = MAT_CONCRETE, Contents = 1} end
    return {Hit = false}
end
render = {GetSurfaceColor = function() return SURFACE or Vector(0.5, 0.4, 0.3) end}
local registered, played = {}, {}
effects = {Create = function(name) return registered[name] end, Register = function(t, name) registered[name] = t end}
util.Effect = function(name, data, override) assert(override == false, "it must not come back to us") played[#played + 1] = {name = name, data = data} end
local function data(at, more)
    local d = {scale = 1, magnitude = 0, radius = 0, flags = 0} for k, v in pairs(more or {}) do d[k] = v end
    return {GetOrigin = function() return at end, GetScale = function() return d.scale end, GetMagnitude = function() return d.magnitude end, GetRadius = function() return d.radius end, GetFlags = function() return d.flags end}
end
local function effect(name, at, more) if not registered[name] then played[#played + 1] = {name = name} return end local e = setmetatable({}, {__index = registered[name]}) e:Init(data(at, more)) assert(e:Think() == false or registered[name].RTXFluidBefore, "it ends by itself") e:Render() end

---------------------------------------------------------------- the module
local told, ended, blasts, bodies, state = {}, {}, {}, {}, {can = true, running = 0}
local live = {} -- what the renderer knows now
local SCALES = {}
local calls = {SetSource = 0, SetBodies = 0, Clear = 0, Stats = 0, EntityVars = 0, SetSprites = 0}
local arrived, queue = nil, {}
local native = {
    State = function() if state.can then return true, nil, arrived ~= nil, state.why or "not asked for", true end return false, "the renderer cannot simulate fire and smoke", false, "x", true end,
    SetSource = function(id, kind, from, to, radius, options)
        calls.SetSource = calls.SetSource + 1 assert(isvector(from) and isvector(to) and radius >= 0.1 and radius <= 8192, "a source that the module refuses")
        for key, v in pairs(options or {}) do assert(({flags = 1, velocity = 1, strength = 1, color = 1, opacity = 1, seconds = 1, hide = 1})[key], "no such option: " .. key) if key == "velocity" or key == "color" then assert(isvector(v), key) else assert(type(v) == "number" and v >= 0, key) end end
        local s = {id = id, kind = kind, from = Vector(from.x, from.y, from.z), to = Vector(to.x, to.y, to.z), radius = radius, at = REAL} for k, v in pairs(options or {}) do s[k] = v end
        told[#told + 1] = s if state.off then return false, "simulated fire and smoke are off" end live[id] = s state.running = 1 return true
    end,
    EndSource = function(id) ended[#ended + 1] = id live[id] = nil return true end,
    Explode = function(at, options) assert(isvector(at)) if options.normal then assert(isvector(options.normal)) end if options.dust then assert(isvector(options.dust)) end blasts[#blasts + 1] = {at = at, o = options} state.running = 1 return true end,
    SetBodies = function(numbers, count) calls.SetBodies = calls.SetBodies + 1 assert(count <= 48 and #numbers >= count * 10) for i = 1, count * 10 do assert(type(numbers[i]) == "number" and numbers[i] == numbers[i], "a body without a number") end
        bodies = {} for i = 0, count - 1 do bodies[i + 1] = {from = Vector(numbers[i * 10 + 1], numbers[i * 10 + 2], numbers[i * 10 + 3]), to = Vector(numbers[i * 10 + 4], numbers[i * 10 + 5], numbers[i * 10 + 6]), radius = numbers[i * 10 + 7], v = Vector(numbers[i * 10 + 8], numbers[i * 10 + 9], numbers[i * 10 + 10])} end return true end,
    TimeScale = function(scale) assert(scale >= 0 and scale <= 10) SCALES[#SCALES + 1] = scale return true end,
    SetSprites = function(list) if state.off then return false, "simulated fire and smoke are off" end calls.SetSprites = calls.SetSprites + 1 PICTURES = #list assert(#list > 8 and #list <= 256) for _, h in ipairs(list) do assert(h:find("^0x%x%x%x%x%x%x%x%x%x%x%x%x%x%x%x%x$"), h) end return true end,
    Clear = function() calls.Clear = calls.Clear + 1 live = {} state.running = 0 return true end,
    Stats = function() calls.Stats = calls.Stats + 1 return {running = state.running, volumes = 2, cells = 1000, sources = 3, lights = 1, hidden = 4, lowered = state.lowered or 0, memory = 100 * 1048576, ms = 1.25, matter = 1, refused = 0, dropped = 0} end,
    OnEvent = function(fn) arrived, state.why = fn, nil if fn and state.blind then arrived, state.why = nil, "the class looks different" return false, state.why end return true end,
    Events = function() local q = queue queue = {} if #q > 0 then return q end end,
    EntityVars = function(n) calls.EntityVars = calls.EntityVars + 1 assert(type(n) == "number") local e = Entity(n) if state.mute or not e.vars then return false, "no" end return e.vars end,
}
function require(name) eq(name, "nlfluid", "the module's name") if BROKEN then error("Couldn't load module library!") end RTXFluidNative = native end
-- The engine sends a temporary entity.
local function engine(kind, at, more)
    local e = {kind = kind, position = at, normal = Vector(), scale = 5, magnitude = 125, radius = 250, flags = 0, material = 0} for k, v in pairs(more or {}) do e[k] = v end
    queue[#queue + 1] = e
    if arrived then arrived() else queue = {} end
end

---------------------------------------------------------------- the add-on
local build
spawnmenu = {AddToolMenuOption = function(tab, group, id, label, _, _, fn) PLACE = {tab, group, id, label} build = fn end, ActivateTool = function(name) OPENED = name end}
local included = {}
function include(path)
    included[#included + 1] = path
    if path == "nlfluid/i18n_data.lua" then return dofile(ADDON .. path) end
    local f = io.open(ADDON .. path, "rb") if f then f:close() return dofile(ADDON .. path) end
    return dofile(COMPANION .. path)
end
local function load() dofile(ADDON .. "autorun/nlfluid.lua") end
local function start() load() hook.Run("InitPostEntity") frames(1) end
local function count(t) local n = 0 for _ in pairs(t) do n = n + 1 end return n end
local function only(t) eq(count(t), 1, "one") return (select(2, next(t))) end
local function resting(why)
    eq(hung("Think") or hung("PostRender"), false, why .. ": no hook with each frame") eq(timers["RTXFluid.Look"], nil, why .. ": no timer") eq(count(live), 0, why .. ": no source")
end
local FIRE = {class = "CFireSmoke", m_flStartScale = 64, m_flScale = 64, m_nFlags = 3}
local function fire(at, more) local vars = {} for k, v in pairs(FIRE) do vars[k] = v end for k, v in pairs(more or {}) do vars[k] = v end return appears("class C_FireSmoke", at, vars) end

local S = {}
S.rest = function()
    for i = 1, 50 do entity("prop_physics", Vector(i * 10, 0, 0)) end
    start()
    eq(RTXFluid.running, true, "it runs") eq(calls.SetSprites, 0, "not even the pictures") resting("a map without fire")
    local before = {told = #told, vars = calls.EntityVars, stats = calls.Stats} SPHERES = 0
    for i = 1, 20 do appears("prop_physics", Vector(i, 0, 0)) end frames(10)
    eq(#told, before.told, "nothing told") eq(calls.EntityVars, before.vars, "nobody asked") eq(calls.Stats, before.stats, "nor the renderer") eq(SPHERES, 0, "nobody looked for") resting("ten seconds later")
    for event, list in pairs(hooks) do for id in pairs(list) do assert(({OnEntityCreated = 1, NetworkEntityCreated = 1, InitPostEntity = 1, PostCleanupMap = 1, ShutDown = 1, NativeLoaderRendererChanged = 1, PopulateToolMenu = 1})[event], event .. "/" .. id .. " hangs there for good") end end
end
S.fire = function()
    start() local f = fire(Vector(100, 0, 0)) frames(0.1)
    local s = only(live) eq(s.kind, 0, "fire") near(s.from.x, 100, "there") near(s.radius, 17.9, "as large as its size says", 0.1) near(s.to.z - s.from.z, 19.2, "upright, so that its flames get as high", 0.1) eq(s.strength, 1, "as made") assert(s.hide >= 160 and s.hide <= 640, "the game's sprites near it")
    eq(calls.SetSprites, 1, "the pictures that it takes the place of") frames(2) eq(calls.SetSprites, 1, "once")
    -- it stands still: once a second, so that the renderer does not forget it
    local n = #told frames(10) assert(#told - n >= 9 and #told - n <= 11, "told " .. (#told - n) .. " times in ten seconds")
    for i = n + 1, #told do assert(told[i].at - (told[i - 1] or told[i]).at < 1.5, "never two seconds of silence") end
    -- it moves: twenty times a second at most
    n = #told for i = 1, 128 do f.at = Vector(100 + i * 4, 0, 0) frames(FRAME) end assert(#told - n >= 34 and #told - n <= 42, "told " .. (#told - n) .. " times in two seconds") near(only(live).from.x, 100 + 128 * 4, "and is where it is", 17)
    -- it grows, burns low, goes out and on again
    f.vars.m_flScale = 160 frames(1.1) near(only(live).radius, 44.8, "larger", 0.1) f.vars.m_flScale = 0 frames(1.1) near(only(live).radius, 17.9, "as it was made", 0.1)
    f.vars.m_nFlags = 2 frames(1.1) eq(count(live), 0, "out") f.vars.m_nFlags = 3 frames(1.1) eq(count(live), 1, "on again")
    -- the entity goes: the source ends, and with the last of the matter everything rests
    goes(f) eq(count(live), 0, "ended with it") frames(3) eq(hung("PostRender"), true, "as long as smoke drifts about") eq(timers["RTXFluid.Look"], nil, "nothing to look at") state.running = 0 frames(1) resting("when all is gone")
    -- one that goes without a word
    f = fire(Vector(0, 50, 0)) frames(0.1) eq(count(live), 1, "another") f.valid = false frames(1.1) eq(count(live), 0, "noticed all the same") state.running = 0 frames(3) resting("then")
end
S.paused = function()
    -- the renderer goes on while the game stands still, and forgets a source that nobody tells it of for two seconds
    start() fire(Vector(100, 0, 0)) appears("class C_SmokeStack", Vector(0, 200, 0), {class = "CSmokeStack", m_bEmit = 1}) frames(0.1) eq(count(live), 2, "both") frames(3) eq(#SCALES, 0, "nothing to say at the usual speed") local n, clock = #told, CUR menu(20) eq(CUR, clock, "the game's clock stands still") eq(SCALES[#SCALES], 0, "and so does the smoke") assert(#SCALES >= 100, "said again before the renderer forgets it") assert(#told - n >= 38 and #told - n <= 42, "told " .. (#told - n) .. " times in twenty seconds")
    for _, s in pairs(live) do assert(REAL - s.at <= 1.1, "one was forgotten") end frames(1) eq(count(live), 2, "and they burn on") eq(calls.SetBodies, 0, "nobody moved") eq(SCALES[#SCALES], 1, "the smoke goes on") local said = #SCALES frames(3) eq(#SCALES, said, "said once")
end
S.dormant = function()
    start() local f = fire(Vector(100, 0, 0)) frames(0.1) f.dormant = true frames(1.1) eq(count(live), 0, "out of sight of the server") f.dormant = false frames(1.1) eq(count(live), 1, "back")
    EYE = Vector(9000, 0, 0) frames(1.1) eq(count(live), 0, "too far") EYE = Vector(0, 0, 64) frames(1.1) eq(count(live), 1, "near again")
    -- without the variables a fire is an ordinary one, and what has a switch on the map is left to the game
    state.mute = true local c = appears("class C_SmokeStack", Vector(0, 200, 0), {class = "CSmokeStack", m_bEmit = 1}) frames(1.1) local s = only(live) near(s.radius, 17.9, "as a mapper finds it", 0.1) state.mute = false frames(1.1) eq(count(live), 2, "known now")
    -- a class that is another than its name says
    c.vars = {class = "CSomethingElse", m_bEmit = 1} frames(1.1) eq(count(live), 1, "its numbers mean nothing to us")
end
S.burning = function()
    local crate = entity("prop_physics", Vector(100, 0, 20), {model = "models/crate.mdl", mins = Vector(-20, -20, -20), maxs = Vector(20, 20, 20)})
    local pallet = entity("prop_physics", Vector(0, 100, 20), {model = "models/pallet.mdl", mins = Vector(-28, -24, -3), maxs = Vector(28, 24, 3)})
    local boxes = {} for i = 1, 17 do boxes[i] = {bone = i, mins = Vector(-2 - i * 0.2, -2, -8), maxs = Vector(2 + i * 0.2, 2, 8)} end
    local npc = entity("npc_citizen", Vector(-100, 0, 0), {npc = true, model = "models/male.mdl", boxes = boxes, bones = {[17] = Vector(0, 0, 50)}})
    start()
    local a = appears("class C_EntityFlame", Vector(), {class = "CEntityFlame", m_hEntAttached = crate.index}) a.parent = crate frames(0.1)
    local s = only(live) eq(s.kind, 0, "fire") near(s.from.x, 100, "in the crate") near(s.radius, 22, "as wide as it", 0.1) near((s.from - s.to):Length(), 0, "a ball")
    -- by the handle, when the parent is not known here
    local b = appears("class C_EntityFlame", Vector(), {class = "CEntityFlame", m_hEntAttached = pallet.index}) frames(0.1) eq(count(live), 3, "two lines through a pallet")
    local c = appears("class C_EntityFlame", Vector(), {class = "CEntityFlame", m_hEntAttached = npc.index}) c.parent = npc frames(0.1) eq(count(live), 9, "six through a person")
    -- they follow it
    npc.at = Vector(-300, 0, 0) frames(0.1) local there = 0 for _, l in pairs(live) do if l.from.x < -280 then there = there + 1 end end eq(there, 6, "all six went along")
    npc.nobones = true frames(0.1) npc.nobones = nil
    -- he dies: the flames go on along his ragdoll, in the same moment
    local doll = entity("class C_ClientRagdoll", Vector(-310, 0, 0), {ragdoll = true, model = "models/male.mdl", boxes = boxes}) npc.valid = false c.parent = doll frames(0.1) there = 0 for _, l in pairs(live) do if l.from.x < -300 then there = there + 1 end end eq(there, 6, "on the ragdoll") eq(count(live), 9, "and nothing is left of the others") npc = doll
    -- the body goes, the flame is still there for a moment
    npc.valid = false frames(0.1) eq(count(live), 3, "nothing burns without it") goes(c)
    crate.model = "models/broken.mdl" crate.maxs = Vector(5, 5, 5) crate.mins = Vector(-5, -5, -5) frames(1.1) local small = false for _, l in pairs(live) do if near and l.from.x > 90 then small = l.radius < 8 end end eq(small, true, "another shape")
    goes(a) goes(b) eq(count(live), 0, "out")
    -- oneself: seen from outside only
    local mine = appears("class C_EntityFlame", Vector(), {class = "CEntityFlame"}) mine.parent = ME ME.model = "models/me.mdl" ME.boxes = boxes frames(1.1) eq(count(live), 0, "no flames before the eyes") ME.third = true frames(1.1) eq(count(live), 6, "in the mirror and from outside")
end
S.kinds = function()
    start()
    local function look(class, vars, more) local e = appears(class, Vector(50, 0, 10), vars, more) frames(0.1) return e, select(2, next(live)) end
    local function off(e) goes(e) eq(count(live), 0, "gone with it") end
    local e, s = look("class C_SmokeStack", {class = "CSmokeStack", m_bEmit = 1, m_Speed = 30, m_StartSize = 20, m_EndSize = 30, m_Rate = 20, m_JetLength = 180, m_flBaseSpread = 20}, {color = {r = 0, g = 0, b = 0, a = 128}})
    eq(s.kind, 1, "smoke") near(s.radius, 30, "as wide as its foot") near(s.velocity.z, 30, "upwards") near(s.strength, 1, "as made") assert(s.color.x < 0.1, "black smoke") near(s.opacity, 0.5, "half as thick", 0.01)
    e.vars.m_bEmit = 0 frames(1.1) eq(count(live), 0, "turned off") e.vars.m_bEmit = 1 frames(1.1) eq(count(live), 1, "and on") off(e)
    e, s = look("class C_SteamJet", {class = "CSteamJet", m_bEmit = 1, m_nType = 0, m_Speed = 120, m_StartSize = 10, m_EndSize = 25, m_Rate = 26, m_JetLength = 80}, {forward = Vector(0, 1, 0)})
    eq(s.kind, 2, "steam") near(s.velocity.y, 120, "the way it points") near(s.color.x, 1.8, "white") e.vars.m_nType = 1 frames(1.1) eq(count(live), 0, "hot air is nothing to see") off(e)
    -- a rocket: the way between two looks is a line
    e, s = look("class C_RocketTrail", {class = "RocketTrail", m_bEmit = 1, m_SpawnRate = 100, m_StartSize = 8, m_EndSize = 32, m_SpawnRadius = 4, m_Opacity = 0.2, m_StopEmitTime = 0, m_StartColor = Vector(.65, .65, .65), m_EndColor = Vector(0, 0, 0), m_nAttachment = 0})
    eq(s.kind, 1, "smoke") local gap = false for i = 1, 32 do e.at = Vector(50 + i * 24, 0, 10) frames(FRAME) end
    local list = {} for i = #told - 5, #told do list[#list + 1] = told[i] end for i = 2, #list do near(list[i].from.x, list[i - 1].to.x, "no gap in the trail", 0.01) assert(list[i].to.x > list[i].from.x, "forwards") end
    e.at = Vector(5000, 0, 10) frames(0.06) s = only(live) near(s.from.x, 5000, "put elsewhere: no line across the map") e.vars.m_StopEmitTime = CUR - 1 frames(1.1) eq(count(live), 0, "burnt out") off(e)
    -- on an attachment of what it hangs on
    local parent = entity("npc_helicopter", Vector(0, 0, 500), {attachments = {[3] = {Pos = Vector(7, 7, 507)}}}) e, s = look("class C_SmokeTrail", {class = "SmokeTrail", m_bEmit = 1, m_SpawnRate = 20, m_StartSize = 30, m_EndSize = 60, m_nAttachment = 3}, {parent = parent}) near(s.to.z, 507, "there") off(e)
    e, s = look("class C_DustTrail", {class = "DustTrail", m_bEmit = 1, m_Color = Vector(1, .5, 0), m_SpawnRate = 20, m_StartSize = 30, m_EndSize = 60}) eq(s.kind, 3, "dust") assert(s.color.z < s.color.y and s.color.y < s.color.x, "of its colour") off(e)
    e, s = look("class C_FireTrail", {class = "CFireTrail", m_nAttachment = 0}) eq(s.kind, 0, "fire") eq(s.flags, 1, "with black smoke") off(e)
    e, s = look("class C_ParticleSmokeGrenade", {class = "ParticleSmokeGrenade", m_flSpawnTime = CUR, m_FadeStartTime = 6, m_FadeEndTime = 9}) assert(s.strength > 3, "it fills its place") frames(3) assert(only(live).strength < 2, "then it pours on") frames(4) eq(count(live), 0, "and ends when it fades") off(e)
    e, s = look("class C_FuncSmokeVolume", {class = "CFuncSmokeVolume", m_Density = 0.5, m_Color1 = Vector(1, 1, 1), m_Color2 = Vector(0, 0, 0)}, {mins = Vector(-100, -50, 0), maxs = Vector(100, 50, 60), model = "*3"}) near(s.opacity, 0.5, "as thick as it says") near(s.to.x - s.from.x, 200 - 2 * RTXFluid.Capsules.Of(e)[1].radius, "along the box", 0.1) e.vars.m_Density = 0 frames(1.1) eq(count(live), 0, "empty") off(e)
    -- by name
    for _, x in ipairs({{"fire_large_01", 0, 48}, {"fire_small_03", 0, 13}, {"env_fire_medium_smoke", 0, 32}, {"burning_vehicle", 0, 40, 1}, {"smoke_large_02", 1, 60}, {"steam_train", 2, 24}, {"SMOKE_medium_01", 1, 30}}) do
        e, s = look("class C_ParticleSystem", {class = "CParticleSystem", effect = x[1], m_bActive = 1}) eq(s.kind, x[2], x[1]) near(s.radius, x[3], x[1]) eq(s.flags, x[4] or 0, x[1]) e.vars.m_bActive = 0 frames(1.1) eq(count(live), 0, x[1] .. " off") off(e)
    end
    for _, name in ipairs({"water_splash_01", "embers_large_01", "vortigaunt_beam", "myaddon_fire"}) do e = look("class C_ParticleSystem", {class = "CParticleSystem", effect = name, m_bActive = 1}) eq(count(live), 0, name .. " is the game's or somebody's") goes(e) end
    e = look("class C_ParticleSystem", {class = "CParticleSystem", m_bActive = 1}) eq(count(live), 0, "nobody knows its name") goes(e)
    -- one that blows up when the map says so, once
    e = look("class C_ParticleSystem", {class = "CParticleSystem", effect = "explosion_huge", m_bActive = 0}) eq(#blasts, 0, "not yet") e.vars.m_bActive = 1 frames(2.2) eq(#blasts, 1, "once") near(blasts[1].o.radius, 420, "huge") goes(e)
    -- the names that a server's entities have, and those that are nothing of ours
    e, s = look("_firesmoke", {class = "CFireSmoke", m_flScale = 64, m_nFlags = 1}) eq(s.kind, 0, "by the map's name") off(e) for _, class in ipairs({"class C_Embers", "class C_Plasma", "prop_dynamic", "class C_BaseEntity"}) do e = look(class, {class = "X"}) eq(count(live), 0, class) goes(e) end
end
S.foreign = function()
    -- a map full of particle systems that are nothing of ours: asked once what they are, and then nothing hangs or runs for them
    start() for i = 1, 60 do appears("class C_ParticleSystem", Vector(i * 40, 0, 0), {class = "CParticleSystem", effect = i % 2 == 0 and "water_splash_01" or "myaddon_sparkle", m_bActive = 1}) end frames(1.5)
    eq(count(live), 0, "nothing told") eq(RTXFluid.Watch.count, 0, "and nobody watches them") local n = calls.EntityVars frames(5) eq(calls.EntityVars, n, "asked once") resting("a map full of the game's own effects")
    -- one whose name is not known yet stays, and is met when it is
    local late = appears("class C_ParticleSystem", Vector(100, 0, 0), {class = "CParticleSystem", m_bActive = 1}) frames(1.2) eq(RTXFluid.Watch.count, 1, "it may still say") late.vars.effect = "fire_large_01" frames(1.2) eq(count(live), 1, "a fire after all")
end
S.spread = function()
    -- what is asked for once a second is asked for over several pictures
    start() for i = 1, 70 do fire(Vector(i * 40, 0, 0)) end frames(2) eq(count(live), 70, "all of them") local most, all = 0, calls.EntityVars
    for _ = 1, 128 do local n = calls.EntityVars frames(FRAME) most = math.max(most, calls.EntityVars - n) end
    assert(most <= 8, most .. " entities asked in one picture") assert(calls.EntityVars - all >= 130, "each is asked once a second") eq(count(live), 70, "and all burn on")
end
S.many = function()
    start() for i = 1, 100 do fire(Vector(i * 40, 0, 0)) end frames(1.2)
    eq(count(live), 80, "no more than the renderer has names for") local far = 0 for _, s in pairs(live) do far = math.max(far, s.from.x) end near(far, 80 * 40, "the nearest", 1)
    -- one goes to the other end, and others have their turn
    EYE = Vector(4000, 0, 64) frames(1.2) eq(count(live), 80, "as many") local least = 1e9 for _, s in pairs(live) do least = math.min(least, s.from.x) end near(least, 21 * 40, "the nearest there", 1)
    -- many burning people share: fewer capsules each
    for _, e in ipairs(entities) do if e.class == "class C_FireSmoke" and e.valid then goes(e) end end eq(count(live), 0, "all out")
    local boxes = {} for i = 1, 6 do boxes[i] = {bone = i, mins = Vector(-3, -3, -9), maxs = Vector(3, 3, 9)} end
    for i = 1, 30 do local n = entity("npc_zombie", Vector(4000 + i, 0, 0), {npc = true, model = "models/z.mdl", boxes = boxes}) appears("class C_EntityFlame", Vector(), {class = "CEntityFlame"}, {parent = n}) end frames(1.2) eq(count(live), 60, "two each") near(RTXFluid.Sources.count, 60, "counted")
end
S.explosions = function()
    registered.HelicopterMegaBomb = {Init = function(self) self.mine = true BEFORE = (BEFORE or 0) + 1 end, Think = function(self) assert(self.mine) return false end, Render = function(self) assert(self.mine) RENDERED = true end, Extra = 5}
    start() assert(arrived, "the engine's are noticed")
    engine("explosion", Vector(200, 0, 4)) local b = blasts[1] eq(#blasts, 1, "one") near(b.at.x, 200, "there") near(b.o.radius, 130, "a hand grenade") eq(b.o.flags, 0, "all of it") near(b.o.normal.z, 1, "on the ground") assert(b.o.dust.x > b.o.dust.z and b.o.dust.x < 1, "the ground's colour") assert(b.o.hide > 300, "its sprites")
    -- the same one by another way
    effect("Explosion", Vector(210, 0, 10)) eq(#blasts, 1, "counted once") eq(#played, 1, "the game's own runs all the same") eq(played[1].name, "Explosion", "that one")
    effect("Explosion", Vector(300, 0, 10)) eq(#blasts, 2, "another place is another one") frames(0.1) effect("Explosion", Vector(210, 0, 10)) eq(#blasts, 3, "and so is a later one")
    -- what the effect says of itself
    near(blasts[2].o.radius, 130, "one that says nothing") effect("Explosion", Vector(1000, 0, 10), {radius = 500}) near(blasts[4].o.radius, 260, "its radius") effect("Explosion", Vector(2000, 0, 10), {magnitude = 200}) near(blasts[5].o.radius, 260, "or its strength") effect("Explosion", Vector(3000, 0, 10), {magnitude = 1e6}) near(blasts[6].o.radius, 640, "within reason")
    -- the effect that was there before ours
    effect("HelicopterMegaBomb", Vector(0, 900, 10)) eq(BEFORE, 1, "it runs") eq(RENDERED, true, "and draws") near(blasts[7].o.radius, 210, "large") eq(#played, 6, "and not the engine's beside it")
    RTXFluid.Blasts.wrapped = nil RTXFluid.Blasts.Wrap() effect("HelicopterMegaBomb", Vector(0, 1900, 10)) eq(BEFORE, 2, "wrapped twice, run once") eq(#blasts, 8, "told once")
    -- the game's flags
    engine("explosion", Vector(0, -200, 4), {flags = 64}) eq(blasts[9].o.flags, 1, "no fireball") engine("explosion", Vector(0, -300, 4), {scale = 0}) eq(blasts[10].o.flags, 1, "nor with none") engine("explosion", Vector(0, -400, 4), {flags = 128 + 8}) eq(blasts[11].o.flags, 2 + 8, "no smoke, no embers") engine("explosion", Vector(0, -500, 4), {flags = 4 + 2}) eq(blasts[12].o.flags, 0, "silent is not our business")
    -- in the air, at a wall, on metal, over water, in it
    engine("explosion", Vector(0, 0, 900)) eq(blasts[13].o.flags, 4, "no dust in the air") eq(blasts[13].o.normal, nil, "nor a ground") WALL = 5010 engine("explosion", Vector(5000, 0, 900)) near(blasts[14].o.normal.x, -1, "at a wall") eq(blasts[14].o.flags, 0, "with its dust")
    ground.mat = MAT_METAL engine("explosion", Vector(0, 3000, 4)) eq(blasts[15].o.flags, 4, "metal gives none") water = 0 engine("explosion", Vector(0, 4000, 4)) eq(blasts[16].o.flags, 4, "nor water") water = 100 engine("explosion", Vector(0, 5000, 4)) eq(blasts[17].o.flags, 16, "under water only the wave") eq(blasts[17].o.dust, nil, "no dust")
    water, ground.mat = nil, MAT_CONCRETE SURFACE = Vector(0, 0, 0) engine("explosion", Vector(0, 6000, 4)) eq(blasts[18].o.dust, nil, "a ground without a colour: the renderer's pale earth") SURFACE = nil
    -- what only pushes, and puffs
    engine("concussion", Vector(500, 500, 4), {radius = 100}) eq(blasts[19].o.flags, 16, "a blow") effect("cball_explode", Vector(600, 900, 4)) eq(blasts[20].o.flags, 16, "a ball of energy") effect("WaterSurfaceExplosion", Vector(700, 1500, 4)) eq(blasts[21].o.flags, 16, "a bomb under water")
    engine("explosion", Vector(700, 1500, 4)) eq(#blasts, 22, "a blow does not hide an explosion at its place")
    local n = #told engine("smoke", Vector(100, 100, 50), {scale = 12}) engine("dust", Vector(100, 100, 0), {scale = 40, magnitude = 60, normal = Vector(1, 0, 0)}) eq(#told, n + 2, "two puffs") eq(told[n + 1].kind, 1, "smoke") eq(told[n + 2].kind, 3, "dust") assert(told[n + 2].seconds > 0 and told[n + 2].seconds < 1, "for a moment") near(told[n + 2].velocity.x, 60, "that way")
    -- far away it is the game's alone
    engine("explosion", Vector(20000, 0, 4)) eq(#blasts, 22, "too far")
    -- and in the end nothing runs
    live = {} state.running = 0 frames(3) resting("after all of it") frames(20) eq(#RTXFluid.Blasts.places <= 32, true, "nothing piles up")
end
S.blind = function()
    -- the client is another one than we know: effects still count, and the state says why the others do not
    state.blind = true start() eq(RTXFluid.running, true, "the rest runs") eq(RTXFluid.Blasts.noticed, false, "not noticed") effect("Explosion", Vector(0, 0, 4)) eq(#blasts, 1, "an add-on's") RunConsoleCommand("rtx_fluid_status") assert(table.concat(printed, "\n"):find("explosions the class looks different", 1, true), table.concat(printed, "\n"))
end
S.switches = function()
    start() local f = fire(Vector(100, 0, 0)) local c = appears("class C_SmokeStack", Vector(0, 200, 0), {class = "CSmokeStack", m_bEmit = 1}) frames(0.1) eq(count(live), 2, "fire and smoke")
    RunConsoleCommand("rtx_fluid_fire", "0") eq(only(live).kind, 1, "the fire is gone at once") RunConsoleCommand("rtx_fluid_smoke", "0") eq(count(live), 0, "the smoke, too") RunConsoleCommand("rtx_fluid_fire", "1") eq(only(live).kind, 0, "the fire is back") RunConsoleCommand("rtx_fluid_smoke", "1") eq(count(live), 2, "both")
    RunConsoleCommand("rtx_fluid_explosions", "0") engine("explosion", Vector(0, 0, 4)) effect("Explosion", Vector(0, 0, 4)) eq(#blasts, 0, "no explosion") eq(#played, 1, "but the game's") RunConsoleCommand("rtx_fluid_explosions", "1") engine("explosion", Vector(0, 0, 4)) eq(#blasts, 1, "again")
    -- the large switch: everything at once, and the others keep their places
    RunConsoleCommand("rtx_fluid_amount", "150") local cleared = calls.Clear RunConsoleCommand("rtx_fluid_enable", "0") eq(calls.Clear, cleared + 1, "all matter is gone") resting("off") eq(arrived, nil, "the engine's class is its own") eq(hung("OnEntityCreated"), false, "nobody watches") eq(RTXFluid.Status(), "off", "it says so")
    local n = #told frames(5) fire(Vector(5, 5, 5)) engine("explosion", Vector(0, 0, 4)) effect("Explosion", Vector(0, 0, 4)) frames(5) eq(#told, n, "nothing is told") eq(#blasts, 1, "nothing at all") eq(values.rtx_fluid_amount, "150", "one's own numbers stay") for _, name in ipairs({"fire", "smoke", "explosions"}) do eq(values["rtx_fluid_" .. name], "1", name .. " stays") end
    RunConsoleCommand("rtx_fluid_enable", "1") frames(0.1) eq(count(live), 3, "and all of it is back") assert(arrived, "noticed again")
    -- each of the three off is as good as the large one
    for _, name in ipairs({"fire", "smoke", "explosions"}) do RunConsoleCommand("rtx_fluid_" .. name, "0") end resting("nothing is wanted") eq(RTXFluid.running, false, "it rests") RunConsoleCommand("rtx_fluid_explosions", "1") eq(RTXFluid.running, true, "one is enough") eq(count(live), 0, "only that one") c.valid, f.valid = false, false
end
S.renderer = function()
    start() fire(Vector(100, 0, 0)) frames(0.1) eq(count(live), 1, "burns")
    NativeLoaderRasterActive = true hook.Run("NativeLoaderRendererChanged", false) eq(calls.Clear, 1, "Source draws: gone") resting("in Source") eq(arrived, nil, "nothing is watched") eq(RTXFluid.Status(), "source", "it says so") local n = #told
    fire(Vector(200, 0, 0)) engine("explosion", Vector(0, 0, 4)) RunConsoleCommand("rtx_fluid_fire", "0") RunConsoleCommand("rtx_fluid_fire", "1") frames(5) eq(#told, n, "nothing is told, whatever one switches") eq(#blasts, 0, "nothing") effect("Explosion", Vector(0, 0, 4)) eq(#played, 1, "the game's effects run")
    -- (the switch says so a fifth of a second before path tracing draws: nativeloader_renderer.lua.md)
    hook.Run("NativeLoaderRendererChanged", true) frames(0.4) eq(RTXFluid.running, false, "Source still draws") hook.Run("NativeLoaderRendererChanged", false) NativeLoaderRasterActive = false frames(1) eq(RTXFluid.running, false, "nobody waits after a second thought") NativeLoaderRasterActive = true
    hook.Run("NativeLoaderRendererChanged", true) frames(0.4) eq(RTXFluid.running, false, "Source still draws") NativeLoaderRasterActive = false frames(0.3) eq(count(live), 2, "path tracing again: both burn, also the one that came meanwhile") eq(RTXFluid.running, true, "it runs") frames(1.5) eq(timer.Exists("RTXFluid.Return"), false, "and nothing is left waiting")
end
S.pictures = function()
    -- beside a fire one sees the dust of a bullet, whose picture is that of an explosion's smoke, too
    start() local few, all = #RTXFluid.Sprites.systems, #RTXFluid.Sprites.all assert(few > 8 and all > few + 20, "two lists") fire(Vector(100, 0, 0)) frames(2) eq(PICTURES, few, "only what a fire is drawn with") engine("explosion", Vector(0, 300, 4)) eq(PICTURES, all, "all, before the first picture of the blast") frames(3) eq(PICTURES, all, "while its smoke is there") frames(4) eq(PICTURES, few, "and few again")
    local c = appears("class C_SmokeStack", Vector(0, 200, 0), {class = "CSmokeStack", m_bEmit = 1}) frames(0.1) eq(PICTURES, all, "a chimney") frames(20) eq(PICTURES, all, "as long as it smokes") goes(c) frames(1.1) eq(PICTURES, few, "and no longer") eq(RTXFluid.Sources.engine, 0, "counted") engine("smoke", Vector(0, 100, 4), {scale = 10}) eq(PICTURES, all, "a puff") eq(calls.SetSprites, 6, "told only when it changes")
end
S.late = function()
    -- the renderer's own switch is on its way still, or somebody turned it off in Remix's menu: told again until it takes it
    state.off = true start() fire(Vector(100, 0, 0)) frames(0.2) eq(count(live), 0, "refused") local n = #told frames(2) assert(#told - n >= 7 and #told - n <= 9, "four times a second") state.off = false frames(0.3) eq(count(live), 1, "taken") eq(calls.SetSprites, 1, "and the pictures") n = #told frames(5) assert(#told - n <= 6, "then once a second")
    RunConsoleCommand("rtx_fluid_enable", "0") RunConsoleCommand("rtx_fluid_enable", "1") frames(0.1) eq(calls.SetSprites, 2, "after all was forgotten they are told again")
end
S.source_start = function()
    -- a map that was chosen to start in Source, before the switch has said anything
    NativeLoaderRenderer = {status = function() return false, true end} fire(Vector(100, 0, 0)) start() eq(RTXFluid.running, false, "not while Source is asked for") eq(#told, 0, "nothing told") NativeLoaderRenderer.status = function() return false, false end hook.Run("NativeLoaderRendererChanged", true) eq(count(live), 1, "then it burns")
end
S.map = function()
    -- what is there before us, a clean-up, and the end of the map
    local e = entity("class C_FireSmoke", Vector(100, 0, 0)) e.vars = FIRE start() eq(count(live), 1, "found at the start")
    e.valid = false hook.Run("PostCleanupMap") eq(calls.Clear, 1, "swept") eq(count(live), 0, "nothing") local again = entity("class C_FireSmoke", Vector(0, 100, 0)) again.vars = FIRE frames(0.1) near(only(live).from.y, 100, "the map's fires burn anew") hook.Run("ShutDown") eq(calls.Clear, 2, "nothing is left for the next map") resting("the end")
end
S.missing = function()
    NOMODULE = true start() eq(RTXFluid.running, false, "no module") eq(next(registered), nil, "no effect of the game is touched") eq(RTXFluid.Status(), "module", "it says so") fire(Vector(1, 1, 1)) effect("Explosion", Vector(0, 0, 4)) eq(#played, 1, "the game's explosion") hook.Run("NativeLoaderRendererChanged", false) hook.Run("NativeLoaderRendererChanged", true) hook.Run("PostCleanupMap") RunConsoleCommand("rtx_fluid_enable", "0") RunConsoleCommand("rtx_fluid_enable", "1") RunConsoleCommand("rtx_fluid_status") hook.Run("ShutDown") frames(5) resting("without the module")
end
S.broken = function()
    BROKEN = true start() eq(RTXFluid.running, false, "a module that does not load") eq(RTXFluid.Status(), "module", "it says so") eq(#printed, 1, "once in the console") hook.Run("NativeLoaderRendererChanged", true) eq(#printed, 1, "and not again")
end
S.old_renderer = function()
    state.can = false start() eq(RTXFluid.running, false, "an older renderer") eq(RTXFluid.Status(), "renderer", "it says so") eq(RTXFluid.reason, "the renderer cannot simulate fire and smoke", "and why") eq(calls.SetSprites, 0, "nothing told") fire(Vector(1, 1, 1)) frames(3) resting("an older renderer")
end
S.reload = function()
    start() fire(Vector(100, 0, 0)) frames(0.1) local first = RTXFluid load() assert(first ~= RTXFluid, "a new one") eq(first.running, false, "the first has stopped") eq(calls.Clear, 1, "and let go") eq(RTXFluid.running, true, "this one runs at once") eq(count(live), 1, "and burns on") frames(2) eq(count(hooks.PostRender), 1, "one hook")
end
S.bodies = function()
    start() fire(Vector(100, 0, 0)) ME.at = Vector(60, 0, 0) frames(1) eq(calls.SetBodies, 0, "who stands still is told by nobody")
    local n = calls.SetBodies for i = 1, 64 do ME.at = Vector(60, i * 2, 0) frames(FRAME) end assert(calls.SetBodies - n >= 17 and calls.SetBodies - n <= 21, "told " .. (calls.SetBodies - n) .. " times in a second") eq(#bodies, 2, "legs and trunk") near(bodies[1].v.y, 128, "that fast", 12) assert(bodies[1].to.z < bodies[2].from.z and bodies[2].to.z < 72, "one above the other") assert(bodies[2].radius > bodies[1].radius, "a trunk is wider")
    frames(0.2) eq(#bodies, 0, "he stands") n = calls.SetBodies frames(1) eq(calls.SetBodies, n, "told once, and no more")
    -- a crate that flies, a ragdoll that falls; not what lies, is carried, dead or far
    local crate = entity("prop_physics", Vector(120, 0, 100), {model = "models/crate.mdl", mins = Vector(-20, -20, -20), maxs = Vector(20, 20, 20)}) local doll = entity("class C_HL2MPRagdoll", Vector(150, 0, 100), {ragdoll = true, model = "models/doll.mdl", boxes = {{bone = 1, mins = Vector(-5, -5, -9), maxs = Vector(5, 5, 9)}}})
    local gun, dead, far = entity("weapon_smg1", Vector(100, 0, 40), {parent = ME, physics = true}), entity("player", Vector(90, 0, 0), {player = true, dead = true}), entity("prop_physics", Vector(3000, 0, 0), {model = "models/crate.mdl"})
    frames(0.6) for i = 1, 16 do for _, e in ipairs({crate, doll, gun, dead, far}) do e.at = e.at + Vector(0, 0, -3) end frames(FRAME) end eq(#bodies, 2, "a crate and a ragdoll") near(bodies[1].v.z, -192, "falling", 20)
    -- put elsewhere is not running there
    crate.at = Vector(100, 0, 700) doll.at = Vector(100, 0, 700) frames(0.1) eq(#bodies, 0, "no speed of light")
    -- a crowd: the nearest
    for i = 1, 60 do entity("npc_zombie", Vector(100 + i, 0, 0), {npc = true, crowd = true}) end frames(0.6) for i = 1, 16 do for _, e in ipairs(entities) do if e.crowd then e.at = e.at + Vector(0, 2, 0) end end frames(FRAME) end eq(#bodies, 32, "no more than that")
    -- after a blast, too, though no source is there
    for _, e in ipairs(entities) do if e.crowd then e.valid = false end end
end
S.options = function()
    start() local R = "nativeloader_renderer_options" timers[R .. ".start"].fn() eq(next(remix), nil, "nothing is told that nobody changed")
    local function push() local t = timers[R] assert(t, "nothing on its way") timers[R] = nil t.fn() end
    for _, x in ipairs({{"amount", "150", "amount", "1.500"}, {"smoke_time", "300", "smokeTime", "3.000"}, {"fire_brightness", "25", "fireBrightness", "0.250"}, {"fire_light", "0", "fireLight", "0.000"}, {"embers", "0", "embers", "0.000"}, {"enable", "0", "enable", "False"}, {"enable", "1", "enable", "True"}, {"quality", "3", "quality", "3"}}) do
        remix = {} RemixConfig.SetConfigVariable = function(option, text) remix[option] = text return true end RunConsoleCommand("rtx_fluid_" .. x[1], x[2]) push() eq(remix["rtx.gmod.fluid." .. x[3]], x[4], x[1])
    end
    -- back to the graphics card's own: what the loader chose for this computer
    JSON = {medium = {activation = {performance_tier = {tier = "medium"}}}} files["native-loader/status.json"] = "medium" RunConsoleCommand("rtx_fluid_quality", "-1") push() eq(remix["rtx.gmod.fluid.quality"], "1", "a card of the middle") RunConsoleCommand("rtx_fluid_quality", "0") push() eq(remix["rtx.gmod.fluid.quality"], "0", "low")
    for _, s in ipairs(RTXFluid.SETTINGS) do RunConsoleCommand(s[1], s[2]) end for _, s in ipairs(RTXFluid.SETTINGS) do eq(tonumber(values[s[1]]), tonumber(s[2]), s[1]) end eq(#RTXFluid.SETTINGS, 11, "all of them")
end
S.no_report = function()
    -- a report that is missing or broken: high, as the renderer is made
    start() files["native-loader/status.json"] = "broken" eq(RTXFluid.Quality(), 2, "high") RTXFluid.tier = nil files["native-loader/status.json"] = nil eq(RTXFluid.Quality(), 2, "high") RTXFluid.tier = nil JSON = {odd = {activation = 5}} files["native-loader/status.json"] = "odd" eq(RTXFluid.Quality(), 2, "high")
end
S.server = function()
    CLIENT, SERVER = false, true local sent = {} function AddCSLuaFile(path) sent[path or "itself"] = true end load() eq(RTXFluid, nil, "a server has nothing of it") eq(next(hooks), nil, "no hook") eq(next(included), nil, "nothing loaded") for _, name in ipairs({"itself", "nlfluid/core.lua", "nlfluid/i18n_data.lua", "nlfluid/sprites.lua", "nlfluid/menu.lua"}) do assert(sent[name], name .. " is not sent") end SENT = sent
    for name in pairs(sent) do if name ~= "itself" then assert(io.open(ADDON .. name, "rb"), name .. " does not exist") end end
    -- everything the client loads is handed on
    CLIENT, SERVER = true, false load() for _, path in ipairs(included) do if path:find("^nlfluid/") then assert(sent[path], path .. " is not sent") end end
end
S.page = function()
    values.gmod_language = "de" start() hooks.PopulateToolMenu.RTXFluid() eq(PLACE[1], "RTX Remix", "the tab") eq(PLACE[2], "Water and glass", "the group") eq(PLACE[4], "Fire, smoke and blood", "its name")
    local rows, panel = {}, {} local function row(kind, label, name) local r = {kind = kind, label = label, convar = name, valid = true, enabled = true, SetText = function(s, t) s.label = t end, SetEnabled = function(s, b) s.enabled = b end, SetAlpha = function(s, a) s.alpha = a end, GetChildren = function() return {} end, AddChoice = function(s, t, v) s.choices = s.choices or {} s.choices[#s.choices + 1] = {t, v} end, SetValue = function(s, t) s.shown = t end} rows[#rows + 1] = r return r end
    function panel:Help(t) return row("help", t) end panel.ControlHelp = panel.Help function panel:CheckBox(l, n) return row("check", l, n) end function panel:NumSlider(l, n, lo, hi) local r = row("slider", l, n) r.lo, r.hi = lo, hi return r end function panel:ComboBox(l) return row("combo", l) end function panel:Button(l) return row("button", l) end
    CreateClientConVar("nativeloader_blood_amount", "1", true, false, "somebody else's setting", 0, 2) build(panel) local function by(name) for _, r in ipairs(rows) do if r.convar == name then return r end end end
    for name in pairs(info) do if name:find("^rtx_fluid_") and name ~= "rtx_fluid_quality" then local r = by(name) assert(r, name .. " has no row") if r.kind == "slider" then eq(r.lo, info[name].lo, name) eq(r.hi, info[name].hi, name) end end end
    local function text() panel:Think() return rows[3 + 1].label end REAL = REAL + 1 eq(text(), "Nothing burns or smokes near you now.", "how it is") fire(Vector(10, 0, 0)) frames(0.3) assert(text():find("3 sources in 2 volumes") and text():find("1.2 ms") or text():find("1.3 ms"), text()) state.lowered = 2 frames(0.3) assert(text():find("coarser"), text())
    RunConsoleCommand("rtx_fluid_enable", "0") frames(0.3) assert(text():find("Switched off"), text()) for _, name in ipairs({"rtx_fluid_fire", "rtx_fluid_amount", "rtx_fluid_embers"}) do eq(by(name).enabled, false, name .. " is grey") end eq(by("rtx_fluid_blood").enabled, true, "blood is another matter") RunConsoleCommand("rtx_fluid_enable", "1") frames(0.3) text() eq(by("rtx_fluid_amount").enabled, true, "back")
    RunConsoleCommand("rtx_fluid_fire", "0") RunConsoleCommand("rtx_fluid_explosions", "0") frames(0.3) panel:Think() eq(by("rtx_fluid_embers").enabled, false, "no embers without fire") eq(by("rtx_fluid_amount").enabled, true, "but smoke")
    NativeLoaderRasterActive = true hook.Run("NativeLoaderRendererChanged", false) frames(0.3) assert(text():find("Source"), text())
    local combo for _, r in ipairs(rows) do if r.kind == "combo" then combo = r end end eq(combo.shown, "By your graphics card", "as it comes") eq(#combo.choices, 5, "five") combo:OnSelect(1, "", 3) eq(values.rtx_fluid_quality, "3", "chosen") RunConsoleCommand("rtx_fluid_quality", "0") frames(0.3) panel:Think() eq(combo.shown, "Low", "somebody else chose")
    for _, r in ipairs(rows) do if r.label == "Amount, colours and patterns of blood" then r.DoClick() eq(OPENED, "bloodoverhaul_settings", "the blood's page") end end rows[#rows].DoClick() for _, s in ipairs(RTXFluid.SETTINGS) do eq(tonumber(values[s[1]]), tonumber(s[2]), s[1] .. " after the reset") end
    -- in another language, and in one that nobody translated
    values.nativeloader_language = "fr" eq(RTXFluid.I18n.L("Fire"), "Feu", "French") values.nativeloader_language = "" values.gmod_language = "zh-cn" eq(RTXFluid.I18n.L("Fire"), "火焰", "Chinese") values.gmod_language = "de" eq(RTXFluid.I18n.L("Fire"), "Fire", "English else")
end
S.no_companion = function()
    -- the part alone, without the tab: a page of its own in the game's menu, and no renderer's options
    NOCOMPANION = true start() hooks.PopulateToolMenu.RTXFluid() eq(PLACE[1], "Utilities", "the game's own tab") eq(RTXFluid.running, true, "and it runs")
    -- somebody who has the files from a server alone: no page
    PLACE, NOMODULE = nil, true RTXFluidNative = nil load() hooks.PopulateToolMenu.RTXFluid() eq(PLACE, nil, "nothing to set")
end
assert(S[scenario], "no such scenario")()
print("PASS " .. scenario)
