-- Keep the feet on the ground (the user's request of 2026-12-22; the native loader's ADR 0463).
--
-- A dance is made for one body: it holds that body's pelvis height, and turns the bones of any other by the
-- same angles. Legs of another length, another ankle, a high heel or a model that stands higher over its own
-- origin then put the soles over or under the floor, and by another amount in each pose. Until now every
-- dance was lowered by one constant, and the slider for it was not connected.
--
-- Here the server reads the dancer's skeleton in the reference pose and the shape of its feet when a dance
-- starts. It runs through the built frames once (heights only, a few milliseconds a tick while the countdown
-- holds the reference pose) and poses two bodies in each: the dancer's, and the one dances are made on, whose
-- legs are known. The first says how far this character is over or under the floor, the second what the motion
-- means by it: on the ground, in a jump, on a stage. The pelvis then goes where this body is as high over the
-- floor as the motion has its own.
--
-- The motion's own floor is not clean either. What lasts is an error and is taken out. A rise of less than
-- about a second is a jump and keeps its height, unless it is too small to be one. Heights far from the floor
-- (a stage's platform, a flight, a performer hidden under the stage) stay as authored.
--
-- Two sides pose a dancer: the server for everyone, and the client of the player who started the dance for
-- itself (cl_menu.lua, apply_local_built_sample). Both ask Ground.Offset below, with the same numbers: the
-- server sends that player what it worked out, before the dance begins.

MMDVMDNPC = MMDVMDNPC or {}
MMDVMDNPC.Ground = MMDVMDNPC.Ground or {}
local Ground = MMDVMDNPC.Ground

-- Lengths are Source units for a body whose pelvis stands BodyHeight over its soles in the reference pose;
-- other bodies scale them with that height.
Ground.BodyHeight = 42.6
Ground.Window = 0.5                              -- seconds before and after a frame that decide where its floor is
Ground.SmallRise, Ground.JumpRise = 1.2, 2.4     -- a rise that stays under the first is an error, one over the second a jump
Ground.FullShift, Ground.NoShift = 10, 20        -- corrected in full up to the first, left as authored from the second
Ground.Smooth = 2 / 30                           -- seconds, the deviation of the smoothing of that floor
Ground.Follow = 1 / 30                           -- the same for what the two bodies differ by
Ground.MaxFloorGap, Ground.MaxFloorRise = 6, 4   -- how far under and over the origin the floor may be at the start spot
Ground.RampSeconds = 0.4                         -- heights that become ready during a dance are eased in
Ground.HullInset = 0.21                          -- how far a Model Hotloader body shape stays inside the shoe
Ground.CarrierSole = 2.4                         -- where a Model Hotloader NPC or player model has its soles when its rig is not here

local PREFIX = "ValveBiped.Bip01_"
-- The body dances are made on: the importer's (cl_import_data.lua), much like MMD's standard model. How high its pelvis
-- is over the soles, and its left leg from there: forward, to the side, up.
Ground.MotionPelvis = 43.11
Ground.MotionLeg = { Thigh = { -1.09, 3.17, -3.59 }, Calf = { -1.13, 3.17, -19.92 }, Foot = { -1.64, 3.17, -36.63 }, Toe0 = { 3.07, 2.91, -42.48 } }
-- What can carry the body besides its feet: the bone, and the least and the most its surface is away from it there
-- (from the body shapes of 286 imported characters). A dance made for another body never puts those exactly on the
-- floor, so they only have to be able to touch it.
local SEAT = { { "L_Thigh", 2.5, 3.6 }, { "R_Thigh", 2.5, 3.6 }, { "Pelvis", 2.5, 5 } }
local FIRM = { { "L_Calf", 1.2, 1.9 }, { "R_Calf", 1.2, 1.9 }, { "Spine4", 2.7, 4.6 } }
-- These may also dip into the floor while something else carries the body: a hand that does is better than feet that
-- float. "up" moves the point up from the bone in the reference pose, "on" further along the limb.
local SOFT = {
    { "L_UpperArm", 1.4, 2.2 }, { "R_UpperArm", 1.4, 2.2 }, { "L_Forearm", 0.9, 1.3 }, { "R_Forearm", 0.9, 1.3 },
    { "L_Hand", 0.7, 1.7 }, { "R_Hand", 0.7, 1.7 }, { "L_Hand", 0.5, 1.2, on = 3.5 }, { "R_Hand", 0.5, 1.2, on = 3.5 },
    { "Head1", 3.5, 5, up = 4 },
}
-- How deep a hand, the foot of a shin that lies, and the feet of a dancer who sits on the floor may be in it.
local SOFT_DIP, FOOT_DIP, SEAT_DIP = 4, 6, 2.5
Ground.BoneNames = {
    "Pelvis", "Spine4", "L_Thigh", "R_Thigh", "L_Calf", "R_Calf", "L_Foot", "R_Foot", "L_Toe0", "R_Toe0",
    "L_UpperArm", "R_UpperArm", "L_Forearm", "R_Forearm", "L_Hand", "R_Hand", "Head1",
}

local sin, cos, sqrt, min, max, floor, abs = math.sin, math.cos, math.sqrt, math.min, math.max, math.floor, math.abs
local RAD = math.pi / 180

local function smoothstep(low, high, value)
    local t = (value - low) / (high - low)
    if t <= 0 then return 0 end
    if t >= 1 then return 1 end
    return t * t * (3 - 2 * t)
end

-- ---------------------------------------------------------------------------
-- The player's choices.
-- ---------------------------------------------------------------------------
if CLIENT then
    local L = MMDVMDNPC.L or function(key) return key end
    -- User info, so the server knows them for every way to start a dance (the tool, the buttons, the wheel, a group),
    -- and a change is seen in the dance that plays. New names: the old slider's saved value never did anything.
    local feetVar = CreateClientConVar("mmd_vmd_npc_ground_feet", "1", true, true, L("mmd_vmd_npc.ui.ground_feet"))
    local heightVar = CreateClientConVar("mmd_vmd_npc_height_offset", "0", true, true, L("mmd_vmd_npc.ui.height_offset"))

    function Ground.Choices()
        return feetVar:GetBool(), math.Clamp(heightVar:GetFloat(), -32, 32)
    end
else
    function Ground.Choices(ply)
        if not IsValid(ply) or ply.GetInfoNum == nil then return true, 0 end
        return (tonumber((ply:GetInfoNum("mmd_vmd_npc_ground_feet", 1))) or 1) ~= 0,
            math.Clamp(tonumber((ply:GetInfoNum("mmd_vmd_npc_height_offset", 0))) or 0, -32, 32)
    end
end

-- What to add to the pelvis' height in a frame, between the built frames `lower` and `upper` (indices). `ground` is
-- {base, offsets, since}: base puts the soles of the reference pose on the floor, offsets[i] is the rest per frame.
function Ground.Offset(ground, ply, lower, upper, fraction, now)
    local feet, height = Ground.Choices(ply)
    if not feet or not ground or not ground.base then
        return (MMDVMDNPC.DefaultPelvisZOffset or -2.5) + height
    end
    local offsets, frame = ground.offsets, 0
    if offsets and lower then
        frame = offsets[lower] or 0
        frame = frame + ((offsets[upper] or frame) - frame) * (fraction or 0)
        local age = (now or CurTime()) - (ground.since or 0)
        if age < Ground.RampSeconds then frame = frame * smoothstep(0, Ground.RampSeconds, age) end
    end
    return ground.base + frame + height
end

-- The same for the reference pose the countdown holds and blends from.
function Ground.RestOffset(ground, ply)
    local feet, height = Ground.Choices(ply)
    if not feet or not ground or not ground.base then return 0 end
    return ground.base + height
end

-- ---------------------------------------------------------------------------
-- The body: which joints matter, and the points that can touch the floor.
-- ---------------------------------------------------------------------------

-- The directions a foot can be looked at from below: how far the toe points down (degrees), and its roll.
local LOOKS = {
    { -45, 0 }, { -20, 0 }, { 0, 0 }, { 20, 0 }, { 40, 0 }, { 60, 0 }, { 80, 0 },
    { 0, -15 }, { 0, 15 }, { 0, -30 }, { 0, 30 }, { 30, -20 }, { 30, 20 }, { 60, -20 }, { 60, 20 },
}

-- The few points of a foot's shape (cloud: {x, y, z, x, y, z, ...} in the reference pose) that are lowest in some pose.
function Ground.SupportPoints(cloud, fx, fy)
    local points, taken = {}, {}
    for _, look in ipairs(LOOKS) do
        local tilt, roll = look[1] * RAD, look[2] * RAD
        local along, across, down = sin(tilt), cos(tilt) * sin(roll), cos(tilt) * cos(roll)
        local dx, dy = fx * along - fy * across, fy * along + fx * across
        local best, at
        for i = 1, #cloud, 3 do
            local reach = cloud[i] * dx + cloud[i + 1] * dy - cloud[i + 2] * down
            if best == nil or reach > best then best, at = reach, i end
        end
        if at and not taken[at] then
            taken[at] = true
            points[#points + 1] = { cloud[at], cloud[at + 1], cloud[at + 2] }
        end
    end
    return points
end

-- rest: {ids = {name = bone}, bones = {[bone] = {parent, r = {9 numbers, rows}, x, y, z}}} in the reference pose, in the
-- dancer's own frame. animated: the set of bones the dance turns. shape: {sole, L = cloud, R = cloud} or nil.
-- nil when it is no body with a pelvis and feet.
function Ground.NewBody(rest, animated, shape)
    if not istable(rest) or not istable(rest.bones) then return nil end
    local ids, bones = rest.ids or {}, rest.bones
    local root = ids.Pelvis
    if not root or not bones[root] or not animated[root] then return nil end
    if not (ids.L_Foot and ids.R_Foot and bones[ids.L_Foot] and bones[ids.R_Foot]) then return nil end

    local sole = shape and tonumber(shape.sole) or 0
    local tall = bones[root].z - sole
    if tall < 5 or bones[ids.L_Foot].z >= bones[root].z or bones[ids.R_Foot].z >= bones[root].z then return nil end
    local size = tall / Ground.BodyHeight

    local body = {
        size = size, sole = sole, animated = animated, joints = 0, core = 0,
        bone = {}, parent = {}, slot = {}, rest = {}, turns = {},
        ax = {}, ay = {}, az = {}, height = {},
        feet = {}, seat = { n = 0 }, firm = { n = 0 }, soft = { n = 0 },
    }
    local jointOf = {}

    -- The joint that carries a bone: itself when the dance turns it, else the nearest ancestor it turns.
    local function joint(bone)
        local guard = 0
        while bone and bone >= 0 and bones[bone] and not animated[bone] and guard < 128 do
            bone, guard = bones[bone].parent, guard + 1
        end
        if not bone or bone < 0 or not bones[bone] then return nil end
        if jointOf[bone] then return jointOf[bone] end
        local b, up = bones[bone], nil
        if bone ~= root then
            up = joint(b.parent)
            if not up then return nil end
        end
        local r, x, y, z = b.r, b.x, b.y, b.z
        local rel, ox, oy, oz = r, x, y, z
        if up then
            local p = bones[body.bone[up]]
            local q = p.r
            local dx, dy, dz = x - p.x, y - p.y, z - p.z
            ox, oy, oz = q[1] * dx + q[4] * dy + q[7] * dz, q[2] * dx + q[5] * dy + q[8] * dz, q[3] * dx + q[6] * dy + q[9] * dz
            rel = {}
            for row = 0, 2 do
                for col = 1, 3 do
                    rel[row * 3 + col] = q[row + 1] * r[col] + q[row + 4] * r[col + 3] + q[row + 7] * r[col + 6]
                end
            end
        end
        local n = body.joints + 1
        body.joints, body.bone[n], body.parent[n], body.slot[n] = n, bone, up or 0, (n - 1) * 7 + 1
        local at = (n - 1) * 12
        for k = 1, 9 do body.rest[at + k] = rel[k] end
        body.rest[at + 10], body.rest[at + 11], body.rest[at + 12] = ox, oy, oz
        jointOf[bone], body.turns[bone] = n, true
        return n
    end

    -- A point of the reference pose, carried by a bone, in its joint's own frame.
    local function add(group, bone, x, y, z, least, most)
        local n = joint(bone)
        if not n then return nil end
        local b = bones[body.bone[n]]
        local r, dx, dy, dz = b.r, x - b.x, y - b.y, z - b.z
        local at = group.n * 6
        group.n = group.n + 1
        group[at + 1] = n
        group[at + 2] = r[1] * dx + r[4] * dy + r[7] * dz
        group[at + 3] = r[2] * dx + r[5] * dy + r[8] * dz
        group[at + 4] = r[3] * dx + r[6] * dy + r[9] * dz
        group[at + 5] = (least or 0) * size
        group[at + 6] = (most or 0) * size
        return n
    end

    if joint(root) ~= 1 then return nil end
    for _, side in ipairs({ "L", "R" }) do
        local ankle = bones[ids[side .. "_Foot"]]
        local toeBone = ids[side .. "_Toe0"]
        local toe = toeBone and bones[toeBone] or nil
        local fx, fy, length = 1, 0, 0
        if toe then
            fx, fy = toe.x - ankle.x, toe.y - ankle.y
            length = sqrt(fx * fx + fy * fy)
            if length > 0.5 * size then fx, fy = fx / length, fy / length else fx, fy, length, toe = 1, 0, 0, nil end
        end
        local foot = { n = 0, shin = { n = 0 } }
        body.feet[#body.feet + 1] = foot
        local knee = ids[side .. "_Calf"] and bones[ids[side .. "_Calf"]]
        if knee then
            add(foot.shin, ids[side .. "_Calf"], knee.x, knee.y, knee.z)
            add(foot.shin, ids[side .. "_Foot"], ankle.x, ankle.y, ankle.z)
        end
        local cloud = shape and shape[side]
        local points
        if istable(cloud) and #cloud >= 12 then
            points = Ground.SupportPoints(cloud, fx, fy)
        else
            -- No shape known: a shoe from behind the ankle to past the toe bone.
            local tip = max(5.6 * size, length + 1.8 * size)
            points = {}
            for _, p in ipairs({ { -1.6, 0.8 }, { -1.6, -0.8 }, { 3.6, 1.1 }, { 3.6, -1.1 }, { 0, 0, true } }) do
                local along, across = p[3] and tip or p[1] * size, p[2] * size
                points[#points + 1] = { ankle.x + fx * along - fy * across, ankle.y + fy * along + fx * across, sole }
            end
        end
        for _, p in ipairs(points) do
            local ahead = (p[1] - ankle.x) * fx + (p[2] - ankle.y) * fy
            local carrier = toe and ahead > length and animated[toeBone] and toeBone or ids[side .. "_Foot"]
            add(foot, carrier, p[1], p[2], p[3])
        end
        if foot.n == 0 then return nil end
    end
    for _, group in ipairs({ { body.seat, SEAT }, { body.firm, FIRM } }) do
        for _, part in ipairs(group[2]) do
            local b = ids[part[1]] and bones[ids[part[1]]]
            if b then add(group[1], ids[part[1]], b.x, b.y, b.z, part[2], part[3]) end
        end
    end
    -- Everything after these joints hangs on the chest and is only looked at when it can reach the floor.
    local chest = ids.Spine4 and bones[ids.Spine4] and joint(ids.Spine4) or 1
    body.core = body.joints
    local reach = 0
    for _, part in ipairs(SOFT) do
        local b = ids[part[1]] and bones[ids[part[1]]]
        if b then
            local x, y, z = b.x, b.y, b.z + (part.up or 0) * size
            local elbow = part.on and bones[ids[string.sub(part[1], 1, 2) .. "Forearm"] or -1]
            if elbow then
                local dx, dy, dz = b.x - elbow.x, b.y - elbow.y, b.z - elbow.z
                local length = sqrt(dx * dx + dy * dy + dz * dz)
                if length > 0 then
                    local k = part.on * size / length
                    x, y, z = x + dx * k, y + dy * k, z + dz * k
                end
            end
            add(body.soft, ids[part[1]], x, y, z, part[2], part[3])
            local path, bone, guard, px, py, pz = 0, ids[part[1]], 0, x, y, z
            while bone and bone >= 0 and bones[bone] and bone ~= ids.Spine4 and bone ~= root and guard < 64 do
                local c = bones[bone]
                path = path + sqrt((px - c.x) ^ 2 + (py - c.y) ^ 2 + (pz - c.z) ^ 2)
                px, py, pz, bone, guard = c.x, c.y, c.z, c.parent, guard + 1
            end
            local c = bones[bone or -1]
            if c then path = path + sqrt((px - c.x) ^ 2 + (py - c.y) ^ 2 + (pz - c.z) ^ 2) end
            reach = max(reach, path + part[3] * size)
        end
    end
    body.chest, body.reach = chest, reach

    -- Two dancers of one build share its heights when these numbers are the same.
    local numbers = { string.format("%.2f", sole) }
    for i = 1, body.joints * 12 do numbers[#numbers + 1] = string.format("%.2f", body.rest[i]) end
    for _, foot in ipairs(body.feet) do
        for i = 1, foot.n * 6 do numbers[#numbers + 1] = string.format("%.2f", foot[i]) end
    end
    body.key = table.concat(numbers, " ")
    return body
end

-- The motion's own body, for the same built frames: the bones of `rest` with their turns in the reference pose, on the
-- legs above. Everything over the legs is the character's own, in the motion's size.
function Ground.MotionRest(rest, size)
    local ids, bones = rest.ids, rest.bones
    local pelvis, fx, fy = bones[ids.Pelvis], 0, 0
    for _, side in ipairs({ "L", "R" }) do
        local ankle, toe = bones[ids[side .. "_Foot"]], bones[ids[side .. "_Toe0"] or -1]
        if toe then fx, fy = fx + toe.x - ankle.x, fy + toe.y - ankle.y end
    end
    local length = sqrt(fx * fx + fy * fy)
    if length > 0.5 * size then fx, fy = fx / length, fy / length else fx, fy = 1, 0 end
    local ratio = Ground.MotionPelvis / (Ground.BodyHeight * size)
    local out = { ids = ids, bones = {} }
    for id, b in pairs(bones) do
        out.bones[id] = {
            parent = b.parent, r = b.r,
            x = (b.x - pelvis.x) * ratio, y = (b.y - pelvis.y) * ratio, z = Ground.MotionPelvis + (b.z - pelvis.z) * ratio,
        }
    end
    for part, at in pairs(Ground.MotionLeg) do
        for side, sign in pairs({ L = 1, R = -1 }) do
            local b = out.bones[ids[side .. "_" .. part] or -1]
            if b then b.x, b.y, b.z = fx * at[1] - fy * at[2] * sign, fy * at[1] + fx * at[2] * sign, Ground.MotionPelvis + at[3] end
        end
    end
    return out
end

-- ---------------------------------------------------------------------------
-- The height of one frame.
-- ---------------------------------------------------------------------------

-- Poses the joints first..last from one built frame's bones (seven numbers each: bone, p, y, r, x, y, z). Only heights are
-- wanted, so each joint keeps one row of its rotation: how much each of its axes points up.
local function pose(body, bones, first, last)
    local bone, parent, slot, rest = body.bone, body.parent, body.slot, body.rest
    local ax, ay, az, height = body.ax, body.ay, body.az, body.height
    for j = first, last do
        local id, up, at = bone[j], parent[j], (j - 1) * 12
        local packet = slot[j] -- where its seven numbers begin
        if bones[packet] ~= id then
            packet = nil
            for k = 1, #bones, 7 do
                if bones[k] == id then
                    packet, slot[j] = k, k
                    break
                end
            end
        end
        local vx, vy, vz, z = 0, 0, 1, 0
        if up > 0 then vx, vy, vz, z = ax[up], ay[up], az[up], height[up] end
        local ox, oy, oz = rest[at + 10], rest[at + 11], rest[at + 12]
        if packet then ox, oy, oz = ox + bones[packet + 4], oy + bones[packet + 5], oz + bones[packet + 6] end
        height[j] = z + vx * ox + vy * oy + vz * oz
        local u1 = vx * rest[at + 1] + vy * rest[at + 4] + vz * rest[at + 7]
        local u2 = vx * rest[at + 2] + vy * rest[at + 5] + vz * rest[at + 8]
        local u3 = vx * rest[at + 3] + vy * rest[at + 6] + vz * rest[at + 9]
        if packet then
            local p, y, r = bones[packet + 1] * RAD, bones[packet + 2] * RAD, bones[packet + 3] * RAD
            local sp, cp, sy, cy, sr, cr = sin(p), cos(p), sin(y), cos(y), sin(r), cos(r)
            local a, b = u1 * cy + u2 * sy, u2 * cy - u1 * sy
            local c = a * sp + u3 * cp
            u1, u2, u3 = a * cp - u3 * sp, c * sr + b * cr, c * cr - b * sr
        end
        ax[j], ay[j], az[j] = u1, u2, u3
    end
end

local function point_height(body, group, at)
    local j = group[at + 1]
    return body.height[j] + body.ax[j] * group[at + 2] + body.ay[j] * group[at + 3] + body.az[j] * group[at + 4]
end

-- How low a group's surface is at least, and how low it can be.
local function lowest(body, group)
    local sure, able = math.huge, math.huge
    for at = 0, (group.n - 1) * 6, 6 do
        local z = point_height(body, group, at)
        sure, able = min(sure, z - group[at + 5]), min(able, z - group[at + 6])
    end
    return sure, able
end

-- How far a frame's body is over (+) or under (-) the floor, with the soles of its reference pose on it; 0 when it can
-- stand, kneel, sit or lie there as it is.
function Ground.FrameHeight(body, bones)
    pose(body, bones, 1, body.core)
    local size, sole = body.size, body.sole
    local seatSure, seatAble = lowest(body, body.seat)
    local firmSure, firmAble = lowest(body, body.firm)
    seatSure, seatAble, firmSure, firmAble = seatSure - sole, seatAble - sole, firmSure - sole, firmAble - sole
    -- A dancer who sits on the floor shares the error between the hips and the feet.
    local dip = SEAT_DIP * (1 - smoothstep(size, 4 * size, (seatSure + seatAble) * 0.5))
    -- `under` is how deep something has to be in the floor, `over` how high everything has to be over it.
    local others = min(seatAble, firmAble)
    local under, over = min(seatSure, firmSure), others
    for side = 1, #body.feet do
        local foot = body.feet[side]
        local z = lowest(body, foot) - sole
        -- A shin that lies with a knee or the hips about as low as its foot (kneeling, sitting on the heels, legs stretched
        -- out) has a foot that carries nothing, and its toes are often in the floor, in MMD as well.
        local free = 0
        if foot.shin.n == 2 then
            local rise = point_height(body, foot.shin, 0) - point_height(body, foot.shin, 6)
            free = FOOT_DIP * (1 - smoothstep(4 * size, 8 * size, rise)) * (1 - smoothstep(4 * size, 8 * size, others - z))
        end
        under, over = min(under, z + max(dip, free) * size), min(over, z + free * size)
    end
    if body.soft.n > 0 and body.height[body.chest] - body.reach - sole < over then
        pose(body, bones, body.core + 1, body.joints)
        local softSure, softAble = lowest(body, body.soft)
        local carried = 1 - smoothstep(3 * size, 8 * size, over)
        under = min(under, softSure - sole + (0.5 + (SOFT_DIP - 0.5) * carried) * size)
        over = min(over, softAble - sole)
    end
    if over > 0 then return over end
    if under < 0 then return under end
    return 0
end

-- ---------------------------------------------------------------------------
-- From heights to what the pelvis is moved by.
-- ---------------------------------------------------------------------------

-- The smallest (sign 1) or largest (sign -1) value within `half` places of each, over values[from..to].
local function slide(values, from, to, half, sign, out, queue)
    local head, tail, incoming = 1, 0, from
    for i = from, to do
        local last = min(to, i + half)
        while incoming <= last do
            local value = values[incoming] * sign
            while tail >= head and values[queue[tail]] * sign >= value do tail = tail - 1 end
            tail = tail + 1
            queue[tail] = incoming
            incoming = incoming + 1
        end
        while queue[head] < i - half do head = head + 1 end
        out[i] = values[queue[head]]
    end
end

-- values[from..to] into out, each a mean of its neighbours by a bell curve with that deviation (in frames).
local function smooth(values, from, to, deviation, out)
    local radius, kernel, total = math.ceil(3 * deviation), {}, 0
    for k = 0, radius do
        kernel[k] = math.exp(-0.5 * (k / deviation) ^ 2)
        total = total + kernel[k] * (k > 0 and 2 or 1)
    end
    for i = from, to do
        local sum = values[i] * kernel[0]
        for k = 1, radius do sum = sum + (values[max(from, i - k)] + values[min(to, i + k)]) * kernel[k] end
        out[i] = sum / total
    end
end

-- heights: how high the dancer's body is over the floor in each frame as it is built (Ground.FrameHeight). motion: the same
-- for the motion's own body. starts: the set of indices that begin after a pose cut. size: the motion body's.
-- Returns what to add to the pelvis' height per frame.
function Ground.Correction(heights, motion, starts, fps, size)
    local n, rate = #heights, max(1, tonumber(fps) or 30)
    local half = max(1, floor(Ground.Window * rate + 0.5))
    local small, jump, tiny = Ground.SmallRise * size, Ground.JumpRise * size, 0.1 * size
    local base, level, line, apart, aside, queue, out = {}, {}, {}, {}, {}, {}, {}
    for i = 1, n do apart[i] = heights[i] - motion[i] end
    local from = 1
    for index = 2, n + 1 do
        if index > n or starts[index] then
            local to = index - 1
            -- The motion's floor under a frame: the highest of the lowest heights around it. It follows whatever lasts, and
            -- passes under every rise shorter than the window.
            slide(motion, from, to, half, 1, base, queue)
            slide(base, from, to, half, -1, level, queue)
            -- A rise that is too small to be a jump belongs to the floor as well.
            for i = from, to do base[i] = motion[i] end
            local i = from
            while i <= to do
                if motion[i] - level[i] > small then
                    local a, b, peak = i, i, 0
                    while b <= to and motion[b] - level[b] > small do
                        peak = max(peak, motion[b] - level[b])
                        b = b + 1
                    end
                    b = b - 1
                    i = b + 1
                    while a > from and motion[a - 1] - level[a - 1] > tiny and motion[a - 1] - level[a - 1] < motion[a] - level[a] do a = a - 1 end
                    while b < to and motion[b + 1] - level[b + 1] > tiny and motion[b + 1] - level[b + 1] < motion[b] - level[b] do b = b + 1 end
                    local share = 1 - smoothstep(small, jump, peak)
                    for k = a, b do base[k] = min(base[k], level[k] + (motion[k] - level[k]) * share) end
                else
                    i = i + 1
                end
            end
            smooth(base, from, to, Ground.Smooth * rate, line)
            smooth(apart, from, to, Ground.Follow * rate, aside)
            -- A floor near the ground is taken for the ground; one far from it is a stage and stays.
            for k = from, to do
                out[k] = -aside[k] - line[k] * (1 - smoothstep(Ground.FullShift * size, Ground.NoShift * size, abs(line[k])))
            end
            from = index
        end
    end
    return out
end

-- ---------------------------------------------------------------------------
-- The work, in slices.
-- ---------------------------------------------------------------------------

-- body: the dancer's (Ground.NewBody). rest: the skeleton it was made from.
function Ground.NewJob(built, body, rest, pelvisBone)
    local job = { built = built, pelvisBone = pelvisBone, frames = built.frames or {}, body = body, fps = built.fps, heights = {}, motion = {}, done = 0 }
    job.motionBody = Ground.NewBody(Ground.MotionRest(rest, body.size), body.animated, { sole = 0 }) or body
    return job
end

-- Runs a job for about `seconds`; true when job.offsets is there.
function Ground.RunJob(job, seconds)
    local frames, heights, motion = job.frames, job.heights, job.motion
    local n, stop = #frames, SysTime() + seconds
    while job.done < n do
        local last = min(n, job.done + 32)
        for i = job.done + 1, last do
            local frame = frames[i]
            local bones = istable(frame) and frame.bones or {}
            heights[i], motion[i] = Ground.FrameHeight(job.body, bones), Ground.FrameHeight(job.motionBody, bones)
        end
        job.done = last
        if last < n and SysTime() >= stop then return false end
    end
    -- A built file whose frames are still being read (sv_cache.lua): the ones there are done, and the rest come.
    if MMDVMDNPC.BuiltLoaders and MMDVMDNPC.BuiltLoaders[job.built] then return false end
    local starts, first = {}, floor(tonumber(job.built.frame_start) or 0)
    for frame in pairs(MMDVMDNPC.BuiltPoseCuts(job.built, job.pelvisBone)) do starts[frame - first + 1] = true end
    job.offsets = Ground.Correction(heights, motion, starts, job.fps, job.motionBody.size)
    return true
end

-- As text for the network: hundredths of a unit, each as the step from the frame before in one byte, or in three when it
-- does not fit. Both sides use what comes out of Decode, so they hold the same numbers.
function Ground.Encode(offsets)
    local parts, buffer, last = {}, {}, 0
    for i = 1, #offsets do
        local value = max(-32000, min(32000, floor(offsets[i] * 100 + 0.5)))
        local step = value - last
        if step >= -127 and step <= 127 then
            buffer[#buffer + 1] = string.char(step + 127)
        else
            local raw = value + 32768
            buffer[#buffer + 1] = string.char(255, floor(raw / 256), raw % 256)
        end
        last = value
        if #buffer >= 2048 then
            parts[#parts + 1] = table.concat(buffer)
            buffer = {}
        end
    end
    parts[#parts + 1] = table.concat(buffer)
    return table.concat(parts)
end

function Ground.Decode(text, count)
    local offsets, last, at, length = {}, 0, 1, #text
    for i = 1, count do
        if at > length then return nil end
        local step = string.byte(text, at)
        at = at + 1
        if step == 255 then
            if at + 1 > length then return nil end
            local high, low = string.byte(text, at, at + 1)
            last, at = high * 256 + low - 32768, at + 2
        else
            last = last + step - 127
        end
        offsets[i] = last / 100
    end
    return offsets
end

if CLIENT then
    -- What the server worked out, by the dancer's entity index: a message comes when a dance starts (the base alone) and
    -- when its heights are ready.
    Ground.Received = Ground.Received or {}

    net.Receive("mmdvmd_ground", function()
        local index, base, count = net.ReadUInt(16), net.ReadFloat(), net.ReadUInt(24)
        local ground = { base = net.ReadBool() and base or nil, since = CurTime() }
        if count > 0 then
            local size = net.ReadUInt(16)
            local text = util.Decompress(net.ReadData(size) or "", count * 3)
            ground.offsets = text and Ground.Decode(text, count) or nil
        end
        Ground.Received[index] = ground
    end)

    function Ground.ForEntity(ent)
        return Ground.Received[ent:EntIndex()]
    end
    return
end

-- ---------------------------------------------------------------------------
-- The server's part.
-- ---------------------------------------------------------------------------
local queue = Ground.Queue or {}
Ground.Queue = queue
Ground.Results = Ground.Results or setmetatable({}, { __mode = "k" })
Ground.Shapes = Ground.Shapes or {}

-- The bones that matter and all above them, as the engine poses them now, in the dancer's own frame and without its
-- scale: the engine scales bone manipulations as it scales the bones.
function Ground.Capture(ent)
    local scale = ent.GetModelScale and ent:GetModelScale() or 1
    if scale <= 0 then scale = 1 end
    local inverse = Matrix()
    inverse:SetTranslation(ent:GetPos())
    inverse:SetAngles(ent:GetAngles())
    inverse:InvertTR()
    local rest = { ids = {}, bones = {}, scale = scale, model = string.lower(tostring(ent:GetModel() or "")) }
    for _, name in ipairs(Ground.BoneNames) do
        local bone = ent:LookupBone(PREFIX .. name)
        rest.ids[name] = bone
        while bone and bone >= 0 and not rest.bones[bone] do
            local matrix = ent:GetBoneMatrix(bone)
            if not matrix then return nil end
            matrix = inverse * matrix
            local r = {}
            for col = 1, 3 do
                local x, y, z = matrix:GetField(1, col), matrix:GetField(2, col), matrix:GetField(3, col)
                local length = sqrt(x * x + y * y + z * z)
                if length < 1e-6 then return nil end
                r[col], r[col + 3], r[col + 6] = x / length, y / length, z / length
            end
            rest.bones[bone] = {
                parent = ent:GetBoneParent(bone), r = r,
                x = matrix:GetField(1, 4) / scale, y = matrix:GetField(2, 4) / scale, z = matrix:GetField(3, 4) / scale,
            }
            bone = rest.bones[bone].parent
        end
    end
    return rest
end

-- The feet of a Model Hotloader character: its rig holds the foot's shape, and how far over the entity's origin the
-- floor of the PMX is (2.4 units for every NPC and player model of its).
local function rig_shape(rest)
    local skeletons = MMDVMDNPC.Skeletons
    local rig = skeletons and skeletons.RigForModel and skeletons.RigForModel(rest.model) or nil
    if not istable(rig) then
        local carrier = skeletons and skeletons.CarrierKey16 and skeletons.CarrierKey16(rest.model)
        return carrier and { origin = Ground.CarrierSole, L = {}, R = {} } or nil
    end
    local shape = { origin = tonumber(rig.actorOrigin) or 0, L = {}, R = {} }
    for _, item in ipairs(istable(rig.bodies) and rig.bodies or {}) do
        for _, side in ipairs({ "L", "R" }) do
            if istable(item) and item.name == PREFIX .. side .. "_Foot" and istable(item.hull) and rest.ids[side .. "_Foot"] then
                local cloud = {}
                for _, p in ipairs(item.hull) do
                    local x, y, z = tonumber(istable(p) and p[1]), tonumber(istable(p) and p[2]), tonumber(istable(p) and p[3])
                    if x and y and z then cloud[#cloud + 1], cloud[#cloud + 2], cloud[#cloud + 3] = x, y, z end
                end
                shape[side][1] = { bone = rest.ids[side .. "_Foot"], cloud = cloud }
            end
        end
    end
    return shape
end

-- The feet of any other model, from its files: the vertices that follow a foot or toe bone, in that bone's frame.
-- util.GetModelMeshes would give them too, with a kilobyte of tables for every vertex of the model.
local function float32(a, b, c, d)
    local exponent = (d % 128) * 2 + floor(c / 128)
    if exponent == 0 then return 0 end
    return (d >= 128 and -1 or 1) * math.ldexp(1 + ((c % 128) * 65536 + b * 256 + a) / 8388608, exponent - 127)
end

local function read_feet(rest, mdl, vvd)
    -- studiohdr_t: the bones' count and place; mstudiobone_t: 216 bytes each, the matrix from the model to the bone at 96.
    if mdl:Read(4) ~= "IDST" or vvd:Read(4) ~= "IDSV" then return nil end
    mdl:Seek(156)
    local count, first = mdl:ReadLong() or 0, mdl:ReadLong() or 0
    local shape, parts = { L = {}, R = {} }, {}
    for _, side in ipairs({ "L", "R" }) do
        for _, name in ipairs({ side .. "_Foot", side .. "_Toe0" }) do
            local bone = rest.ids[name]
            if bone and bone < count then
                local part = { bone = bone, cloud = {} }
                mdl:Seek(first + bone * 216 + 96)
                for k = 1, 12 do part[k] = mdl:ReadFloat() or 0 end
                parts[bone] = part
                shape[side][#shape[side] + 1] = part
            end
        end
    end
    -- vertexFileHeader_t: where the vertices are; mstudiovertex_t: 48 bytes, three weights, three bones, their number, the place.
    vvd:Seek(56)
    local from, to = vvd:ReadLong() or 0, vvd:ReadLong() or 0
    local left = to > from and floor((to - from) / 48) or 0
    vvd:Seek(from)
    local byte = string.byte
    while left > 0 do
        local take = min(left, 4096)
        local text = vvd:Read(take * 48)
        if not text or #text < take * 48 then break end
        left = left - take
        for at = 0, (take - 1) * 48, 48 do
            local b1, b2, b3, used = byte(text, at + 13, at + 16)
            if parts[b1] or used > 1 and parts[b2] or used > 2 and parts[b3] then
                for k = 0, min(used, 3) - 1 do
                    local part = parts[k == 0 and b1 or k == 1 and b2 or b3]
                    if part and float32(byte(text, at + k * 4 + 1, at + k * 4 + 4)) >= 0.5 then
                        local x, y = float32(byte(text, at + 17, at + 20)), float32(byte(text, at + 21, at + 24))
                        local z, cloud = float32(byte(text, at + 25, at + 28)), part.cloud
                        for row = 0, 8, 4 do cloud[#cloud + 1] = part[row + 1] * x + part[row + 2] * y + part[row + 3] * z + part[row + 4] end
                    end
                end
            end
        end
    end
    return shape
end

local function mesh_shape(rest)
    local path = string.StripExtension(rest.model)
    local mdl, vvd = file.Open(path .. ".mdl", "rb", "GAME"), file.Open(path .. ".vvd", "rb", "GAME")
    local ok, shape = false, nil
    if mdl and vvd then ok, shape = pcall(read_feet, rest, mdl, vvd) end
    if mdl then mdl:Close() end
    if vvd then vvd:Close() end
    return ok and shape or nil
end

-- A model's feet, kept for the session, in the frames of the bones that carry them.
function Ground.Shape(rest)
    local shape = Ground.Shapes[rest.model]
    if shape == nil then
        shape = rig_shape(rest) or mesh_shape(rest) or false
        Ground.Shapes[rest.model] = shape
    end
    return shape or nil
end

-- The same feet in the reference pose: {sole, L = cloud, R = cloud}. Nothing known: soles at the origin, where Source's
-- own models have them.
function Ground.PlaceFeet(shape, rest)
    local pelvis, ankle = rest.bones[rest.ids.Pelvis or -1], rest.bones[rest.ids.L_Foot or -1]
    local feet, bottom = { sole = shape and shape.origin or 0, L = {}, R = {} }, nil
    if not shape or not pelvis or not ankle then return feet end
    for _, side in ipairs({ "L", "R" }) do
        local out = feet[side]
        for _, part in ipairs(shape[side]) do
            local b, cloud = rest.bones[part.bone], part.cloud
            for i = 1, b and #cloud or 0, 3 do
                local x, y, z = cloud[i], cloud[i + 1], cloud[i + 2]
                local r, n = b.r, #out
                out[n + 1] = b.x + r[1] * x + r[2] * y + r[3] * z
                out[n + 2] = b.y + r[4] * x + r[5] * y + r[6] * z
                out[n + 3] = b.z + r[7] * x + r[8] * y + r[9] * z
                bottom = min(bottom or out[n + 3], out[n + 3])
            end
        end
    end
    if not bottom then return feet end
    local sole = bottom
    if shape.origin then
        -- Barefoot versions stand over the PMX's floor, thick soles in it: the shape decides when it says so clearly.
        local size = (pelvis.z - shape.origin) / Ground.BodyHeight
        sole = bottom - Ground.HullInset * size
        if abs(sole - shape.origin) <= 0.4 * size then sole = shape.origin end
    end
    -- A sole a third of the leg away from the ankle is something else.
    if ankle.z <= sole or ankle.z - sole > 0.35 * (pelvis.z - sole) then
        feet.L, feet.R = {}, {}
        return feet
    end
    for _, out in ipairs({ feet.L, feet.R }) do
        for i = 3, #out, 3 do out[i] = out[i] + sole - bottom end
    end
    feet.sole = sole
    return feet
end

-- How far the floor is from the origin of a standing character: on a slope an edge of its box stands and its origin hangs
-- over the ground, and some stand a little in the floor. Further down is a ledge, further up something else.
function Ground.FloorGap(ent)
    local origin = ent:GetPos()
    for _, above in ipairs({ 18, 2 }) do
        local trace = util.TraceLine({
            start = origin + Vector(0, 0, above),
            endpos = origin - Vector(0, 0, Ground.MaxFloorGap),
            mask = MASK_SOLID,
            filter = function(hit)
                return not (hit == ent or hit:IsPlayer() or hit:IsNPC() or hit:IsWeapon() or hit:IsRagdoll())
            end,
        })
        if trace.Hit and not trace.StartSolid then
            local gap = trace.HitPos.z - origin.z
            if gap <= Ground.MaxFloorRise then return math.abs(gap) > 0.1 and gap or 0 end
        end
    end
    return 0
end

local function send(state)
    local ply, ground = state.initiator, state.ground
    if not IsValid(ply) or not IsValid(state.ent) then return end
    local data = ground.data
    net.Start("mmdvmd_ground")
        net.WriteUInt(state.ent:EntIndex(), 16)
        net.WriteFloat(ground.base or 0)
        net.WriteUInt(data and #ground.offsets or 0, 24)
        net.WriteBool(ground.base ~= nil)
        if data then
            net.WriteUInt(#data, 16)
            net.WriteData(data, #data)
        end
    net.Send(ply)
end

local function use_result(state, result)
    state.ground.offsets, state.ground.data, state.ground.since = result.offsets, result.data, CurTime()
    send(state)
end

-- Works out a dance's heights when they are wanted and not there yet: at its start, or when the player turns the
-- setting on while it plays.
local function want_offsets(state)
    local ground = state.ground
    if not ground or not ground.body or ground.offsets or ground.job then return end
    if not Ground.Choices(state.initiator) then return end
    local results = Ground.Results[state.built]
    if not results then
        results = {}
        Ground.Results[state.built] = results
    end
    local result = results[ground.body.key]
    if not result then
        result = { waiting = {} }
        results[ground.body.key] = result
        queue[#queue + 1] = { result = result, work = Ground.NewJob(state.built, ground.body, ground.rest, ground.pelvisBone) }
    end
    if result.offsets then
        use_result(state, result)
    elseif result.waiting then
        ground.job = result
        result.waiting[#result.waiting + 1] = state
    end
end

-- Reads the dancer's body from the reference pose it holds. False when that is the body already known.
local function read_body(state)
    local ent, built, ground = state.ent, state.built, state.ground
    local rest = Ground.Capture(ent)
    if not rest then return false end
    -- The countdown already holds the pose at its height (HoldRest).
    for _, b in pairs(rest.bones) do b.z = b.z - (ground.held or 0) end
    local animated = {}
    local first = istable(built.frames) and built.frames[1] or nil
    local bones = istable(first) and first.bones or {}
    for k = 1, #bones, 7 do animated[bones[k]] = true end
    local body = Ground.NewBody(rest, animated, Ground.PlaceFeet(Ground.Shape(rest), rest))
    if not body or ground.body and ground.body.key == body.key then return false end
    ground.body, ground.rest, ground.base = body, rest, -body.sole + (ground.gap or 0) / rest.scale
    ground.offsets, ground.data, ground.job = nil, nil, nil
    return true
end

-- A model this cannot read is no reason for a dance not to start: it is lowered by the constant then.
local function measure(state)
    local ok, changed = pcall(read_body, state)
    if ok then return changed end
    ErrorNoHalt("[MMD VMD] could not measure " .. tostring(state.ent:GetModel()) .. ": " .. tostring(changed) .. "\n")
    return false
end

-- A dance starts: its dancer holds the reference pose and no bone is manipulated yet.
function Ground.Start(state)
    local ent = state.ent
    state.ground = { since = 0, started = CurTime(), pelvisBone = ent:LookupBone(PREFIX .. "Pelvis") }
    if state.ground.pelvisBone then
        state.ground.gap = Ground.FloorGap(ent)
        measure(state)
    end
    send(state)
    want_offsets(state)
    Ground.HoldRest(ent, state)
end

-- What to add to the pelvis' height while the countdown blends from the reference pose into a frame (weight: its share). The
-- legs of the poses between the two bend at their own pace, so each is measured.
function Ground.BlendOffset(ground, ply, frame, index, weight, now)
    local whole, rest = Ground.Offset(ground, ply, index, index, 0, now), Ground.RestOffset(ground, ply)
    local feet, height = Ground.Choices(ply)
    local body, bones = ground and ground.body, istable(frame) and frame.bones or {}
    if not feet or not body or not ground.base then return rest + (whole - rest) * weight end
    local between = {}
    for k = 1, #bones, 7 do
        if body.turns[bones[k]] then
            local n = #between
            local p, y, r = MMDVMDNPC.PartialRotation(bones[k + 1], bones[k + 2], bones[k + 3], weight)
            between[n + 1], between[n + 2], between[n + 3], between[n + 4] = bones[k], p, y, r
            between[n + 5], between[n + 6], between[n + 7] = bones[k + 4] * weight, bones[k + 5] * weight, bones[k + 6] * weight
        end
    end
    -- As high over the floor as the frame is in the end, by its share.
    local over = Ground.FrameHeight(body, bones) + whole - ground.base - height
    return ground.base + height + over * weight - Ground.FrameHeight(body, between)
end

-- Puts the reference pose of the countdown on the floor as well.
function Ground.HoldRest(ent, state)
    local ground = state.ground
    if not ground or not ground.pelvisBone or not ent.ManipulateBonePosition then return end
    local z = Ground.RestOffset(ground, state.initiator)
    if ground.held == z then return end
    ground.held = z
    ent:ManipulateBonePosition(ground.pelvisBone, Vector(0, 0, z))
end

-- Each tick of the countdown. A dancer that was still dancing when this dance started is measured again: the engine may
-- answer with bones up to a tenth of a second old.
function Ground.Countdown(ent, state, now)
    local ground = state.ground
    if not ground then return end
    if not ground.checked and now - ground.started >= 0.15 then
        ground.checked = true
        local held = (tonumber(state.delayUntil) or 0) - now > (tonumber(MMDVMDNPC.StartTransitionSeconds) or 0)
        if held and ground.pelvisBone and measure(state) then
            send(state)
            want_offsets(state)
        end
    end
    Ground.HoldRest(ent, state)
end

-- Each server tick: the dances' unfinished heights, a few milliseconds at a time, more once a dance has begun.
function Ground.Think()
    local now = CurTime()
    for _, state in pairs(MMDVMDNPC.Playbacks or {}) do want_offsets(state) end
    local item = queue[1]
    if not item then return end
    local late = #queue > 1
    for _, state in ipairs(item.result.waiting) do
        if (tonumber(state.delayUntil) or 0) - now < (MMDVMDNPC.StartTransitionSeconds or 0) then late = true end
    end
    local seconds = MMDVMDNPC.WorkSeconds(late and 0.8 or 0.35, late and 0.012 or 0.006)
    if not seconds then return end
    local ok, finished = pcall(Ground.RunJob, item.work, seconds)
    MMDVMDNPC.WorkDone()
    if ok and not finished then return end
    table.remove(queue, 1)
    local result = item.result
    local waiting = result.waiting
    result.waiting = nil
    if not ok then
        ErrorNoHalt("[MMD VMD] could not work out the heights of a dance: " .. tostring(finished) .. "\n")
        return
    end
    local text = Ground.Encode(item.work.offsets)
    local data = util.Compress(text)
    if data and #data < 60000 then
        result.offsets, result.data = Ground.Decode(text, #item.work.offsets), data
        for _, state in ipairs(waiting) do
            if MMDVMDNPC.Playbacks and MMDVMDNPC.Playbacks[state.ent] == state then use_result(state, result) end
        end
    end
end
hook.Add("Think", "MMDVMDNPCGround", Ground.Think)
