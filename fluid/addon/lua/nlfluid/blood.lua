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
local slots, numbered, pending, dirty = {}, {}, 0, false
local function linear(c)
    c = math.Clamp(c / 255, 0, 1)
    return c <= .04045 and c / 12.92 or ((c + .055) / 1.055) ^ 2.4
end
local function tell(slot, colour)
    local c = colour or BO.DropColour(slot.code, slot.index)
    if not api or not c then return false end
    slot.dirty = nil
    if c.r == slot.r and c.g == slot.g and c.b == slot.b then return true end
    if api.BloodColour(slot.number, linear(c.r), linear(c.g), linear(c.b)) == false then
        slot.dirty, dirty = true, true
        return false
    end
    slot.r, slot.g, slot.b = c.r, c.g, c.b
    return true
end
local function release(slot)
    slots[slot.key], numbered[slot.number] = nil, nil
end
-- BloodStep describes the last completed worker frame. Hits accepted since it was started are still in
-- the queue. An old module has no mask, so wait until even the last resting pool has gone.
local function retire(mask, busy, rests)
    if type(mask) ~= "number" then
        if busy or not rests or rests < 1e6 then return end
        mask = 0
    end
    mask = bit.bor(mask, pending)
    for number, slot in pairs(numbered) do
        if bit.band(mask, bit.lshift(1, number)) == 0 then release(slot) end
    end
end
local function slot_of(code, index, colour)
    local key = BO.Family(code) .. index
    local slot = slots[key]
    if slot then
        if not slot.retiring and tell(slot, colour) then return slot end
        return -- never admit another hit on an old tint or a retiring slot
    end
    for number = 0, MOST - 1 do
        if not numbered[number] then
            slot = { code = code, index = index, key = key, number = number }
            if not tell(slot, colour) then return end
            slots[key], numbered[number] = slot, slot
            return slot, true
        end
    end
    B.pressure = (B.pressure or 0) + 1 -- let the same hit use sprites, never steal a live colour
end
hook.Add("NativeLoaderBloodColoursChanged", HOOK, function()
    for _, slot in pairs(slots) do
        local r, g, b = slot.r, slot.g, slot.b
        if not slot.retiring and (not tell(slot) or r ~= slot.r or g ~= slot.g or b ~= slot.b) then start() end
    end
end)

-- ---- Marks ----
local extra = 0 -- traces left after reserving a contact and one possible solid-start retry per landing
local function surface(tr)
    return tr and tr.Hit and not tr.StartSolid and not tr.AllSolid and tr.HitPos and tr.HitNormal and tr.HitNormal:LengthSqr() > .01
end
-- Never move an elongated stain to another receiver or through a thin wall. A failed projection leaves
-- the ordinary mark at the contact. This trace has its own result, preserving the contact in 'hit'.
local function project(at, normal, world, entity)
    B.questions = B.questions + 1
    local tr = util.TraceLine({ start = at + normal * 2, endpos = at - normal * 3, mask = MASK })
    if not surface(tr) or tr.HitSky or bit.band(tr.Contents or 0, WATER) ~= 0 then return end
    if world and not tr.HitWorld or not world and (tr.HitWorld or not IsValid(entity) or tr.Entity ~= entity) then return end
    if tr.HitNormal:Dot(normal) < .95 or math.abs((tr.HitPos - at):Dot(normal)) > .25 then return end
    return tr
end
local function stamp(...)
    if BO.Stamp(...) then B.marks = B.marks + 1 end
end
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
    local flat = mix and longer >= 1.8 and long[longer >= 2.8 and "long_swipe" or "directional_spray"]
    if flat and extra > 0 and along:LengthSqr() > .01 then
        local axis = (along + tr.HitNormal:Cross(along) * flat.turn):GetNormalized()
        local length = math.Clamp(wide * longer, 1, 14)
        -- Its thick end is where the drop came down. Where there is no surface so far on, the round one below stays at that place.
        extra = extra - 1
        local shifted = project(tr.HitPos + along * (length * .28), tr.HitNormal, tr.HitWorld, tr.Entity)
        if shifted then return stamp(slot.code, flat.index, length / flat.body, shifted.HitPos, tr.HitNormal, shifted, axis, 1) end
    end
    stamp(slot.code, shape.index, math.Clamp(wide / shape.core, .5, 8), tr.HitPos, tr.HitNormal, tr, longer > 1.15 and along or nil, math.min(longer, 2.5))
