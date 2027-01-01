-- RTX Water's contacts (ADR 0541): the shipped Lua with a stand-in game, bodies made of boxes and a lake at z = 0.
-- luajit rtx_water_contacts_harness.lua <rtx_water lua folder> <scenario> [verbose]; prints PASS <scenario>.
-- The bodies move by formulas, the clock is made up, and everything the add-on asks of the engine is counted.
local dir, scenario, verbose = arg[1], arg[2], arg[3]
assert(dir and scenario, "usage: rtx_water_contacts_harness.lua <lua/rtx_water> <scenario>")
local function eq(a, b, why) if a ~= b then error((why or "") .. ": " .. tostring(a) .. " ~= " .. tostring(b), 2) end end
local function within(v, lo, hi, why) if not (v >= lo and v <= hi) then error(string.format("%s: %s is not within %s and %s", why, tostring(v), lo, hi), 2) end end
local function say(...) if verbose then print(...) end end

---------------------------------------------------------------- the game
NOW, FRAME, CALLS = 100, 1, {}
local function count(name) CALLS[name] = (CALLS[name] or 0) + 1 end
local STUB = newproxy(true)
do
    local mt = getmetatable(STUB)
    mt.__index = function() return STUB end
    mt.__call = function() return STUB end
    mt.__concat = function(a, b) return tostring(a) .. tostring(b) end
