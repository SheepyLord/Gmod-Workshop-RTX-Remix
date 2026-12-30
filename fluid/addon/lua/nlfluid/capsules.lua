-- MIT. A body as one to six capsules: what burns along it (kinds.lua), and what of it is in the smoke's way (bodies.lua). A character's come from its hitboxes
-- and follow its bones; a thing's lie in its box.
local F = RTXFluid
local C = {MOST = 6, models = {}, known = 0}
F.Capsules = C

local min, max, floor = math.min, math.max, math.floor
-- A vector along one of the three axes.
local function along(axis, by) return Vector(axis == 1 and by or 0, axis == 2 and by or 0, axis == 3 and by or 0) end
-- The capsule of a box: its longest side is the middle line, its radius lies between the other two.
local function capsule(mins, maxs, bone)
    local center, size = (mins + maxs) * 0.5, maxs - mins
    local length = max(size.x, size.y, size.z)
    local radius = max(1, (size.x + size.y + size.z - length) * 0.25)
    local arm = along(size.x == length and 1 or size.y == length and 2 or 3, max(0, length * 0.5 - radius))
    return {bone = bone, from = center - arm, to = center + arm, radius = radius, weight = size.x * size.y * size.z}
end

local function character(ent)
    return ent:IsPlayer() or ent:IsNPC() or ent:IsRagdoll() or ent.IsNextBot ~= nil and ent:IsNextBot()
end
C.Character = character

-- The largest hitboxes: of a person the chest, the hips and the legs.
local function fromHitboxes(ent)
    local set = ent:GetHitboxSet() or 0
    local boxes = {}
    for i = 0, min((ent:GetHitBoxCount(set) or 0), 64) - 1 do
        local bone, mins, maxs = ent:GetHitBoxBone(i, set), ent:GetHitBoxBounds(i, set)
        if bone and mins and maxs then boxes[#boxes + 1] = capsule(mins, maxs, bone) end
    end
    if #boxes == 0 then return end
    table.sort(boxes, function(a, b) return a.weight > b.weight end)
    while #boxes > C.MOST do boxes[#boxes] = nil end
    return boxes
end
-- One line through a slender thing, up to four side by side through a flat or wide one.
local function fromBox(ent, most)
    local mins, maxs = ent:OBBMins(), ent:OBBMaxs()
    local size, center = maxs - mins, (mins + maxs) * 0.5
    local order = {{size.x, 1}, {size.y, 2}, {size.z, 3}}
    table.sort(order, function(a, b) return a[1] > b[1] end)
    local length, width, depth = order[1][1], order[2][1], order[3][1]
    local count = math.Clamp(floor(width / max(depth, 24) + 0.5), 1, most)
    local radius = math.Clamp(width / (2 * count), 3, 64)
    local arm, list = along(order[1][2], max(0, length * 0.5 - radius)), {}
    for i = 1, count do
        local middle = center + along(order[2][2], width * ((i - 0.5) / count - 0.5))
        list[i] = {from = middle - arm, to = middle + arm, radius = radius}
    end
    return list
end

-- The capsules of a thing in its own frame: a list, the most important first, not to be changed. Kept by model.
function C.Of(ent)
    local model = ent:GetModel()
    local people = character(ent)
    local key = model and model:sub(1, 1) ~= "*" and (people and "c" or "p") .. model
    local list = key and C.models[key]
    if list then return list end
    list = people and fromHitboxes(ent) or fromBox(ent, 4)
    if key then
        if C.known >= 256 then C.models, C.known = {}, 0 end
        C.models[key], C.known = list, C.known + 1
    end
    return list
end
-- Where one of them is now: into two vectors.
function C.Place(ent, part, from, to)
    if part.bone then
        local matrix = ent:GetBoneMatrix(part.bone)
        if matrix then
            from:Set(matrix * part.from) to:Set(matrix * part.to)
        else
            -- (a body that was not drawn yet has no bones)
            local at, turn = ent:GetBonePosition(part.bone)
            from:Set(LocalToWorld(part.from, angle_zero, at or ent:GetPos(), turn or ent:GetAngles()))
            to:Set(LocalToWorld(part.to, angle_zero, at or ent:GetPos(), turn or ent:GetAngles()))
        end
    else
        from:Set(ent:LocalToWorld(part.from)) to:Set(ent:LocalToWorld(part.to))
    end
end
