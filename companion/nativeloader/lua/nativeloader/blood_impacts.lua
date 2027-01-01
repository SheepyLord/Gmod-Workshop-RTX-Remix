-- Client BloodImpact override. Source keeps the engine dispatch. In RTX a single palette and budget govern each hit.
local BO = BloodOverhaul
local Budget = include("nativeloader/blood_budget.lua")
local enabled = CreateClientConVar("nativeloader_blood_impacts", "1", true, false)
local amount = CreateClientConVar("nativeloader_blood_amount", "1", true, false, "Blood impact amount", 0, 2)
local particles, stains, events = Budget.New(640, 512), Budget.New(48, 384), Budget.New(80, 80)
local active, materials, recent_hits = {}, {}, {}
local ragdoll_checks = Budget.New(160, 160)
local world_checks = Budget.New(48, 48)
local stats = { impacts = 0, stock = 0, culled = 0, particles = 0, stains = 0, denied = 0, landings = 0, trace_misses = 0,
    accepted = 0, suppressed = 0, liquid = 0, sprites = 0, mist = 0, claimed = 0, duplicates = 0, disabled = 0, failed = 0,
    model_marks = 0, model_hidden = 0, world_seen = 0, world_marks = 0, world_ambiguous = 0, world_denied = 0 }
BO.ImpactStats = stats
BO.ImpactBudgets = { particles = particles, stains = stains, events = events }

local function finite(value, fallback, low, high)
    if type(value) ~= "number" or value ~= value or math.abs(value) == math.huge then return fallback end
    return math.Clamp(value, low, high)
end
function BO.ImpactPlan(scale, distance, quality)
    -- Stock UTIL_BloodImpact carries blood amount (up to 255), not a 0..1 size multiplier.
    -- A soft square-root response keeps pistol/rifle/pellet amounts distinct, also in multiplayer.
    scale = math.Clamp(math.sqrt(finite(scale, 12, 0.5, 255) / 12), 0.4, 2.8)
    distance = finite(distance, 0, 0, 100000)
    quality = finite(quality, 1, 0, 2)
    if distance > 4096 or quality <= 0 then return 0, scale end
    local lod = distance > 2048 and 0.25 or (distance > 768 and 0.55 or 1)
    return math.Clamp(math.floor((12 + 8 * scale) * quality * lod + 0.5), 1, 42), scale
end

local function tint(entry, col)
    col = col or BO.DropColour(entry.code, entry.index)
    -- Again with each impact, but not with each of its drops: materials that the game reloads during a map come back white.
    local now = CurTime()
    if entry.at == now and entry.r == col.r and entry.g == col.g and entry.b == col.b then return end
    entry.at, entry.r, entry.g, entry.b = now, col.r, col.g, col.b
    entry.mat:SetVector("$color", Vector(col.r / 255, col.g / 255, col.b / 255))
end
local function material(code, index, mist, colour)
    local family = BO.Family(code)
    -- One material for each colour: only a scheme that colours every pattern in its own way needs one for each pattern.
    -- The first impact of a map made some fifty of them, and the drops of each are a draw of their own.
    if not colour and not BO.ColourVaries(code) then index = 1 end
    local key = family .. "_" .. index .. (mist and "_mist" or "_drop")
    if not materials[key] then
        local mat = CreateMaterial("nlfluid_" .. key, "UnlitGeneric", {
            ["$basetexture"] = "particle/nlfluid/" .. (mist and "mist" or "drop"),
            ["$translucent"] = "1", ["$vertexcolor"] = "1", ["$vertexalpha"] = "1",
        })
        if not mat or mat:IsError() then return end
        materials[key] = { mat = mat, code = code, index = index }
    end
    local entry = materials[key]
    tint(entry, colour)
    return entry.mat