end
local ABSENT = {REFUSE = true, NLSounds = true, mmdhl = true, BODIES = true, SPRAY = true, BURSTS = true, LOUDEST = true, CAMERA = true, SENT = true, RTXWaterNative = true, RTXWater_Data = true, RTXWater = true, RTXFixesLoadNative = true, RTXFixesXNativeReady = true, NativeLoaderRasterActive = true, NativeLoaderDX9Active = true, NativeLoaderRenderer = true}
setmetatable(_G, {__index = function(_, name)
    if ABSENT[name] then return nil end
    if type(name) == "string" and name:match("^[A-Z][A-Z0-9_]*$") then return 0 end
    return STUB
end})
CLIENT, SERVER = true, false
OBS_MODE_NONE, MOVETYPE_VPHYSICS, MOVETYPE_FLYGRAVITY = 0, 6, 5
CONTENTS_SOLID, CONTENTS_SLIME, CONTENTS_WATER = 1, 0x10, 0x20
MATERIAL_TRIANGLES, MATERIAL_QUADS, MATERIAL_TRIANGLE_STRIP = 2, 7, 5
bit = require("bit")
function istable(v) return type(v) == "table" end
function isstring(v) return type(v) == "string" end
function Color(r, g, b, a) return {r = r, g = g, b = b, a = a} end
function math.Clamp(v, lo, hi) return math.max(lo, math.min(hi, v)) end
function table.Copy(t) local c = {} for k, v in pairs(t) do c[k] = v end return c end
function table.Count(t) local n = 0 for _ in pairs(t) do n = n + 1 end return n end
string.Explode = function(sep, s) local t = {} for w in (s .. sep):gmatch("(.-)" .. sep) do t[#t + 1] = w end return t end
local vm = {} vm.__index = vm
function Vector(x, y, z) count("Vector") return setmetatable({x = x or 0, y = y or 0, z = z or 0}, vm) end
function vm:SetUnpacked(x, y, z) self.x, self.y, self.z = x, y, z end
function vm:Length() return math.sqrt(self:LengthSqr()) end
function isvector(v) return getmetatable(v) == vm end
function isfunction(v) return type(v) == "function" end
function vm.__sub(a, b) return Vector(a.x - b.x, a.y - b.y, a.z - b.z) end
function vm:LengthSqr() return self.x ^ 2 + self.y ^ 2 + self.z ^ 2 end
local mm = {} mm.__index = mm
local function matrix(t) count("Matrix") return setmetatable(t, mm) end
function Matrix(m) local r = {1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1, 0} if m then for i = 1, 12 do r[i] = m[i] end end return matrix(r) end
function mm:Unpack() count("Unpack") local m = self return m[1], m[2], m[3], m[4], m[5], m[6], m[7], m[8], m[9], m[10], m[11], m[12], 0, 0, 0, 1 end
function mm:SetUnpacked(...) for i = 1, 12 do self[i] = (select(i, ...)) end end
function mm:Set(o) for i = 1, 12 do self[i] = o[i] end end
function mm:GetTranslation() return Vector(self[4], self[8], self[12]) end
function mm:SetTranslation(v) self[4], self[8], self[12] = v.x, v.y, v.z end
local convars, defaults, saved = {}, {}, {}
SAVED = saved
function CreateClientConVar(name, default)
    defaults[name] = default
    if convars[name] == nil then convars[name] = saved[name] or default end
    return {GetName = function() return name end, GetString = function() return convars[name] end, GetInt = function() return math.floor(tonumber(convars[name]) or 0) end,
        GetFloat = function() return tonumber(convars[name]) or 0 end, GetBool = function() return (tonumber(convars[name]) or 0) ~= 0 end, GetDefault = function() return default end,
        SetString = function(_, v) convars[name] = tostring(v) end, SetInt = function(_, v) convars[name] = tostring(v) end, SetBool = function(_, v) convars[name] = v and "1" or "0" end}
end
function GetConVar(name)
    if name == "sv_gravity" then return {GetFloat = function() return 600 end} end
    if convars[name] ~= nil then return CreateClientConVar(name, defaults[name]) end
end
cvars, concommand = {AddChangeCallback = function() end}, {Add = function() end}
local hooks = {}
hook = {Add = function(e, n, f) hooks[e] = hooks[e] or {} hooks[e][n] = f end, Remove = function(e, n) if hooks[e] then hooks[e][n] = nil end end,
    Run = function(e, ...) for _, f in pairs(hooks[e] or {}) do f(...) end end, GetTable = function() return hooks end}
timer = {Create = function() end, Remove = function() end, Simple = function(_, f) f() end}
net = {Receive = function() end}
function CurTime() return NOW end
function RealTime() return NOW end
function FrameTime() return 1 / 120 end
function FrameNumber() return FRAME end
function SysTime() return os.clock() end
EYE = setmetatable({x = 0, y = -200, z = 60}, vm)
function EyePos() count("EyePos") return Vector(EYE.x, EYE.y, EYE.z) end
function EyeVector() count("EyeVector") return Vector(0, 1, -.2) end
function EyeAngles() return {Forward = function() return Vector(0, 1, 0) end, Right = function() return Vector(1, 0, 0) end, Up = function() return Vector(0, 0, 1) end} end
render = {GetViewSetup = function() count("GetViewSetup") return {fov = 90} end, SetMaterial = function() end}
DRAWN = 0
cam = {PushModelMatrix = function(m) for i = 1, 12 do assert(m[i] == m[i] and math.abs(m[i]) < 1e6, "a matrix with nonsense in it") end end, PopModelMatrix = function() end}
MESHES = 0
VERTICES, MOSTV = 0, 0 local begun, asked = 0, nil
mesh = setmetatable({Begin = function(m, _, k) begun, asked = VERTICES, type(m) == "table" and k or nil end, AdvanceVertex = function() VERTICES = VERTICES + 1 end,
    End = function() MOSTV = math.max(MOSTV, VERTICES - begun) end, Position = function(v) assert(v.x == v.x and v.y == v.y and v.z == v.z, "a vertex with nonsense in it") end}, {__index = function() return function() end end})
function Mesh() MESHES = MESHES + 1 return {Draw = function() DRAWN = DRAWN + 1 end, Destroy = function() end} end
function CreateMaterial() return {GetTexture = function() return {IsError = function() return false end, GetName = function() return "x" end} end, SetTexture = function() end} end
function Material() return {IsError = function() return true end} end
SOUNDS = {}
sound = {Play = function(name, pos, level, pitch, volume) SOUNDS[#SOUNDS + 1] = {name = name, t = NOW, pitch = pitch, volume = volume, z = pos.z} end}
LOOPS = 0
function CreateSound() LOOPS = LOOPS + 1 return {SetSoundLevel = function() end, PlayEx = function() end, Stop = function() LOOPS = LOOPS - 1 end, ChangeVolume = function(_, v) LOUDEST = math.max(LOUDEST or 0, v) end, ChangePitch = function() end} end
GROUND, TRACED = 0, 0
util = {TraceLine = function(t) TRACED = TRACED + 1 local r, z = t.output, GROUND r.Hit, r.StartSolid, r.HitSky = t.start.z > z and t.endpos.z <= z, t.start.z <= z, false r.HitPos, r.HitNormal = Vector(t.start.x, t.start.y, z), Vector(0, 0, 1) end,
    TraceHull = function(t)
        TRACED = TRACED + 1
        t.output.Hit = math.min(t.start.z,t.endpos.z) + t.mins.z <= GROUND
        t.output.StartSolid = t.start.z + t.mins.z <= GROUND
    end,
    NetworkStringToID = function() return 1 end, -- (water where RTX Water's planes are, as deep as one likes)
    PointContents = function(p)
        local floor = p.z < GROUND and CONTENTS_SOLID or 0
        for _, q in ipairs(RTXWater and RTXWater.Surface and RTXWater.Surface.planes or {}) do if p.z < q.z and RTXWater.Surface.PlaneContains(q, p.x, p.y) then return floor + 32 end end
        return floor
    end}
local me = {valid = true, Alive = function() return true end, ShouldDrawLocalPlayer = function() return true end} me.GetViewEntity = function() return me end
function LocalPlayer() return me end
function IsValid(e) count("IsValid") return e ~= nil and e ~= STUB and e.valid ~= false end

---------------------------------------------------------------- bodies
local em = {} em.__index = em
for _, n in ipairs {"IsDormant", "IsPlayer", "IsNPC", "IsNextBot", "IsVehicle", "IsScripted", "IsWeapon", "GetNoDraw"} do em[n] = function(s) count(n) return s[n .. "V"] or false end end
function em:IsRagdoll() return self.class == "prop_ragdoll" or self.class == "class C_ClientRagdoll" end
function em:Alive() return true end
function em:GetObserverMode() return 0 end
function em:GetClass() return self.class end
function em:GetModel() return self.model end
function em:GetMoveType() return self.moves or MOVETYPE_VPHYSICS end
function em:GetParent() return nil end
function em:EntIndex() return self.idx end
function em:GetPos() count("GetPos") return Vector(self.px, self.py, self.pz) end
function em:GetVelocity() return Vector() end
function em:WorldSpaceAABB() count("WorldSpaceAABB") local b = self:bounds() return Vector(b[1], b[2], b[3]), Vector(b[4], b[5], b[6]) end
function em:GetHitboxSet() return 0 end
function em:GetHitBoxCount() return #self.boxes end
function em:GetHitBoxBone(i) return i end
function em:GetHitBoxBounds(i) local b = self.boxes[i + 1] return Vector(b[1], b[2], b[3]), Vector(b[4], b[5], b[6]) end
function em:GetBoneName(i) return "ValveBiped.Bip01_" .. (self.names and self.names[i + 1] or "Bone") end
function em:GetBoneMatrix(i) count("GetBoneMatrix") return matrix({unpack(self.mats[i + 1])}) end
function em:SetupBones() end
function em:GetBoneSurfaceProp() return "flesh" end
function em:GetWorldTransformMatrix() count("GetWorldTransformMatrix") return matrix({unpack(self.mats[1])}) end
function em:OBBMins() local b = self.boxes[1] return Vector(b[1], b[2], b[3]) end
function em:OBBMaxs() local b = self.boxes[1] return Vector(b[4], b[5], b[6]) end
function em:ShouldDrawLocalPlayer() return true end
function em:bounds()
    local x0, y0, z0, x1, y1, z1 = 1e9, 1e9, 1e9, -1e9, -1e9, -1e9
    for i, b in ipairs(self.boxes) do
        local m = self.mats[i]
        for k = 0, 7 do
            local x, y, z = k % 2 == 0 and b[1] or b[4], math.floor(k / 2) % 2 == 0 and b[2] or b[5], k < 4 and b[3] or b[6]
            local wx, wy, wz = m[1] * x + m[2] * y + m[3] * z + m[4], m[5] * x + m[6] * y + m[7] * z + m[8], m[9] * x + m[10] * y + m[11] * z + m[12]
            x0, x1, y0, y1, z0, z1 = math.min(x0, wx), math.max(x1, wx), math.min(y0, wy), math.max(y1, wy), math.min(z0, wz), math.max(z1, wz)
        end
    end
    return {x0, y0, z0, x1, y1, z1}
end
ENTS = {}
ents = {GetAll = function() return ENTS end, CreateClientProp = function(model)
    count("CreateClientProp")
    local e for _, x in ipairs(ENTS) do if x.model == model then e = x end end
    local b, v = e.boxes[1], {}
    for k = 0, 7 do v[k + 1] = {pos = {x = k % 2 == 0 and b[1] or b[4], y = math.floor(k / 2) % 2 == 0 and b[2] or b[5], z = k < 4 and b[3] or b[6]}} end
    local soup = {v[1], v[3], v[2], v[1], v[4], v[3], v[5], v[6], v[7], v[5], v[7], v[8]}
    return {Spawn = function() end, Remove = function() end, GetPhysicsObject = function() return {GetMeshConvexes = function() return {soup} end} end}
end}
-- the 18 hitboxes of an imported character, on its back along x; offsets from the pelvis
local PARTS = {{"Pelvis", 0, 0, 0, -5, -5, -4, 5, 5, 4}, {"Spine1", 8, 0, 0, -3, -3.4, -3, 6, 3.4, 3.5}, {"Spine4", 16, 0, 0, -3, -4, -3.7, 6, 4, 4}, {"Head1", 27, 0, 0, -2, -3.8, -3.5, 8, 3.8, 5.5}}
for _, s in ipairs {-1, 1} do
    local side = s < 0 and "R_" or "L_"
    for _, p in ipairs {{"Clavicle", 18, 3, 0, -1.5, -2, -1.5, 1.5, 2, 1.5}, {"UpperArm", 18, 10, 0, -1.3, -5, -1.2, 1.3, 5, 1.4}, {"Forearm", 18, 19, 0, -1, -4.5, -1, 1, 4.5, 1},
        {"Hand", 18, 26, 0, -1.4, -2.7, -1, .4, 2.7, 1.6}, {"Thigh", -11, 4, 0, -9.5, -2.7, -3, 9.5, 2.7, 3}, {"Calf", -29, 4, 0, -8.8, -2, -1.7, 8.8, 2, 1.7}, {"Foot", -40, 4, 1, -3, -1.5, -2, 3, 1.5, 5}} do
        PARTS[#PARTS + 1] = {side .. p[1], p[2], s * p[3], p[4], p[5], p[6], p[7], p[8], p[9], p[10]}
    end
end
local next_index = 5
function Ragdoll(class)
    next_index = next_index + 1
    local e = setmetatable({idx = class and -1 or next_index, class = class or "prop_ragdoll", model = "models/mmd/x.mdl", boxes = {}, names = {}, mats = {}, limb = {}, px = 0, py = 0, pz = 0}, em)
    for i, p in ipairs(PARTS) do e.boxes[i] = {p[5], p[6], p[7], p[8], p[9], p[10]} e.names[i] = p[1] end
    -- standing: upright, else on its back; pitch tilts it, limbs may be lifted by name
    function e:place(x, y, z, pitch, yaw)
        self.px, self.py, self.pz = x, y, z
        local cp, sp, cy, sy = math.cos(pitch or 0), math.sin(pitch or 0), math.cos(yaw or 0), math.sin(yaw or 0)
        for i, p in ipairs(PARTS) do
            local lift = self.limb[p[1]] or self.limb[p[1]:sub(3)] or 0
            local ox, oz = p[2] * cp - (p[4] + lift) * sp, p[2] * sp + (p[4] + lift) * cp
            self.mats[i] = {cp * cy, -sy, -sp * cy, x + ox * cy - p[3] * sy, cp * sy, cy, -sp * sy, y + ox * sy + p[3] * cy, sp, 0, cp, z + oz}
        end
    end
    ENTS[#ENTS + 1] = e
    return e
end
function Thing(w, l, h, class, model)
    next_index = next_index + 1
    local e = setmetatable({idx = next_index, class = class or "prop_physics", model = model or string.format("models/box%gx%gx%g.mdl", w, l, h), boxes = {{-w / 2, -l / 2, -h / 2, w / 2, l / 2, h / 2}}, mats = {}, px = 0, py = 0, pz = 0}, em)
    function e:place(x, y, z, yaw)
        self.px, self.py, self.pz = x, y, z
        local c, s = math.cos(yaw or 0), math.sin(yaw or 0)
        self.mats[1] = {c, -s, 0, x, s, c, 0, y, 0, 0, 1, z}
    end
    ENTS[#ENTS + 1] = e
    return e
end

---------------------------------------------------------------- the native core, as Lua sees it
IMPULSES, BODIES, DROPS, CLOUDS, FEET, UPDATES, FLUSHES, SPRAY = {}, nil, {}, {}, {}, 0, 0, nil
function Core(version)
    RTXWaterNative = {MaxDetail = 32, MaxTiles = 1048576, Version = 5, SetWaves = function() end, SetShape = function(_, p) assert(#p >= 1) end, ClearRipples = function() end, Shutdown = function() end,
        SetMaterial = function() end, Init = function() return true end, SetSurface = function() return 4096 end,
        Stats = function() return {rendererKnowsWet = LIT == true, bodies = 0, pendingDestroys = 0, jobsRun = 0, jobsQueued = 0} end, SetCameraInWater = function(v) CAMERA = v end,
        Flush = function() FLUSHES = FLUSHES + 1 return REFUSE ~= true, true end,
        AddImpulse = function(p, x, y, d, r) assert(p == 1 and x == x and y == y and math.abs(d) < 200 and r > 0 and r < 512, "a refused impulse") IMPULSES[#IMPULSES + 1] = {t = NOW, x = x, y = y, d = d, r = r} end,
        SetBodies = function(_, list) BODIES = #list SENT = list for _, e in ipairs(list) do assert(#e >= (version and 2 or 3), "an entry the core refuses") end end,
        Update = function() UPDATES = UPDATES + 1 return 0, 0, 0, false end}
    if version then
        local n = RTXWaterNative
        n.Version, n.Can = 6, {BodyWater = 1, Heights = 1, Drops = 1, Burst = 1, BodySpray = 2, Clouds = 1, Runoff = 1, Foam = 1, Rest = 1, Wet = 2}
        n.SetSpray = function(t) SPRAY = t end
        n.Drops = function(plane, flat, k)
            assert(plane == 1 and k >= 1 and k <= 512 and #flat >= 8 * k, "a refused call of Drops")
            for i = 0, k - 1 do DROPS[#DROPS + 1] = {x = flat[i * 8 + 1], y = flat[i * 8 + 2], z = flat[i * 8 + 3], vz = flat[i * 8 + 6], r = flat[i * 8 + 7], kind = flat[i * 8 + 8], t = NOW} end
            return k
        end
        n.Clouds = function(plane, flat, k)
            assert(plane == 1 and k >= 1 and k <= 64 and #flat >= 16 * k, "a refused call of Clouds")
            for i = 0, k - 1 do
                local c = {t = NOW}
                for q = 1, 16 do local v = flat[i * 16 + q] assert(type(v) == "number" and v == v and math.abs(v) < 1e5, "a cloud with nonsense in it") c[q] = v end
                assert(c[1] >= 1 and c[1] <= 6 and c[7] > 0 and c[13] > 0 and c[14] > 0, "a cloud the core leaves out")
                CLOUDS[#CLOUDS + 1] = c
            end
            return k
        end
        n.Runoff = function(plane, now, flat, k)
            assert(plane == 1 and now == NOW and k >= 1 and k <= 64 and #flat >= 9 * k, "a refused call of Runoff")
            for i = 0, k - 1 do
                local f = {t = NOW}
                for q = 1, 9 do local v = flat[i * 9 + q] assert(type(v) == "number" and v == v and math.abs(v) < 16777216, "a string with nonsense in it") f[q] = v end
                FEET[#FEET + 1] = f
            end
            return k
        end
        n.Wet = function(flat, k, zones, m)
            WETS = (WETS or 0) + 1 WET, ZONES = {}, {} local places, N = {}, zones and 19 or 18
            assert(k >= 0 and k <= 32 and #flat >= N * k and (m or 0) <= 256, "a refused call of Wet") assert((zones ~= nil) == (n.Can.Wet == 2), "zones for a core that knows none, or none for one that does")
            for i = 0, k - 1 do
                local t = {} for q = 1, N do local v = flat[i * N + q] assert(type(v) == "number" and v == v and math.abs(v) <= 16777216, "a thing with nonsense in it") t[q] = v end
                assert(t[1] >= 1 and t[1] <= 32 and t[1] % 1 == 0 and not places[t[1]], "a place twice") places[t[1]] = {} assert(t[6] > 0 and t[6] <= 4096, "its ball") assert(t[15] >= 0 and t[15] <= 1 and t[16] >= 0 and t[16] <= 1 and t[17] >= 0 and t[17] <= 1, "how wet")
                WET[#WET + 1] = t
            end
            for i = 0, (m or 0) - 1 do
                local z = {} for q = 1, 17 do local v = zones[i * 17 + q] assert(type(v) == "number" and v == v and math.abs(v) <= 1e6, "a zone with nonsense in it") z[q] = v end
                local on = places[z[1]] assert(on, "a zone of nothing") on[#on + 1] = z assert(#on <= 16, "too many zones of one thing") assert((z[2] == 0 or z[2] == 1) and z[9] > 0 and z[14] >= 0, "a zone")
                for _, q in ipairs {10, 11, 12, 13} do assert(z[q] >= 0 and z[q] <= 1, "a zone's share") end assert(z[12] < z[13], "a zone without length") assert(z[15] ^ 2 + z[16] ^ 2 + z[17] ^ 2 < 1.7, "its side") ZONES[#ZONES + 1] = z
            end
            return NOWET == true and 0 or k
        end
        n.Burst = function(_, t) BURSTS = (BURSTS or 0) + 1 assert(t.length > 0 and t.width > 0 and t.speed > 0) return 10 end
        n.BodyWater = function(out) return out, 0 end
        n.Heights = function(_, xy, out) for i = 1, #xy / 2 do out[i] = 0 end return #xy / 2 end
        n.Rest = function() return true end
    end
end

RTXWater = {}
for _, f in ipairs {"cl_data", "cl_core", "cl_options", "cl_surface", "cl_ripples", "cl_bodies", "cl_contacts", "cl_splash", "cl_clouds", "cl_white", "cl_mist", "cl_prints", "cl_runoff", "cl_wet", "cl_reach", "cl_lens", "cl_under", "cl_ride", "cl_sounds", "cl_native"} do dofile(dir .. "/" .. f .. ".lua") end
local W = RTXWater
local plane = {z = 0, index = 1, bounds = {-2048, -2048, 2048, 2048}, polys = {{-2048, -2048, 2048, -2048, 2048, 2048, -2048, 2048}}, grid = {}}
for gx = -2, 1 do for gy = -2, 1 do plane.grid[W.Surface.tileKey(gx, gy)] = plane.polys end end
W.Surface.planes, W.Surface.built, W.Surface.repeatUnits = {plane}, true, 256
local function configure(o)
    local s = {native = true, interaction = true, interactionStrength = 1, reach = 1, quality = 4, bullets = true, splashes = true, splashStrength = 1, splashDrops = 200, splashRandom = .5, type = "clear"}
    for k, v in pairs(o or {}) do s[k] = v end
    W.state, W.running, W.Native.ok = s, true, s.native
    W.Ripples.Configure(s) W.Splash.Configure(s)
end
math.randomseed(7)
-- Time goes on in frames of 1/120 s; pose(t) moves what there is.
local nextScan = 0
local function run(seconds, pose, each)
    local t0 = NOW
    while NOW - t0 < seconds - 1e-9 do
        NOW, FRAME = NOW + 1 / 120, FRAME + 1
        if pose then pose(NOW - t0) end
        if NOW >= nextScan then nextScan = NOW + .05 W.Ripples.Scan() end
        W.Ripples.Update()
        if not W.Ripples.resting then W.Splash.Draw() end
        if W.Prints.count > 0 then W.Prints.Draw() end
        if W.Lens.Busy() then W.Lens.Draw() end
        W.Native.Frame()
        for _, f in pairs(hooks.Think or {}) do f() end
        if each then each(NOW - t0) end
    end
end
local EVENTS = {}
local function listen() hook.Add("RTXWater_Contact", "test", function(ent, what, pos, speed, area, part) EVENTS[#EVENTS + 1] = {t = NOW, what = what, speed = speed, area = area, part = part, z = pos.z} end) end
local function happened(what) local n = 0 for _, e in ipairs(EVENTS) do if e.what == what then n = n + 1 end end return n end
local function heard(piece) local n = 0 for _, s in ipairs(SOUNDS) do if s.name:find(piece, 1, true) then n = n + 1 end end return n end

local S = {}
-- A body falls flat into the lake from 200 units, floats with moving arms, and is lifted out.
local function fall(e, o)
    local z, v, start = o and o.from or 200, 0, NOW
    run(o and o.seconds or 3.5, function(t)
        if z > 2 or v < -60 then
            v = v - 600 / 120
            if z < 2 then v = v * .86 + 40 end
        else v = v + (-6 * v - 60 * (z + 1)) / 120 end
        z = z + v / 120
        e:place(0, 0, z, 0, 0)
    end)
    return z
end
S.fall = function()
    Core() configure() listen() local e = Ragdoll() e:place(0, 0, 200) W.Ripples.Start()
    fall(e)
    say("events", happened("in"), happened("slap"), happened("under"), "impulses", #IMPULSES, "sounds", #SOUNDS, "clouds", #CLOUDS)
    eq(happened("in"), 1, "it goes in once")
    within(happened("slap"), 1, 8, "the parts that slap together are one hit")
    local big = 0 for _, i in ipairs(IMPULSES) do if i.r > 5 then big = big + 1 end end
    within(big, 1, 24, "waves of the hit (the drops' rings are small)")
    assert(heard("water_splash") >= 1 or heard("splash") >= 1, "a body that falls flat is heard")
    within(heard("rain_drip"), 2, 8, "what was thrown up patters back")
    local fastest = 0 for _, x in ipairs(EVENTS) do if x.what == "slap" then fastest = math.max(fastest, x.speed) end end
    within(fastest, 380, 560, "as fast as it fell")
    eq(W.Mist.Busy(), false, "the mist has gone") eq(#CLOUDS + #DROPS + #FEET, 0, "nothing flies with a core that cannot")
    -- a renderer that cannot light sprites (the core knows): no mist, it would be black; the player's option for it is never touched
    RemixConfig = {SetConfigVariable = function() error("an option of the player's is set") end}
    Core(6) W.Mist.ready = nil configure() W.Mist.Blast(plane, 0, 0, 1) eq(W.Mist.Busy(), false, "mist without light")
    LIT = true W.Mist.ready = nil configure() W.Mist.Blast(plane, 0, 0, 1) eq(W.Mist.Busy(), true, "mist with light")
    -- nor while the player has the light on sprites switched off: gone at once, and back with it
    local lit = CreateClientConVar("nativeloader_lit_smoke", "1") configure() eq(W.Mist.Busy(), true, "his light is on") lit:SetString("0") configure() eq(W.Mist.Busy(), false, "his light goes out")
    W.Mist.Blast(plane, 0, 0, 1) eq(W.Mist.Busy(), false, "no black mist") lit:SetString("1") configure() W.Mist.Blast(plane, 0, 0, 1) eq(W.Mist.Busy(), true, "and back")
end
-- A hand, then a foot, set down slowly: small, but there. A torso as slow is not.
S.light = function()
    Core() configure() listen() local e = Ragdoll() e:place(0, 0, 12) W.Ripples.Start()
    run(.5, function() e:place(0, 0, 12) end)
    run(1, function(t) e.limb.L_Hand = -math.min(t, .55) * 30 e:place(0, 0, 12) end)
    within(happened("slap"), 1, 1, "a hand set down at 30 units a second")
    EVENTS = {} e.limb = {} e:place(0, 0, 12)
    run(1.2, function(t) e:place(0, 0, 12 - math.min(t, .55) * 30) end)
    for _, x in ipairs(EVENTS) do assert(x.what ~= "slap" or x.area < 60, "a trunk that sinks in at 30 units a second makes no splash") end
end
-- Lifted slowly it slaps nothing. In the first seconds the water runs off it in strings, which hang on the body wherever it goes, many, then
-- few, then none; and it drips from its own parts for a quarter of a minute.
S.drips = function()
    Core(6) configure() local e = Ragdoll() e:place(0, 0, -3) W.Ripples.Start()
    run(1, function() e:place(0, 0, -3) end)
    DROPS, FEET, CLOUDS = {}, {}, {}
    local z, x, out = -3, 0, 0
    run(22, function(t) z = -3 + math.min(t, 6) * 10 x = t > 1 and math.min(t - 1, 2) * 40 or 0 e:place(x, 0, z) out = NOW end)
    eq(#CLOUDS, 0, "nothing is thrown by a slow lift")
    -- the strings
    local strings, n, last, at, most = {}, 0, 0, {}, 0
    for _, f in ipairs(FEET) do
        local r = strings[f[1]]
        if not r then r = {f} n = n + 1 strings[f[1]] = r else
            local p = r[#r] local dt = f.t - p.t
            assert(dt > 0 and dt < .05, "a string says where it is at each sample")
            within(math.sqrt((p[2] + f[5] * dt - f[2]) ^ 2 + (p[3] + f[6] * dt - f[3]) ^ 2 + (p[4] + f[7] * dt - f[4]) ^ 2), 0, .05, "and moves as it says")
            r[#r + 1] = f
        end
        last = math.max(last, f.t) at[f.t] = (at[f.t] or 0) + 1 most = math.max(most, at[f.t])
        within(f[8], .02, .36, "its radius") within(f[4], 0, 64, "it hangs on the body") assert(f[9] <= -1e5, "over water: no floor")
    end
    local early, late = 0, 0
    for _, r in pairs(strings) do if r[1].t - 101 < 3 then early = early + 1 else late = late + 1 end end
    say("strings", n, "at once", most, "in the first 3 s", early, "later", late, "the last at", last - 101)
    within(n, 18, 130, "strings of water off a body lifted at 10 units a second") within(most, 4, 26, "at once")
    -- (its last part comes out after 1.5 s; four and a half later nothing runs any more)
    within(last - 101, 3, 9.5, "the last of them")
    local first, later = 0, 0
    for _, d in ipairs(DROPS) do
        assert(d.kind == 2 or d.kind == 1, "a drip is told as one, some white")
        if d.t - 101 < 8 then first = first + 1 elseif d.t - 101 > 12 then later = later + 1 end
        assert(d.z > 0 and d.z < 64, "drips start on the body") assert(d.x > -50 and d.x < 130 and math.abs(d.y) < 32, "and not beside it")
    end
    say("drips", #DROPS, "in the first 8 s", first, "after 12 s", later)
    within(#DROPS, 40, 300, "drips of a body")
    assert(first > later * 2 and later > 0, "many, then few")
    local w = W.Wet(e)
    assert(w and w.amount > .5 and w.share == 0, "it is still wet")
    -- dry in the end, and then it costs nothing
    run(110, function() e:place(80, 0, 57) end)
    eq(W.Wet(e), nil, "dry after a minute and a half")
end
-- Who is lifted out upright sheds the water at the feet and the hands: it runs on down the legs before it lets go, and does not fall from
-- the hips, inside the clothes.
S.hang = function()
    Core(6) configure() local e = Ragdoll() local up = math.pi / 2 e:place(0, 0, -30, up) W.Ripples.Start() run(1.5, function() e:place(0, 0, -30, up) end) run(1.7, function(t) e:place(0, 0, -30 + math.min(t / 1.6, 1) * 90, up) end)
    DROPS, FEET = {}, {} run(4, function() e:place(0, 0, 60, up) end)
    local seen, n, right = {}, 0, 0
    for _, f in ipairs(FEET) do if not seen[f[1]] then seen[f[1]] = true n = n + 1 if f[4] < 26 or math.abs(f[3]) > 14 then right = right + 1 end end end
    say("strings", n, "of them at the feet and the hands", right) within(n, 20, 120, "strings") assert(right / n > .66, "of them at the feet and the hands: " .. right / n)
end
-- A grenade whose sound nobody hears (another add-on answers for it first) is a blast all the same, once; one that is heard is not two.
S.unheard = function()
    Core(6) configure() W.Ripples.Start() local blasts = 0 local was = W.Ripples.Blast W.Ripples.Blast = function(...) blasts = blasts + 1 return was(...) end
    local function thrown(class, z, heard) local g = Thing(4, 4, 6, class, "models/weapons/w_grenade.mdl") g:place(300 * blasts, 50, z) run(.1) if heard then W.Sounds.Heard({SoundName = "weapons/explode3.wav", Pos = Vector(300 * blasts - 20, 52, z)}) end
        local n = blasts hook.Run("EntityRemoved", g) g.valid = false run(1) return blasts - n end
    eq(thrown("npc_grenade_frag", -20), 1, "a grenade in the water") eq(thrown("npc_grenade_frag", 900), 0, "one high over it") local n = blasts eq(thrown("npc_grenade_frag", -20, true), 0, "one that was heard") eq(blasts, n + 1, "is one") eq(thrown("prop_physics", -20), 0, "a thing that goes")
    W.Ripples.Blast = was
end
-- The engine's render queue refuses for a picture or two: nothing happens. It stays so: the core stops, and goes on when the queue does.
S.refused = function()
    Core(6) configure() W.Ripples.Start() W.running = true run(1) local refreshed = 0 local was = W.ScheduleRefresh W.ScheduleRefresh = function() refreshed = refreshed + 1 end
    local e = Ragdoll() e:place(0, 0, -3) hook.Run("OnEntityCreated", e) local function go(s) run(s, function(t) e:place(20 * math.sin(4 * t), 0, -3) end) end go(.5)
    W.Native.ok = true REFUSE = true go(1) eq(W.Native.ok, true, "a moment is nothing") REFUSE = nil go(1) REFUSE = true go(2) eq(W.Native.ok, true, "nor are two") go(2) eq(W.Native.ok, false, "it stays so") eq(refreshed, 1, "RTX Water goes on without it")
    REFUSE = nil W.Native.tried = true local again = hooks.PreDrawTranslucentRenderables and hooks.PreDrawTranslucentRenderables.RTXWater_NativeStop if again then again(false, false) eq(W.Native.ok, true, "and takes it back") eq(refreshed, 2, "...") end W.ScheduleRefresh = was
end
-- A body held with its calves at the surface bobs a little, and its own small waves run under it: no splash.
S.bob = function()
    Core(6) configure() listen() local e = Ragdoll() e:place(0, 0, 18) W.Ripples.Start()
    RTXWaterNative.BodyWater = function(out)
        local n = 0 for _, b in ipairs(SENT or {}) do local o = n * 9 out[o + 1], out[o + 2], out[o + 3], out[o + 4] = b[1], 1, 1.5 * math.sin(40 * NOW), 420 * math.sin(33 * NOW) for q = 5, 9 do out[o + q] = 0 end n = n + 1 end
        return out, n
    end
    run(1, function(t) e:place(0, 0, 18 - 15 * t) end) run(.5, function() e:place(0, 0, 3) end) CLOUDS, EVENTS = {}, {}
    run(4, function(t) e:place(0, 0, 3 + math.sin(6 * t)) end)
    for _, x in ipairs(EVENTS) do assert(x.what ~= "slap" or x.speed < 60, "a hit of its own waves: " .. tostring(x.speed)) end
    within(#CLOUDS, 0, 3, "white water off a body that bobs")
end
-- Over land a string knows the floor under it, and the floor gets wet.
S.ashore = function()
    Core(6) configure() local e = Ragdoll() e:place(0, 0, -3) W.Ripples.Start()
    run(1, function() e:place(0, 0, -3) end)
    local wide = plane.bounds[3] plane.bounds[3] = 60 plane.grid = {} for gx = -2, -1 do for gy = -2, 1 do plane.grid[W.Surface.tileKey(gx, gy)] = plane.polys end end
    local contains = W.Surface.PlaneContains W.Surface.PlaneContains = function(p, x, y) return x < 60 and contains(p, x, y) or false end
    GROUND = -8 FEET = {}
    run(2.5, function(t) e:place(math.min(t * 90, 180), 0, -3 + math.min(t * 40, 40)) end)
    local dry = 0 for _, f in ipairs(FEET) do if f[2] > 62 then if f[9] == GROUND then dry = dry + 1 end end end
    assert(dry > 10, "strings over land know its height: " .. dry) assert(W.Prints.count > 0, "and it gets wet")
    W.Surface.PlaneContains, plane.bounds[3] = contains, wide
end
-- Nothing near water: no body is read, nothing is made, the core is not called.
S.idle = function()
    Core() configure()
    for i = 1, 200 do local p = Thing(20, 20, 20) p:place(-900 + i % 20 * 90, -900 + math.floor(i / 20) * 180, 120) end
    W.Ripples.Start()
    run(6)
    assert(W.Ripples.resting, "RTX Water rests")
    CALLS, UPDATES, FLUSHES, BODIES = {}, 0, 0, nil
    collectgarbage() collectgarbage("stop") local before = collectgarbage("count")
    run(2)
    local kb = (collectgarbage("count") - before) / 240 collectgarbage("restart")
    say("a frame: ", kb, "KB; calls:", CALLS.WorldSpaceAABB, CALLS.GetPos, UPDATES, FLUSHES)
    eq(UPDATES, 0, "calls of Update at rest") eq(FLUSHES, 0, "calls of Flush at rest") eq(BODIES, nil, "calls of SetBodies at rest")
    eq(CALLS.GetWorldTransformMatrix, nil, "matrices read at rest")
    within((CALLS.WorldSpaceAABB or 0) / 240, 0, 7, "boxes read in a frame, 200 things 110 units over the water")
end
-- A thing that floats still is read a few times a second, and its entry for the core used again.
S.still = function()
    Core() configure() local p = Thing(40, 40, 40) p:place(0, 0, -2) W.Ripples.Start()
    run(3)
    CALLS = {}
    run(2)
    within(CALLS.GetWorldTransformMatrix or 0, 10, 40, "looks at a still crate in two seconds")
    eq(BODIES, 1, "the core still has it")
    CALLS = {}
    run(1, function(t) p:place(0, 0, -2 + 3 * math.sin(6 * t)) end)
    within(CALLS.GetWorldTransformMatrix or 0, 50, 70, "samples of one that moves, in a second")
end
-- Every kind that can fall into water does something: the client's own corpses, broken pieces, grenades.
S.kinds = function()
    Core() configure() listen()
    local things = {Ragdoll("class C_ClientRagdoll"), Thing(10, 6, 4, "class C_PhysPropClientside"), Thing(4, 4, 6, "npc_grenade_frag"), Thing(40, 40, 40), Thing(12, 8, 6, "item_healthkit")}
    things[3].moves, things[2].idx = MOVETYPE_FLYGRAVITY, -1
    for i, e in ipairs(things) do e:place(i * 150 - 450, 0, 120) end
    W.Ripples.Start()
    local z, v = 120, 0
    run(1.2, function() v = v - 5 z = z + v / 120 for i, e in ipairs(things) do e:place(i * 150 - 450, 0, z) end end)
    eq(happened("in"), #things, "all of them go in: " .. table.concat((function() local t = {} for _, e in ipairs(EVENTS) do t[#t + 1] = e.what .. string.format(" %.0f %.0f", e.speed, e.area) end return t end)(), ", "))
    -- what nobody sees does nothing
    EVENTS = {} local ghost = Thing(30, 30, 30) ghost.GetNoDrawV = true ghost:place(0, 300, 100) W.Ripples.Start()
    z, v = 100, 0
    run(1, function() v = v - 5 z = z + v / 120 ghost:place(0, 300, z) end)
    for _, x in ipairs(EVENTS) do assert(math.abs(x.area - 900) > 1, "a helper nobody sees splashes") end
end
-- Something thrown in fast from where it was just made: its first looks tell nothing of its speed.
S.thrown = function()
    Core() configure() listen() W.Ripples.Start() run(5)
    local p = Thing(40, 40, 40) p:place(0, 0, 200) hook.Run("OnEntityCreated", p)
    local z, v = 200, -380
    run(1, function() v = v - 5 if z > -30 then z = z + v / 120 end p:place(0, 0, z) end)
    eq(happened("in"), 1, "it goes in") within(happened("slap"), 1, 2, "with a slap") assert(EVENTS[1].speed > 400, "as fast as it was")
end
-- What is held or lies still over the water, or floats in it, and is thrown in or torn out: as fast as it may be, the water notices. (Tries at
-- several moments of the clock, for looks and samples have their own.)
S.flung = function()
    Core(6) configure() RTXWaterNative.Foam = function() return true end W.Ripples.Start()
    local function try(label, make, rest, from, speed, up)
        local missed = 0
        for k = 1, 12 do
            local e = make() local x, z = 0, from
            e:place(x, 0, z, .4) hook.Run("OnEntityCreated", e)
            run(1.1 + k * .047, function(t) if not rest then z = from + 3 * math.sin(4 * t) end e:place(x, 0, z, .4) end)
            IMPULSES = {} local v = 0
            run(1, function(t)
                if up then z = math.min(z + speed / 120, 140)
                else
                    if t < .1 then v = v - speed / 12 elseif z > 0 then v = v - 5 end
                    if z < 0 then v = v * .85 end
                    x, z = x - v * .6 / 120, z + v / 120
                end
                e:place(x, 0, z, .4)
            end)
            local seen = false for _, i in ipairs(IMPULSES) do if i.r > 5 and (i.d < 0) == (up == true) then seen = true end end
            if not seen then missed = missed + 1 end
            e.valid = false hook.Run("EntityRemoved", e) ENTS = {} run(3.5)
        end
        eq(missed, 0, label .. " at " .. speed .. ", tries without a wave")
    end
    local crate, body = function() return Thing(40, 40, 40) end, function() return Ragdoll() end
    for _, speed in ipairs {700, 1400, 3000} do
        try("a crate thrown down from 60 units", crate, false, 60, speed) try("a body thrown down from 150 units", body, false, 150, speed)
        try("a crate afloat, torn out", crate, true, -8, speed, true) try("a body afloat, torn out", body, true, -2, speed, true)
    end
end
-- Whoever passes a raised basin on the dry floor beside it is not in its water, nor wet, and makes no spray.
S.beside = function()
    Core(6) configure() listen() RTXWaterNative.Foam = function() return true end
    local G, key = W.Surface.GRID, W.Surface.tileKey
    local basin = {z = 0, index = 1, polys = {{0, -400, 200, -400, 200, 400, 0, 400}}, bounds = {0, -400, 200, 400}, grid = {}}
    for gx = 0, math.floor(200 / G) do for gy = math.floor(-400 / G), math.floor(400 / G) do basin.grid[key(gx, gy)] = basin.polys end end
    W.Surface.planes = {basin} GROUND = -36
    local e = Ragdoll("npc_citizen") e.IsNPCV = true
    local function pose(t) e:place(-16, -380 + 200 * t, 9, math.pi / 2, 0) end
    pose(0) W.Ripples.Start() run(3.5, pose)
    assert(e:bounds() ~= nil) eq(#EVENTS, 0, "events beside the basin") eq(#CLOUDS, 0, "spray out of the dry floor") eq(W.Wet(e), nil, "wet") eq(W.Prints.count, 0, "wet soles")
end
-- All water of one height is one plane: ponds far away at nearly the same height do not keep a pool from noticing anybody.
S.ponds = function()
    Core(6) configure() RTXWaterNative.Foam = function() return true end RTXWaterNative.AddImpulse = function(p, x, y, d, r) IMPULSES[#IMPULSES + 1] = {p = p} end
    local far = {z = -10, index = 2, polys = {{-6000, -6000, -5000, -6000, -5000, -5000, -6000, -5000}, {5000, 5000, 6000, 5000, 6000, 6000, 5000, 6000}}, bounds = {-6000, -6000, 6000, 6000}, grid = {}}
    W.Surface.planes = {far, plane}
    local e = Ragdoll("npc_citizen") e.IsNPCV = true e:place(0, 0, 0, math.pi / 2) W.Ripples.Start()
    run(1.5, function(t) e:place(60 * t, 0, 0, math.pi / 2) end)
    eq(BODIES, 1, "the pool's water has the body") assert(W.Wet(e) and W.Wet(e).share > 0, "and it is in it")
end
-- One hit is one hit however many bodies there are, and each throws no more than its share.
S.many = function()
    Core(6) configure()
    local all = {} for i = 1, 5 do all[i] = Ragdoll() all[i]:place(i * 160 - 480, 0, 200) end
    W.Ripples.Start()
    local z, v = 200, 0
    run(2, function() v = v - 5 if z < 0 then v = v * .85 + 20 end z = z + v / 120 for i, e in ipairs(all) do e:place(i * 160 - 480 + i, 0, z) end end)
    local thrown = 0 for _, c in ipairs(CLOUDS) do if c[1] <= 3 then thrown = thrown + 1 end end
    say("clouds", #CLOUDS, "thrown up", thrown, "drops", #DROPS, "sounds", #SOUNDS)
    within(thrown, 40, 5 * 40, "clouds of five bodies")
    local per = {} for _, s in ipairs(SOUNDS) do local k = math.floor(s.t / .1) per[k] = (per[k] or 0) + 1 assert(per[k] <= 21, "too many sounds in a tenth of a second") end
end
-- With a core that throws the water of bodies itself Lua throws none of it, only the drips and the white part.
S.core = function()
    Core(6) configure() local e = Ragdoll() e:place(0, 0, 200) W.Ripples.Start()
    eq(SPRAY.bodies, true, "the core is told to") eq(SPRAY.strength, 1, "with the player's strength")
    fall(e, {seconds = 2})
    within(#CLOUDS, 12, 60, "white water of a flat fall")
    for _, d in ipairs(DROPS) do assert(d.kind > 0, "only drips are handed over") end
    configure({splashes = false}) eq(SPRAY.strength, 0, "splashes off: none")
    -- one whose clear water still looks like glass throws none at all, and neither does Lua
    Core(6) RTXWaterNative.Can.BodySpray = 1 configure() eq(SPRAY.strength, 0, "an older core") eq(SPRAY.bodies, false, "throws nothing")
    CLOUDS, DROPS, FEET = {}, {}, {} fall(e) run(1, function(t) e:place(0, 0, 40 * t) end) eq(#CLOUDS + #DROPS + #FEET, 0, "nor does Lua")
end
-- Without a core that can, the white clouds are drawn from Lua: bounded, made ahead, and given back when a core comes.
S.clouds = function()
    Core(6) RTXWaterNative.Can.BodySpray = 1 configure() local e = Ragdoll() e:place(0, 0, 200) W.Ripples.Start() for _ = 1, 400 do W.Clouds.Prepare() end
    eq(W.Clouds.ready, true, "all made") local ahead, most = MESHES, 0 within(ahead, 400, 640, "meshes made ahead")
    local z, v = 200, 0 run(2.5, function() v = v - 5 if z < 0 then v = v * .85 + 20 end z = z + v / 120 e:place(0, 0, z) end, function() most = math.max(most, #W.Clouds.list) end)
    within(most, 10, 56, "clouds at once") assert(DRAWN > 200, "drawn") within(MESHES - ahead, 0, 60, "made in the frames") run(8) eq(#W.Clouds.list, 0, "all down again") e.valid = false hook.Run("EntityRemoved", e) run(5) assert(W.Ripples.resting, "and at rest")
    RTXWaterNative.Can.BodySpray = 2 configure() eq(next(W.Clouds.meshes), nil, "given back")
end
-- No native core at all (a module refused, or none for this game's build): Lua makes the waves by itself; nothing flies.
S.lua = function()
    configure({native = false}) listen() local e = Ragdoll() e:place(0, 0, 200) W.Ripples.Start()
    local z = 200 local v = 0
    run(2, function() if z > 2 or v < -60 then v = v - 5 if z < 2 then v = v * .86 + 40 end else v = v + (-6 * v - 60 * (z + 1)) / 120 end z = z + v / 120 e:place(0, 0, z) end)
    say("rings", W.Ripples.Count(), "wave tiles", W.Ripples.stats.tiles)
    within(happened("slap"), 1, 8, "slaps") assert(W.Ripples.Count() > 0, "waves of Lua's own") assert(#SOUNDS > 0, "it is heard")
    run(1, function(t) e:place(0, 0, z + 90 * t) end) run(12) eq(LOOPS, 0, "loops end")
    e.valid = false hook.Run("EntityRemoved", e) run(12) assert(W.Ripples.resting, "it rests too")
end
S.off = function()
    Core(6) configure({splashes = false}) local e = Ragdoll() e:place(0, 0, 200) W.Ripples.Start()
    fall(e) run(1)
    eq(#CLOUDS, 0, "white water with splashes off") eq(#DROPS + #FEET, 0, "drops with splashes off") eq(DRAWN, 0, "draws")
    within(#IMPULSES, 1, 24, "the waves stay")
end
-- Dragged along: a loop that follows, spray, no slaps in a row.
S.drag = function()
    Core(6) configure() listen() local e = Ragdoll() e:place(0, 0, -1) W.Ripples.Start()
    run(1)
    local most = 0 CLOUDS = {}
    run(2.5, function(t) e:place(260 * t, 0, -1 + math.sin(9 * t)) end, function() most = math.max(most, LOOPS) end)
    local thrown = #CLOUDS
    say("clouds a second behind a body dragged at 260", thrown / 2.5) within(thrown / 2.5, 5, 28, "clouds of a dragged body in a second")
    within(most, 1, 2, "loops of one body (dragging, and pouring off what lifts)") assert((LOUDEST or 0) > .02, "that can be heard")
    run(2) eq(LOOPS, 0, "and ends")
end
-- A foot that is under water and comes up lifts water; the head says when it goes under and comes up.
S.head = function()
    Core() configure() listen() local e = Ragdoll() e:place(0, 0, 40) W.Ripples.Start()
    run(.3)
    run(1, function(t) e:place(0, 0, 40 - 70 * t) end) run(2)
    eq(happened("under"), 1, "the head goes under")
    run(1, function(t) e:place(0, 0, -30 + 70 * t) end) run(.3)
    eq(happened("up"), 1, "and comes up") eq(happened("out"), 1, "and all of it leaves") assert(happened("pull") >= 1, "parts are pulled out")
    for _, x in ipairs(EVENTS) do if x.what == "up" then within(x.speed, 1.5, 3.5, "after so many seconds") end end
end
-- With the package's own sounds each moment asks for its kind there, with a strength from 0 to 1; the game's clips stay silent.
S.sounds = function()
    local asked, loops = {}, {}
    NLSounds = {Has = function(name) return name ~= "water.rise" end,
        Play = function(name, at, strength, pitch, volume) assert(strength > 0 and strength <= 1 and pitch >= 70 and pitch <= 145 and volume <= 1 and at.z, name) asked[name] = math.max(asked[name] or 0, strength) return 1 end,
        Loop = function(name) local l = {Set = function(_, s, p) assert(s >= 0 and s <= 1 and p > 50) loops[name] = math.max(loops[name] or 0, s) end, Stop = function() loops.ended = true end} return l end}
    Core() configure() local e = Ragdoll() e:place(0, 0, 200) W.Ripples.Start()
    fall(e, {seconds = 2.5})
    assert(asked["water.belly"] and asked["water.belly"] > .4, "a flat fall") assert(asked["water.fallback"], "the water comes down again")
    eq(heard("water_splash"), 0, "the game's splash beside ours")
    local z = -1 run(3, function(t) z = -1 + 40 * t e:place(0, 0, z) end)
    assert(loops["water.pour"], "water runs off what is lifted") assert(heard("wade") >= 1, "a kind the package has not is the game's")
    within(loops["water.pour"], .5, .8, "as loud as a whole body that is lifted") run(1) eq(loops.ended, true, "and ends")
    -- who swims (her arms come out by turns) or lies at the surface does not pour all the time
    e:place(0, 0, -30) run(8) loops["water.pour"] = 0 e:place(0, 0, -3) run(1)
    local on, n = 0, 0 run(8, function(t) for s, side in ipairs({"L_", "R_"}) do local up = 16 * math.max(math.sin(5 * t + 3.14 * s), 0) for _, p in ipairs({"UpperArm", "Forearm", "Hand"}) do e.limb[side .. p] = up end end e:place(60 * t, 0, -3) end,
        function() n = n + 1 local st = W.Ripples.tracked[e] if st and st.loops and st.loops.pour then on = on + 1 end end)
    say("pouring of a swimmer: loudest", loops["water.pour"], "share of the time", on / n) assert(loops["water.pour"] < .3, "a swimmer pours like one who is lifted out: " .. loops["water.pour"])
    NLSounds = nil
end
-- A ragdoll whose head is under lets a few strings of bubbles go, further and further apart; they burst at the surface; then no more.
S.breath = function()
    Core(6) configure() local foam = 0 RTXWaterNative.Foam = function(p, x, y, r, a) assert(p == 1 and r > 0 and a > 0 and a <= 1) foam = foam + 1 return true end
    local e = Ragdoll() e:place(0, 0, 30) W.Ripples.Start()
    run(.3) run(1, function(t) e:place(0, 0, 30 - 90 * t) end)
    CLOUDS = {}
    run(40, function() e:place(0, 0, -60) end)
    local breaths, last = 0, nil
    for _, c in ipairs(CLOUDS) do if c[1] == 5 then breaths, last = breaths + 1, c.t assert(c[4] < -10, "from the mouth") end end
    within(breaths, 4, 6, "strings of bubbles") assert(NOW - last > 12, "and then none") eq(#W.Under.list, 0, "nobody looked after")
    eq(foam, 0, "foam where they burst") within(heard("drip"), 4, 20, "pops")
    util.PointContents = function(p) return p.z < 0 and p.z > -300 and 32 or 0 end
    local d = W.DepthAt(Vector(0, 0, -60)) eq(d, 60, "how deep a point is") eq(W.DepthAt(Vector(0, 0, 5)), nil, "over the water") eq(W.DepthAt(Vector(0, 0, -700)), nil, "a cellar under the lake is dry")
end
-- How much of an effect the player wants (cl_options.lua's part): what stands here, else all of it.
local function shares(t) W.Share = function(id) return t[id] or 1 end hook.Run("RTXWater_OptionsChanged") end
local function airOf(from) local t = {} for i = from or 1, #CLOUDS do local c = CLOUDS[i] if c[1] == 5 then t[#t + 1] = c end end return t end
-- Air from a mouth under water, as the Model Hotloader asks for it when somebody drowns: a few single bubbles, a string that thins out, a
-- burst that is blown out, the last of it, each from where the mouth is at that moment. It needs no splashes. In the air, beside the lake, with
-- nonsense or switched off there is none; the core draws a ring where one breaks, so none comes from here.
S.mouth = function()
    Core(6) RTXWaterNative.Can.Clouds = 2 configure({splashes = false}) W.Ripples.Start() run(.2)
    local function air(kind, at, strength) CLOUDS, IMPULSES, SOUNDS = {}, {}, {} local ok = W.Bubbles(at or Vector(0, 0, -50), kind, strength) run(6) return ok, airOf() end
    local ok, a = air("few") eq(ok, true, "few") within(#a, 2, 4, "times in a second and a half") for _, c in ipairs(a) do within(c[7], 1, 2, "single ones") end within(a[#a].t - a[1].t, .5, 1.6, "s from the first to the last")
    ok, a = air("string") within(#a, 4, 8, "pieces of a string") within(a[1][7], 7, 9, "long at first") for i = 2, #a do within(a[i][7], 1, 2.5, "then single") end within(a[#a].t - a[1].t, 1.2, 2.1, "s")
    eq(#IMPULSES, 0, "rings, which the core makes") assert(heard("drip") > 0, "that it breaks is heard")
    ok, a = air("burst", function() return Vector(0, 0, -50), Vector(0, 2, 0) end) within(a[1][14], 2.9, 3.1, "three times as dense") within(a[1][10], 89, 91, "blown the way the mouth faces") eq(a[1][9], 0, "...") eq(a[1][11], 0, "...") eq(a[1][15], .25, "all of it at once") within(a[#a].t - a[1].t, .1, .6, "s")
    ok, a = air("last") within(#a, 4, 8, "times") within(a[1][7], 3.5, 4.5, "a handful") within(a[#a].t - a[1].t, 2.8, 4.1, "s until the last one")
    local _, much = air("burst", nil, 2) within(much[1][14], 4, 4.5, "more of it") local _, little = air("burst", nil, 0) within(little[1][14], 1.4, 1.9, "less, and never none")
    -- it goes with the mouth, and ends where there is no water or no mouth
    local x = 0 ok, a = air("last", function() x = x + .01 return Vector(x * 1000, 0, -50) end) assert(a[#a][2] > a[1][2] + 20, "it goes along")
    local left = 3 ok, a = air("last", function() left = left - 1 if left > 0 then return Vector(0, 0, -50) end end) within(#a, 1, 2, "until there is no mouth")
    left = 3 ok, a = air("last", function() left = left - 1 return Vector(0, 0, left > 0 and -50 or 10) end) within(#a, 1, 2, "until it is out of the water") eq(#W.Under.mouths, 0, "over") eq(hooks.Think.RTXWater_Mouths, nil, "nothing runs")
    eq(air("few", Vector(0, 0, 5)), false, "in the air") eq(air("few", Vector(9000, 0, -5)), false, "beside the lake") eq(air("sigh"), false, "no such kind") eq(air("few", "mouth"), false, "no place") eq(air("few", function() end), false, "no mouth")
    for i = 1, 12 do eq(W.Bubbles(Vector(10 * i, 0, -50), "last"), i <= 8, "at once") end shares({bubbles = 0}) eq(#W.Under.mouths, 0, "switched off: gone") CLOUDS = {} run(5) eq(#CLOUDS, 0, "bubbles") eq(air("few"), false, "nor new ones") shares({})
    -- hardly under water it breaks at once, with a ring of ours
    ok, a = air("few", Vector(0, 0, -1)) eq(ok, true, "in a puddle") eq(#a, 0, "no string") assert(#IMPULSES > 0, "a ring")
    -- a body whose breath somebody else looks after has none of ours, until it is given back
    local e = Ragdoll() e:place(0, 0, 30) hook.Run("OnEntityCreated", e) W.OwnBreath(e, true) run(.3) run(1, function(t) e:place(0, 0, 30 - 90 * t) end) CLOUDS = {} run(4) eq(#airOf(), 0, "of its own")
    W.OwnBreath(e, false) run(1, function(t) e:place(0, 0, -60 + 90 * t) end) run(1) run(1, function(t) e:place(0, 0, 30 - 90 * t) end) CLOUDS = {} run(4) assert(#airOf() >= 2, "ours again") W.Ripples.Stop()
end
-- Water coughed up: a thin stream from where the mouth is then, drops, a wet spot; a cough is less than the first of it; with drips switched off
-- there is none.
S.spit = function()
    Core(6) configure() W.Ripples.Start() GROUND = 10 local contains = W.Surface.PlaneContains W.Surface.PlaneContains = function(p, x, y) return x < -500 and contains(p, x, y) or false end run(.2)
    local function spit(strength, at) DROPS, CLOUDS, FEET, SOUNDS = {}, {}, {}, {} local ok = W.Spit(at or Vector(0, 0, 40), Vector(0, 3, 0), strength) run(1) return ok, #DROPS, #FEET end
    local function streams() local ids, n = {}, 0 for _, f in ipairs(FEET) do if not ids[f[1]] then ids[f[1]] = true n = n + 1 end end return n end
    local ok, drops, feet = spit(1) eq(ok, true, "it flows") within(drops, 12, 26, "drops") for _, d in ipairs(DROPS) do eq(d.kind, 2, "of clear water") within(d.r, .05, .21, "small") end eq(#CLOUDS, 0, "no white") eq(streams(), 5, "strings") within(FEET[#FEET].t - FEET[1].t, .4, .55, "s of them") eq(FEET[1][9], 10, "down to the floor") within(FEET[1][6], 30, 95, "forward")
    local slow, thick = FEET[#FEET], 0 for _, f in ipairs(FEET) do thick = math.max(thick, f[8]) end within(slow[6], 2, 30, "the last one is slow") assert(slow[7] < 0, "and runs down") within(thick, .2, .4, "how thick") assert(slow[8] < thick * .5, "thin at the end") eq(W.Prints.count, 1, "a wet spot") eq(#SOUNDS, 1, "it is heard") local _, less = spit(.3) within(less, 3, 12, "drops of a cough") eq(streams(), 2, "two strings") assert(FEET[#FEET].t - FEET[1].t < .3, "shorter")
    local x = 0 spit(1, function() x = x + .1 return Vector(x, 0, 40), Vector(1, 0, 0) end) assert(FEET[#FEET][2] > FEET[1][2] + 3 and FEET[5][5] > 25, "from where the mouth is, the way it faces") spit(1, Vector(-900, 0, 40)) eq(FEET[1][9], -1e6, "over water no floor")
    eq(W.Spit(nil, nil), false, "nonsense") eq(W.Spit(Vector(), Vector()), false, "no way to go") eq(W.Spit(function() end, Vector(1, 0, 0)), false, "no mouth") run(3) eq(hooks.Think.RTXWater_Gush, nil, "nothing runs")
    W.Spit(Vector(0, 0, 40), Vector(0, 1, 0), 1) run(.1) shares({drips = 0}) run(.01) FEET, DROPS = {}, {} run(1) eq(#FEET + #DROPS, 0, "switched off in the middle of it") eq(spit(1), false, "switched off") eq(#DROPS + #FEET, 0, "nothing") shares({}) configure({splashes = false}) eq(spit(1), false, "no splashes") W.Surface.PlaneContains = contains
end
-- Somebody becomes a ragdoll, one entity after the other: as wet, and still dripping. (Without a word it is a new body, and dry.)
S.same = function()
    Core(6) configure() local function out(tell)
        local a = Ragdoll("npc_citizen") a.IsNPCV = true a:place(0, 0, -3) hook.Run("OnEntityCreated", a) run(1) run(1, function(t) a:place(0, 0, -3 + 40 * t) end)
        local b = Ragdoll() b:place(0, 0, 37) hook.Run("OnEntityCreated", b) W.OwnBreath(a, true) if tell then W.SameBody(a, b) end a.valid = false hook.Run("EntityRemoved", a) DROPS, FEET = {}, {} run(3)
        local w, n, own = W.Wet(b), #DROPS + #FEET, W.Under.own[b] w = w and w.amount run(110) local after = W.Wet(b) b.valid = false hook.Run("EntityRemoved", b) return w, n, own, after end
    W.Ripples.Start() local amount, n, own, after = out(true) within(amount, .9, 1, "as wet") assert(n > 20, "it runs off") eq(own, true, "its breath is still somebody else's") eq(after, nil, "it dries") amount, n, own = out(false) eq(amount, nil, "a new body") eq(n, 0, "is dry")
    W.SameBody(nil, nil) W.SameBody(Ragdoll(), Ragdoll())
end
-- A splash wets who stands beside it, only as far and as high as it flies, a moment later: neither the one who fell in, nor somebody behind a
-- wall, nor anybody when nobody may get wet. Rain falls on the characters under the open sky.
S.reached = function()
    Core(6) configure() local got = {} hook.Add("RTXWater_Touch", "test", function(ent, kind, x, y, z, reach, top, amount) got[#got + 1] = {ent = ent, kind = kind, x = x, y = y, z = z, reach = reach, top = top, amount = amount, t = NOW} end)
    local beside, off, over = Ragdoll("npc_citizen"), Ragdoll("npc_citizen"), Thing(30, 30, 30) beside.IsNPCV, off.IsNPCV = true, true beside:place(75, 0, 43, math.pi / 2) off:place(420, 0, 43, math.pi / 2) over:place(-40, 0, 190) W.Ripples.Start() run(.5)
    local function splashed(t) shares(t or {}) got = {} local e, hit = Ragdoll(), nil e:place(0, 0, 200) hook.Run("OnEntityCreated", e) hook.Add("RTXWater_Contact", "test", function(_, what) if what == "slap" then hit = hit or NOW end end) fall(e) e.valid = false hook.Run("EntityRemoved", e) run(1)
        local n, most = {}, {} for _, g in ipairs(got) do n[g.ent] = (n[g.ent] or 0) + 1 most[g.ent] = math.max(most[g.ent] or 0, g.amount) assert(g.kind == "spray" or g.t > hit + .04 and g.t < hit + 3, "when it arrives") assert(math.abs(g.x) < 60 and g.z == 0 and g.reach > 14 and g.top > 0 and g.amount <= 1, "where it comes from") eq(g.ent == e, false, "who fell in") end return n, most end
    local n, most = splashed() within(n[beside] or 0, 1, 12, "times water lands on who stands beside it") within(most[beside], .15, .9, "how much") eq(n[off], nil, "too far away") eq(n[over], nil, "too high up")
    eq(next((splashed({wet = 0}))), nil, "nobody gets wet") local line = util.TraceLine util.TraceLine = function(t) line(t) t.output.Hit = true end eq(next((splashed())), nil, "behind a wall") util.TraceLine = line
    -- a blast: further, and more of it
    got = {} W.Ripples.BlastAt(Vector(0, 0, 5)) run(1) local all = 0 for _, g in ipairs(got) do if g.ent == beside then all = math.max(all, g.amount) end end assert(all > most[beside], "more than of a fall")
    -- rain
    local hard, roof = 0, false NATIVELOADER_SKY = {rain = function() return hard end} mmdhl = {IsMMD = function(e) return e == beside end} util.TraceLine = function(t) local r = t.output r.Hit, r.HitSky = true, not roof end
    got = {} W.Reach.Rain() eq(#got, 0, "a dry day") hard = .6 W.Reach.Rain() eq(#got, 1, "in the rain") eq(got[1].kind, "rain", "...") eq(got[1].z, 1, "from above") eq(got[1].amount, .6, "as hard as it rains") roof = true W.Reach.Rain() eq(#got, 1, "under a roof") roof = false shares({wet = 0}) W.Reach.Rain() eq(#got, 1, "nobody gets wet")
    local runs = 0 timer.Create = function(name) if name == "RTXWater_Rain" then runs = runs + 1 end end timer.Remove = function(name) if name == "RTXWater_Rain" then runs = runs - 1 end end
    eq(W.RainAt(Vector()), nil, "...") hook.Run("RTXWater_OptionsChanged", "wet") eq(runs, -1, "nobody asks for the rain") shares({}) eq(runs, 0, "again") hook.Run("RTXWater_OptionsChanged", "foam") eq(runs, 0, "by its own switch") eq(W.RainAt(Vector()), .6, "for others who ask") mmdhl = nil W.Reach.Rain() eq(#got, 1, "without the Model Hotloader")
end
-- Every effect goes by its own switch: off there is none of it, and the others stay.
S.switches = function()
    LIT = true Core(6) RTXWaterNative.Can.Clouds = 2 local foam = 0 RTXWaterNative.Foam = function() foam = foam + 1 return true end W.Mist.ready = nil configure()
    local function all(t)
        shares(t) configure() W.Ripples.Start() W.Sounds.Start() DROPS, CLOUDS, FEET, SOUNDS, foam = {}, {}, {}, {}, 0 local mist, marks = 0, 0
        local e = Ragdoll("npc_citizen") e.IsNPCV = true e:place(0, 0, 200) hook.Run("OnEntityCreated", e) GROUND = -100
        local contains = W.Surface.PlaneContains local function each() mist, marks = math.max(mist, #W.Mist.puffs), math.max(marks, W.Prints.count) end
        fall(e) run(1, function(t) e:place(0, 0, -60 * t) end, each) run(4, nil, each) run(1, function(t) e:place(0, 0, -60 + 100 * t) end, each) W.Surface.PlaneContains = function(p, x, y) return x < 60 and contains(p, x, y) or false end
        run(1, function(t) e:place(200 * t, 0, 40) end, each) run(3, nil, each) W.Surface.PlaneContains = contains W.Ripples.BlastAt(Vector(0, 0, 10)) run(3, nil, each)
        local drips = #FEET for _, d in ipairs(DROPS) do if d.kind == 2 then drips = drips + 1 end end
        local r = {mist = mist, prints = marks, drips = drips, bubbles = #airOf(), foam = foam, sounds = #SOUNDS, splashes = #CLOUDS - #airOf(), told = SPRAY.foam} e.valid = false hook.Run("EntityRemoved", e) W.Ripples.Stop() run(1) return r end
    local whole = all({}) for _, id in ipairs {"mist", "prints", "drips", "bubbles", "foam", "sounds", "splashes"} do assert(whole[id] > 0, "none of " .. id) end eq(whole.told, 1, "the core is told")
    for _, id in ipairs {"mist", "prints", "drips", "bubbles", "foam", "sounds"} do local r = all({[id] = 0}) eq(r[id], 0, id .. " switched off") for k, v in pairs(r) do if k ~= id and k ~= "told" and not (id == "drips" and k == "prints") then assert(v > 0, k .. " went with " .. id) end end eq(r.told, id == "foam" and 0 or 1, "the core") end
    -- half of the mist; and who does not get wet leaves no soles
    local half = all({mist = .5}) within(half.mist / whole.mist, .2, .8, "half the mist") eq(all({wet = 0}).prints, 0, "marks of the dry")
end
-- How long things stay wet is the player's; switched off, nobody is wet for anybody who asks.
S.drying = function()
    Core(6) configure() local e = Ragdoll() W.WetSeconds = function() return 10 end e:place(0, 0, -3) W.Ripples.Start() run(1) run(1, function(t) e:place(0, 0, -3 + 60 * t) end) DROPS, FEET = {}, {} run(5) within(W.Wet(e).amount, .4, .65, "after five of ten seconds")
    shares({wet = 0}) eq(W.Wet(e), nil, "switched off") shares({}) assert(W.Wet(e), "and on again") run(6) eq(W.Wet(e), nil, "dry") DROPS, FEET = {}, {} run(5) eq(#DROPS + #FEET, 0, "nothing drips off who is dry")
end
-- The server says how high the water stands: over a point in it, under one near it, with the waves the body rides on, in a puddle however
-- shallow, and over a face that is pressed to the floor of one.
S.surface = function()
    SERVER, CLIENT = true, false CONTENTS_SOLID, MASK_WATER = 1, 48 local asked = 0
    -- a lake at 0 for x < 1000, 900 units deep; a puddle four units deep on a floor at 100 for x > 2000
    util.PointContents = function(p) asked = asked + 1 if p.x < 1000 then return p.z < -900 and 1 or p.z < 0 and 32 or 0 elseif p.x > 2000 then return p.z < 100 and 1 or p.z < 104 and 32 or 0 end return 0 end
    util.TraceLine = function(t) local r, z = t.output, t.start.x < 1000 and 0 or t.start.x > 2000 and 104 or -1e9 r.StartSolid = false r.Hit = t.start.z >= z and t.endpos.z < z r.HitPos = Vector(t.start.x, t.start.y, z) end
    local handler, wire net = {Receive = function(_, f) handler = f end} local function take() return table.remove(wire, 1) end net.ReadUInt, net.ReadInt, net.ReadFloat = take, take, take
    util.AddNetworkString = function() end game = {SinglePlayer = function() return true end} local e = Ragdoll() e:place(0, 0, -20) e.GetPhysicsObjectCount = function() return 1 end Entity = function() return e end
    RTXWater = nil dofile(dir .. "/sv_ride.lua") local at = RTXWater.SurfaceAt
    within(at(Vector(0, 0, -50)), -.07, 0, "over a mouth in the lake") within(at(Vector(0, 0, -870)), -.07, 0, "deep in it") within(at(Vector(0, 0, -.5)), -.07, 0, "hardly in it") eq(at(Vector(0, 0, 40)), 0, "under a mouth") eq(at(Vector(0, 0, 90)), nil, "too high") eq(at(Vector(1500, 0, -5)), nil, "on land") eq(at(nil), nil, "nonsense")
    within(at(Vector(2100, 0, 101)), 103.9, 104, "a puddle") within(at(Vector(2100, 0, 97)), 103.9, 104, "a face pressed to its floor") eq(at(Vector(2100, 0, 90)), nil, "under the floor") asked = 0 at(Vector(0, 0, -870)) within(asked, 5, 32, "questions at most")
    wire = {1, e.idx, 0, 8 * 16, 0, 0, 0} handler(0, {}) within(at(Vector(0, 0, -50), e), 7.9, 8, "a wave under the one who rides it") within(at(Vector(0, 0, -50)), -.07, 0, "not for others") NOW = NOW + 1 within(at(Vector(0, 0, -50), e), -.07, 0, "nor a second later")
end
-- A blast is learned of by its sound, once, on this computer, only within reach of water. It leaves a little foam, and the ring that runs
-- out as its hollow closes a little more.
S.blast = function()
    local lace = {}
    Core(6) RTXWaterNative.Foam = function(p, x, y, r, a, inner) assert(p == 1 and r > 0 and r < 300 and a > 0 and a <= 1 and inner >= 0 and inner < r, "a refused call of Foam") lace[#lace + 1] = {t = NOW, r = r, inner = inner} return true end
    configure() W.Ripples.Start() W.Sounds.Start() run(5)
    local sound_ = function(x, y, z, name) hooks.EntityEmitSound.RTXWater_Sounds({SoundName = name or "^weapons/explode4.wav", Pos = Vector(x, y, z)}) end
    sound_(0, 0, 400) sound_(5000, 0, 0) run(.2) eq(#IMPULSES, 0, "too far away")
    sound_(0, 0, 20) sound_(0, 0, 21, "weapons/explode3.wav") run(.1)
    eq(#IMPULSES, 1, "one crater") eq(BURSTS, 1, "one column") assert(#DROPS > 100, "and its spray") within(#CLOUDS, 10, 56, "white water")
    within(#lace, 1, 2, "foam at once") local t0 = lace[1].t
    run(1) eq(#IMPULSES, 2, "the crater closes") within(#SOUNDS, 3, 8, "sounds")
    run(2) eq(#lace, 4, "patches of foam") within(lace[4].t - t0, 1.8, 2.1, "the last one") within(lace[4].inner, 20, 40, "... is a ring")
    local area = 0 for _, l in ipairs(lace) do area = area + math.pi * (l.r ^ 2 - l.inner ^ 2) end within(area, 6000, 18000, "units^2 of foam in all")
    run(10) assert(W.Ripples.resting, "and rests") eq(W.White.Busy(), false, "nothing waits")
    sound_(0, 0, 20) run(.2) local n = #lace W.Splash.Clear() run(5) eq(#lace, n, "cleared: no more of it")
end
-- What one sees of a puff of mist (it is round, its outer quarter next to nothing) never reaches down into the water: its picture
-- would be cut off there in a straight line.
S.mist = function()
    local lowest, seen, corners = 1e9, 0, {}
    mesh.Position = function(v) corners[#corners + 1] = v.z end
    mesh.Color = function(_, _, _, a)
        if #corners < 4 then return end
        local middle = (corners[1] + corners[2] + corners[3] + corners[4]) / 4
        local half = math.sqrt(((corners[1] - middle) ^ 2 + (corners[2] - middle) ^ 2) / 2) -- (upright pictures: the eye looks level here)
        corners = {} if a > 4 then seen, lowest = seen + 1, math.min(lowest, middle - 0.75 * half) end
    end
    dofile(dir .. "/cl_mist.lua") LIT = true Core(6) configure() W.Ripples.Start() run(1) assert(W.Mist.enabled, "a renderer that lights sprites")
    W.Ripples.BlastAt(Vector(0, 0, 10)) for _ = 1, 100 do W.Mist.Draw() run(.02) end
    assert(seen > 400, "puffs drawn " .. seen) assert(lowest > -0.5, "the lowest one reaches " .. lowest .. " units over the water")
end
-- A crate floats in a made-up buoyancy whose water never moves, as the engine's. A wave comes through under it: the crate rides it,
-- not more than the wave; when the wave has gone it lies still, nothing is sent and nothing runs. Nobody but the host may send.
S.ride = function()
    local wire, handlers, sent = {}, {}, 0
    local function put(v) wire[#wire + 1] = v end
    local function take() return table.remove(wire, 1) end
    local sender = {IsListenServerHost = function() return true end}
    net = {Receive = function(n, f) handlers[n] = f end, Start = function() wire = {} end, SendToServer = function() sent = sent + 1 handlers.rtx_water_ride(0, sender) end}
    for _, k in ipairs {"UInt", "Int", "Float"} do
        net["Write" .. k] = function(v, bits) assert(v == v) if k == "Int" then assert(math.abs(v) <= 2 ^ (bits - 1) - 1 and v % 1 == 0, "does not fit") elseif k == "UInt" then assert(v >= 0 and v < 2 ^ bits, "does not fit") end put(v) end
        net["Read" .. k] = take
    end
    game = {SinglePlayer = function() return true end}
    util.AddNetworkString = function() end
    engine = {TickInterval = function() return 1 / 66 end}
    physenv = {GetGravity = function() return Vector(0, 0, -600) end}
    vm.Mul = function(v, k) v.x, v.y, v.z = v.x * k, v.y * k, v.z * k end
    local z, v, x, vx = 0, 0, 0, 0
    local crate = Thing(40, 40, 40)
    local ph = {IsMotionEnabled = function() return true end, IsAsleep = function() return false end, Wake = function() end, GetPos = function() return Vector(x, 0, z) end, GetMass = function() return 50 end,
        GetAABB = function() return Vector(-20, -20, -20), Vector(20, 20, 20) end, GetVelocity = function() return Vector(vx, 0, v) end, ApplyForceCenter = function(_, f) v, vx = v + f.z / 50, vx + f.x / 50 end}
    function crate:GetPhysicsObjectCount() return 1 end function crate:GetPhysicsObjectNum() return ph end function crate:IsPlayerHolding() return false end
    crate:place(0, 0, 0) Entity = function(i) return i == crate.idx and crate or nil end
    vm.Length = function(a) return math.sqrt(a:LengthSqr()) end
    dofile(dir .. "/sv_ride.lua")
    Core(6) local tall = 0
    RTXWaterNative.BodyWater = function(out)
        local id = SENT and SENT[1] and SENT[1][1] if not id then return out, 0 end
        local t = NOW * math.pi out[1], out[2], out[3], out[4], out[5], out[6], out[7], out[8], out[9] = id, 1, tall * math.sin(t), tall * math.pi * math.cos(t), 0, 0, 0, 0, .5
        return out, 1
    end
    configure() W.Ripples.Start() run(1)
    local acc, stirs = 0, true
    local function sea(seconds, watch)
        local lo, hi = 1e9, -1e9
        run(seconds, function(t)
            if stirs then W.Ripples.Stir() end
            acc = acc + 1 / 120
            while acc >= 1 / 66 do
                acc = acc - 1 / 66
                local sunk = math.max(0, math.min(1, (20 - z) / 40))
                v = (v + (-600 + 1200 * sunk) / 66) * (1 - 1.5 / 66) z = z + v / 66 x = x + vx / 66
                if hooks.Tick and hooks.Tick.RTXWater_Ride then hooks.Tick.RTXWater_Ride() end
            end
            crate:place(x, 0, z)
            if t > watch then lo, hi = math.min(lo, z), math.max(hi, z) end
        end)
        return hi - lo
    end
    within(sea(4, 2), 0, .5, "on still water it lies still") eq(sent, 0, "and nothing is sent")
    tall = 8
    local ridden = sea(8, 4)
    say("a wave 16 units high moves the crate", ridden, "units; messages in 8 s", sent)
    within(ridden, 9, 21, "it rides the wave") within(sent, 100, 260, "messages in 8 s")
    -- nothing stirs the water any more: it fades within twelve seconds, whatever small waves the crate makes itself
    stirs = false tall = 3 sea(12, 11) sent = 0 within(sea(4, 1), 0, .6, "it comes to rest") eq(sent, 0, "and nothing is sent") stirs = true
    tall = 0 sent = 0 within(sea(8, 6), 0, .5, "still again") within(sent, 0, 3, "and nothing is sent any more") eq(hooks.Tick.RTXWater_Ride, nil, "nor run")
    -- somebody else's game
    tall = 8 game.SinglePlayer = function() return false end sender.IsListenServerHost = function() return false end me.IsListenServerHost = function() return false end
    within(sea(4, 2), 0, .5, "a guest moves nothing") eq(sent, 0, "a guest sends nothing")
    me.IsListenServerHost = function() return true end sea(2, 1) assert(sent > 20, "sent") eq(hooks.Tick.RTXWater_Ride, nil, "a message from a guest is not listened to")
end
-- The engine asks for one of three splashes whatever fell; ours is heard instead, and only while ours is there.
S.mute = function()
    Core(6) configure() W.Ripples.Start() W.Sounds.Start() run(4)
    local heard_ = function(x, z, name) return hooks.EntityEmitSound.RTXWater_Sounds({SoundName = name or "ambient/water/water_splash1.wav", Pos = x and Vector(x, 0, z), SoundLevel = 71, Pitch = 97, Volume = .6}) end
    eq(heard_(0, 4, "physics/wood/wood_box_impact_hard1.wav"), nil, "other sounds pass") eq(heard_(5000, 4), nil, "at water that is not ours it is the game's") eq(heard_(nil), nil, "and one without a place")
    -- something RTX Water knows nothing of: the game's own comes a moment later
    SOUNDS = {} eq(heard_(0, 4), false, "at our water it waits") run(.3) eq(#SOUNDS, 1, "and is played after all") eq(SOUNDS[1].name, "ambient/water/water_splash1.wav", "itself") eq(SOUNDS[1].volume, .6, "as loud") eq(SOUNDS[1].pitch, 97, "as high")
    -- a shot that is ours, told of a moment later: ours alone
    SOUNDS = {} eq(heard_(100, 4), false, "it waits") run(.05) W.Ripples.Shot(plane, 100, 0, {x = 0, y = 0, z = -1}, 1) run(.4) eq(heard("water_splash"), 0, "one sound for a shot, ours") assert(#SOUNDS > 0, "and it is there")
    configure({splashes = false}) SOUNDS = {} heard_(400, 4) W.Ripples.Shot(plane, 400, 0, {x = 0, y = 0, z = -1}, 1) run(.4) eq(heard("water_splash"), 0, "with splashes off too") assert(#SOUNDS > 0, "it is heard") configure()
    -- A crate at rest beside a new splash cannot replace its sound.
    local p = Thing(40, 40, 40) p:place(-600, 0, 10) hook.Run("OnEntityCreated", p) run(.2) SOUNDS = {} eq(heard_(-600, 0), false, "a crate at the water") run(.4) eq(heard("water_splash"), 1, "no recent sound from the crate")
    GetConVar("rtx_water_sounds"):SetString("0") eq(heard_(0, 4), nil, "without ours it does") GetConVar("rtx_water_sounds"):SetString("1")
    -- switched off, nothing listens any more and the core is let alone
    W.Ripples.Stop() W.Sounds.Stop() eq(hooks.EntityEmitSound.RTXWater_Sounds, nil, "no hook stays") IMPULSES = {} W.Ripples.BlastAt(Vector(0, 0, 0)) eq(#IMPULSES, 0, "nor a call into the core")
end
S.admission = function()
    Core(6) configure()
    local e, q, busy, submitted, notices = Ragdoll(), W.Sounds, true, 0, 0
    assert(q.reportsHits)
    local function hit()
        q.Hit({ent=e, st={}, area=150, count=6, speed=150, x=12, y=0, flat=0, now=NOW, plane=plane})
    end
    local function original()
        eq(q.Heard({SoundName="ambient/water/water_splash2.wav", Pos=Vector(12, 0, 3)}), false)
    end
    NLSounds = {Has=function() return true end, Play=function()
        if busy then return nil, "busy" end
        submitted = submitted + 1
        return .8
    end}
    local taken = false
    hook.Run = function(event, who, kind, x, y, z, now)
        if event == "RTXWater_HitTaken" then eq(who, e) eq(kind, NOW) return taken end
        if event == "RTXWater_Sounded" then
            eq(who, e) eq(kind, "body") eq(x, 12) eq(y, 0) eq(z, 0) eq(now, NOW)
            notices = notices + 1
        end
    end
    original() hit() NOW = NOW + .2 q.Think()
    eq(#SOUNDS, 1, "busy bank leaves engine splash") eq(notices, 0) eq(#q.queue, 0)
    busy = false
    original() hit() NOW = NOW + .2 q.Think()
    eq(notices, 1, "only the primary hit is reported") eq(submitted, 1) eq(#SOUNDS, 1)
    taken = true hit() eq(submitted, 1, "already taken") eq(notices, 1)
    q.Stop() eq(#q.lately, 0, "no history after clear")
    taken = false
    q.Play("plop", 12, 0, 96, 2, 1)
    q.Play("drip", 12, 0, 3, 2, 1)
    original() NOW = NOW + .2 q.Think() eq(#SOUNDS, 2, "a splash upstairs or a drip cannot replace it")
    NLSounds = nil hit() eq(notices, 2, "a game clip submitted through RTX Water") eq(#SOUNDS, 3)
end
-- Settings: who still has the old first-run values gets the new ones once; what a player chose stays.
local function moved(values, version)
    for k, v in pairs(values) do GetConVar(k):SetString(v) end
    GetConVar("rtx_water_defaults"):SetString(tostring(version or 2))
    W.MoveOldDefaults()
    return function(name, value, why) local v = GetConVar(name):GetString() if tonumber(v) then v = tonumber(v) end eq(v, value, name .. ", " .. why) end
end
S.defaults = function()
    local first = {rtx_water_splashes = "0", rtx_water_splash_strength = "3.000000", rtx_water_splash_drops = "1000", rtx_water_interaction_strength = "3.000000",
        rtx_water_custom = "1", rtx_water_color = "0.62 0.89 0.97", rtx_water_clarity = "150", rtx_water_ior = "1.099000", rtx_water_interaction_quality = "3"}
    local is = moved(first)
    is("rtx_water_splashes", 1, "a new player of before") is("rtx_water_splash_strength", 1, "too") is("rtx_water_splash_drops", 200, "too") is("rtx_water_interaction_strength", 1, "too")
    is("rtx_water_custom", 0, "the map's own look") is("rtx_water_ior", 1.333, "water's own refraction")
    GetConVar("rtx_water_splashes"):SetString("0") eq(W.MoveOldDefaults(), false, "moved twice") is("rtx_water_splashes", 0, "turned off later: stays off")
    -- the author's own game: a look of its own, splashes already on
    is = moved({rtx_water_splashes = "1", rtx_water_splash_strength = "1.000000", rtx_water_splash_drops = "200", rtx_water_interaction_strength = "1.000000", rtx_water_custom = "1",
        rtx_water_color = "0.969 0.984 1.000", rtx_water_clarity = "700", rtx_water_ior = "1.112000", rtx_water_interaction_quality = "4"})
    is("rtx_water_custom", 1, "a look of one's own") is("rtx_water_ior", 1.112, "with its refraction") is("rtx_water_clarity", 700, "and clarity") is("rtx_water_interaction_quality", 4, "Ultra") is("rtx_water_splash_drops", 200, "as it was")
    -- somebody who changed only the colour keeps the whole look
    first.rtx_water_color = "0.7 0.9 0.9"
    is = moved(first) is("rtx_water_custom", 1, "a changed colour") is("rtx_water_ior", 1.099, "keeps its refraction") is("rtx_water_splashes", 1, "splashes come on all the same")
    -- a game that never saw version 2 gets both
    is = moved({rtx_water_interaction_quality = "2", rtx_water_splashes = "0"}, 0) is("rtx_water_interaction_quality", 3, "version 2") is("rtx_water_splashes", 1, "and 3")
end
-- Somebody who comes out of the water walks away over dry ground and leaves wet soles, fainter and fainter, then none; what drips
-- where a body lies runs together into one puddle; all of it dries.
S.prints = function()
    Core(6) configure() GROUND = 2
    local e = Ragdoll("npc_citizen") e.IsNPCV = true e:place(2000, 0, 0) W.Ripples.Start() run(.6)
    local at = {R_Foot = 2060, L_Foot = 2075}
    run(16, function(t)
        local x = 2060 + 60 * t e:place(x, 0, 45, 0, 0)
        for i, name in ipairs(e.names) do if at[name] then
            local phase = (t + (name == "L_Foot" and .5 or 0)) % 1
            if phase < .5 then at[name] = at[name] + 120 / 120 end
            e.mats[i] = {1, 0, 0, at[name], 0, 1, 0, name == "L_Foot" and 4 or -4, 0, 0, 1, phase < .5 and 7 or 3}
        end end
    end)
    local soles, last, lefts = 0, 1e9, 0
    for _, m in ipairs(W.Prints.marks) do if m.cell < 2 then soles = soles + 1 lefts = lefts + (m.cell == 0 and 1 or 0) assert(m.alpha < last, "fainter from step to step") last = m.alpha eq(math.floor(m.z), 2, "on the ground") assert(m.ux > .9, "toes ahead") end end
    say("soles", soles, "of them left", lefts, "traces", TRACED)
    within(soles, 10, 14, "wet soles") within(lefts, soles / 2 - 1, soles / 2 + 1, "left ones") within(TRACED, 10, 200, "traces in 16 s")
    -- lying on the bank
    W.Prints.Clear() local b = Ragdoll() b:place(-2000, 0, 0) W.Ripples.Start() run(.6)
    run(12, function(t) b:place(math.max(-2000 - 200 * t, -2400), 0, math.min(2 + 40 * t, 8)) end)
    local widest = 0 for _, m in ipairs(W.Prints.marks) do widest = math.max(widest, m.a) end
    say("marks", W.Prints.count, "widest", widest) within(W.Prints.count, 5, 160, "wet spots") assert(widest > 5, "a puddle")
    run(60) eq(W.Prints.count, 0, "dry") eq(W.Prints.mesh, nil, "and nothing is left to draw")
end
-- When the first body comes near the water the package's sounds are told once, so that no first use of a clip stops the game at an
-- impact; not with the sounds off, and an older package without that is left alone.
S.ahead = function()
    local asked = {}
    NLSounds = {Has = function() return true end, Ready = function(names) asked[#asked + 1] = names return false end, Play = function() return 1 end}
    local sound = GetConVar("rtx_water_sounds") sound:SetString("0") Core(6) configure() local p, q, last = Thing(40, 40, 40), Thing(40, 40, 40), Thing(40, 40, 40) p:place(0, 0, 60) q:place(200, 0, 9000) last:place(-200, 0, 9000) W.Ripples.Start()
    run(3) eq(#asked, 0, "with the sounds off") sound:SetString("1") q:place(200, 0, 60) run(3) eq(table.concat(asked, " "), "water.", "the first body") last:place(-200, 0, 60) run(3) eq(#asked, 1, "not again")
    W.Sounds.told, NLSounds.Ready = nil, nil W.Sounds.Ready() eq(W.Sounds.told, true, "an older package") NLSounds = nil
end
-- A shard that falls into the water (another add-on says so): a ring, a speck, a sound; bounded; none where no water is.
S.touch = function()
    Core(6) configure() listen() W.Ripples.Start() run(1) local rings, played = 0, 0
    local add, play = RTXWaterNative.AddImpulse, W.Sounds.Play RTXWaterNative.AddImpulse = function(...) rings = rings + 1 return add(...) end W.Sounds.Play = function(kind, x, y, z, size, strength) played = played + 1 assert(strength > 0 and strength <= .5) return true end
    eq(W.Touch(Vector(10, 0, 1), .5, 300), true, "on the water") eq(rings, 1, "a ring") eq(played, 1, "a sound") eq(W.Splash.Busy(), true, "a speck flies")
    eq(W.Touch(Vector(10, 0, 90), .5, 300), false, "in the air") eq(rings, 1, "nothing there")
    for _ = 1, 200 do W.Touch(Vector(10, 0, 0), 1e9, 1e9) end assert(played <= 20, "too many at once: " .. played) run(1.1) W.Touch(Vector(10, 0, 0), .5, 300) assert(played <= 21, "and a second later again") W.Sounds.Play = play
end
-- "Too many, be silent" from the package's sounds is kept: the game's own loop does not start instead.
S.busy = function()
    NLSounds = {Has = function() return true end, Play = function(_, _, _, _, volume) assert(volume <= 1) return 1 end, Loop = function() return nil, "busy" end}
    Core(6) configure() local e = Ragdoll() e:place(0, 0, -1) W.Ripples.Start() run(1) run(1, function(t) e:place(260 * t, 0, -1 + math.sin(9 * t)) end)
    eq(LOOPS, 0, "loops of the game's") NLSounds = nil
end
-- Lua's rings end when the core takes over; who is looked after no more is forgotten; a listener may remove the body it is told of.
S.leftovers = function()
    configure({native = false}) local e = Ragdoll() e:place(0, 0, 200) W.Ripples.Start() fall(e, {seconds = 1.2}) assert(W.Ripples.Count() > 0, "rings of Lua's")
    e.valid = false hook.Run("EntityRemoved", e) ENTS = {} Core(6) RTXWaterNative.Foam = function() return true end configure() run(12) assert(W.Ripples.resting, "the core rests") eq(#W.Ripples.sources, 0, "rings left")
    local b = Ragdoll() b:place(0, 0, -2) hook.Run("OnEntityCreated", b) run(1) assert(next(W.Ripples.byId), "the core's bodies are known") b:place(0, 0, 3000) run(2) eq(next(W.Ripples.byId), nil, "and forgotten when they have gone")
    b:place(0, 0, -3) run(1)
    hook.Add("RTXWater_Contact", "test", function(ent, what) if what == "out" then ent.valid = false hook.Run("EntityRemoved", ent) end end) run(.6, function() b:place(0, 0, -3) end)
    run(2, function(t) if b.valid ~= false then b:place(0, 0, -3 + 40 * t) end end) eq(b.valid, false, "removed by the listener")
end
-- A boat throws its spray off its bow, not through its deck.
S.boat = function()
    for _, size in ipairs {{140, 80, 40}, {400, 140, 80}} do
        Core(6) configure() RTXWaterNative.Foam = function() return true end
        local b, x = Thing(size[1], size[2], size[3], "prop_vehicle_airboat", "models/boat" .. size[1] .. ".mdl"), -900 b.IsVehicleV = true
        b:place(x, 0, size[3] / 2 - 12) W.Ripples.Start() run(1) CLOUDS = {}
        local n = 0
        run(3, function(t) x = -900 + 500 * t b:place(x, 0, size[3] / 2 - 12) end, function()
            for i = n + 1, #CLOUDS do local c = CLOUDS[i] if c[1] <= 3 then
                assert(c[2] - x > size[1] * .5 * .5, "it starts at the bow: " .. (c[2] - x)) assert(math.abs(c[3]) <= size[2] / 2 + 1, "and not beside it")
            end end n = #CLOUDS
        end)
        assert(n > 20, "spray") b.valid = false hook.Run("EntityRemoved", b) ENTS = {} run(4)
    end
end
-- As wet as it is: a body that lies still in the water stays wet, one that sank too, and one that went away wet and comes back.
S.wetness = function()
    Core(6) configure() RTXWaterNative.Foam = function() return true end
    local e = Ragdoll() e:place(0, 0, -3) W.Ripples.Start() run(100) eq(W.Wet(e).amount, 1, "a hundred seconds afloat") eq(W.Wet(e).share > 0, true, "and in it")
    run(2, function(t) e:place(0, 0, -3 - 100 * t) end) run(100) eq(W.Wet(e).amount, 1, "a hundred on the ground of the lake")
    e:place(0, 0, 200) run(1) e:place(0, 0, 3000) run(10) local away = W.Wet(e).amount within(away, .5, .97, "wet far away") e:place(0, 0, 200) run(1) within(W.Wet(e).amount, .4, away + .001, "and when it is back")
end
-- One that comes while RTX Water runs.
local function new(e, ...) e:place(...) hook.Run("OnEntityCreated", e) return e end
-- A crate that floated is wet up to where the water stood, whichever way it lies then, and dries. Left out are the Hotloader's characters, who walks or
-- drives, what is as large as a boat and as small as a nail; and a renderer that knows no wet things is asked once.
S.wetthings = function()
    Core(6) configure() RTXWaterNative.Foam = function() return true end mmdhl = {IsMMD = function(e) return e.mmd == true end}
    local p, her = Thing(40, 40, 40), Ragdoll() her.mmd = true p:place(0, 0, -5) her:place(200, 0, -3) function p:GetBoneSurfaceProp() return "wood_crate" end function her:GetBoneSurfaceProp() return "flesh" end
    local others = {Ragdoll("player"), Ragdoll("npc_citizen"), Thing(100, 60, 40, "prop_vehicle_jeep"), Thing(200, 90, 50), Thing(4, 4, 4)}
    others[1].IsPlayerV, others[2].IsNPCV, others[3].IsVehicleV = true, true, true for i, e in ipairs(others) do e:place(250 * i - 700, 300, -1) end
    W.Ripples.Start() run(2, function() p:place(0, 0, -5) end) eq(#WET, 3, "the crate, and who walks about") for _, e in ipairs(others) do eq(W.Ripples.tracked[e].inWater, true, "in the water like it") end
    for i, e in ipairs(others) do eq(W.Things.list[e] ~= nil, i <= 2, "number " .. i) if i <= 2 then e.valid = false hook.Run("EntityRemoved", e) end end run(.3) eq(#WET, 1, "the crate alone") local w = WET[1]
    within(w[13], 4.5, 5.5, "up to the water's line") eq(w[15], 1, "wet") eq(w[18], 1, "wood soaks") eq(w[19], 5, "as wood does") eq(#ZONES, 0, "by its line alone") within(w[6], 34, 35, "a tight ball") within(w[12], .99, 1.01, "up is up")
    run(1, function(t) p:place(0, 0, -5 + 90 * t) end) run(.2) within(WET[1][13], 4, 6, "the line stays where it was on it") eq(WET[1][16], 0, "the rest stays dry") within(WET[1][17], .85, 1, "it runs off")
    -- turned over in the air (about y): what was up points down, and the line with it
    local c, s_ = math.cos(math.pi), math.sin(math.pi) p:place(0, 0, 85) local m = p.mats[1] m[1], m[3], m[9], m[11] = c, s_, -s_, c run(.2) within(WET[1][12], -1.01, -.99, "turned with it") within(WET[1][13], 4, 6, "the same line")
    local calls = WETS run(2) within(WETS - calls, 9, 11, "calls in two seconds in which it only dries")
    run(15) local before = WET[1][15] eq(WET[1][17], 0, "nothing runs any more") run(40) assert(WET[1][15] < before, "it dries") run(60) eq(#WET, 0, "dry") calls = WETS run(2) eq(WETS, calls, "and nothing is called any more") eq(hooks.Think.RTXWater_Wet, nil, "nor runs")
    NOWET = true W.Things.Clear() p:place(0, 0, -5) run(1, function() p:place(0, 0, -5) end) eq(hooks.Think.RTXWater_Wet, nil, "a renderer that knows none") calls = WETS p:place(0, 0, 60) run(1) p:place(0, 0, -5) run(1) eq(WETS, calls, "is not asked again") mmdhl, NOWET = nil, nil
    -- all 32 places taken: what has been dry for long enough makes room, what still drips does not
    W.Things.Clear() local many = {} for i = 1, 33 do many[i] = new(Thing(20, 20, 20), 40 * i, -300, 60) end local function set(first, last, z) for i = first, last do many[i]:place(40 * i, -300, z) end end
    set(1, 32, -3) run(1) eq(#W.Things.order, 32, "no more than the core takes") set(1, 32, 60) set(33, 33, -3) run(1) eq(W.Things.list[many[33]], nil, "all of them still drip")
    set(33, 33, 60) run(50) set(33, 33, -3) run(1) assert(W.Things.list[many[33]], "one of them has made room") eq(#W.Things.order, 32, "for it")
end
-- In the water: what went wholly under comes up wet all over, water runs off it for a quarter of a minute, and it dries from above down to the water; a
-- barrel that rolls is wet all round. The renderer knows where it is to a hair, however slowly it moves, for one question a thing and frame.
S.wetwater = function()
    Core(6) configure() RTXWaterNative.Foam = function() return true end W.Ripples.Start()
    local e = new(Thing(40, 40, 40), 0, 0, 100) run(.2) run(1, function(t) e:place(0, 0, math.max(100 - 300 * t, -60)) end) run(1, function(t) e:place(0, 0, math.min(-60 + 80 * t, -4)) end)
    within(WET[1][13], 24, 28.1, "wet to over its top") within(WET[1][17], .8, 1, "and it runs off") run(16) within(WET[1][17], 0, .02, "no longer") within(WET[1][13], 16, 21, "dry from above") run(40) within(WET[1][13], 3.9, 4.1, "down to the water")
    run(300) within(WET[1][13], 3.9, 4.1, "and so it stays") eq(WET[1][15], 1, "wet below") local calls = WETS run(2) within(WETS - calls, 9, 11, "calls in two seconds in which it lies still")
    -- over on its other side, within six seconds, about y: what was under comes up, and runs
    local function turned(a, y) local c, s_ = math.cos(a), math.sin(a) e:place(0, 0, -4) local m = e.mats[1] m[1], m[3], m[9], m[11] = c, s_, -s_, c end
    run(6, function(t) turned(math.pi * t / 6) end) within(WET[1][13], 17, 28.1, "wet all round") within(WET[1][17], .5, 1, "and running")
    -- slowly: it drifts, bobs and turns; the renderer is never off by more than a hair (of its rim, 34.6 units from its middle)
    for _, m in ipairs {{"drifts", function(t) return 4 * t, 0, -4, 0 end}, {"bobs", function(t) return 0, 0, -4 + 2 * math.sin(2.1 * t), 0 end}, {"turns", function(t) return 0, 0, -4, math.rad(10) * t end}, {"creeps", function(t) return .4 * t, 0, -4, 0 end}} do
        e:place(m[2](0)) run(1) local worst = 0
        run(6, function(t) e:place(m[2](t)) end, function() local w, q = WET[1], e.mats[1] worst = math.max(worst, math.abs(w[3] - q[4]), math.abs(w[4] - q[8]), math.abs(w[5] - q[12]), 34.6 * math.max(math.abs(w[7] - q[1]), math.abs(w[8] - q[5]))) end)
        within(worst, 0, .031, "it " .. m[1])
    end
    -- a barrel on its side that rolls: the water that runs on it is not turned round with it
    local b = Thing(24, 24, 44) local function roll(a) local c, s_ = math.cos(a), math.sin(a) b:place(200, 0, -2) b.mats[1] = {c, s_, 0, 200, 0, 0, 1, 0, s_, -c, 0, -2} end new(b, 200, 0, -2) roll(0) run(1, function() roll(0) end)
    local x0, x1, y0, y1 = 9, -9, 9, -9 run(8, function(t) roll(math.pi * t / 2) end, function() for _, w in ipairs(WET) do if w[6] < 30 then x0, x1, y0, y1 = math.min(x0, w[7]), math.max(x1, w[7]), math.min(y0, w[8]), math.max(y1, w[8]) end end end)
    eq(x1 - x0 + y1 - y0, 0, "the way it faces") eq(y1, 1, "along its length")
    -- eight that dry, one of them carried about: one question each a frame
    local all = {} for i = 1, 8 do all[i] = new(Thing(30, 30, 30), 60 * i, 300, -3) end run(1) for i = 1, 8 do all[i]:place(60 * i, 300, 80) end e:place(0, 0, 80) b:place(200, 0, 80) run(20) eq(#WET, 10, "ten of them")
    CALLS = {} calls = WETS run(2, function(t) all[1]:place(60 + 30 * t, 300, 80) end) within(CALLS.GetWorldTransformMatrix / 240, 9.9, 11, "matrices a frame") within(WETS - calls, 230, 241, "told in every frame")
end
-- A body is wet part by part: who stood in the water to the hips has wet legs, up to where it came, and a dry head; each part gets wet within a
-- third of a second and dries evenly, and the body that takes over is as wet. Who walks wets nothing he passes. A splash wets a crate on the side
-- it came from.
S.wetparts = function()
    Core(6) configure() RTXWaterNative.Foam = function() return true end W.Ripples.Start() local up = math.pi / 2
    local function of(e) local r = W.Things.list[e] if not r then return {}, 0 end local t = {} for _, z in ipairs(ZONES) do if z[1] == r.place then t[#t + 1] = z end end return t, r.place end
    local function at(zones, h0, h1) local lo, hi = 1, 0 for _, z in ipairs(zones) do local h = (z[5] + z[8]) / 2 if h > h0 and h < h1 then lo, hi = math.min(lo, z[10]), math.max(hi, z[10]) end end return lo, hi end
    local e = new(Ragdoll(), 0, 0, 60, up) run(.3) local last, step = {}, 0
    run(1.5, function(t) e:place(0, 0, math.max(60 - 80 * t, 0), up) end, function() for i, z in ipairs(of(e)) do step = math.max(step, z[10] - (last[i] or 0)) last[i] = z[10] end end)
    local z = of(e) eq(#z, 16, "all of its parts") for _, q in ipairs(z) do eq(q[2], 0, "that share it out") end within(step, .02, .35, "it comes in steps no larger")
    local lo, hi = at(z, -60, -14) eq(lo, 1, "the legs are wet") lo, hi = at(z, 10, 40) eq(hi, 0, "chest and head are dry") local part for _, q in ipairs(z) do if q[13] - q[12] < .95 and q[10] == 1 then part = q end end assert(part, "a part of a part")
    run(2, function(t) e:place(0, 0, 60 * math.min(t, 1), up) end) lo, hi = at(of(e), 80, 110) eq(hi, 0, "out of it: the head stays dry") lo = at(of(e), 0, 40) within(lo, .9, 1, "the legs wet")
    -- it falls over: what was wet is wet where it lies now; the renderer is never wrong by more than a hair
    local worst = 0 run(1, function(t) e:place(0, 0, 60, up * (1 - t)) end, function() local r = W.Things.list[e] for _, p in ipairs(r.parts) do if p.zone then local q, m = ZONES[p.zone + 1], e.mats[p.cap.part] worst = math.max(worst, math.abs(q[3] - (m[1] * p.cap.ax + m[2] * p.cap.ay + m[3] * p.cap.az + m[4]))) end end end) within(worst, 0, .031, "off by")
    local feet, head = 0, 0 for _, q in ipairs(of(e)) do if q[3] < -20 then feet = math.max(feet, q[10]) elseif q[3] > 20 then head = math.max(head, q[10]) end end within(feet, .85, 1, "wet feet") eq(head, 0, "dry head")
    run(24) for _, q in ipairs(of(e)) do assert(q[10] < .62, "half dry") eq(q[11], 0, "nothing runs") end
    -- (it lies still: three questions a frame, not seventeen)
    CALLS = {} run(2) within((CALLS.GetBoneMatrix or 0) / 240, 2.9, 4, "matrices a frame of who lies still") CALLS = {} run(1, function(t) e:place(20 * t, 0, 60, 0) end) within((CALLS.GetBoneMatrix or 0) / 120, 15, 19, "of who is dragged") e:place(20, 0, 60, 0)
    -- another takes over
    local b = Ragdoll("class C_ClientRagdoll") b:place(0, 0, 60, 0) hook.Run("OnEntityCreated", b) hook.Run("CreateClientsideRagdoll", e, b) assert(W.Things.list[b].parts[1] ~= W.Things.list[e].parts[1], "each has its own") run(.3) eq(#WET, 2, "both of them, for a moment") e.valid = false hook.Run("EntityRemoved", e) run(.3) lo, hi = 1, 0 for _, q in ipairs(of(b)) do hi = math.max(hi, q[10]) end within(hi, .4, .65, "as wet as the first") run(40) eq(#WET, 0, "dry") eq(hooks.Think.RTXWater_Wet, nil, "nothing runs") b.valid = false hook.Run("EntityRemoved", b)
    -- who walks: places on him that end where he ends, and only the wet ones; your own body only where one sees it
    local n = Ragdoll("npc_citizen") n.IsNPCV = true new(n, 0, 0, 0, up) run(1) z = of(n) within(#z, 4, 12, "parts that are wet") for _, q in ipairs(z) do eq(q[2], 1, "that end at their size") within(q[9], 1, 9, "...") end
    local shown = false local me_ = Ragdoll("player") me_.IsPlayerV = true me_.ShouldDrawLocalPlayer = function() return shown end LocalPlayer = function() return me_ end new(me_, 300, 0, 0, up) run(1) eq(#of(me_), 0, "nobody sees it") shown = true run(1) assert(#of(me_) > 3, "in the third person") LocalPlayer = function() return me end
    for _, x in ipairs {n, me_} do x.valid = false hook.Run("EntityRemoved", x) end
    -- a splash from the left, then one from the right, and again from the left
    local c = new(Thing(40, 40, 40), 60, 0, 90) run(.5) eq(W.Things.list[c], nil, "a dry crate") W.Things.Splash(c, 0, 0, 0, 200, 150, .6) run(1) z = of(c) eq(#z, 1, "one place") within(z[1][3], 38, 46, "on its left side") within(z[1][15], -1.1, -.6, "that faces there") within(z[1][10], .55, .6, "how wet") eq(WET[1][15], 0, "no line")
    run(1, function(t) c:place(60, 0, 90, math.pi * t) end) run(.2) z = of(c) within(z[1][3], 74, 82, "turned round with it") within(z[1][15], .6, 1.1, "...") c:place(60, 0, 90) W.Things.Splash(c, 140, 0, 0, 200, 150, .5) run(.5) eq(#of(c), 2, "two") W.Things.Splash(c, 0, 0, 0, 200, 150, .5) run(.5) eq(#of(c), 2, "the same place again") local most = 0 for _, q in ipairs(of(c)) do most = math.max(most, q[10]) end within(most, .62, .9, "is wetter")
    run(70) eq(W.Things.list[c], nil, "dry") W.Things.Splash(c, 0, 0, 0, 200, 150, .03) eq(W.Things.list[c], nil, "a few drops are nothing")
    -- the same on a body that stands there: the side it came from, as high as it flew; in the very frame in which it lands it is not dry again
    local s = Ragdoll("npc_citizen") s.IsNPCV = true new(s, 60, 200, 45, up) run(.5) W.Things.Splash(s, 0, 200, 0, 200, 60, .7) hooks.Think.RTXWater_Wet() assert(W.Things.list[s], "it stays") run(.6) z = of(s) within(#z, 4, 14, "parts below the top of it") for _, q in ipairs(z) do assert(q[5] < 75, "no higher") within(q[15], -1, -.7, "the side it came from") within(q[10], .45, .75, "how wet") end
    run(1, function(t) s:place(60, 200, 45, up, math.pi * t) end) run(.2) for _, q in ipairs(of(s)) do within(q[15], .7, 1, "it turns round with the wet side") end s.valid = false hook.Run("EntityRemoved", s) run(.3)
    -- the core before zones: a line for things, all over for bodies, nothing for who walks
    RTXWaterNative.Can.Wet = 1 W.Things.Clear() local o = new(Ragdoll(), -200, 0, 0, up) n = Ragdoll("npc_citizen") n.IsNPCV = true new(n, -300, 0, 0, up) run(1) eq(#WET, 1, "the body alone") eq(#WET[1], 18, "as it knows it") within(WET[1][16], .3, .6, "all over, as wet as it is on the whole") o.valid, n.valid = false, false run(1)
    -- a crowd: no more zones than the core takes, the others all over
    RTXWaterNative.Can.Wet = 2 W.Things.Clear() for i = 1, 20 do new(Ragdoll(), 40 * i - 400, 200, -2) end run(1) eq(#WET, 20, "twenty bodies") eq(#ZONES, 192, "twelve of them part by part") local all = 0 for _, w in ipairs(WET) do if w[16] > .3 then all = all + 1 end end eq(all, 8, "eight all over")
end
-- Wet a second time, and who finds no place: what the review of the second round found.
S.rewet = function()
    local up = math.pi / 2
    local function start() LIT = true Core(6) RTXWaterNative.Can.Clouds = 2 configure() W.Ripples.Start() end
    local function told(e) local r = W.Things.list[e] for _, t in ipairs(r and WET or {}) do if t[1] == r.place then return t end end end
    local function parts(e) local r, l = W.Things.list[e], {} for _, z in ipairs(r and ZONES or {}) do if z[1] == r.place then l[#l + 1] = z end end return l end
    local function new(e, ...) e:place(...) hook.Run("OnEntityCreated", e) return e end
    local function gone(...) for _, e in ipairs({...}) do e.valid = false hook.Run("EntityRemoved", e) end run(.3) end
    start()
    -- a crate that was under water, has half dried and is set back into it with its lower quarter: wet there and nowhere else
    local c = Thing(36, 36, 36) c.GetBoneSurfaceProp = function() return "wood_crate" end new(c, 0, 0, -40) run(2) run(1, function(t) c:place(0, 0, -40 + 100 * t) end) run(60) within(told(c)[15], .2, .5, "half dry")
    run(1.5, function(t) c:place(0, 0, math.max(60 - 60 * t, 9)) end) run(.3) within(told(c)[15], .95, 1, "wet again") within(told(c)[13], -13, -4, "as high as it stands in the water") gone(c)
    -- 32 crates left afloat far away keep nobody dry; and who found no place gets one as soon as there is one
    local many = {} EYE.x, EYE.y, EYE.z = -1800, -1800, 60 for i = 1, 32 do many[i] = new(Thing(24, 24, 24), -2000 + 60 * (i % 8), -2000 + 60 * math.floor(i / 8), -3) end run(2) eq(#WET, 32, "all of them are told")
    local box = new(Thing(30, 30, 30), -1700, -1700, -3) run(2) eq(W.Things.list[box], nil, "no place for one more") gone(many[1]) run(1) assert(told(box), "now there is")
    local man = Ragdoll("npc_citizen") man.IsNPCV = true new(man, -1600, -1700, -3) run(2) eq(W.Things.list[man], nil, "full again") EYE.x, EYE.y = 1800, 1800 local man2 = Ragdoll("npc_citizen") man2.IsNPCV = true new(man2, 1750, 1700, -3) run(2)
    assert(W.Things.list[man2], "the ones far away make room") EYE.x, EYE.y = -1800, -1800 many[1] = nil for _, e in pairs(many) do e.valid = false hook.Run("EntityRemoved", e) end run(2) assert(told(man) and told(box), "and all who are in the water are asked anew") gone(box, man, man2) EYE.x, EYE.y = 0, 0
    -- and nobody is forgotten when places come free by and by
    local sixty = {} for i = 1, 60 do sixty[i] = new(Thing(24, 24, 24), 60 * (i % 8) - 200, 60 * math.floor(i / 8) - 200, -3) end run(2) for k = 0, 4 do local t = {} for i = 1, 60 do if #t < 6 and sixty[i].valid ~= false and W.Things.list[sixty[i]] then t[#t + 1] = sixty[i] end end gone(unpack(t)) run(1) end
    local dry = 0 for _, e in ipairs(sixty) do if e.valid ~= false and not W.Things.list[e] then dry = dry + 1 end end eq(dry, 0, "still dry in the water") for _, e in ipairs(sixty) do e.valid = false hook.Run("EntityRemoved", e) end run(1)
    -- two splashes from two sides: the first one does not dry at once
    local s = Ragdoll("npc_citizen") s.IsNPCV = true new(s, 300, 0, 43, up) run(.5) W.Things.Splash(s, 240, 0, 0, 120, 100, .6) run(1) for _, z in ipairs(parts(s)) do within(z[15], -1, -.6, "the side of the first") end
    W.Things.Splash(s, 360, 0, 0, 120, 100, .75) run(1) local n = 0 for _, z in ipairs(parts(s)) do n = n + 1 within(z[15], -.45, .45, "both sides") end assert(n > 3, "parts") gone(s)
    -- the thirteenth wet body does not make the first one, who stands nearest, wet all over
    EYE.x, EYE.y = 0, -300 local first, l = new(Ragdoll(), 0, 0, 25, up), {} run(2) eq(#parts(first), 16, "part by part") for i = 1, 13 do l[i] = new(Ragdoll(), -300 + 50 * i, 150, 0) end run(1) eq(#parts(first), 16, "with thirteen others too") eq(told(first)[16], 0, "not all over") gone(first, unpack(l))
    -- the waves of bodies switched off: nobody is looked at, so nobody is known to be wet
    local b = new(Ragdoll(), 0, 0, -3) run(2) assert(told(b), "wet") configure({interaction = false, splashes = false}) eq(hooks.Think.RTXWater_Wet, nil, "forgotten") b:place(600, 0, 200) run(5) eq(#WET, 0, "dry") configure() gone(b)
    -- bubbles switched off and on again while somebody is under water
    local d = Ragdoll("npc_citizen") d.IsNPCV = true new(d, 0, 0, 30) run(.3) run(1, function(t) d:place(0, 0, 30 - 90 * t) end)
    local function air(t) CLOUDS = {} run(t) local k = 0 for _, q in ipairs(CLOUDS) do if q[1] == 5 then k = k + 1 end end return k end
    assert(air(12) > 0, "he breathes out") shares({bubbles = 0}) eq(air(12), 0, "off") shares({}) assert(air(12) > 0, "and again") gone(d)
    -- a grenade in a small basin: no bubbles beside it, none under its floor
    util.PointContents = function(p) return p.z < 0 and p.z > -24 and math.abs(p.x) < 32 and math.abs(p.y) < 32 and 32 or 0 end CLOUDS = {} for i = 1, 8 do W.Ripples.BlastAt(Vector(20, 20, -5)) run(1) end
    for _, q in ipairs(CLOUDS) do if q[1] == 5 then assert(q[4] > -24.5 and math.abs(q[2]) < 32.5 and math.abs(q[3]) < 32.5, "a bubble in the wall") end end
    -- coughed up on a floor that lies lower than the pool beside it: strings, and no drop that begins up at the water
    DROPS, FEET = {}, {} eq(W.Spit(Vector(100, 0, -32), Vector(0, 3, 0), 1), true, "it flows") run(1) eq(#DROPS, 0, "drops out of the air") assert(#FEET > 0, "strings")
    -- the core is switched off while somebody is in the water: it rests all the same once he has gone
    local x = new(Ragdoll(), 0, 0, -3) run(1) configure({native = false}) run(1) gone(x) run(15) assert(W.Ripples.resting, "at rest")
end
-- Somewhere else while nobody looked: carried off by somebody far away, or gone from the lake into a dry room under it. Then it is no longer in the water,
-- breathes no bubbles and dries. And who died in the water begins the next life dry.
S.elsewhere = function()
    Core(6) configure() RTXWaterNative.Foam = function() return true end
    local G, key = W.Surface.GRID, W.Surface.tileKey -- a lake for x < 0, land for x > 0, and one height for both
    local lake = {z = 0, index = 1, polys = {{-2048, -2048, 0, -2048, 0, 2048, -2048, 2048}}, bounds = {-2048, -2048, 2048, 2048}, grid = {}}
    for gx = math.floor(-2048 / G), -1 do for gy = math.floor(-2048 / G), math.floor(2047 / G) do lake.grid[key(gx, gy)] = lake.polys end end
    W.Surface.planes = {lake} local contents = util.PointContents util.PointContents = function(p) return p.x > -1000 and p.x < -800 and p.z < -100 and 0 or contents(p) end
    local e = Thing(40, 40, 40) EYE.x = -300 e:place(-300, 0, -3) W.Ripples.Start() run(3) eq(W.Ripples.tracked[e].inWater, true, "it floats")
    EYE.x = -3800 run(8) eq(W.Ripples.tracked[e].inWater, true, "also far away") run(2, function(t) e:place(-300 + 300 * t, 0, math.min(-3 + 40 * t, 21)) end) run(5) EYE.x = 200 run(2) eq(W.Ripples.tracked[e].inWater, false, "on the shore")
    eq(#WET, 1, "still wet") within(WET[1][15], .6, .95, "it dries") run(100) eq(#WET, 0, "dry") eq(W.Wet(e), nil, "for all who ask")
    -- a swimmer sinks, breathes, and is all at once in the room
    local him = Ragdoll("npc_citizen") him.IsNPCV = true EYE.x = -500 new(him, -500, 0, 60, math.pi / 2) run(.2) run(2, function(t) him:place(-500, 0, 60 - 100 * t, math.pi / 2) end) CLOUDS = {} run(9) assert(#CLOUDS >= 2, "he breathes") eq(W.Wet(him).amount, 1, "in the water")
    him:place(-900, 0, -140, math.pi / 2) run(1) eq(W.Ripples.tracked[him].inWater, false, "in a dry room") CLOUDS = {} run(12) eq(#CLOUDS, 0, "bubbles in the room") eq(#W.Under.list, 0, "nobody is under") within(W.Wet(him).amount, .8, .95, "he dries") eq(W.Wet(him).share, 0, "out of it")
    run(90) eq(W.Wet(him), nil, "dry")
    -- dead in the water, alive again on land
    local me_, alive = Ragdoll("player"), true me_.IsPlayerV = true me_.Alive = function() return alive end new(me_, -300, 300, -3) run(3) eq(W.Wet(me_).amount, 1, "wet") alive = false run(3) alive = true me_:place(300, 300, 60) run(.5) eq(W.Wet(me_), nil, "the next life begins dry")
    EYE.x, util.PointContents = 0, contents
end
-- Past a tank whose water stands higher than one's head, on dry floor: neither wet nor soles.
S.tank = function()
    Core(6) configure() listen() RTXWaterNative.Foam = function() return true end
    local G, key = W.Surface.GRID, W.Surface.tileKey
    local basin = {z = 0, index = 1, polys = {{0, -100, 200, -100, 200, 100, 0, 100}}, bounds = {0, -100, 200, 100}, grid = {}}
    for gx = 0, math.floor(200 / G) do for gy = math.floor(-100 / G), math.floor(100 / G) do basin.grid[key(gx, gy)] = basin.polys end end
    W.Surface.planes = {basin} GROUND = -95 local e = Ragdoll("npc_citizen") e.IsNPCV = true
    local function pose(t) local y = -300 + 150 * t e:place(-14 - math.max(0, math.abs(y) - 60) * .5, y, -50, math.pi / 2, 0) for i, n in ipairs(e.names) do if n:find("Foot") then e.mats[i][12] = e.mats[i][12] + math.max(0, 6 * math.sin(9 * t) * (n:find("L_") and 1 or -1)) end end end
    pose(0) W.Ripples.Start() run(4, pose) eq(#EVENTS, 0, "events") eq(W.Wet(e), nil, "wet") eq(W.Prints.count, 0, "soles")
end
-- Behind a bank, lower than the lake: nothing falls from the lake's height onto whoever stands there dripping.
S.behind = function()
    Core(6) configure() RTXWaterNative.Foam = function() return true end local e = Ragdoll("npc_citizen") e.IsNPCV = true e:place(0, 0, -3, math.pi / 2) W.Ripples.Start() run(1)
    local contains = W.Surface.PlaneContains W.Surface.PlaneContains = function(p, x, y) return x < 60 and contains(p, x, y) or false end GROUND = -120
    run(.5, function(t) e:place(400 * t, 0, 60, math.pi / 2) end) DROPS, FEET = {}, {} run(4, function() e:place(220, 0, -75, math.pi / 2) end)
    eq(#DROPS + #FEET, 0, "drops from the lake's height") W.Surface.PlaneContains = contains
end
-- Blood under water is a cloud of its own; over it, or without a light for it, the ordinary drops.
S.blood = function()
    LIT = true util.PointContents = function(p) return p.z < 0 and 32 or 0 end
    Core(6) configure() W.Under.Start() W.Ripples.Start() run(.1)
    local blood = function(z) return hooks.NativeLoaderBloodImpact.RTXWater_Blood(Vector(0, 0, z), Vector(0, 0, 1), 1.5, {r = 120, g = 10, b = 8}) end
    eq(blood(10), nil, "in the air") eq(#W.Mist.puffs, 0, "nothing of ours") eq(blood(-30), true, "in the water") within(#W.Mist.puffs, 4, 9, "a cloud")
    for _, p in ipairs(W.Mist.puffs) do eq(p.r, 120, "of its colour") assert(p.sink < 0, "that rises") end
    run(8) eq(#W.Mist.puffs, 0, "and is gone")
    W.Mist.enabled = false eq(blood(-30), nil, "without lit sprites")
    W.Ripples.Stop() eq(hooks.NativeLoaderBloodImpact.RTXWater_Blood, nil, "RTX Water stops")
end
-- The player's own head comes up: small drops fall through the view for a second, half a metre away and more, in first person only, and not at
-- every ripple; and nothing is made or drawn from Lua for it.
S.lens = function()
    Core(6) configure() W.Ripples.Start() me.GetVelocity = function() return Vector() end
    local wet = false util.PointContents = function() return wet and 32 or 0 end
    me.Alive = function() return true end me.GetViewEntity = function() return me end me.ShouldDrawLocalPlayer = function() return false end
    W.Native.cvUnderwater:SetString("1") EYE.z = 30
    local function dive(seconds, after) wet = true run(seconds) wet = false DROPS = {} run(after or 2) return #DROPS end
    run(.1) eq(W.Lens.Busy(), false, "dry") wet = true run(1.2) eq(W.Lens.Busy(), false, "not while under water") wet = false DROPS = {} run(.1) eq(W.Lens.Busy(), true, "it runs off")
    run(2) within(#DROPS, 20, 26, "drops") eq(W.Lens.Busy(), false, "and that is all") local first, last = 1e9, 0
    for _, d in ipairs(DROPS) do first, last = math.min(first, d.t), math.max(last, d.t)
        local far = math.sqrt((d.x - EYE.x) ^ 2 + (d.y - EYE.y) ^ 2 + (d.z - EYE.z) ^ 2) within(far, 28, 100, "half a metre away and more") within(d.r, .09, .201, "four to eight millimetres") eq(d.kind, 2, "clear") assert(d.vz < -25, "falling") assert(d.y - EYE.y > 27, "before the eye") end
    within(last - first, .4, .95, "s") eq(MESHES, 0, "nothing of Lua's own") run(4) assert(W.Ripples.resting, "and all rests")
    within(dive(.3), 5, 12, "of a short dive") run(2) eq(dive(.1), 0, "of a ripple over the eye") run(2) me.ShouldDrawLocalPlayer = function() return true end eq(dive(1), 0, "in the third person") me.ShouldDrawLocalPlayer = function() return false end
    run(2) shares({lens = 0}) eq(dive(1), 0, "switched off") shares({}) run(2) wet = true run(1) wet = false run(.1) shares({lens = 0}) run(.01) DROPS = {} run(1) eq(#DROPS, 0, "in the middle of it") shares({}) EYE.z = 60
end
-- Standing on the water: a plate just under the surface that only the chosen one touches, that follows, waits beside the water, and goes.
S.stand = function()
    SERVER, CLIENT = true, false
    local wet = true -- water at z = 0 where x < 1000
    util.AddNetworkString = function() end util.PointContents = function(p) return p.z < 0 and p.x < 1000 and 32 or 0 end
    util.TraceLine = function(t) local r = t.output r.StartSolid = false r.Hit = t.start.x < 1000 and t.start.z > 0 and t.endpos.z < 0 r.HitPos = Vector(t.start.x, t.start.y, 0) end
    vm.__add = function(a, b) return Vector(a.x + b.x, a.y + b.y, a.z + b.z) end properties = {Add = function(_, p) PROP = p end}
    local made
    ents.Create = function(class) made = Thing(95, 95, 3, class) made.SetModel = function() end made.SetPos = function(s, v) s.px, s.py, s.pz = v.x, v.y, v.z end made.SetNotSolid = function(s, v) s.off = v end
        for _, n in ipairs {"SetKeyValue", "DrawShadow", "AddSolidFlags", "SetRenderMode"} do made[n] = function() end end made.SetNoDraw = function(s) s.hidden = true end made.SetPreventTransmit = function(s, ply, v) s.kept = s.kept or {} s.kept[ply] = v end made.SetNW2Bool = function(s, n, v) s[n] = v end made.Remove = function(s) s.valid = false end
        -- the game's rule: a plate that asks which pairs collide knows whose it is, the hook is there, and the rules are read anew at once
        for _, n in ipairs {"Spawn", "SetCustomCollisionCheck"} do made[n] = function(s) assert(s.RTXWaterStands and hooks.ShouldCollide.RTXWater_Stand, n .. " before the plate knows whose it is") ORDER = n end end
        made.SetNW2Entity = function() end made.CollisionRulesChanged = function() eq(ORDER, "SetCustomCollisionCheck", "the rules are read anew right after") ORDER = "ready" end
        return made end
    game = {SinglePlayer = function() return true end} net.ReadBool = function() return SWITCH end local receive net.Receive = function(_, f) receive = f end
    dofile(dir .. "/sh_stand.lua")
    local e, other = Ragdoll("npc_citizen"), Thing(20, 20, 20) e.IsNPCV = true e.SetNW2Bool = function(s, _, v) s.on = v end e.SetPos = function(s, v) s.pz = v.z end
    e:place(0, 0, -5) eq(RTXWaterStand(other, true), false, "a crate") eq(RTXWaterStand(e, true), true, "a citizen") eq(ORDER, "ready", "the plate") eq(made.hidden, true, "a character's is sent to nobody") hooks.Tick.RTXWater_Stand()
    within(made.pz + 1.5, -1.3, -1.1, "the plate's top is just under the surface") within(e.pz, -1.3, -.9, "lifted to it") eq(made.off, false, "solid")
    eq(hooks.ShouldCollide.RTXWater_Stand(e, made), true, "the chosen one") eq(hooks.ShouldCollide.RTXWater_Stand(made, other), false, "nobody else") eq(hooks.ShouldCollide.RTXWater_Stand(e, other), nil, "others as always")
    e.px = 300 hooks.Tick.RTXWater_Stand() eq(made.px, 300, "it follows") e.px = 1100 hooks.Tick.RTXWater_Stand() eq(made.off, true, "beside the water it is not there")
    e.px = 500 e.pz = -60 hooks.Tick.RTXWater_Stand() eq(made.off, true, "who swims far below is not caught") e.pz = 3 NOW = NOW + 1 hooks.Tick.RTXWater_Stand() eq(made.off, false, "back on the water")
    eq(RTXWaterStand(e, false), true, "enough") eq(made.valid, false, "gone") eq(hooks.Tick.RTXWater_Stand, nil, "nothing runs") eq(hooks.ShouldCollide.RTXWater_Stand(e, made), true, "a plate about to go still belongs to the one it had") eq(e.on, false, "and the menu knows")
    -- the active ragdoll of the Model Hotloader: the physics gun lifts her as she stands, a hit takes her off the water and her plate goes with it
    local take, taken = hooks.MMDHLActiveCanTake.RTXWater_Stand, hooks.MMDHLActiveTaken.RTXWater_Stand
    eq(take(e, "gun"), nil, "one who does not stand on it is the gun's") RTXWaterStand(e, true) eq(take(e, "gun"), false, "the gun carries her as she stands")
    eq(take(e, "hit"), nil, "a hit may take her") eq(take(e, "push"), nil, "a push too") eq(take(e), nil, "and whoever gives no reason") eq(take(other, "gun"), nil, "nobody else is meant") eq(made.valid ~= false, true, "asking alone changes nothing")
    local plate = made taken(other) eq(plate.valid ~= false, true, "somebody else was taken") taken(e, other) eq(plate.valid, false, "taken: no plate waits under her") eq(e.on, false, "and the menu knows") eq(hooks.Tick.RTXWater_Stand, nil, "nothing runs") eq(take(e, "gun"), nil, "she swims like anybody")
    RTXWaterStand(e, true) e.valid = false hooks.Tick.RTXWater_Stand() eq(hooks.Tick.RTXWater_Stand, nil, "the character has gone, the plate too")
    -- you yourself: the switch holds over a death and a clean-up; who drives or flies is let alone
    local ply = Ragdoll("player") ply.IsPlayerV = true ply.SetNW2Bool = function(s, _, v) s.on = v end ply.SetPos = function(s, v) s.pz = v.z end ply.InVehicle = function(s) return s.drives end ply.GetMoveType = function() return 2 end MOVETYPE_NOCLIP = 8 ply:place(0, 0, 0)
    local guest = Ragdoll("player") guest.IsPlayerV = true player = {GetAll = function() return {ply, guest} end}
    SWITCH = true receive(0, ply) eq(ply.on, true, "you stand") eq(made.hidden, nil, "your own plate is sent to you") eq(made.RTXWaterPlate, true, "and known there") eq(made.kept[guest], true, "to nobody else") eq(made.kept[ply], nil, "but you")
    local late = Ragdoll("player") late.IsPlayerV = true player.GetAll = function() return {ply, guest, late} end NOW = NOW + 1 hooks.Tick.RTXWater_Stand() eq(made.kept[late], true, "nor to who joins later") ply.Alive = function() return false end hooks.Tick.RTXWater_Stand() eq(ply.on, false, "dead")
    ply.Alive = function() return true end hook.Run("PlayerSpawn", ply) eq(ply.on, true, "again at the next life") hook.Run("PreCleanupMap") eq(ply.on, false, "cleaned up") hook.Run("PostCleanupMap") eq(ply.on, true, "and again")
    hooks.Tick.RTXWater_Stand() eq(made.off, false, "held") ply.drives = true NOW = NOW + 1 hooks.Tick.RTXWater_Stand() eq(made.off, true, "not in a car") ply.drives = false
    SWITCH = false receive(0, ply) eq(ply.on, false, "switched off") hook.Run("PlayerSpawn", ply) eq(ply.on, false, "and it stays off")
end
-- The settings page: every row names a setting there is, the choice of how lively the water is sets the four it stands for, and rows
-- that do nothing are greyed.
S.menu = function()
    Core(6) configure({waves = "calm"})
    local build, rows = nil, {}
    spawnmenu = {AddToolMenuOption = function(...) build = select(7, ...) end}
    file = {Exists = function() return false end}
    RunConsoleCommand = function(name, value) GetConVar(name):SetString(value) end
    local function widget(name) local w = {valid = true, enabled = true, convar = name} function w:SetEnabled(v) self.enabled = v end function w:AddChoice() end function w:GetChildren() return {} end function w:SetValue(v) self.value = v end function w:IsMenuOpen() return false end
        return setmetatable(w, {__index = function(_, key) if key ~= "NativeLoaderLabel" then return function() end end end}) end
    local function form()
        local f = widget()
        local function add(_, label, name) if name then assert(GetConVar(name), "a row for a setting that is not there: " .. tostring(name)) end rows[#rows + 1] = widget(name) rows[#rows].label = label if name then rows[name] = rows[#rows] end return rows[#rows] end
        f.CheckBox, f.NumSlider, f.ComboBox, f.Help, f.ControlHelp, f.Button = add, add, add, function(_, x) return widget() end, function() end, function() end
        return f
    end
    vgui = {Create = form} CreateClientConVar("rtx_water_walk", "0")
    local tick timer.Create = function(name, _, _, f) if name == "RTXWater_MenuStatus" then tick = f end end
    W.SetOption = W.SetOption or function() return true end dofile(dir .. "/cl_kinds.lua")
    dofile(dir .. "/cl_menu.lua")
    hook.Run("PopulateToolMenu") build(form())
    local lively for _, r in ipairs(rows) do if r.label == "How lively the water is" then lively = r end end
    eq(lively.value, "Natural", "the defaults") lively.OnSelect(nil, nil, nil, 3)
    eq(GetConVar("rtx_water_splash_strength"):GetString(), "2", "Wild") tick() eq(lively.value, "Wild", "shown")
    GetConVar("rtx_water_splash_strength"):SetString("2.5") tick() eq(lively.value, "As set below", "a mix of one's own")
    eq(rows.rtx_water_splash_strength.enabled, true, "with splashes") GetConVar("rtx_water_splashes"):SetString("0") tick()
    eq(rows.rtx_water_splash_strength.enabled, false, "without") eq(rows.rtx_water_sounds.enabled, true, "sounds stay") eq(rows.rtx_water_ior.enabled, false, "the map's own look")
    GetConVar("rtx_water_splashes"):SetString("1") tick() eq(rows.rtx_water_splash_drops.enabled, true, "drops with a core that throws them") RTXWaterNative.Can.BodySpray = 1 configure({waves = "calm"}) tick()
    eq(rows.rtx_water_splash_drops.enabled, false, "none with an older one") eq(rows.rtx_water_splash_strength.enabled, true, "white water stays")
    GetConVar("rtx_water_custom"):SetString("1") tick() eq(rows.rtx_water_ior.enabled, true, "a custom look") W.Native.ok = false tick() eq(rows.rtx_water_ior.enabled, false, "which needs the native core")
end
-- What a body costs: the Lua's own time and the garbage it leaves.
S.cost = function()
    Core(6) configure() local e = Ragdoll() e:place(0, 0, -2) W.Ripples.Start() run(.5)
    local K, st, d = W.Contacts, W.Ripples.tracked[e], W.Bodies.data["hitbox:models/mmd/x.mdl"]
    local ms = {} for i = 1, 18 do ms[i] = setmetatable({unpack(e.mats[i])}, mm) end
    local N = 20000
    jit.off(K.Step, true)
    collectgarbage() collectgarbage("stop") local before, c0, t = collectgarbage("count"), os.clock(), NOW + 1
    for i = 1, N do t = t + 1 / 60 for k = 1, 18 do ms[k][12] = ms[k][12] + (i % 2 == 0 and .2 or -.2) end K.Step(e, st, d, ms, t) end
    local us, bytes = (os.clock() - c0) / N * 1e6, (collectgarbage("count") - before) * 1024 / N
    collectgarbage("restart")
    say(string.format("one body and sample: %.1f us with the compiler off, %.0f bytes", us, bytes))
    within(bytes, 0, 40, "garbage of a sample")
end

---------------------------------------------------------------- the renderer switch: Source draws (ADR 0630)

-- The shipped W.Start and its draw hook, with what they ask of the game, and the pictures as the engine makes them (client.dll's views of the
-- water). With the eye over water a frame of Source has three views: the mirror, whose eye stands as far below the surface as the player's over
-- it, the refraction, and the view itself; the first two into a render target of their own. With the eye under water it has two, both with that
-- eye and both to the screen: what is over the water, which the game then copies, and the view itself. G keeps what was drawn, by view.
local G
local function staged(o)
    o = o or {}
    G = {water = true, live = 0, meshes = {}, quads = {}, puffs = {}, bound = nil, view = "view", asked = 0, light = {1, 1, 1}, materials = {}, updates = {}, told = {}}
    NativeLoaderRasterActive, NativeLoaderDX9Active, NativeLoaderRenderer = false, false, nil
    me.IsListenServerHost = function() return false end
    function table.Merge(a, b) for k, v in pairs(b) do a[k] = v end return a end
    game = {GetMap = function() return "gm_test" end, SinglePlayer = function() return false end}
    file = {Read = function() end, Write = function() end, Delete = function() end, CreateDir = function() end, Open = function() end, Exists = function() return false end, Find = function() return {}, {} end}
    util.TableToJSON, util.JSONToTable = function() return "" end, function() end
    RemixConfig = {SetConfigVariable = function() return true end, GetConfigVariable = function() return "" end}
    RemixMaterial = {SetHashCategory = function() return true end, RemoveHashCategory = function() return true end}
    local function material(name, kv)
        local m = {name = name, flags = 0, kv = kv, color = {1, 1, 1}} G.materials[name] = m
        function m:IsError() return false end function m:GetName() return name end function m:GetInt() return self.flags end function m:SetInt(_, v) self.flags = v end
        function m:GetTexture(k) local t = kv[k] return t and {IsError = function() return false end, GetName = function() return t end} or nil end function m:SetTexture(k, v) kv[k] = v end
        function m:GetVector() end function m:GetString() return "" end function m:GetFloat() return 0 end function m:SetVector(k, v) eq(k, "$color", "a colour") self.color = {v.x, v.y, v.z} end
        return m
    end
    function Material(name) return G.materials[name] or material(name, {["$basetexture"] = "map/" .. name, ["$normalmap"] = "map/" .. name .. "_n"}) end
    function CreateMaterial(name, _, kv) assert(not G.materials[name], name .. " made twice") return material(name, kv) end
    -- (the modules above took the old stand-in)
    W.Clouds.mat, W.Clouds.airMat, W.Prints.mat, W.Mist.mat, W.Mist.ready, W.Surface.mat = nil, nil, nil, nil, nil, nil
    function Mesh(made)
        G.live = G.live + 1 local dead, m
        m = {Draw = function() assert(not dead, "a mesh that is gone is drawn") G.meshes[#G.meshes + 1] = {view = G.view, bound = G.bound.kv["$basetexture"], made = made.kv["$basetexture"], color = G.bound.color, corner = m.corner} end,
            Destroy = function() assert(not dead, "a mesh destroyed twice") dead = true G.live = G.live - 1 end}
        return m
    end
    render.SetMaterial = function(m) G.bound = m end
    render.GetRenderTarget = function() if G.view ~= "view" and G.view ~= "above" then return {GetName = function() return G.view end} end end
    render.GetLightColor = function(at) G.asked = G.asked + 1 assert(at.z == at.z) return Vector(G.light[1], G.light[2], G.light[3]) end
    render.DrawQuadEasy = function(at, up, w, h, colour) G.quads[#G.quads + 1] = {view = G.view, bound = G.bound.name, x = at.x, y = at.y, z = at.z, w = w, a = colour.a} end
    local filled mesh.Begin = function(m) filled = type(m) == "table" and m or nil if not filled then G.puffs[#G.puffs + 1] = G.view end end mesh.Color = function(r, g, b, a) if filled then filled.corner = {r, g, b, a} end end
    W.Surface.Discover = function() W.Surface.worldMaterials, W.Surface.entityMaterials = {["water/lake"] = true}, {} return {faces = 1, planes = 1, tiles = 10} end
    W.Native.Wanted = function() return o.core ~= false end
    if o.core ~= false then
        LIT = true Core(6) RTXWaterNative.Can.Clouds = 2 W.Native.ok, W.Native.tried = true, true
        RTXWaterNative.Update = function(now, x, y, z, fx, fy, fz, cone, n, budget, near, far) UPDATES = UPDATES + 1 G.updates[#G.updates + 1] = {z = z, fz = fz, n = n, frame = FRAME, view = G.view} return 0, 0, 0, G.flying == true end
        RTXWaterNative.SetCameraInWater = function(v) CAMERA = v G.told[#G.told + 1] = v end
    end
    for name, v in pairs(o.convars or {}) do GetConVar(name):SetString(v) end
    if o.source then NativeLoaderRasterActive = true end
    W.Start() assert(W.running, "RTX Water runs")
end
-- One picture. Whoever looks at no water has one view.
local function views()
    hook.Run("PreRender")
    local function view(name, eye) G.view = name local was = EYE EYE = eye or EYE hook.Run("PreDrawTranslucentRenderables", false, false) EYE, G.view = was, "view" end
    if G.monitor then view("_rt_Camera", G.monitor) end
    if G.whole then view("rt_whole") return end
    if NativeLoaderRasterActive and G.water and EYE.z > 0 then
        local forward = EyeVector EyeVector = function() local f = forward() return Vector(f.x, f.y, -f.z) end view("_rt_WaterReflection", Vector(EYE.x, EYE.y, -EYE.z)) EyeVector = forward
        view("_rt_WaterRefraction")
    elseif NativeLoaderRasterActive and G.water then view("above") end
    view("view")
end
-- Time goes on in frames of 1/120 s; the client's Think comes after the picture.
local function film(seconds, pose, each)
    local t0 = NOW
    while NOW - t0 < seconds - 1e-9 do
        NOW, FRAME = NOW + 1 / 120, FRAME + 1
        if pose then pose(NOW - t0) end
        if NOW >= nextScan then nextScan = NOW + .05 W.Ripples.Scan() end
        views() for _, f in pairs(hooks.Think or {}) do f() end
        if each then each(NOW - t0) end
    end
end
-- The switch as its controller works it (nativeloader_renderer.lua): the word first, then the game's shaders, for which every material is read anew.
local function reread() for _, m in pairs(G.materials) do m.flags, m.color = 0, {1, 1, 1} end end
local function toSource() NativeLoaderRasterActive = true hook.Run("NativeLoaderRendererChanged", false) film(.02) reread() NativeLoaderDX9Active = true hook.Run("NativeLoaderShaderChanged", true) end
local function toRTX() NativeLoaderDX9Active = false reread() hook.Run("NativeLoaderShaderChanged", false) NativeLoaderRasterActive = false hook.Run("NativeLoaderRendererChanged", true) end
local function falls(e) local z, v = 200, 0 return function() if z > 2 or v < -60 then v = v - 5 if z < 2 then v = v * .86 + 40 end else v = v + (-6 * v - 60 * (z + 1)) / 120 end z = z + v / 120 e:place(0, 0, z, 0, 0) end end
local function newBody() local e = Ragdoll() e:place(0, 0, 200) hook.Run("OnEntityCreated", e) return e end
local function gone(e) e.valid = false hook.Run("EntityRemoved", e) for i, x in ipairs(ENTS) do if x == e then table.remove(ENTS, i) break end end end
-- What was drawn: how many, by view and texture.
local function drawnIn(view, texture) local n = 0 for _, m in ipairs(G.meshes) do if m.view == view and (not texture or m.bound == texture) then n = n + 1 end end return n end
local SPRAY_, AIR_, WET_ = "rtx_water/source/spray", "rtx_water/source/air", "rtx_water/source/wet"

-- Observe the material actually submitted, the native cache key and the separate scattering option.
S.palette = function()
    string.Trim = function(v) return v:match("^%s*(.-)%s*$") end
    W.BuiltinProfiles.gm_test = {type="lake"}
    staged()
    local n, sends, fog, mat = W.Native, 0
    local input = "0.984 0.988 1.000"
    RTXWaterNative.SetMaterial = function(m) mat=m sends=sends+1 end
    RemixConfig.SetConfigVariable = function(k,v)
        if k=="rtx.gmod.water.scattering" then fog=v end
        return true
    end
    local key = n.materialKey
    local function check(t, count, scatter)
        W.Refresh()
        eq(W.state.type, t) eq(sends, count) eq(tonumber(fog), scatter)
    end
    n.cvColor:SetString(input) n.cvClarity:SetString("2000")
    check("lake", 0, .17)
    eq(key, "0.73|0.82|0.8|100|1.333|||false", "native initial lake")
    n.cvColor:SetString("0.35 0.13 1.0") n.cvClarity:SetString("30")
    check("lake", 0, .17) eq(n.materialKey, key, "unchanged while custom off")
    n.cvColor:SetString(input) n.cvClarity:SetString("2000") n.cvCustom:SetBool(true)
    check("lake", 1, .08)
    eq(mat.color[1], .984) eq(mat.color[2], .988) eq(mat.color[3], 1)
    eq(mat.distance, 2000) eq(mat.ior, 1.333)
    n.cvClarity:SetString("150") check("lake", 2, .08) eq(mat.distance, 150)
    n.cvColor:SetString("0.988 0.988 0.988") check("lake", 3, .08)
    eq(mat.color[1], mat.color[3], "neutral control")
    n.cvColor:SetString(input) n.cvClarity:SetString("2000") check("lake", 4, .08)
    n.cvCustom:SetBool(false) check("lake", 5, .17)
    eq(n.materialKey, key, "preset restored") eq(mat.distance, 100)
    eq(n.cvColor:GetString(), input) eq(n.cvClarity:GetString(), "2000")
    toSource() toRTX() check("lake", 5, .17)
    W.profile = {type="ocean"} check("ocean", 6, .2)
    W.cv.type:SetString("pool") check("pool", 7, .05)
    n.cvCustom:SetBool(true) W.cv.mesh:SetBool(false)
    check("pool", 7, .05) eq(W.state.native, false, "custom has no effect without the native material")
end

-- Whoever stands over the lake in Source is not under water, though the first view of the frame, the mirror, has its eye in the lake: no dull sound of
-- what falls in, no drops off the head at the switch back, the core told of the player's own eye, once a frame. Under water he is, in both.
S.views = function()
    staged() me.ShouldDrawLocalPlayer = function() return false end me.GetVelocity = function() return Vector() end
    film(.2) eq(CAMERA, false, "over the lake in RTX") toSource() G.told, G.updates, FLUSHES = {}, {}, 0 film(1)
    eq(W.Native.inWater, false, "over the lake in Source") for _, v in ipairs(G.told) do eq(v, false, "the core is told") end
    local e = newBody() SOUNDS = {} film(1.4, falls(e)) assert(heard("water_splash") > 0, "it is heard") eq(heard("underwater"), 0, "as from the air")
    assert(#G.updates > 30, "the core works on") local frames = {} for _, u in ipairs(G.updates) do eq(u.z, 60, "from the player's own eye") assert(u.fz < 0, "the way he looks") assert(not frames[u.frame], "once a frame") frames[u.frame] = true end
    within(FLUSHES, 1, 2.45 * 120, "handed over once a frame at most") gone(e) film(4)
    DROPS = {} toRTX() film(1.5) eq(#DROPS, 0, "drops off a head that was never in the water") eq(CAMERA, false, "nor is the view")
    -- a dive in Source: in the water, and out of it; nothing of it falls through the view there
    toSource() film(.1) EYE.z = -40 film(.5) eq(W.Native.inWater, true, "under water in Source") eq(CAMERA, true, "the core knows")
    -- (two views go to the screen there: one looks after everything, both show all there is)
    W.Bubbles(Vector(0, 0, -50), "string") film(.1) G.updates, G.meshes, FLUSHES = {}, {}, 0 film(.5) eq(FLUSHES, 60, "handed over once a frame") frames = {} for _, u in ipairs(G.updates) do assert(not frames[u.frame], "under water, too") frames[u.frame] = true end assert(drawnIn("view", AIR_) > 30 and drawnIn("above", AIR_) == drawnIn("view", AIR_), "bubbles in both")
    EYE.z = 60 DROPS = {} film(1) eq(W.Native.inWater, false, "and up again") eq(#DROPS, 0, "Source shows no drop of the core's")
    -- under water at the switch back, and up then
    EYE.z = -40 film(.5) toRTX() film(.5) eq(CAMERA, true, "still under water") EYE.z = 60 DROPS = {} film(1.5) within(#DROPS, 8, 26, "it runs off")
    -- a screen of the map's that shows another place comes before all of them: not the player's eye either
    toSource() G.monitor = Vector(0, 0, -900) film(.1) G.told, G.updates = {}, {} G.flying = true film(.5) eq(W.Native.inWater, false, "a camera down in the lake") for _, u in ipairs(G.updates) do eq(u.z, 60, "...") end G.monitor = nil
    -- somebody draws the whole picture into a target of his own: that is the view then
    G.whole = true G.updates = {} W.Ripples.Wake(9) film(.5) assert(#G.updates > 20, "it goes on") G.whole, G.flying = nil, nil EYE.z = 60
    -- what rtx_water_status says a frame costs is all of its views together (each takes one tick of this clock)
    local clock, T = SysTime, 0 SysTime = function() T = T + .001 return T end film(5) within(W.perf.draw, .00295, .00305, "three views") EYE.z = -40 film(5) within(W.perf.draw, .00195, .00205, "two") EYE.z, SysTime = 60, clock
end
-- One splash a hit. In Source the game's own are to be seen, for nothing hides its pictures there: every shot has one, whoever fired and however far away, and so
-- have heavy things and players who dive. RTX Water adds none of its own to those. What the game leaves out is RTX Water's: corpses, people, light things.
S.source_hits = function()
    staged() local down = {x = 0, y = 0, z = -1}
    local function games(x, z) hook.Run("EntityEmitSound", {SoundName = "ambient/water/water_splash2.wav", Pos = Vector(x, 0, z or 0), SoundLevel = 75, Pitch = 100, Volume = 1}) end
    local function spray() local n = 0 for _, c in ipairs(W.Clouds.list) do if c.kind ~= W.White.BREATH then n = n + 1 end end return n end
    local function ours() return spray() + #W.Mist.puffs end
    local function shown() return bit.band(Material("effects/splash2").flags, 4) == 0 and bit.band(Material("effects/splashwake1").flags, 4) == 0 end
    film(.2) CLOUDS = {} W.Ripples.Shot(plane, 0, 0, down, 1) film(.1) eq(#CLOUDS, 1, "RTX: a shot's") eq(shown(), false, "and the game's is hidden") film(2)
    toSource() film(.1)
    for _, far in ipairs {200, 1700, 2700, 9000} do EYE.y = -far for i = 1, 20 do IMPULSES, SOUNDS = {}, {} W.Ripples.Shot(plane, 0, 0, down, i % 3 + 1) film(.02) eq(ours(), 0, "none of ours " .. far .. " units away") eq(shown(), true, "the game's is there") assert(#IMPULSES > 0, "with its waves") if far < 1900 then assert(#SOUNDS > 0, "and its sound") end film(.1) end end EYE.y = -200
    -- a body goes in at x: how much of ours flies then. early: how many seconds before one sees it there the game throws its own; late: how many frames after ours
    -- it does (then only what is left of our spray counts, its mist may stay); both nil: it throws none. x0, z0: where, if not there;
    -- first: where another of its splashes is heard just before.
    local reached = 0 local reach = W.Reach.Splash W.Reach.Splash = function(...) reached = reached + 1 return reach(...) end
    local function drop(e, x, early, late, z0, x0, first)
        local z, v, told, since, most, half = 200, 0, false, 0, 0, e.names and 4 or 20 e:place(x, 0, z) hook.Run("OnEntityCreated", e) reached = 0
        local function fall() v = v - 5 if z < 0 then v = v * .8 end z = z + v / 120 e:place(x, 0, z) if early and not told and z - half + v * early <= 0 then told = true games(x0 or x, z0) end end
        film(1.2, fall, function() if late and not told and spray() > 0 then since = since + 1 if since >= late then told = true if first then games(first) end games(x) end end if not late then most = math.max(most, ours()) elseif told then most = math.max(most, spray()) end end)
        assert(told or not (early or late), "the game's word")
        assert(reached > 0, "who stands beside it gets wet") gone(e) film(3) eq(ours(), 0, "over") return most
    end
    local function crate() return Thing(40, 40, 40) end
    assert(drop(crate(), 0) > 8, "light for its size: the game throws none, ours is there")
    eq(drop(crate(), 0, .1), 0, "a heavy one: the game's alone, which comes before one sees it touch the water") eq(drop(crate(), 0, 0), 0, "in the same moment") eq(drop(crate(), 0, nil, 1), 0, "on a server ours was a frame early: it goes again") eq(drop(crate(), 0, nil, 3), 0, "or a few")
    GetConVar("rtx_water_sounds"):SetString("0") eq(drop(crate(), 0, .1), 0, "with RTX Water's sounds off, too") GetConVar("rtx_water_sounds"):SetString("1")
    assert(drop(crate(), 0, .1, nil, 300) > 8, "a splash in a pool on another floor is no word of it") assert(drop(crate(), 600, .1) == 0 and drop(Ragdoll(), 0, .1) > 8, "a corpse has none of the game's: what is heard beside it is of something else")
    local diver = Ragdoll("player") diver.IsPlayerV = true eq(drop(diver, 0, .1), 0, "a player who dives has") diver = Ragdoll("player") diver.IsPlayerV = true assert(drop(diver, 0) > 8, "one who goes in too slowly for it has ours")
    local lies = crate() lies:place(300, 0, 5) hook.Run("OnEntityCreated", lies) film(1) assert(drop(Ragdoll(), 0, nil, 1, nil, nil, 300) > 8, "nor is the word of a crate one for the corpse that has just gone in elsewhere") gone(lies) film(3)
    -- it counts for what goes in there within half a second, and nowhere else
    assert(drop(crate(), 0, .1, nil, nil, 400) > 8, "one somewhere else") games(0) film(.3) assert(drop(crate(), 0) > 8, "one of a while ago") drop(crate(), 0, .1) assert(drop(crate(), 0) > 8, "and the next one is ours again")
    -- RTX has all of them from the core, whatever the game does behind its hidden pictures
    toRTX() eq(shown(), false, "hidden again") CLOUDS = {} local e = crate() local z, v = 200, 0 e:place(0, 0, z) hook.Run("OnEntityCreated", e) film(1.2, function() v = v - 5 if z < 0 then v = v * .8 end z = z + v / 120 e:place(0, 0, z) if z < 40 and z > 0 then games(0) end end) assert(#CLOUDS > 8, "white water in RTX") gone(e)
end
-- A hit in Source throws the same white water as in RTX, drawn from Lua with Source's pictures: the spray in the mirror and the view, the bubbles in the
-- refraction and the view. The core gets it too, for the switch back. RTX draws none of it from here, and keeps nothing.
S.source_white = function()
    staged() local e = newBody() film(1.4, falls(e)) assert(#CLOUDS > 10, "white water in RTX") eq(#W.Clouds.list, 0, "the core's alone") eq(#G.meshes, 0, "nothing drawn from Lua") eq(G.live, 0, "nor made") eq(G.asked, 0, "nor asked") gone(e) film(4)
    -- (before the game's own shaders are in nothing of ours is drawn)
    NativeLoaderRasterActive = true hook.Run("NativeLoaderRendererChanged", false) e = newBody() film(1, falls(e)) eq(#G.meshes, 0, "with the fixed shaders") gone(e) film(3)
    reread() NativeLoaderDX9Active = true hook.Run("NativeLoaderShaderChanged", true)
    CLOUDS, G.meshes, G.puffs, G.asked = {}, {}, {}, 0 e = newBody() local most = 0 film(1.4, falls(e), function() most = math.max(most, #W.Clouds.list) end)
    local thrown = #CLOUDS assert(thrown > 10, "the core gets it") within(most, 8, 56, "clouds of Lua's at once")
    local view, mirror = drawnIn("view", SPRAY_), drawnIn("_rt_WaterReflection", SPRAY_) assert(view > 200, "spray in the view: " .. view) within(mirror / view, .95, 1.05, "and in the mirror")
    eq(drawnIn("_rt_WaterRefraction", SPRAY_), 0, "none in the refraction, whose picture begins below it")
    for _, m in ipairs(G.meshes) do assert(m.bound == m.made and (m.bound == SPRAY_ or m.bound == AIR_), "with Source's pictures, on meshes made for them: " .. m.bound) end
    -- the mist over it, the same way
    local puffs = {} for _, v in ipairs(G.puffs) do puffs[v] = (puffs[v] or 0) + 1 end assert((puffs.view or 0) > 30 and (puffs._rt_WaterReflection or 0) > 30, "mist in both") eq(puffs._rt_WaterRefraction, nil, "none in the refraction")
    -- somebody breathes out under water: seen through the surface, not in it
    gone(e) film(5) G.meshes = {} eq(W.Bubbles(Vector(0, 0, -50), "string"), true, "air") film(2)
    assert(drawnIn("view", AIR_) > 30, "bubbles in the view") assert(drawnIn("_rt_WaterRefraction", AIR_) > 30, "and in the refraction") eq(drawnIn("_rt_WaterReflection"), 0, "none in the mirror") eq(drawnIn("view", SPRAY_), 0, "no spray")
    -- blood in the water, too
    G.puffs = {} eq(W.Under.Blood(Vector(0, 0, -20), Vector(0, 0, 1), 1, {r = 120, g = 10, b = 8}), true, "blood") film(.2) local seen = {} for _, v in ipairs(G.puffs) do seen[v] = true end eq(seen._rt_WaterRefraction, true, "seen through the surface")
    -- splashes off: only the bubbles stay
    W.cv.splashes:SetString("0") W.Refresh() e = newBody() CLOUDS, G.meshes = {}, {} film(1.4, falls(e)) eq(drawnIn("view", SPRAY_), 0, "splashes off") gone(e) film(4) G.meshes = {} W.Bubbles(Vector(0, 0, -50), "string") film(2) assert(drawnIn("view", AIR_) > 30, "bubbles without splashes") W.cv.splashes:SetString("1") W.Refresh()
    -- and back in the middle of it: the core flies it on, Lua gives everything back
    e = newBody() film(.9, falls(e)) assert(#W.Clouds.list > 0 and G.live > 0, "in the air") toRTX() eq(G.live, 0, "no mesh is left") G.meshes = {} film(1) eq(#G.meshes, 0, "nor drawn") eq(W.Clouds.enabled, false, "nor wanted")
    toSource() e = newBody() film(1, falls(e)) assert(G.live > 0, "again") W.Stop() eq(G.live, 0, "RTX Water stops in Source")
end
-- Without a core Lua's clouds are drawn in both renderers, each with its own pictures and meshes: RTX knows the spray by its tag and gives its solid cards
-- light and shadow; Source blends them, so they let the ones behind them through.
S.source_layout = function()
    staged({core = false}) local tag = RTXWater_Data.spray.cloud.texture
    local function hit(spray, other, solid, why) local e = newBody() G.meshes = {} film(1.2, falls(e)) gone(e) local n = 0
        for _, m in ipairs(G.meshes) do assert(m.bound ~= other and m.made ~= other, "the other renderer's picture, " .. why) if m.bound == spray then n = n + 1 eq(m.made, spray, "a mesh made for it, " .. why) eq(m.corner[4] == 255, solid, "solid, " .. why) end end assert(n > 100, "spray, " .. why) end
    hit(tag, SPRAY_, true, "in RTX") film(4) toSource() hit(SPRAY_, tag, false, "in Source") toRTX() hit(tag, SPRAY_, true, "back in RTX")
end
-- No light falls on these cards in Source: they take that of the place, one question a hit. White as made in daylight, never quite black.
S.source_light = function()
    staged() toSource() film(.1)
    local function hit(r, g, b) G.light, G.asked, G.meshes = {r, g, b}, 0, {} local e, m, p = newBody(), nil, nil film(1.2, falls(e), function() p = p or W.Mist.puffs[1] and {r = W.Mist.puffs[1].r, b = W.Mist.puffs[1].b} end) gone(e) local asked = G.asked
        for _, x in ipairs(G.meshes) do if x.bound == SPRAY_ then m = x break end end film(4) return m.color, p, asked end
    local c, p, asked = hit(1.7, .7, .5) eq(c[1], 1, "by day") eq(c[2], 1, "...") eq(c[3], 1, "...") within(p.r, 231, 233, "the mist") within(asked, 1, 6, "questions for all of its clouds")
    c, p = hit(.1, .05, 0) within(c[1], .47, .49, "in the shade, as the eye sees it") within(c[2], .34, .36, "in its colour") within(c[3], .1, .2, "a little is left") within(p.r, 110, 113, "the mist") within(p.b, 30, 36, "...")
    G.light = {.1, .1, .1} W.Under.Blood(Vector(0, 0, -20), Vector(0, 0, 1), 1, {r = 100, g = 10, b = 8}) within(W.Mist.puffs[1].r, 47, 49, "blood in the water, too") W.Mist.Clear()
    -- one that flew when the switch came is white, not in the colour of the one before
    W.Clouds.Clear() W.White.Throw(1, plane, 0, 0, 0, 1, 0, 200, 1, 0, 0, 0, 0, 1, 1) W.White.Throw(1, plane, 300, 0, 0, 1, 0, 200, 1, 0, 0, 0, 0, 1, 1) W.Clouds.list[2].light = nil W.Ripples.Wake(2) G.meshes = {} film(.05)
    local dark, white = 0, 0 for _, m in ipairs(G.meshes) do if m.color[1] == 1 then white = white + 1 else dark = dark + 1 end end assert(dark > 0 and dark == white, "each its own: " .. dark .. ", " .. white)
    -- a map without any light is drawn as if all of it were bright (the engine's mat_fullbright)
    CreateClientConVar("mat_fullbright", "0"):SetString("1") dofile(dir .. "/cl_clouds.lua") G.asked = 0 eq(W.LightAt(0, 0, 0).x, 1, "white") eq(G.asked, 0, "without a question") GetConVar("mat_fullbright"):SetString("0") within(W.LightAt(500, 0, 0).x, .47, .49, "and with light") eq(G.asked, 1, "with one") W.Clouds.Configure(true)
    -- RTX lights them by itself
    toRTX() G.asked = 0 local e = newBody() film(1.2, falls(e)) eq(G.asked, 0, "questions in RTX")
end
-- Wet soles and spots stay where they are through both switches, on the same mesh, with Source's picture there and the tag here; not in the refraction, which
-- shows nothing of dry ground.
S.source_prints = function()
    staged() GROUND = 2 local tag = RTXWater_Data.spray.wet.texture for i = 1, 6 do W.Prints.Drop(nil, nil, 1500 + 20 * i, 0, 10, 1) NOW = NOW + .2 end eq(W.Prints.count, 6, "spots")
    film(.3) assert(drawnIn("view", tag) > 20, "in RTX") local marks = W.Prints.marks toSource() eq(W.Prints.marks, marks, "the same ones") eq(W.Prints.count, 6, "all of them")
    G.meshes = {} film(.3) local n = drawnIn("view", WET_) assert(n > 20, "in Source") eq(drawnIn("view", tag), 0, "no tag") eq(drawnIn("_rt_WaterReflection", WET_), n, "in the mirror") eq(drawnIn("_rt_WaterRefraction"), 0, "not in the refraction")
    toRTX() G.meshes = {} film(.3) assert(drawnIn("view", tag) > 20, "in RTX again") eq(drawnIn("view", WET_), 0, "nothing of Source's") eq(W.Prints.count, 6, "all of them")
    toSource() film(60) eq(W.Prints.count, 0, "dry in time, in Source too") eq(W.Prints.mesh, nil, "and given back")
end
-- Lua's own solver has nothing to draw in Source, which has the map's water: its surface stays, is not drawn and not tessellated, and the rings run on. What the
-- game leaves no wake of gets one of ours with its picture, wider and fainter: seen from above, only where the lake is all round it, gone in two seconds.
S.source_wakes = function()
    staged({core = false}) local down, tag = {x = 0, y = 0, z = -1}, W.Surface.mat.kv["$basetexture"] local function blast(x, y, deep) W.Ripples.Blast(plane, x, y or 0, deep or -20, 200) end
    blast(0) film(.3) eq(#G.quads, 0, "none in RTX, where the waves are real") assert(drawnIn("view", tag) > 0, "which draws the surface") assert(W.Ripples.stats.tiles > 0 and #W.Ripples.meshes > 0, "with waves in it")
    blast(100) toSource() G.quads, G.meshes = {}, {} blast(-300) film(1)
    local first, last for _, q in ipairs(G.quads) do eq(q.view, "view", "on the surface, which neither the mirror nor the refraction shows") if q.x == -300 then first, last = first or q, q eq(q.bound, "effects/splashwake1", "the engine's own") within(q.z, .3, .4, "on the water") end end
    assert(first, "a wake of a blast over the water") assert(last.w > first.w * 3 and last.a < first.a and last.a > 0, "wider and fainter") for _, m in ipairs(G.meshes) do assert(m.bound ~= tag, "a surface of ours in " .. m.view) end
    eq(W.Ripples.stats.tiles, 0, "nothing tessellated") eq(#W.Ripples.meshes, 0, "...") assert(W.Ripples.Count() > 0, "though the rings run on") film(4) G.quads = {} film(.2) eq(#G.quads, 0, "gone")
    -- at the shore, where it would lie on the land, there is none, nor seen from under water; at most 32 at once
    blast(2046) film(.2) eq(#G.quads, 0, "at the shore") blast(0) EYE.z = -40 film(.2) eq(#G.quads, 0, "from below") EYE.z = 60 for i = 1, 80 do blast(20 * i - 800, 300) end film(.1) G.quads = {} film(1 / 120) eq(#G.quads, 32, "at once")
    -- a corpse that falls in leaves one. Under a shot, a thing, a player who goes in and a blast in the water there is one of the game's own already
    film(5) local e = newBody() G.quads = {} film(1.2, falls(e)) assert(#G.quads > 0, "a corpse's") gone(e) film(5) G.quads = {} local player = Ragdoll("player") player.IsPlayerV = true
    for i, x in ipairs {player, Thing(40, 40, 40)} do x:place(0, 0, 200) hook.Run("OnEntityCreated", x) film(1.2, falls(x)) gone(x) film(5) eq(#G.quads, 0, i == 1 and "a player's" or "a crate's") end W.Ripples.Shot(plane, 0, 0, down, 1) blast(500, 0, 20) film(.5) eq(#G.quads, 0, "a shot's, a blast's in the water") film(5)
    -- with the waves of bodies switched off none, nor the ones from before when they are on again; and none with the core, whose waves the renderer shows
    blast(0) W.cv.interaction:SetString("0") W.Refresh() G.quads = {} blast(0) film(.2) eq(#G.quads, 0, "switched off") W.cv.interaction:SetString("1") W.Refresh() film(.2) eq(#G.quads, 0, "and on again") toRTX() G.meshes = {} W.Ripples.Shot(plane, 0, 0, down, 1) film(.3) assert(drawnIn("view", tag) > 0 and W.Ripples.stats.tiles > 0, "the surface and its waves again") W.Stop() eq(G.live, 0, "and all given back")
    staged() toSource() blast(0) film(.5) eq(#G.quads, 0, "with the core")
end
-- What Source shows of the core is the height of its waves. So the core makes its meshes as coarse as they go, at the player's rate also while its drops fly, and
-- nobody asks in every frame where wet things are, whom only the path tracer shows. RTX is as it was.
S.source_cost = function()
    staged({convars = {rtx_water_interaction_quality = "3"}}) local e = newBody() film(1.4, falls(e)) G.flying = true
    local function second() G.updates = {} CALLS = {} film(1, function(t) e:place(10 * t, 0, -2 + math.sin(6 * t)) end) local n = G.updates[1].n for _, u in ipairs(G.updates) do eq(u.n, n, "one detail") end return #G.updates, n end
    local rate, n = second() within(rate, 118, 121, "RTX: an update a frame while drops fly") eq(n, 16, "High") toSource() film(.1) rate, n = second() within(rate, 58, 62, "Source: sixty a second") eq(n, 4, "as coarse as it goes")
    -- on the way back the switch gives its word a moment before it asks for tracing: the first traced picture has the fine ones
    local asked = true NativeLoaderRenderer = {status = function() return asked, asked end} toRTX() G.updates = {} film(.2) eq(W.source, true, "still Source's picture") eq(G.updates[#G.updates].n, 16, "made ready") asked = false film(.1) eq(W.source, false, "RTX's")
    -- (also where another add-on answers for the hook before every picture, so that RTX Water's is never asked)
    asked = true toSource() film(.1) toRTX() hook.Remove("PreRender", "RTXWater_Return") film(.1) eq(W.source, true, "Source's till then") asked = false film(1 / 120) eq(W.source, false, "and RTX's with the first view") eq(bit.band(Material("water/lake").flags, 4), 4, "with its water") NativeLoaderRenderer = nil
    rate, n = second() within(rate, 118, 121, "and back") eq(n, 16, "...")
    -- (Ultra simulates finer waves with its finer mesh, and every step is drawn)
    W.cv.quality:SetString("4") W.Refresh() toSource() film(.1) rate, n = second() within(rate, 118, 121, "Ultra") eq(n, 32, "keeps its detail") W.cv.quality:SetString("3") W.Refresh() toRTX() G.flying = nil gone(e) film(3)
    -- wet things: a crate that has dripped off and dries in the air, carried about
    local p = Thing(30, 30, 30) p:place(0, 300, -3) hook.Run("OnEntityCreated", p) film(1) film(16, function() p:place(0, 300, 80) end)
    local function carried() local calls = WETS CALLS = {} film(1, function(t) p:place(30 * t, 300, 80) end) return WETS - calls, CALLS.GetWorldTransformMatrix or 0 end
    local told, asked = carried() assert(told > 100 and asked > 100, "RTX: in every frame") toSource() film(.3) told, asked = carried() within(told, 4, 7, "Source: as it dries") within(asked, 4, 7, "and as few questions") toRTX() told, asked = carried() assert(told > 100, "RTX again") assert(W.Wet(p), "it is wet all the while")
end

assert(S[scenario], "unknown scenario " .. scenario)
S[scenario]()
print("PASS " .. scenario)
