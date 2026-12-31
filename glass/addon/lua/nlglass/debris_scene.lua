-- MIT. Bounded client-only Source snapshots. All mutations go to our Jolt mirrors, never Source.
local S = { bodies = 0, candidates = 0, queries = 0, capture_ms = 0, capture_peak_ms = 0, cooks = 0,
    examined = 0, fast_candidates = 0, fast_bodies = 0, fast_boxes = 0, peak_bodies = 0 }
local candidates, regions, states, serial, nextDiscovery = {}, {}, {}, 0, 0
local walkers, owners = {}, {} -- whose soles are told; whose a mirror's number is
local MAX_BODIES, MAX_ENTITIES, MAX_BONES, MAX_EXAMINED = 96, 128, 24, 512
local LOOKAHEAD, MAX_SWEEP, FAST_SPEED = .25, 192, 160
local currentFlags = 3
-- A player in noclip (flying through walls) or spectating passes through the world: broken glass
-- neither meets nor moves for it.
local function ghost(e)
    if not e:IsPlayer() then return false end
    local move = e:GetMoveType()
    return move == MOVETYPE_NOCLIP or move == MOVETYPE_OBSERVER
end
local function living(e)
    return IsValid(e) and ((e:IsPlayer() and e:Alive() and not ghost(e)) or
        ((e:IsNPC() or (e.IsNextBot and e:IsNextBot())) and e:Health()>0))
