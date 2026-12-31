-- ADR 0463: the Advanced MMD Animation Player keeps the feet on the ground (sh_ground.lua), under LuaJIT.
-- A made-up body dances a made-up motion that was made for a body with other legs; the soles are measured with this
-- file's own forward kinematics (whole matrices), not with the module's (heights only).
-- usage: luajit mmd_ground_harness.lua <scenario> <the add-on's lua/mmd_vmd_npc folder>
-- Scenarios: standing, crouch, tiptoe, jump, small_rise, sitting, kneeling, lying, cut, stage, sizes, heels, motion_body,
-- other_motion_body, shapes, slices, message, no_body, capture, choices, writers, camera. Prints PASS <scenario>.
local scenario, folder = arg[1], arg[2]
assert(scenario and folder, "usage: mmd_ground_harness.lua <scenario> <addon dir>")

local function check(ok, why) if not ok then error("FAIL " .. scenario .. ": " .. why, 2) end end
local function near(value, wanted, tolerance, what)
    if not (math.abs(value - wanted) <= tolerance) then
        error(string.format("FAIL %s: %s is %.3f, not %.3f (+-%.3f)", scenario, what, value, wanted, tolerance), 2)
    end
end

-- ---- the parts of the game the module uses ----
local clock = 100
function CurTime() return clock end
SysTime = os.clock
function istable(v) return type(v) == "table" end
function isnumber(v) return type(v) == "number" end
function isstring(v) return type(v) == "string" end
function isfunction(v) return type(v) == "function" end
function isvector() return false end
function math.Clamp(v, a, b) return math.max(a, math.min(b, v)) end
function math.NormalizeAngle(a) return (a + 180) % 360 - 180 end
function IsValid(v) return type(v) == "table" and v.valid ~= false end
function ErrorNoHalt(text) error("ErrorNoHalt: " .. text) end
function string.StripExtension(path) return (path:gsub("%.[^./]+$", "")) end
local hooks = {}
hook = { Add = function(event, id, fn) hooks[event] = hooks[event] or {} hooks[event][id] = fn end }

-- Rotations as rows {m11, m12, m13, m21, ...}, as the engine's angles make them.
local RAD = math.pi / 180
local function times(a, b)
    local out = {}
    for row = 0, 2 do
        for col = 1, 3 do out[row * 3 + col] = a[row * 3 + 1] * b[col] + a[row * 3 + 2] * b[col + 3] + a[row * 3 + 3] * b[col + 6] end
    end
    return out
end
local function turned(m) return { m[1], m[4], m[7], m[2], m[5], m[8], m[3], m[6], m[9] } end
local function apply(m, x, y, z) return m[1] * x + m[2] * y + m[3] * z, m[4] * x + m[5] * y + m[6] * z, m[7] * x + m[8] * y + m[9] * z end
local function from_angles(p, y, r)
    p, y, r = p * RAD, y * RAD, r * RAD
    local sp, cp, sy, cy, sr, cr = math.sin(p), math.cos(p), math.sin(y), math.cos(y), math.sin(r), math.cos(r)
    return { cp * cy, sr * sp * cy - cr * sy, cr * sp * cy + sr * sy, cp * sy, sr * sp * sy + cr * cy, cr * sp * sy - sr * cy, -sp, sr * cp, cr * cp }
end
local function to_angles(m)
    local flat = math.sqrt(m[1] * m[1] + m[4] * m[4])
    if flat > 0.001 then return math.atan2(-m[7], flat) / RAD, math.atan2(m[4], m[1]) / RAD, math.atan2(m[8], m[9]) / RAD end
    return math.atan2(-m[7], flat) / RAD, math.atan2(-m[2], m[5]) / RAD, 0
end
local function pitch(degrees) return from_angles(degrees, 0, 0) end   -- forward axis down, as a toe that points down

MMDVMDNPC = { DefaultPelvisZOffset = -2.5, StartTransitionSeconds = 1.5, L = function(key) return key end }
do -- the cut rule of the add-on itself
    local text = assert(io.open(folder .. "/sh_core.lua", "rb")):read("*a"):gsub("\r\n", "\n")
    local from = assert(text:find("MMDVMDNPC.CutMinStep", 1, true))
    local to = assert(text:find("-- Playback options that reshape", 1, true))
    assert(loadstring(text:sub(from, to - 1), "sh_core cuts"))()
end
SERVER, CLIENT = true, false
dofile(folder .. "/sh_ground.lua")
local G = MMDVMDNPC.Ground

-- ---- the body ----
-- name, parent, offset from the parent in the reference pose (size 1), rotation of the bone's own axes there.
local BONES = {
    { "Pelvis", nil, 0, 0, 42.6, { 0, 90, 90 } },
    { "Spine4", "Pelvis", -0.5, 0, 15, { 10, -80, 85 } },
    { "Head1", "Spine4", 0.5, 0, 9, { -5, 95, 90 } },
    { "L_UpperArm", "Spine4", 0, 6.5, -1.5, { 0, 90, 0 } }, { "L_Forearm", "L_UpperArm", 0, 10, 0, { 5, 90, 20 } }, { "L_Hand", "L_Forearm", 0, 9.5, 0, { 0, 85, 90 } },
    { "R_UpperArm", "Spine4", 0, -6.5, -1.5, { 0, -90, 0 } }, { "R_Forearm", "R_UpperArm", 0, -10, 0, { 5, -90, 20 } }, { "R_Hand", "R_Forearm", 0, -9.5, 0, { 0, -85, 90 } },
    { "L_Thigh", "Pelvis", 0, 3.4, -3.9, { 88, 10, 5 } }, { "L_Calf", "L_Thigh", 0, 0, -17.3, { 85, 0, 0 } }, { "L_Foot", "L_Calf", 0, 0, -16.6, { 35, 0, -90 } }, { "L_Toe0", "L_Foot", 4.5, 0, -4, { 0, 0, -90 } },
    { "R_Thigh", "Pelvis", 0, -3.4, -3.9, { 88, -10, -5 } }, { "R_Calf", "R_Thigh", 0, 0, -17.3, { 85, 0, 0 } }, { "R_Foot", "R_Calf", 0, 0, -16.6, { 35, 0, 90 } }, { "R_Toe0", "R_Foot", 4.5, 0, -4, { 0, 0, 90 } },
}
local ID = {}
for i, b in ipairs(BONES) do ID[b[1]] = i - 1 end

