-- RTX Water, wet things: a crate that floated shines up to where the water stood, drips, and dries; so do barrels, planks, the
-- game's own characters and their bodies, part by part; and what stands beside a splash is wet on the side it came from. (The
-- Model Hotloader's characters get wet by themselves.)
--
-- The renderer does it with a few numbers a thing and a few places on it (rtxwet_State and rtxwet_Zone, version 2 of
-- rtx_wet_api.h), which the native core passes on (RTXWaterNative.Wet). It finds the thing by a ball: whatever has its
-- middle in the ball and is no larger than it gets wet.
--
--   A thing has the water's line, in its own axes, which goes with it when it is lifted or turned; and up to SPOTS places
--   where water landed on it: a ball at the side the splash came from, which wets only what faces that way.
--   A body has a zone for each of its parts, in the world, renewed while it moves: how much of that part was under water,
--   from which end, and how long ago. Those of somebody who walks or drives end at the part's own size, so that a crate
--   which somebody wet passes stays dry.
--
-- What is said is how wet something is, 1 to 0, falling evenly while it dries; how that looks, how strong and how dark is the
-- renderer's and the player's (cl_options.lua: rtx_water_wet, rtx_water_wet_seconds). At 0 everything is dry at once and
-- nothing of this runs.
--
-- All wet things at once in every call; what is not in it any more is dry. A call is made when one of them is somewhere
-- else than the renderer was told, otherwise five times a second, and nothing while nothing is wet.

local W = RTXWater
local H = W.Things or {}
W.Things = H

local min, max, sqrt, abs = math.min, math.max, math.sqrt, math.abs