end

-- ---- Things that may move ----
-- Blood lies on a prop or a door as on the map until that stirs; then it comes off.
local things, carried = {}, 0
local function generation(ent) return ent.GetCreationID and ent:GetCreationID() end
local function still(thing)
    local ent = thing.ent
    if not IsValid(ent) or generation(ent) ~= thing.id then return false end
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
    if not thing or thing.ent ~= ent or not still(thing) then
        if thing then
            -- The same index can receive a new landing before the next motion check.
            api.BloodLetGo(number, 0, 0, 0)
            B.let_go = B.let_go + 1
        else carried = carried + 1 end
        thing = { ent = ent, id = generation(ent) }
        things[number] = thing
        timer.Create(THINGS, .1, 0, look_after)
    end
    thing.pos, thing.ang, thing.till = ent:GetPos(), ent:GetAngles(), CurTime() + 90
    return number
end

-- ---- A picture ----
-- First flight paths start at the wound or 0.3 units along its axis (Blood::torn). Only those
-- rays should ignore the body that emitted them. Contacts and subsequent flights see everyone.
local wounds = {}
local function binding(ent) return ent.GetNW2Int and ent:GetNW2Int("MMDHLGeneration", 0) or 0 end
local function exclude(origin)
    local found
    for _, w in ipairs(wounds) do
        if origin:DistToSqr(w.at) < .001 or origin:DistToSqr(w.front) < .001 or origin:DistToSqr(w.back) < .001 then
            if not w.body or (found and found ~= w.body) then return end -- ambiguous source
            found = w.body
        end
    end
    return found
end
local function trace(x, y, z, u, v, w, flight)
    from:SetUnpacked(x, y, z)
    to:SetUnpacked(u, v, w)
    ray.filter = flight and wounds[1] and exclude(from) or nil
    B.questions = B.questions + 1
    util.TraceLine(ray)
    return hit
end
-- A piece of a run, or its end: one long mark where it went.
local function ran(slot, radius, at, normal, way, number)
    local thing = things[number]
    if number > 0 and (not thing or not still(thing)) then return end
    local tr = project(at - way * .5, normal, number == 0, thing and thing.ent)
    if not tr then return end
    local length, shape = way:Length(), mixed(slot) and run or alone(slot)
    local wide = math.Clamp(radius * 1.7 / shape.core, .4, 5)
    stamp(slot.code, shape.index, wide, tr.HitPos, normal, tr, way:GetNormalized(), math.Clamp(length * 1.3 / wide, 1, 24))
end
-- What came down: whether there is something after all, what it is, and the mark.
local function come_down(i)
    local kind, number, radius, x, y, z, nx, ny, nz, vx, vy, vz, thingNumber, since = api.BloodLanding(i)
    if type(number) ~= "number" then return end
    local slot = numbered[number]
    if slot and slot.retiring then return end
    if kind == 2 then
        extra = extra + 1
        if slot then ran(slot, radius, Vector(x, y, z), Vector(nx, ny, nz), Vector(vx, vy, vz), thingNumber) end
        return
    end
    -- Along its own last stretch: drops share their paths, and near a corner one may meet something else than the others.
    local on = 3 / math.max(-(vx * nx + vy * ny + vz * nz), 60)
    local tr = trace(x - vx * since, y - vy * since, z - vz * since, x + vx * on, y + vy * on, z + vz * on)
    if tr.StartSolid then
        tr = trace(x + nx * 2, y + ny * 2, z + nz * 2, x - nx * 3, y - ny * 3, z - nz * 3)
    else extra = extra + 1 end
    local n = tr.HitNormal
    if not surface(tr) or vx * n.x + vy * n.y + vz * n.z >= 0 then
        B.missed = B.missed + 1
        api.BloodMissed(i)
        return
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
    if not lands or not slot or radius < .12 and math.random() > (radius / .12) ^ 3 then return end
    local velocity = Vector(vx, vy, vz)
    local into = -velocity:Dot(normal)
    mark(slot, radius, velocity:Length(), into, (velocity + normal * into):GetNormalized(), tr)
