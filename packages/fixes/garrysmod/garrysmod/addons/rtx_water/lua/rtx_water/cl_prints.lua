-- RTX Water, wet marks on the ground: what drips off somebody who came out of the water darkens the floor
-- and shines there, spots that run together into a puddle where a body lies, and the soles of wet feet that
-- walk away, fainter from step to step. Everything dries within a minute.
--
-- The marks are flat pieces a hair over the ground, in one mesh that is made again only when something
-- changed (REFRESH times a second at most); the renderer takes their picture as a decal: it darkens the ground
-- and makes it smooth. Nothing while there is no mark.

local W = RTXWater
local K = W.Prints or {}
W.Prints = K

local abs, sqrt, min, max, floor, cos, sin, random = math.abs, math.sqrt, math.min, math.max, math.floor, math.cos, math.sin, math.random
local TAU = 2 * math.pi

local MARKS = 160
local REFRESH = 5
local TRACES = 12          -- a second
local DRY = 0.5            -- of the time a body needs to dry: then a mark has dried
local STEPS = 14           -- wet steps somebody has

K.marks = K.marks or {}
K.next = 1
K.count = 0

-- (Somebody who gets wet leaves marks, whether splashes fly or not.)
local function wanted() return K.enabled and W.Share("prints") > 0 and W.Share("wet") > 0 end

function K.Configure(s)
	K.enabled = s.interaction ~= false
	if not K.enabled then
		K.Clear()
		return
	end
	if not K.mat then
		K.mat = CreateMaterial("RTXWater_Wet", "UnlitGeneric", { ["$basetexture"] = RTXWater_Data.spray.wet.texture,
			["$translucent"] = 1, ["$vertexcolor"] = 1, ["$vertexalpha"] = 1, ["$nocull"] = 1 })
	end
end

function K.Clear()
	K.marks, K.next, K.count = {}, 1, 0
	if K.mesh then
		K.mesh:Destroy()
		K.mesh = nil
	end
end

local trace, result = { mask = MASK_SOLID_BRUSHONLY }, {}
trace.output = result
local from, to = Vector(), Vector()
-- The ground under (x, y, z), `down` units at most: where, and its normal. Drops ask sparingly, TRACES times a
-- second; a step (there are STEPS of one body) always.
local function ground(x, y, z, down, step)
	local now = CurTime()
	if not step then
		if now - (K.tracedAt or 0) < 1 / TRACES and now >= (K.tracedAt or 0) then return end
		K.tracedAt = now
	end
	from:SetUnpacked(x, y, z)
	to:SetUnpacked(x, y, z - down)
	trace.start, trace.endpos = from, to
	util.TraceLine(trace)
	if not result.Hit or result.HitSky or result.StartSolid or result.HitNormal.z < 0.55 then return end
	return result.HitPos, result.HitNormal
end

-- A mark at pos, turned to (dx, dy): cell 0 a left sole, 1 a right one, 2 a spot, 3 a puddle; half its length and width.
local function mark(pos, normal, dx, dy, a, b, cell, alpha)
	local m = K.marks[K.next]
	if not m then
		m = {}
		K.marks[K.next] = m
	end
	K.next = K.next % MARKS + 1
	K.count = min(K.count + 1, MARKS)
	-- the two ways along the ground
	local nx, ny, nz = normal.x, normal.y, normal.z
	local d = dx * nx + dy * ny
	local ux, uy, uz = dx - d * nx, dy - d * ny, -d * nz
	local l = 1 / max(sqrt(ux * ux + uy * uy + uz * uz), 1e-3)
	m.ux, m.uy, m.uz = ux * l, uy * l, uz * l
	m.x, m.y, m.z, m.nx, m.ny, m.nz = pos.x + nx * 0.06, pos.y + ny * 0.06, pos.z + nz * 0.06, nx, ny, nz
	m.a, m.b, m.cell, m.alpha, m.t0, m.owner = a, b, cell, alpha, CurTime(), nil
	K.changed = true
	return m
end

