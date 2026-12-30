-- MIT. What each of the game's entities gives off: fires, chimneys, steam pipes, trails, smoke grenades, burning things. The game draws all of these itself, in
-- its client; no Lua is asked and hardly any of it can be read there. So the client's class says what a thing is, and the variables that the server sends for
-- it (RTXFluidNative.EntityVars) say how much of it there is. Which ones there are and what they mean: README.md, "Entities".
--
-- A kind is {wants, engine, look, follow}: the switch it hangs on; whether the game draws it with its own code and not as a particle system (sources.lua, S.Pictures); look(w, vars) once a second, which makes, sizes and ends the sources of a watched thing w; and
-- follow(w), twenty times a second, which says where they are. Without a follow they stand still.
local F = RTXFluid
local S, C = F.Sources, F.Capsules
local K = {}
F.Kinds = K

local Clamp, max, min = math.Clamp, math.max, math.min
local UP = Vector(0, 0, 1)

---------------------------------------------------------------- what a look works with

-- The i-th source of a watched thing, made when it is not there yet; nil when it may have no more (w.room, watch.lua).
local function source(w, i, kind)
    local s = w.sources[i]
    if s and s.kind ~= kind then S.End(s) s, w.sources[i] = nil, nil end
    if not s and i <= w.room then
        s = S.New(kind, w.kind.engine)
        w.sources[i] = s
    end
    return s
end
-- It has this many now.
local function keep(w, count)
    for i = #w.sources, count + 1, -1 do S.End(w.sources[i]) w.sources[i] = nil end
end
K.Keep = keep
local function put(s, at, to) s.from:Set(at) s.to:Set(to or at) end

-- A colour of the game, 0 to 1 and as the eye sees it, as what the renderer multiplies its own smoke by: grey of a middling brightness leaves it as made.
local function tint(r, g, b)
    local function linear(c) return Clamp(max(c, 0) ^ 2.2 / 0.4, 0.04, 1.8) end
    return Vector(linear(r), linear(g), linear(b))
end
local function tintOf(ent)
    local c = ent:GetColor()
    return tint(c.r / 255, c.g / 255, c.b / 255), max(c.a / 255, 0.02) -- (0 would be taken as nothing said)
end
local function gone(vars) return vars.m_StopEmitTime and vars.m_StopEmitTime > 0 and CurTime() >= vars.m_StopEmitTime end

---------------------------------------------------------------- fires

-- env_fire. Its size is the height of its flames in units (64 as the mapper finds it), and for the game it is half as wide; its four effects are for up to 36,
-- 72, 108 and more.
local ACTIVE = 1
K.fire = {wants = "fire", class = "CFireSmoke", look = function(w, vars)
    local flags = vars and vars.m_nFlags or ACTIVE
    local size = not vars and 64 or (vars.m_flScale or 0) > 1 and vars.m_flScale or vars.m_flStartScale or 64
    if bit.band(flags, ACTIVE) == 0 or size <= 1 then return keep(w, 0) end
    local s = source(w, 1, S.FIRE)
    if not s then return end
    s.radius = Clamp(size * 0.28, 5, 72)
    w.stands = Clamp(size * 0.3, 0, 90) -- (what burns stands upright, or the flames would not get as high as the map says)
    s.options.strength = 1
    s.options.hide = Clamp(size * 5, 160, 640)
    keep(w, 1)
end, follow = function(w)
    local s = w.sources[1]
    if s then local at = w.ent:GetPos() + UP * 2 put(s, at, at + UP * (w.stands or 0)) end
end}

