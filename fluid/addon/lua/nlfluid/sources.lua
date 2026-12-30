-- MIT. The places that matter comes from, as the renderer is told of them: one at a time, twenty times a second while something about it changes, once a
-- second to keep it alive (the renderer forgets a source that it has not heard of for two seconds). Whoever makes one fills in its fields and calls Tell.
local F = RTXFluid
local S = {list = {}, count = 0, engine = 0, told = 0, refused = 0}
F.Sources = S
S.FIRE, S.SMOKE, S.STEAM, S.DUST = 0, 1, 2, 3 -- RTXFLUID_*
S.SOOTY, S.NO_LIGHT, S.ON_BODY = 1, 2, 4       -- flags
S.MOST = 80        -- the renderer keeps 96 names; the rest is for puffs that nobody waits for (S.Puff)
S.OFTEN = 0.05     -- s
S.ALIVE = 1        -- s
S.AGAIN = 0.25     -- s until one that the renderer refused is told again: its switch may be on its way (renderer_options.lua takes a tenth of a second)

local serial = 0
local function name()
    serial = serial % 2147483000 + 1
    return serial
end

-- A new source of a kind (engine: the game draws it with its own code, S.Pictures): from, to (the ends of its middle line), radius and options (strength, flags, velocity, color, opacity, hide) are the maker's to
-- fill in. nil when there are too many.
function S.New(kind, engine)
    if S.count >= S.MOST then return end
    local s = {id = name(), kind = kind, engine = engine == true, from = Vector(), to = Vector(), radius = 8, options = {strength = 1, hide = 0},
        lastFrom = Vector(), lastTo = Vector(), lastRadius = 0, lastStrength = 0}
    S.count = S.count + 1
    if s.engine then S.engine = S.engine + 1 end
    s.slot = S.count
    S.list[S.count] = s
    return s
end

local function far(a, b, least) return math.abs(a - b) > least * math.max(math.abs(a), math.abs(b)) end
local function changed(s)
    local still = math.max(0.25, s.radius * s.radius * 0.0025)
    return s.from:DistToSqr(s.lastFrom) > still or s.to:DistToSqr(s.lastTo) > still or far(s.radius, s.lastRadius, 0.04) or far(s.options.strength, s.lastStrength, 0.04)
end
-- The game's pictures that sources and blasts take the place of (sprites.lua). Those that its own code draws, for explosions, trails and chimneys, are the dust
-- of a bullet in a wall as well: they are on the list only while such a thing is simulated, so that one sees that dust beside a fire.
S.BLAST = 5        -- s for which the pictures of an explosion are left out
function S.Pictures(now)
    local list = (S.engine > 0 or now - F.Blasts.last < S.BLAST) and "all" or "systems"
    if S.pictured ~= list and F.native.SetSprites(F.Sprites[list]) == true then S.pictured = list end
end
-- now: RealTime(), which goes on while the game is paused; the renderer's picture does, too.
function S.Tell(s, now)
    if s.at then
        local since = now - s.at
        if since < S.OFTEN * 0.9 or since < S.ALIVE and not changed(s) then return end
    end
    s.at = now
    s.lastFrom:Set(s.from) s.lastTo:Set(s.to)
    s.lastRadius, s.lastStrength = s.radius, s.options.strength
    S.told = S.told + 1
    S.Pictures(now)
    local taken = F.native.SetSource(s.id, s.kind, s.from, s.to, s.radius, s.options)
    if not taken then
        S.refused = S.refused + 1
        s.at = now - S.ALIVE + S.AGAIN
    end
    return taken
end
-- What it made drifts on.
function S.End(s)
    if not s.slot then return end
    if s.at then F.native.EndSource(s.id) end
    local last = S.list[S.count]
    S.list[s.slot], last.slot = last, s.slot
    S.list[S.count], s.slot = nil, nil
    S.count = S.count - 1
    if s.engine then S.engine = S.engine - 1 end
end
-- A short one that nobody has to end: a puff.
function S.Puff(kind, at, radius, options)
    F.native.SetSource(name(), kind, at, at, radius, options)
end
-- The renderer has forgotten all of them, or is about to.
function S.Forget()
    for i = S.count, 1, -1 do S.list[i].slot, S.list[i] = nil, nil end
    S.count, S.engine, S.pictured = 0, 0, nil
end