local MOST = 32            -- things at once (the core's limit)
local BODIES = 12          -- bodies among them that are told part by part; the others all over
local NUMBERS = 19         -- of each: rtxwet_State with its place first
local ZONE = 17            -- ... and of each zone
local ZONES, ZONES_ALL = 16, 256 -- zones of a thing and of a call
local SPOTS = 4            -- places of a thing where water landed
local PART, SPOT = 0, 1    -- zones: all of a body between them; a place that ends at its radius
local FAR = 2200           -- units from the eye up to which a thing is looked after
local SMALLEST = 5         -- units: half the diagonal of the smallest thing worth a place ...
local LARGEST = 80         -- ... and of the largest
-- (these times for somebody who left rtx_water_wet_seconds at 90; the others have theirs in proportion, H.slow)
local FLOW = 10            -- s until nothing runs down it any more
local SINK = 0.5           -- units a second by which what floats dries from above
local OVER = 8             -- units over its top up to which the line stands on what was wholly under
local COMES = 0.3          -- s in which water spreads that lands on something or in which a part goes in
local CALM, QUICK = 0.2, 0.03 -- s between two looks at everything; while water spreads
local HAIR = 0.03          -- units the renderer may be wrong about a thing's rim (the threads of water are 0.2 wide)
local LIVELY = 0.3         -- s after a body moved last during which all of its parts are asked for in every frame
local NEVER = -1e6

-- What it is made of, as the renderer calls it, and how long that takes to dry.
local CLOTH, HARD, RAW = 2, 4, 5
local DRIES = { [CLOTH] = 60, [HARD] = 30, [RAW] = 90 }

H.list = H.list or {}      -- entity -> what is kept of it
H.order = H.order or {}
H.places = H.places or {}
H.count = H.count or 0     -- things in the last call
H.zones = H.zones or 0     -- ... and zones
H.slow = H.slow or 1       -- how much longer than made something stays wet
H.amount = H.amount or 1   -- what every amount is multiplied by
local SEND, PLACE = {}, {}

-- By the first word of its surface property ("wood_crate", "metal_barrel", "cardboard"); what is not here soaks: wood, paper, stone.
local OF = { default = HARD, metal = HARD, plastic = HARD, glass = HARD, rubber = HARD, porcelain = HARD, tile = HARD, canister = HARD, chain = HARD, ice = HARD,
	computer = HARD, popcan = HARD, slipperymetal = HARD, solidmetal = HARD, paintcan = HARD, weapon = HARD, item = HARD, watermelon = HARD,
	carpet = CLOTH, cloth = CLOTH, foliage = CLOTH, grass = CLOTH, flesh = CLOTH, player = CLOTH }
local function stuff(ent)
	local prop = string.lower(ent:GetBoneSurfaceProp(0) or "")
	return OF[prop:match("^%a+") or "default"] or ((prop:find("metal", 1, true) or prop:find("plastic", 1, true)) and HARD) or RAW
end

local function leave(i)
	local r = H.order[i]
	H.list[r.ent], H.places[r.place] = nil, nil
	H.order[i] = H.order[#H.order]
	H.order[#H.order] = nil
end

-- All places taken: the one that is nearest to dry goes, if it is well on its way.
local function makeRoom()
	local now, driest, at = CurTime(), 0.4, nil
	for i = 1, #H.order do
		local r = H.order[i]
		local gone = r.outAt and (now - max(r.outAt, r.landedAt or 0)) / (r.dries * H.slow) or 0
		if gone > driest then driest, at = gone, i end
	end
	if not at then
		-- (nobody dries: one that is too far away to be looked after)
		local eye, far = EyePos(), FAR * FAR
		for i = 1, #H.order do
			local r = H.order[i]
			local d = r.x and (r.x - eye.x) ^ 2 + (r.y - eye.y) ^ 2 + (r.z - eye.z) ^ 2 or 0
			if d > far then far, at = d, i end
		end
		H.wanted = true
	end
	if at then leave(at) end
	return at ~= nil
end

-- There is room again for somebody who found none, or lost his place while he was far away: whoever is in the water is asked anew.
local function askAgain()
	H.wanted = nil
	for ent, st in pairs(W.Ripples.tracked) do
		if #H.order >= MOST then
			H.wanted = true -- (others still wait)
			return
		end
		if st.inWater and not H.list[ent] and IsValid(ent) then H.Add(ent) end
	end
end

-- A body meets the water (cl_contacts.lua), or water lands on it (H.Splash). Returns what is kept of it, or nil.
function H.Add(ent)
	local r = H.list[ent]
	if r or H.off or W.Share("wet") <= 0 or not RTXWaterNative or not RTXWaterNative.Wet then return r end
	if ent:IsVehicle() or (mmdhl and mmdhl.IsMMD and mmdhl.IsMMD(ent)) then return end
	local body, walks = W.Bodies.Animated(ent), not ent:IsRagdoll()
	-- (who walks about is told by places on him or not at all: by a ball alone he would wet what he passes)
	if body and walks and (tonumber(RTXWaterNative.Can and RTXWaterNative.Can.Wet) or 0) < 2 then return end
	-- its box: the middle and half its length, width and height, in its own axes
	local p, q = ent:OBBMins(), ent:OBBMaxs()
	local ex, ey, ez = (q.x - p.x) * 0.5, (q.y - p.y) * 0.5, (q.z - p.z) * 0.5
	local radius = sqrt(ex * ex + ey * ey + ez * ez)
	if not body and (radius < SMALLEST or radius > LARGEST) then return end
	if #H.order >= MOST and not makeRoom() then return end
	local place = 1
	while H.places[place] do place = place + 1 end
	local of = body and CLOTH or stuff(ent)
	r = { ent = ent, body = body, walks = walks, place = place, seed = max(ent:EntIndex(), 0) % 4096 + 1, of = of, dries = DRIES[of], radius = radius,
		mx = (p.x + q.x) * 0.5, my = (p.y + q.y) * 0.5, mz = (p.z + q.z) * 0.5, ex = max(ex, 0.1), ey = max(ey, 0.1), ez = max(ez, 0.1),
		line = NEVER, bare = 0, flow = 0, ux = 0, uy = 0, uz = 1, dipped = { NEVER, NEVER, NEVER, NEVER, NEVER, NEVER, NEVER, NEVER }, spots = {}, parts = {} }
	H.list[ent], H.places[place], H.order[#H.order + 1] = r, r, r
	H.nextAt = nil
	hook.Add("Think", "RTXWater_Wet", H.Think)
	return r
end

-- `new` goes on where the body `old` was: as wet, part by part.
function H.SameBody(old, new)
	local a = H.list[old]
	local b = a and a.body and H.Add(new)
	if not b or not b.body then return end
	b.shape, b.parts, b.outAt, b.landedAt = a.shape, {}, a.outAt, a.landedAt
	-- (each its own: the first may be there for a while yet)
	for i = 1, #a.parts do
		local p, q = a.parts[i], {}
		for k, v in pairs(p) do q[k] = v end
		q.t0, q.zone = nil, nil
		b.parts[i] = q
	end
end

---------------------------------------------------------------- where it is

-- Where a thing is now, into its record: its middle and its axes. Returns how far off the renderer is at its rim, in units.
local function place(r)
	local m = r.ent:GetWorldTransformMatrix()
	if not m then return 0 end
	local a, b, c, x, d, e, f, y, g, j, k, z = m:Unpack()
	local mx, my, mz = r.mx, r.my, r.mz
	x, y, z = x + a * mx + b * my + c * mz, y + d * mx + e * my + f * mz, z + g * mx + j * my + k * mz
	r.x, r.y, r.z, r.a, r.b, r.c, r.d, r.e, r.f, r.g, r.j, r.k = x, y, z, a, b, c, d, e, f, g, j, k
	if not r.tx then return 1e9 end
	return max(abs(x - r.tx), abs(y - r.ty), abs(z - r.tz)) + r.radius * max(abs(a - r.ta), abs(d - r.td), abs(g - r.tg), abs(j - r.tj), abs(k - r.tk))
end

-- The parts of a body, each a capsule along the longest side of its hitbox, the largest ZONES of them. Kept with the shape.
local function capsules(d)
	if d.capsules then return d.capsules end
	local list = {}
	for i = 1, d.n do
		local q = (i - 1) * 6
		local cx, cy, cz, ex, ey, ez = d.flat[q + 1], d.flat[q + 2], d.flat[q + 3], d.flat[q + 4], d.flat[q + 5], d.flat[q + 6]
		local along = ex >= ey and ex >= ez and 1 or (ey >= ez and 2 or 3)
		local wide = along == 1 and sqrt(ey * ez) or (along == 2 and sqrt(ex * ez) or sqrt(ex * ey))
		local half = max((along == 1 and ex or along == 2 and ey or ez) - wide * 0.7, 0)
		local lx, ly, lz = along == 1 and half or 0, along == 2 and half or 0, along == 3 and half or 0
		list[i] = { part = i, bone = d.bones and d.bones[i] or 0, size = ex * ey * ez, wide = wide, long = 2 * half,
			ax = cx - lx, ay = cy - ly, az = cz - lz, bx = cx + lx, by = cy + ly, bz = cz + lz }
	end
	table.sort(list, function(p, q) return p.size > q.size or p.size == q.size and p.part < q.part end)
	for i = #list, ZONES + 1, -1 do list[i] = nil end
	d.capsules = list
	return list
end

-- The same for part p of a body.
local function placePart(ent, p)
	local s = p.cap
	local m = ent:GetBoneMatrix(s.bone)
	if not m then return 0 end
	local a, b, c, x, d, e, f, y, g, j, k, z = m:Unpack()
	p.x0, p.y0, p.z0 = a * s.ax + b * s.ay + c * s.az + x, d * s.ax + e * s.ay + f * s.az + y, g * s.ax + j * s.ay + k * s.az + z
	p.x1, p.y1, p.z1 = a * s.bx + b * s.by + c * s.bz + x, d * s.bx + e * s.by + f * s.bz + y, g * s.bx + j * s.by + k * s.bz + z
	-- (the side that is wet, turned with the bone)
	if p.sx then p.wx, p.wy, p.wz = a * p.sx + b * p.sy + c * p.sz, d * p.sx + e * p.sy + f * p.sz, g * p.sx + j * p.sy + k * p.sz end
	return p.t0 and max(abs(p.x0 - p.t0), abs(p.y0 - p.t1), abs(p.z0 - p.t2), abs(p.x1 - p.t3), abs(p.y1 - p.t4), abs(p.z1 - p.t5)) or 1e9
end

-- A body's hips, and then its parts: all of them while it moves; of one that lies still two in turn, which find out when it stirs.
local function placeBody(r, now, all)
	local ent = r.ent
	local m = ent:GetBoneMatrix(0)
	if not m then return 0 end
	local a, b, c, x, d, e, f, y, g, j, k, z = m:Unpack()
	r.x, r.y, r.z, r.a, r.b, r.c, r.d, r.e, r.f, r.g, r.j, r.k = x, y, z, a, b, c, d, e, f, g, j, k
	local off, n = r.tx and max(abs(x - r.tx), abs(y - r.ty), abs(z - r.tz)) or 1e9, #r.parts
	if not all and off <= HAIR and now - (r.movedAt or -9) > LIVELY and n > 0 then
		for _ = 1, 2 do
			r.turn = (r.turn or 0) % n + 1
			off = max(off, placePart(ent, r.parts[r.turn]))
		end
		if off <= HAIR then return off end
	end
	for i = 1, n do off = max(off, placePart(ent, r.parts[i])) end
	if off > HAIR then r.movedAt = now end
	return off
end

---------------------------------------------------------------- how wet it is

-- In the water, `level` over its middle: up to where it is wet, along what is up now, in its own axes. That is the water's
-- height, or higher: it stood higher a moment ago (what floats dries from above), or a corner comes up that was under
-- (a barrel that rolls gets wet all round).
local function soak(r, level, now)
	local passed = min(max(now - (r.soakedAt or now), 0), 1) / H.slow
	local x, y, z, dipped = r.g * r.ex, r.j * r.ey, r.k * r.ez, r.dipped
	-- (it was out of the water and has begun to dry: what is wet now is what is in it now)
	if r.back then
		r.line, r.back = NEVER, nil
		for i = 1, 8 do dipped[i] = NEVER end
	end
	local line, top = max(level, r.line - SINK * passed), 0
	for i = 1, 8 do
		local s = (i > 4 and x or -x) + (i % 4 > 1 and y or -y) + (i % 2 == 0 and z or -z)
		if s < level then dipped[i] = now end
		line, top = max(line, s - SINK * (now - dipped[i]) / H.slow), max(top, s)
	end
	line = min(line, top + OVER)
	-- What has just come out of the water runs, what has been out for a while does not: the mean of all that is out and wet.
	local bare = max(line - level, 0)
	local flow = max(r.flow - passed / FLOW, 0)
	if bare > r.bare then flow = flow + (1 - flow) * (bare - r.bare) / bare end
	r.line, r.bare, r.flow, r.soakedAt = line, bare, flow, now
	r.ux, r.uy, r.uz = r.g, r.j, r.k
end

-- The side of a part that faces the way (x, y, z) in the world, kept in the axes of its bone.
local function side(r, p, x, y, z)
	local m = r.ent:GetBoneMatrix(p.cap.bone)
	if not m then return end
	local a, b, c, _, d, e, f, _, g, j, k = m:Unpack()
	p.sx, p.sy, p.sz = a * x + d * y + g * z, b * x + e * y + j * z, c * x + f * y + k * z
	p.wx, p.wy, p.wz = x, y, z
end

-- The parts of a body, by what cl_contacts.lua keeps of each: when it was under water last, and how much of its height.
local function soakBody(r, st, now)
	local d = st and st.name and W.Bodies.data[st.name]
	if d and d.n and r.shape ~= d then
		r.shape, r.parts = d, {}
		for i, s in ipairs(capsules(d)) do r.parts[i] = { cap = s, amount = 0, from = 0, to = 1 } end
		placeBody(r, now, true)
	end
	local c, K = st and st.cn == (d and d.n) and st.c, W.Contacts.FIELDS
	for i = 1, c and #r.parts or 0 do
		local p = r.parts[i]
		local o = (p.cap.part - 1) * K
		local share, at = c[o + 10], c[o + 5]
		if at and at ~= 0 then
			-- (who lies still in the water is not sampled: what was under then is under now)
			if st.inWater and at >= (st.ct or 0) - 0.05 then at = now end
			if at ~= p.at then
				-- Wet up to `share` of its height: from its lower end when it stands, on its lower side when it lies.
				local rises = p.x0 and p.cap.long > 1 and (p.z1 - p.z0) / p.cap.long or 0
				local stands = abs(rises) > 0.4
				local from, to = stands and rises < 0 and share < 0.97 and 1 - share or 0, stands and rises > 0 and share < 0.97 and share or 1
				if p.amount <= 0.05 or p.landed and not p.at then
					p.from, p.to, p.sx = from, to, nil
					if not stands and share < 0.97 then side(r, p, 0, 0, share - 1) end
				else
					p.from, p.to = min(p.from, from), max(p.to, to)
					if share >= 0.97 then p.sx = nil end
				end
				p.at = at
			end
		end
	end
end

-- What is left of the water that landed at a place `t` seconds ago: it spreads within COMES, then dries evenly.
local function left(base, amount, t, dries)
	if t < COMES then return base + (amount - base) * max(t, 0) / COMES end
	return amount * max(1 - (t - COMES) / (dries * H.slow), 0)
end

-- Water lands on it from (x, y, z), `top` high and `reach` wide (cl_reach.lua): amount 0 to 1 of it.
function H.Splash(ent, x, y, z, reach, top, amount)
	if (tonumber(RTXWaterNative and RTXWaterNative.Can and RTXWaterNative.Can.Wet) or 0) < 2 or (amount < 0.08 and not H.list[ent]) then return end
	local r = H.Add(ent)
	if not r then return end
	local now = CurTime()
	r.landedAt, H.nextAt = now, nil
	if r.body then
		soakBody(r, W.Ripples.tracked[ent], now)
		placeBody(r, now, true)
		for i = 1, #r.parts do
			local p = r.parts[i]
			if p.x0 then
				local dx, dy, high = x - (p.x0 + p.x1) * 0.5, y - (p.y0 + p.y1) * 0.5, (p.z0 + p.z1) * 0.5 - z
				local out = reach > 0 and min((dx * dx + dy * dy) / (reach * reach), 1) or 0
				local much = high < top * (1 - out) and amount * (1 - 0.3 * out) or 0
				if much > p.amount + 0.02 then
					if p.amount <= 0.05 or p.landed and not p.at then
						-- the side that faces the splash, and some of what looks up; one that is wet on another side already: both, each
						-- by how wet it is (from opposite sides: all around)
						local l = 0.85 / max(sqrt(dx * dx + dy * dy), 1e-3)
						local wx, wy, wz = dx * l, dy * l, 0.4
						if p.sx and p.amount > 0.05 then
							local a = p.amount / (p.amount + much)
							wx, wy, wz = p.wx * a + wx * (1 - a), p.wy * a + wy * (1 - a), p.wz * a + wz * (1 - a)
						end
						side(r, p, wx, wy, wz)
						p.from, p.to = 0, 1
					end
					p.base, p.landed, p.landedAt = p.amount, much, now
				end
			end
		end
		return
	end
	place(r)
	if not r.x then return end
	-- where on its box: the place that faces where the water comes down from, in its own axes; and that direction
	local dx, dy = x - r.x, y - r.y
	local far = sqrt(dx * dx + dy * dy)
	local dz = min(z + top * 0.4 - r.z, far)
	local l = 1 / max(sqrt(far * far + dz * dz), 1e-3)
	dx, dy, dz = dx * l, dy * l, dz * l + 0.25
	local sx, sy, sz = r.a * dx + r.d * dy + r.g * dz, r.b * dx + r.e * dy + r.j * dz, r.c * dx + r.f * dy + r.k * dz
	local s
	for i = 1, #r.spots do
		local o = r.spots[i]
		if o.sx * sx + o.sy * sy + o.sz * sz > 0.75 then s = o break end
	end
	local before = s and left(s.base, s.amount, now - s.t0, r.dries) or 0
	if not s then
		s = #r.spots < SPOTS and {} or table.remove(r.spots, 1)
		r.spots[#r.spots + 1] = s
	end
	local edge = 1 / max(abs(sx) / r.ex, abs(sy) / r.ey, abs(sz) / r.ez, 1e-3)
	s.x, s.y, s.z, s.sx, s.sy, s.sz = sx * edge, sy * edge, sz * edge, sx, sy, sz
	-- (more of it on what is wet already makes it wetter)
	s.base, s.amount, s.t0 = before, min(max(before, amount) + 0.3 * min(before, amount), 1), now
	s.radius = r.radius * (0.55 + 0.6 * s.amount)
end

---------------------------------------------------------------- telling the renderer

-- The part of a thing's numbers that says where it is; its zones are places in the world, too.
local function where(r)
	local o = r.at * NUMBERS
	if r.body then
		SEND[o + 3], SEND[o + 4], SEND[o + 5] = r.cx, r.cy, r.cz
		SEND[o + 7], SEND[o + 8], SEND[o + 9], SEND[o + 10], SEND[o + 11], SEND[o + 12] = r.a, r.d, r.g, 0, 0, 1
		for i = 1, #r.parts do
			local p = r.parts[i]
			if p.x0 then
				if p.zone then
					local q = p.zone * ZONE
					PLACE[q + 3], PLACE[q + 4], PLACE[q + 5], PLACE[q + 6], PLACE[q + 7], PLACE[q + 8] = p.x0, p.y0, p.z0, p.x1, p.y1, p.z1
					if p.sx then PLACE[q + 15], PLACE[q + 16], PLACE[q + 17] = p.wx, p.wy, p.wz else PLACE[q + 15], PLACE[q + 16], PLACE[q + 17] = 0, 0, 0 end
				end
				p.t0, p.t1, p.t2, p.t3, p.t4, p.t5 = p.x0, p.y0, p.z0, p.x1, p.y1, p.z1
			end
		end
	else
		SEND[o + 3], SEND[o + 4], SEND[o + 5] = r.x, r.y, r.z
		-- The way it faces, which turns the water that runs: one of its axes that lies level. (So a barrel that rolls does not
		-- turn it round and round.)
		r.lies = abs(r.k) < (r.lies and 0.7 or 0.5)
		if r.lies then
			SEND[o + 7], SEND[o + 8], SEND[o + 9] = r.c, r.f, r.k
		else
			SEND[o + 7], SEND[o + 8], SEND[o + 9] = r.a, r.d, r.g
		end
		-- what was up then, turned with it
		local ux, uy, uz = r.ux, r.uy, r.uz
		SEND[o + 10], SEND[o + 11], SEND[o + 12] = r.a * ux + r.b * uy + r.c * uz, r.d * ux + r.e * uy + r.f * uz, r.g * ux + r.j * uy + r.k * uz
		for i = 1, #r.spots do
			local s = r.spots[i]
			if s.zone then
				local q = s.zone * ZONE
				local x, y, z = r.x + r.a * s.x + r.b * s.y + r.c * s.z, r.y + r.d * s.x + r.e * s.y + r.f * s.z, r.z + r.g * s.x + r.j * s.y + r.k * s.z
				PLACE[q + 3], PLACE[q + 4], PLACE[q + 5], PLACE[q + 6], PLACE[q + 7], PLACE[q + 8] = x, y, z, x, y, z
				PLACE[q + 15], PLACE[q + 16], PLACE[q + 17] = r.a * s.sx + r.b * s.sy + r.c * s.sz, r.d * s.sx + r.e * s.sy + r.f * s.sz, r.g * s.sx + r.j * s.sy + r.k * s.sz
			end
		end
	end
	r.tx, r.ty, r.tz, r.ta, r.td, r.tg, r.tj, r.tk = r.x, r.y, r.z, r.a, r.d, r.g, r.j, r.k
end

-- One more zone of the thing at `of`. Returns its number, or nil when there is no room.
local function zone(of, kind, radius, amount, flow, from, to, soft)
	local n = H.zones
	if n >= ZONES_ALL then return nil end
	H.zones = n + 1
	local q = n * ZONE
	PLACE[q + 1], PLACE[q + 2] = of, kind
	PLACE[q + 9], PLACE[q + 10], PLACE[q + 11], PLACE[q + 12], PLACE[q + 13], PLACE[q + 14] = radius, amount * H.amount, flow * H.amount, from, to, soft
	return n
end

-- The parts of a body, `passed` seconds after the last look. Returns how wet the wettest of them is, and all of them on the whole.
local function putBody(r, now, passed, told)
	local wettest, whole, dries, runs = 0, 0, r.dries * H.slow, FLOW * H.slow
	for i = 1, #r.parts do
		local p = r.parts[i]
		-- under water, or out of it for so long; and what landed on it: whichever is more
		local want = p.at and max(1 - max(now - p.at - 0.1, 0) / dries, 0) or 0
		if p.landed then
			want = max(want, left(p.base, p.landed, now - p.landedAt, r.dries))
			if now - p.landedAt < COMES then wettest, H.spreads = max(wettest, p.landed), true end
		end
		if want > p.amount + 0.001 then
			-- (at the first look that finds it wet it has only begun)
			p.amount = min(want, p.amount + (p.spreads and passed or QUICK) / COMES)
			p.spreads = p.amount < want
			H.spreads = H.spreads or p.spreads
		else
			p.amount, p.spreads = want, false
			if want <= 0 and not (p.landed and now - p.landedAt < COMES) then p.at, p.landed, p.sx = nil, nil, nil end
		end
		wettest, whole = max(wettest, p.amount, want), whole + p.amount * (p.to - p.from)
	end
	for i = 1, #r.parts do
		local p = r.parts[i]
		-- (somebody's parts share all of him out between them, the dry ones too; a walker's end at their own size)
		p.zone = told and wettest > 0 and p.x0 and (not r.walks or p.amount > 0) and zone(r.place, r.walks and SPOT or PART, r.walks and p.cap.wide * 1.35 + 0.8 or p.cap.wide,
			p.amount, max(1 - (now - max(p.at or -1e9, p.landedAt or -1e9)) / runs, 0), p.from, p.to, r.walks and 1 + 0.35 * p.cap.wide or 0) or nil
	end
	return wettest, whole / max(#r.parts, 1)
end

-- All its numbers. Returns how wet it is where it is wettest.
local function put(r, now, told)
	local o, dries = r.at * NUMBERS, r.dries * H.slow
	local line, below, above, flow, wettest = r.line, 0, 0, 0, 0
	if r.body then
		line = NEVER
		local whole
		wettest, whole = putBody(r, now, min(max(now - (r.putAt or now - QUICK), 0), 1), told)
		r.putAt = now
		-- (without zones all of it, as wet as it is on the whole: wet legs do not make a wet face)
		if not told then above, flow = whole, max(1 - (now - (r.outAt or now)) / (FLOW * H.slow), 0) end
	else
		if line > NEVER then
			below, flow = 1, r.flow
			if r.outAt then
				local t = now - r.outAt
				below, flow = max(1 - t / dries, 0), max(1 - t / (FLOW * H.slow), 0)
			end
		end
		wettest = below
		for i = #r.spots, 1, -1 do
			local s = r.spots[i]
			local t = now - s.t0
			local amount = left(s.base, s.amount, t, r.dries)
			if t < COMES then H.spreads = true end
			if amount <= 0 and t >= COMES then
				table.remove(r.spots, i)
			else
				wettest = max(wettest, t < COMES and s.amount or amount)
				s.zone = zone(r.place, SPOT, s.radius, amount, max(1 - t / (FLOW * H.slow), 0), 0, 1, 3 + 0.15 * r.radius)
			end
		end
	end
	SEND[o + 1], SEND[o + 2], SEND[o + 6] = r.place, r.seed, max(r.radius, 1)
	SEND[o + 13], SEND[o + 14], SEND[o + 15], SEND[o + 16], SEND[o + 17] = max(line, NEVER), 3, below * H.amount, above * H.amount, flow * H.amount
	SEND[o + 18], SEND[o + 19] = r.of == HARD and 0.2 or 1, r.of
	where(r)
	return wettest
end

local function stop()
	hook.Remove("Think", "RTXWater_Wet")
	H.nextAt = nil
end

local function send(n)
	if H.knowsZones then return RTXWaterNative.Wet(SEND, n, PLACE, H.zones) end
	-- (a core before zones: 18 numbers a thing)
	H.old = H.old or {}
	for i = 0, n - 1 do for q = 1, 18 do H.old[i * 18 + q] = SEND[i * NUMBERS + q] end end
	return RTXWaterNative.Wet(H.old, n)
end

-- Your own body is not drawn in your own view, and what is drawn there, your hands, is no part of it.
local function unseen(ent)
	return ent == LocalPlayer() and not ent:ShouldDrawLocalPlayer()
end

-- How far away (squared) the last of the BODIES nearest wet bodies is: those are told part by part.
local away = {}
local function nearest(eye)
	local n = 0
	for i = 1, #H.order do
		local r = H.order[i]
		if r.body and r.x then
			n = n + 1
			away[n] = (r.x - eye.x) ^ 2 + (r.y - eye.y) ^ 2 + (r.z - eye.z) ^ 2
		end
	end
	for i = #away, n + 1, -1 do away[i] = nil end
	if n <= BODIES then return math.huge end
	table.sort(away)
	return away[BODIES] + 1
end

-- Everything anew: who is still wet, up to where and how much.
local function lookAtAll()
	local now, order, eye, n, bodies = CurTime(), H.order, EyePos(), 0, BODIES
	-- (the same rule as for the Model Hotloader's characters)
	H.amount, H.slow = W.WetAmount and W.WetAmount() ^ 1.5 or 1, W.WetSeconds() / 90
	H.knowsZones = (tonumber(RTXWaterNative.Can and RTXWaterNative.Can.Wet) or 0) >= 2
	H.zones, H.spreads = 0, false
	local within = nearest(eye)
	for i = #order, 1, -1 do
		local r = order[i]
		local ent = r.ent
		local there = IsValid(ent)
		local st = there and W.Ripples.tracked[ent]
		local water = st and st.inWater and (st.plane or st.lastPlane)
		if water then
			if r.outAt and not r.body and now - r.outAt > 0.25 * r.dries * H.slow then r.back = true end
			r.outAt = nil
		elseif not r.outAt then r.outAt = now end
		r.at = nil
		if not there or r.outAt and now < r.outAt or r.walks and ent:IsPlayer() and not ent:Alive() then
			leave(i)
		else
			if r.body then
				soakBody(r, st, now)
				placeBody(r, now, true)
				-- (a little more than the ball round the boxes of its physics parts: claws stick out of them)
				local lo, hi = ent:WorldSpaceAABB()
				r.radius = 0.56 * sqrt((hi.x - lo.x) ^ 2 + (hi.y - lo.y) ^ 2 + (hi.z - lo.z) ^ 2)
				r.cx, r.cy, r.cz = (lo.x + hi.x) * 0.5, (lo.y + hi.y) * 0.5, (lo.z + hi.z) * 0.5
				r.offx, r.offy, r.offz = r.cx - (r.x or r.cx), r.cy - (r.y or r.cy), r.cz - (r.z or r.cz)
			else
				place(r)
				if r.x and water then soak(r, water.z + (st.level or 0) - r.z, now) end
			end
			if r.x then
				local dx, dy, dz = r.x - eye.x, r.y - eye.y, r.z - eye.z
				local zones, near = H.zones, dx * dx + dy * dy + dz * dz < FAR * FAR and r.radius <= LARGEST and not ent:IsDormant() and not (r.walks and r.body and unseen(ent))
				local told = near and H.knowsZones and (not r.body or bodies > 0 and dx * dx + dy * dy + dz * dz <= within)
				r.at = n
				local wettest = put(r, now, told)
				if wettest <= 0 and not water then
					leave(i)
				elseif near and (told or not r.walks or not r.body) then
					n = n + 1
					if r.body and told then bodies = bodies - 1 end
					zones = H.zones
				else
					r.at = nil
				end
				H.zones = zones
			end
		end
	end
	H.count = n
	local taken = send(n)
	if n > 0 and not H.known then
		-- a renderer that knows no wet things is not asked again until RTX Water starts anew
		if taken == 0 and not RTXWaterNative.Stats().rendererKnowsWet then
			H.Clear()
			H.off = true
			return
		end
		H.known = true
	end
	if H.wanted and #order < MOST then askAgain() end
	if #order == 0 then stop() end
end

function H.Think()
	-- (by the real clock: the renderer forgets what it was not told of for ten seconds, in a paused game too)
	local real = RealTime()
	if not H.nextAt or real >= H.nextAt or real < H.nextAt - 1 then
		lookAtAll()
		if #H.order > 0 then H.nextAt = real + (H.spreads and QUICK or CALM) end
		return
	end
	local order, moved, now = H.order, false, CurTime()
	for i = 1, #order do
		local r = order[i]
		if r.at and IsValid(r.ent) then
			if r.body then
				if placeBody(r, now) > HAIR then
					-- (its ball goes along with its hips until the next look)
					r.cx, r.cy, r.cz = r.x + r.offx, r.y + r.offy, r.z + r.offz
					where(r)
					moved = true
				end
			elseif place(r) > HAIR then
				where(r)
				moved = true
			end
		end
	end
	if moved then send(H.count) end
end

function H.Clear()
	H.zones = 0
	if #H.order > 0 and RTXWaterNative and RTXWaterNative.Wet then send(0) end
	H.list, H.order, H.places, H.count, H.off, H.known, H.wanted = {}, {}, {}, 0, nil, nil, nil
	stop()
end

-- The player changes the setting in the middle of it: at 0 all is dry at once, and what lies in the water when it is
-- turned on again gets wet.
hook.Add("RTXWater_OptionsChanged", "RTXWater_Wet", function(id)
	if id ~= nil and id ~= "wet" then return end
	H.nextAt = nil
	if W.Share("wet") <= 0 then
		H.Clear()
	elseif W.running then
		for ent, st in pairs(W.Ripples.tracked) do
			if st.inWater and IsValid(ent) then H.Add(ent) end
		end
	end
end)