-- What burns: a character along its limbs, a thing along its box. The flame itself is an entity that hangs on it.
K.burning = {wants = "fire", class = "CEntityFlame", look = function(w, vars)
    local body = w.ent:GetParent()
    if not IsValid(body) and vars and (vars.m_hEntAttached or -1) > 0 then body = Entity(vars.m_hEntAttached) end
    if not IsValid(body) or body:IsDormant() then w.body = nil return keep(w, 0) end
    if w.body ~= body or w.model ~= body:GetModel() then
        keep(w, 0)
        w.body, w.model, w.parts = body, body:GetModel(), C.Of(body)
    end
    -- (one's own body is not to be seen, and flames before the eyes would be all there is)
    local mine = body == LocalPlayer() and not body:ShouldDrawLocalPlayer()
    local count = mine and 0 or min(#w.parts, w.room)
    for i = 1, count do
        local s, part = source(w, i, S.FIRE), w.parts[i]
        if not s then count = i - 1 break end
        s.radius = Clamp(part.radius * 1.1, 4, 64)
        s.options.strength, s.options.flags = 1, S.ON_BODY
        s.options.hide = 150 + s.radius * 3
    end
    keep(w, count)
end, follow = function(w)
    -- (whoever dies in flames hands them on to his ragdoll, between two looks)
    local on = w.ent:GetParent()
    if not IsValid(w.body) or IsValid(on) and on ~= w.body then K.burning.look(w) end
    for i, s in ipairs(w.sources) do C.Place(w.body, w.parts[i], s.from, s.to) end
end}

-- What flies draws a line: from where it was told last to where it is.
local function trail(w)
    local s = w.sources[1]
    if not s then return end
    local parent, at = w.ent:GetParent(), nil
    if IsValid(parent) and (w.attachment or 0) > 0 then
        local place = parent:GetAttachment(w.attachment)
        at = place and place.Pos
    end
    at = at or w.ent:GetPos()
    if not s.at or at:DistToSqr(s.lastTo) > 400 * 400 then s.from:Set(at) else s.from:Set(s.lastTo) end
    s.to:Set(at)
end
-- Gibs that burn while they fly.
K.firetrail = {wants = "fire", engine = true, class = "CFireTrail", look = function(w, vars)
    w.attachment = vars and vars.m_nAttachment
    local s = source(w, 1, S.FIRE)
    if not s then return end
    s.radius = 9
    s.options.strength, s.options.flags, s.options.hide = 1, S.SOOTY, 140
    keep(w, 1)
end, follow = trail}

---------------------------------------------------------------- smoke

-- env_smoketrail, and the smoke behind damaged machines and flying gibs.
local function smoketrail(w, vars)
    if not vars or vars.m_bEmit == 0 or gone(vars) then return keep(w, 0) end
    local s = source(w, 1, S.SMOKE)
    if not s then return end
    local first, last, size = vars.m_StartColor, vars.m_EndColor, vars.m_EndSize or 32
    w.attachment = vars.m_nAttachment
    s.radius = Clamp((vars.m_StartSize or 16) * 0.5 + (vars.m_SpawnRadius or 0), 3, 64)
    s.options.strength = Clamp((vars.m_SpawnRate or 20) * size / 800, 0.25, 2.5)
    s.options.opacity = Clamp((vars.m_Opacity or 0.5) * 1.6, 0.2, 2)
    if first and last then s.options.color = tint((first.x + last.x) * 0.5, (first.y + last.y) * 0.5, (first.z + last.z) * 0.5) end
    s.options.hide = Clamp(size * 2 + (vars.m_MaxSpeed or 0) * (vars.m_ParticleLifetime or 1), 60, 480)
    keep(w, 1)
end
K.smoketrail = {wants = "smoke", engine = true, class = "SmokeTrail", look = smoketrail, follow = trail}
K.rockettrail = {wants = "smoke", engine = true, class = "RocketTrail", look = smoketrail, follow = trail}
K.dusttrail = {wants = "smoke", engine = true, class = "DustTrail", look = function(w, vars)
    if not vars or vars.m_bEmit == 0 or gone(vars) then return keep(w, 0) end
    local s = source(w, 1, S.DUST)
    if not s then return end
    s.radius = Clamp((vars.m_StartSize or 16) * 0.5 + (vars.m_SpawnRadius or 0), 3, 64)
    s.options.strength = Clamp((vars.m_SpawnRate or 20) * (vars.m_EndSize or 32) / 800, 0.25, 2.5)
    s.options.opacity = Clamp((vars.m_Opacity or 0.5) * 1.6, 0.2, 2)
    if vars.m_Color then s.options.color = tint(vars.m_Color.x, vars.m_Color.y, vars.m_Color.z) end
    s.options.hide = Clamp((vars.m_EndSize or 32) * 2, 60, 480)
    keep(w, 1)
end, follow = trail}

-- env_smokestack: so many sprites a second, so large, at that speed for so long a way up.
K.chimney = {wants = "smoke", engine = true, class = "CSmokeStack", look = function(w, vars)
    if not vars or vars.m_bEmit == 0 then return keep(w, 0) end
    local s = source(w, 1, S.SMOKE)
    if not s then return end
    local size, way = vars.m_EndSize or 30, vars.m_JetLength or 180
    s.radius = Clamp((vars.m_flBaseSpread or 0) + (vars.m_StartSize or 20) * 0.5, 4, 96)
    s.options.strength = Clamp((vars.m_Rate or 20) * size / 600, 0.3, 3)
    s.options.velocity = w.ent:GetUp() * Clamp(vars.m_Speed or 30, 0, 600)
    s.options.color, s.options.opacity = tintOf(w.ent)
    s.options.hide = Clamp(way + size + 40, 80, 2000)
    keep(w, 1)
end, follow = function(w)
    local s = w.sources[1]
    if s then put(s, w.ent:GetPos()) end
end}

-- env_steam: a jet along its forward direction. Its second sort is hot air, which one only sees by how it bends the light.
K.steam = {wants = "smoke", engine = true, class = "CSteamJet", look = function(w, vars)
    if not vars or vars.m_bEmit == 0 or vars.m_nType == 1 then return keep(w, 0) end
    local s = source(w, 1, S.STEAM)
    if not s then return end
    local size, way = vars.m_EndSize or 25, vars.m_JetLength or 80
    s.radius = Clamp((vars.m_StartSize or 10) * 0.6, 2, 48)
    s.options.strength = Clamp((vars.m_Rate or 26) / 26, 0.3, 3) * Clamp(math.sqrt(way / 80), 0.5, 3)
    s.options.velocity = w.ent:GetForward() * Clamp(vars.m_Speed or 120, 20, 2000)
    s.options.color, s.options.opacity = tintOf(w.ent)
    s.options.hide = Clamp(way + size + 24, 48, 2000)
    keep(w, 1)
end, follow = function(w)
    local s = w.sources[1]
    if s then put(s, w.ent:GetPos()) end
end}

-- A smoke grenade: it fills its place within two seconds, and pours on until it begins to fade.
K.grenade = {wants = "smoke", engine = true, class = "ParticleSmokeGrenade", look = function(w, vars)
    if not vars then return keep(w, 0) end
    local age = CurTime() - (vars.m_flSpawnTime or 0)
    local fades = vars.m_FadeStartTime or 17
    if age < 0 or age >= fades then return keep(w, 0) end
    local s = source(w, 1, S.SMOKE)
    if not s then return end
    s.radius = 60
    s.options.strength, s.options.opacity, s.options.hide = age < 2 and 4 or 1.5, 1.4, 420
    keep(w, 1)
end, follow = function(w)
    local s = w.sources[1]
    if s then put(s, w.ent:GetPos() + UP * 40) end
end}

-- func_smokevolume: a box full of smoke, as thick as its density says.
K.volume = {wants = "smoke", engine = true, class = "CFuncSmokeVolume", look = function(w, vars)
    local density = vars and vars.m_Density or 0
    local mins, maxs = w.ent:OBBMins(), w.ent:OBBMaxs()
    local size = maxs - mins
    if density <= 0.02 or size.x <= 0 or size.y <= 0 or size.z <= 0 then return keep(w, 0) end
    local s = source(w, 1, S.SMOKE)
    if not s then return end
    local a, b = vars.m_Color1, vars.m_Color2
    w.part = C.Of(w.ent)[1]
    s.radius = Clamp(w.part.radius * 0.8, 8, 256)
    s.options.strength, s.options.opacity = 0.4, Clamp(density, 0.05, 1)
    if a and b then s.options.color = tint((a.x + b.x) * 0.5, (a.y + b.y) * 0.5, (a.z + b.z) * 0.5) end
    s.options.hide = Clamp(size:Length() * 0.5 + 32, 64, 4000)
    keep(w, 1)
end, follow = function(w)
    local s = w.sources[1]
    if s then C.Place(w.ent, w.part, s.from, s.to) end
end}

---------------------------------------------------------------- particle systems by name

-- The base game's own, from its particle files. (tools/fluid_sprites.py --systems prints them.) How large, how strong, dark smoke; what blows up once.
local NAMES = {
    {"^env_fire_tiny", S.FIRE, 8}, {"^env_fire_small", S.FIRE, 20}, {"^env_fire_medium", S.FIRE, 32}, {"^env_fire_large", S.FIRE, 46},
    {"^fire_verysmall", S.FIRE, 5}, {"^fire_small", S.FIRE, 13}, {"^fire_medium", S.FIRE, 28}, {"^fire_large", S.FIRE, 48}, {"^fire_jet", S.FIRE, 9, along = 260},
    {"^burning_character", S.FIRE, 14}, {"^burning_gib", S.FIRE, 7, dark = true}, {"^burning_wood", S.FIRE, 16},
    {"^burning_engine", S.FIRE, 20, dark = true}, {"^burning_vehicle", S.FIRE, 40, dark = true},
    {"^smoke_exhaust", S.SMOKE, 6, 0.6}, {"^smoke_gib", S.SMOKE, 5, 0.6}, {"^smoke_small", S.SMOKE, 14}, {"^smoke_medium", S.SMOKE, 30, 1.3},
    {"^smoke_large", S.SMOKE, 60, 1.8}, {"^smoke_burning_engine", S.SMOKE, 16, 1.5, dark = true}, {"^rocket_smoke", S.SMOKE, 7},
    {"^steam_", S.STEAM, 24, 1.5, along = 160},
    {"^explosion_huge$", blast = 420}, {"^explosion_silo$", blast = 640},
}
local byName = {}
function K.Named(effect)
    local found = byName[effect]
    if found == nil then
        found = false
        for _, n in ipairs(NAMES) do if effect:lower():find(n[1]) then found = n break end end
        byName[effect] = found
    end
    return found
end
-- info_particle_system. Without a name that is known, nothing: the game's own effect is there.
K.system = {wants = nil, class = "CParticleSystem", look = function(w, vars)
    local named = vars and vars.effect and vars.effect ~= "" and K.Named(vars.effect)
    -- Maps are full of others: drips, sparks, an add-on's own. Once it is known what one is, nobody has to look again.
    if named == false then w.foreign = true return keep(w, 0) end
    local active = named and vars.m_bActive ~= 0
    if named and named.blast then
        if active and not w.active and w.seen then F.Blasts.Add({kind = "explosion", position = w.ent:GetPos(), radius = named.blast / 0.52, scale = 1}) end
        w.active, w.seen = active, true
        return keep(w, 0)
    end
    if not active or not F.Wants(named[2] == S.FIRE and "fire" or "smoke") then return keep(w, 0) end
    local s = source(w, 1, named[2])
    if not s then return end
    s.radius = named[3]
    s.options.strength = named[4] or 1
    s.options.flags = named.dark and named[2] == S.FIRE and S.SOOTY or 0
    if named.dark and named[2] == S.SMOKE then s.options.color = tint(0.2, 0.2, 0.2) end
    if named.along then s.options.velocity = w.ent:GetForward() * named.along end
    s.options.hide = Clamp(named[3] * 14, 80, 900)
    keep(w, 1)
end, follow = function(w)
    local s = w.sources[1]
    if s then put(s, w.ent:GetPos()) end
end}

---------------------------------------------------------------- which entity is what

-- The client names a class of the game's own by its C++ type.
local CLASSES = {C_FireSmoke = "fire", C_EntityFlame = "burning", C_FireTrail = "firetrail", C_SmokeTrail = "smoketrail", C_RocketTrail = "rockettrail", C_DustTrail = "dusttrail",
    C_SmokeStack = "chimney", C_SteamJet = "steam", C_ParticleSmokeGrenade = "grenade", C_FuncSmokeVolume = "volume", C_ParticleSystem = "system"}
local SERVER = {_firesmoke = "fire", entityflame = "burning", env_fire_trail = "firetrail", env_smoketrail = "smoketrail", env_rockettrail = "rockettrail", env_dusttrail = "dusttrail",
    env_smokestack = "chimney", env_steam = "steam", env_particlesmokegrenade = "grenade", func_smokevolume = "volume", info_particle_system = "system"}
local kindOf = {}
for class, kind in pairs(CLASSES) do kindOf["class " .. class] = K[kind] end
for class, kind in pairs(SERVER) do kindOf[class] = K[kind] end
function K.Of(ent) return kindOf[ent:GetClass()] end
