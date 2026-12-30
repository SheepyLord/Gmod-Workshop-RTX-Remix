-- MIT. What blows up. Grenades, barrels, rockets and env_explosion reach the client as an entity of the engine's own that no Lua sees: the module notes it and
-- calls Arrived, from within the engine's handling of it, as Lua's own effects are called. Add-ons mostly use the effects "Explosion" and "HelicopterMegaBomb":
-- those are wrapped, and whatever was there before runs as it did. The game's explosion is always there; the renderer leaves its sprites out.
local F = RTXFluid
local S = F.Sources
local B = {seen = 0, told = 0, twice = 0, last = -math.huge, places = {}}
F.Blasts = B

-- RTXFLUID_BLAST_*
local NO_FIRE, NO_SMOKE, NO_DUST, NO_EMBERS, WAVE_ONLY = 1, 2, 4, 8, 16
-- TE_EXPLFLAG_*, as the game sends them
local GAME_NO_PARTICLES, GAME_NO_FIREBALL, GAME_NO_SMOKE = 8, 64, 128
B.TWICE_SECONDS, B.TWICE_UNITS = 0.05, 32
B.FAR = 12000      -- units from the eye: farther ones are the game's alone
B.REMEMBER = 14    -- s for which people are looked for near one (bodies.lua)
B.SHARE = 0.52     -- a hand grenade hurts as far as 250 units and its fire reaches 130

local Clamp = math.Clamp
local DOWN, UP = Vector(0, 0, -1), Vector(0, 0, 1)
local SIDES = {Vector(1, 0, 0), Vector(-1, 0, 0), Vector(0, 1, 0), Vector(0, -1, 0), UP}
-- No dust comes from these: bare metal, grates, glass, water. (MAT_*)
local DUSTLESS = {[MAT_METAL or 77] = true, [MAT_GRATE or 71] = true, [MAT_VENT or 86] = true, [MAT_GLASS or 89] = true, [MAT_COMPUTER or 80] = true, [MAT_SLOSH or 83] = true}

local ray = {mask = MASK_SOLID_BRUSHONLY and MASK_WATER and bit.bor(MASK_SOLID_BRUSHONLY, MASK_WATER) or nil}
local function look(at, way, reach)
    ray.start, ray.endpos = at - way * 4, at + way * reach
    local tr = util.TraceLine(ray)
    if tr.Hit and not tr.HitSky and not tr.StartSolid then return tr end
end
-- The colour of what lies there, from the small picture that the game keeps of each surface. Dust is paler than the ground it comes from.
local function dust(tr)
    local ok, c = pcall(render.GetSurfaceColor, tr.HitPos + tr.HitNormal * 4, tr.HitPos - tr.HitNormal * 4)
    if not ok or not isvector(c) then return end
    local r, g, b = c.x, c.y, c.z
    local most = math.max(r, g, b)
    if not (most > 0.02 and most <= 1.5) then return end
    local function pale(own, earth) return Clamp(own, 0, 1) ^ 2.2 * 0.6 + earth * 0.4 end
    return Vector(pale(r, 0.38), pale(g, 0.33), pale(b, 0.27))
end

