-- MIT. Liquid blood (blood.lua.md). A hit that Blood Overhaul RTX is about to draw as sprites (nativeloader/blood_impacts.lua) goes to the simulation in
-- the client module instead. This file answers what that wants to know of the map, and leaves the marks where drops come down, with the stains, colours
-- and budgets there are. Nothing of it runs while nothing flies.
local BO = BloodOverhaul
if not BO or not BO.Stamp then return end
local B = { questions = 0, landed = 0, missed = 0, marks = 0, let_go = 0 }
RTXFluidBlood, BO.Liquid = B, B
local want = CreateClientConVar("rtx_fluid_blood", "1", true, false, "Liquid blood with RTX. 0: the drops of before", 0, 1)
local HOOK, THINGS = "RTXFluid.Blood", "RTXFluid.BloodThings"
B.ASKS, B.TIME, B.FAR = 40, .0003, 1500 -- traces in a picture, and the time for them in seconds; from farther away the sprites do
B.DROPS = 7 -- for each of the sprites: the knots of threads are drops to be, and most are small
local WATER = bit.bor(CONTENTS_WATER or 32, CONTENTS_SLIME or 16)
-- What blood comes down on: all that is solid but people, and the face of water, where it is gone.
local MASK = bit.bor(bit.band(MASK_SOLID or 33570827, bit.bnot(CONTENTS_MONSTER or 33554432)), WATER)

local api, again, running, woken, last = nil, 0, false, false, CurTime()
local from, to, hit = Vector(), Vector(), {}
local ray = { start = from, endpos = to, mask = MASK, output = hit }
local start

-- ---- Colours ----
-- The simulation knows 32 colours by number. A drop has its hit's, so its stain can have the same.
local MOST = 32
local slots, numbered, used = {}, {}, 0
local function linear(c)
    c = math.Clamp(c / 255, 0, 1)
    return c <= .04045 and c / 12.92 or ((c + .055) / 1.055) ^ 2.4
end
local function tell(slot)
    local c = BO.ConVars.droplets:GetBool() and BO.Colour(slot.code, slot.index) or BO.StockColour(slot.code)
    if api and c then api.BloodColour(slot.number, linear(c.r), linear(c.g), linear(c.b)) end
end
local function slot_of(code, index)
    local key = code * 64 + index
    local slot = slots[key]
    if not slot then
        local number = used
        if used < MOST then
            used = used + 1
        else -- the one that has not been used for longest
            local oldest
            for k, s in pairs(slots) do
                if not oldest or s.at < slots[oldest].at or s.at == slots[oldest].at and k < oldest then oldest = k end
            end
            number = slots[oldest].number
            slots[oldest] = nil
        end
        slot = { code = code, index = index, number = number }
        slots[key], numbered[number] = slot, slot
        tell(slot)
    end
    slot.at = CurTime()
    return slot
end
hook.Add("NativeLoaderBloodColoursChanged", HOOK, function()
    for _, slot in pairs(slots) do tell(slot) end
end)

