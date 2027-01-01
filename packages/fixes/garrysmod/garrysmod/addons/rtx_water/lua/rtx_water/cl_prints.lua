-- RTX Water. A wet mark belongs to the floor that received the drop or the sole.
-- Its geometry stays in that floor's coordinates, including the trim against other marks.
local W = RTXWater
local K = W.Prints or {}
W.Prints = K
if K.Clear then K.Clear() end -- a Lua refresh releases the old receiver meshes

local abs, sqrt, min, max, floor = math.abs, math.sqrt, math.min, math.max, math.floor
local MARKS, REFRESH, TRACES = 160, 5, 12
local CORNERS = 4
local SUPPORT = 1 + CORNERS -- one sweep above a platform, then a ray at each corner
local DRY, STEPS = 0.5, 14
local CELL, MAX_RADIUS = 48, 16 -- the two farthest overlapping centres fit in adjacent cells
local WORLD = {}
local batches, times, candidate, openFloor, lastDrop = {}, {}, {}, {}, {}
local nextTrace, serial, waiting
local stats = { traces = 0, hulls = 0, steps = 0, contents = 0, merges = 0, triangles = 0, builds = 0, receivers = 0 }

local function wanted() return K.enabled and W.Share("prints") > 0 and W.Share("wet") > 0 end

function K.Configure(s)
	K.enabled = s.interaction ~= false
	if not K.enabled then K.Clear() return end
	if not K.mat then
		K.mat = CreateMaterial("RTXWater_Wet", "UnlitGeneric", { ["$basetexture"] = RTXWater_Data.spray.wet.texture,
			["$translucent"] = 1, ["$vertexcolor"] = 1, ["$vertexalpha"] = 1, ["$nocull"] = 1 })
	end
end

local function release(b)
	if b.mesh then
		if K.mesh == b.mesh then K.mesh = nil end
		b.mesh:Destroy()
		b.mesh = nil
	end
end

local function empty(t)
	for k in pairs(t) do t[k] = nil end
end

function K.Clear()
	-- Clear also runs while this file loads. Keep the captured tables in
	-- place until all the functions using them have closed their upvalues.
	for _, b in pairs(batches) do release(b) end
	empty(batches)
	empty(times)
	empty(candidate)
	empty(openFloor)
	empty(lastDrop)
	for k in pairs(stats) do stats[k] = 0 end
	nextTrace, serial, waiting = 1, 0, nil
	K.stats, K.marks, K.count, K.mesh = stats, {}, 0, nil
	K.due, K.fadeAt, K.builtAt, K.tracedAt, K.dry, K.changed = nil, nil, nil, nil, nil, false
end
K.Clear()
hook.Add("PostCleanupMap", "RTXWater_Prints", K.Clear)

-- Extra checks on a prop or on ground that contents queries cannot see come out of the same rolling budget.
local function reserve(now, count, sole, following)
	-- A sole that had to wait may need a second, shorter sweep beside a wall.
	local keep = not sole and waiting and now < waiting and SUPPORT + 1 or 0
	local last = times[(nextTrace + count + keep + (following or 0) - 2) % TRACES + 1]
	if last and now >= last and now - last < 1 then return false end
	for _ = 1, count do
		times[nextTrace] = now
		nextTrace = nextTrace % TRACES + 1
	end
	return true
end

local dripper
local function receiver(ent)
	return ent ~= dripper and not (ent:IsPlayer() or ent:IsNPC() or ent:IsNextBot() or ent:IsRagdoll() or ent:GetNoDraw())
end
local from, to, result = Vector(), Vector(), {}
local trace = { start = from, endpos = to, output = result, mask = MASK_SOLID, filter = receiver }
local function ground(x, y, z, down, step, ent)
	local now = CurTime()
	if step then stats.steps = stats.steps + 1 else
		-- Repeated drips into one established pool leave time for the platform probes. This
		-- only limits sampling. Every accepted drop still traces before looking for a match.
		local same = lastDrop.pool and now >= K.tracedAt and (lastDrop.x-x)^2 + (lastDrop.y-y)^2 + (lastDrop.z-z)^2 < 4
		if K.tracedAt and now >= K.tracedAt and (now - K.tracedAt < 1 / TRACES or same and now < lastDrop.due) then return end
		if not reserve(now, 1) then return end
		lastDrop.due = (same and max(now - 1 / TRACES, lastDrop.due) or now) + 1 / (TRACES - SUPPORT)
		K.tracedAt = now
		lastDrop.pool = false
		stats.traces = stats.traces + 1
	end
	from:SetUnpacked(x, y, z)
	to:SetUnpacked(x, y, z - down)
	dripper = ent
	util.TraceLine(trace)
	dripper = nil
	if not result.Hit or result.HitSky or result.HitNoDraw or result.StartSolid or result.HitNormal.z < 0.55 then return end
	if result.HitNonWorld and not IsValid(result.Entity) then return end
	return result.HitPos, result.HitNormal
