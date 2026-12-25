-- RTX Water splashes: clear water in the air. The wave simulation is a height field, which cannot leave
-- the surface, so what flies is real geometry of its own, in water: Remix refracts and reflects through it as
-- through the surface.
--
-- All of it flies in the native core, thousands of drops in one mesh. The water of bodies it throws by
-- itself, from the line where each limb meets the surface. Lua tells it the player's settings and adds what
-- the core cannot know: what runs and drips off a body (cl_runoff.lua, P.Drip), bullets and blasts (P.Shot,
-- P.Blast). cl_white.lua adds the white part, cl_mist.lua the finest.
--
-- Without a core that can do all of it (P.Configure) there is no clear water in the air: the white clouds, the mist, air
-- under water, sounds and wet marks are Lua's and stay.
--
-- What real water does (Truscott, Epps & Belden, "Water entry of projectiles", Annual Review
-- of Fluid Mechanics 2014; Duez et al., "Making a splash with water repellency", Nature
-- Physics 2007; "Splash wave and crown breakup after disc impact on a liquid surface",
-- arXiv:1211.6641; Aristoff & Bush, "Water entry of small hydrophobic spheres", JFM 2009):
-- * A body going in throws a sheet up from its waterline, all along its outline. Each part of a body that
--   meets the water does (cl_contacts.lua): a hand a small one, a body falling flat a big one.
-- * A flat underside slams: the sheet leaves its edge fast (at first about 1.6 times the impact speed) and
--   low, a wide skirt of spray. A round or pointed one parts the water: a slower, steeper crown.
-- * The sheet's rim breaks into strings and drops as it rises, and the rest of it as it falls back.
-- * A compact body drags a cavity down, which closes into a jet that rises where it went in, about
--   1.4 sqrt(size / gravity) later.
-- * Hit at a slant, the water ahead is thrown further. A bullet's plume is thrown ahead along the shot:
--   the flatter the shot came in, the lower and further ahead.
-- rtx_water_splash_randomness sets how much splashes vary (0: the same every time).

local W = RTXWater
local P = W.Splash or {}
W.Splash = P

local sqrt, min, max, floor = math.sqrt, math.min, math.max, math.floor
local cos, sin, random = math.cos, math.sin, math.random
local pi, TAU = math.pi, 2 * math.pi

local BACK_SPRAY = 0.2    -- share of a bullet's spray thrown back up its path
local PLUME_RISE = 0.3    -- a bullet's plume rises this share of the way from its angle to vertical
local DROPS_CALL = 480    -- drops handed to the core in one call
local RUNS_CALL = 64      -- strings of water that hang on bodies, handed over in one call
local TOUCHES = 20        -- small things a second that others may let fall into the water (W.Touch)

P.queued = {}             -- planes with drops waiting for the core
P.strength = P.strength or 1
P.random = P.random or 0.5

local gravity = GetConVar("sv_gravity")
local function grav() return gravity and gravity:GetFloat() or 600 end

local function rand(a, b) return a + (b - a) * random() end

-- Between a and b, as random as rtx_water_splash_randomness says: their middle at 0,
-- anywhere between them at 1.
local function vary(a, b) return (a + b) * 0.5 + (b - a) * 0.5 * P.random * (2 * random() - 1) end

-- A factor of 1 give or take spread (the same way).
local function jit(spread) return vary(1 - spread, 1 + spread) end
P.Jit = jit

-- n things on average: at no randomness, n rounded; otherwise rounded up or down at random,
-- so that small splashes fade in smoothly instead of all starting with one drop.
local function count(n)
	if P.random <= 0 then return floor(n + 0.5) end
	return floor(n * jit(0.3) + random())
end

-- How much water a hit at `speed` throws: q^2 / (1 + q), q = speed / 300.
function P.Amount(speed)
	local q = speed / 300
	return q * q / (1 + q)
end

---------------------------------------------------------------- settings