-- ---- Marks ----
-- Of the part's patterns those that can be one drop's: they have a core, which takes this share of their width. The others are the spatter of a whole
-- wound; as small as the mark of one drop they are a few faint dots. The long ones lie across their picture, their body so many times as long as it is
-- wide: down to the right (turn 1) or up to the right (-1).
local ROUND = { bo_blood8 = .5, dark_core_halo = .45, heavy_splash = .42, impact_dense = .55 }
local LONG = { directional_spray = { body = 1.2, turn = -1 }, long_swipe = { body = 1.15, turn = 1 } }
local ANY, round, long, run = { index = 1, core = .6 }, {}, {}, nil
for index, shape in ipairs(BO.Shapes) do
    local core, body = ROUND[shape.key], LONG[shape.key]
    if core then round[#round + 1] = { index = index, core = core } end
    if body then long[shape.key] = { index = index, body = body.body, turn = body.turn } end
    if shape.key == "heavy_splash" then run = round[#round] end
end
-- One pattern for all when the player wants no mixture, and that of its colour when each pattern has one of its own. Else any of those above.
local function mixed(slot) return round[1] ~= nil and BO.ConVars.variety:GetBool() and not BO.ColourVaries(slot.code) end
local function alone(slot) return BO.ColourVaries(slot.code) and { index = slot.index, core = .5 } or ANY end
-- They are loaded while the drops fly, as those of the sprites are (ADR 0520).
local function prepare(slot)
    if not mixed(slot) then return BO.Prepare(slot.code, alone(slot).index) end
    slot.round = round[math.random(#round)]
    BO.Prepare(slot.code, slot.round.index)
    for _, shape in pairs(long) do BO.Prepare(slot.code, shape.index) end
end
-- A drop's mark is some three times as wide as the drop, wider the harder it came, and as many times longer as it came in flat: a drop at a third of a
-- right angle leaves one that is twice as long as wide.
local function mark(slot, radius, speed, into, along, tr)
    local wide = 2 * radius * (2.2 + 1.5 * math.min(1, speed / 400))
    local longer = math.Clamp(speed / math.max(into, 1), 1, 6)
    local mix = mixed(slot)
    local shape = mix and (slot.round or round[1]) or alone(slot)
    B.marks = B.marks + 1
    local flat = mix and longer >= 1.8 and long[longer >= 2.8 and "long_swipe" or "directional_spray"]
    if flat then
        local axis = (along + tr.HitNormal:Cross(along) * flat.turn):GetNormalized()
        local length = math.Clamp(wide * longer, 1, 14)
        -- Its thick end is where the drop came down. Where there is no surface so far on, the round one below stays at that place.
        if BO.Stamp(slot.code, flat.index, length / flat.body, tr.HitPos + along * (length * .28), tr.HitNormal, nil, axis, 1) ~= false then return end
    end
    BO.Stamp(slot.code, shape.index, math.Clamp(wide / shape.core, .5, 8), tr.HitPos, tr.HitNormal, tr, longer > 1.15 and along or nil, math.min(longer, 2.5))
end

-- ---- Things that may move ----
-- Blood lies on a prop or a door as on the map until that stirs; then it comes off.
local things, carried = {}, 0
local function still(thing)
    local ent = thing.ent
    if not IsValid(ent) then return false end
    local p, a, b = ent:GetPos(), ent:GetAngles(), thing.ang
    local turned = math.abs(math.AngleDifference(a.p, b.p)) + math.abs(math.AngleDifference(a.y, b.y)) + math.abs(math.AngleDifference(a.r, b.r))
    if p:DistToSqr(thing.pos) < .04 and turned < 1.5 then return true end
    return false, ent:GetVelocity()
end
local function look_after()
    for number, thing in pairs(things) do
        local stays, velocity = still(thing)
        if not stays or CurTime() > thing.till then
            things[number], carried = nil, carried - 1
            if not stays then
                B.let_go = B.let_go + 1
                api.BloodLetGo(number, velocity and velocity.x or 0, velocity and velocity.y or 0, velocity and velocity.z or 0)
                start()
            end
        end
    end
    if carried <= 0 then
        carried = 0
        timer.Remove(THINGS)
    end
end
local function thing_of(ent)
    local number = ent:EntIndex()
    if number <= 0 or ent:IsRagdoll() or ent:IsPlayer() or ent:IsNPC() or ent.IsNextBot and ent:IsNextBot() then return end
    if ent:GetVelocity():LengthSqr() > 16 then return end -- it has its mark, and nothing stays on it
    local thing = things[number]
    if not thing or thing.ent ~= ent then
        if not thing then carried = carried + 1 end
        thing = { ent = ent }
        things[number] = thing
        timer.Create(THINGS, .1, 0, look_after)
    end
    thing.pos, thing.ang, thing.till = ent:GetPos(), ent:GetAngles(), CurTime() + 90
    return number
end

-- ---- A picture ----
local function trace(x, y, z, u, v, w)
    from:SetUnpacked(x, y, z)
    to:SetUnpacked(u, v, w)
    B.questions = B.questions + 1
    util.TraceLine(ray)
    return hit
end
-- A piece of a run, or its end: one long mark where it went.
local function ran(slot, radius, at, normal, way)
    local length, shape = way:Length(), mixed(slot) and run or alone(slot)
    local wide = math.Clamp(radius * 1.7 / shape.core, .4, 5)
    B.marks = B.marks + 1
    BO.Stamp(slot.code, shape.index, wide, at - way * .5, normal, nil, way:GetNormalized(), math.Clamp(length * 1.3 / wide, 1, 24))
end
-- What came down: whether there is something after all, what it is, and the mark. Answers whether it asked the map.
local function come_down(i)
    local kind, number, radius, x, y, z, nx, ny, nz, vx, vy, vz, _, since = api.BloodLanding(i)
    if type(number) ~= "number" then return false end
    local slot = numbered[number]
    if kind == 2 then
        if slot then ran(slot, radius, Vector(x, y, z), Vector(nx, ny, nz), Vector(vx, vy, vz)) end
        return true
    end
    -- Along its own last stretch: drops share their paths, and near a corner one may meet something else than the others.
    local on = 3 / math.max(-(vx * nx + vy * ny + vz * nz), 60)
    local tr = trace(x - vx * since, y - vy * since, z - vz * since, x + vx * on, y + vy * on, z + vz * on)
    if tr.StartSolid then tr = trace(x + nx * 2, y + ny * 2, z + nz * 2, x - nx * 3, y - ny * 3, z - nz * 3) end
    if not tr.Hit or tr.StartSolid then
        B.missed = B.missed + 1
        api.BloodMissed(i)
        return true
    end
    local at, normal, world, ent = tr.HitPos, tr.HitNormal, tr.HitWorld, tr.Entity
    local wet = bit.band(tr.Contents or 0, WATER) ~= 0
    local lands = not wet and not tr.HitSky and (world or IsValid(ent))
    local thing = lands and not world and thing_of(ent) or 0
    api.BloodLanded(i, at.x, at.y, at.z, normal.x, normal.y, normal.z, thing, lands and (world or thing > 0) or false)
    B.landed, BO.ImpactStats.landings = B.landed + 1, BO.ImpactStats.landings + 1
    -- RTX Water makes a ring where something small falls in, some twenty a second for all who ask.
    if wet and radius > .09 and RTXWater and RTXWater.Touch then RTXWater.Touch(at * 1, radius, math.sqrt(vx * vx + vy * vy + vz * vz)) end
    -- The small ones leave a mark now and then: a hit has more of them than the map has stains to give.
    if not lands or not slot or radius < .12 and math.random() > (radius / .12) ^ 3 then return true end
    local velocity = Vector(vx, vy, vz)
    local into = -velocity:Dot(normal)
    mark(slot, radius, velocity:Length(), into, (velocity + normal * into):GetNormalized(), tr)
    return true
end
local function pixels() -- how many a unit takes that is one unit away
    local me = LocalPlayer()
    local fov = IsValid(me) and me:GetFOV() or 90 -- across a picture of 4 to 3
    return ScrH() * .5 / (math.tan(math.rad(math.Clamp(fov, 5, 170)) * .5) * .75)
end
local function stop(rests)
    if not running then return end
    running, ray.filter = false, nil
    hook.Remove("Think", HOOK)
    if rests and rests < 1e6 then timer.Create(HOOK, rests + .05, 1, start) end -- what lies dries one day
end
-- The module works beside the game (blood_flow.h): what the picture before left is taken back and answered, and the next one begins.
local function frame()
    local now = CurTime()
    local passed = now - last
    if passed <= 0 then return end -- the game stands still
    local busy, landings, asks, rests = api.BloodStep()
    if type(landings) ~= "number" or not asks then
        B.reason = landings
        return stop()
    end
    if not busy and not woken then return stop(rests) end
    last, woken = now, false
    local left = B.ASKS
    for i = 1, landings do if come_down(i) then left = left - 1 end end
    local began = SysTime()
    for i = 1, math.min(asks, left) do
        if i % 4 == 0 and SysTime() - began > B.TIME then break end -- (the others are asked again)
        local tr = trace(api.BloodAsk(i))
        local n = tr.HitNormal
        if tr.StartSolid then api.BloodAnswer(i, -1)
        elseif tr.Hit then api.BloodAnswer(i, tr.Fraction, n.x, n.y, n.z)
        else api.BloodAnswer(i, 1) end
    end
    local eye = EyePos()
    local ok, why = api.BloodGo(passed, eye.x, eye.y, eye.z, pixels(), B.ASKS)
    if ok ~= true then
        B.reason = why
        stop()
    end
end
function start()
    if running or not api then return end
    running, woken = true, true -- (the time that passed since the last picture is told with the first)
    timer.Remove(HOOK)
    hook.Add("Think", HOOK, frame)
end

-- ---- What the rest of the package calls ----
local function open()
    -- The add-on's core asks for the module, but not while fire, smoke and explosions are all switched off.
    if RTXFluid and RTXFluid.Open then RTXFluid.Open() end
    local native = RTXFluidNative
    if type(native) ~= "table" or type(native.BloodOpen) ~= "function" then return false, "the fluid module is not there" end
    local ok, why = native.BloodOpen()
    if ok ~= true then return false, why end
    api = native
    for _, slot in pairs(slots) do tell(slot) end
    return true
end
-- Whether a hit here is drawn as a liquid. Else it is as before: in Vanilla (Source), with an older renderer, switched off, far away, or under water, where
-- blood does not fly.
function B.Ready(origin, distance)
    if not want:GetBool() or NativeLoaderRasterActive == true or NativeLoaderDX9Active == true then return false end
    if distance and distance > B.FAR then return false end
    if not api then
        local now = SysTime()
        if now < again then return false end
        local ok, why = open()
        B.reason = why
        if not ok then
            again = now + 10
            return false
        end
    end
    return bit.band(util.PointContents(origin), WATER) == 0
end
-- count: how many of the sprites' drops it stands for. body: what was hit, where that is solid itself and in its own blood's way. Answers false when there
-- is no room for it.
function B.Hit(origin, direction, gain, count, code, body)
    if not api then return false end
    local varies = BO.ColourVaries(code)
    local parts, made = varies and count >= 12 and 4 or 1, 0 -- where every pattern has a colour a hit has some of them
    for _ = 1, parts do
        local slot = slot_of(code, varies and math.random(#BO.Shapes) or 1)
        prepare(slot)
        local n = api.BloodHit(origin.x, origin.y, origin.z, direction.x, direction.y, direction.z, gain, math.floor(count * B.DROPS / parts), slot.number,
            math.random(1, 2147483646))
        if type(n) == "number" then made = made + n end
    end
    if made <= 0 then return false end
    if IsValid(body) then ray.filter = body end -- (the last one alone: a filter of many makes every trace dearer)
    start()
    return true
end
-- A hit that goes on for some seconds, as an artery or a thing that bleeds. id: a number of the caller's, not 0; told again it goes on from its new place.
function B.Stream(id, origin, direction, strength, seconds, code, beat)
    if not BO.Family(code) or not B.Ready(origin, EyePos():Distance(origin)) then return false end
    local way = direction:GetNormalized()
    local slot = slot_of(code, BO.ColourVaries(code) and id % #BO.Shapes + 1 or 1)
    prepare(slot)
    local ok = api.BloodStream(id, origin.x, origin.y, origin.z, way.x, way.y, way.z, strength, seconds, beat or 1.6, slot.number, id % 2147483646 + 1)
    if ok == true then start() end
    return ok == true
end
function B.End(id) if api then api.BloodEnd(id) end end
-- All of it goes at once: a cleanup of the map, a switch that was turned, Source draws.
function B.Clear()
    if not api then return end
    stop()
    timer.Remove(HOOK)
    timer.Remove(THINGS)
    things, carried, last = {}, 0, CurTime()
    api.BloodClear()
end
function B.Status()
    local s = api and api.BloodStats()
    if type(s) ~= "table" then return "liquid=off" .. (B.reason and " (" .. tostring(B.reason) .. ")" or "") end
    return string.format("liquid=%s hits=%d drops=%d/1500 pools=%d/160 triangles=%d lying=%d landed=%d missed=%d marks=%d questions=%d ms=%.2f",
        running and "flows" or "rests", s.hits, s.drops, s.pools, s.triangles, s.lying, B.landed, B.missed, B.marks, B.questions, s.ms)
end
cvars.AddChangeCallback("rtx_fluid_blood", function(_, _, new) if tonumber(new) == 0 then B.Clear() end end, HOOK)
hook.Add("NativeLoaderRendererChanged", HOOK, function(traced) if not traced then B.Clear() end end)
hook.Add("NativeLoaderShaderChanged", HOOK, function(source) if source then B.Clear() end end)