end

-- The two directions along the floor. A shoe keeps its toes. A drop has a stable angle without a random draw.
local function place(m, p, n, dx, dy)
	local nx, ny, nz = n.x, n.y, n.z
	local dot = dx * nx + dy * ny
	local ux, uy, uz = dx - dot * nx, dy - dot * ny, -dot * nz
	local length = sqrt(ux * ux + uy * uy + uz * uz)
	ux, uy, uz = ux / length, uy / length, uz / length
	local x, y, z = p.x, p.y, p.z
	local ent = not result.HitWorld and result.Entity or nil
	m.material, m.prop = result.SurfaceProps, result.HitBox
	m.ent, m.creation = ent, ent and ent:GetCreationID()
	if ent then
		local mat = ent:GetWorldTransformMatrix()
		if not mat then return end
		local a, b, c, tx, d, e, f, ty, g, h, i, tz = mat:Unpack()
		x, y, z = x - tx, y - ty, z - tz
		x, y, z = a*x+d*y+g*z, b*x+e*y+h*z, c*x+f*y+i*z
		nx, ny, nz = a*nx+d*ny+g*nz, b*nx+e*ny+h*nz, c*nx+f*ny+i*nz
		ux, uy, uz = a*ux+d*uy+g*uz, b*ux+e*uy+h*uz, c*ux+f*uy+i*uz
	end
	m.x, m.y, m.z, m.nx, m.ny, m.nz = x, y, z, nx, ny, nz
	m.ux, m.uy, m.uz = ux, uy, uz
	m.vx, m.vy, m.vz = ny * uz - nz * uy, nz * ux - nx * uz, nx * uy - ny * ux
	m.key = floor(x / CELL) * 65536 + floor(y / CELL)
	return true
end

-- A thin wall can have the same floor on both sides. Check outwards from the middle, a little above and
-- below the tangent plane. Stop at the first obstruction or missing support. Only grows when a drop lands.
local point = Vector()
local function solid(x, y, z)
	point:SetUnpacked(x, y, z)
	stats.contents = stats.contents + 1
	return bit.band(util.PointContents(point), CONTENTS_SOLID) ~= 0
end
local function supported(m, x, y, z)
	local dx, dy, dz = m.nx * 0.18, m.ny * 0.18, m.nz * 0.18
	return solid(x - dx, y - dy, z - dz) and not solid(x + dx, y + dy, z + dz)
end
local function worldLimit(m, a, b)
	local known = (m.room or 0) / a
	-- Test every side of each newly covered band. Eight spokes alone miss a notch between
	-- the middle of a side and its corner. Walls thinner than this grid are swept below.
	local rings = math.ceil((1 - known) * max(a, b) / 2.2)
	for i = 1, rings do
		local share = known + (1 - known) * i / rings
		local u, v = share * a, share * b
		for side = 1, 2 do
			local intervals = math.ceil((side == 1 and u or v) / 2.5)
			for j = -intervals, intervals - 1 do
				local s = side == 1 and u * j / intervals or u
				local t = side == 1 and -v or v * j / intervals
				local dx, dy, dz = s*m.ux + t*m.vx, s*m.uy + t*m.vy, s*m.uz + t*m.vz
				if not supported(m, m.x+dx, m.y+dy, m.z+dz) or not supported(m, m.x-dx, m.y-dy, m.z-dz) then
					return known + (1 - known) * (i - 1) / rings
				end
			end
		end
	end
	return 1
end

