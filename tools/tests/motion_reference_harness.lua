-- The Character Motion Importer's reference pose lookup (sh_core.lua) under LuaJIT, with entities whose sequences,
-- flags and arm poses are made up: which sequence a model builds and plays from, stock Half-Life 2 models included
-- (ADR 0427). One scenario per run; prints PASS <scenario>.
-- usage: luajit motion_reference_harness.lua <scenario> <the add-on's lua/mmd_vmd_npc folder>
local scenario, folder = arg[1], arg[2]
SERVER, CLIENT = true, false
local function noop() end
local function check(ok, why) if not ok then error('FAIL ' .. scenario .. ': ' .. why, 2) end end

-- ---- the game: vectors, matrices and what sh_core's top level calls ----
local V = {}
V.__index = V
function Vector(x, y, z) return setmetatable({ x = x or 0, y = y or 0, z = z or 0 }, V) end
V.__sub = function(a, b) return Vector(a.x - b.x, a.y - b.y, a.z - b.z) end
V.__add = function(a, b) return Vector(a.x + b.x, a.y + b.y, a.z + b.z) end
V.__mul = function(a, b)
    if type(a) == 'number' then return Vector(b.x * a, b.y * a, b.z * a) end
    return Vector(a.x * b, a.y * b, a.z * b)
end
function V:LengthSqr() return self.x * self.x + self.y * self.y + self.z * self.z end
function V:Length() return math.sqrt(self:LengthSqr()) end
function V:Normalize() local l = self:Length() if l > 0 then self.x, self.y, self.z = self.x / l, self.y / l, self.z / l end end
function V:Dot(o) return self.x * o.x + self.y * o.y + self.z * o.z end
function Angle(p, y, r) return { p = p or 0, y = y or 0, r = r or 0 } end
angle_zero, vector_origin = Angle(), Vector()
function IsValid(e) return type(e) == 'table' and e.valid ~= false end
function istable(v) return type(v) == 'table' end
function isnumber(v) return type(v) == 'number' end
function isstring(v) return type(v) == 'string' end
function isfunction(v) return type(v) == 'function' end
function isbool(v) return type(v) == 'boolean' end
function math.Clamp(v, a, b) return math.max(a, math.min(b, v)) end
function string.Trim(s) return (tostring(s):gsub('^%s*(.-)%s*$', '%1')) end
function string.Replace(s, a, b) return (s:gsub(a:gsub('%p', '%%%0'), (b:gsub('%%', '%%%%')))) end
function CurTime() return 1000 end
RealTime, SysTime = CurTime, CurTime
hook = { Add = noop, Remove = noop, Run = noop }
timer = { Simple = noop, Create = noop, Remove = noop, Exists = function() return false end }
file = { Read = function() return nil end, Write = noop, Exists = function() return false end, Find = function() return {}, {} end,
    CreateDir = noop, Delete = noop, Size = function() return -1 end, Time = function() return 0 end }
util = { CRC = function(s) return tostring(#s) end, TableToJSON = function() return '{}' end, JSONToTable = function() return nil end,
    AddNetworkString = noop }
local realPrint = print
print = noop
include = function(path) return dofile(folder .. '/' .. assert(path:match('^mmd_vmd_npc/(.+)$'), path)) end
AddCSLuaFile = noop
dofile(folder .. '/sh_core.lua')
print = realPrint
local M = MMDVMDNPC

-- ---- entities: a model's sequences (name, flags, the right and left arm in that sequence's pose) ----
-- An arm hangs `fromDown` degrees from straight down, out to its side (+Y left, -Y right: the model faces +X).
local function arm_points(side, fromDown)
    local rad = math.rad(fromDown)
    local shoulder = Vector(0, 8 * side, 56)
    return shoulder, shoulder + Vector(0, 11 * math.sin(rad) * side, -11 * math.cos(rad))
end
-- A pose turned a quarter, as an Idlenoise basis is: the left arm at +X.
local function arm_points_turned(side, fromDown)
    local a, b = arm_points(side, fromDown)
    return Vector(a.y, -a.x, a.z), Vector(b.y, -b.x, b.z)
end
local BONES = { 'ValveBiped.Bip01_R_UpperArm', 'ValveBiped.Bip01_R_Forearm', 'ValveBiped.Bip01_L_UpperArm', 'ValveBiped.Bip01_L_Forearm' }
local function pose(fromDown, turned)
    local points = turned and arm_points_turned or arm_points
    local ru, rf = points(-1, fromDown)
    local lu, lf = points(1, fromDown)
    return { ru, rf, lu, lf }