end
BO.ParticleMaterial = material
hook.Add("NativeLoaderBloodColoursChanged", "nativeloader_blood", function()
    for _, entry in pairs(materials) do tint(entry) end
end)
local cleanups = { [true] = 0, [false] = 0 } -- human and alien callbacks expire independently
local function clear_particles(human)
    if human ~= false then cleanups[true] = cleanups[true] + 1 end
    if human ~= true then cleanups[false] = cleanups[false] + 1 end
    if human == nil then recent_hits = {} end
    local now = CurTime()
    for i = #active, 1, -1 do
        local entry = active[i]
        if human == nil or entry.human == human then
            if entry.expires > now then pcall(entry.particle.SetDieTime, entry.particle, 0) end
            active[i] = active[#active]
            active[#active] = nil
        end
    end
end
local function clear_all(human)
    clear_particles(human)
    if not BO.Liquid then return end
    if human ~= nil and BO.Liquid.Retire then BO.Liquid.Retire(human) else BO.Liquid.Clear() end
end
hook.Add("NativeLoaderRendererChanged", "nativeloader_blood", function(traced) if not traced then clear_particles() end end)
hook.Add("NativeLoaderShaderChanged", "nativeloader_blood", function(source) if source then clear_particles() end end)
for _, name in ipairs({ "nativeloader_blood_impacts", "bloodoverhaul_enable", "nativeloader_blood_amount" }) do
    cvars.AddChangeCallback(name, function()
        if not enabled:GetBool() or not BO.ConVars.enable:GetBool() or amount:GetFloat() <= 0 then clear_all() end
    end, "nativeloader_blood_impacts")
end
for _, key in ipairs({ "violence_hblood", "violence_ablood", "r_drawparticles" }) do
    local group = key
    cvars.AddChangeCallback(key, function(_, _, new)
        if tonumber(new) ~= 0 then return end
        if group == "r_drawparticles" then clear_all() else clear_all(group == "violence_hblood") end
    end, "nativeloader_blood_impacts")
end
local function reset()
    clear_all()
    particles:Reset() stains:Reset() events:Reset() ragdoll_checks:Reset()
    world_checks:Reset()
end
hook.Add("PostCleanupMap", "nativeloader_blood", reset)
concommand.Add("bloodoverhaul_clear", function()
    RunConsoleCommand("r_cleardecals")
    reset()
end)
concommand.Add("nativeloader_blood_status", function()
    particles:Prune(CurTime())
    print(string.format("[nlblood] impacts=%d stock=%d culled=%d particles=%d live<=%d/512 recent=%d/640 stains=%d/384 denied=%d",
        stats.impacts, stats.stock, stats.culled, stats.particles, #particles.live, #particles.recent,
        stains.total, stats.denied))
    print(string.format("[nlblood] accepted=%d liquid=%d sprites=%d mist=%d claimed=%d suppressed=%d duplicates=%d disabled=%d failed=%d last=%s palette=%s",
        stats.accepted, stats.liquid, stats.sprites, stats.mist, stats.claimed, stats.suppressed, stats.duplicates,
        stats.disabled, stats.failed, stats.provider or "-", stats.palette or "-"))
    print(string.format("[nlblood] projected=%d model=%d dry=%d", stats.stains, stats.model_marks, stats.model_hidden))
    print(string.format("[nlblood] world=%d seen=%d ambiguous=%d denied=%d",
        stats.world_marks, stats.world_seen, stats.world_ambiguous, stats.world_denied))
    if BO.Liquid then print("[nlblood] " .. BO.Liquid.Status()) end
end)

local function bloodless(code)
    if code == -1 or code == 255 then return true end -- DONT_BLEED, also as the unsigned CEffectData byte
    if not BO.Family(code) or not GetConVar then return false end
    local blood = GetConVar(code == 0 and "violence_hblood" or "violence_ablood")
    return blood and not blood:GetBool()
end
local function hidden(code)
    local draw = BO.Family(code) and GetConVar and GetConVar("r_drawparticles")
    return bloodless(code) or (draw and not draw:GetBool())
end

-- All stains have an infinite lifetime in this budget. An unsuccessful
-- projection spent its attempt this second, but has no live decal. A
-- delayed callback must never release a slot from a later cleanup epoch.
local function refund_stain(pool)
    if pool == stains.live and pool[#pool] == math.huge then
        pool[#pool] = nil
        stains.total = stains.total - 1
    end
end

-- found: what the caller's own trace found there. along, longer: a drop that came in flat drew its stain out in that direction on the surface, so many times
-- longer than wide. Answers false when there is nothing to stain.
local function stamp(code, index, size, position, normal, found, along, longer, model, immediate)
    if BO.SourceActive() or not enabled:GetBool() or not BO.ConVars.enable:GetBool() or amount:GetFloat() <= 0 or hidden(code) then return end
    stains:Prune(CurTime())
    if #stains.recent >= stains.rate or stains.total >= stains.maximum then return end
    local tr = found or util.TraceLine({ start = position + normal * 2, endpos = position - normal * 3, mask = MASK_SOLID })
    if not tr or not tr.Hit or tr.HitSky or tr.StartSolid or tr.AllSolid or not tr.HitNormal or tr.HitNormal:LengthSqr() < .01
        or not tr.HitPos or (not tr.HitWorld and not IsValid(tr.Entity)) then
        stats.trace_misses = stats.trace_misses + 1
        return false
    end
    -- (Places of its own: a caller may use its trace again before a stain that waits is made.)
    local world, entity, at, facing, made = tr.HitWorld, tr.Entity, tr.HitPos * 1, tr.HitNormal * 1, cleanups[code == 0]
    -- On the map util.DecalEx takes its direction for the way that a decal's width goes; the surface's own normal, as given without one, leaves that to the
    -- engine. On models, the map's static ones too, it is where the surface faces: they cannot be turned, so a long stain is only larger there.
    local wide, high, way = longer or 1, 1, facing
    if along and world and tr.HitTexture ~= "**studio**" then way = along else wide, high = math.sqrt(wide), math.sqrt(wide) end
    local ready = not world or BO.Ready(code, index)
    if (not ready and immediate) or not stains:Take(CurTime(), math.huge) then return end
    local pending = stains.live
    local function project()
        if made ~= cleanups[code == 0] or hidden(code) then return end
        local mat = (model and BO.ModelPattern or BO.Pattern)(code, index)
        if not mat then return end
        local scale = size * finite(BO.ConVars.size:GetFloat(), 1, 0.25, 3) / BO.Shapes[index].units
        if util.DecalEx(mat, world and game.GetWorld() or entity, at, way, color_white, scale * wide, scale * high) == false then return end
        return true
    end
    local function place()
        local pool = pending
        pending = nil
        if pool ~= stains.live then return false end
        local ok, placed = pcall(project)
        if ok and placed then
            stats.stains = stats.stains + 1
            return true
        end
        refund_stain(pool)
        if not ok then stats.projection_errors = (stats.projection_errors or 0) + 1 end
        return false
    end
    -- A drop that lands before its pattern is loaded leaves its stain some frames later, if it lies on the world: on
    -- something that moves it could miss it.
    if ready then return place() end
    if pcall(BO.Prepare, code, index, place) then return true end
    refund_stain(pending)
    pending = nil
    return false
end
BO.Stamp = stamp

-- A liquid hit stands for the larger drops. Keep the short mist, every fifth particle, within the same budget.
local function liquid(sample, origin, direction, distance, scale, count, body)
    local fluid = BO.Liquid
    if not fluid or not fluid.Ready(origin, distance) then return false end
    local now, wanted = CurTime(), count - math.floor(count / 5)
    local room = particles:Room(now, wanted)
    if room < 2 then return false end
    local ok, made = fluid.Hit(origin, direction, scale, room, sample.code, body, sample)
    if not ok then return false end
    -- A nearly full pool can accept a fraction of the hit. A provider with the old contract returns true alone.
    made = math.floor(finite(made, room, 1, room))
    particles:TakeMany(now, 1.2, made)
    stats.denied, stats.liquid = stats.denied + wanted - made, stats.liquid + 1
    return true
end

local function emit(batch, sample, origin, direction, gain, count, flows)
    local now, epoch = CurTime(), cleanups[sample.code == 0]
    local wanted = flows and math.floor(count / 5) or count
    if wanted == 0 then return end
    local room = particles:Room(now, wanted)
    stats.denied = stats.denied + wanted - room
    if room == 0 then batch.full = true return end
    local emitter = ParticleEmitter(origin)
    if not emitter then return end
    batch.emitter = emitter
    for i = #active, 1, -1 do if active[i].expires <= now then table.remove(active, i) end end
    local code = sample.code
    local dropMat = not flows and material(code, sample.index, false, sample.colour)
    local mistMat = count >= 5 and material(code, sample.index, true, sample.colour)
    for i = flows and 5 or 1, count, flows and 5 or 1 do
        if batch.made >= room then break end
        local mist = i % 5 == 0
        local forward = not mist and i % 3 ~= 0
        local lifetime = mist and math.Rand(0.10, 0.22) or math.Rand(0.75, 1.8)
        local mat = dropMat
        if mist then mat = mistMat end
        local particle = mat and emitter:Add(mat, origin + direction * (forward and 1.5 or -1.5))
        if particle then
            batch.pending = particle
            local spread = forward and 0.42 or 0.85
            local axis = (direction * (forward and 1 or -1) + VectorRand() * spread):GetNormalized()
            local speed = math.Rand(forward and 160 or 80, forward and 460 or 240) * gain
            local size = mist and math.Rand(1.1, 2.4) or (i % 7 == 0 and math.Rand(0.65, 1) or math.Rand(0.12, 0.48))
            particle:SetVelocity(axis * speed)
            particle:SetLifeTime(0) particle:SetDieTime(lifetime)
            particle:SetStartAlpha(mist and 40 or 235) particle:SetEndAlpha(0)
            particle:SetStartSize(size) particle:SetEndSize(mist and size * 2.8 or size * 0.65)
            particle:SetRoll(math.Rand(0, 360)) particle:SetRollDelta(math.Rand(-1, 1))
            particle:SetColor(255, 255, 255)
            particle:SetLighting(true)
            -- Larger drops retain more momentum; fine mist dissipates near the entrance.
            particle:SetAirResistance(mist and 20 or (size < 0.3 and 3.5 or 0.9))
            particle:SetGravity(Vector(0, 0, mist and -80 or -600))
            particle:SetCollide(not mist) particle:SetBounce(0)
            if not mist then
                local index = sample.mixed and math.random(#BO.Shapes) or sample.index
                BO.Prepare(code, index)
                local landed = false
                particle:SetCollideCallback(function(p, pos, normal)
                    if landed or epoch ~= cleanups[code == 0] then return end
                    landed = true
                    stats.landings = stats.landings + 1
                    p:SetDieTime(0)
                    local pattern = BO.ColourVaries(code) and sample.index or index
                    stamp(code, pattern, math.Clamp(size * math.Rand(3, 6), 0.5, 5), pos, normal)
                end)
            end
            -- An add-on can make nested admissions while constructing a particle. Commit only
            -- a fully configured particle that still fits, and retire the unfinished one below.
            if epoch ~= cleanups[code == 0] or #particles.recent >= particles.rate or #particles.live >= particles.maximum then
                batch.full = true
                break
            end
            particles:TakeMany(now, lifetime, 1)
            if mist then stats.mist = stats.mist + 1 end
            active[#active + 1] = { particle = particle, expires = now + lifetime, human = code == 0 }
            batch.made, batch.pending = batch.made + 1, nil
        end
    end
end

local function is_ragdoll(ent)
    return IsValid(ent) and ((ent.IsRagdoll and ent:IsRagdoll()) or ent:GetClass() == "prop_ragdoll")
end
local function generation(ent) return ent.GetCreationID and ent:GetCreationID() end
local function binding(ent) return ent.GetNW2Int and ent:GetNW2Int("MMDHLGeneration", 0) or 0 end
local function frame_number() return FrameNumber and FrameNumber() or CurTime() end
-- The engine often sends BloodImpact without an entity. Bind that report to the first matching
-- surface in this frame. Each dispatch name consumes one observation per pellet in arrival order.
-- Even a cull, external claim or failed provider has a record. Only our own spray has a sample.
local function contact(name, body, code, pos, direction, start, create)
    local now, family = CurTime(), BO.Family(code)
    local id, actor = body and generation(body), body and binding(body)
    while recent_hits[1] and (now < recent_hits[1].time or now - recent_hits[1].time > .025) do
        table.remove(recent_hits, 1)
    end
    if body then
        for _, h in ipairs(recent_hits) do
            local same = h.body == body and h.id == id and h.actor == actor
            if (same and create or (same or not h.body) and h.time == now and h.first_frame == frame_number())
                and h.family == family and not h.names[name] and (h.pos - pos):LengthSqr() < .004
                and (h.way - direction):LengthSqr() < .0001 and (not h.start or not start or (h.start - start):LengthSqr() < .004) then
                h.body, h.id, h.actor = body, id, actor
                h.names[name], h.start = true, h.start or (start and start * 1)
                return h, true
            end
        end
    end
    if not create then return end
    local h = { body = body, id = id, actor = actor, family = family, pos = pos * 1, way = direction,
        start = start and start * 1, time = now, first_frame = frame_number(), names = { [name] = true } }
    -- Keep the whole surface-check window, including culled events. Evicting the oldest before
    -- its matching report arrives turns an ordered sequence of reports into a second burst.
    if #recent_hits < ragdoll_checks.rate then recent_hits[#recent_hits + 1] = h end
    return h, false
end

local function provider_error(key, reason)
    if not stats[key] then print("[nlblood] " .. key .. " (first failure): " .. tostring(reason)) end
    stats[key] = (stats[key] or 0) + 1
end
local function cancel(particle) particle:SetDieTime(0) end
local function finish(emitter) emitter:Finish() end
local function spray(...)
    -- Protect the burst once, outside the particle loop. A failing Add must still finish
    -- the emitter, and any particles already admitted still own this hit.
    local batch = { made = 0 }
    local ok, err = pcall(emit, batch, ...)
    if batch.pending then pcall(cancel, batch.pending) end
    if batch.emitter then
        local closed, why = pcall(finish, batch.emitter)
        if not closed then provider_error("finish_errors", why) end
    end
    if not ok then provider_error("emitter_errors", err) end
    stats.particles = stats.particles + batch.made
    return batch.made, batch.full
end
local asking
local function choose(code, origin, normal, direction, raw, quality, body)
    stats.last_colour, stats.last_scale = code, raw
    stats.impacts = stats.impacts + 1
    local distance = EyePos():Distance(origin)
    local count, scale = BO.ImpactPlan(raw, distance, quality)
    if count == 0 or not events:Take(CurTime(), 0) then
        stats.culled = stats.culled + 1
        return "culled"
    end
    local sample = BO.ImpactSample(code)
    sample.scale = scale
    stats.palette = BO.ConVars.scheme:GetString() .. "/" .. BO.Family(code) .. "/" .. sample.index
    -- RTX Water and add-ons get first refusal, with the same byte RGB as the selected drop.
    local outer = asking
    asking = { code = code, body = body, pos = origin, way = direction }
    local c = sample.colour
    local ok, claim = pcall(hook.Run, "NativeLoaderBloodImpact", origin, normal, scale, Color(c.r, c.g, c.b))
    asking = outer
    if not ok then provider_error("query_errors", claim) end
    if ok and claim == true then
        stats.claimed, stats.accepted = stats.claimed + 1, stats.accepted + 1
        return "claimed"
    end
    if particles:Room(CurTime(), 1) == 0 then
        stats.culled, stats.denied = stats.culled + 1, stats.denied + count
        return "culled"
    end
    local ready, flows = pcall(liquid, sample, origin, direction, distance, scale, count, is_ragdoll(body) and body or nil)
    if not ready then
        provider_error("liquid_errors", flows)
        flows = false
    end
    local made, full = spray(sample, origin, direction, scale, count, flows)
    if not flows and made == 0 then
        if full then
            stats.culled = stats.culled + 1
            return "culled"
        end
        stats.failed = stats.failed + 1
        return "failed"
    end
    stats.accepted = stats.accepted + 1
    if flows then return "liquid", sample end
    stats.sprites = stats.sprites + 1
    return "sprites", sample
end

local function dispatch(name, code, origin, normal, raw, quality, body, start)
    local direction = normal:GetNormalized()
    if direction:LengthSqr() < .1 then direction = Vector(0, 0, 1) end
    -- A listener can synchronously re-emit its own query, without a second pellet.
    if asking and asking.code == code and (not body or body == asking.body) and (asking.pos - origin):LengthSqr() < .004
        and (asking.way - direction):LengthSqr() < .0001 then
        stats.duplicates = stats.duplicates + 1
        return "duplicate"
    end
    local h, repeated = contact(name, body, code, origin, direction, start, true)
    if repeated then
        stats.duplicates = stats.duplicates + 1
        -- A bare surface effect cannot forward a failed BloodImpact. Its first actual
        -- BloodImpact can do that once, using the original engine data.
        if name == "BloodImpact" and h.owner == "failed" then return "failed" end
        return "duplicate", h.sample, h
    end
    h.owner, h.sample = choose(code, origin, normal, direction, raw, quality, body)
    return h.owner, h.sample, h
end

local ragdoll_colours, ragdolls = setmetatable({}, {__mode = "k"}), setmetatable({}, {__mode = "k"})
local function blood_of(ent)
    local code
    if ent.GetBloodColor then code = ent:GetBloodColor() end
    if code ~= nil then return code end -- a current opt-out wins over an earlier donor
    local saved = ragdoll_colours[ent]
    if saved and saved.id == generation(ent) and saved.actor == binding(ent) then return saved.code end
    -- Model Hotloader already publishes this handoff. A recycled carrier or a different import with
    -- the same model cannot lend the new body its colour. Never guess from its owner or model path.
    if not ent.GetNW2Entity or not is_ragdoll(ent) or binding(ent) == 0 then return end
    local source = ent:GetNW2Entity("MMDHLFormerActor")
    local prior = ent:GetNW2Int("MMDHLFormerGeneration", 0)
    if prior > 0 and IsValid(source) and source.GetBloodColor and binding(source) == prior then
        return source:GetBloodColor()
    end
end
local function active_amount()
    if BO.SourceActive() or not enabled:GetBool() or not BO.ConVars.enable:GetBool() then return 0 end
    return amount:GetFloat()
end
function BO.BloodEnabled(code)
    return active_amount() > 0 and BO.Family(code) ~= nil and not hidden(code)
end
local EFFECT = { NativeLoaderBloodAdapter = true }
function EFFECT:Init(data)
    local code, quality = data:GetColor(), active_amount()
    local ent = data.GetEntity and data:GetEntity()
    if not IsValid(ent) or ent.IsWorld and ent:IsWorld() then ent = nil end
    if ent and BO.Family(code) then code = blood_of(ent) or code end
    if hidden(code) then
        stats.provider, stats.disabled = "hidden", stats.disabled + 1
        return
    end
    if quality <= 0 or not BO.Family(code) then
        stats.provider = BO.SourceActive() and "source" or "stock"
        if quality <= 0 then stats.disabled = stats.disabled + 1 end
    else
        local pos, way = data:GetOrigin(), data:GetNormal()
        stats.provider = dispatch("BloodImpact", code, pos, way, data:GetScale(), quality, ent)
        if stats.provider ~= "failed" then
            stats.suppressed = stats.suppressed + 1
            return
        end
    end
    stats.stock = stats.stock + 1
    util.Effect("BloodImpact", data, false)
end
function EFFECT:Think() return false end
function EFFECT:Render() end
-- An installed Lua provider owns BloodImpact. Do not wrap it or bypass it with a separate ragdoll spray.
local function other_provider()
    local other = effects.Create and effects.Create("BloodImpact")
    return other and not other.NativeLoaderBloodAdapter
end
if not other_provider() then effects.Register(EFFECT, "BloodImpact") end

-- Server ragdolls send Impact. Client ragdolls can instead be intersected
-- by a world Impact/RagdollImpact ray. Observe those existing dispatches, keeping native physics,
-- sounds, decals and any previously registered Lua effect. There is no new server hook or message.
local function remember(ent)
    if is_ragdoll(ent) then ragdolls[ent] = true end
end
hook.Add("OnEntityCreated", "nativeloader_blood_ragdolls", function(ent) timer.Simple(0, function() remember(ent) end) end)
hook.Add("InitPostEntity", "nativeloader_blood_ragdolls", function() for _, ent in ipairs(ents.GetAll()) do remember(ent) end end)
hook.Add("CreateClientsideRagdoll", "nativeloader_blood_ragdolls", function(source, ragdoll)
    remember(ragdoll)
    if IsValid(source) and source.GetBloodColor and IsValid(ragdoll) then
        local code = source:GetBloodColor()
        if code ~= nil then ragdoll_colours[ragdoll] = { code = code, id = generation(ragdoll), actor = binding(ragdoll) } end
    end
end)
local SURFACE_COLOUR = { [70] = 0, [66] = 0, [72] = 1, [65] = 4 } -- MAT_FLESH/BLOODYFLESH/ALIENFLESH/ANTLION
local decal_settings = { "r_decals", "mp_decals" }

-- After BloodImpact and its actor's Impact the game can send several world decals at independently
-- chosen positions. Their data contains no actor. Only a unique, same-frame shot can own the mark.
local function world_mark(at, stock, variant)
    stats.world_seen = stats.world_seen + 1
    if not BO.BloodEnabled(stock) or other_provider() then return false end
    local gibs = GetConVar(stock == 0 and "violence_hgibs" or "violence_agibs")
    if gibs and not gibs:GetBool() then return false end
    for _, key in ipairs(decal_settings) do
        local cv = GetConVar(key)
        if cv and not cv:GetBool() then return false end
    end
    local now, frame = CurTime(), frame_number()
    local shot, axis
    for i = #recent_hits, 1, -1 do
        local h = recent_hits[i]
        if h.time ~= now then break end
        if h.world_frame == frame and (h.family == "red") == (stock == 0) then
            local v = at - h.pos
            local length = v:LengthSqr()
            if length >= 1 and length <= 172 * 172 and h.way:Dot(v) >= .96 * math.sqrt(length) then
                if shot then
                    stats.world_ambiguous = stats.world_ambiguous + 1
                    return false
                end
                shot, axis = h, v
            end
        end
    end
    if not shot or not shot.sample or (shot.marks or 0) >= 4 then return false end
    local ent, sample = shot.body, shot.sample
    if not IsValid(ent) or generation(ent) ~= shot.id or binding(ent) ~= shot.actor then return false end
    local current = blood_of(ent)
    if current ~= nil and BO.Family(current) ~= shot.family then return false end
    if not BO.BloodEnabled(sample.code) or not BO.StockWorld(stock, variant) then return false end
    local wanted, own = BO.Colour(sample.code, sample.index), BO.Colour(stock, variant)
    if wanted.r == own.r and wanted.g == own.g and wanted.b == own.b then return false end
    -- A delayed mark cannot confirm a replacement. The actor's matching mark normally loaded
    -- this pattern already. Never force a cold texture load from a network callback.
    if not BO.Ready(sample.code, sample.index) or stains:Room(now, 1) == 0 or not world_checks:Take(now, 0) then
        stats.world_denied = stats.world_denied + 1
        return false
    end
    local ray = axis:GetNormalized()
    local tr = util.TraceLine({ start = shot.pos, endpos = at + ray * 2,
        mask = bit.band(MASK_SOLID_BRUSHONLY, bit.bnot(CONTENTS_GRATE or 8)) })
    if not tr or not tr.Hit or not tr.HitWorld or tr.HitSky or tr.StartSolid or tr.AllSolid or tr.HitTexture == "**studio**"
        or not tr.HitPos or (tr.HitPos - at):LengthSqr() > .0625 or not tr.HitNormal or tr.HitNormal:Dot(ray) >= 0 then return false end
    if not stamp(sample.code, sample.index, BO.Shapes[variant].units, tr.HitPos, tr.HitNormal, tr, nil, nil, false, true) then return false end
    shot.marks = (shot.marks or 0) + 1
    stats.world_marks = stats.world_marks + 1
    return true
end

-- Stock flesh decals have one tint per material, so their random choice can disagree with a
-- changing palette. Replace only an eligible model mark and only after the owned projection succeeds.
local function model_mark(ent, pos, direction, kind, code, sample)
    local stock = SURFACE_COLOUR[kind]
    if not stock or not RENDERMODE_TRANSALPHA or not ent.GetRenderMode or not ent.SetRenderMode
        or ent:GetRenderMode() ~= RENDERMODE_NORMAL then return end
    if bloodless(code) then
        stats.model_hidden = stats.model_hidden + 1
        return ent
    end
    if not sample or (not BO.ColourVaries(code) and BO.Family(code) == BO.Family(stock)) then return end
    for _, key in ipairs({ "r_drawmodeldecals", "r_decals", "mp_decals" }) do
        local cv = GetConVar(key)
        if cv and not cv:GetBool() then return end
    end
    local normal = direction * -1
    local tr = { Hit = true, Entity = ent, HitPos = pos, HitNormal = normal }
    if stamp(sample.code, sample.index, 11 + sample.scale * 3, pos, normal, tr, nil, nil, true) then
        stats.model_marks = stats.model_marks + 1
        return ent
    end
end
local function observe(name, data, native)
    local quality = active_amount()
    if quality <= 0 or bit.band(data:GetDamageType(), 536870914) == 0 then return end -- DMG_BULLET | DMG_BUCKSHOT
    local ent, pos, start = data:GetEntity(), data:GetOrigin(), data:GetStart()
    local direct = is_ragdoll(ent)
    local living = not direct and IsValid(ent) and not ent:IsWorld()
    if living then
        if not native or name ~= "Impact" or not ((ent.IsNPC and ent:IsNPC()) or (ent.IsPlayer and ent:IsPlayer())
            or (ent.IsNextBot and ent:IsNextBot())) then return end
    elseif (not direct and not next(ragdolls)) or not ragdoll_checks:Take(CurTime(), 0) then return end
    local direction = (pos - start):GetNormalized()
    if direction:LengthSqr() < .1 then return end
    local surface = util.GetSurfaceData(data:GetSurfaceProp())
    local kind = surface and surface.material
    if not direct and not living then
        -- Ignore living actors along the engine's ragdoll-only ray, including its shooter.
        local tr = util.TraceLine({ start = start, endpos = pos + direction * 4, mask = MASK_SHOT,
            hitclientonly = true, filter = function(e) return not e:IsPlayer() and not e:IsNPC() end })
        if not tr or not tr.Hit or tr.StartSolid or not is_ragdoll(tr.Entity) then return end
        ent, pos, kind = tr.Entity, tr.HitPos, tr.MatType
    end
    if other_provider() then return end
    local code = blood_of(ent) or SURFACE_COLOUR[kind]
    local sample, h
    if living or not SURFACE_COLOUR[kind] then
        h = contact(name, ent, code, pos, direction, start, false)
        -- Finish matching a reported hit on armour. A donor can never make this
        -- ineligible surface generate its own spray or replace the native decal.
        if not SURFACE_COLOUR[kind] then return end
        sample = h and h.sample
    elseif BO.Family(code) and not hidden(code) then
        local raw = data:GetScale() -- unit scale is a missing blood amount on this route
        local owner
        owner, sample, h = dispatch(name, code, pos, direction, raw > 1 and raw or 12, quality, ent, start)
        if owner ~= "duplicate" then stats.provider, stats.ragdoll_impacts = owner, (stats.ragdoll_impacts or 0) + 1 end
    end
    if native and name == "Impact" and (direct or living) then
        if h and h.names.BloodImpact and h.time == CurTime() and h.first_frame == frame_number() then
            h.world_frame = h.first_frame
            if sample and BO.Liquid and BO.Liquid.WatchWorld and (BO.ColourVaries(code) or code == 2 or code == 5 or code == 6) then
                local ok, why = pcall(BO.Liquid.WatchWorld, world_mark)
                if not ok then provider_error("world_errors", why) end
            end
        end
        return model_mark(ent, pos, direction, kind, code, sample)
    end
end

local function forward(name, data)
    local inspected, ent = pcall(observe, name, data, true)
    if not inspected or not IsValid(ent) then
        util.Effect(name, data, false)
        if not inspected then error(ent, 0) end
        return
    end
    -- CBaseEntity::DamageDecal returns no decal in this mode. The engine still handles the
    -- unchanged Impact's ragdoll impulses and surface sound, synchronously on this client.
    local id = generation(ent)
    ent:SetRenderMode(RENDERMODE_TRANSALPHA)
    local ok, why = pcall(util.Effect, name, data, false)
    if IsValid(ent) and generation(ent) == id and ent:GetRenderMode() == RENDERMODE_TRANSALPHA then
        ent:SetRenderMode(RENDERMODE_NORMAL)
    end
    if not ok then error(why, 0) end
end
for _, name in ipairs({ "Impact", "Impact_GMOD", "RagdollImpact" }) do
    local effect_name = name
    local previous = effects.Create and effects.Create(name)
    if previous and previous.NativeLoaderBloodAdapter then previous = previous.NativeLoaderBloodPrevious end
    effects.Register({
        NativeLoaderBloodAdapter = true, NativeLoaderBloodPrevious = previous,
        Init = function(self, data)
            if previous then
                for key, value in pairs(previous) do
                    if key ~= "Init" and key ~= "Think" and key ~= "Render" then self[key] = value end
                end
                if previous.Init and previous.Init(self, data) == true then return end
            else
                return forward(effect_name, data)
            end
            observe(effect_name, data, false)
        end,
        Think = function(self) return previous and previous.Think and previous.Think(self) or false end,
        Render = function(self) if previous and previous.Render then return previous.Render(self) end end,
    }, name)
end
BO.RagdollImpacts = true
