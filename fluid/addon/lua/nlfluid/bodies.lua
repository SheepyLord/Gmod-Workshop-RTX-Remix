-- MIT. Who walks, runs or drives through the matter, and what flies through it: told twenty times a second, the nearest thirty-two that move, and only while
-- there is matter near them. People are two capsules, legs and trunk; everything else is one along its box.
local F = RTXFluid
local C = F.Capsules
local B = {MOST = 32, SLOW = 20, NEAR = 260, told = 0, around = {}}
F.Bodies = B

local max, min = math.max, math.min
local numbers = {}                       -- ten a body, kept and written over
local last = setmetatable({}, {__mode = "k"}) -- where each was: {at, time, speed}

-- The places near which somebody can be in the way: sources and what is left of blasts, those within 200 units of each other as one. Eight are enough.
local function places(now)
    local list = {}
    local function add(at, reach)
        for _, p in ipairs(list) do
            if p.at:DistToSqr(at) < 200 * 200 then p.reach = max(p.reach, reach) return end
        end
        if #list < 8 then list[#list + 1] = {at = at, reach = reach} end
    end
    local S = F.Sources
    for i = 1, S.count do local s = S.list[i] if s.at then add(s.to, s.radius + B.NEAR) end end
    for _, p in ipairs(F.Blasts.places) do
        if now - p.time < F.Blasts.REMEMBER and not p.wave then add(p.at, p.reach * 2 + B.NEAR) end
    end
    return list
end
local function counts(ent)
    if not IsValid(ent) or ent:IsDormant() or IsValid(ent:GetParent()) or ent:GetNoDraw() then return false end
    if C.Character(ent) then return not ent:IsPlayer() or ent:Alive() end
    if ent:IsVehicle() then return true end
    local class = ent:GetClass()
    return class:sub(1, 12) == "prop_physics" or class == "func_physbox" or ent:GetMoveType() == MOVETYPE_VPHYSICS
end
-- Whoever is near, twice a second: walking there takes longer.
function B.Look(now)
    local found, seen = {}, {}
    for _, p in ipairs(places(now)) do
        for _, ent in ipairs(ents.FindInSphere(p.at, p.reach)) do
            if not seen[ent] then
                seen[ent] = true
                if counts(ent) then found[#found + 1] = ent end
            end
        end
    end
    B.around = found
end

local from, to = Vector(), Vector()
local count = 0
local function add(a, b, radius, speed)
    if count >= B.MOST then return end
    local i = count * 10
    numbers[i + 1], numbers[i + 2], numbers[i + 3] = a.x, a.y, a.z
    numbers[i + 4], numbers[i + 5], numbers[i + 6] = b.x, b.y, b.z
    numbers[i + 7], numbers[i + 8], numbers[i + 9], numbers[i + 10] = radius, speed.x, speed.y, speed.z
    count = count + 1
end
-- How fast it goes, by where it was: the client knows no speed of most things.
local function speed(ent, at, now)
    local l = last[ent]
    if not l then last[ent] = {at = Vector(at.x, at.y, at.z), time = now, speed = Vector()} return end
    local since = now - l.time
    if since < 0.01 then return l.speed end
    if since > 0.5 or at:DistToSqr(l.at) > 400 * 400 then l.speed:Zero() else l.speed:Set((at - l.at) / since) end -- (else it was put there)
    l.at:Set(at) l.time = now
    return l.speed
end
local function person(ent, at, v)
    local mins, maxs = ent:OBBMins(), ent:OBBMaxs()
    local high, wide = maxs.z - mins.z, min(maxs.x - mins.x, maxs.y - mins.y) * 0.5
    if high < wide * 2.5 then -- (a headcrab, somebody who lies down)
        local r = max(4, wide * 0.7)
        from:SetUnpacked(at.x, at.y, at.z + mins.z + r)
        to:SetUnpacked(at.x, at.y, at.z + max(mins.z + r, maxs.z - r))
        return add(from, to, r, v)
    end
    local legs, trunk = wide * 0.55, wide * 0.75
    from:SetUnpacked(at.x, at.y, at.z + mins.z + legs) to:SetUnpacked(at.x, at.y, at.z + mins.z + high * 0.45)
    add(from, to, legs, v)
    from:SetUnpacked(at.x, at.y, at.z + mins.z + high * 0.5) to:SetUnpacked(at.x, at.y, at.z + maxs.z - trunk)
    add(from, to, trunk, v)
end
function B.Tell(now)
    count = 0
    local eye, moving = EyePos(), {}
    for _, ent in ipairs(B.around) do
        if IsValid(ent) then
            local at = ent:GetPos()
            local v = speed(ent, at, now)
            if v and v:LengthSqr() > B.SLOW * B.SLOW then moving[#moving + 1] = {ent = ent, at = at, v = v, far = at:DistToSqr(eye)} end
        end
    end
    if #moving > B.MOST then table.sort(moving, function(a, b) return a.far < b.far end) end
    for _, m in ipairs(moving) do
        if count >= B.MOST then break end
        local ent = m.ent
        if C.Character(ent) and not ent:IsRagdoll() then person(ent, m.at, m.v)
        else
            local part = C.Of(ent)[1]
            C.Place(ent, part, from, to)
            add(from, to, part.radius, m.v)
        end
    end
    -- (none is told once; the renderer forgets the list by itself soon after)
    if count == 0 and B.told == 0 then return end
    B.told = count
    F.native.SetBodies(numbers, count)
end
function B.Stop()
    B.around, B.told = {}, 0
    table.Empty(last)
end