-- A drop of radius r falls from (x, y, z) to the floor.
function K.Drop(ent, st, x, y, z, r)
	if not wanted() then return end
	-- where it has dripped already the spot grows, into a puddle in the end
	local now = CurTime()
	for i = 1, K.count do
		local m = K.marks[i]
		if m.owner == ent and m.cell >= 2 and (m.x - x) ^ 2 + (m.y - y) ^ 2 < (m.a + 5) ^ 2 and m.z < z then
			if m.a < 16 then
				local more = 2 / m.a + 0.1
				m.a, m.b, m.alpha, m.t0 = m.a + more, m.b + more * 0.9, min(m.alpha + 5, 235), now
				if m.a > 5 then m.cell = 3 end
				K.changed = true
			end
			return
		end
	end
	local pos, normal = ground(x, y, z, 160)
	if not pos then return end
	local a = random() * TAU
	local m = mark(pos, normal, cos(a), sin(a), 1.6 + 2.6 * r, 1.5 + 2.4 * r, 2, 190)
	m.owner = ent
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
	for i = 1, d.n do
		if d.kinds[i] == W.Bodies.FOOT and ms[i] then
			local o = (i - 1) * F
			local x, y, z = c[o + 2], c[o + 3], c[o + 4]
			local f = feet[i]
			if not f then
				f = { x = x, y = y, z = z, px = x, py = y, down = 0 }
				feet[i] = f
			end
			local still = abs(x - f.x) + abs(y - f.y) + abs(z - f.z) < 0.3
			f.x, f.y, f.z = x, y, z
			f.down = still and f.down + 1 or 0
			-- (it stood down now, and somewhere else than for the last print)
			if f.down == 2 and (x - f.px) ^ 2 + (y - f.py) ^ 2 > 36 then
				local rz = c[o + 8] or 3
				local pos, normal = ground(x, y, z, rz + 5, true)
				if pos then
					f.px, f.py = x, y
					st.steps = (st.steps or 0) + 1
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
						if dx * vx + dy * vy < 0 then dx, dy = -dx, -dy end
						local left = -vy * (x - (st.x or x)) + vx * (y - (st.y or y)) > 0
						mark(pos, normal, dx, dy, math.Clamp(long * 1.05, 3, 8), math.Clamp(long * 0.42, 1.3, 3.2), left and 0 or 1,
							225 * (1 - st.steps / (STEPS + 1)))
					end
				end
			end
		end
	end
end

local V, N = Vector(), Vector()
local function rebuild(now)
	if K.mesh then
		K.mesh:Destroy()
		K.mesh = nil
	end
	local live, dry = 0, DRY * W.WetSeconds()
	for i = 1, K.count do
		local m = K.marks[i]
		m.shown = m.alpha * max(1 - (now - m.t0) / dry, 0)
		if m.shown >= 2 then live = live + 1 end
	end
	if live == 0 then
		K.marks, K.next, K.count = {}, 1, 0
		return
	end
	local new = Mesh(K.mat)
	mesh.Begin(new, MATERIAL_QUADS, live)
	for i = 1, K.count do
		local m = K.marks[i]
		if m.shown >= 2 then
			-- across the mark: normal x along
			local wx, wy, wz = m.ny * m.uz - m.nz * m.uy, m.nz * m.ux - m.nx * m.uz, m.nx * m.uy - m.ny * m.ux
			local u0, v0 = m.cell % 2 * 0.5 + 0.005, (m.cell >= 2 and 0.5 or 0) + 0.005
			N:SetUnpacked(m.nx, m.ny, m.nz)
			for k = 0, 3 do
				local s, t = (k == 0 or k == 1) and 1 or -1, (k == 1 or k == 2) and 1 or -1
				V:SetUnpacked(m.x + m.ux * m.a * s + wx * m.b * t, m.y + m.uy * m.a * s + wy * m.b * t, m.z + m.uz * m.a * s + wz * m.b * t)
				mesh.Position(V)
				mesh.Normal(N)
				mesh.TexCoord(0, u0 + (0.5 + 0.5 * t) * 0.49, v0 + (0.5 - 0.5 * s) * 0.49)
				mesh.Color(255, 255, 255, floor(m.shown))
				mesh.AdvanceVertex()
			end
		end
	end
	mesh.End()
	K.mesh = new
end

function K.Draw()
	if K.count == 0 or not K.mat then return end
	local now = CurTime()
	if now >= (K.due or 0) and (K.changed or now - (K.builtAt or 0) > 1) or now < (K.builtAt or 0) then
		K.due, K.builtAt, K.changed = now + 1 / REFRESH, now, false
		rebuild(now)
	end
	if K.mesh then
		render.SetMaterial(K.mat)
		K.mesh:Draw()
	end
end