-- Contents alone cannot rule out a wall between samples. Sweep the footprint's enclosing box
-- along its steepest axis, just above the plane. A clear patch of level world can serve adjacent
-- contacts. The contents checks still find missing ground beneath a ledge.
local lo, hi, blocked = Vector(), Vector(), {}
local hull = { start = from, endpos = to, output = blocked, mins = lo, maxs = hi, mask = MASK_SOLID, filter = receiver }
local function clear(m, ex, ey, now, source, following)
	if not reserve(now, 1, m.cell < 2, following) then return end
	local dx, dy = 0, 0
	if abs(m.nx)*ex >= abs(m.ny)*ey then dx, ex = ex, .03 else dy, ey = ey, .03 end
	local lift = (ex*abs(m.nx) + ey*abs(m.ny)) / m.nz + .14
	local rise = (dx*m.nx + dy*m.ny) / m.nz
	from:SetUnpacked(m.x-dx, m.y-dy, m.z+lift+rise)
	to:SetUnpacked(m.x+dx, m.y+dy, m.z+lift-rise)
	lo:SetUnpacked(-ex, -ey, 0)
	hi:SetUnpacked(ex, ey, .08)
	stats.traces, stats.hulls = stats.traces + 1, stats.hulls + 1
	-- The lift clears the supporting face. Its own raised rim still counts as a wall.
	dripper = source
	util.TraceHull(hull)
	dripper = nil
	return not (blocked.Hit or blocked.StartSolid or blocked.AllSolid)
end
local function wallLimit(m, a, b, now, source, following)
	local ex, ey = abs(m.ux)*a + abs(m.vx)*b + .06, abs(m.uy)*a + abs(m.vy)*b + .06
	if not m.platform and following == 0 and abs(m.nx) + abs(m.ny) < 1e-4 then
		-- A prop can have entered the patch since the last drop. Share only recent sweeps on the world.
		local room = 2 * MAX_RADIUS
		if openFloor.at and now >= openFloor.at and now - openFloor.at < .65 and abs(openFloor.z - m.z) < .025 then
			local radius = room - max(abs(openFloor.x-m.x), abs(openFloor.y-m.y))
			if max(ex, ey) <= radius then return 1 end
		end
		if not m.tried and clear(m, room, room, now, source, following) then
			openFloor.at, openFloor.x, openFloor.y, openFloor.z = now, m.x, m.y, m.z
			return 1
		end
	end
	m.tried = true
	local free = clear(m, ex, ey, now, source, following)
	if free == nil then return end
	if free then return 1 end
	-- Even a small imprint should survive next to a wall. Never publish an untested extent.
	local known = (m.room or 0) / a
	local half = (1 + known) * .5
	local smaller = clear(m, ex*half + .03, ey*half + .03, now, source, following)
	if smaller == nil then return end
	if smaller then return half end
	return known
end

-- A platform carries the mark, but a wall beside it stays in the world. Transform both the
-- sweep and the supporting corners at each expansion without retaining the receiver here.
local footprint = { platform = true }
local function confirm(m, a, b, now, source)
	local p = m
	if m.ent then
		local mat = m.ent:GetWorldTransformMatrix()
		if not mat then return end
		local r, s, t, tx, d, e, f, ty, g, h, i, tz = mat:Unpack()
		p = footprint
		p.cell, p.room = m.cell, m.a
		p.x, p.y, p.z = tx+r*m.x+s*m.y+t*m.z, ty+d*m.x+e*m.y+f*m.z, tz+g*m.x+h*m.y+i*m.z
		p.nx, p.ny, p.nz = r*m.nx+s*m.ny+t*m.nz, d*m.nx+e*m.ny+f*m.nz, g*m.nx+h*m.ny+i*m.nz
		p.ux, p.uy, p.uz = r*m.ux+s*m.uy+t*m.uz, d*m.ux+e*m.uy+f*m.uz, g*m.ux+h*m.uy+i*m.uz
		p.vx, p.vy, p.vz = r*m.vx+s*m.vy+t*m.vz, d*m.vx+e*m.vy+f*m.vz, g*m.vx+h*m.vy+i*m.vz
		if p.nz < .55 then return 0 end
	end
	local x, y, z, nx, ny, nz = p.x, p.y, p.z, p.nx, p.ny, p.nz
	local solidFloor = not m.ent and (m.prop or 0) == 0 and supported(m, x, y, z)
	local limit = solidFloor and worldLimit(m, a, b) or 1
	if limit <= 0 then return 0 end
	-- The corners already tested in the platform's coordinates travel with it. Clearance
	-- in the current world must still be checked before any of that space gets wet.
	local supportedArea = solidFloor or m.ent and m.room and a <= m.room
	local room = wallLimit(p, a * limit, b * limit, now, source, supportedArea and 0 or CORNERS)
	if not room or room <= 0 or supportedArea then return room and room * limit end
	if not reserve(now, CORNERS, m.cell < 2) then return end
	local share = room * limit
	a, b = a * share, b * share
	local ux, uy, uz, vx, vy, vz = p.ux, p.uy, p.uz, p.vx, p.vy, p.vz
	from:SetUnpacked(x + nx, y + ny, z + nz)
	for j = 0, CORNERS - 1 do
		local u, v = j < 2 and -2.1*a or 2.1*a, j%2 == 0 and -2.1*b or 2.1*b
		to:SetUnpacked(x + u*ux + v*vx - nx, y + u*uy + v*vy - ny, z + u*uz + v*vz - nz)
		stats.traces = stats.traces + 1
		dripper = source
		util.TraceLine(trace)
		dripper = nil
		local p, n = result.HitPos, result.HitNormal
		if not result.Hit or result.HitNoDraw or result.StartSolid or result.HitSky
			or (not result.HitWorld and result.Entity or nil) ~= m.ent or result.HitBox ~= m.prop
			or result.SurfaceProps ~= m.material or nx*n.x + ny*n.y + nz*n.z < 0.999
			or abs((p.x-x)*nx + (p.y-y)*ny + (p.z-z)*nz) > 0.12 then return 0 end
	end
	return share
