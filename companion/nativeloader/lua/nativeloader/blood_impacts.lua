-- R20-C: bounded client BloodImpact override. Ordinary Lua particles and engine decals, RTX or D3D9.
local BO = BloodOverhaul
local Budget = include("nativeloader/blood_budget.lua")
local enabled = CreateClientConVar("nativeloader_blood_impacts", "1", true, false)
local amount = CreateClientConVar("nativeloader_blood_amount", "1", true, false, "Blood impact amount", 0, 2)
local particles, stains, events = Budget.New(640, 512), Budget.New(48, 384), Budget.New(80, 80)
local active, materials = {}, {}
local stats = { impacts = 0, stock = 0, culled = 0, particles = 0, stains = 0, denied = 0, landings = 0, trace_misses = 0 }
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

local function tint(entry)
    local col = BO.ConVars.droplets:GetBool() and BO.Colour(entry.code, entry.index) or BO.StockColour(entry.code)
    -- Again with each impact, but not with each of its drops: materials that the game reloads during a map come back white.
    local now = CurTime()
    if entry.at == now and entry.r == col.r and entry.g == col.g and entry.b == col.b then return end
    entry.at, entry.r, entry.g, entry.b = now, col.r, col.g, col.b
    entry.mat:SetVector("$color", Vector(col.r / 255, col.g / 255, col.b / 255))
end
local function material(code, index, mist)
    local family = BO.Family(code)
    -- One material for each colour: only a scheme that colours every pattern in its own way needs one for each pattern.
    -- The first impact of a map made some fifty of them, and the drops of each are a draw of their own.
    if not BO.ColourVaries(code) then index = 1 end
    local key = family .. "_" .. index .. (mist and "_mist" or "_drop")
    if not materials[key] then
        local mat = CreateMaterial("nlfluid_" .. key, "UnlitGeneric", {
            ["$basetexture"] = "particle/nlfluid/" .. (mist and "mist" or "drop"),
            ["$translucent"] = "1", ["$vertexcolor"] = "1", ["$vertexalpha"] = "1",
        })
        materials[key] = { mat = mat, code = code, index = index }
    end
    local entry = materials[key]
    tint(entry)
    return entry.mat
end
BO.ParticleMaterial = material
hook.Add("NativeLoaderBloodColoursChanged", "nativeloader_blood", function()
    for _, entry in pairs(materials) do tint(entry) end
end)
local function clear_particles()
    local now = CurTime()
    for _, entry in ipairs(active) do
        if entry.expires > now then pcall(entry.particle.SetDieTime, entry.particle, 0) end
    end
    active = {}
    if BO.Liquid then BO.Liquid.Clear() end -- what flies as a liquid too (the part fluid, nlfluid/blood.lua)
end
for _, name in ipairs({ "nativeloader_blood_impacts", "bloodoverhaul_enable", "nativeloader_blood_amount" }) do
    cvars.AddChangeCallback(name, function()
        if not enabled:GetBool() or not BO.ConVars.enable:GetBool() or amount:GetFloat() <= 0 then clear_particles() end
    end, "nativeloader_blood_impacts")
end
local cleanups = 0
local function reset()
    clear_particles()
    cleanups = cleanups + 1 -- a stain that waits for its pattern is dropped
    particles:Reset() stains:Reset() events:Reset()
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
    if BO.Liquid then print("[nlblood] " .. BO.Liquid.Status()) end
end)

-- found: what the caller's own trace found there. along, longer: a drop that came in flat drew its stain out in that direction on the surface, so many times
-- longer than wide. Answers false when there is nothing to stain.
local function stamp(code, index, size, position, normal, found, along, longer)
    if not enabled:GetBool() or not BO.ConVars.enable:GetBool() or amount:GetFloat() <= 0 then return end
    stains:Prune(CurTime())
    if #stains.recent >= stains.rate or stains.total >= stains.maximum then return end
    local tr = found or util.TraceLine({ start = position + normal * 2, endpos = position - normal * 3, mask = MASK_SOLID })
    if not tr.Hit or tr.HitSky or tr.StartSolid or (not tr.HitWorld and not IsValid(tr.Entity)) then
        stats.trace_misses = stats.trace_misses + 1
        return false
    end
    -- (Places of its own: a caller may use its trace again before a stain that waits is made.)
    local world, entity, at, facing, made = tr.HitWorld, tr.Entity, tr.HitPos * 1, tr.HitNormal * 1, cleanups
    -- On the map util.DecalEx takes its direction for the way that a decal's width goes; the surface's own normal, as given without one, leaves that to the
    -- engine. On models, the map's static ones too, it is where the surface faces: they cannot be turned, so a long stain is only larger there.
    local wide, high, way = longer or 1, 1, facing
    if along and world and tr.HitTexture ~= "**studio**" then way = along else wide, high = math.sqrt(wide), math.sqrt(wide) end
    local function place(taken)
        if made ~= cleanups then return end
        local mat = BO.Pattern(code, index)
        if not mat or not taken and not stains:Take(CurTime(), math.huge) then return end
        local scale = size * finite(BO.ConVars.size:GetFloat(), 1, 0.25, 3) / BO.Shapes[index].units
        util.DecalEx(mat, world and game.GetWorld() or entity, at, way, color_white, scale * wide, scale * high)
        stats.stains = stats.stains + 1
    end
    -- A drop that lands before its pattern is loaded leaves its stain some frames later, if it lies on the world: on
    -- something that moves it could miss it.
    if not world or BO.Ready(code, index) then return place(false) end
    if stains:Take(CurTime(), math.huge) then BO.Prepare(code, index, function() place(true) end) end