end
local function pixels() -- how many a unit takes that is one unit away
    local me = LocalPlayer()
    local fov = IsValid(me) and me:GetFOV() or 90 -- across a picture of 4 to 3
    return ScrH() * .5 / (math.tan(math.rad(math.Clamp(fov, 5, 170)) * .5) * .75)
end
local function stop(rests)
    if not running then return end
    running, ray.filter = false, nil
    wounds = {}
    hook.Remove("Think", HOOK)
    if rests and rests < 1e6 then timer.Create(HOOK, rests + .05, 1, start) end -- what lies dries one day
end
-- The module works beside the game (blood_flow.h): what the picture before left is taken back and answered, and the next one begins.
local function frame()
    local now = CurTime()
    local passed = now - last
    if passed <= 0 then return end -- the game stands still
    local busy, landings, asks, rests, mask = api.BloodStep()
    if type(landings) ~= "number" or not asks then
        B.reason = landings
        return B.Clear()
    end
    retire(mask, busy, rests)
    if dirty then
        dirty = false
        for _, slot in pairs(slots) do
            if slot.dirty and not slot.retiring and tell(slot) then woken = true end
        end
    end
    if not busy and not woken then return stop(rests) end
    last, woken = now, false
    local before = B.questions
    extra = B.ASKS - 2 * landings -- native hands over at most 16
    for i = 1, landings do come_down(i) end
    for i = #wounds, 1, -1 do
        local w = wounds[i]
        if now > w.untilTime or w.body and (not IsValid(w.body) or generation(w.body) ~= w.id or binding(w.body) ~= w.actor) then
            table.remove(wounds, i)
        end
    end
    local left = B.ASKS - (B.questions - before)
    local began = SysTime()
    for i = 1, math.min(asks, left) do
        if i % 4 == 0 and SysTime() - began > B.TIME then break end -- (the others are asked again)
        local x, y, z, u, v, w = api.BloodAsk(i)
        local tr = trace(x, y, z, u, v, w, true)
        local n = tr.HitNormal
        if tr.StartSolid then api.BloodAnswer(i, -1)
        elseif surface(tr) then api.BloodAnswer(i, tr.Fraction, n.x, n.y, n.z)
        else api.BloodAnswer(i, 1) end
    end
    local eye = EyePos()
    local ok, why = api.BloodGo(passed, eye.x, eye.y, eye.z, pixels(), B.ASKS)
    if ok ~= true then
        B.reason = why
        return B.Clear()
    end
    pending = 0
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
    for _, name in ipairs({ "BloodColour", "BloodHit", "BloodStep", "BloodAsk", "BloodAnswer", "BloodLanding", "BloodLanded",
        "BloodMissed", "BloodLetGo", "BloodGo", "BloodStats", "BloodClear", "BloodStream", "BloodEnd" }) do
        if type(native[name]) ~= "function" then return false, "the fluid module lacks " .. name end
    end
    local ok, why = native.BloodOpen()
    if ok ~= true then return false, why end
    api = native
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
function B.Hit(origin, direction, gain, count, code, body, sample)
    if not api or not want:GetBool() or not BO.BloodEnabled(code) then return false end
    sample = sample or BO.ImpactSample(code)
    local slot, fresh = slot_of(code, sample.index, sample.colour)
    if not slot then return false end
    local made = api.BloodHit(origin.x, origin.y, origin.z, direction.x, direction.y, direction.z, gain, count * B.DROPS, slot.number,
        math.random(1, 2147483646))
    if type(made) ~= "number" or made <= 0 then
        if fresh then release(slot) end
        return false
    end
    pending = bit.bor(pending, bit.lshift(1, slot.number))
    prepare(slot)
    if not IsValid(body) then body = nil end
    if body or wounds[1] then
        if #wounds >= 16 then table.remove(wounds, 1) end
        wounds[#wounds + 1] = { at = origin * 1, front = origin + direction * .3, back = origin - direction * .3,
            body = body, id = body and generation(body), actor = body and binding(body), human = code == 0, untilTime = CurTime() + .25 }
    end
    start()
    return true, math.ceil(made / B.DROPS)