end

local function active(m)
	return not m.ent or IsValid(m.ent) and m.ent:GetCreationID() == m.creation
end

-- At equal coverage the slower fade wins. Its initially weaker impression can outlast
-- the earlier one once their drying curves cross.
local function higher(a, b)
	if a.level ~= b.level then return a.level > b.level end
	if a.alpha ~= b.alpha then return a.alpha < b.alpha end
	return a.order > b.order
end

-- Only the footprints affected by a new, growing or retiring patch need to be clipped again.
local function changed(m)
	m.cut, m.batch.dirty, K.changed = true, true, true
	for x = -1, 1 do for y = -1, 1 do
		local bin = m.batch.cells[m.key + x * 65536 + y]
		if bin then for _, other in ipairs(bin) do
			if not other.cut then
				local dx, dy, dz = other.x - m.x, other.y - m.y, other.z - m.z
				if dx*dx + dy*dy + dz*dz < 2*(other.a+m.a)^2 then other.cut = true end
			end
		end end
	end end
end

local function unlink(m)
	local b, key = m.batch, m.key
	changed(m)
	local bucket = b.cells[key]
	for i = 1, #bucket do
		if bucket[i] == m then table.remove(bucket, i) break end
	end
	if #bucket == 0 then b.cells[key] = nil end
	b.count = b.count - 1
	if b.count == 0 then
		release(b)
		stats.receivers = stats.receivers - 1
		batches[m.ent or WORLD] = nil
	end
end