-- size; sole: how far the soles stand over the entity's origin; legs: the thighs and shins against the rest of the body;
-- heel: a shoe that lifts the heel by this much (the ankle higher, the foot pointing down, the toes where they were);
-- places: other offsets of some bones from their parents ({Thigh = {forward, to the side, up}, ...}), and the pelvis' height.
local function make_body(options)
    local s, legs = options.size or 1, options.legs or 1
    local body = { size = s, sole = options.sole or 0, heel = options.heel or 0, legs = legs, pos = {}, rot = {}, off = {} }
    local longer = (legs - 1) * (17.3 + 16.6) + body.heel
    for i, b in ipairs(BONES) do
        local ox, oy, oz = b[3], b[4], b[5]
        local other = options.places and (options.places[b[1]] or options.places[b[1]:match("^[LR]_(.+)$")])
        if other then ox, oy, oz = other[1], b[1]:find("^R_") and -other[2] or other[2], other[3] end
        if b[1]:find("_Calf") or b[1]:find("_Foot") then oz = oz * legs end
        if b[1]:find("_Toe0") then oz = oz - body.heel end
        ox, oy, oz = ox * s, oy * s, oz * s
        body.rot[i] = from_angles(b[6][1], b[6][2], b[6][3])
        if b[2] then
            local up = ID[b[2]] + 1
            body.pos[i] = { body.pos[up][1] + ox, body.pos[up][2] + oy, body.pos[up][3] + oz }
        else
            body.pos[i] = { ox, oy, oz + longer * s + body.sole }
        end
    end
    -- The shoe, in the reference pose: heel, ball and tip, each with its width, on the sole's plane.
    body.shoe = {}
    for _, side in ipairs({ "L", "R" }) do
        local a = body.pos[ID[side .. "_Foot"] + 1]
        local points = {}
        for _, p in ipairs({ { -1.6, 0.8 }, { -1.6, -0.8 }, { 3.6, 1.1 }, { 3.6, -1.1 }, { 6.3, 0 } }) do
            points[#points + 1] = { a[1] + p[1] * s, a[2] + p[2] * s, body.sole }
        end
        body.shoe[side] = points
    end
    return body
end

-- A Model Hotloader rig of it: each foot's hull in the bone's own frame, `up` inside the shoe.
local function rig_of(body, up, origin)
    local rig = { actorOrigin = origin, bodies = {} }
    for _, side in ipairs({ "L", "R" }) do
        local i, hull = ID[side .. "_Foot"] + 1, {}
        for _, p in ipairs(body.shoe[side]) do
            for _, high in ipairs({ up, 3 }) do
                local x, y, z = apply(turned(body.rot[i]), p[1] - body.pos[i][1], p[2] - body.pos[i][2], p[3] + high - body.pos[i][3])
                hull[#hull + 1] = { x, y, z }
            end
        end
        rig.bodies[#rig.bodies + 1] = { name = "ValveBiped.Bip01_" .. side .. "_Foot", hull = hull }
    end
    return rig
end

-- What the module reads from an entity: bones by id, in the entity's frame.
local function rest_of(body)
    local rest = { ids = {}, bones = {}, scale = 1, model = "models/made/up.mdl" }
    for i, b in ipairs(BONES) do
        rest.ids[b[1]] = i - 1
        rest.bones[i - 1] = { parent = b[2] and ID[b[2]] or -1, r = body.rot[i], x = body.pos[i][1], y = body.pos[i][2], z = body.pos[i][3] }
    end
    return rest
end

-- One built frame from a pose: turns = world turns of bones ({name = degrees the bone is pitched}, children follow), and
-- the pelvis' height against the reference pose. Manipulation = baseline^-1 * desired, as the builder makes them.
local function build_frame(body, number, turns, height, travel)
    local world, packets = {}, {}
    for i, b in ipairs(BONES) do
        local up = b[2] and ID[b[2]] + 1
        local base = up and times(world[up], times(turned(body.rot[up]), body.rot[i])) or body.rot[i]
        -- A turn is about the dancer's own lateral axis, on top of what the parent does.
        local desired = turns[b[1]] and times(pitch(turns[b[1]]), base) or base
        world[i] = desired
        local p, y, r = to_angles(times(turned(base), desired))
        packets[i] = { i - 1, p, y, r, i == 1 and (travel or 0) or 0, 0, i == 1 and height or 0 }
    end
    return MMDVMDNPC.FlattenFrame({ frame = number, bones = packets, flexes = {} })
end

-- The engine: poses the body by a frame's manipulations and returns each bone's matrix and place.
local function engine(body, packets, lift)
    local world, place = {}, {}
    local by = {}
    for k = 1, #(packets or {}), 7 do by[packets[k]] = { unpack(packets, k, k + 6) } end
    for i, b in ipairs(BONES) do
        local up = b[2] and ID[b[2]] + 1
        local p = by[i - 1] or { i - 1, 0, 0, 0, 0, 0, 0 }
        local base
        if up then
            base = times(world[up], times(turned(body.rot[up]), body.rot[i]))
            local dx, dy, dz = apply(turned(body.rot[up]), body.pos[i][1] - body.pos[up][1], body.pos[i][2] - body.pos[up][2], body.pos[i][3] - body.pos[up][3])
            local x, y, z = apply(world[up], dx + p[5], dy + p[6], dz + p[7])
            place[i] = { place[up][1] + x, place[up][2] + y, place[up][3] + z }
        else
            base = body.rot[i]
            place[i] = { body.pos[i][1] + p[5], body.pos[i][2] + p[6], body.pos[i][3] + p[7] + (lift or 0) }
        end
        world[i] = times(base, from_angles(p[2], p[3], p[4]))
    end
    return world, place
end

-- The lowest point of a foot's shoe, and of any foot, over the entity's floor.
local function sole_height(body, packets, lift, side, points)
    local world, place = engine(body, packets, lift)
    local low = math.huge
    for _, s in ipairs(side and { side } or { "L", "R" }) do
        local i = ID[s .. "_Foot"] + 1
        for _, p in ipairs(points and points[s] or body.shoe[s]) do
            local lx, ly, lz = apply(turned(body.rot[i]), p[1] - body.pos[i][1], p[2] - body.pos[i][2], p[3] - body.pos[i][3])
            local _, _, z = apply(world[i], lx, ly, lz)
            low = math.min(low, place[i][3] + z)
        end
    end
    return low
end
local function bone_height(body, packets, lift, name)
    local _, place = engine(body, packets, lift)
    return place[ID[name] + 1][3]
end

-- ---- the motion, made for a source body: its pelvis is where that body's feet touch the floor ----
-- pose = {hip = flexion, knee = flexion, toe = how far the foot points down, air = height of the feet, level = the stage}
-- The source is the importer's own model, from its data: MMD's x is the left side, y up, z backwards, 3.3424 units each.
local MOTION_PLACES, MOTION_PELVIS = {}, nil
do
    local text = assert(io.open(folder .. "/cl_import_data.lua", "rb")):read("*a")
    local function place(name)
        local x, y, z = text:match('{ "' .. name .. '", %d+, ([%-%d%.e]+), ([%-%d%.e]+), ([%-%d%.e]+) },')
        assert(x, "not in the importer's data: " .. name)
        local unit = 0.08 * 41.78
        return { -tonumber(z) * unit, tonumber(x) * unit, tonumber(y) * unit }
    end
    local last = place("下半身")
    MOTION_PELVIS = last[3]
    for _, part in ipairs({ { "Thigh", "足.L" }, { "Calf", "ひざ.L" }, { "Foot", "足首.L" }, { "Toe0", "つま先.L" } }) do
        local at = place(part[2])
        MOTION_PLACES[part[1]] = { at[1] - last[1], at[2] - last[2], at[3] - last[3] }
        last = at
    end
    MOTION_PLACES.Pelvis = { 0, 0, MOTION_PELVIS }
end
local SOURCE = make_body({ places = MOTION_PLACES })
local function turns_of(pose)
    local hip, knee, toe = pose.hip or 0, pose.knee or 0, pose.toe or 0
    local turns = {}
    for _, s in ipairs({ "L_", "R_" }) do
        turns[s .. "Thigh"], turns[s .. "Calf"], turns[s .. "Foot"] = -hip, knee, hip - knee + toe
    end
    for name, degrees in pairs(pose.turns or {}) do turns[name] = degrees end
    return turns
end
local function motion(body, frames, poseAt)
    local built = { frames = {}, frame_start = 0, frame_end = frames - 1, fps = 30 }
    for f = 0, frames - 1 do
        local pose = poseAt(f)
        local turns = turns_of(pose)
        local height = pose.height
        if not height then
            -- MMD's foot IK keeps the source's feet at `air` over the floor.
            local source = build_frame(SOURCE, f, turns, 0)
            height = -(sole_height(SOURCE, source.bones, 0) - SOURCE.sole) + (pose.air or 0) + (pose.level or 0)
        end
        built.frames[f + 1] = build_frame(body, f, turns, height, pose.travel)
    end
    return built
end

local function animated_of(built)
    local animated = {}
    for k = 1, #built.frames[1].bones, 7 do animated[built.frames[1].bones[k]] = true end
    return animated
end
-- shape: what Ground.PlaceFeet would give; by default the real shoe.
local function solve(body, built, shape, locked)
    if shape == nil then
        shape = { sole = body.sole }
        for _, side in ipairs({ "L", "R" }) do
            shape[side] = {}
            for _, p in ipairs(body.shoe[side]) do for k = 1, 3 do table.insert(shape[side], p[k]) end end
        end
    end
    local rest = rest_of(body)
    local solver = assert(G.NewBody(rest, animated_of(built), shape or { sole = body.sole }), "no body")
    local job = G.NewJob(built, solver, rest, ID.Pelvis, locked)
    check(G.RunJob(job, math.huge), "the job did not finish")
    return solver, job.offsets
end
-- Soles over the floor in frame i (1-based) with the correction, and with the old constant.
local function heights(body, built, solver, offsets, i)
    local bones = built.frames[i].bones
    return sole_height(body, bones, -solver.sole + offsets[i]), sole_height(body, bones, MMDVMDNPC.DefaultPelvisZOffset)
end
local function worst(body, built, solver, offsets, from, to)
    local mine, old = 0, 0
    for i = from, to do
        local a, b = heights(body, built, solver, offsets, i)
        mine, old = math.max(mine, math.abs(a)), math.max(old, math.abs(b))
    end
    return mine, old
end

local LONG = { size = 1.06, legs = 1.16, sole = 2.4 }      -- longer legs than the source, 2.4 units over its origin
local function wave(f, period) return 0.5 - 0.5 * math.cos(f / period * 2 * math.pi) end

-- ---- the imported camera ----
local function camera(cl)
    -- The imported camera round dancers of other sizes than the body its path is made for (issue 89). A picture is the camera's place seen
    -- from the dancer, in the dancer's own size: it has to be the author's for every size, wherever the dance takes the dancer.
    local C = cl.MMDVMDNPC
    near(C.Ground.CameraHead, 56.15, 0.01, "the head bone of MMD's standard model")
    check(C.Ground.CameraLift == nil, "the old lift is still there")
    local frames = {}
    for f = 0, 599 do
        -- It walks 200 units with a sway of 4, bends its knees, stands on a stage 40 high for ten seconds; one jump there, one cut.
        local walk = f < 300 and math.min(200, f) or 200
        local z = (f >= 300 and 40 or 0) - 10 * (1 - math.cos(f / 20)) * 0.5 + (f >= 440 and f < 455 and 12 * math.sin((f - 440) / 15 * math.pi) or 0)
        frames[f + 1] = { bones = { 0, 0, 0, 0, walk + 4 * math.sin(f / 5), -0.5 * walk, z } }
    end
    local built = { frames = frames, frame_start = 0, frame_end = 599, fps = 30 }
    local ent = { valid = true, EntIndex = function() return 7 end, LookupBone = function(_, name) return name == "ValveBiped.Bip01_Pelvis" and 0 or nil end }
    local track = { frameStart = 0, fps = 30 }
    local path = C.BuiltTravelPath(built, 0)
    check(path == C.BuiltTravelPath(built, 0) and #path.x == 600, "the path is made once")
    near(path.level[100], 0, 1e-9, "bent knees are no lower floor")
    near(path.level[600], 40 - 10, 10.1, "the stage")
    near(path.level[446], path.level[420], 6, "a jump is no stage")
    -- As the server sends it: hundredths of a unit.
    local function sent(values)
        local unit = C.Ground.Range(values)
        return C.Ground.Decode(C.Ground.Encode(values, unit), #values, unit)
    end
    local cuts = {}
    for frame in pairs(C.BuiltPoseCuts(built, 0)) do cuts[frame + 1] = true end
    check(cuts[301] and not cuts[441], "the stage begins with a cut, a jump is none")
    local way = { sent(path.x), sent(path.y), sent(path.level), cuts = cuts }
    local raw = { way[1], way[2], sent(path.z), cuts = cuts }
    local function picture(size, scale, frame, root, known)
        cl.CreateConVar("mmd_vmd_npc_root_motion_origin", "1").value = root and "1" or "0"
        C.Ground.Received = { [7] = { reference = C.Ground.CameraHead * size * scale, scale = scale, fps = 30, gap = 0, base = 0, since = 0 } }
        C.Ground.Ways = { [7] = known and way or nil }
        local moved = root and 1 or scale
        local ax, ay = path.x[frame + 1], path.y[frame + 1]
        local s, x, y, z, lift = C.Ground.CameraFit(ent, track, frame, true, ax * moved, ay * moved)
        -- The author's camera: 90 before the dancer, 15 to its side, at the height of its face, which the stage lifts with it.
        local floor = path.level[frame + 1]
        local cx, cy, cz = (ax + 90) * s + x, (ay + 15) * s + y, (floor + 58) * s + z + lift
        local own = size * scale
        return (cx - ax * moved) / own, (cy - ay * moved) / own, (cz - floor * scale) / own
    end
    for _, size in ipairs({ 0.5, 1, 1.14, 2, 4 }) do
        for _, scale in ipairs({ 1, 1.5 }) do
            for _, root in ipairs({ true, false }) do
                for _, frame in ipairs({ 0, 150, 299, 420, 599 }) do
                    local what = "size " .. size .. ", scale " .. scale .. ", frame " .. frame .. ": "
                    local x, y, z = picture(size, scale, frame, root, true)
                    near(x, 90, 0.02, what .. "before the dancer") near(y, 15, 0.02, what .. "to its side") near(z, 58, 0.02, what .. "at its face")
                    x, y = picture(size, scale, frame, root, false)
                    near(x, 90, 1e-6, what .. "before one whose way is not known") near(y, 15, 1e-6, what .. "to its side")
                end
            end
        end
        -- With Z override the dancer stays on the ground where the stage was, and bends its knees as deep as its own legs are long.
        local offsets = {}
        for f = 0, 599 do offsets[f + 1] = -10 * (1 - math.cos(f / 20)) * 0.5 * size - path.z[f + 1] end
        C.Ground.Received = { [7] = { reference = C.Ground.CameraHead * size, scale = 1, fps = 30, gap = 3, base = 0, since = 0, locked = true, offsets = offsets } }
        C.Ground.Ways = { [7] = raw }
        for _, frame in ipairs({ 0, 150, 299, 420, 599 }) do
            local s, _, _, z, lift = C.Ground.CameraFit(ent, track, frame, true, 0, 0)
            near(((path.level[frame + 1] > 1 and 40 or 0) + 58) * s + z + lift, 58 * size + 3, 0.03 * size, "size " .. size .. ", frame " .. frame .. ": the face over a locked floor")
        end
    end
    -- MMD's own size keeps the author's path as it is, a debug view always, and so does the switch.
    -- Ten units a frame are a slide, not a cut: between two frames the camera moves on as the body does.
    local slide = { frames = {}, frame_start = 0, frame_end = 199, fps = 30 }
    for f = 0, 199 do slide.frames[f + 1] = { bones = { 0, 0, 0, 0, 10 * f, 0, 0 } } end
    local fast = C.BuiltTravelPath(slide, 0)
    check(next(C.BuiltPoseCuts(slide, 0)) == nil, "a slide is a cut")
    C.Ground.Received = { [7] = { reference = C.Ground.CameraHead * 2, scale = 1, fps = 30, gap = 0, base = 0, since = 0 } }
    C.Ground.Ways = { [7] = { sent(fast.x), sent(fast.y), sent(fast.level), cuts = {} } }
    for _, frame in ipairs({ 80, 80.25, 80.5, 80.75, 81 }) do
        local s, x = C.Ground.CameraFit(ent, track, frame, true, 0, 0)
        near(((10 * frame + 90) * s + x - 10 * frame) / 2, 90, 0.05, "before a dancer who slides, frame " .. frame)
    end
    C.Ground.Received = { [7] = { reference = C.Ground.CameraHead, scale = 1, fps = 30, gap = 0, base = 0, since = 0 } }
    C.Ground.Ways = { [7] = way }
    local function untouched(what, ...)
        local s, x, y, z, lift = C.Ground.CameraFit(...)
        check(s == 1 and x == 0 and y == 0 and z == 0 and lift == 0, what .. " changes the path")
    end
    untouched("MMD's own size", ent, track, 150, true, 0, 0)
    C.Ground.Received[7].reference = 112.3
    untouched("the switch turned off", ent, track, 150, false, 0, 0)
    untouched("a debug view", ent, { debug = true }, 150, true, 0, 0)
    C.Ground.Received = {}
    untouched("a dancer nobody measured", ent, track, 150, true, 0, 0)
end

if scenario == "standing" then
    -- The soles stand on the floor, wherever the model has them over its origin.
    for _, sole in ipairs({ 2.4, 0, -0.6 }) do
        local body = make_body({ size = 1.06, legs = 1.16, sole = sole })
        local built = motion(body, 60, function() return {} end)
        local solver, offsets = solve(body, built)
        local mine = worst(body, built, solver, offsets, 1, 60)
        near(mine, 0, 0.02, "soles of a standing dancer with its soles " .. sole .. " over the origin")
    end
    local body = make_body({ sole = 0 })
    local _, old = heights(body, motion(body, 5, function() return {} end), { sole = 0 }, { 0, 0, 0, 0, 0 }, 3)
    check(old < -2, "the old constant did not sink a model that stands on its origin: " .. old)
elseif scenario == "crouch" then
    -- Slow and quick knee bends: the pelvis goes down by the source's legs, ours are longer.
    for _, period in ipairs({ 120, 16 }) do
        local body = make_body(LONG)
        local built = motion(body, 240, function(f) local a = 55 * wave(f, period) return { hip = a, knee = 2 * a } end)
        local solver, offsets = solve(body, built)
        local mine, old = worst(body, built, solver, offsets, 1, 240)
        check(old > 1.5, "the old constant was good enough: " .. old)
        near(mine, 0, period > 60 and 0.05 or 0.3, "soles in knee bends of " .. period .. " frames (the old constant: " .. string.format("%.2f", old) .. ")")
    end
elseif scenario == "tiptoe" then
    -- On its toes: the tips carry it, and the source's shorter foot put them elsewhere.
    local body = make_body(LONG)
    local built = motion(body, 120, function(f) return { toe = 45 * math.min(1, f / 60) } end)
    local solver, offsets = solve(body, built)
    local mine, old = worst(body, built, solver, offsets, 1, 120)
    near(mine, 0, 0.1, "tips of a dancer on its toes")
    check(old > 0.15, "the old constant was good enough: " .. old)
    local heel = sole_height(body, built.frames[120].bones, -solver.sole + offsets[120], "L", { L = { body.shoe.L[1] } })
    check(heel > 3, "the heel is not up: " .. heel)
elseif scenario == "jump" then
    -- A jump of 0.5 s and 20 units, and a hop over 0.8 s, keep their height; takeoff and landing are on the floor.
    for _, jump in ipairs({ { 15, 20 }, { 24, 9 } }) do
        local length, top = jump[1], jump[2]
        local function air(f) local t = (f - 60) / length if t <= 0 or t >= 1 then return 0 end return top * 4 * t * (1 - t) end
        local body = make_body(LONG)
        local built = motion(body, 150, function(f) return { air = air(f), hip = 10, knee = 20 } end)
        local solver, offsets = solve(body, built)
        local peak = 0
        for i = 1, 150 do peak = math.max(peak, (heights(body, built, solver, offsets, i))) end
        near(peak, top, 0.1, "height of a jump of " .. top .. " units")
        near((worst(body, built, solver, offsets, 1, 55)), 0, 0.05, "soles before the jump")
        near((worst(body, built, solver, offsets, 62 + length + 4, 150)), 0, 0.05, "soles after the jump")
    end
elseif scenario == "small_rise" then
    -- Under a unit for half a second is no jump: it is what a dance for another body leaves, and goes.
    local body = make_body(LONG)
    local function air(f) local t = (f - 60) / 14 if t <= 0 or t >= 1 then return 0 end return 0.9 * math.sin(t * math.pi) end
    local built = motion(body, 150, function(f) return { air = air(f) } end)
    local solver, offsets = solve(body, built)
    local mine, old = worst(body, built, solver, offsets, 1, 150)
    near(mine, 0, 0.25, "soles in a rise of 0.9 units")
    check(old > 0.6, "the old constant took the rise out: " .. old)
elseif scenario == "sitting" then
    -- On the floor with the legs in the air: the hips carry it, the feet pull nothing down. The pelvis is where a hip of
    -- the motion's body touches the floor (or a stage 5 units lower); the hips of ours do too.
    local seat = -MOTION_PELVIS - MOTION_PLACES.Thigh[3] + 3
    local turns = { L_Thigh = -110, R_Thigh = -110, L_Calf = 0, R_Calf = 0, L_Foot = 0, R_Foot = 0 }
    for _, options in ipairs({ LONG, { size = 0.8, sole = 1.9 }, { size = 1.7, sole = 0 } }) do
        for _, sink in ipairs({ 0, 5 }) do
            local body = make_body(options)
            local built = motion(body, 90, function() return { height = seat - sink, turns = turns } end)
            local solver, offsets = solve(body, built)
            check(sole_height(body, built.frames[45].bones, -solver.sole + offsets[45]) > 8 * body.size, "the feet are not up")
            near(bone_height(body, built.frames[45].bones, -solver.sole + offsets[45], "L_Thigh") / solver.size, 3, 0.75,
                "hip joint over the floor (size " .. body.size .. ", " .. sink .. " units in the floor)")
        end
    end
elseif scenario == "kneeling" then
    -- On the knees, shins lying, the toes in the floor as they are in MMD: the knees carry it, whatever the toes do.
    local knee = -MOTION_PELVIS - MOTION_PLACES.Thigh[3] - MOTION_PLACES.Calf[3] + 1.5
    local turns = { L_Calf = 88, R_Calf = 88, L_Foot = 0, R_Foot = 0 }
    for _, options in ipairs({ LONG, { size = 0.8, sole = 1.9 } }) do
        for _, sink in ipairs({ 0, 5 }) do
            local body = make_body(options)
            local built = motion(body, 90, function() return { height = knee - sink, turns = turns } end)
            local solver, offsets = solve(body, built)
            local lift = -solver.sole + offsets[45]
            check(sole_height(body, built.frames[45].bones, lift) < -body.size, "the toes are not in the floor: " .. sole_height(body, built.frames[45].bones, lift))
            near(bone_height(body, built.frames[45].bones, lift, "L_Calf") / solver.size, 1.55, 0.8,
                "knee over the floor (size " .. body.size .. ", " .. sink .. " units in the floor)")
        end
    end
elseif scenario == "lying" then
    -- On the back: the whole body level, a hand on the floor. Without its back and hips it would be pulled through it.
    local body = make_body(LONG)
    local built = motion(body, 90, function() return { height = -(body.pos[1][3] - body.sole) + 4.5 * body.size, turns = { Pelvis = -90 } } end)
    local solver, offsets = solve(body, built)
    near(offsets[45], 0, 1.5, "correction of a dancer that lies on its back")
    built = motion(body, 90, function() return { height = -(body.pos[1][3] - body.sole) + 9.5 * body.size, turns = { Pelvis = -90 } } end)
    solver, offsets = solve(body, built)
    check(offsets[45] < -1 * body.size and offsets[45] > -5.5 * body.size, "a floating back did not come down to the floor: " .. offsets[45])
elseif scenario == "cut" then
    -- A scene cut to a spot 6 units lower on the stage: each side has its own floor, up to the frame of the cut.
    local body = make_body(LONG)
    local built = motion(body, 120, function(f) return { level = f < 60 and 0 or -6, travel = f < 60 and 0 or 80 } end)
    check(next(MMDVMDNPC.BuiltPoseCuts(built, ID.Pelvis)) == 60, "the cut was not found")
    local solver, offsets = solve(body, built)
    local mine = worst(body, built, solver, offsets, 1, 120)
    near(mine, 0, 0.02, "soles around a cut")
    near(offsets[61] - offsets[60], 6, 0.05, "step of the correction at the cut")
elseif scenario == "stage" then
    -- A step 8 units high is not there in the game: down to the floor. A platform of 30 units stays where the motion has
    -- it, and so does a performer hidden far under the stage.
    local body = make_body(LONG)
    local function level(high) return function(f) return { level = high * math.min(1, math.max(0, (f - 60) / 20)) * (1 - math.min(1, math.max(0, (f - 180) / 20))) } end end
    local built = motion(body, 260, level(8))
    local solver, offsets = solve(body, built)
    near((worst(body, built, solver, offsets, 100, 170)), 0, 0.1, "soles on a step")
    for _, high in ipairs({ 30, -40, -900 }) do
        built = motion(body, 260, level(high))
        solver, offsets = solve(body, built)
        near((heights(body, built, solver, offsets, 130)), high, high > 0 and 0.1 or 1.5, "height on a stage at " .. high)
        near((worst(body, built, solver, offsets, 1, 50)), 0, 0.1, "soles before the stage")
        near((worst(body, built, solver, offsets, 215, 260)), 0, 0.15, "soles after the stage")
        solver, offsets = solve(body, built, nil, true)
        local unit = G.Range(offsets)
        local locked = G.Decode(G.Encode(offsets, unit), #offsets, unit)
        near((worst(body, built, solver, locked, 1, 260)), 0, 0.1, "override removes stage at " .. high)
    end
elseif scenario == "sizes" then
    -- The same dance on small, large and differently built bodies, a character at half and at twice its size among them.
    for _, options in ipairs({ { size = 0.5, sole = 1.2 }, { size = 0.7, sole = 1.7 }, { size = 1.4, legs = 0.9, sole = 3 }, { size = 1, legs = 1.25, sole = 0 }, { size = 2, sole = 2.4 } }) do
        local body = make_body(options)
        local built = motion(body, 200, function(f) local a = 40 * wave(f, 50) return { hip = a, knee = 2 * a, toe = 15 * wave(f, 80) } end)
        local solver, offsets = solve(body, built)
        local mine, old = worst(body, built, solver, offsets, 1, 200)
        near(mine, 0, 0.1 * body.size, "soles of a body of size " .. body.size)
        check(old > 1, "the old constant was good enough for size " .. body.size .. ": " .. old)
    end
elseif scenario == "heels" then
    -- A high heel: the foot points down in the reference pose, and stands flat on its heel tip and ball.
    local body = make_body({ size = 1, legs = 1.08, sole = 2.4, heel = 3 })
    local built = motion(body, 160, function(f) local a = 35 * wave(f, 60) return { hip = a, knee = 2 * a } end)
    local solver, offsets = solve(body, built)
    near((worst(body, built, solver, offsets, 1, 160)), 0, 0.12, "heels of a dancer in high heels")
    -- Without the shoe's shape (a model whose mesh cannot be read) the generic shoe is close.
    solver, offsets = solve(body, built, false)
    near((worst(body, built, solver, offsets, 1, 160)), 0, 0.6, "heels without the shoe's shape")
elseif scenario == "motion_body" then
    -- The legs the module gives the motion's own body are the importer's.
    near(G.MotionPelvis, MOTION_PELVIS, 0.01, "its pelvis")
    local sum = { 0, 0, 0 }
    for _, part in ipairs({ "Thigh", "Calf", "Foot", "Toe0" }) do
        for k = 1, 3 do
            sum[k] = sum[k] + MOTION_PLACES[part][k]
            near(G.MotionLeg[part][k], sum[k], 0.01, part .. " " .. k)
        end
    end
    -- And it stands on them whatever way the character's own model faces.
    for _, turn in ipairs({ 0, 90, -120 }) do
        local rest = rest_of(make_body(LONG))
        local c, s = math.cos(turn * RAD), math.sin(turn * RAD)
        for _, b in pairs(rest.bones) do b.x, b.y = b.x * c - b.y * s, b.x * s + b.y * c b.r = times(from_angles(0, turn, 0), b.r) end
        local out = G.MotionRest(rest, 1.195)
        local function apart(name) local b = out.bones[ID[name]] return b.x * c + b.y * s, -b.x * s + b.y * c, b.z end
        local x, y, z = apart("L_Toe0")
        near(x, sum[1], 0.02, "left toe forward, turned " .. turn) near(y, sum[2], 0.02, "left toe to the side") near(z, MOTION_PELVIS + sum[3], 0.02, "left toe up")
        x, y = apart("R_Calf")
        check(y < -3, "the right knee is on the left, turned " .. turn .. ": " .. y)
    end
elseif scenario == "other_motion_body" then
    -- A motion that was made on another model than the importer's (the Workshop has them): a little off, no more.
    local keep = SOURCE
    for _, legs in ipairs({ 0.94, 1.06 }) do
        SOURCE = make_body({ size = 1, legs = legs })
        local body = make_body(LONG)
        local built = motion(body, 240, function(f) local a = 40 * wave(f, 40) return { hip = a, knee = 2 * a, air = f > 150 and f < 165 and 12 * math.sin((f - 150) / 15 * math.pi) or 0 } end)
        local solver, offsets = solve(body, built)
        local mine, old = worst(body, built, solver, offsets, 1, 145)
        near(mine, 0, 0.6, "soles with a motion made on legs of " .. legs)
        check(old > 1, "the old constant was good enough: " .. old)
        local peak = 0
        for i = 150, 167 do peak = math.max(peak, (heights(body, built, solver, offsets, i))) end
        near(peak, 12, 1, "height of its jump")
    end
    SOURCE = keep
elseif scenario == "shapes" then
    -- A Model Hotloader rig: the foot's hull in the bone's frame, 0.21 inside the shoe, the PMX's floor 2.4 up.
    local body = make_body({ size = 1, sole = 2.4 })
    local rest = rest_of(body)
    local function placed(manifest)
        MMDVMDNPC.Skeletons = { RigForModel = function(model) check(model == rest.model, "asked for another model") return manifest end }
        G.Shapes = {}
        return G.PlaceFeet(G.Shape(rest), rest)
    end
    local feet = placed(rig_of(body, 0.21, 2.4))
    near(feet.sole, 2.4, 1e-9, "sole of an imported character")
    local lowest = math.huge
    for i = 3, #feet.L, 3 do lowest = math.min(lowest, feet.L[i]) end
    near(lowest, 2.4, 1e-6, "lowest point of its placed shape")
    -- Barefoot 1.5 units over the PMX's floor (a version without its shoes): the feet are the sole.
    near(placed(rig_of(body, 1.5 + 0.21, 2.4)).sole, 3.9, 1e-6, "sole of a barefoot character")
    -- One whose rig is not on this server: the same floor, and the generic shoe.
    MMDVMDNPC.Skeletons = { RigForModel = function() end, CarrierKey16 = function(model) return model == rest.model and "0123456789abcdef" or nil end }
    G.Shapes = {}
    feet = G.PlaceFeet(G.Shape(rest), rest)
    near(feet.sole, 2.4, 1e-9, "sole of an imported character without its rig")
    check(#feet.L == 0, "a shape without a rig")
    -- Any other model: the lowest vertex that follows a foot or toe bone in its .mdl and .vvd, whatever else hangs lower.
    MMDVMDNPC.Skeletons = nil
    local ffi = require("ffi")
    local function long(v) return ffi.string(ffi.new("int32_t[1]", v), 4) end
    local function float(v) return ffi.string(ffi.new("float[1]", v), 4) end
    local function vertex(p, a, share, b)
        return float(share) .. float(1 - share) .. float(0) .. string.char(a, b or 0, 0, b and 2 or 1) .. float(p[1]) .. float(p[2]) .. float(p[3]) .. ("\0"):rep(20)
    end
    local bones, vertices = {}, {}
    for i in ipairs(BONES) do
        local toBone = turned(body.rot[i])
        local x, y, z = apply(toBone, -body.pos[i][1], -body.pos[i][2], -body.pos[i][3])
        local matrix = { toBone[1], toBone[2], toBone[3], x, toBone[4], toBone[5], toBone[6], y, toBone[7], toBone[8], toBone[9], z }
        for k = 1, 12 do matrix[k] = float(matrix[k]) end
        bones[i] = ("\0"):rep(96) .. table.concat(matrix) .. ("\0"):rep(72)
    end
    for _, side in ipairs({ "L", "R" }) do
        for k, p in ipairs(body.shoe[side]) do
            local bone = ID[side .. (k > 4 and "_Toe0" or "_Foot")]
            vertices[#vertices + 1] = k % 2 == 0 and vertex(p, bone, 0.8, 0) or vertex(p, 0, 0.2, bone)
        end
    end
    vertices[#vertices + 1] = vertex({ 0, 0, -9 }, 0, 1)
    vertices[#vertices + 1] = vertex({ 0, 0, -9 }, ID.L_Foot, 0.1, 0)
    for _ = 1, 5000 do table.insert(vertices, 1, vertex({ 1, 2, 30 }, ID.Spine4, 1)) end   -- more than one read's worth before them
    local mesh = table.concat(vertices)
    local files = {
        ["models/made/up.mdl"] = "IDST" .. ("\0"):rep(152) .. long(#BONES) .. long(400) .. ("\0"):rep(400 - 164) .. table.concat(bones),
        ["models/made/up.vvd"] = "IDSV" .. ("\0"):rep(52) .. long(64) .. long(64 + #mesh) .. mesh .. "tangents",
    }
    local opened, closed = 0, 0
    file = { Open = function(path, mode, where)
        check(mode == "rb" and where == "GAME", "opened " .. path .. " as " .. mode .. " in " .. where)
        local data, at = files[path], 0
        if not data then return nil end
        opened = opened + 1
        local f = {}
        function f:Seek(to) at = to end
        function f:Read(n) local out = data:sub(at + 1, at + n) at = at + n return out end
        local function number(kind) local text = f:Read(4) return #text == 4 and tonumber(ffi.cast(kind, text)[0]) or nil end
        function f:ReadLong() return number("const int32_t*") end
        function f:ReadFloat() return number("const float*") end
        function f:Close() closed = closed + 1 end
        return f
    end }
    G.Shapes = {}
    feet = G.PlaceFeet(G.Shape(rest), rest)
    near(feet.sole, 2.4, 1e-4, "sole of a compiled model")
    check(#feet.L == 15 and #feet.R == 15, "not the feet's own vertices: " .. #feet.L)
    G.PlaceFeet(G.Shape(rest), rest)
    check(opened == 2 and closed == 2, "the files were read again, or left open: " .. opened .. ", " .. closed)
    -- Files cut short, of another kind, and none at all: soles at the origin.
    for _, broken in ipairs({ { mdl = "IDST" }, { vvd = "IDSV" .. ("\0"):rep(20) }, { mdl = ("x"):rep(9000) }, { vvd = false } }) do
        local mdl, vvd = files["models/made/up.mdl"], files["models/made/up.vvd"]
        if broken.mdl then files["models/made/up.mdl"] = broken.mdl end
        if broken.vvd ~= nil then files["models/made/up.vvd"] = broken.vvd end
        G.Shapes, opened, closed = {}, 0, 0
        near(G.PlaceFeet(G.Shape(rest), rest).sole, 0, 0, "sole of a model with broken files")
        check(opened == closed, "a broken file was left open")
        files["models/made/up.mdl"], files["models/made/up.vvd"] = mdl, vvd
    end
elseif scenario == "slices" then
    -- In slices of next to nothing, the same heights; and a second dancer of the same body uses them.
    local body = make_body(LONG)
    local built = motion(body, 300, function(f) local a = 40 * wave(f, 45) return { hip = a, knee = 2 * a } end)
    local solver, offsets = solve(body, built)
    local job, calls = G.NewJob(built, solver, rest_of(body), ID.Pelvis), 0
    repeat calls = calls + 1 until G.RunJob(job, 0) or calls > 1000
    check(calls >= 9 and calls < 20, "not worked out in slices: " .. calls)
    for i = 1, 300 do check(offsets[i] == job.offsets[i], "a slice changed frame " .. i) end
    -- The same heights again while the built file is still being read: the frames there are worked on, the rest awaited.
    local partial = { frames = {} }
    for key, value in pairs(built) do if key ~= "frames" then partial[key] = value end end
    MMDVMDNPC.BuiltLoaders = { [partial] = function() error("the job read the frames itself") end }
    local early = G.NewJob(partial, solver, rest_of(body), ID.Pelvis)
    for i = 1, 300 do
        partial.frames[i] = built.frames[i]
        check(not G.RunJob(early, math.huge) and early.done == i, "finished without its frames, or left some")
    end
    MMDVMDNPC.BuiltLoaders = {}
    check(G.RunJob(early, math.huge), "not finished with all its frames")
    for i = 1, 300 do check(offsets[i] == early.offsets[i], "an early start changed frame " .. i) end
    check(solver.key == solve(body, built).key, "the same body has another key")
    check(solver.key ~= solve(make_body({ size = 1.06, legs = 1.15, sole = 2.4 }), built).key, "another body has the same key")
elseif scenario == "message" then
    -- What the network carries comes back within half a hundredth of a unit, steps of any size and signs included.
    local offsets = {}
    for i = 1, 5000 do offsets[i] = 3 * math.sin(i / 7) + (i > 2000 and i < 2300 and -9.7 or 0) + (i > 3000 and 12.34 or 0) end
    local text = G.Encode(offsets)
    check(#text < 5100, "the text is long: " .. #text)
    local back = G.Decode(text, #offsets)
    for i = 1, #offsets do near(back[i], offsets[i], 0.00501, "frame " .. i) end
    check(G.Decode(text:sub(1, 100), 5000) == nil, "a cut message was taken")
    check(#G.Decode("", 0) == 0, "an empty message was not")
elseif scenario == "no_body" then
    -- A skeleton without the bones, or upside down, has no heights: the old constant stays.
    local body = make_body(LONG)
    local built = motion(body, 5, function() return {} end)
    local rest = rest_of(body)
    rest.ids.L_Foot = nil
    check(G.NewBody(rest, animated_of(built), nil) == nil, "a body without a foot")
    rest = rest_of(body)
    check(G.NewBody(rest, {}, nil) == nil, "a dance that turns no pelvis")
    rest.bones[ID.L_Foot].z = 90
    check(G.NewBody(rest, animated_of(built), nil) == nil, "a foot over the pelvis")
    near(G.Offset(nil, nil, 1, 1, 0, clock), -2.5, 1e-9, "offset without a body")
    -- Bones the dance does not turn, and bones the model does not have, do not break the rest.
    rest = rest_of(body)
    for _, name in ipairs({ "L_Toe0", "R_Toe0", "Head1", "L_Hand" }) do rest.ids[name] = nil end
    local animated = animated_of(built)
    animated[ID.Spine4], animated[ID.L_Calf] = nil, nil
    check(G.NewBody(rest, animated, nil) ~= nil, "a body with fewer bones")
elseif scenario == "choices" then
    -- What the pelvis gets: on, the soles' plane and the frame's own part; off, the old constant; the height on both.
    local ply = { info = {} }
    function ply:GetInfoNum(name, default) local v = self.info[name] if v == nil then return default end return v end
    local ground = { base = -2.4, offsets = { 0, 1, 2 }, since = 0 }
    near(G.Offset(ground, ply, 2, 3, 0.5, clock), -0.9, 1e-9, "offset between two frames")
    near(G.RestOffset(ground, ply), -2.4, 1e-9, "reference pose")
    ply.info.mmd_vmd_npc_height_offset = 3
    near(G.Offset(ground, ply, 2, 2, 0, clock), 1.6, 1e-9, "offset with a height")
    ply.info.mmd_vmd_npc_ground_feet = 0
    near(G.Offset(ground, ply, 2, 2, 0, clock), 0.5, 1e-9, "offset with the setting off")
    near(G.RestOffset(ground, ply), 0, 1e-9, "reference pose with the setting off")
    ply.info = { mmd_vmd_npc_height_offset = 900 }
    near(G.Offset(ground, ply, 1, 1, 0, clock), 32 - 2.4, 1e-9, "a height out of bounds")
    -- Heights that come during a dance are eased in.
    ply.info = {}
    ground.since = clock - 0.2
    near(G.Offset(ground, ply, 3, 3, 0, clock), -1.4, 1e-9, "offset half way through the easing")
    ground.locked, ground.since = true, clock
    near(G.Offset(ground, ply, 3, 3, 0, clock), -0.4, 1e-9, "full override on first measured frame")
    near(G.Offset({ base = -2.4 }, ply, 3, 3, 0, clock), -2.4, 1e-9, "offset before the heights are there")
elseif scenario == "capture" or scenario == "writers" or scenario == "camera" then
    -- An entity that the engine above poses, with the game's matrices.
    local matrixMeta = {}
    matrixMeta.__index = matrixMeta
    local function matrix(r, at) return setmetatable({ r = r or { 1, 0, 0, 0, 1, 0, 0, 0, 1 }, at = at or { 0, 0, 0 } }, matrixMeta) end
    function matrixMeta:SetTranslation(v) self.at = { v.x, v.y, v.z } end
    function matrixMeta:SetAngles(a) self.r = from_angles(a.p, a.y, a.r) end
    function matrixMeta:InvertTR()
        local r = turned(self.r)
        local x, y, z = apply(r, self.at[1], self.at[2], self.at[3])
        self.r, self.at = r, { -x, -y, -z }
    end
    function matrixMeta:GetField(row, col) if col == 4 then return self.at[row] end return self.r[(row - 1) * 3 + col] end
    function matrixMeta.__mul(a, b)
        local x, y, z = apply(a.r, b.at[1], b.at[2], b.at[3])
        return matrix(times(a.r, b.r), { a.at[1] + x, a.at[2] + y, a.at[3] + z })
    end
    function Matrix() return matrix() end
    local vectorMeta = {}
    vectorMeta.__index = vectorMeta
    function Vector(x, y, z) return setmetatable({ x = x or 0, y = y or 0, z = z or 0 }, vectorMeta) end
    vectorMeta.__add = function(a, b) return Vector(a.x + b.x, a.y + b.y, a.z + b.z) end
    vectorMeta.__sub = function(a, b) return Vector(a.x - b.x, a.y - b.y, a.z - b.z) end
    function vectorMeta:SetUnpacked(x, y, z) self.x, self.y, self.z = x, y, z end
    function vectorMeta:Unpack() return self.x, self.y, self.z end
    function vectorMeta:Rotate(a) self.x, self.y, self.z = apply(from_angles(a.p, a.y, a.r), self.x, self.y, self.z) end
    local angleMeta = {}
    angleMeta.__index = angleMeta
    function Angle(p, y, r) return setmetatable({ p = p or 0, y = y or 0, r = r or 0 }, angleMeta) end
    function angleMeta:SetUnpacked(p, y, r) self.p, self.y, self.r = p, y, r end
    function angleMeta:Unpack() return self.p, self.y, self.r end
    function FindMetaTable(name) return ({ Vector = vectorMeta, Angle = angleMeta })[name] end
    MASK_SOLID = 1

    local entityMeta = {}
    entityMeta.__index = entityMeta
    local function entity(body, scale) return setmetatable({ body = body, scale = scale or 1, at = Vector(500, -200, 64), yaw = 37, manip = {}, index = 7 }, entityMeta) end
    function entityMeta:GetPos() return Vector(self.at.x, self.at.y, self.at.z) end
    function entityMeta:SetPos(v) self.at = Vector(v.x, v.y, v.z) end
    function entityMeta:GetAngles() return Angle(0, self.yaw, 0) end
    function entityMeta:GetModel() return "models/made/Up.mdl" end
    function entityMeta:GetModelScale() return self.scale end
    function entityMeta:EntIndex() return self.index end
    function entityMeta:IsPlayer() return false end
    function entityMeta:LookupBone(name) return ID[name:gsub("^ValveBiped%.Bip01_", "")] end
    function entityMeta:GetBoneParent(bone) local up = BONES[bone + 1][2] return up and ID[up] or -1 end
    function entityMeta:ManipulateBonePosition(bone, v) local m = self.manip[bone] or { bone, 0, 0, 0, 0, 0, 0 } m[5], m[6], m[7] = v.x, v.y, v.z self.manip[bone] = m end
    function entityMeta:ManipulateBoneAngles(bone, a) local m = self.manip[bone] or { bone, 0, 0, 0, 0, 0, 0 } m[2], m[3], m[4] = a.p, a.y, a.r self.manip[bone] = m end
    function entityMeta:packets() local out = {} for _, m in pairs(self.manip) do out[#out + 1] = m end return MMDVMDNPC.FlattenFrame({ bones = out }).bones end
    function entityMeta:GetBoneMatrix(bone)
        local world, place = engine(self.body, self:packets())
        local turn = from_angles(0, self.yaw, 0)
        local p = place[bone + 1]
        local x, y, z = apply(turn, p[1] * self.scale, p[2] * self.scale, p[3] * self.scale)
        local r = times(turn, world[bone + 1])
        if self.scale ~= 1 then for k = 1, 9 do r[k] = r[k] * self.scale end end
        return matrix(r, { self.at.x + x, self.at.y + y, self.at.z + z })
    end
    -- The floor, that far from the entities' origin, and a shelf that may hang over it (from, to).
    local floorGap, shelf = 0, nil
    util = {
        TraceLine = function(t)
            check(t.filter(entity(make_body({}))) == true, "a prop is not taken for the floor")
            local z = 64 + floorGap
            local top = shelf and t.start.z > 64 + shelf[2] and 64 + shelf[2] or z
            local solid = t.start.z < z or shelf and t.start.z >= 64 + shelf[1] and t.start.z <= 64 + shelf[2]
            if solid then return { Hit = true, StartSolid = true, HitPos = t.start } end
            if top < t.endpos.z then return { Hit = false } end
            return { Hit = true, StartSolid = false, HitPos = Vector(t.start.x, t.start.y, top) }
        end,
        Compress = function(text) return "x" .. text end,
        Decompress = function(text) return text:sub(1, 1) == "x" and text:sub(2) or nil end,
        AddNetworkString = function() end,
    }
    for _, name in ipairs({ "IsNPC", "IsWeapon", "IsRagdoll" }) do entityMeta[name] = function() return false end end

    if scenario == "capture" then
        -- The entity's place, turn and scale are taken out; the bones come back as the body has them.
        for _, scale in ipairs({ 1, 1.3 }) do
            local body = make_body(LONG)
            local rest = G.Capture(entity(body, scale))
            check(rest.model == "models/made/up.mdl", rest.model)
            for i, b in ipairs(BONES) do
                local got = rest.bones[i - 1]
                near(got.x, body.pos[i][1], 1e-6, b[1] .. " x") near(got.y, body.pos[i][2], 1e-6, b[1] .. " y") near(got.z, body.pos[i][3], 1e-6, b[1] .. " z")
                for k = 1, 9 do near(got.r[k], body.rot[i][k], 1e-6, b[1] .. " rotation " .. k) end
            end
        end
        -- The floor under a character that stands on the edge of its box: a little down counts, a ledge does not.
        local ent = entity(make_body({}))
        for _, case in ipairs({ { 0, 0 }, { -3, -3 }, { -5.9, -5.9 }, { -9, 0 }, { 2.06, 2.06 }, { 5, 0 }, { 30, 0 } }) do
            floorGap = case[1]
            near(G.FloorGap(ent), case[2], 1e-9, "floor " .. case[1] .. " from the origin")
        end
        -- Something over its feet is not the floor; the floor under it still is.
        for _, over in ipairs({ { 8, 10 }, { 12, 40 } }) do
            floorGap, shelf = -3, over
            near(G.FloorGap(ent), -3, 1e-9, "floor under something from " .. over[1] .. " to " .. over[2])
        end
        shelf = nil
    else
        -- The server's writer (sv_commands.lua) and the client's own (cl_menu.lua) through a whole start: the countdown,
        -- the blend and the dance. Both must put the pelvis at the same height, and the soles on the floor.
        local STUB = newproxy(true)
        local meta = getmetatable(STUB)
        meta.__index = function() return STUB end
        meta.__call = function() return STUB end
        meta.__tostring = function() return "" end
        meta.__concat = function(a, b) return tostring(a) .. tostring(b) end
        for _, op in ipairs({ "__add", "__sub", "__mul", "__div", "__mod", "__unm" }) do meta[op] = function() return 0 end end
        meta.__lt = function() return false end
        meta.__le = function() return false end
        meta.__len = function() return 0 end

        local wire, current = {}, nil
        local function realm(server)
            local env = { SERVER = server, CLIENT = not server, hooks = {}, receivers = {}, vars = {} }
            env._G = env
            setmetatable(env, { __index = function(_, key)
                local v = rawget(_G, key)
                if v ~= nil then return v end
                if key:find("^[A-Z][A-Z0-9_]+$") then return 0 end   -- the engine's constants
                return STUB
            end })
            env.NULL = { valid = false }
            env.hook = { Add = function(event, id, fn) env.hooks[event] = env.hooks[event] or {} env.hooks[event][id] = fn end, Remove = function() end, Run = function() end }
            env.net = {
                Receive = function(name, fn) env.receivers[name] = fn end,
                Start = function(name) current = { name = name } end,
                Send = function() wire[#wire + 1] = current end, SendToServer = function() end, Broadcast = function() end,
                BytesLeft = function() return env.reading and #env.reading * 4 or 0 end,
            }
            for _, kind in ipairs({ "String", "Bool", "Float", "Double", "UInt", "Int", "Entity", "Vector", "Angle", "Data" }) do
                env.net["Write" .. kind] = function(value) current[#current + 1] = value end
                env.net["Read" .. kind] = function() return table.remove(env.reading, 1) end
            end
            local function var(name, value)
                local v = env.vars[name] or { value = tostring(value) }
                env.vars[name] = v
                function v:GetBool() return (tonumber(self.value) or 0) ~= 0 end
                function v:GetFloat() return tonumber(self.value) or 0 end
                function v:GetInt() return math.floor(self:GetFloat()) end
                function v:GetString() return self.value end
                return v
            end
            env.CreateConVar, env.CreateClientConVar = var, var
            env.GetConVar = function(name) return env.vars[name] end
            env.include = function(path)
                local chunk = assert(loadfile(folder .. "/" .. assert(path:match("^mmd_vmd_npc/(.+)$"), path)))
                return setfenv(chunk, env)()
            end
            env.AddCSLuaFile = function() end
            env.LerpAngle, env.file = STUB, { Read = function() end, Exists = function() return false end, Find = function() return {}, {} end, Size = function() return -1 end, Write = function() end, CreateDir = function() end }
            env.MMDVMDNPC = {}
            for _, name in ipairs({ "sh_core.lua", "sh_ground.lua" }) do env.include("mmd_vmd_npc/" .. name) end
            return env
        end
        if scenario == "camera" then
            camera(realm(false))
            print("PASS camera")
            os.exit(0)
        end
        local sv, cl = realm(true), realm(false)
        sv.GetConVar = function(name) if name == "ai_disabled" then return { GetBool = function() return true end, GetInt = function() return 1 end, GetString = function() return "1" end } end return sv.vars[name] end
        sv.game = { SinglePlayer = function() return true end }
        sv.engine = { TickInterval = function() return 1 / 66 end, TickCount = function() return 0 end }
        sv.include("mmd_vmd_npc/sv_commands.lua")
        cl.include("mmd_vmd_npc/cl_menu.lua")
        local S, C = sv.MMDVMDNPC, cl.MMDVMDNPC
        -- Real rotations in an eye frame turned 90 degrees from the head,
        -- with a 15 degree key already on the bone. Repeating a paused pose
        -- must not add the previous look again.
        local function tracking(env)
            local F = env.MMDVMDNPC.FaceTracking
            local zero = { x = 0, y = 0, z = 0 }
            local function a(p, y, r) return { p = p or 0, y = y or 0, r = r or 0 } end
            local function mat(angle) return from_angles(angle.p, angle.y, angle.r) end
            local function vec(x, y, z)
                return { x = x, y = y, z = z, LengthSqr = function() return x*x + y*y + z*z end }
            end
            local settings = { mmd_vmd_npc_face_track = 1, mmd_vmd_npc_eye_track = 0, mmd_vmd_npc_face_limit = 28, mmd_vmd_npc_face_strength = 100 }
            local vars = env.GetConVar
            env.GetConVar = function(k)
                if settings[k] then return { GetFloat = function() return settings[k] end } end
                return vars(k)
            end
            local actor = { pose = a(0, 15), GetModel = function() return "rig" end, LookupBone = function() return 3 end }
            function actor:GetAngles() return a() end
            function actor:GetBoneParent() return 2 end
            function actor:GetBoneMatrix(i) return { GetAngles = function() return a(0, i == 2 and 0 or 90) end } end
            function actor:GetManipulateBoneAngles() return self.pose end
            function actor:ManipulateBoneAngles(i, value, network) check(i == 3 and network == env.SERVER, "face writer") self.pose = value end
            local state = { initiator = { GetInfoNum = function(_, k, fallback) return settings[k] or fallback end } }
            local function eyes() return { Ang = a(), Pos = zero } end
            local old = { env.LocalToWorld, env.WorldToLocal, env.isvector, env.Angle, env.angle_zero, env.vector_origin }
            env.isvector, env.Angle, env.angle_zero, env.vector_origin = function(v) return v ~= nil end, a, a(), zero
            env.LocalToWorld = function(_, child, _, parent) return zero, a(to_angles(times(mat(parent), mat(child)))) end
            env.WorldToLocal = function(v, child, _, parent)
                local m = turned(mat(parent))
                return vec(apply(m, v.x, v.y, v.z)), a(to_angles(times(m, mat(child))))
            end
            check(not F.Eyes(state.initiator), "head can track without eyes")
            local function step(t, target) F.Update(actor, state, t, target, eyes, function() end) end
            for i = 1, 150 do step(i / 60, vec(2, 5, 0)) end
            near(actor.pose.y, 43, 0.01, "bounded yaw on an authored pose")
            -- A stale attachment still contains the previous correction.
            -- A new authored key must not turn only halfway to the target.
            eyes = function() return { Ang = a(0, 28), Pos = zero } end
            for i = 1, 150 do
                actor.pose = a(0, 15)
                step(2.5 + i / 60, vec(10, 5, 0))
            end
            near(actor.pose.y, 15 + math.deg(math.atan(.5)), .01, "cached attachment does not halve the turn")
            eyes = function() return { Ang = a(), Pos = zero } end
            settings.mmd_vmd_npc_face_track = 0
            step(5.1, vec(0, 1, 0))
            near(actor.pose.y, 15, 0.01, "untick returns the animated pose")
            settings.mmd_vmd_npc_face_track = 1
            for i = 1, 150 do step(5.1 + i / 60, vec(1, 0, 2)) end
            near(math.abs(actor.pose.r), 28 * .65, 0.01, "eye pitch follows the bone axes")
            step(8, nil)
            near(actor.pose.r, 0, 0.01, "expired camera")
            near(select(2, F.Turn(vec(-1, 0, 0), 100, 75)), 0, 0.01, "directly behind")
            step(9, vec(0, 1, 0))
            actor.pose = a(0, -32)
            F.Reset(actor, state)
            near(actor.pose.y, -32, 0.01, "another writer keeps its turn")
            env.GetConVar = vars
            env.LocalToWorld, env.WorldToLocal, env.isvector, env.Angle, env.angle_zero, env.vector_origin = unpack(old,1,6)
        end
        tracking(sv)
        tracking(cl)

        local body = make_body(LONG)
        local dancer, seen = entity(body), entity(body)      -- the same entity on the server and on the player's client
        for _, e in ipairs({ dancer, seen }) do
            for _, name in ipairs({ "IsNPC" }) do e[name] = function() return true end end
            setmetatable(e, { __index = function(_, key) local v = entityMeta[key] if v ~= nil then return v end if key:find("^[A-Z]") and not key:find("^MMDVMDNPC") then return function() end end end })
            e.GetBoneCount, e.GetNW2Int, e.GetNW2Bool = function() return #BONES end, function(_, _, d) return d or 0 end, function() return true end
            e.GetClass, e.GetFlexNum = function() return "npc_citizen" end, function() return 0 end
            e.GetCollisionGroup = function() return 0 end
        end
        local ply = setmetatable({ info = { mmd_vmd_npc_ragdoll_collision = 0 } }, { __index = function(_, key) if key:find("^[A-Z]") and not key:find("^MMDVMDNPC") then return function() end end end })
        function ply:GetInfoNum(name, default) local v = self.info[name] if v == nil then return default end return v end
        function ply:IsPlayer() return true end function ply:IsAdmin() return true end function ply:EntIndex() return 1 end
        S.LookupRequiredReferenceSequenceInfo = function() return { seq = 0 } end
        S.LookupReferenceSequenceInfo, S.LookupReferenceSequence = S.LookupRequiredReferenceSequenceInfo, function() return 0 end
        S.NormalizeMotionID = function(id) return id end
        S.Skeletons = { RigForModel = function() return rig_of(body, G.HullInset * 1.195, 2.4) end }
        S.LoadMotion = function() return { frameStart = 0, frameEnd = 299, fps = 30, camera = {} } end
        S.LoadMotionForPlayback = S.LoadMotion
        S.BuiltLoaders = {}
        S.ReadBuilt = function() return nil end
        -- A share of a turn about its own axis, as the engine's matrices give it in the game.
        S.PartialRotation = function(p, y, r, share)
            local m = from_angles(p, y, r)
            local c = math.max(-1, math.min(1, (m[1] + m[5] + m[9] - 1) / 2))
            local x, yy, z = m[8] - m[6], m[3] - m[7], m[4] - m[2]
            local length = math.sqrt(x * x + yy * yy + z * z)
            if length < 1e-9 then return p * share, y * share, r * share end
            x, yy, z = x / length, yy / length, z / length
            local a = math.acos(c) * share
            local s, k, t = math.sin(a), math.cos(a), 1 - math.cos(a)
            return to_angles({ t * x * x + k, t * x * yy - s * z, t * x * z + s * yy, t * x * yy + s * z, t * yy * yy + k, t * yy * z - s * x,
                t * x * z - s * yy, t * yy * z + s * x, t * z * z + k })
        end
        S.ModelFlexList = function() return {} end

        local built = motion(body, 300, function(f) local a = 45 * wave(f, 40) return { hip = a, knee = 2 * a, travel = f * 0.2, air = f > 200 and f < 212 and 15 * math.sin((f - 200) / 12 * math.pi) or 0 } end)
        built.format, built.model = S.BuiltFormat, dancer:GetModel()
        S.BuiltCache = {}
        S.BuiltPath = function() return "built/m.json" end
        S.BuiltCache["built/m.json"] = built
        S.DebugTargets = { [ply] = dancer }

        local function deliver()
            for _, message in ipairs(wire) do
                local bytes = 0
                for _, v in ipairs(message) do bytes = bytes + (type(v) == "string" and #v or 4) end
                check(bytes < 65000, "a message of " .. bytes .. " bytes: " .. message.name)
                if message.name == "mmdvmd_ground" or message.name == "mmdvmd_ground_way" then
                    cl.reading = {}
                    for i, v in ipairs(message) do cl.reading[i] = v end
                    cl.receivers[message.name]()
                end
            end
            wire = {}
        end
        local pelvis = ID.Pelvis
        local function manip(e) local m = e.manip[pelvis] return m and m[7] or 0 end
        local function sole(e) return sole_height(body, e:packets()) end

        local ok, why = S.StartPlaybackForPlayer(ply, "m", {}, { startDelay = 2, eyeTrackMode = "off", musicEnabled = false })
        check(ok, "the dance did not start: " .. tostring(why))
        local state = S.Playbacks[dancer]
        check(state ~= nil and state.ground and state.ground.base, "the dancer was not measured")
        near(state.ground.base, -2.4, 1e-6, "height of its reference pose")
        near(sole(dancer), 0, 0.01, "soles of the reference pose in the countdown")
        deliver()
        local started, reached, compared, biggest, jumpTop = clock, 0, 0, 0, 0
        local playing = false
        for tick = 1, 12 * 66 do
            clock = clock + 1 / 66
            sv.hooks.Think.MMDVMDNPCGround()
            sv.hooks.Think.MMDVMDNPCBuiltPlaybackThink()
            deliver()
            local into = clock - state.started
            if into < 0 then
                near(sole(dancer), 0, 0.1, "soles in the countdown, " .. into .. " s before the dance")
            elseif into < 299 / 30 then
                if not playing then
                    playing = true
                    check(state.ground.offsets ~= nil, "the heights were not ready when the dance began")
                    check(C.Ground.Received[7] and C.Ground.Received[7].offsets, "the player's client has no heights")
                    -- This body is no MMD body in size, so the camera is told the way of the dance (issue 89).
                    local size, way = state.ground.reference / S.Ground.CameraHead, C.Ground.Ways[7]
                    check(math.abs(size - 1) > 0.03 and way and #way[1] == 300 and #way[3] == 300, "the camera is not told the way, size " .. size)
                    local path = S.BuiltTravelPath(built, state.ground.pelvisBone)
                    for _, i in ipairs({ 1, 150, 300 }) do near(way[1][i], path.x[i], 0.01, "its travel") near(way[3][i], path.level[i], 0.01, "its floor") end
                    C.LocalPlaybacks = { [seen] = { built = built, ent = seen, started = state.started, nextTick = 0, lastServerSync = clock } }
                end
                C.LocalPlaybacks[seen].lastServerSync = clock
                cl.hooks.Think.MMDVMDNPCLocalInterpolatedPlayback()
                near(manip(seen), manip(dancer), 1e-9, "the client's pelvis against the server's at " .. string.format("%.2f", into) .. " s")
                compared = compared + 1
                local h = sole(dancer)
                if into > 200 / 30 and into < 213 / 30 then jumpTop = math.max(jumpTop, h) else biggest = math.max(biggest, math.abs(h)) end
            end
        end
        check(compared > 500, "the two writers were compared only " .. compared .. " times")
        near(biggest, 0, 0.2, "soles through the dance")
        near(jumpTop, 15, 0.3, "top of the jump")

        -- A dance played from the bottom of a knee bend: the blend into it bends the legs as well.
        S.StopPlayback(dancer, true)
        check(S.StartPlaybackForPlayer(ply, "m", {}, { startDelay = 2, eyeTrackMode = "off", musicEnabled = false, startFrame = 20 }), "the dance did not start at a frame")
        state = S.Playbacks[dancer]
        local lowest, steps = 0, 0
        for _ = 1, 2 * 66 do
            clock = clock + 1 / 66
            sv.hooks.Think.MMDVMDNPCGround() sv.hooks.Think.MMDVMDNPCBuiltPlaybackThink() deliver()
            near(sole(dancer), 0, 0.15, "soles in the blend into a knee bend")
            lowest, steps = math.min(lowest, manip(dancer)), steps + 1
        end
        check(lowest < -10 and steps == 132, "the blend did not bend the legs: " .. lowest)

        -- The settings act on a dance that is playing: the constant without the automatic, the height on top of either.
        S.StopPlayback(dancer, true)
        ply.info.mmd_vmd_npc_ground_feet = 0
        cl.vars.mmd_vmd_npc_ground_feet.value = "0"
        check(S.StartPlaybackForPlayer(ply, "m", {}, { startDelay = 2, eyeTrackMode = "off", musicEnabled = false }), "the second dance did not start")
        state = S.Playbacks[dancer]
        deliver()
        near(manip(dancer), 0, 1e-9, "reference pose with the setting off")
        local function run(seconds)
            for _ = 1, seconds * 66 do
                clock = clock + 1 / 66
                sv.hooks.Think.MMDVMDNPCGround() sv.hooks.Think.MMDVMDNPCBuiltPlaybackThink() deliver()
            end
            C.LocalPlaybacks = { [seen] = { built = built, ent = seen, started = state.started, nextTick = 0, lastServerSync = clock } }
            cl.hooks.Think.MMDVMDNPCLocalInterpolatedPlayback()
            near(manip(seen), manip(dancer), 1e-9, "the client's pelvis against the server's")
            local at = (clock - state.started) * 30
            local lower = math.floor(at)
            local a, b = built.frames[lower + 1].bones[7], built.frames[lower + 2].bones[7]
            return manip(dancer) - (a + (b - a) * (at - lower))
        end
        near(run(3), -2.5, 1e-6, "offset with the setting off")
        -- The camera round a dancer of another size needs its way all the same.
        check(state.ground.offsets == nil and C.Ground.Received[7].offsets == nil, "heights nobody asked for")
        check(C.Ground.Ways[7] and #C.Ground.Ways[7][1] == 300, "no way for the camera with the setting off")
        ply.info.mmd_vmd_npc_height_offset, cl.vars.mmd_vmd_npc_height_offset.value = 4, "4"
        near(run(0.1), 1.5, 1e-6, "offset with the setting off and a height of 4")
        ply.info.mmd_vmd_npc_ground_feet, cl.vars.mmd_vmd_npc_ground_feet.value = 1, "1"
        run(1)
        near(sole(dancer), 4, 0.35, "soles with the setting on and a height of 4")
        local initial = state.ground.offsets
        ply.info.mmd_vmd_npc_z_override, cl.vars.mmd_vmd_npc_z_override.value = 1, "1"
        run(1)
        local g = C.Ground.ForEntity(seen)
        check(g.locked and g.offsets and state.ground.offsets ~= initial, "override reused ordinary offsets")
        near(g.reference, state.ground.reference, 1e-6, "standing height sent to camera")
        g.offsets, g.base, g.since, g.scale, g.fps, g.gap = { -4, -8, -40 }, 0, 0, 1.25, 30, 1
        local track = { frameStart = 10, fps = 60 }
        for _, reference in ipairs({ 28.08, 56.15, 112.3 }) do
            g.reference = reference
            local size, _, _, _, lift = C.Ground.CameraFit(seen, track, 11, true, 0, 0)
            near(size, reference / 56.15, .001, "the path as large as the dancer")
            near(lift, 1 - 2 * 1.25, .001, "a locked stage")
            size, _, _, _, lift = C.Ground.CameraFit(seen, track, 13, false, 0, 0)
            near(size, 1, 0, "the path as made with auto off")
            near(lift, 1 - 4 * 1.25, .001, "hold across a cut with auto off")
        end
        ply.info.mmd_vmd_npc_z_override, cl.vars.mmd_vmd_npc_z_override.value = 0, "0"
        run(1)
        check(state.ground.offsets == initial and not C.Ground.ForEntity(seen).locked, "ordinary cache not restored")
        near(C.Ground.Ways[7][3][20], S.BuiltTravelPath(built, state.ground.pelvisBone).level[20], 0.01, "the way after the floor was unlocked")
        -- Ten minutes of it: the heights and the way fill 72,000 bytes together. A quarter of an hour: no way, but the heights.
        S.StopPlayback(dancer, true)
        for _, frames in ipairs({ 18000, 21000 }) do
            local long = { format = built.format, model = built.model, frames = {}, frame_start = 0, frame_end = frames - 1, fps = 30 }
            for i = 1, frames do long.frames[i] = built.frames[(i - 1) % 300 + 1] end
            S.BuiltCache["built/m.json"] = long
            check(S.StartPlaybackForPlayer(ply, "m", {}, { startDelay = 2, eyeTrackMode = "off", musicEnabled = false }), "the long dance did not start")
            state = S.Playbacks[dancer]
            for _ = 1, 20000 do
                if state.ground.offsets then break end
                clock = clock + 1e-5
                sv.hooks.Think.MMDVMDNPCGround()
            end
            deliver()
            check(C.Ground.Received[7].offsets and #C.Ground.Received[7].offsets == frames, "the heights of a long dance")
            local long_way = C.Ground.Ways[7]
            check((long_way ~= nil) == (frames == 18000), "the way of a dance of " .. frames .. " frames")
            check(not long_way or long_way.cuts[301] and not long_way.cuts[300], "its cuts")
            S.StopPlayback(dancer, true)
        end
        S.BuiltCache["built/m.json"] = built
        -- A model that cannot be read dances all the same, lowered by the constant.
        S.StopPlayback(dancer, true)
        ply.info.mmd_vmd_npc_height_offset, cl.vars.mmd_vmd_npc_height_offset.value = 0, "0"
        S.Ground.Shapes, S.Skeletons = {}, { RigForModel = function() error("a broken rig") end }
        local complaint
        sv.ErrorNoHalt = function(text) complaint = text end
        check(S.StartPlaybackForPlayer(ply, "m", {}, { startDelay = 2, eyeTrackMode = "off", musicEnabled = false }), "the dance of a broken model did not start")
        state = S.Playbacks[dancer]
        check(complaint and complaint:find("a broken rig", 1, true), "nothing was said about the broken model")
        deliver()
        near(run(3), -2.5, 1e-6, "offset of a model that cannot be read")
        -- Nothing of the old setting is asked for any more.
        check(cl.vars.mmd_vmd_npc_pelvis_z_offset == nil, "the old slider's variable is still made")
    end
else
    error("no such scenario: " .. scenario)
end
print("PASS " .. scenario)