end
BO.Stamp = stamp

-- With RTX blood is a liquid where the part fluid is there and can (nlfluid/blood.lua): threads that stretch and tear, splashes, runs. It takes the place of the
-- drops below, for as many of the same budget; the brief mist stays, and wherever it answers false all is as it was.
local struck -- the ragdoll that an impact below was found on: solid, unlike those that are alive, and in its own blood's way
local function liquid(origin, direction, distance, scale, count, code)
    local fluid = BO.Liquid
    if not fluid or not fluid.Ready(origin, distance) then return false end
    local now, wanted = CurTime(), count - math.floor(count / 5)
    local room = particles:Room(now, wanted)
    if room < 2 or not fluid.Hit(origin, direction, scale, room, code, struck) then return false end
    particles:TakeMany(now, 1.2, room)
    stats.denied, stats.liquid = stats.denied + wanted - room, (stats.liquid or 0) + 1
    return true
end

local EFFECT = {}
function EFFECT:Init(data)
    local code = data:GetColor()
    if not enabled:GetBool() or not BO.ConVars.enable:GetBool() or amount:GetFloat() <= 0 or not BO.Family(code) then
        stats.stock = stats.stock + 1
        util.Effect("BloodImpact", data, false)
        return
    end
    local origin = data:GetOrigin()
    stats.last_colour, stats.last_scale = code, data:GetScale()
    local distance = EyePos():Distance(origin)
    local count, scale = BO.ImpactPlan(data:GetScale(), distance, amount:GetFloat())
    stats.impacts = stats.impacts + 1
    if count == 0 or not events:Take(CurTime(), 0) then stats.culled = stats.culled + 1 return end
    -- Under water blood does not fly. Whoever knows the water there draws it and answers true (RTX Water: a soft cloud).
    local colour = BO.ConVars.droplets:GetBool() and BO.Colour(code, 1) or BO.StockColour(code)
    if hook.Run("NativeLoaderBloodImpact", origin, data:GetNormal(), scale, colour) == true then return end
    local direction = data:GetNormal():GetNormalized()
    -- A zero direction gives no shooter information. Use a neutral upward spray, never EyePos.
    if direction:LengthSqr() < 0.1 then direction = Vector(0, 0, 1) end
    local flows = liquid(origin, direction, distance, scale, count, code)
    local emitter = ParticleEmitter(origin)
    if not emitter then
        if flows then return end
        stats.stock = stats.stock + 1
        util.Effect("BloodImpact", data, false)
        return
    end
    local now, gain = CurTime(), scale
    for i = #active, 1, -1 do if active[i].expires <= now then table.remove(active, i) end end
    for i = flows and 5 or 1, count, flows and 5 or 1 do -- of a liquid the mist alone, which is every fifth
        local mist = i % 5 == 0
        local forward = not mist and i % 3 ~= 0
        local lifetime = mist and math.Rand(0.10, 0.22) or math.Rand(0.75, 1.8)
        if not particles:Take(now, lifetime) then stats.denied = stats.denied + 1 break end
        local index = BO.ConVars.variety:GetBool() and math.random(#BO.Shapes) or 1
        if not mist then BO.Prepare(code, index) end
        local particle = emitter:Add(material(code, index, mist), origin + direction * (forward and 1.5 or -1.5))
        if particle then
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
                local landed = false
                particle:SetCollideCallback(function(p, pos, normal)
                    if landed then return end
                    landed = true
                    stats.landings = stats.landings + 1
                    p:SetDieTime(0)
                    stamp(code, index, math.Clamp(size * math.Rand(3, 6), 0.5, 5), pos, normal)
                end)
            end
            active[#active + 1] = { particle = particle, expires = now + lifetime }
            stats.particles = stats.particles + 1
        end
    end
    emitter:Finish()
end
function EFFECT:Think() return false end
function EFFECT:Render() end
effects.Register(EFFECT, "BloodImpact")

-- Server ragdolls send Impact rather than BloodImpact. Client ragdolls can instead be intersected
-- by a world Impact/RagdollImpact ray. Observe those existing dispatches, keeping native physics,
-- sounds, decals and any previously registered Lua effect. There is no new server hook or message.
local ragdoll_colours, ragdolls = setmetatable({}, {__mode = "k"}), setmetatable({}, {__mode = "k"})
local ragdoll_checks, recent_hits = Budget.New(160, 160), {}
local function is_ragdoll(ent)
    return IsValid(ent) and ((ent.IsRagdoll and ent:IsRagdoll()) or ent:GetClass() == "prop_ragdoll")
end
local function remember(ent)
    if is_ragdoll(ent) then ragdolls[ent] = true end
end
hook.Add("OnEntityCreated", "nativeloader_blood_ragdolls", function(ent) timer.Simple(0, function() remember(ent) end) end)
hook.Add("InitPostEntity", "nativeloader_blood_ragdolls", function() for _, ent in ipairs(ents.GetAll()) do remember(ent) end end)
hook.Add("CreateClientsideRagdoll", "nativeloader_blood_ragdolls", function(source, ragdoll)
    remember(ragdoll)
    if IsValid(source) and source.GetBloodColor then ragdoll_colours[ragdoll] = source:GetBloodColor() end
end)
local SURFACE_COLOUR = { [70] = 0, [66] = 0, [72] = 1, [65] = 4 } -- MAT_FLESH/BLOODYFLESH/ALIENFLESH/ANTLION
local function ragdoll_impact(name, data)
    if not enabled:GetBool() or not BO.ConVars.enable:GetBool() or amount:GetFloat() <= 0 then return end
    if bit.band(data:GetDamageType(), 536870914) == 0 then return end -- DMG_BULLET | DMG_BUCKSHOT
    local ent, pos, start = data:GetEntity(), data:GetOrigin(), data:GetStart()
    local direct = is_ragdoll(ent)
    if not direct and IsValid(ent) and not ent:IsWorld() then return end -- living NPC/player has BloodImpact already
    if not direct and not next(ragdolls) then return end
    if not ragdoll_checks:Take(CurTime(), 0) then return end
    local direction = (pos - start):GetNormalized()
    if direction:LengthSqr() < 0.1 then return end
    local surface = util.GetSurfaceData(data:GetSurfaceProp())
    local kind = surface and surface.material
    if not direct then
        -- Ignore living actors along the engine's ragdoll-only ray, including its shooter.
        local tr = util.TraceLine({ start = start, endpos = pos + direction * 4, mask = MASK_SHOT,
            hitclientonly = true, filter = function(e) return not e:IsPlayer() and not e:IsNPC() end })
        if not tr.Hit or not is_ragdoll(tr.Entity) then return end
        ent, pos, kind = tr.Entity, tr.HitPos, tr.MatType
    end
    local code = ragdoll_colours[ent]
    if code == nil and ent.GetBloodColor then code = ent:GetBloodColor() end
    if code == nil then code = SURFACE_COLOUR[kind] end
    if not BO.Family(code) then return end -- metal, mechanical and explicitly bloodless bodies stay dry
    local now = CurTime()
    for i = #recent_hits, 1, -1 do
        local old = recent_hits[i]
        if old.time < now - 0.05 then table.remove(recent_hits, i)
        elseif old.entity == ent and old.name ~= name and (old.pos - pos):LengthSqr() < 4 then return end
    end
    if #recent_hits >= 64 then table.remove(recent_hits, 1) end
    recent_hits[#recent_hits + 1] = { entity = ent, pos = pos, time = now, name = name }
    local fluid = EffectData()
    fluid:SetOrigin(pos) fluid:SetNormal(direction) fluid:SetColor(code)
    -- Impact has no blood amount: retain a useful explicit scale, otherwise use a modest default.
    fluid:SetScale(data:GetScale() > 1 and data:GetScale() or 12)
    stats.ragdoll_impacts = (stats.ragdoll_impacts or 0) + 1
    struck = ent
    EFFECT.Init({}, fluid)
    struck = nil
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
                if previous.Init then previous.Init(self, data) end
            else
                util.Effect(effect_name, data, false)
            end
            ragdoll_impact(effect_name, data)
        end,
        Think = function(self) return previous and previous.Think and previous.Think(self) or false end,
        Render = function(self) if previous and previous.Render then return previous.Render(self) end end,
    }, name)
end
BO.RagdollImpacts = true