local function insert(m)
	local i = K.count + 1
	if i > MARKS then
		-- The oldest unrefreshed mark gives way first. A still-wet spot can outlive the actor.
		i = 1
		for j = 2, MARKS do if K.marks[j].t0 < K.marks[i].t0 then i = j end end
		unlink(K.marks[i])
	else K.count = i end
	local key = m.ent or WORLD
	local batch = batches[key]
	if not batch then
		batch = { cells = {}, count = 0, ent = m.ent, creation = m.creation }
		batches[key] = batch
		stats.receivers = stats.receivers + 1
	elseif batch.creation ~= m.creation then
		-- Entity index reused between two rebuilds. Hide the old mesh before its first draw here.
		release(batch)
		batch.creation = m.creation
	end
	local bucket = batch.cells[m.key] or {}
	batch.cells[m.key], bucket[#bucket+1] = bucket, m
	batch.count = batch.count + 1
	serial = serial + 1
	m.id, m.order, m.batch, m.poly = serial, serial, batch, {}
	K.marks[i] = m
	changed(m)
end

local function samePlane(m, other, dx, dy, dz)
	return m.creation == other.creation and m.nx*other.nx + m.ny*other.ny + m.nz*other.nz > 0.9995
		and abs(m.nx*dx + m.ny*dy + m.nz*dz) < 0.12 and abs(other.nx*dx + other.ny*dy + other.nz*dz) < 0.12
end
local function find(m, now)
	local batch = batches[m.ent or WORLD]
	if not batch then return end
	local best, closest
	local dry = DRY * W.WetSeconds()
	for x = -1, 1 do for y = -1, 1 do
		local bin = batch.cells[m.key + x * 65536 + y]
		if bin then for _, other in ipairs(bin) do
			local dx, dy, dz = other.x - m.x, other.y - m.y, other.z - m.z
			local d2 = dx*dx + dy*dy + dz*dz
			if other.prop == m.prop and other.material == m.material and now >= other.t0 and now - other.t0 < dry
				and (not best or d2 < closest or d2 == closest and other.id < best.id)
				and samePlane(m, other, dx, dy, dz) then
				local drops = m.cell >= 2 and other.cell >= 2 and d2 <= other.b * other.b
				local sole = m.cell < 2 and m.cell == other.cell and d2 < 1 and m.ux*other.ux + m.uy*other.uy + m.uz*other.uz > 0.97
				if drops or sole then best, closest = other, d2 end
			end
		end end
	end end
	return best
end

local function stamp(pos, normal, dx, dy, a, b, cell, alpha, source)
	local now, m = CurTime(), candidate
	m.cell, m.tried = cell, nil
	if not place(m, pos, normal, dx, dy) then m.ent = nil return end
	local other = find(m, now)
	local dry = DRY * W.WetSeconds()
	if other then
		m.ent = nil
		stats.merges = stats.merges + 1
		local previous = other.a
		local before = other.alpha * max(1 - (now - other.t0) / dry, 0)
		if cell >= 2 then
			local grow = min(MAX_RADIUS, sqrt(other.a * other.a + a * a * 0.4))
			local expand = grow > other.room and not other.edge
			local proposed = expand and min(grow + 2, MAX_RADIUS) or min(grow, other.room)
			if expand or other.ent and proposed > other.a then
				local share = confirm(other, proposed, proposed * 0.94, now, source)
				if share == nil then
					if other.ent then grow = other.a end
				elseif expand or share < 1 then
					other.room, other.edge = max(other.a, proposed * share), share < 1
				end
			end
			other.a = min(grow, other.room)
			other.b = 0.94 * other.a
			if other.a > 5 then other.cell = 3 end
			alpha = min(max(alpha, before) + 6, 235)
		else alpha = max(alpha, before) end
		local refresh = other.covered and (cell < 2 or alpha ~= other.alpha or now - other.checked >= .5)
		serial = serial + 1
		other.alpha, other.t0, other.order = alpha, now, serial
		if other.covered and not refresh then
			-- The last drip before a pause may come inside that half second. Clip again at its end.
			other.crossAt = min(other.crossAt, other.checked + .5)
			K.fadeAt = min(K.fadeAt, other.crossAt)
		end
		if previous ~= other.a or refresh then
			changed(other)
		elseif abs(alpha - (other.shown or 0)) > 2 + alpha / (dry * REFRESH) then
			-- A saturated patch can lose a couple of alpha levels by the next draw. Let the
			-- drying clock handle that without forcing a rebuild for every subsequent drip.
			K.changed = true
		end
		return other
	end
	local share = confirm(m, a, b, now, source)
	if share == nil and cell < 2 then waiting = now + 1.25 end
	if not share or share < 0.2 then m.ent = nil return end
	candidate = {}
	m.a, m.b, m.room, m.edge = a * share, b * share, a * share, share < 1
	m.alpha, m.t0 = alpha, now
	insert(m)
	return m
end

function K.Drop(ent, st, x, y, z, r)
	if not wanted() then return end
	local pos, normal = ground(x, y, z, 160, false, ent)
	if not pos then return end
	local angle = (floor(x) * 13 + floor(y) * 31) % 180 * math.pi / 180
	local a = min(1.6 + 2.6 * r, MAX_RADIUS)
	local m = stamp(pos, normal, math.cos(angle), math.sin(angle), a, a * 0.94, 2, 190, ent)
	if m and m.cell == 3 then
		lastDrop.pool, lastDrop.x, lastDrop.y, lastDrop.z = true, x, y, z
	end
end

-- Somebody wet walks on dry ground: a sole where a foot stands still after it moved (called with each sample of a
-- body that is out of the water and still wet).
function K.Walk(ent, st, d, ms, now)
	if not d.kinds or (st.steps or 0) >= STEPS or not wanted() then return end
	local c, F = st.c, W.Contacts.FIELDS
	local feet = st.feet
	if not feet then
		feet = {}
		st.feet = feet
	end
	-- A planted shoe can be moving quickly with the ground. Measure stillness and stride
	-- there, but trace from the actual foot to decide which surface receives the print.
	local platform = IsValid(ent) and ent.GetGroundEntity and ent:GetGroundEntity()
	local mat = IsValid(platform) and platform:GetWorldTransformMatrix()
	local generation = mat and platform:GetCreationID() or nil
	local r00, r01, r02, tx, r10, r11, r12, ty, r20, r21, r22, tz
	if mat then r00, r01, r02, tx, r10, r11, r12, ty, r20, r21, r22, tz = mat:Unpack()
	else platform = nil end
	for i = 1, d.n do
		if d.kinds[i] == W.Bodies.FOOT and ms[i] then
			local o = (i - 1) * F
			local x, y, z = c[o + 2], c[o + 3], c[o + 4]
			local sx, sy, sz = x, y, z
			if mat then
				local a, b, c = x - tx, y - ty, z - tz
				sx, sy, sz = r00*a + r10*b + r20*c, r01*a + r11*b + r21*c, r02*a + r12*b + r22*c
			end
			local f = feet[i]
			if not f then
				f = { x = sx, y = sy, z = sz, px = sx, py = sy, down = 0, platform = platform, generation = generation }
				feet[i] = f
			end
			local same = platform == f.platform and generation == f.generation
			local still = same and abs(sx - f.x) + abs(sy - f.y) + abs(sz - f.z) < 0.3
			if not same then f.px, f.py = nil, nil end
			f.x, f.y, f.z, f.platform, f.generation = sx, sy, sz, platform, generation
			f.down = still and f.down + 1 or 0
			-- (it stood down now, and somewhere else than for the last print)
			if f.down == 2 and (not f.px or (sx - f.px) ^ 2 + (sy - f.py) ^ 2 > 36) then
				local rz = c[o + 8] or 3
				local pos, normal = ground(x, y, z, rz + 5, true, ent)
				if pos then
					-- the sole lies along the longest side of the foot's box, the toes to where the body goes
					local a, b, cc, _, dd, e, ff = ms[i]:Unpack()
					local q = (i - 1) * 6
					local ex, ey, ez = d.flat[q + 4], d.flat[q + 5], d.flat[q + 6]
					local ax, ay, bx, by, cx, cy = a * ex, dd * ex, b * ey, e * ey, cc * ez, ff * ez
					local dx, dy, long = ax, ay, ax * ax + ay * ay
					if bx * bx + by * by > long then dx, dy, long = bx, by, bx * bx + by * by end
					if cx * cx + cy * cy > long then dx, dy, long = cx, cy, cx * cx + cy * cy end
					long = sqrt(long)
					if long > 0.5 then
						dx, dy = dx / long, dy / long
						local vx, vy = st.vx or 0, st.vy or 0
						if mat and f.px then
							local u, v = sx - f.px, sy - f.py
							vx, vy = r00*u + r01*v, r10*u + r11*v
						end
						if dx * vx + dy * vy < 0 then dx, dy = -dx, -dy end
						local left = -vy * (x - (st.x or x)) + vx * (y - (st.y or y)) > 0
						local step = (st.steps or 0) + 1
						if stamp(pos, normal, dx, dy, math.Clamp(long * 1.05, 3, 8), math.Clamp(long * 0.42, 1.3, 3.2), left and 0 or 1,
							225 * (1 - step / (STEPS + 1)), ent) then
							f.px, f.py, st.steps = sx, sy, step
							if step >= STEPS then return end
						end
					end
				end
			end
		end
	end
end

-- Subtract only the overlapping area. Splitting along a single bisector would cut the toes and
-- heels off crossed soles. Clip in the mark's original texture coordinates, reusing the work polygons.
-- The convex outlines enclose the atlas ink, excluding its empty corners and the clear strips
-- along a shoe. Both sides of a cut use the same outline. Isolated marks keep their cheap quad.
local function outline(p)
	local edges = {}
	for i = 1, #p, 2 do
		local j = (i + 1) % #p + 1
		local s, t = p[j+1] - p[i+1], p[i] - p[j]
		edges[#edges+1] = { s, t, s*p[i] + t*p[i+1] }
	end
	p.edges = edges
	return p
end
local sole = outline({ .96,-.2, .96,.2, .64,.58, .3,.61, -.8,.42, -.96,.22, -.96,-.22, -.8,-.42, .3,-.61, .64,-.58 })
local ink = { [0] = sole, [1] = sole,
	[2] = outline({ .92,-.41, .92,.41, .35,.98, -.35,.98, -.92,.41, -.92,-.41, -.35,-.98, .35,-.98 }),
	[3] = outline({ .87,-.54, .87,.54, .52,.89, -.52,.89, -.87,.54, -.87,-.54, -.52,-.89, .52,-.89 }),
}
local quad = { 1,-1, 1,1, -1,1, -1,-1 }
local pieces, nextPieces, insideA, insideB, neighbours = {}, {}, {}, {}, {}
local MAX_PIECES = 24
local function polygon(list, i)
	local p = list[i]
	if not p then p = {} list[i] = p end
	return p
end

local function half(p, out, a, b, limit)
	local n = p.n
	local s0, t0 = p[n-1], p[n]
	local d0, k = a*s0 + b*t0 - limit, 0
	for j = 1, n, 2 do
		local s, t = p[j], p[j+1]
		local d = a*s + b*t - limit
		if d0 < 0 and d > 0 or d0 > 0 and d < 0 then
			local f = d0 / (d0-d)
			out[k+1], out[k+2], k = s0 + (s-s0)*f, t0 + (t-t0)*f, k + 2
		end
		if d <= 0 then out[k+1], out[k+2], k = s, t, k + 2 end
		s0, t0, d0 = s, t, d
	end
	out.n = k
	return k >= 6
end

-- Each outside piece survives. Only the inside proceeds to the next edge. If none reaches the last
-- edge, the two polygons did not overlap and the whole original piece survives without subdivision.
local function subtract(m, other, count, x, y, z)
	local n = 0
	local edges = ink[other.cell].edges
	for i = 1, count do
		local p, scratch, before = pieces[i], insideA, n
		for _, edge in ipairs(edges) do
			local u, v, extent = edge[1] / other.a, edge[2] / other.b, edge[3]
			local dx, dy, dz = u*other.ux + v*other.vx, u*other.uy + v*other.vy, u*other.uz + v*other.vz
			local a = (dx*m.ux + dy*m.uy + dz*m.uz) * m.a
			local b = (dx*m.vx + dy*m.vy + dz*m.vz) * m.b
			local limit = x*dx + y*dy + z*dz + extent
			if not half(p, scratch, a, b, limit) then
				n = before + 1
				local original, out = pieces[i], polygon(nextPieces, n)
				for j = 1, original.n do out[j] = original[j] end
				out.n = original.n
				break
			end
			if half(p, polygon(nextPieces, n+1), -a, -b, -limit) then n = n + 1 end
			p, scratch = scratch, scratch == insideA and insideB or insideA
		end
		-- A crowded patch can leave an arbitrary number of slivers. Discard only unprocessed
		-- fragments, so even under pressure no pair of submitted triangles shares an area.
		if n >= MAX_PIECES then break end
	end
	pieces, nextPieces = nextPieces, pieces
	return min(n, MAX_PIECES)
end

local function geometry(m, now, dry)
	local shape, n = quad, 0
	m.crossAt, m.checked = math.huge, now
	for x = -1, 1 do for y = -1, 1 do
		local bin = m.batch.cells[m.key + x * 65536 + y]
		if bin then for _, other in ipairs(bin) do
			if other ~= m then
				local dx, dy, dz = other.x - m.x, other.y - m.y, other.z - m.z
				if dx*dx + dy*dy + dz*dz < 2*(other.a+m.a)^2 and samePlane(m, other, dx, dy, dz) then
					shape = ink[m.cell]
					if higher(other, m) then
						n = n + 1
						neighbours[n] = other
						-- The difference of two linear fades has at most one zero. Revisit
						-- this neighbourhood then instead of sorting on every draw.
						if other.alpha > m.alpha then
							local after = dry * (other.level - m.level) / (other.alpha - m.alpha)
							if now + after < m.t0 + dry then m.crossAt = min(m.crossAt, now + after) end
						end
					end
				end
			end
		end end
	end end
	m.covered = n > 0
	local p, count = polygon(pieces, 1), 1
	p.n = #shape
	for i = 1, p.n do p[i] = shape[i] end
	for i = 1, n do
		local other = neighbours[i]
		neighbours[i] = nil
		if count > 0 then count = subtract(m, other, count, other.x - m.x, other.y - m.y, other.z - m.z) end
	end
	local uv, k = m.poly, 0
	for i = 1, count do
		local poly = pieces[i]
		for j = 3, poly.n - 2, 2 do
			if k >= MAX_PIECES * 12 then return k / 6 end
			uv[k+1], uv[k+2], uv[k+3], uv[k+4], uv[k+5], uv[k+6] = poly[1], poly[2], poly[j], poly[j+1], poly[j+2], poly[j+3]
			k = k + 6
		end
	end
	return k / 6
end

local V, N = Vector(), Vector()
local function vertex(m, i, u, v)
	local s, t = m.poly[i], m.poly[i+1]
	local a, b = s * m.a, t * m.b
	V:SetUnpacked(m.x + m.nx*.06 + m.ux*a + m.vx*b, m.y + m.ny*.06 + m.uy*a + m.vy*b, m.z + m.nz*.06 + m.uz*a + m.vz*b)
	mesh.Position(V)
	mesh.Normal(N)
	mesh.TexCoord(0, u + (0.5 + 0.5 * t) * 0.49, v + (0.5 - 0.5 * s) * 0.49)
	mesh.Color(255, 255, 255, m.shown)
	mesh.AdvanceVertex()
end

local function rebuild(now)
	local dry = DRY * W.WetSeconds()
	K.fadeAt = now + min(1, dry / 40)
	for i = K.count, 1, -1 do
		local m = K.marks[i]
		m.level = m.alpha * max(1 - (now - m.t0) / dry, 0)
		local alpha = floor(m.level + 0.5)
		if now < m.t0 or alpha < 2 or not active(m) then
			unlink(m)
			table.remove(K.marks, i)
			K.count = K.count - 1
		else
			if K.dry and K.dry ~= dry then m.cut, m.batch.dirty = true, true
			elseif not m.cut and now >= m.crossAt then changed(m) end
			if not m.shown or abs(alpha - m.shown) >= 2 then m.shown, m.batch.fade = alpha, true end
		end
	end
	stats.triangles, K.mesh, K.dry = 0, nil, dry
	for _, b in pairs(batches) do b.triangles = 0 end
	for i = 1, K.count do
		local m = K.marks[i]
		if m.cut then m.triangles, m.cut = geometry(m, now, dry), false end
		K.fadeAt = min(K.fadeAt, m.crossAt)
		m.batch.triangles = m.batch.triangles + m.triangles
	end
	for _, b in pairs(batches) do
		stats.triangles = stats.triangles + b.triangles
		if b.dirty or b.fade then
			release(b)
			b.dirty, b.fade = false, false
			if b.triangles > 0 then
				stats.builds = stats.builds + 1
				b.mesh = Mesh(K.mat)
				mesh.Begin(b.mesh, MATERIAL_TRIANGLES, b.triangles)
				for i = 1, K.count do
					local m = K.marks[i]
					if m.batch == b then
						local u, v = m.cell % 2 * 0.5 + 0.005, (m.cell >= 2 and 0.5 or 0) + 0.005
						N:SetUnpacked(m.nx, m.ny, m.nz)
						for j = 1, 6 * m.triangles, 2 do
							vertex(m, j, u, v)
						end
					end
				end
				mesh.End()
			end
		end
		if not b.ent then K.mesh = b.mesh end
	end
end

function K.Draw()
	if K.count == 0 or not K.mat then return end
	local now = CurTime()
	if now >= (K.due or 0) and (K.changed or now >= (K.fadeAt or 0)) or now < (K.builtAt or 0) then
		K.due, K.builtAt = now + 1 / REFRESH, now
		rebuild(now)
		K.changed = false
	end
	if K.count == 0 then return end
	if W.source and not K.source then
		K.source = CreateMaterial("RTXWater_Source_Wet", "UnlitGeneric", { ["$basetexture"] = "rtx_water/source/wet",
			["$translucent"] = 1, ["$vertexcolor"] = 1, ["$vertexalpha"] = 1, ["$nocull"] = 1 })
	end
	render.SetMaterial(W.source and K.source or K.mat)
	for _, b in pairs(batches) do
		if b.mesh then
			if not b.ent then b.mesh:Draw()
			elseif active(b) then
				local mat = b.ent:GetWorldTransformMatrix()
				if mat and not b.ent:IsDormant() and not b.ent:GetNoDraw() then
					cam.PushModelMatrix(mat)
					b.mesh:Draw()
					cam.PopModelMatrix()
				end
			else K.changed = true end
		end
	end
end