function P.Configure(s)
	P.enabled = s.splashes and s.splashStrength > 0
	P.strength = s.splashStrength
	P.random = s.splashRandom
	-- (BodySpray 2: a core whose clear water is thin sheets and small drops; what an older one draws looks like glass)
	local can = s.native and RTXWaterNative and RTXWaterNative.Can
	P.core = can ~= nil and can ~= false and (tonumber(can.BodySpray) or 0) >= 2 and can.Clouds ~= nil and can.Runoff ~= nil
		and can.Drops ~= nil and can.Burst ~= nil
	if s.native and RTXWaterNative and RTXWaterNative.SetSpray then
		-- (bodies: also with splashes switched off, strength 0: a fall leaves its foam all the same)
		RTXWaterNative.SetSpray({ strength = P.enabled and P.core and P.strength or 0, drops = min(s.splashDrops * 10, 4096), randomness = P.random,
			gravity = max(grav(), 1), bodies = P.core, foam = W.Share("foam") > 0 and 1 or 0 })
	end
	if not P.enabled then P.Clear() end
	if W.White then W.White.Configure(s) end
	if W.Mist then W.Mist.Configure(s) end
	if W.Prints then W.Prints.Configure(s) end
end

function P.Clear()
	if P.Quiet then P.Quiet() end
	for _, plane in ipairs(P.queued) do plane.dropCount, plane.runCount = 0, 0 end
	P.queued = {}
	if W.White then W.White.Clear() end
	if W.Mist then W.Mist.Clear() end
end

-- Drops in the air.
function P.Flying()
	local st = W.state and W.state.native and RTXWaterNative and RTXWaterNative.Stats and RTXWaterNative.Stats()
	return st and tonumber(st.drops) or 0
end

-- Is anything on its way that Lua has to look after? (What flies in the core, R.flying tells.)
function P.Busy()
	return #P.queued > 0 or (W.White ~= nil and W.White.Busy()) or (W.Mist ~= nil and W.Mist.Busy())
end

---------------------------------------------------------------- what goes to the core