end
local STUDIO_DELTA, STUDIO_POST = 0x0004, 0x0010
local function entity(model, sequences)
    local e = { model = model, seq = 0, cycle = 0 }
    function e:GetModel() return self.model end
    function e:GetPos() return Vector() end
    function e:GetAngles() return Angle() end
    function e:GetUp() return Vector(0, 0, 1) end
    function e:GetSequenceCount() return #sequences end
    function e:GetSequenceName(seq) return sequences[seq + 1] and sequences[seq + 1].name or 'Unknown' end
    function e:GetSequenceInfo(seq) local s = sequences[seq + 1] return s and { label = s.name, flags = s.flags or 0 } or nil end
    -- Source's lookup ignores case.
    function e:LookupSequence(name)
        for i, s in ipairs(sequences) do if string.lower(s.name) == string.lower(name) then return i - 1 end end
        return -1
    end
    function e:GetSequence() return self.seq end
    function e:SetSequence(seq) self.seq = seq end
    e.ResetSequence = e.SetSequence
    function e:GetCycle() return self.cycle end
    function e:SetCycle(c) self.cycle = c end
    e.ResetSequenceInfo, e.SetPlaybackRate, e.SetIK, e.FrameAdvance, e.InvalidateBoneCache, e.SetupBones = noop, noop, noop, noop, noop, noop
    function e:LookupBone(name) for i, b in ipairs(BONES) do if b == name then return i - 1 end end return nil end
    function e:GetBoneMatrix(bone)
        local s = sequences[self.seq + 1]
        local p = s and s.pose and s.pose[bone + 1]
        if not p then return nil end
        return { GetTranslation = function() return Vector(p.x, p.y, p.z) end }
    end
    return e
end

local function required(e) return M.LookupRequiredReferenceSequenceInfo(e) end
local function any(e) return M.LookupReferenceSequenceInfo(e) end

-- ---- scenarios ----
if scenario == 'mmd_port' then
    -- A port with the standard A-pose Reference (about 52.6 degrees from down): the Reference, unchanged.
    local e = entity('models/port.mdl', { { name = 'ragdoll', pose = pose(52.6) }, { name = 'Reference', pose = pose(52.6) } })
    local info = required(e)
    check(info and info.name == 'Reference', 'the Reference')
    check(not info.armsDown and not info.stockReference and not info.adaptiveReference, 'no fallback marks')
    check(any(e).name == 'Reference', 'posed in the Reference')
elseif scenario == 'citizen' then
    -- Half-Life 2's citizens: a Reference with the arms 10.5 degrees from down, no Referencef, and an idlenoise layer.
    -- Before ADR 0427 the add-on refused them ("Referencef is required but was not found").
    local e = entity('models/humans/group01/male_02.mdl', {
        { name = 'ragdoll', pose = pose(10.5) }, { name = 'idlenoise', flags = 13588, pose = pose(70) },
        { name = 'reference', pose = pose(10.5) } })
    local info = required(e)
    check(info and info.name == 'reference', 'the Reference')
    check(info.armsDown == true, 'marked: arms down, for the build to raise them')
    check(math.abs((info.armAxisAngle or 0) - 10.5) < 0.01, 'the measured arm angle')
    local posed = any(e)
    check(posed and posed.name == 'reference' and posed.basis == 'reference', 'posed in the Reference')
elseif scenario == 'referencef' then
    -- A port whose Reference holds the arms down and which ships a Referencef: the Referencef, as before.
    local e = entity('models/portf.mdl', { { name = 'Reference', pose = pose(5) }, { name = 'Referencef', pose = pose(52) } })
    local info = required(e)
    check(info and info.name == 'Referencef' and info.adaptiveReference == true, 'the Referencef')
    check(not info.armsDown, 'not marked arms down')
elseif scenario == 'hl2_npc' then
    -- Alyx, Barney: no Reference; an idlenoise that is a delta layer (flags 13588, measured in the game); a ragdoll
    -- sequence, their bind pose.
    local e = entity('models/alyx.mdl', { { name = 'ragdoll', flags = 12288, pose = pose(33.6) },
        { name = 'idle_subtle', pose = pose(33.6) }, { name = 'idlenoise', flags = 13588, pose = pose(70, true) } })
    local info = required(e)
    check(info and info.name == 'ragdoll' and info.stockReference == true, 'the ragdoll sequence stands in for a Reference')
    check(not info.armsDown, 'arms out enough: no arms-down mark')
    local posed = any(e)
    check(posed and posed.name == 'ragdoll' and posed.basis == 'reference', 'posed in the ragdoll sequence, not the idlenoise layer')
elseif scenario == 'combine' then
    -- Combine soldiers and Metrocops: no Reference and no idlenoise.
    local e = entity('models/combine_soldier.mdl', { { name = 'ragdoll', flags = 12288, pose = pose(40.3) }, { name = 'Idle_Unarmed', pose = pose(40.3) } })
    local info = required(e)
    check(info and info.name == 'ragdoll' and info.stockReference == true, 'the ragdoll sequence')
    check(any(e).name == 'ragdoll', 'posed in the ragdoll sequence')
elseif scenario == 'idlenoise_basis' then
    -- A model whose Idlenoise is a full pose turned a quarter (not a delta): it stays an Idlenoise basis for posing,
    -- and the build still needs a Reference, as before.
    local e = entity('models/turned.mdl', { { name = 'ragdoll', pose = pose(40) }, { name = 'Idlenoise', flags = 0, pose = pose(45, true) } })
    check(required(e) == nil, 'no Reference: refused as before')
    local posed = any(e)
    check(posed and posed.name == 'Idlenoise' and posed.basis == 'idlenoise', 'posed on its Idlenoise basis')
elseif scenario == 'no_pose' then
    -- Neither Reference, Idlenoise nor ragdoll: refused, as before.
    local e = entity('models/none.mdl', { { name = 'idle', pose = pose(40) } })
    check(required(e) == nil, 'refused')
else
    error('unknown scenario ' .. tostring(scenario))
end
realPrint('PASS ' .. scenario)