-- An explosion: position, and as far as somebody knows them radius (as far as it hurts), magnitude, scale (0: no fireball), flags (the game's), normal; reach
-- (as far as the fire goes) instead of radius, and wave (it only pushes).
function B.Add(e)
    if not F.running or not F.Wants("explosions") then return false end
    local at, now = e.position, RealTime()
    if at:DistToSqr(EyePos()) > B.FAR * B.FAR then return false end
    B.seen = B.seen + 1
    -- The same one by two ways: an entity of the engine's and an effect of an add-on's.
    for i = #B.places, 1, -1 do
        local p = B.places[i]
        if now - p.time > B.REMEMBER then table.remove(B.places, i)
        elseif now - p.time <= B.TWICE_SECONDS and (e.wave or not p.wave) and p.at:DistToSqr(at) <= B.TWICE_UNITS * B.TWICE_UNITS then
            B.twice = B.twice + 1
            return false
        end
    end
    local radius, magnitude = e.radius or 0, e.magnitude or 0
    local reach = Clamp(e.reach or radius > 1 and radius * B.SHARE or magnitude > 1 and magnitude * 2.5 * B.SHARE or 130, 24, 640)
    local options = {radius = reach, strength = 1, hide = reach * 3 + 60}
    local flags = 0
    if e.wave then
        flags = WAVE_ONLY
    elseif bit.band(util.PointContents(at), CONTENTS_WATER) ~= 0 then
        flags = WAVE_ONLY -- (water burns nothing and gives no dust; what the water does is RTX Water's and the game's)
    else
        local game = e.flags or 0
        if e.scale == 0 or bit.band(game, GAME_NO_FIREBALL) ~= 0 then flags = flags + NO_FIRE end
        if bit.band(game, GAME_NO_SMOKE) ~= 0 then flags = flags + NO_SMOKE end
        if bit.band(game, GAME_NO_PARTICLES) ~= 0 then flags = flags + NO_EMBERS end
        -- The ground below it, else a wall or a ceiling that it stands on.
        local tr = look(at, DOWN, math.max(24, reach * 0.5))
        for i = 1, tr and 0 or #SIDES do
            tr = look(at, SIDES[i], math.max(16, reach * 0.2))
            if tr then break end
        end
        if tr then
            options.normal = tr.HitNormal
            if DUSTLESS[tr.MatType] or bit.band(tr.Contents or 0, CONTENTS_WATER) ~= 0 then flags = flags + NO_DUST else options.dust = dust(tr) end
        else
            flags = flags + NO_DUST
        end
    end
    options.flags = flags
    B.places[#B.places + 1] = {at = Vector(at.x, at.y, at.z), time = now, reach = reach, wave = flags == WAVE_ONLY}
    if #B.places > 32 then table.remove(B.places, 1) end
    B.last = now
    S.Pictures(now)
    local taken = F.native.Explode(at, options)
    if taken then B.told = B.told + 1 end
    F.Watch.Wake()
    return taken
end

-- What else the engine sends the same way: a blow without fire (a strider's cannon), and puffs of smoke and dust.
local function puff(e)
    if not F.Wants("smoke") or e.position:DistToSqr(EyePos()) > 4000 * 4000 then return end
    local smoke = e.kind == "smoke"
    local radius = Clamp(smoke and e.scale * 1.5 or e.scale * 0.5, 3, 48)
    B.last = RealTime()
    S.Pictures(B.last)
    S.Puff(smoke and S.SMOKE or S.DUST, e.position, radius, {seconds = 0.15, strength = 1.5, hide = radius * 5,
        velocity = not smoke and e.normal * Clamp(e.magnitude, 0, 400) or nil})
    F.Watch.Wake()
end
function B.Arrived()
    local events = F.native.Events()
    for _, e in ipairs(events or {}) do
        if e.kind == "explosion" then B.Add(e)
        elseif e.kind == "concussion" then B.Add({position = e.position, radius = e.radius, magnitude = e.magnitude, wave = true})
        else puff(e) end
    end
end

---------------------------------------------------------------- effects

-- What a wrapped effect tells: how large (nil: by its own numbers), whether it only pushes.
B.EFFECTS = {Explosion = {}, HelicopterMegaBomb = {reach = 210}, WaterSurfaceExplosion = {wave = true}, cball_explode = {wave = true, reach = 90}}
function B.Effect(name, data)
    local how = B.EFFECTS[name]
    local engines = name == "Explosion" -- (whose numbers mean what the engine's entity's mean)
    B.Add({position = data:GetOrigin(), radius = data:GetRadius(), magnitude = data:GetMagnitude(), scale = engines and data:GetScale() or 1,
        flags = engines and data:GetFlags() or 0, reach = how.reach, wave = how.wave})
end
-- Once a map, and only where all of this runs: by then the add-ons' own effects have been loaded. One of the same name would take our place otherwise, and
-- stays the one that is seen.
function B.Wrap()
    if B.wrapped then return end
    B.wrapped = true
    for name in pairs(B.EFFECTS) do
        local before = effects.Create and effects.Create(name) or nil
        if before and before.RTXFluidWrapper then before = before.RTXFluidBefore end
        effects.Register({
            RTXFluidWrapper = true, RTXFluidBefore = before,
            Init = function(self, data)
                -- (first ours: the effect before may keep the data and change it)
                local ok, problem = pcall(RTXFluid.Blasts.Effect, name, data)
                if not ok and not B.complained then B.complained = true ErrorNoHalt("[nlfluid] " .. tostring(problem) .. "\n") end
                if before then
                    for key, value in pairs(before) do
                        if key ~= "Init" and key ~= "Think" and key ~= "Render" then self[key] = value end
                    end
                    if before.Init then before.Init(self, data) end
                else
                    util.Effect(name, data, false) -- (the engine's own)
                end
            end,
            Think = function(self) return before and before.Think and before.Think(self) or false end,
            Render = function(self) if before and before.Render then return before.Render(self) end end,
        }, name)
    end
end

-- The engine's explosions are noticed only while they are wanted.
function B.Start()
    if not F.Wants("explosions") and not F.Wants("smoke") then return B.Stop() end
    B.noticed, B.why = F.native.OnEvent(function()
        local ok, problem = pcall(B.Arrived)
        if not ok and not B.complained then B.complained = true ErrorNoHalt("[nlfluid] " .. tostring(problem) .. "\n") end
    end)
end
function B.Stop()
    F.native.OnEvent()
    B.noticed, B.why, B.places = false, nil, {}
end
