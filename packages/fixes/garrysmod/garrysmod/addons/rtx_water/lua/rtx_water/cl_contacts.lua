-- RTX Water contacts: what each part of a body does at the water's surface.
--
-- cl_bodies.lua reads where the parts of a body are (a character's hitboxes, an object's hull)
-- for the wave simulation. The same matrices tell here, part by part, how much of it is under
-- water, how fast it goes in, comes out or is dragged along, how wet it is and what runs off it:
-- a hand that slaps the water, a foot that is set down, a crate, a body falling flat (many parts
-- in one moment) all splash by their own size and speed, and a body pulled out pours, then runs,
-- then drips for a quarter of a minute, from its own lowest points.
--
-- What comes of it is made elsewhere: cl_ripples.lua turns a hit into waves, cl_splash.lua and
-- cl_white.lua into water in the air, cl_runoff.lua what runs off, cl_sounds.lua what one hears. Others are told by the
-- hook RTXWater_Contact and may ask RTXWater.Wet (README of the interface: C.Tell and W.Wet).
--
-- One call a body and sample, a few microseconds, no table and no closure made in it: events go
-- into one flat list that is used again.

local W = RTXWater
local S = W.Surface
local C = W.Contacts or {}
W.Contacts = C

local abs, min, max, sqrt, exp, random = math.abs, math.min, math.max, math.sqrt, math.exp, math.random

-- What is kept of each part from sample to sample, in one flat list a body (st.c):
--   1 share under water   2-4 middle   5 last moment under water (0: dry)   6 drops owed
--   7 last slap           8 half height   9 half length along x   10 its largest share under water since it was dry
C.FIELDS = 10
local K = C.FIELDS

local GATE = 0.12          -- the share of a part's height that is in the water when it counts as "in"...
local GATE_DEEP = 2.5      -- ... or this many units of it, for tall parts
local SLAP = 45            -- units/s down from which a part going in shows
local SLAP_LIGHT = 20      -- ... hands and feet: a walking foot is set down at 25 to 35
local PULL = 14            -- units/s up from which a part coming out lifts water
local AGAIN = 0.07         -- s between two slaps of the same part
local DRAG = 55            -- units/s along the surface from which a part throws spray
local JUMP = 200           -- units in one sample (or 5,000 a second): moved by a script, not through the water
local RISE = 25            -- units/s: a wave under a body lifts the water no faster than this. (What the core reports there
                           -- includes the small quick waves the body makes itself, and a body that only bobs is not hit by them.)
local GAP = 0.2            -- s between two samples after which the body is looked at afresh
-- drops a second and unit^2 of a part's plan, out of the water: pouring off, running off, dripping (most of what
-- runs off in the first seconds does so in strings, cl_runoff.lua)
local POUR, RUN, DRIP = 0.05, 0.03, 0.005
local POUR_T, RUN_T, DRIP_T = 0.35, 2.2, 14
local OWED = 5             -- drops of one part in one sample at most
-- ... and how much more than its size says falls from a foot, a hand, the head (B.FOOT, B.HAND, B.HEAD): what runs down an arm
-- ends at the fingertips, what runs through the hair at its ends
local ENDS = { 1.5, 5, 2 }
C.DRIP_T = DRIP_T

-- Events of one sample, STRIDE numbers each: 1 kind (C.SLAP or C.PULL), 2 part, 3-4 where, 5-7 its
-- velocity against the water (down is negative), 8 plan (units^2), 9 share, 10-15 the box's half
-- axes seen from above (ax, ay, bx, by, cx, cy), 16 half height, 17 what the part is (B.FOOT ...)
C.SLAP, C.PULL = 1, 2
C.STRIDE = 17
local E = {}
C.events, C.count = E, 0
local STRIDE = C.STRIDE

C.told, C.tellAt, C.listeners = 0, 0, false

-- Once before the bodies of a sample.
function C.Begin(now)
	if now >= C.tellAt or now < C.tellAt - 2 then
		C.tellAt = now + 0.5
		local t = hook.GetTable()
		t = t and t.RTXWater_Contact
		C.listeners = t ~= nil and next(t) ~= nil
	end
	C.told = 0
end

-- ... and once after them.
function C.Finish() end

