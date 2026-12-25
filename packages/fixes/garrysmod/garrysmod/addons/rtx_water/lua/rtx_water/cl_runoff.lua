-- RTX Water, what runs off somebody who comes out of the water: it gathers at the lowest points, fingertips,
-- elbows, a hem, a chin, and lets go there in thin strings of clear water that break into beads a hand's breadth further
-- down. Many in the first second, a few after two; after four there are only drops (cl_contacts.lua's drips).
--
-- This file picks those places and says, sample by sample, where they are: a string hangs on the body wherever it
-- goes. How the water falls from there, thins and breaks is the native core's (source/rtx_water/runoff.h).

local W = RTXWater
local S = W.Surface
local F = W.Runoff or {}
W.Runoff = F

local abs, min, max, sqrt, random = math.abs, math.min, math.max, math.sqrt, math.random

local STRINGS = 26         -- of one body at once at most
local PER_FLOW = 1.4       -- strings a sqrt(unit^2) of what has just come out
local NEVER = -1e6

F.id = F.id or 0

local trace, result = { mask = MASK_SOLID_BRUSHONLY }, {}
trace.output = result
local from, to = Vector(), Vector()

-- The floor under a point that is not over water, or NEVER.
local function floorAt(x, y, z)
	from:SetUnpacked(x, y, z)
	to:SetUnpacked(x, y, z - 220)
	trace.start, trace.endpos = from, to
	util.TraceLine(trace)
	return result.Hit and not result.StartSolid and result.HitPos.z or NEVER
end

F.Floor = floorAt

-- The number of a new string.
function F.Id()
	F.id = F.id % 8388608 + 1
	return F.id
end

-- A point on the underside of a part, in its box's space: each axis of the box turned down, the steepest all the way.
local function lowest(d, i, g, j, k)
	local q = (i - 1) * 6
	local ex, ey, ez = d.flat[q + 4], d.flat[q + 5], d.flat[q + 6]
	local dx, dy, dz = abs(g) * ex, abs(j) * ey, abs(k) * ez
	local px = abs(g) > 0.3 and ex or ex * (2 * random() - 1)
	local py = abs(j) > 0.3 and ey or ey * (2 * random() - 1)
	local pz = abs(k) > 0.3 and ez or ez * (2 * random() - 1)
	if dx >= dy and dx >= dz then px = ex elseif dy >= dz then py = ey else pz = ez end
	if g > 0 then px = -px end
	if j > 0 then py = -py end
	if k > 0 then pz = -pz end
	return d.flat[q + 1] + px, d.flat[q + 2] + py, d.flat[q + 3] + pz
end

-- Where water that is on part i lets go of the body: at the lowest points of that part, or of one further down that it runs on to:
-- who hangs or stands upright sheds it at the feet and the fingertips. Returns that part, the place in its box's space and in the world.
local HOPS = 6
function F.Place(st, d, ms, i)
	local c, K = st.c, W.Contacts.FIELDS
	local lx, ly, lz, x, y, z
	local a, b, cc, tx, dd, e, f, ty, g, j, k, tz
	for hop = 1, HOPS do
		local m = ms[i] or ms[1]
		if not m then return end
		a, b, cc, tx, dd, e, f, ty, g, j, k, tz = m:Unpack()
		lx, ly, lz = lowest(d, i, g, j, k)
		x, y, z = a * lx + b * ly + cc * lz + tx, dd * lx + e * ly + f * lz + ty, g * lx + j * ly + k * lz + tz
		local on
		if hop < HOPS and random() < 0.9 then
			local n = d.n
			local at = random(0, n - 1)
			for q = 1, n do
				local p = (at + q) % n + 1
				local o = (p - 1) * K
				local px, py, pz, rz = c[o + 2], c[o + 3], c[o + 4], c[o + 8] or 0
				if p ~= i and px and (px - x) ^ 2 + (py - y) ^ 2 < 64 and pz < z and pz + rz > z - 4 then
					on = p
					break
				end
			end
		end
		if not on then break end
		i = on
	end
	-- (a body's boxes are a little larger than what one sees, and a hand's holds its curled fingers: a string that began on the
	-- box would hang beside them in the air. It begins inside, where it is covered.)
	if d.kinds then
		local s, q = d.kinds[i] == W.Bodies.HAND and 0.6 or 0.9, (i - 1) * 6
		lx, ly, lz = d.flat[q + 1] + (lx - d.flat[q + 1]) * s, d.flat[q + 2] + (ly - d.flat[q + 2]) * s, d.flat[q + 3] + (lz - d.flat[q + 3]) * s
		x, y, z = a * lx + b * ly + cc * lz + tx, dd * lx + e * ly + f * lz + ty, g * lx + j * ly + k * lz + tz
	end
	return i, lx, ly, lz, x, y, z
end

-- A string begins on part i, or on one further down that the water runs on to.
local function begin(ent, st, plane, d, ms, part, flow, now)
	local i, lx, ly, lz, x, y, z = F.Place(st, d, ms, part)
	if not i then return end
	-- (lifted high it is no longer at the water, and still over it)
	local water = plane or st.lastPlane
	local over = water ~= nil and z > water.z and S.PlaneContains(water, x, y)
	-- (nor on land that lies lower than the water)
	if water and z < water.z + (over and st.level or 0) + 1.5 then return end
	local runs = st.runs
	if not runs then
		runs = {}
		st.runs = runs
	end
	local r = { part = i, lx = lx, ly = ly, lz = lz, x = x, y = y, z = z }
	r.id = F.Id()
	r.till = now + 0.25 + 0.85 * random()
	r.began = now
	r.r = 0.13 + 0.15 * min(flow / 350, 1) * random() + 0.06 * random()
	r.floor = over and NEVER or floorAt(x, y, z)
	runs[#runs + 1] = r
	if not over and W.Prints then W.Prints.Drop(ent, st, x, y, z, 0.8) end
end

-- One sample of a body that is wet: part (one of its parts that let go, picked by its share), flow (units^2 that let go now,
-- the fresher out of the water the more), dt since the last sample.
function F.Step(ent, st, plane, d, ms, part, flow, now, dt)
	local runs = st.runs
	local n = runs and #runs or 0
	if not W.Splash.core or not W.Splash.enabled or W.Share("drips") <= 0 then
		if n > 0 then st.runs = nil end
		return
	end
	-- as many as there is water for, one after the other
	if part > 0 then
		local want = min(PER_FLOW * sqrt(flow), STRINGS)
		st.runOwed = min((st.runOwed or 0) + max(want - n, 0) * dt * 9, 4)
		while st.runOwed >= 1 do
			st.runOwed = st.runOwed - 1
			begin(ent, st, plane, d, ms, part, flow, now)
		end
		runs = st.runs
		n = runs and #runs or 0
	end
	local to_ = plane or st.lastPlane
	if n == 0 or not to_ then return end
	local level = plane and plane.z + (st.level or 0) or -1e9
	for i = n, 1, -1 do
		local r = runs[i]
		local m = ms[r.part] or ms[1]
		local a, b, cc, tx, dd, e, f, ty, g, j, k, tz = m:Unpack()
		local x, y, z = a * r.lx + b * r.ly + cc * r.lz + tx, dd * r.lx + e * r.ly + f * r.lz + ty, g * r.lx + j * r.ly + k * r.lz + tz
		local inv = 1 / max(dt, 1e-3)
		local vx, vy, vz = (x - r.x) * inv, (y - r.y) * inv, (z - r.z) * inv
		r.x, r.y, r.z = x, y, z
		if now >= r.till or now < r.began or z < level + 1 then
			runs[i] = runs[n]
			runs[n] = nil
			n = n - 1
		elseif vx * vx + vy * vy + vz * vz < 4e6 then
			-- it begins and ends thin
			local thick = min((now - r.began) * 12 + 0.3, 1) * min((r.till - now) * 5 + 0.25, 1)
			W.Splash.Run(to_, r.id, x, y, z, vx, vy, vz, r.r * thick, r.floor)
		end
	end
end
