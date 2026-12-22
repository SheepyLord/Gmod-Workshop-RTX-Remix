-- The Model Hotloader's choice of how much physics a character's hair and clothing get (mmdhl/physics_lod.lua), loaded from
-- the shipped file, with bones that count how often they are read.
-- usage: luajit hotloader_physics_lod_harness.lua <mmdhl/physics_lod.lua> <scenario>
local path, scenario = arg[1], arg[2]
local function check(ok, why) if not ok then error("FAIL " .. scenario .. ": " .. why, 2) end end
local V = {} V.__index = V
function Vector(x, y, z) return setmetatable({x = x or 0, y = y or 0, z = z or 0}, V) end
V.__sub = function(a, b) return Vector(a.x - b.x, a.y - b.y, a.z - b.z) end
V.__add = function(a, b) return Vector(a.x + b.x, a.y + b.y, a.z + b.z) end
function V:Length() return math.sqrt(self.x ^ 2 + self.y ^ 2 + self.z ^ 2) end
function V:Distance(o) return (self - o):Length() end
function V:Dot(o) return self.x * o.x + self.y * o.y + self.z * o.z end
function V:GetNormalized() local l = self:Length() return Vector(self.x / l, self.y / l, self.z / l) end
vector_origin = Vector()
local A = {} A.__index = A
function Angle(p, y, r) return setmetatable({p = p or 0, y = y or 0, r = r or 0}, A) end
function A:Forward() local y = math.rad(self.y) return Vector(math.cos(y), math.sin(y), 0) end
function math.AngleDifference(a, b) local d = (a - b) % 360 return d > 180 and d - 360 or d end
local clock, frame = 100, 1
function RealTime() return clock end
function FrameNumber() return frame end
local convars = {mmdhl_secondary_iterations = 10}
function CreateClientConVar(name, value) convars[name] = tonumber(value) end
function GetConVar(name) return {GetFloat = function() return convars[name] end, GetInt = function() return convars[name] end} end
function IsValid(e) return e ~= nil end
local me = {} function LocalPlayer() return me end
render = {GetViewSetup = function() return {origin = Vector(), angles = Angle(), fov = 90} end}
MASK_VISIBLE = 1
local wall = false
util = {TraceLine = function() return {Hit = wall, Fraction = wall and .5 or 1} end}
hook = {Run = function() end}
local applied = {}
mmdhl = {PhysicsSettingDefaults = {}, GetInstance = function() return 7 end,
    native = {SetSecondaryQuality = function(id, divisor, paused) check(id == 7, "instance") applied[#applied + 1] = divisor .. (paused and " paused" or "") return true end}}
dofile(path)

local reads, bodies, palette = 0, {}, {}
for i = 1, 36 do bodies[i] = {bone = i - 1} end
mmdhl.GetRig = function() return {bodies = bodies} end
local at, turned, held = Vector(200, 0, 0), 0, false
for i = 1, 36 do
    palette[i] = {GetTranslation = function() reads = reads + 1 return Vector(at.x, at.y, at.z + i) end, GetAngles = function() return Angle(0, turned, 0) end}
end
local ent = {IsDormant = function() return false end, WorldSpaceCenter = function() return at end, BoundingRadius = function() return 40 end,
    NearestPoint = function() return at end, GetNW2Bool = function(_, key) return key == "MMDHLPhysgunHeld" and held end}
local function step(dx, turn)
    frame, clock = frame + 1, clock + 1 / 60
    at, turned = Vector(at.x + (dx or 0), at.y, at.z), turned + (turn or 0)
    mmdhl.UpdatePhysicsLOD(ent, palette)
    return ent.MMDPhysicsLOD
end
local function quality() return applied[#applied] end

if scenario == "near" then
    -- Beside the player, and in his view within a thousand units, the answer is "everything", however fast it moves.
    for i = 1, 60 do step(0, i % 7) end
    at = Vector(900, 0, 0) for _ = 1, 60 do step(3) at = Vector(900, 0, 0) end
    check(reads == 0, reads .. " places read for nothing") check(#applied == 1 and quality() == "1", table.concat(applied, ","))
elseif scenario == "far" then
    -- Farther away it gets less, once its bones are known to stand still. Fast in place or in turn, it gets everything.
    at = Vector(1500, 0, 0)
    check(step().divisor == 1, "less before anything was known") check(reads == 36, reads .. " places read")
    check(step().divisor == 2 and quality() == "2", "still full: " .. quality())
    for _ = 1, 30 do step(.1) end check(quality() == "2", "a slow walk took everything")
    step(4) check(quality() == "1", "a fast one did not") -- 240 units a second
    for _ = 1, 60 do step(3) check(quality() == "1", "less in the middle of a fast move") end
    for _ = 1, 25 do step() check(quality() == "1", "less at once after it stopped") end
    for _ = 1, 15 do step() end check(quality() == "2", "everything half a second after it stopped")
    step(0, 3) check(quality() == "1", "a quick turn did not count") -- 180 degrees a second
    for _ = 1, 40 do step() end check(quality() == "2", "everything after the turn")
elseif scenario == "leaving" then
    -- It leaves the place near the player in a fast move: never less while it flies, and less when it lies.
    at = Vector(900, 0, 0) for _ = 1, 120 do check(step(6).divisor == 1, "less in flight at " .. at.x) end
    check(at.x > 1500, "it did not leave") for _ = 1, 40 do step() end check(quality() == "2", "everything for one that lies")
elseif scenario == "held" then
    at = Vector(1500, 0, 0) for _ = 1, 5 do step() end check(quality() == "2", "not reduced")
    held = true step() check(quality() == "1", "less in the physics gun's beam") held = false
    for _ = 1, 40 do step() end check(quality() == "2", "everything after it was let go")
elseif scenario == "hidden" then
    -- Behind a wall for two seconds it stops, and a push wakes it at once.
    wall = true at = Vector(1500, 0, 0)
    for _ = 1, 110 do step() end check(ent.MMDPhysicsLOD.suspended == false, "stopped too early")
    for _ = 1, 40 do step() end check(ent.MMDPhysicsLOD.suspended == true and quality() == "4 paused", "it did not stop: " .. quality())
    step(4) check(quality() == "1", "a push did not wake it")
elseif scenario == "off" then
    convars.mmdhl_lod_enabled = 0 at = Vector(3000, 0, 0) for _ = 1, 5 do step(5) end
    check(reads == 0 and quality() == "1" and #applied == 1, "the switch did not turn it off")
else
    error("unknown scenario " .. tostring(scenario))
end
print("PASS " .. scenario)