local TOLD = 32 -- a frame at most
-- Tells other add-ons what happened, if one listens:
--   hook "RTXWater_Contact" (ent, what, pos, speed, area, part)
--   what: "slap", "pull": parts meet or leave the water; speed: how fast, area: units^2 of them, part: which, 0 for several
--         "in", "out": the first part goes in, the last comes out; speed: of its fastest part, area: its volume in units^3
--         "under", "up": the head; speed: for "up" the seconds it was under
function C.Tell(ent, what, x, y, z, speed, area, part)
	if not C.listeners or C.told >= TOLD then return end
	C.told = C.told + 1
	hook.Run("RTXWater_Contact", ent, what, Vector(x, y, z), speed, area, part or 0)
end

-- A drop leaves a body at (x, y, z). Over water it falls onto that; over land it falls to the floor.
local function letGo(ent, st, plane, x, y, z, vx, vy, vz, r, pour)
	-- (lifted high it is no longer at the water, and still over it)
	local water = plane or st.lastPlane
	if not water then return end
	local over = S.PlaneContains(water, x, y) and (plane ~= nil or z > water.z)
	-- (on land lower than the water, behind a bank, nothing falls onto it)
	if z <= water.z + (over and st.level or 0) then return end
	W.Splash.Drip(ent, st, water, x, y, z, vx, vy, vz, r, pour, not over)
end

-- One event of a sample: part i met or left the water at (x, y).
local function event(what, i, x, y, vx, vy, vz, area, share, ax, ay, bx, by, cx, cy, rz, kind)
	local p = C.count * STRIDE
	C.count = C.count + 1
	E[p + 1], E[p + 2], E[p + 3], E[p + 4], E[p + 5], E[p + 6], E[p + 7], E[p + 8], E[p + 9] = what, i, x, y, vx, vy, vz, area, share
	E[p + 10], E[p + 11], E[p + 12], E[p + 13], E[p + 14], E[p + 15], E[p + 16], E[p + 17] = ax, ay, bx, by, cx, cy, rz, kind
end