end
local function isPlayer(e) return IsValid(e) and e:IsPlayer() end
local function kind(e)
    if e:IsPlayer() then return (e:Alive() and not ghost(e)) and 4 or 0 end
    if (e:IsNPC() or (e.IsNextBot and e:IsNextBot())) and e:Health() > 0 then return 8 end
    local class = e:GetClass()
    local owner=e.GetOwner and e:GetOwner()
    local parent=e.GetParent and e:GetParent()
    -- What rides on a player in noclip or spectating goes through the world with it (R14's rule for the
    -- player itself): broken glass neither meets nor moves for it.
    if isPlayer(parent) and ghost(parent) then return 0 end
    -- Equipped weapons/followers are not independent Source objects. The owner's hull supplies
    -- living contact when selected; otherwise an attachment must not bypass the living-off mask.
    -- A player's weapon is never an object of its own: since R14 a flying player is not living, and
    -- its weapons pushed the broken glass under it as props (the user's report of 2026-11-14).
    if (e.IsWeapon and e:IsWeapon()) or class=="phys_bone_follower" then
        if living(owner) or living(parent) or isPlayer(owner) or isPlayer(parent) then return 0 end
    end
    return ((e.IsRagdoll and e:IsRagdoll()) or class == "prop_ragdoll" or class == "class C_ClientRagdoll" or
        class == "class C_HL2MPRagdoll" or class == "client_ragdoll") and 2 or 1
end
local function allowed(e)
    local k = kind(e)
    return k > 0 and math.floor(currentFlags / k) % 2 == 1
end
-- What never changes of an entity is asked once: a room full of furniture was asked for all of it in every frame. false: never one of ours.
local plain = setmetatable({}, {__mode = "k"})
local function described(e)
    local d = plain[e]
    if d == nil then
        local class = e:GetClass()
        d = not e:IsWorld() and not class:match("^nlglass_") and {class = class, scripted = e.IsScripted ~= nil and e:IsScripted(),
            -- A thing that only stands there: no player, nobody who lives, no weapon, no ragdoll.
            thing = not e:IsPlayer() and not (e.IsNPC and e:IsNPC()) and not (e.IsNextBot and e:IsNextBot()) and
                not (e.IsWeapon and e:IsWeapon()) and not (e.IsRagdoll and e:IsRagdoll()) and class ~= "phys_bone_follower" and not class:find("agdoll", 1, true)} or false
        plain[e] = d
    end
    return d
end
-- What nothing runs into: a light, a sprite, a sound, whatever the game says is not solid, and what is called solid by its model's shape while the model
-- has none, such as the grass that a map puts there as a prop_dynamic. The game lets everything through that; its box is only how large it looks, and
-- shards lay on it in the air (issue 90). A script's own entity may bring a shape that its model does not know of.
local shapeless = {}
local function hollow(e)
    local model = e.GetModel and e:GetModel()
    if type(model) ~= "string" or model:sub(-4):lower() ~= ".mdl" then return false end
    if shapeless[model] == nil then
        shapeless[model] = file ~= nil and file.Exists ~= nil and file.Exists(model, "GAME") and not file.Exists(model:sub(1, -5) .. ".phy", "GAME") or false
    end
    return shapeless[model]
end
-- Which model it has is asked with the look round, ten times a second; whether it is solid whenever somebody wants to know.
local function air(e, what, look)
    local solid = e.GetSolid and e:GetSolid()
    if solid == nil then return false end
    local none = solid == SOLID_NONE or e.IsSolid ~= nil and not e:IsSolid()
    if not none and solid == SOLID_VPHYSICS and what and not what.scripted then
        if look or what.hollow == nil then what.hollow = hollow(e) end
        none = what.hollow
    end
    return none and (e.GetPhysicsObjectCount and e:GetPhysicsObjectCount() or 0) == 0
end
-- Source vectors are engine objects: every component read calls into the engine. Each vector is
-- read once and the region tests run on plain numbers. Discovery may test 512 bodies against 32
-- regions; with vectors that cost milliseconds in game (PoC, 2026-11-01).
local function components(v, bound)
    if not isvector(v) then return end
    local x, y, z = v.x, v.y, v.z
    if x == x and y == y and z == z and math.abs(x) <= bound and math.abs(y) <= bound and math.abs(z) <= bound then
        return x, y, z
    end
end
local function finite(v, bound) return components(v, bound) ~= nil end
-- The bounded travel within the lookahead, and the squared speed (0 for an unusable velocity).
local function sweep(velocity)
    local x, y, z = components(velocity, 100000)
    if not x then return 0, 0, 0, 0 end
    local speed2, scale = x * x + y * y + z * z, LOOKAHEAD
    if speed2 * scale * scale > MAX_SWEEP * MAX_SWEEP then scale = MAX_SWEEP / math.sqrt(speed2) end
    return x * scale, y * scale, z * scale, speed2
end
local function near(lx, ly, lz, hx, hy, hz, sx, sy, sz)
    if sx < 0 then lx = lx + sx else hx = hx + sx end
    if sy < 0 then ly = ly + sy else hy = hy + sy end
    if sz < 0 then lz = lz + sz else hz = hz + sz end
    for i = 1, #regions do
        local r = regions[i]
        if lx <= r[4] and hx >= r[1] and ly <= r[5] and hy >= r[2] and lz <= r[6] and hz >= r[3] then return true end
    end
    return false
end
local function discover(api)
    candidates, regions, S.queries, S.examined, S.fast_candidates, S.candidates = {}, {}, 0, 0, 0, 0
    walkers = {}
    local focus = EyePos and EyePos() or vector_origin
    local raw = api.ReadRegions(finite(focus, 131072) and focus or vector_origin)
    if type(raw) ~= "table" then return end
    local seen, fast, actors, other = {}, {}, {}, {}
    for i = 1, math.min(32, #raw) do
        local lo, hi = raw[i][1], raw[i][2]
        local dx, dy, dz = (lo[1] + hi[1]) / 2 - focus.x, (lo[2] + hi[2]) / 2 - focus.y, (lo[3] + hi[3]) / 2 - focus.z
        if S.shards ~= false or dx * dx + dy * dy + dz * dz < S.FAR * S.FAR then regions[#regions + 1] = {lo[1], lo[2], lo[3], hi[1], hi[2], hi[3]} end
    end
    local things = currentFlags % 2 == 1
    local function consider(e)
        S.examined = S.examined + 1
        if seen[e] or not IsValid(e) or not e.WorldSpaceAABB then return end
        seen[e] = true
        local what = described(e)
        if not what then return end
        local mine, walks
        if what.thing then
            if not things then return end
            local parent = e.GetParent and e:GetParent()
            if isPlayer(parent) and ghost(parent) then return end
            if air(e, what, true) then return end
            mine = true
        else
            -- Whoever lives goes through the pieces with their hull unless it is asked for, but their soles meet what lies.
            mine, walks = allowed(e), S.Feet and living(e)
            if not mine and not walks then return end
        end
        local lo, hi = e:WorldSpaceAABB()
        local lx, ly, lz = components(lo, 131072)
        local hx, hy, hz = components(hi, 131072)
        if not lx or not hx then return end
        local sx, sy, sz, speed2 = sweep(e:GetVelocity())
        if not near(lx, ly, lz, hx, hy, hz, sx, sy, sz) then return end
        if walks and #walkers < S.MAX_WALKERS then walkers[#walkers + 1] = e end
        if not mine then return end
        local bucket = speed2 >= FAST_SPEED * FAST_SPEED and fast or (e:IsPlayer() and actors or other)
        if #bucket < MAX_ENTITIES then bucket[#bucket + 1] = e end
    end
    -- Scan only a bounded spatial prefix, but rank before truncating it: slow shapes/bones must
    -- not consume every mirror slot before an incoming prop. Players lead the remaining tier.
    local players = player and player.GetAll and player.GetAll() or {}
    for i = 1, math.min(MAX_ENTITIES, #players) do
        consider(players[i])
    end
    for _, r in ipairs(regions) do
        if S.examined >= MAX_EXAMINED or #fast == MAX_ENTITIES then break end
        if ents.FindInBox then
            S.queries = S.queries + 1
            -- The query must reach outside the unswept regions, or the velocity filter never
            -- sees an approaching body. Only the filter's bounded sweep can retain it.
            for _, e in ipairs(ents.FindInBox(Vector(r[1] - MAX_SWEEP, r[2] - MAX_SWEEP, r[3] - MAX_SWEEP),
                Vector(r[4] + MAX_SWEEP, r[5] + MAX_SWEEP, r[6] + MAX_SWEEP))) do
                consider(e)
                if S.examined == MAX_EXAMINED or #fast == MAX_ENTITIES then break end
            end
        end
    end
    for _, bucket in ipairs({fast, actors, other}) do
        for _, e in ipairs(bucket) do
            if #candidates == MAX_ENTITIES then break end
            candidates[#candidates + 1] = e
        end
    end
    S.fast_candidates = math.min(MAX_ENTITIES, #fast)
    S.candidates = #candidates
end
-- The shape of a thing, asked once for each model: it takes the engine milliseconds.
local shapes, known = {}, 0
local convexes
local function shaped(e, phys)
    local model = e.GetModel and e:GetModel()
    if type(model) ~= "string" or not phys.GetVolume or e:GetPhysicsObjectCount() ~= 1 then return convexes(phys) end
    local key = model .. "/" .. math.floor((phys:GetVolume() or 0) + .5)
    local got = shapes[key]
    if got == nil then
        if known >= 256 then shapes, known = {}, 0 end
        got = convexes(phys) or false;shapes[key], known = got, known + 1
    end
    return got or nil
end
convexes = function(phys)
    if not phys.GetMeshConvexes then return end
    local ok, raw = pcall(phys.GetMeshConvexes, phys)
    if not ok or type(raw) ~= "table" or #raw == 0 or #raw > (S.carries and 16 or 8) then return end
    local out, total = {}, 0
    for _, convex in ipairs(raw) do
        if #convex > 1536 then return end
        local points, seen = {}, {}
        for _, vertex in ipairs(convex) do
            local p = vertex.pos
            if not finite(p, 1024) then return end
            local key = string.format("%.4f/%.4f/%.4f", p.x, p.y, p.z)
            if not seen[key] then points[#points + 1], seen[key], total = p, true, total + 1 end
            if #points > 256 or total > 512 then return end
        end
        if #points < 4 then return end
        out[#out + 1] = points
    end
    return out
end
local function halfBounds(lo, hi)
    return Vector(math.max(.05, (hi.x - lo.x) * .5), math.max(.05, (hi.y - lo.y) * .5), math.max(.05, (hi.z - lo.z) * .5))
end
-- What loose glass may come to rest on (ADR 0579): a thing whose top is known, told with a number of its own for as long as it is there. One that
-- fills its box bears as that box, another by its own shape, asked for once a model, a brush by what one sees of it from above; the rest only push.
-- S.carries: the module knows of it (an updated add-on can be there one start before its module).
S.things, S.places, S.bearing, S.number, S.shapeAt = {}, {}, setmetatable({}, {__mode = "k"}), 0, 0
-- Of a thing without a physics object here (a lift, a train, a door of brushes): how high most of it is, seen from above, in its own axes.
local function top(e)
    local a, b, turn = e:OBBMins(), e:OBBMaxs(), e:GetAngles()
    if not (util and util.TraceLine) or math.abs(math.NormalizeAngle(turn.p)) > 5 or math.abs(math.NormalizeAngle(turn.r)) > 5 then return false end
    if b.x - a.x < 6 or b.y - a.y < 6 or b.x - a.x > 2048 or b.y - a.y > 2048 or b.z - a.z > 2048 then return false end
    local heights, best, most = {}, nil, 0
    local function mine(x) return x == e end
    for i = 1, 5 do for j = 1, 5 do
        local at = LocalToWorld(Vector(a.x + (b.x - a.x) * (i - .5) / 5, a.y + (b.y - a.y) * (j - .5) / 5, b.z + 1), angle_zero, e:GetPos(), turn)
        local hit = util.TraceLine({start = at, endpos = at - Vector(0, 0, b.z - a.z + 2), filter = mine, ignoreworld = true})
        if hit.Hit and hit.HitNormal.z > .9 then
            local below = math.floor(at.z - hit.HitPos.z - .5)
            local n = heights[below] or {0, 0}
            heights[below], n[1], n[2] = n, n[1] + 1, n[2] + at.z - hit.HitPos.z - 1
            if n[1] > most then best, most = n, n[1] end
        end
    end end
    return most >= 13 and b.z - best[2] / best[1] or false
end
-- The shape of a model, from a copy of it that is gone at once: what the server moves has no physics object here. Its sixteen largest parts.
local function parts(model)
    local got = shapes[model]
    if got == nil then
        if known >= 256 then shapes, known = {}, 0 end
        got = {}
        for _, points in ipairs(S.Collision and S.Collision(model) or {}) do
            local lx, ly, lz, hx, hy, hz = 1e9, 1e9, 1e9, -1e9, -1e9, -1e9
            for _, p in ipairs(points) do lx, ly, lz, hx, hy, hz = math.min(lx, p.x), math.min(ly, p.y), math.min(lz, p.z), math.max(hx, p.x), math.max(hy, p.y), math.max(hz, p.z) end
            if math.max(hx, hy, hz) < 1024 and math.min(lx, ly, lz) > -1024 then got[#got + 1] = {points, math.max(.1, hx - lx) * math.max(.1, hy - ly) * math.max(.1, hz - lz), #got} end
        end
        table.sort(got, function(a, b) if a[2] ~= b[2] then return a[2] > b[2] end return a[3] < b[3] end)
        local out, total = {}, 0
        for _, part in ipairs(got) do if #out < 16 and total + #part[1] <= 512 then out[#out + 1], total = part[1], total + #part[1] end end
        got = #out > 0 and out or false
        shapes[model], known = got, known + 1
    end
    return got or nil
end
-- What one sees of a model: its shape is a guess at it, and a die that lies on a guess hangs in the air over the roof of a car. Its triangles go to the
-- module once, as plain numbers in the model's own frame; models of more than some two thousand (by the size of their file) keep to their shape, and so
-- do all when two hundred thousand triangles are there.
S.LOOKS, S.looks, S.looked, S.told = 260000, {}, 0, 0
-- They are read a few hundred corners at a time: nil until that is done, then the number the module knows them by, or false.
local function looks(api, model)
    local r = S.reading
    if not r or r.model ~= model then
        local size = util and util.GetModelMeshes and file and file.Size and file.Size(model:sub(1, -5) .. ".vvd", "GAME") or 0
        local ok, meshes
        if size > 0 and size <= S.LOOKS then ok, meshes = pcall(util.GetModelMeshes, model) end
        if not ok or type(meshes) ~= "table" then S.looks[model] = false return false end
        S.reading = {model = model, meshes = meshes, mesh = 1, at = 1, flat = {}, n = 0}
        return
    end
    local flat, n, got = r.flat, r.n, false
    for _ = 1, 700 do
        local mesh = r.meshes[r.mesh]
        if not mesh then
            if n >= 9 and S.told + n <= 1.8e6 then
                S.looked, S.told = S.looked + 1, S.told + n
                got = api.AddLooks(S.looked, flat) and S.looked or false
            end
            S.reading, S.looks[model] = nil, got
            return got
        end
        local corners = type(mesh.triangles) == "table" and mesh.triangles or {}
        if r.at > #corners - #corners % 3 then r.mesh, r.at = r.mesh + 1, 1
        else
            local x, y, z = components(corners[r.at].pos, 4096)
            if not x or n >= 54000 then S.reading, S.looks[model] = nil, false return false end
            flat[n + 1], flat[n + 2], flat[n + 3], n, r.at = x, y, z, n + 3, r.at + 1
        end
    end
    r.n = n
end
function S.Bears(e, phys)
    local b = S.bearing[e]
    if b then return b end
    S.number = S.number + 1
    b = {number = S.number, box = false, top = false, with = false}
    local model = e.GetModel and e:GetModel()
    if type(model) == "string" and model:sub(-4) == ".mdl" and (not e.GetModelScale or e:GetModelScale() == 1) then b.mdl = model end
    if IsValid(phys) then
        if phys.GetAABB and phys.GetVolume then
            local lo, hi = phys:GetAABB()
            if finite(lo, 131072) and finite(hi, 131072) then
                b.box = (phys:GetVolume() or 0) > .9 * (hi.x - lo.x) * (hi.y - lo.y) * (hi.z - lo.z)
            end
        end
        -- (It is drawn where its entity is, and so is what lies on it.)
        b.with = phys:GetPos():DistToSqr(e:GetPos()) < .25
    else
        if S.Collision and b.mdl then b.model = b.mdl else b.top = top(e) end
    end
    S.bearing[e] = b
    return b
end
-- Those that are no longer there, or nothing to run into any more: what lay on them falls.
local function lost()
    local gone
    for number, e in pairs(S.things) do
        if not IsValid(e) or air(e, described(e)) then
            gone = gone or {}
            gone[#gone + 1], S.things[number], S.places[number] = number, nil, nil
            if #gone == 256 then break end
        end
    end
    return gone
end
-- Something that loose glass lies on begins to move, or is gone: that is seen in the same frame, though nobody else is asked.
function S.Stirs()
    for number, at in pairs(S.places) do
        local e = S.things[number]
        if not IsValid(e) or e:GetPos() ~= at then return true end
    end
    return false
end
S.MAX_WALKERS = 16
S.FAR = 3000 -- how far off a die that is pushed can still be seen
function S.Owner(key) return owners[key] end
-- Things that stand still, with the boxes they had when they were last looked at: they are given again without asking for more than where they
-- are. Each is looked at properly twice a second.
local still = setmetatable({}, {__mode = "k"})
function S.Reset()
    candidates, regions, states, serial, nextDiscovery = {}, {}, {}, 0, 0
    walkers, owners, still = {}, {}, setmetatable({}, {__mode = "k"})
    S.things, S.places, S.bearing, S.looks, S.reading = {}, {}, setmetatable({}, {__mode = "k"}), {}, nil
    S.bodies, S.candidates, S.queries, S.cooks, S.capture_ms, S.capture_peak_ms = 0, 0, 0, 0, 0, 0
    S.examined, S.fast_candidates, S.fast_bodies, S.fast_boxes, S.peak_bodies = 0, 0, 0, 0, 0
end
function S.Capture(api, dt, flags)
    local start, now = SysTime(), CurTime()
    S.quiet, S.again = false, 0
    flags = flags or 3
    if flags ~= currentFlags then currentFlags, nextDiscovery, states, still = flags, 0, {}, setmetatable({}, {__mode = "k"}) end
    if flags == 0 then
        if S.bodies > 0 then api.SyncBodies({}, .016) end
        S.Reset();return 0
    end
    if now >= nextDiscovery then discover(api);nextDiscovery = now + .1 end
    local gone = lost()
    if gone then
        -- What is told to be gone is not told to be there as well, now or until the next look round: glass that has just begun to fall
        -- would come to rest on it again, and hang there when nobody tells of it any more.
        local there = {}
        for _, e in ipairs(candidates) do
            local what = IsValid(e) and described(e)
            if what and not (what.thing and air(e, what)) then there[#there + 1] = e elseif what then still[e] = nil end
        end
        candidates = there
    end
    if not gone and #candidates == 0 and #walkers == 0 and S.bodies == 0 then
        S.cooks, S.capture_ms = 0, (SysTime() - start) * 1000
        S.capture_peak_ms, S.quiet, S.again = math.max(S.capture_peak_ms, S.capture_ms), true, nextDiscovery;return 0
    end
    local rows, keep, cooks, fastBodies = {}, {}, 0, 0
    local moves = false
    local massSetting = GetConVar and GetConVar("rtx_glass_player_mass")
    local actorMass = massSetting and math.max(1, math.min(500, massSetting:GetFloat())) or 85
    owners = {}
    -- Fields of one table, not locals that `add` would write (test_lua_open_locals).
    local last = {}
    local function add(e, slot, position, angles, half, mass, velocity, phys, as, bears)
        if #rows >= MAX_BODIES or not finite(position, 131072) or not finite(half, 1024) or not finite(velocity, 100000) then return end
        if not isangle(angles) then return end
        local ap, ay, ar = angles.p, angles.y, angles.r
        if ap ~= ap or ay ~= ay or ar ~= ar or math.max(math.abs(ap), math.abs(ay), math.abs(ar)) > 36000 then return end
        if not isnumber(mass) or mass ~= mass then return end
        local old = states[e] and states[e][slot]
        -- IsValid comes before PhysObj equality: comparing a destroyed Source object can throw.
        if old and old.phys and (not IsValid(old.phys) or not IsValid(phys) or old.phys ~= phys) then old = nil end
        local sx, sy, sz, speed2 = sweep(velocity)
        local fresh, fast = not old, speed2 >= FAST_SPEED * FAST_SPEED
        if fresh then serial = serial + 1;old = {key = serial, phys = phys} end
        local shape
        -- Fast cold bodies enter as boxes in this snapshot. Do not stall first contact on
        -- engine mesh extraction; upgrade when slow, under the unchanged two-shape budget.
        -- Dice are pushed by boxes: shapes are for shards.
        -- But what dice may come to rest on has to be known: asked for one at a time, and never for more than a twentieth of the time.
        local real = IsValid(phys)
        local wants = bears and (real and not bears.box or bears.model) and not old.attempted and not fast
        if (real or wants) and not fast and not old.attempted and cooks < 2 and
            (real and S.shards ~= false and (cooks == 0 or SysTime() - start < .0005) or wants and cooks == 0 and SysTime() >= S.shapeAt) then
            local from = SysTime()
            old.attempted, cooks = true, cooks + 1
            if real then shape = shaped(e, phys) else shape = parts(bears.model) end
            old.custom = shape ~= nil
            wants = not real and not shape -- none is known: by what one sees of it, from the next look on
            if wants then bears.model, bears.top = nil, top(e) end
            S.shapeAt = SysTime() + (SysTime() - from) * 20
        end
        -- Its looks come one thing at a time too, with the next snapshot.
        local blind = bears and bears.sight == nil and (old.custom or real and bears.box)
        if blind and (not bears.mdl or not api.AddLooks or S.looks[bears.mdl] ~= nil) then bears.sight, blind = S.looks[bears.mdl or ""] or false, false
        elseif blind and not fast and cooks == 0 and SysTime() >= S.shapeAt then
            local from, got = SysTime(), looks(api, bears.mdl)
            cooks = cooks + 1
            if got ~= nil then bears.sight, blind = got, false end
            S.shapeAt = SysTime() + (SysTime() - from) * 20
        end
        local number = bears and not wants and (old.custom or real and bears.box or not real and bears.top) and bears.number or nil
        if real then
            if old.custom then position, angles = phys:GetPos(), phys:GetAngles()
            elseif phys.GetAABB and phys.LocalToWorld then
                -- GetAABB is in the object's own frame (a client prop at 831,400,-100 reported
                -- -14,-14,0 .. 14,14,45; PoC, 2026-11-01): the box takes the object's pose.
                local lo, hi = phys:GetAABB()
                if finite(lo, 131072) and finite(hi, 131072) then
                    position, half, angles = phys:LocalToWorld((lo + hi) * .5), halfBounds(lo, hi), phys:GetAngles()
                    if number and bears.with then position, angles = LocalToWorld((lo + hi) * .5, angle_zero, e:GetPos(), e:GetAngles()) end
                end
            end
            if number and old.custom and bears.with then position, angles = e:GetPos(), e:GetAngles() end
        elseif old.custom then position, angles = e:GetPos(), e:GetAngles() end
        local px, py, pz = components(position, 131072)
        local hx, hy, hz = components(half, 1024)
        if not px or not hx then return end
        -- World AABBs are checked before this function. Per-bone shapes receive an extra coarse test.
        local radius = math.sqrt(hx * hx + hy * hy + hz * hz)
        if not near(px - radius, py - radius, pz - radius, px + radius, py + radius, pz + radius, sx, sy, sz) then return end
        keep[e] = keep[e] or {};keep[e][slot] = old
        local row = {old.key, position, angles, half, math.max(.01, math.min(50000, mass)), shape, velocity, as or kind(e), number, number and bears.sight or nil}
        rows[#rows + 1] = row
        owners[old.key] = e
        if number then S.things[number], S.places[number] = e, e:GetPos() end
        wants = wants or blind
        last.row, last.state, last.reach, last.speed, last.wants = row, old, radius, speed2, wants
        -- (Some lifts and what a script moves have no speed to tell.)
        if speed2 >= 1 or fresh or shape or wants or old.x and (old.x - px) ^ 2 + (old.y - py) ^ 2 + (old.z - pz) ^ 2 > .0025 then moves = true end
        old.x, old.y, old.z = px, py, pz
        if fast then
            fastBodies = fastBodies + 1
            if fresh and IsValid(phys) then S.fast_boxes = S.fast_boxes + 1 end
        end
    end
    if S.Feet then for _, e in ipairs(walkers) do if living(e) then
        S.Feet(e, dt, function(slot, position, angles, half, velocity) add(e, slot, position, angles, half, actorMass, velocity, nil, 16) end)
    end end end
    for _, e in ipairs(candidates) do
        if #rows >= MAX_BODIES then break end
        local what, same = IsValid(e) and described(e), still[e]
        if same and same.rows and what and same.till > now and #rows + #same.rows <= MAX_BODIES and e:GetPos() == same.at and IsValid(same.phys) and same.phys:GetPos() == same.limb then
            for _, row in ipairs(same.rows) do rows[#rows + 1] = row;owners[row[1]] = e end
            keep[e] = same.keep
        elseif same and same.row and what and same.till > now and e:GetPos() == same.at and e:GetAngles() == same.turn then
            local x, y, z, r = same.x, same.y, same.z, same.reach
            if near(x - r, y - r, z - r, x + r, y + r, z + r, 0, 0, 0) then
                rows[#rows + 1] = same.row;keep[e] = same.keep;owners[same.row[1]] = e
            end
        elseif what and e.WorldSpaceAABB and allowed(e) then
            still[e], last.row = nil, nil
            local lo, hi = e:WorldSpaceAABB()
            local lx, ly, lz = components(lo, 131072)
            local hx, hy, hz = components(hi, 131072)
            if lx and hx and near(lx, ly, lz, hx, hy, hz, sweep(e:GetVelocity())) then
                local living = (e:IsPlayer() and e:Alive() and not ghost(e)) or ((e:IsNPC() or (e.IsNextBot and e:IsNextBot())) and e:Health() > 0)
                if living then
                    local a, b = e:GetCollisionBounds()
                    -- Source feet stay on the floor instead of stepping onto cosmetic glass.
                    -- A short sole skirt gives the mirror lateral contact with thin floor pieces;
                    -- otherwise its flat bottom only pins them into the map. Source is unchanged.
                    a = Vector(a.x, a.y, a.z - 8)
                    add(e, 0, e:GetPos() + (a + b) * .5, angle_zero, halfBounds(a, b), actorMass, e:GetVelocity())
                elseif not e:IsPlayer() then
                    local n = e.GetPhysicsObjectCount and e:GetPhysicsObjectCount() or 0
                    local hasPhysics = false
                    local first, quiet, limb = #rows + 1, n > 1, nil
                    if n > 0 then
                        local half = halfBounds(lo, hi)
                        for i = 0, math.min(n, MAX_BONES) - 1 do
                            local phys = e:GetPhysicsObjectNum(i)
                            if IsValid(phys) then
                                hasPhysics = true
                                last.speed = 0
                                add(e, i, phys:GetPos(), phys:GetAngles(), half, phys:GetMass(), phys:GetVelocity(), phys, nil, S.carries and what.thing and n == 1 and S.Bears(e, phys) or nil)
                                quiet, limb = quiet and last.speed < 1, phys
                            end
                        end
                    end
                    if not hasPhysics and e:GetClass() == "prop_ragdoll" and e.GetHitBoxCount and e.GetBoneMatrix then
                        for i = 0, math.min(MAX_BONES, e:GetHitBoxCount(0) or 0) - 1 do
                            local bone = e:GetHitBoxBone(i, 0)
                            local matrix = bone and e:GetBoneMatrix(bone)
                            if matrix then
                                local a, b = e:GetHitBoxBounds(i, 0)
                                local p, ang = LocalToWorld((a + b) * .5, angle_zero, matrix:GetTranslation(), matrix:GetAngles())
                                add(e, i, p, ang, halfBounds(a, b), 8, e:GetVelocity())
                            end
                        end
                    elseif not hasPhysics and e.GetSolid and e:GetSolid() ~= SOLID_NONE then
                        local a, b = e:OBBMins(), e:OBBMaxs()
                        local bears = S.carries and what.thing and S.Bears(e) or nil
                        if bears and bears.top then b = Vector(b.x, b.y, math.max(a.z + .2, bears.top)) end -- (without its rails)
                        local p, ang = LocalToWorld((a + b) * .5, angle_zero, e:GetPos(), e:GetAngles())
                        add(e, 0, p, ang, halfBounds(a, b), 10, e:GetVelocity(), nil, nil, bears)
                    end
                    if quiet and limb and #rows >= first and S.shards == false then
                        local mine = {} for i = first, #rows do mine[#mine + 1] = rows[i] end
                        still[e] = {till = now + .5 + #rows * .003, at = e:GetPos(), phys = limb, limb = limb:GetPos(), rows = mine, keep = keep[e]}
                    end
                    -- One body that does not move, and nothing more to find out about it.
                    if last.row and what.thing and n <= 1 and last.speed < 1 and not last.wants and (last.state.attempted or not last.state.phys or S.shards == false) then
                        local at, row = last.row[2], last.row
                        if row[6] then row = {row[1], row[2], row[3], row[4], row[5], nil, row[7], row[8], row[9], row[10]} end
                        still[e] = {till = now + .5 + #rows * .003, at = e:GetPos(), turn = e:GetAngles(), row = row, keep = keep[e], x = at.x, y = at.y, z = at.z, reach = last.reach}
                    end
                end
            end
        end
    end
    states = keep
    -- (What is out of sight, or beyond the ninety-six, may go where it likes: nobody waits for it to stir.)
    if next(S.places) then
        local here = {}
        for _, row in ipairs(rows) do if row[9] then here[row[9]] = true end end
        for number in pairs(S.places) do if not here[number] then S.places[number] = nil end end
    end
    -- (Nothing moves, nothing is new and no shape is still to be asked for: until the next look round nobody needs to be asked.)
    S.quiet, S.again = not moves and cooks == 0, nextDiscovery
    local moved, reason = api.SyncBodies(rows, math.max(.001, math.min(.25, dt)), gone)
    if gone then S.quiet = false end
    S.bodies, S.cooks, S.capture_ms = #rows, cooks, (SysTime() - start) * 1000
    S.fast_bodies, S.peak_bodies = fastBodies, math.max(S.peak_bodies, #rows)
    S.capture_peak_ms = math.max(S.capture_peak_ms, S.capture_ms)
    return moved, reason
end
return S