local function wait(plane)
	if (plane.dropCount or 0) == 0 and (plane.runCount or 0) == 0 then P.queued[#P.queued + 1] = plane end
end

-- A drop of radius r at (x, y, z), coming down on `plane`'s height; kind: 0 clear (the core draws it bright while it is a speck),
-- 1 white (a ball of it is no water), 2 a drip.
local function addDrop(plane, x, y, z, vx, vy, vz, r, kind)
	local n = plane.dropCount or 0
	if not P.core or n >= DROPS_CALL then return end
	wait(plane)
	local q = plane.dropQueue
	if not q then
		q = {}
		plane.dropQueue = q
	end
	local o = n * 8
	q[o + 1], q[o + 2], q[o + 3], q[o + 4], q[o + 5], q[o + 6], q[o + 7], q[o + 8] = x, y, max(z, plane.z + 0.1), vx, vy, vz, r, kind
	plane.dropCount = n + 1
end
P.Drop = addDrop
P.AddDrop = addDrop

-- A string of water hangs at (x, y, z) on a body now, and that place moves with (vx, vy, vz): number id, r its radius
-- there, ground the floor under it (or lower than the water).
function P.Run(plane, id, x, y, z, vx, vy, vz, r, ground)
	local n = plane.runCount or 0
	if not P.core or n >= RUNS_CALL then return end
	wait(plane)
	local q = plane.runQueue
	if not q then
		q = {}
		plane.runQueue = q
	end
	local o = n * 9
	q[o + 1], q[o + 2], q[o + 3], q[o + 4], q[o + 5], q[o + 6], q[o + 7], q[o + 8], q[o + 9] = id, x, y, z, vx, vy, vz, r, ground
	plane.runCount = n + 1
end

local function handOver(now)
	for i = #P.queued, 1, -1 do
		local plane = P.queued[i]
		if plane.index then
			if (plane.dropCount or 0) > 0 then RTXWaterNative.Drops(plane.index, plane.dropQueue, plane.dropCount) end
			if (plane.runCount or 0) > 0 then RTXWaterNative.Runoff(plane.index, now, plane.runQueue, plane.runCount) end
		end
		plane.dropCount, plane.runCount = 0, 0
		P.queued[i] = nil
	end
end

-- One splash of the core's own making, for what it does not know of (a bullet, a blast).
local BURST = {}
local function burst(plane, x, y, len, wid, speed, vx, vy, flat, amount)
	local b = BURST
	b.x, b.y, b.ux, b.uy, b.length, b.width = x, y, 1, 0, len, wid
	b.speed, b.vx, b.vy, b.flat, b.amount, b.seed = speed, vx, vy, flat, amount, random(1, 1e6)
	return plane.index and RTXWaterNative.Burst(plane.index, b)
end

---------------------------------------------------------------- what happens at the water

-- Parts of a body hit the water (h: cl_contacts.lua's C.hit; its length, width and axis from R.Gather).
function P.Hit(h)
	if not P.enabled or h.speed <= 0 then return end
	if W.White then W.White.Hit(h) end
	if W.Mist then W.Mist.Hit(h) end
end

-- Parts of a body left the water going up: what they lift drains off them.
function P.Pull(h)
	if P.enabled and W.White then W.White.Pull(h) end
end

-- Parts of a body are dragged along the surface at (vx, vy); front: units^2 of water they push aside.
function P.Drag(ent, st, plane, x, y, vx, vy, front, dt, now, along, side)
	local v = sqrt(vx * vx + vy * vy)
	if v > 90 and front > 30 then W.Ripples.Stir() end
	if W.Sounds then W.Sounds.Drag(ent, st, x, y, plane.z, v, front, now) end
	if P.enabled and W.White then W.White.Drag(ent, st, plane, x, y, vx, vy, v, front, dt, along, side) end
end

-- A drop leaves a body at (x, y, z), moving with it; pour: in the first moments out of the water. Over land it falls to
-- the floor, and the floor gets wet.
function P.Drip(ent, st, plane, x, y, z, vx, vy, vz, r, pour, land)
	if not P.enabled or W.Share("drips") <= 0 then return end
	local w = 6
	addDrop(plane, x, y, z, vx * 0.8 + rand(-w, w), vy * 0.8 + rand(-w, w), min(vz * 0.8, 120) - (pour and rand(0, 30) or 0),
		r * rand(0.6, 1), 2)
	if land and W.Prints then W.Prints.Drop(ent, st, x, y, z, r) end
	if W.Sounds then W.Sounds.Drip(ent, st, x, y, plane.z, z, pour, land) end
end

---------------------------------------------------------------- water that is coughed up

local gushes = {}

-- One frame of each: thin strings out of the mouth, side by side, each with its own way, speed and time, that tear into beads; the
-- thickest is the last and the slowest and runs down the chin; and drops round them.
local function gush()
	local now = CurTime()
	for i = #gushes, 1, -1 do
		local g = gushes[i]
		local u = (now - g.t0) / g.lasts
		local pos, dir = g.at, g.dir
		if u > 1 or u < 0 then
			pos = nil
		elseif isfunction(pos) then
			pos, dir = pos()
			dir = isvector(dir) and dir or g.dir
		end
		if not isvector(pos) then
			gushes[i] = gushes[#gushes]
			gushes[#gushes] = nil
		else
			local x, y, z, l = pos.x, pos.y, pos.z, 1 / max(dir:Length(), 1e-3)
			local dx, dy, dz = dir.x * l, dir.y * l, dir.z * l
			for k = 1, #g.strings do
				local s = g.strings[k]
				local t = (now - g.t0 - s.from) / s.lasts
				if t >= 0 and t < 1 then
					local v = s.speed * (1 - 0.4 * t)
					-- (each begins and ends thin)
					P.Run(g.plane, s.id, x, y, z, (dx - dy * s.aside) * v, (dy + dx * s.aside) * v, (dz + s.up) * v,
						s.thick * min(t * 5 + 0.3, 1) * min((1 - t) * 3 + 0.2, 1), g.floor)
				end
			end
			g.owed = g.owed + g.drops * FrameTime() / g.lasts * (1.5 - u)
			while g.owed >= 1 do
				g.owed = g.owed - 1
				local v = g.speed * rand(0.6, 1.3)
				if z > g.plane.z then addDrop(g.plane, x, y, z, dx * v + rand(-14, 14), dy * v + rand(-14, 14), dz * v + rand(-6, 16), rand(0.06, 0.18), 2) end
			end
		end
	end
	if #gushes == 0 then hook.Remove("Think", "RTXWater_Gush") end
end

-- Nothing flows any more.
function P.Quiet()
	gushes = {}
	hook.Remove("Think", "RTXWater_Gush")
end

-- For others (the Model Hotloader's drowning): water that somebody coughs up, a small gush from the mouth, drops, and a wet spot where
-- it falls. at: where the mouth is, or a function that says where it is now and which way it faces; dir: that way; strength: 0.3 a
-- cough, 1 the first one after somebody was taken out of the water; who: gets wet from it, or nil. Returns whether it flows.
function W.Spit(at, dir, strength, who)
	local pos = at
	if isfunction(at) then
		local faces
		pos, faces = at()
		if isvector(faces) then dir = faces end
	end
	if not W.state or not P.enabled or not P.core or W.Share("drips") <= 0 or not isvector(pos) or not isvector(dir) or #gushes >= 8 then return false end
	local long = dir:Length()
	local _, plane = W.Level(pos.x, pos.y, pos.z, 1e5)
	plane = plane or W.Surface.planes[1]
	if not plane or not (long > 0 and long < 1e6) then return false end
	strength = math.Clamp(tonumber(strength) or 1, 0.1, 1.5)
	local x, y, z = pos.x, pos.y, pos.z
	local over = z > plane.z and W.Surface.PlaneContains(plane, x, y)
	local floor_ = over and -1e6 or W.Runoff.Floor(x, y, z)
	local speed, lasts = 40 + 25 * strength, 0.14 + 0.36 * strength
	local strings, n = {}, math.floor(1.6 + 3.6 * strength)
	for k = 1, n do
		local last = k == n
		strings[k] = { id = W.Runoff.Id(), from = last and 0.45 * lasts or 0.3 * lasts * random(), lasts = last and 0.55 * lasts or rand(0.4, 0.7) * lasts,
			speed = last and 0.3 * speed or speed * rand(0.7, 1.4), thick = (last and 0.22 or rand(0.12, 0.2)) + 0.12 * strength,
			aside = last and rand(-0.1, 0.1) or rand(-0.36, 0.36), up = last and -0.3 or rand(-0.15, 0.25) }
	end
	W.Ripples.Wake(3)
	gushes[#gushes + 1] = { at = at, dir = dir, plane = plane, strings = strings, floor = floor_, speed = speed, t0 = CurTime(), lasts = lasts, drops = 4 + 12 * strength, owed = 0 }
	hook.Add("Think", "RTXWater_Gush", gush)
	-- the wet spot, where it comes down
	if W.Prints and floor_ > -1e5 then
		local t = sqrt(2 * max(z - floor_, 1) / grav()) * 0.8
		W.Prints.Drop(nil, nil, x + dir.x / long * speed * t, y + dir.y / long * speed * t, z + 2, 0.8 + strength)
	end
	if W.Sounds and W.Sounds.On() then W.Sounds.Play("spit", x, y, z, 8, min(strength, 1)) end
	if who then W.Reach.Drip(who, x + dir.x / long * 2, y + dir.y / long * 2, z - 1, 4, min(0.5 + 0.5 * strength, 1)) end
	return true
end

-- For others (the glass add-on): a small thing without an entity, a shard or a crumb `radius` units across, meets the water at pos
-- with `speed` units a second: a ring, a speck of water, a faint plop. More than TOUCHES in a second are left out. Returns whether
-- there is water.
function W.Touch(pos, radius, speed)
	if not W.state or not W.state.interaction then return false end
	local level, plane = W.Level(pos.x, pos.y, pos.z, 24)
	if not level then return false end
	local now = CurTime()
	if not P.touchAt or now - P.touchAt >= 1 or now < P.touchAt then P.touchAt, P.touches = now, 0 end
	if P.touches >= TOUCHES then return true end
	P.touches = P.touches + 1
	radius, speed = min(max(radius, 0.1), 6), min(max(speed, 0), 1500)
	W.Ripples.Wake(2)
	W.Ripples.Drop(plane, pos.x, pos.y, radius, speed)
	if P.core and speed > 60 then
		addDrop(plane, pos.x, pos.y, level + 0.3, rand(-18, 18), rand(-18, 18), min(0.35 * speed, 110), min(0.12 + 0.12 * radius, 0.5), 0)
	end
	if W.Sounds then W.Sounds.Play(radius < 1 and "drip" or "plop", pos.x, pos.y, level, 2 * radius, min(speed / 700, 1) * 0.5) end
	return true
end

-- A blast: a column over a wide ring. size: 1 for a hand grenade; near: 1 at the surface, 0 out of reach.
function P.Blast(plane, x, y, depth, size, near)
	if W.Sounds then W.Sounds.Blast(x, y, plane.z, depth, size, near) end
	if not P.enabled then return end
	if W.White then W.White.Blast(plane, x, y, depth, size, near) end
	if W.Mist then W.Mist.Blast(plane, x, y, size * near) end
	if not P.core then return end
	local s = near * min(P.strength, 2)
	burst(plane, x, y, 44 * size, 44 * size, 700 * s, 0, 0, 0.35, 3 * s)
	for i = 1, count(160 * s * size) do
		local a, up = TAU * random(), rand(250, 900) * sqrt(size) * s
		local out = up * rand(0.02, 0.3)
		addDrop(plane, x + cos(a) * rand(0, 14) * size, y + sin(a) * rand(0, 14) * size, plane.z + 1, cos(a) * out, sin(a) * out, up,
			rand(0.12, 0.45), 0)
	end
end

-- A bullet went in at (x, y) along dir; power 1 for a pistol round. A plume of fine spray and a small crown.
function P.Shot(plane, x, y, dir, power)
	if W.Sounds then W.Sounds.Shot(x, y, plane.z, power) end
	if not P.enabled then return end
	local s, p = P.strength, sqrt(power)
	-- the way the shot went across the water, and how oblique it was, h: 0 straight down, 1 grazing
	local across = sqrt(dir.x * dir.x + dir.y * dir.y)
	local fx, fy, h = 1, 0, 0
	if across > 1e-3 then fx, fy, h = dir.x / across, dir.y / across, across / sqrt(across * across + dir.z * dir.z) end
	-- the plume: straight up from a shot straight down, and the flatter the shot came in, the
	-- lower and further ahead along its path (pe, its angle from the water)
	local e = math.acos(math.Clamp(h, 0, 1))
	local pe = e + (pi / 2 - e) * PLUME_RISE
	local ce, se = cos(pe), sin(pe)
	-- two directions square to the plume, to spread the spray round it
	local ax, ay, az = -fy, fx, 0
	local bx, by, bz = -fx * se, -fy * se, ce
	if W.White then W.White.Shot(plane, x, y, fx * ce, fy * ce, se, power) end
	if W.Mist then W.Mist.Shot(plane, x, y, power) end
	if not P.core then return end
	local n = count((10 + 8 * power) * s)
	for i = 1, n do
		local sp, a, off = vary(150, 320) * p, TAU * (i + vary(-0.5, 0.5)) / n, vary(0.1, 0.45)
		local ux, uy, uz = fx * ce, fy * ce, se
		-- every fifth drop, or that share at random, goes back up the shot's path, steeply
		if P.random > 0 and random() < BACK_SPRAY or P.random <= 0 and i % 5 == 0 then
			local l = 1 / sqrt(1 + 0.35 * 0.35 * h * h)
			ux, uy, uz, sp = -fx * 0.35 * h * l, -fy * 0.35 * h * l, l, sp * 0.6
		end
		local co, so, ca, sa = cos(off), sin(off), cos(a), sin(a)
		local dx = ux * co + (ax * ca + bx * sa) * so
		local dy = uy * co + (ay * ca + by * sa) * so
		local dz = uz * co + (az * ca + bz * sa) * so
		addDrop(plane, x, y, plane.z + 0.3, dx * sp, dy * sp, dz * sp, vary(0.12, 0.32), 0)
	end
	burst(plane, x, y, 2.4 * p, 2.4 * p, 240 * p, dir.x * 200, dir.y * 200, 0.3, power * s)
end

---------------------------------------------------------------- per frame

-- Once a frame, after everything that may throw: it goes to the core.
function P.Think()
	local now = CurTime()
	if W.White then W.White.Think(now) end
	if #P.queued > 0 then handOver(now) end
end

function P.Draw()
	W.Clouds.Draw()
	if W.Mist then W.Mist.Draw() end
end