-- One look at a body: d its shape, ms the matrices of its parts, st what cl_ripples.lua keeps of it
-- (st.plane: the water it is at). Returns how far its liveliest part moved.
function C.Step(ent, st, d, ms, now)
	local c = st.c
	if not c then
		c = {}
		st.c = c
	end
	local dt = now - (st.ct or 0)
	if dt <= 0 then return 0 end
	local n, flat, kinds, one = d.n, d.flat, d.kinds, d.bones == nil
	local afresh = dt > GAP or st.cn ~= n
	st.ct, st.cn = now, n
	local inv = 1 / dt
	local plane = st.plane
	local h, rise = -1e9, 0
	if plane then h, rise, st.lastPlane = plane.z + (st.level or 0), min(max(st.rise or 0, -RISE), RISE), plane end
	local moved, under, whole, wet, slaps, pulls = 0, 0, 0, 0, 0, 0
	-- (it drips as long as it is wet, and no longer than DRIP_T)
	local DRIP_T = min(DRIP_T, W.WetSeconds())
	local headShare
	local front, fx, fy, fvx, fvy, frontArea = 0, 0, 0, 0, 0, 0
	local boxX0, boxX1, boxY0, boxY1 = 1e9, -1e9, 1e9, -1e9
	local down, up = 0, 0
	local flow, from = 0, 0
	C.count = 0
	local through = afresh and plane and st.side and now - st.sideAt < 0.1 and st.side or 0
	st.side = nil
	local a, b, cc, tx, dd, e, f, ty, g, j, k, tz
	if one then a, b, cc, tx, dd, e, f, ty, g, j, k, tz = ms[1]:Unpack() end
	for i = 1, n do
		local m = one or ms[i]
		if m then
			if not one then a, b, cc, tx, dd, e, f, ty, g, j, k, tz = m:Unpack() end
			local q, o = (i - 1) * 6, (i - 1) * K
			local cx, cy, cz, ex, ey, ez = flat[q + 1], flat[q + 2], flat[q + 3], flat[q + 4], flat[q + 5], flat[q + 6]
			local x, y, z = a * cx + b * cy + cc * cz + tx, dd * cx + e * cy + f * cz + ty, g * cx + j * cy + k * cz + tz
			local rz = abs(g) * ex + abs(j) * ey + abs(k) * ez
			if rz < 0.05 then rz = 0.05 end
			local s = (h - z + rz) / (2 * rz)
			if s < 0 then s = 0 elseif s > 1 then s = 1 end
			-- lower than the water and beside it, on a dry floor
			if s > 0 and st.edge and not S.PlaneContains(plane, x, y) then s = 0 end
			local size = ex * ey * ez
			whole, under = whole + size, under + size * s
			local kind = kinds and kinds[i] or 0
			if kind == 3 then headShare = max(headShare or 0, s) end
			local s0 = c[o + 1]
			if s0 and not afresh then
				local mx, my, mz = x - c[o + 2], y - c[o + 3], z - c[o + 4]
				local far = abs(mx) + abs(my) + abs(mz)
				if far > moved then moved = far end
				local at = c[o + 5]
				if far > JUMP and far > 5000 * dt then
					c[o + 5], c[o + 6], c[o + 10] = 0, 0, 0
				elseif s > 0 or s0 > 0 or at ~= 0 then
					local vx, vy, vz = mx * inv, my * inv, mz * inv - rise
					-- the part's plan: the projection of its box
					if vz < down then down = vz elseif vz > up then up = vz end
					local area = 4 * (abs(a * e - dd * b) * ex * ey + abs(b * f - e * cc) * ey * ez + abs(cc * dd - f * a) * ez * ex)
					local gate = 2 * rz * GATE > GATE_DEEP and GATE_DEEP / (2 * rz) or GATE
					local what
					if s0 < gate and s >= gate then
						if vz < ((kind == 1 or kind == 2) and -SLAP_LIGHT or -SLAP) and now - (c[o + 7] or 0) > AGAIN then
							what, slaps, c[o + 7] = 1, slaps + 1, now
						end
					elseif s0 >= gate and s < gate and vz > PULL then
						what, pulls = 2, pulls + 1
					end
					if what then
						event(what, i, x, y, vx, vy, vz, area, max(s, s0), a * ex, dd * ex, b * ey, e * ey, cc * ez, f * ez, rz, kind)
					end
					if s > 0.25 then
						at = now
						c[o + 5] = now
						if s > c[o + 10] then c[o + 10] = s end
					elseif at ~= 0 then
						local t = now - at
						if t > DRIP_T then
							at = 0
							c[o + 5], c[o + 6], c[o + 10] = 0, 0, 0
						else
							-- what runs off it in the first seconds: one of these parts is picked by its share
							local ends = area * (ENDS[kind] or 1)
							if t < 4.5 and s <= 0 then
								local more = ends * (exp(-t / POUR_T) + 0.22 * exp(-t / RUN_T))
								flow = flow + more
								if random() * flow < more then from = i end
							end
							local owed = c[o + 6] + ends * dt * (POUR * exp(-t / POUR_T) + RUN * exp(-t / RUN_T) + DRIP * (1 - t / DRIP_T))
							if owed > OWED then owed = OWED end
							while owed >= 1 do
								owed = owed - 1
								local on, _, _, _, px, py, pz = W.Runoff.Place(st, d, ms, i)
								if on then letGo(ent, st, plane, px, py, pz, vx, vy, vz + rise, t < 0.5 and 0.7 or 0.4, t < 0.6) end
							end
							c[o + 6] = owed
						end
					end
					if at ~= 0 then wet = wet + size end
					-- along the surface: what it pushes aside is thrown ahead and to the sides
					if s > 0.06 and s < 0.97 then
						local v2 = vx * vx + vy * vy
						if v2 > DRAG * DRAG then
							local width = area / max(sqrt(area), 1)
							local push = width * min(2 * rz * s, 12) * v2
							front, frontArea = front + push, frontArea + width * min(2 * rz * s, 12)
							fx, fy, fvx, fvy = fx + x * push, fy + y * push, fvx + vx * push, fvy + vy * push
							if one then
								-- (how far a thing reaches in its own axes, which it keeps: its first axis along x)
								boxX0, boxX1, boxY0, boxY1 = min(boxX0, cx - ex), max(boxX1, cx + ex), min(boxY0, cy - ey), max(boxY1, cy + ey)
							end
						end
					end
				end
			else
				-- thrown so fast that no sample saw it meet the surface: it did, on the way here
				local vx, vy, vz = st.vx or 0, st.vy or 0, st.vz or 0
				local back = min(max((z - h) / (abs(vz) > 1 and vz or 1), 0), 0.1)
				-- (lower than the water before: in it only where water is, not on a dry floor beside a tank)
				local out = through == 2 and (not st.edge or S.PlaneContains(plane, x - vx * back, y - vy * back))
				c[o + 5], c[o + 6], c[o + 7], c[o + 10] = (s > 0.25 or out) and now or 0, 0, 0, out and 1 or (s > 0.25 and s or 0)
				if s > 0.25 or out then wet = wet + size end
				local gate = 2 * rz * GATE > GATE_DEEP and GATE_DEEP / (2 * rz) or GATE
				if (through == 1 and s >= gate and vz < -SLAP) or (out and s < gate and vz > PULL) then
					local area = 4 * (abs(a * e - dd * b) * ex * ey + abs(b * f - e * cc) * ey * ez + abs(cc * dd - f * a) * ez * ex)
					event(through, i, x - vx * back, y - vy * back, vx, vy, vz, area, 1, a * ex, dd * ex, b * ey, e * ey, cc * ez, f * ez, rz, kind)
					if through == 1 then slaps, c[o + 7] = slaps + 1, now else pulls = pulls + 1 end
				end
			end
			c[o + 1], c[o + 2], c[o + 3], c[o + 4], c[o + 8], c[o + 9] = s, x, y, z, rz, abs(a) * ex + abs(b) * ey + abs(cc) * ez
			-- (the body it goes on from was in the water with this part: W.SameBody)
			if st.was and c[o + 5] == 0 and st.was.n == n then
				c[o + 5] = st.was[i]
				if c[o + 5] ~= 0 then wet = wet + size end
			end
		end
	end
	st.was = nil
	if whole <= 0 then return moved end
	st.share, st.soaked = under / whole, wet / whole
	if under > 0 then
		if not st.inWater then
			st.inWater, st.inSince = true, now
			W.Things.Add(ent)
			if not afresh and plane then C.Tell(ent, "in", st.x or 0, st.y or 0, h, -down, whole) if not st.c then return moved end end
		end
		st.wetAt = now
	elseif st.inWater then
		st.inWater = false
		if not afresh and st.lastPlane then C.Tell(ent, "out", st.x or 0, st.y or 0, st.lastPlane.z, up, whole) if not st.c then return moved end end
	end
	if wet > 0 and under == 0 and W.Prints then W.Prints.Walk(ent, st, d, ms, now) elseif under > 0 then st.steps = 0 end
	-- (who drips is looked after also above the water; what has gone under does not drip, and is left alone when it sinks)
	st.dripping = wet > 0 and st.share <= 0.25
	st.flow = flow -- (how much runs off it: how loud that is, cl_sounds.lua)
	if not afresh and (flow > 1 or (st.runs and #st.runs > 0)) then W.Runoff.Step(ent, st, plane, d, ms, from, flow, now, dt) end
	if not plane then return moved end
	if C.count > 0 then
		C.Resolve(ent, st, plane, slaps, pulls, now)
		if not st.c then return moved end -- (a listener of the hook removed it)
	end
	if front > 0 then
		-- half its length and width as it moves: spray leaves a thing at its bow, not in its middle
		local along, side
		if one and boxX1 > boxX0 then
			local v = sqrt(fvx * fvx + fvy * fvy)
			local ux, uy, hx, hy = fvx / v, fvy / v, (boxX1 - boxX0) * 0.5, (boxY1 - boxY0) * 0.5
			local mx, my = (boxX0 + boxX1) * 0.5, (boxY0 + boxY1) * 0.5
			fx, fy = (a * mx + b * my + tx) * front, (dd * mx + e * my + ty) * front
			along = abs(a * ux + dd * uy) * hx + abs(b * ux + e * uy) * hy
			side = abs(dd * ux - a * uy) * hx + abs(e * ux - b * uy) * hy
		end
		W.Splash.Drag(ent, st, plane, fx / front, fy / front, fvx / front, fvy / front, frontArea, dt, now, along, side)
	end
	-- the head goes under, and comes up again
	if headShare then
		if headShare > 0.85 and not st.head then
			st.head, st.headAt = true, now
			if not afresh then C.Head(ent, st, plane, true, 0, now) end
		elseif headShare < 0.45 and st.head then
			st.head = false
			C.Head(ent, st, plane, false, now - (st.headAt or now), now)
		end
	end
	return moved
end

-- A body that lies still keeps dripping, a few times a second and without asking the engine anything.
function C.Rest(ent, st, d, ms, now)
	if st.dripping and now - (st.ct or 0) >= 0.12 and #ms > 0 then C.Step(ent, st, d, ms, now) end
end

-- The parts that met the water in this sample, put together: what they weigh and how fast they
-- were, for the waves, the splash and the sound.
local H = {}
C.hit = H
function C.Resolve(ent, st, plane, slaps, pulls, now)
	local B = W.Bodies
	for what = 1, 2 do
		local count = what == 1 and slaps or pulls
		if count > 0 then
			local A, x, y, vx, vy, vz, flat, rz, light, first = 0, 0, 0, 0, 0, 0, 0, 0, 0, nil
			for p = 0, (C.count - 1) * STRIDE, STRIDE do
				if E[p + 1] == what then
					local area = E[p + 8]
					A = A + area
					x, y = x + E[p + 3] * area, y + E[p + 4] * area
					vx, vy, vz = vx + E[p + 5] * area, vy + E[p + 6] * area, vz + E[p + 7] * area
					-- lying flat on the water or standing in it: how thick the part is against its plan
					flat = flat + min(max(1.25 - E[p + 16] / (0.6 * sqrt(max(area, 1))), 0), 1) * area
					rz = max(rz, E[p + 16])
					if E[p + 17] == B.FOOT or E[p + 17] == B.HAND then light = light + area end
					first = first or p
				end
			end
			if A > 0 then
				local i = 1 / A
				H.ent, H.st, H.plane, H.count, H.area, H.now = ent, st, plane, count, A, now
				H.x, H.y, H.vx, H.vy, H.speed = x * i, y * i, vx * i, vy * i, abs(vz * i)
				H.flat, H.tall, H.light = flat * i, rz, light * i
				H.part, H.kind, H.thing = E[first + 2], E[first + 17], st.thing
				if S.PlaneContains(plane, H.x, H.y) then
					if what == 1 then
						W.Ripples.Hit(H, E, C.count, STRIDE)
						W.Splash.Hit(H, E, C.count, STRIDE)
						if W.Sounds then W.Sounds.Hit(H) end
						if C.listeners then
							C.Tell(ent, "slap", H.x, H.y, plane.z, H.speed, A, count == 1 and H.part or 0)
						end
					else
						W.Ripples.Pull(H, E, C.count, STRIDE)
						W.Splash.Pull(H, E, C.count, STRIDE)
						if W.Sounds then W.Sounds.Pull(H) end
						if C.listeners then
							C.Tell(ent, "pull", H.x, H.y, plane.z, H.speed, A, count == 1 and H.part or 0)
						end
					end
				end
				H.ent, H.st = nil, nil
			end
		end
	end
end

-- Where the head of a body is: x, y, z, or nil.
function C.HeadAt(st)
	local d, c = W.Bodies.data[st.name], st.c
	local kinds = d and d.kinds
	for i = 1, c and kinds and #kinds or 0 do
		local o = (i - 1) * K
		if kinds[i] == 3 and c[o + 2] then return c[o + 2], c[o + 3], c[o + 4] end
	end
end

-- The head went under, or came up after `seconds`.
function C.Head(ent, st, plane, under, seconds, now)
	local x, y = C.HeadAt(st)
	x, y = x or 0, y or 0
	if W.Under then W.Under.Head(ent, st, plane, under, seconds, x, y, now) end
	if W.Sounds then W.Sounds.Head(ent, st, plane, under, seconds, x, y, now) end
	C.Tell(ent, under and "under" or "up", x, y, plane.z, seconds, 0)
end

---------------------------------------------------------------- how wet somebody is

local WET_FULL = 1 / 30    -- of the time it takes to dry (W.WetSeconds): so long after leaving the water a body is as wet as in it

-- How wet something is that was in the water `t` seconds ago, 1 to 0, when it takes `dry` seconds to dry.
local function damp(t, dry) return min(max(1 - (t - WET_FULL * dry) / dry, 0), 1) end

-- How wet an entity is, for others (the Model Hotloader's characters, the blood, sounds): nil when it is
-- dry and out of the water, and for everybody where the player has wetness switched off. The table belongs to RTX Water and
-- is filled again at each call.
--   amount  0..1: 1 in the water and shortly after, falling to 0 while it dries
--   share   0..1: how much of it is under water now
--   line    the height of the water while a part is in it
--   head    true while the head is under
--   since   CurTime() of the last moment a part was under water
--   parts   a share a hitbox, 0 dry to 1 (just) in the water;  bones  the bone each hangs on
--   high    how high up the body got wet: a bone, and a point in that bone's space
function W.Wet(ent)
	local st = W.Ripples and W.Ripples.tracked[ent]
	local w = st and st.wetTable or (W.Contacts.left and W.Contacts.left[ent])
	if W.Share("wet") <= 0 then return nil end
	local now, dry = CurTime(), W.WetSeconds()
	if not st then
		-- no longer near water: it dries on where it goes
		if not w then return nil end
		w.amount = damp(now - w.since, dry)
		if w.amount <= 0 then
			W.Contacts.left[ent] = nil
			return nil
		end
		w.share, w.line, w.head = 0, nil, false
		return w
	end
	local at = st.wetAt
	-- (one that lies still, or has sunk, is not sampled: it is in the water as long as it is where it was)
	if at and st.inWater and st.lastPlane and st.z and st.z - 16 * (st.size or 1) < st.lastPlane.z then
		at = now
		st.wetAt = now
	end
	if not at or damp(now - at, dry) <= 0 then return nil end
	if not w then
		w = { parts = {}, high = {} }
		st.wetTable = w
	end
	w.amount = damp(now - at, dry)
	w.share, w.head, w.since = st.share or 0, st.head == true, at
	w.line = (w.share > 0 and st.plane) and st.plane.z + (st.level or 0) or nil
	local d, c = W.Bodies.data[st.name], st.c
	if d and c then
		w.bones = d.bones
		for i = 1, d.n do
			local t = c[(i - 1) * K + 5]
			w.parts[i] = t and t ~= 0 and damp(now - t, dry) or 0
		end
	end
	return w
end

-- A body goes out of sight of the water while it is wet: remembered until it is dry. (Who has died begins the next life dry.)
function C.Leave(ent, st)
	if st and st.wetAt and IsValid(ent) and not (ent:IsPlayer() and not ent:Alive()) and W.Wet(ent) then
		C.left = C.left or setmetatable({}, { __mode = "k" })
		C.left[ent] = st.wetTable
	end
end

-- What is kept of a body (st) goes on from what is remembered of it, or of the one it was before (W.SameBody).
function C.GoOn(st, left)
	st.wetAt, st.wetTable, st.was = max(st.wetAt or 0, left.since), left, left.was
	if left.was then st.dripping, st.ct, st.lastPlane = left.dripping, CurTime(), st.lastPlane or left.plane end
end

-- For others: the entity `new` goes on where `old` was, somebody who becomes a ragdoll for instance: as wet, and dripping as before.
-- (To be told while both are there.)
function W.SameBody(old, new)
	if not IsValid(new) or new == old then return end
	if W.Under then W.Under.SameBody(old, new) end
	W.Things.SameBody(old, new)
	local a, b = W.Ripples.tracked[old], W.Ripples.tracked[new]
	local w = W.Wet(old)
	if not w then return end
	local on = { parts = {}, high = {}, bones = w.bones, amount = w.amount, since = w.since, share = 0, head = false }
	for i = 1, #w.parts do on.parts[i] = w.parts[i] end
	-- when each part was in the water last, for what still runs off it (the same parts, or it is not told)
	if a and a.c and a.cn then
		on.was, on.dripping, on.plane = { n = a.cn }, a.dripping, a.lastPlane
		for i = 1, a.cn do on.was[i] = a.c[(i - 1) * K + 5] or 0 end
	end
	if b then C.GoOn(b, on) else
		C.left = C.left or setmetatable({}, { __mode = "k" })
		C.left[new] = on
	end
end

-- The water's height at (x, y) near z: its rest height, with the native core's waves when it can say; nil
-- where there is no water within `within` units (400).
function W.Level(x, y, z, within)
	within = within or 400
	local best
	for _, plane in ipairs(S.planes) do
		local d = abs(plane.z - z)
		if d < within and (not best or d < abs(best.z - z)) and S.PlaneContains(plane, x, y) then best = plane end
	end
	if not best then return nil end
	return best.z + (W.Ripples.Height and W.Ripples.Height(best, x, y) or 0), best
end