end
-- A hit that goes on for some seconds, as an artery or a thing that bleeds. id: a number of the caller's, not 0; told again it goes on from its new place.
function B.Stream(id, origin, direction, strength, seconds, code, beat)
    if not BO.BloodEnabled(code) or not B.Ready(origin, EyePos():Distance(origin)) then return false end
    local way = direction:GetNormalized()
    local slot, fresh = slot_of(code, BO.ColourVaries(code) and BO.ConVars.variety:GetBool() and id % #BO.Shapes + 1 or 1)
    if not slot then return false end
    local ok = api.BloodStream(id, origin.x, origin.y, origin.z, way.x, way.y, way.z, strength, seconds, beat or 1.6, slot.number, id % 2147483646 + 1)
    if ok == true then
        pending = bit.bor(pending, bit.lshift(1, slot.number))
        prepare(slot)
        start()
    elseif fresh then release(slot) end
    return ok == true
end
function B.End(id) if api then api.BloodEnd(id) end end
-- World marks also accompany sprite hits. Subscribe on the first accepted hit that
-- could disagree with the game's own palette, independently of fire and smoke.
local world, retry = nil, 0
function B.WatchWorld(callback)
    if world or SysTime() < retry or BO.SourceActive() then return end
    retry = SysTime() + 10
    local native = RTXFluidNative or (RTXFluid and RTXFluid.Open and RTXFluid.Open())
    if type(native) ~= "table" or type(native.OnBloodDecal) ~= "function" then return end
    local ok, why = native.OnBloodDecal(callback)
    if ok == true then world, retry = native, 0 end
    B.worldReason = why
end
-- Stop the affected streams and material only. An older module can clear its whole pool only.
function B.Retire(human)
    local mask, other = 0, false
    for _, slot in pairs(slots) do
        if (slot.code == 0) == human then
            slot.retiring = true
            mask = bit.bor(mask, bit.lshift(1, slot.number))
        elseif not slot.retiring then other = true end
    end
    if mask == 0 then return end
    for i = #wounds, 1, -1 do if wounds[i].human == human then table.remove(wounds, i) end end
    if not other or not api.BloodRetire or api.BloodRetire(mask < 0 and mask + 4294967296 or mask) ~= true then return B.Clear() end
    pending = bit.bor(pending, mask)
    start()
end
-- All of it goes at once: a cleanup of the map, a switch that was turned, Source draws.
function B.Clear()
    if world then world.OnBloodDecal() world = nil end
    if not api then return end
    stop()
    timer.Remove(HOOK)
    timer.Remove(THINGS)
    things, carried, last = {}, 0, CurTime()
    slots, numbered, pending, dirty = {}, {}, 0, false
    api.BloodClear()
end
function B.Status()
    local s = api and api.BloodStats()
    if type(s) ~= "table" then return "liquid=off" .. (B.reason and " (" .. tostring(B.reason) .. ")" or "") end
    local held = 0
    for _ in pairs(slots) do held = held + 1 end
    return string.format("liquid=%s hits=%d drops=%d/1500 pools=%d/160 triangles=%d lying=%d landed=%d missed=%d marks=%d questions=%d ms=%.2f colours=%d/32 full=%d",
        running and "flows" or "rests", s.hits, s.drops, s.pools, s.triangles, s.lying, B.landed, B.missed, B.marks, B.questions, s.ms, held, B.pressure or 0)
end
cvars.AddChangeCallback("rtx_fluid_blood", function(_, _, new) if tonumber(new) == 0 then B.Clear() end end, HOOK)
hook.Add("NativeLoaderRendererChanged", HOOK, function(traced) if not traced then B.Clear() end end)
hook.Add("NativeLoaderShaderChanged", HOOK, function(source) if source then B.Clear() end end)
