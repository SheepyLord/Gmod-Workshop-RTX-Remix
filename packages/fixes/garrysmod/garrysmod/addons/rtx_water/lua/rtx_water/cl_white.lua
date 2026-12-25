-- RTX Water, white water: what the eye takes for a splash. Water that is torn into many small surfaces
-- throws back all light and turns white; clear geometry in a path tracer never does by itself.
--
-- This file says where white water is thrown, how hard and how much of it: "clouds", each from one place
-- at one moment. The native core lets them fly (RTXWaterNative.Clouds, source/rtx_water/cards.h):
-- thousands of small cards, each on its own way under gravity and against the air, each showing a clump of
-- strings and fine drops that tears apart as it goes (rtx-remix/mods/rtx_water/textures/spray_*.dds, made
-- by tools/water_textures.py). They are cut out and solid, so the path tracer gives them full light, shadow
-- and reflections, whatever sky and lamps there are, and they stand in the water's mirror. What is larger than
-- a few millimetres is clear water, which the core throws by itself where a body meets the surface.
--
-- Under water the same cards show air: somebody whose head is under breathes out strings of bubbles (cl_under.lua), and
-- what falls in leaves a few single ones. (The milky cloud of air below a splash is the renderer's, with the foam.)
--
-- Without a core that can, cl_clouds.lua draws the same clouds from Lua, coarser.

local W = RTXWater
local A = W.White or {}
W.White = A

local sqrt, sin, cos, min, max, floor, abs, exp = math.sqrt, math.sin, math.cos, math.min, math.max, math.floor, math.abs, math.exp
local random = math.random
local TAU = 2 * math.pi

local FAR = 2600          -- units from the camera beyond which none is thrown
local MID = 1100          -- ... and half as many
local BODY = 24           -- clouds one body may throw at once
local AGAIN = 12          -- ... and how many more in each second after that
local BOW = 26            -- clouds a second thrown by one body at most while it is dragged
local CALL = 64           -- clouds in one call (the core's limit)
local SPLASH = 55         -- units/s from which a hit throws white water (about a metre a second)
local PASSING = 0.15      -- s: how long the water that a part of a body has opened stays open for the next
-- White water on the surface after a blast, for a hand grenade: when, how far out, from where, how much. A disc where it blew
-- the hollow, a ring that goes with the first wave, and as the hollow closes a small disc again and the ring that runs out
-- from it. (Little: what one is to see is the column.)
local LACE = { { 0, 40, 0, 1 }, { 0.15, 60, 44, 0.5 }, { 1.15, 24, 0, 0.8 }, { 1.9, 46, 30, 0.4 } }

-- Kinds of clouds, as the core numbers them.
A.CROWN, A.SKIRT, A.COLUMN, A.BREATH = 1, 2, 3, 5

local QUEUE = {}          -- sixteen numbers a cloud, in the order of the core's wave::Cloud
A.count = 0               -- clouds in it
A.total = A.total or 0    -- clouds thrown so far
A.later = {}              -- what waits for its time: breaths that burst, the foam of a blast
A.air = false             -- can there be bubbles under water? (they need no splashes)
A.bubbles = false         -- ... as the core makes them from its Clouds 2 on: round, one after the other, a small ring where each breaks

local gravity = GetConVar("sv_gravity")
local function grav() return gravity and gravity:GetFloat() or 600 end

function A.Configure(s)
	A.enabled, A.core = W.Splash.enabled == true, W.Splash.core == true
	A.strength = s.splashStrength
	A.bubbles = A.core and (tonumber(RTXWaterNative.Can.Clouds) or 1) >= 2
	A.air = A.enabled or (A.bubbles and s.interaction == true)
	-- (single bubbles are 4 to 10 millimetres across; the core before the one that says why the queue refused makes them three times as large)
	A.single = A.core and RTXWaterNative.Stats().refused == nil and 0.35 or 1
	W.Clouds.Configure(A.enabled and not A.core)
	if not A.enabled then A.Clear() end
end

function A.Clear()
	A.count, A.plane, A.later = 0, nil, {}
	W.Clouds.Clear()
end

function A.Busy() return A.count > 0 or #A.later > 0 or W.Clouds.Busy() end

-- What was thrown in this frame goes to the core.
function A.Send()
	if A.count > 0 and A.plane.index then RTXWaterNative.Clouds(A.plane.index, QUEUE, A.count) end
	A.count = 0
end

-- A cloud from (x, y, z); its way out across the water (nx, ny); speed: of its fastest water, units/s; wide: how much
-- further out than usual; (dx, dy, dz): what all of it moves along with; delay: seconds from now; size: of its clumps
-- and amount: of its water, against the usual. (A breath: speed is its length in units, up to 2 one to three single bubbles; (dx,
-- dy, dz) how fast it is blown out; life the seconds that takes, 0 as long as it is.)
function A.Throw(kind, plane, x, y, z, nx, ny, speed, wide, dx, dy, dz, delay, size, amount, life)
	if not A.enabled and not (A.bubbles and kind == A.BREATH) then return end
	A.total = A.total + 1
	if not A.core then return W.Clouds.Throw(kind, plane, x, y, z, nx, ny, speed, wide, dx, dy, dz, delay, size, amount, life) end
	if A.count > 0 and (A.count >= CALL or A.plane ~= plane) then A.Send() end
	local q, o = QUEUE, A.count * 16
	q[o + 1], q[o + 2], q[o + 3], q[o + 4], q[o + 5], q[o + 6], q[o + 7], q[o + 8] = kind, x, y, z, nx, ny, speed, wide
	q[o + 9], q[o + 10], q[o + 11], q[o + 12], q[o + 13], q[o + 14], q[o + 15], q[o + 16] = dx, dy, dz, delay, size, amount, life or 0, 0
	A.plane, A.count = plane, A.count + 1
end
local throw = A.Throw

-- How far away a splash is: 1 near, 0.5 further off, 0 not worth a card.
local function care(x, y, z)
	local e = EyePos()
	local d2 = (x - e.x) ^ 2 + (y - e.y) ^ 2 + (z - e.z) ^ 2
	return d2 > FAR * FAR and 0 or (d2 > MID * MID and 0.5 or 1)
end

-- The clumps a thing throws that is D units across: small ones off a bottle, large ones off a crate.
local function clumps(D) return min(max(0.25 + 0.042 * D, 0.4), 1.25) end

---------------------------------------------------------------- air under water

local SINGLE = Vector()
-- A few single bubbles that something leaves at (x, y) under the water, `deep` units down at most and `wide` apart.
local function singles(plane, x, y, deep, wide, n)
	if W.Share("bubbles") <= 0 then return end
	for _ = 1, n do
		SINGLE:SetUnpacked(x + (random() - 0.5) * wide, y + (random() - 0.5) * wide, plane.z - deep * (0.3 + 0.7 * random()))
		if W.DepthAt(SINGLE) then throw(A.BREATH, plane, SINGLE.x, SINGLE.y, SINGLE.z, 1, 0, 1 + random(), 1, 0, 0, 0, 0.3 * random(), A.single, 0.4) end
	end
end

-- A breath let go at (x, y, z) under the water, a string `long` units long; up to 2 it is one to three single bubbles. amount: how
-- dense (1 as usual); (dx, dy, dz): blown out that fast, within `lasts` seconds. It bursts when it comes up.
function A.Breath(plane, x, y, z, long, amount, dx, dy, dz, lasts)
	if not A.air or z > plane.z - (A.bubbles and 1 or long) or W.Share("bubbles") <= 0 then return end
	throw(A.BREATH, plane, x, y, z, 1, 0, long, 1, dx or 0, dy or 0, dz or 0, 0, 1, amount or (A.bubbles and 1 or min(long / 6, 2)), lasts)
	A.later[#A.later + 1] = { t = CurTime() + (plane.z - long * 0.6 - z) / 34, plane = plane, x = x, y = y, size = long }
end

-- Bubbles burst at the surface: a small ring or two (ringed: they are there already), a pop.
function A.Pop(plane, x, y, size, ringed)
	local R = W.Ripples
	for _ = 1, ringed and 0 or 2 do R.Drop(plane, x + (random() - 0.5) * size, y + (random() - 0.5) * size, 0.7, 160) end
	if W.Sounds then W.Sounds.Pop(x, y, plane.z, size) end
end

---------------------------------------------------------------- throwing

local function count(n) return floor(n + random()) end

-- Along an outline of half length a and half width b about (x, y), its long axis (ux, uy): n clouds, a little
-- unevenly. square: a box's edges, otherwise an ellipse.
local function around(plane, x, y, ux, uy, a, b, n, square, fn)
	local from = random() * TAU
	for i = 1, n do
		local t = from + TAU * (i + 0.35 * (random() - 0.5)) / n
		local ct, st = cos(t), sin(t)
		local s, w, ns, nw
		if square then
			local k = 1 / max(abs(ct), abs(st))
			s, w = a * ct * k, b * st * k
			if abs(ct) > abs(st) then ns, nw = ct > 0 and 1 or -1, 0.5 * st * k else ns, nw = 0.5 * ct * k, st > 0 and 1 or -1 end
		else
			s, w, ns, nw = a * ct, b * st, ct * b, st * a
		end
		local l = 1 / max(sqrt(ns * ns + nw * nw), 1e-3)
		ns, nw = ns * l, nw * l
		fn(plane, x + ux * s - uy * w, y + uy * s + ux * w, ux * ns - uy * nw, uy * ns + ux * nw)
	end
end

-- How many more clouds a body may throw now. (Ten limbs that thrash about in the water are no explosion.)
local function allowed(st, now)
	local since = now - (st.cloudsAt or -9)
	st.cloudsAt = now
	st.clouds = since >= 0 and max((st.clouds or 0) - since * AGAIN, 0) or 0
	return floor(max(BODY - st.clouds, 0))
end

local J = {} -- what the clouds of one hit share
local function crown(plane, x, y, nx, ny)
	-- the water ahead of a slanting hit is thrown further
	local ahead = 1 + 0.4 * J.slant * (nx * J.fx + ny * J.fy)
	throw(A.CROWN, plane, x, y, plane.z + 0.2, nx, ny, J.up * ahead * (0.62 + 0.5 * random()), J.wide * (0.8 + 0.5 * random()), J.dx, J.dy, 0, 0.05 * random(), J.size, J.amount)
	if random() < J.skirt then
		-- (a little to the left or right of straight out, so that the skirt has no gaps)
		local turn = (random() - 0.5) * 0.9
		throw(A.SKIRT, plane, x, y, plane.z + 0.2, nx - ny * turn, ny + nx * turn, J.out * ahead * (0.55 + 0.55 * random()), 1.3, J.dx, J.dy, 0, 0.03 * random(), J.size, J.amount)
	end
end

-- Parts of a body hit the water (h: cl_contacts.lua's C.hit; length, width and axis from R.Gather).
function A.Hit(h)
	if not A.enabled then return end
	local near = care(h.x, h.y, h.plane.z)
	if near == 0 or h.speed < SPLASH then return end
	local s = sqrt(min(A.strength, 3))
	local v, plane = h.speed, h.plane
	local across = sqrt(h.vx * h.vx + h.vy * h.vy)
	J.slant = across / max(sqrt(across * across + v * v), 1)
	J.fx, J.fy = h.vx / max(across, 1), h.vy / max(across, 1)
	J.dx, J.dy = h.vx * 0.22, h.vy * 0.22
	-- how high: by its speed, and no more than two (small things) to three and a half times its size. (A body goes in part by part,
	-- and what went in just before has opened the water already: it counts with the part that follows.)
	local st = h.st
	local area = h.area + (st.gone or 0) * exp(-max(h.now - (st.goneAt or 0), 0) / PASSING)
	st.gone, st.goneAt = area, h.now
	local D = sqrt(area)
	J.size, J.amount = clumps(D), min(0.3 + 0.035 * D, 1)
	J.up = min(v * (0.72 - 0.14 * h.flat), sqrt(2 * grav() * D * math.Clamp(1.4 + 0.1 * D, 1.6, 3.4))) * s
	J.out = min(v * (0.45 + 0.6 * h.flat), 430) * s
	J.wide = 0.9 + 0.8 * h.flat
	J.skirt = h.flat * min(v / 260, 1)
	-- (who stands beside it gets wet, as far as its drops fly)
	W.Reach.Splash(plane, h.x, h.y, max(h.len, h.wid) * 0.4 + 0.54 * max(J.wide * J.up * J.up, J.skirt * J.out * J.out) / grav(), J.up * J.up / (2 * grav()), J.amount, h.ent)
	local n = min(count(min(1.5 + (h.len + h.wid) / 9, 16) * min((v - SPLASH) / 130, 1) ^ 0.7 * near), floor(allowed(h.st, h.now) / (1 + J.skirt)))
	if n < 1 then return end
	h.st.clouds = h.st.clouds + n * (1 + J.skirt)
	around(plane, h.x, h.y, h.ux, h.uy, h.len * 0.46, h.wid * 0.46, n, h.thing, crown)
	-- the air it drags under: what is left of it when the cloud has cleared
	local deep = min(0.11 * v * sqrt(D / 16), 60)
	if deep > 12 then singles(plane, h.x, h.y, deep, max(h.len, h.wid) * 0.6, random(0, 1)) end
	-- the cavity closes into a jet
	local fr = v * v / (grav() * max(min(h.wid, h.len), 1))
	if fr > 4 and area > (h.thing and 14 or 260) and near == 1 and (h.thing or h.now - (st.jetAt or -9) > 0.4) then
		st.jetAt = h.now
		-- (a jet stands as high as six times what made it)
		local jet = min(0.52 * v, 380, sqrt(2 * grav() * 6 * D)) * s * (0.8 + 0.4 * random())
		throw(A.COLUMN, plane, h.x + h.vx * 0.03, h.y + h.vy * 0.03, plane.z + 0.2, 1, 0, jet, 1.2, -h.vx * 0.12, -h.vy * 0.12, 0,
			W.Ripples.CLOSE * sqrt(min(h.wid, h.len) / grav()), J.size, 1.3 * J.amount)
	end
end

-- Parts of a body left the water: what they tear up with them. (Little: most of what a body lifts runs off it again, cl_runoff.lua.)
function A.Pull(h)
	if not A.enabled or h.speed < 90 then return end
	local near = care(h.x, h.y, h.plane.z)
	if near == 0 then return end
	J.slant, J.fx, J.fy, J.dx, J.dy = 0, 0, 0, h.vx * 0.5, h.vy * 0.5
	J.up, J.wide, J.skirt, J.out = min(h.speed * 0.45, 130) * sqrt(min(A.strength, 3)), 0.7, 0, 0
	J.size, J.amount = clumps(sqrt(h.area)), 0.6
	local n = min(count(min((h.len + h.wid) / 24, 5) * min(h.speed / 250, 1) * near), allowed(h.st, h.now))
	h.st.clouds = h.st.clouds + n
	if n > 0 then around(h.plane, h.x, h.y, h.ux, h.uy, h.len * 0.4, h.wid * 0.4, n, false, crown) end
end

-- Something is dragged along the surface: spray off its bow, to both sides.
-- (along, side: half a thing's length and width as it moves; nil for a body, whose parts are small)
function A.Drag(ent, st, plane, x, y, vx, vy, v, front, dt, along, side)
	if not A.enabled or v < 60 then return end
	-- clouds a second: 3 for legs that walk, 6 for legs that run, BOW for a body behind a car; to the left and the right in turn
	st.foam = (st.foam or random()) + min(min(front, 220) * (v / 300) ^ 1.3 * 0.42, BOW) * sqrt(min(A.strength, 3)) * dt
	if st.foam < 1 then return end
	st.foam = min(st.foam - 1, 1)
	if care(x, y, plane.z) == 0 then return end
	local ux, uy, half = vx / v, vy / v, min(sqrt(front), 24)
	local left = st.bowSide or 1
	st.bowSide = -left
	local now = CurTime()
	if now - (st.sprayAt or -9) > 0.25 then
		st.sprayAt = now
		local up = min(v * 0.41, 240)
		W.Reach.Splash(plane, x, y, (side or half * 0.5) + 0.65 * up * up / grav(), up * up / (2 * grav()), 0.25, ent, "spray")
	end
	-- where it leaves: a bow is narrow in front and widest a little behind
	local w = random()
	local ahead, beside = (along or half * 0.7) * (1 - 0.45 * w * w), (side or half * 0.5) * (0.25 + 0.75 * w)
	local out = 0.55 + 0.5 * random()
	throw(random() < 0.2 and A.CROWN or A.SKIRT, plane, x + ux * ahead - uy * left * beside, y + uy * ahead + ux * left * beside, plane.z + 0.2,
		ux * 0.5 - uy * left * out, uy * 0.5 + ux * left * out, min(v * (0.3 + 0.22 * random()), 240), 1.2, vx * 0.55, vy * 0.55, 0, 0, clumps(half), 0.7)
end

-- A bullet's plume, thrown ahead along the shot: (fx, fy, fz) its way.
function A.Shot(plane, x, y, fx, fy, fz, power)
	if not A.enabled or care(x, y, plane.z) == 0 then return end
	local p = sqrt(power)
	local v = (190 + 90 * random()) * p * sqrt(min(A.strength, 3))
	throw(A.COLUMN, plane, x, y, plane.z + 0.2, 1, 0, v * max(fz, 0.3), 1.5, fx * v * 0.8, fy * v * 0.8, 0, 0, 0.45, 0.8)
	if power > 1.4 then
		local a = random() * TAU
		throw(A.CROWN, plane, x, y, plane.z + 0.2, cos(a), sin(a), v * 0.5, 1.2, fx * v * 0.4, fy * v * 0.4, 0, 0, 0.5, 0.6)
	end
end

-- A blast in or over the water: a white column over a wide ring.
function A.Blast(plane, x, y, depth, size, near)
	if not A.enabled or care(x, y, plane.z) == 0 then return end
	local s = near * sqrt(min(A.strength, 3))
	J.slant, J.fx, J.fy, J.dx, J.dy = 0, 0, 0, 0, 0
	J.up, J.wide, J.skirt, J.out, J.size, J.amount = 720 * sqrt(size) * s, 0.8, 0.8, 520 * s, 2.2, 1.2
	W.Reach.Splash(plane, x, y, min(190 * size * s, 320), min(260 * size * s, 400), 1)
	for i = 1, 6 do
		throw(A.COLUMN, plane, x + (random() - 0.5) * 16 * size, y + (random() - 0.5) * 16 * size, plane.z + 0.2, cos(i), sin(i),
			(520 + 480 * random()) * sqrt(size) * s, 1.8, (random() - 0.5) * 60, (random() - 0.5) * 60, 0, 0.03 * i, 2.2, 1.6)
	end
	around(plane, x, y, 1, 0, 22 * size, 22 * size, count(12 * min(size, 1.6)), false, crown)
	local later, now = A.later, CurTime()
	if #later < 200 then
		for _, l in ipairs(LACE) do
			later[#later + 1] = { t = now + l[1] * sqrt(size), plane = plane, x = x, y = y, lace = l[2] * size, inner = l[3] * size, amount = l[4] * min(s, 1.2) }
		end
	end
	singles(plane, x, y, 60 * size, 60 * size, 4)
end

-- Once a frame, after everything that may throw.
function A.Think(now)
	local later = A.later
	for i = #later, 1, -1 do
		local b = later[i]
		if now >= b.t or now < b.t - 60 then
			later[i] = later[#later]
			later[#later] = nil
			if b.lace then
				W.Ripples.Foam(b.plane, b.x, b.y, b.lace, min(b.amount, 1), b.inner)
			else
				A.Pop(b.plane, b.x, b.y, b.size, A.bubbles)
			end
		end
	end
	if A.count > 0 then A.Send() end
	if W.Clouds.Busy() then W.Clouds.Think(now) end
end
