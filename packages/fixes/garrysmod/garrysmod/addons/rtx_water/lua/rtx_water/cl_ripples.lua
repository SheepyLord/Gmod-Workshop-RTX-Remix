-- RTX Water ripples. With the native core the waves are simulated there (a height field
-- with the dispersion of real water, pushed by the shapes of the bodies in it, see
-- cl_bodies.lua and source/rtx_water/wavesim.cpp); this file then only knows which entities are
-- at the water and turns impacts into impulses: parts of bodies hitting the water (as hard as
-- they hit it) or leaving it (cl_contacts.lua finds them), bullets (reported by the server,
-- sv_bullets.lua), blasts and splash drops coming down. Without the core, ripples are rings that
-- spread from players, NPCs, objects and bullet impacts, as real geometry: the tiles they cross
-- are tessellated and their vertices lifted, so Remix refracts and reflects through the actual
-- surface.
--
-- While nothing is at the water, nothing flies and no wave is left, RTX Water rests: a frame then
-- costs two comparisons, and the core is not called at all (R.Update, R.Wake).
--
-- Every ripple vertex is Lua work here and hashing plus acceleration-structure
-- work in Remix, so the cost is kept down:
-- * Rebuilt at a fixed rate (rtx_water_interaction_rate, 30 Hz by default) into
--   cached meshes that are drawn every frame; frames in between cost nothing, and
--   Remix sees unchanged geometry on them.
-- * Only tiles near the camera, roughly in view and with visible ripples are
--   tessellated, most important first, within a vertex budget. The rest stays in
--   the static flat meshes.
-- * Cells wholly on the water form one stitched triangle strip (2 vertices a cell);
--   only cells on the water's edge are triangles.
-- * A ripple's shape and slope come from precomputed tables: per vertex and ripple
--   that is one square root and two table reads, no exp or trigonometry.

local W = RTXWater
local S = W.Surface
local R = W.Ripples or {}
W.Ripples = R

local T = S.TILE
local tileKey = S.tileKey
local floor, sqrt, exp, abs, max, min = math.floor, math.sqrt, math.exp, math.abs, math.max, math.min
local mesh_Begin, mesh_End = mesh.Begin, mesh.End
local mesh_Position, mesh_Normal, mesh_TexCoord, mesh_AdvanceVertex = mesh.Position, mesh.Normal, mesh.TexCoord, mesh.AdvanceVertex

---------------------------------------------------------------- ripple shape tables

-- A ripple is a ring-shaped wave packet: profile P(u) = w(u) cos(2 pi u + phase),
-- u = (distance - ring radius) / wavelength, with a compact window w over |u| < U.
-- D = dP/du. Four phases keep neighbouring ripples from looking stamped.
local U = 2.0
local NTAB = 1024
local TABSCALE = NTAB / (2 * U)
local TAB_OFF = U * TABSCALE + 1
local PTAB, DTAB = {}, {}
for ph = 1, 4 do
	local phi = (ph - 1) * math.pi * 0.5
	local P, Dd = { [0] = 0, [NTAB + 1] = 0 }, { [0] = 0, [NTAB + 1] = 0 }
	for i = 1, NTAB do
		local u = (i - 0.5) / TABSCALE - U
		local q = u / U
		local w = (1 - q * q) ^ 2
		local dw = -4 * q * (1 - q * q) / U
		local a = 2 * math.pi * u + phi
		P[i] = w * math.cos(a)
		Dd[i] = dw * math.cos(a) - 2 * math.pi * w * math.sin(a)
	end
	PTAB[ph], DTAB[ph] = P, Dd
end

---------------------------------------------------------------- settings

-- Cells per 64-unit tile side and vertex budget per update, by rtx_water_interaction_quality
-- (the menu's Simulation quality). The native core draws its simulation's nodes (16 a tile
-- side, every other one at low detail and far away), and its vertices are cheap, so it gets a
-- bigger budget. Ultra (GitHub issue 32, ADR 0374): full detail out to farther water and, with a
-- core that can (RTXWaterNative.MaxDetail 32), the surface drawn between the simulation's
-- nodes as well (32 a tile side, 2 units), simulated 120 times a second and updated every frame.
local QUALITY = {
	[1] = { n = 4, budget = 12000 },
	[2] = { n = 8, budget = 22000 },
	[3] = { n = 16, budget = 36000 },
	[4] = { n = 16, budget = 60000, near = 1600, far = 3200 },
}
local QUALITY_NATIVE = {
	[1] = { n = 8, budget = 24000 },
	[2] = { n = 16, budget = 50000 },
	[3] = { n = 16, budget = 100000 },
	[4] = { n = 32, budget = 150000, near = 1400, far = 3200, step = 1 / 120, everyFrame = true },
}
-- Ultra for a core that draws at most its simulation's nodes and steps 60 times a second. The core refuses
-- a whole update whose vertex budget is over 150,000 (its Lua input checks).
local ULTRA_PLAIN = { n = 16, budget = 150000, near = 1600, far = 3200 }
local NEAR, FAR = 900, 2200  -- full detail within NEAR, half up to FAR, flat beyond
R.QUALITY, R.QUALITY_NATIVE, R.ULTRA_PLAIN = QUALITY, QUALITY_NATIVE, ULTRA_PLAIN
local AMP_MIN = 0.02         -- summed ripple height (units) below which a tile stays flat
local MAX_SOURCES = 96
local MAX_STRIP = 30000      -- vertices per mesh
local DAMPING = 0.35         -- 1/s: the core's damping (wavesim.h), over rtx_water_interaction_reach
local DROPS_PER_FRAME = 40   -- splash drops coming down that make rings, per frame at most

R.sources = R.sources or {}
R.tracked = R.tracked or {}
R.active = R.active or {}
R.meshes = R.meshes or {}
R.later = R.later or {}      -- impulses waiting for their time (cavities closing)
R.hot = R.hot or {}          -- the entities at the water, or about to be: what the frames look at
R.byId = R.byId or {}        -- the core's number of a body -> what is kept of it
R.dropRings = 0
R.stats = { verts = 0, tiles = 0, ms = 0 }
local sources = R.sources

-- 60 a second by default (30 until GitHub issue 32), so every step of the simulation is drawn.
local rateCvar = CreateClientConVar("rtx_water_interaction_rate", "60",
	true, false, "Ripple geometry updates per second (0: every frame)", 0, 240)
cvars.AddChangeCallback("rtx_water_interaction_rate", function() R.rate = rateCvar:GetFloat() end, "RTXWater")
W.cv.rate = rateCvar

function R.Configure(s)
	if R.native ~= nil and R.native ~= s.native then R.Clear() end
	R.native = s.native
	R.enabled = s.interaction
	R.strength = s.interactionStrength
	R.reach = s.reach
	local q = s.native and QUALITY_NATIVE or QUALITY
	R.quality = q[s.quality] or q[3]
	-- An older core draws at most its simulation's nodes and knows no other step.
	local maxDetail = s.native and tonumber(RTXWaterNative.MaxDetail) or 16
	if s.native and R.quality.n > maxDetail then R.quality = ULTRA_PLAIN end
	R.near, R.far = R.quality.near or NEAR, R.quality.far or FAR
	-- shortest ripple the grid can carry: a bit over two cells per wavelength
	R.minLambda = 2.2 * T / R.quality.n
	R.bullets = s.bullets
	R.rate = rateCvar:GetFloat()
	R.nextUpdate = 0
	-- reach: waves lose their energy over 1 / damping seconds, so they travel that much
	-- further before they die out
	if s.native then
		local waves = { strength = s.interactionStrength, damping = DAMPING / s.reach }
		if maxDetail >= 32 then waves.step = R.quality.step or 1 / 60 end
		RTXWaterNative.SetWaves(waves)
	end
	if not R.enabled then
		R.Clear()
		-- (nobody looks at bodies any more, so nothing is known of them: who is wet dries where he goes)
		if W.Things then W.Things.Clear() end
		for ent, st in pairs(R.tracked) do
			W.Contacts.Leave(ent, st)
			if W.Sounds then W.Sounds.Forget(ent) end
		end
		R.tracked, R.hot, R.byId = {}, {}, {}
	end
end

-- Ripple sources (Lua) or bodies pushing the water (native core).
function R.Count()
	if R.native then return RTXWaterNative.Stats().bodies end
	return #sources
end

---------------------------------------------------------------- sources

-- amp: height in units; lambda: wavelength; speed: ring speed (units/s);
-- decay: amplitude e-folding time (s), times rtx_water_interaction_reach; delay: start later (s)
function R.Add(plane, x, y, amp, lambda, speed, decay, delay)
	-- the native core makes its waves from the bodies themselves
	if not R.enabled or R.native then return end
	amp = amp * (R.strength or 1)
	if amp < 0.01 then return end
	decay = decay * (R.reach or 1)
	if lambda < R.minLambda then
		-- keep the slope when a coarse grid stretches a short ripple
		amp = amp * R.minLambda / lambda
		lambda = R.minLambda
	end
	if #sources >= MAX_SOURCES then table.remove(sources, 1) end
	local ph = math.random(1, 4)
	sources[#sources + 1] = {
		plane = plane, x = x, y = y, t0 = CurTime() + (delay or 0), amp = amp,
		lambda = lambda, tabk = TABSCALE / lambda, speed = speed, decay = decay,
		life = decay * 3.2, P = PTAB[ph], D = DTAB[ph],
	}
end

function R.Clear()
	R.resting = false
	if R.native and RTXWaterNative then RTXWaterNative.ClearRipples() end
	for i = #sources, 1, -1 do sources[i] = nil end
	R.later = {}
	R.SetActive({})
	R.DestroyMeshes()
end

---------------------------------------------------------------- tile selection

local stamp = 0

function R.SetActive(list)
	stamp = stamp + 1
	for _, tile in ipairs(list) do tile.keep = stamp end
	for _, tile in ipairs(R.active) do
		if tile.keep ~= stamp then
			tile.active = false
			tile.block.active = tile.block.active - 1
			tile.block.partDirty = true
		end
	end
	for _, tile in ipairs(list) do
		if not tile.active then
			tile.active = true
			tile.block.active = tile.block.active + 1
			tile.block.partDirty = true
		end
	end
	R.active = list
end

local function liveSources(now)
	local i = 1
	while i <= #sources do
		local s = sources[i]
		local age = now - s.t0
		if age > s.life then
			table.remove(sources, i)
		else
			s.live = age >= 0
			if s.live then
				local r = s.speed * age
				-- geometric spreading taken at the ring, not per vertex
				s.R = r
				s.a = s.amp * exp(-age / s.decay) / sqrt(1 + r / 40)
				s.ga = s.a / s.lambda
				local hi, lo = r + U * s.lambda, r - U * s.lambda
				s.hi, s.hi2, s.lo2 = hi, hi * hi, lo > 0 and lo * lo or -1
			end
			i = i + 1
		end
	end
end

local function selectTiles(eye, fwd, cosView)
	stamp = stamp + 1
	local cand = {}
	for _, s in ipairs(sources) do
		-- Lua's tiles exist while it draws the surface itself (cl_surface.lua's S.EnsureTiles)
		local tiles = s.plane.tiles
		if s.live and s.a >= AMP_MIN * 0.25 and tiles then
			local hi = s.hi
			for gx = floor((s.x - hi) / T), floor((s.x + hi) / T) do
				local tx = gx * T
				local ddx = (s.x < tx) and (tx - s.x) or ((s.x > tx + T) and (s.x - tx - T) or 0)
				local fdx = max(abs(s.x - tx), abs(s.x - tx - T))
				for gy = floor((s.y - hi) / T), floor((s.y + hi) / T) do
					local tile = tiles[tileKey(gx, gy)]
					if tile then
						local ty = gy * T
						local ddy = (s.y < ty) and (ty - s.y) or ((s.y > ty + T) and (s.y - ty - T) or 0)
						local fdy = max(abs(s.y - ty), abs(s.y - ty - T))
						if ddx * ddx + ddy * ddy < s.hi2 and fdx * fdx + fdy * fdy > s.lo2 then
							if tile.mark ~= stamp then
								tile.mark = stamp
								tile.nsrc = 0
								tile.amp = 0
								tile.srcs = tile.srcs or {}
								cand[#cand + 1] = tile
							end
							tile.nsrc = tile.nsrc + 1
							tile.srcs[tile.nsrc] = s
							tile.amp = tile.amp + s.a
						end
					end
				end
			end
		end
	end
	-- keep tiles with visible ripples near the camera and roughly in view
	local keep = {}
	local ex, ey, ez = eye.x, eye.y, eye.z
	local fx, fy, fz = fwd.x, fwd.y, fwd.z
	for _, tile in ipairs(cand) do
		local thr = tile.active and AMP_MIN * 0.5 or AMP_MIN -- hysteresis
		if tile.amp >= thr then
			local dx, dy, dz = tile.x0 + T * 0.5 - ex, tile.y0 + T * 0.5 - ey, tile.plane.z - ez
			local d = sqrt(dx * dx + dy * dy + dz * dz)
			if d < (R.far or FAR) and (d < T * 2 or (dx * fx + dy * fy + dz * fz) > cosView * d) then
				tile.dist = d
				tile.score = tile.amp / (d + 150)
				keep[#keep + 1] = tile
			end
		end
	end
	table.sort(keep, function(a, b) return a.score > b.score end)
	local q = R.quality
	local used, list = 0, {}
	for _, tile in ipairs(keep) do
		local n = tile.dist < (R.near or NEAR) and q.n or max(2, q.n / 2)
		local c = S.TileCells(tile, n)
		local cost = c.verts + 2 * c.nsegs + 3 * c.ntris
		if used + cost <= q.budget then
			tile.n = n
			used = used + cost
			list[#list + 1] = tile
		end
	end
	return list
end

---------------------------------------------------------------- geometry

local H, NX, NY, NZ = {}, {}, {}, {}
local Vt, Nt = Vector(), Vector()

local function evalTile(tile, n)
	local cs = T / n
	local srcs, ns = tile.srcs, tile.nsrc
	local x0, y0 = tile.x0, tile.y0
	local idx = 0
	for j = 0, n do
		local y = y0 + j * cs
		for i = 0, n do
			local x = x0 + i * cs
			local h, gx, gy = 0, 0, 0
			for q = 1, ns do
				local s = srcs[q]
				local dx, dy = x - s.x, y - s.y
				local d2 = dx * dx + dy * dy
				if d2 < s.hi2 and d2 > s.lo2 then
					local d = sqrt(d2)
					local k = floor((d - s.R) * s.tabk + TAB_OFF)
					h = h + s.a * s.P[k]
					if d > 0.01 then
						local g = s.ga * s.D[k] / d
						gx = gx + g * dx
						gy = gy + g * dy
					end
				end
			end
			idx = idx + 1
			H[idx] = h
			local inv = 1 / sqrt(gx * gx + gy * gy + 1)
			NX[idx] = -gx * inv
			NY[idx] = -gy * inv
			NZ[idx] = inv
		end
	end
end

local function vert(x, y, z, nx, ny, nz, inv)
	Vt:SetUnpacked(x, y, z)
	mesh_Position(Vt)
	Nt:SetUnpacked(nx, ny, nz)
	mesh_Normal(Nt)
	mesh_TexCoord(0, x * inv, y * inv)
	mesh_AdvanceVertex()
end

-- Strip of all full cells of the given tiles, rows stitched by repeating a vertex
-- at each end (an even count each, so every triangle keeps the same winding).
local function emitStrip(m, tiles, nverts, inv)
	if m then mesh_Begin(m, MATERIAL_TRIANGLE_STRIP, nverts - 2) else mesh_Begin(MATERIAL_TRIANGLE_STRIP, nverts - 2) end
	local started = false
	local lx, ly, lz, lnx, lny, lnz
	for _, tile in ipairs(tiles) do
		local n = tile.n
		local c = S.TileCells(tile, n)
		evalTile(tile, n)
		local cs = T / n
		local x0, y0, z = tile.x0, tile.y0, tile.plane.z
		local row = n + 1
		local segs = c.segs
		for s = 1, #segs, 3 do
			local j, i0, i1 = segs[s], segs[s + 1], segs[s + 2]
			local ya, yb = y0 + j * cs, y0 + (j + 1) * cs
			local base = j * row + 1
			if started then
				vert(lx, ly, lz, lnx, lny, lnz, inv)
				local a = base + i0
				vert(x0 + i0 * cs, ya, z + H[a], NX[a], NY[a], NZ[a], inv)
			end
			for i = i0, i1 + 1 do
				local x = x0 + i * cs
				local a, b = base + i, base + row + i
				vert(x, ya, z + H[a], NX[a], NY[a], NZ[a], inv)
				vert(x, yb, z + H[b], NX[b], NY[b], NZ[b], inv)
			end
			local b = base + row + i1 + 1
			lx, ly, lz, lnx, lny, lnz = x0 + (i1 + 1) * cs, yb, z + H[b], NX[b], NY[b], NZ[b]
			started = true
		end
		if #c.partial > 0 then
			-- the edge cells are drawn afterwards from a copy of this tile's nodes
			local cnt = (n + 1) * (n + 1)
			local h2, x2, y2, z2 = tile.H or {}, tile.NX or {}, tile.NY or {}, tile.NZ or {}
			for k = 1, cnt do h2[k], x2[k], y2[k], z2[k] = H[k], NX[k], NY[k], NZ[k] end
			tile.H, tile.NX, tile.NY, tile.NZ = h2, x2, y2, z2
		end
	end
	mesh_End()
end

local function edgeVert(tile, n, cs, i, j, x, y, inv)
	local fx, fy = (x - tile.x0) / cs - i, (y - tile.y0) / cs - j
	fx = fx < 0 and 0 or (fx > 1 and 1 or fx)
	fy = fy < 0 and 0 or (fy > 1 and 1 or fy)
	local row = n + 1
	local a = j * row + i + 1
	local b, c, d = a + 1, a + row, a + row + 1
	local w00, w10, w01, w11 = (1 - fx) * (1 - fy), fx * (1 - fy), (1 - fx) * fy, fx * fy
	local Hh, X, Y, Z = tile.H, tile.NX, tile.NY, tile.NZ
	local nx = X[a] * w00 + X[b] * w10 + X[c] * w01 + X[d] * w11
	local ny = Y[a] * w00 + Y[b] * w10 + Y[c] * w01 + Y[d] * w11
	local nz = Z[a] * w00 + Z[b] * w10 + Z[c] * w01 + Z[d] * w11
	local l = 1 / sqrt(nx * nx + ny * ny + nz * nz)
	vert(x, y, tile.plane.z + Hh[a] * w00 + Hh[b] * w10 + Hh[c] * w01 + Hh[d] * w11, nx * l, ny * l, nz * l, inv)
end

local function emitEdges(m, tiles, ntris, inv)
	if m then mesh_Begin(m, MATERIAL_TRIANGLES, ntris) else mesh_Begin(MATERIAL_TRIANGLES, ntris) end
	for _, tile in ipairs(tiles) do
		local n = tile.n
		local c = S.TileCells(tile, n)
		local cs = T / n
		for _, cell in ipairs(c.partial) do
			local i, j = cell.i, cell.j
			for _, p in ipairs(cell.polys) do
				local x1, y1 = p[1], p[2]
				for k = 3, #p - 3, 2 do
					edgeVert(tile, n, cs, i, j, x1, y1, inv)
					edgeVert(tile, n, cs, i, j, p[k + 2], p[k + 3], inv)
					edgeVert(tile, n, cs, i, j, p[k], p[k + 1], inv)
				end
			end
		end
	end
	mesh_End()
end

-- Emits the active tiles, into new IMeshes (cached mode) or straight to the
-- renderer (every-frame mode, meshes == nil). Returns the vertex count.
local function emitAll(meshes, inv)
	local total = 0
	-- strips, split so no mesh exceeds MAX_STRIP vertices
	local chunk, verts, segs = {}, 0, 0
	local edgeTiles, ntris = {}, 0
	local function flush()
		if segs == 0 then return end
		local nv = verts + 2 * (segs - 1)
		local m = meshes and Mesh(S.mat) or nil
		emitStrip(m, chunk, nv, inv)
		if m then meshes[#meshes + 1] = m end
		total = total + nv
		chunk, verts, segs = {}, 0, 0
	end
	for _, tile in ipairs(R.active) do
		local c = S.TileCells(tile, tile.n)
		if verts + c.verts + 2 * c.nsegs > MAX_STRIP then flush() end
		if c.nsegs > 0 then
			chunk[#chunk + 1] = tile
			verts = verts + c.verts
			segs = segs + c.nsegs
		elseif #c.partial > 0 then
			-- an edge-only tile still needs its nodes evaluated for the edge pass
			evalTile(tile, tile.n)
			local cnt = (tile.n + 1) * (tile.n + 1)
			tile.H, tile.NX, tile.NY, tile.NZ = {}, {}, {}, {}
			for k = 1, cnt do tile.H[k], tile.NX[k], tile.NY[k], tile.NZ[k] = H[k], NX[k], NY[k], NZ[k] end
		end
		if #c.partial > 0 then
			edgeTiles[#edgeTiles + 1] = tile
			ntris = ntris + c.ntris
		end
	end
	flush()
	if ntris > 0 then
		local m = meshes and Mesh(S.mat) or nil
		emitEdges(m, edgeTiles, ntris, inv)
		if m then meshes[#meshes + 1] = m end
		total = total + 3 * ntris
	end
	return total
end

function R.DestroyMeshes()
	for _, m in ipairs(R.meshes) do m:Destroy() end
	R.meshes = {}
end

---------------------------------------------------------------- per frame

local cone, coneAt = 0, 0
local function viewCone()
	-- generous: the cached geometry has to cover small turns between updates (GetViewSetup makes
	-- a table of its own: asked for four times a second)
	local now = RealTime()
	if now >= coneAt or now < coneAt - 1 then
		coneAt = now + 0.25
		local vs = render.GetViewSetup and render.GetViewSetup() or nil
		cone = math.cos(math.rad(math.min((vs and vs.fov or 90) * 0.75 + 15, 89)))
	end
	return cone
end

local REST_AFTER = 3 -- s after the last body, drop and wave before RTX Water rests

-- Something will be at the water in a moment: no rest for the next seconds.
function R.Wake(seconds)
	local till = CurTime() + (seconds or REST_AFTER)
	if till > (R.awake or 0) then R.awake = till end
	R.resting = false
end

-- What the native core says of the water under the bodies it was sent (a core that can): how high
-- it stands there and how fast it rises, for cl_contacts.lua and cl_ride.lua.
local function readBodies()
	if not RTXWaterNative.BodyWater then return end
	local out = R.bodyWater or {}
	R.bodyWater = out
	local _, n = RTXWaterNative.BodyWater(out)
	n = tonumber(n) or 0
	for i = 1, #R.hot do
		local st = R.tracked[R.hot[i]]
		if st then st.level, st.rise = nil, nil end
	end
	for k = 0, n - 1 do
		local o = k * 9
		local st = R.byId[out[o + 1]]
		if st then
			st.level, st.rise, st.slopeX, st.slopeY = out[o + 3], out[o + 4], out[o + 5], out[o + 6]
			st.tiltX, st.tiltY, st.waterAt = out[o + 7], out[o + 8], CurTime()
		end
	end
	if W.Ride then W.Ride.Sample(out, n) end
end

-- Called once per frame before the static surface is drawn, so the set of tiles
-- that ripple never disagrees with what the static meshes leave out.
function R.Update()
	if not R.enabled then return end
	if not R.native and not S.built then return end
	local now = CurTime()
	if #R.hot > 0 or #R.later > 0 or R.flying or W.Splash.Busy() then
		R.awake, R.resting = now + REST_AFTER, false
	elseif R.resting then
		return
	elseif now > (R.awake or 0) or now < (R.awake or 0) - 60 then
		-- (the core's stats are those of its last finished update; the Lua path has its sources)
		if R.stats.tiles == 0 and #sources == 0 and not W.Bodies.sentAny
			and not (R.native and RTXWaterNative.Rest and not RTXWaterNative.Rest()) then
			R.resting = true
			return
		end
	end
	local frame = FrameNumber()
	if R.frame == frame then return end
	R.frame = frame
	R.dropRings = 0
	W.Bodies.Step()
	W.Splash.Think()
	if R.native then
		for i = #R.later, 1, -1 do
			local im = R.later[i]
			if now >= im.t then
				RTXWaterNative.AddImpulse(im.plane.index, im.x, im.y, im.depth, im.radius)
				table.remove(R.later, i)
			end
		end
	end
	-- Ultra on the native core shows every step it simulates: an update every frame. So does any
	-- quality while the core has drops in the air.
	local everyFrame = (R.rate or 0) <= 0 or (R.native and (R.flying or R.quality.everyFrame == true))
	local real = RealTime()
	if not everyFrame and real < (R.nextUpdate or 0) then return end
	-- The rate holds its cadence (60 a second gives 60 at 144 frames a second, not one every third frame);
	-- after a pause it starts again from now.
	local interval = everyFrame and 0 or 1 / R.rate
	R.nextUpdate = math.max((R.nextUpdate or 0) + interval, real)
	if R.native then
		local eye, fwd, q = EyePos(), EyeVector(), R.quality
		local verts, tiles, ms, flying = RTXWaterNative.Update(now, eye.x, eye.y, eye.z, fwd.x, fwd.y, fwd.z, viewCone(),
			q.n, q.budget, R.near or NEAR, R.far or FAR)
		R.stats.verts, R.stats.tiles, R.stats.ms = verts or 0, tiles or 0, ms or 0
		R.flying = flying == true
		if #R.hot > 0 then readBodies() end
		return
	end
	local t0 = SysTime()
	liveSources(now)
	if #sources == 0 then
		if #R.active > 0 then R.SetActive({}) end
		R.DestroyMeshes()
		R.stats.verts, R.stats.tiles = 0, 0
		return
	end
	R.SetActive(selectTiles(EyePos(), EyeVector(), viewCone()))
	R.stats.tiles = #R.active
	if not everyFrame then
		local meshes = {}
		R.stats.verts = emitAll(meshes, 1 / S.repeatUnits)
		R.DestroyMeshes()
		R.meshes = meshes
	end
	R.stats.ms = (SysTime() - t0) * 1000
end

-- How far the water stands over its rest height at (x, y): 0 without a core that can say.
function R.Height(plane, x, y)
	if not R.native or R.resting or not RTXWaterNative.Heights or not plane.index then return 0 end
	local q = R.heightQuery or { xy = {}, out = {} }
	R.heightQuery = q
	q.xy[1], q.xy[2] = x, y
	local n = RTXWaterNative.Heights(plane.index, q.xy, q.out)
	return n and n > 0 and q.out[1] or 0
end

function R.Draw()
	if R.native or not R.enabled or #R.active == 0 then return end
	render.SetMaterial(S.mat)
	if (R.rate or 0) <= 0 then
		local t0 = SysTime()
		R.stats.verts = emitAll(nil, 1 / S.repeatUnits)
		R.stats.ms = (SysTime() - t0) * 1000
	else
		for _, m in ipairs(R.meshes) do m:Draw() end
	end
end

---------------------------------------------------------------- who is at the water

-- Entities that can disturb the water are collected as they are created, so a scan never walks
-- every entity of the map. Those near water (tracked) are looked at when they could reach it at the
-- earliest, the others a slice at a time, each twice a second. An entity at the surface, or about
-- to be, is "hot": only hot ones cost anything in a frame (cl_bodies.lua reads where they are).
local SCAN = 0.05         -- seconds between scans
local NEAR_MARGIN = 400   -- units around a water plane's bounds that count as near
local FAR_SLICES = 10     -- scans over which the entities away from water are spread
local HOT = 26            -- units from the surface at which a resting body is hot
local HOT_SPEED = 0.08    -- ... and this many more per unit/s of its speed
local REACH = 64          -- units from the surface up to which the core is told of a body
local LOOK_FAR = 500      -- units beyond the drawn waves up to which a body is looked after

R.candidates = R.candidates or {}

-- What moves by itself or by the game's physics can disturb the water, whoever made it: also the
-- corpses, broken pieces and bodies that only this player's game knows.
local KINDS = {
	prop_physics = true, prop_physics_multiplayer = true, prop_physics_override = true, prop_ragdoll = true,
	["class C_ClientRagdoll"] = true, ["class C_HL2MPRagdoll"] = true, ["class C_PhysPropClientside"] = true,
	func_physbox = true, func_physbox_multiplayer = true, npc_grenade_frag = true, grenade_ar2 = true, rpg_missile = true,
	crossbow_bolt = true, prop_combine_ball = true, npc_satchel = true, npc_tripmine = true,
}
R.KINDS = KINDS

-- Can this kind of entity make waves? (Whether it currently does is checked per look.)
local function candidate(ent)
	if ent:IsPlayer() or ent:IsNPC() or ent:IsNextBot() or ent:IsVehicle() or ent:IsScripted() or ent:IsRagdoll() or ent:IsWeapon() then return true end
	if KINDS[ent:GetClass()] then return true end
	local mt = ent:GetMoveType()
	return (mt == MOVETYPE_VPHYSICS or mt == MOVETYPE_FLYGRAVITY) and (ent:GetModel() or "") ~= ""
end

-- Is it there, seen, and does it move through the world?
local function active(ent)
	if ent:IsDormant() or ent:GetNoDraw() then return false end
	if ent:IsPlayer() then return ent:Alive() and ent:GetObserverMode() == OBS_MODE_NONE end
	if ent:IsNPC() or ent:IsNextBot() or ent:IsVehicle() or ent:IsRagdoll() then return true end
	if ent:IsScripted() or ent:IsWeapon() then return ent:GetMoveType() == MOVETYPE_VPHYSICS and not IsValid(ent:GetParent()) end
	return true
end
R.Active = active

local function nearWater(pos)
	local x, y, z = pos.x, pos.y, pos.z
	for i = 1, #S.planes do
		local plane = S.planes[i]
		local b = plane.bounds
		if x > b[1] - NEAR_MARGIN and x < b[3] + NEAR_MARGIN and y > b[2] - NEAR_MARGIN and y < b[4] + NEAR_MARGIN
			and z > plane.z - NEAR_MARGIN and z < plane.z + NEAR_MARGIN then
			return true
		end
	end
	return false
end

-- Is there water of this plane under a box, or right beside it?
local function overWater(plane, x0, y0, x1, y1, side)
	local cx, cy = (x0 + x1) * 0.5, (y0 + y1) * 0.5
	local has = S.PlaneContains
	return has(plane, cx, cy) or has(plane, x0 - side, cy) or has(plane, x1 + side, cy) or has(plane, cx, y0 - side) or has(plane, cx, y1 + side)
end

-- The water a box is at, or nearest to in height, and the height between them (0: it touches). All water of one height is one
-- plane, whose bounds may span the whole map: only one that has water here counts.
local function nearestPlane(x0, y0, z0, x1, y1, z1, side)
	local best, gap
	for i = 1, #S.planes do
		local p = S.planes[i]
		local b = p.bounds
		if x1 > b[1] - HOT and x0 < b[3] + HOT and y1 > b[2] - HOT and y0 < b[4] + HOT then
			local g = p.z < z0 and z0 - p.z or (p.z > z1 and p.z - z1 or 0)
			if (not best or g < gap) and overWater(p, x0, y0, x1, y1, side) then best, gap = p, g end
		end
	end
	return best, gap
end

local function setHot(ent, st, hot)
	local list = R.hot
	if hot and not st.hotAt then
		list[#list + 1] = ent
		st.hotAt = #list
	elseif not hot and st.hotAt then
		local last = list[#list]
		list[st.hotAt] = last
		list[#list] = nil
		local other = R.tracked[last]
		if other then other.hotAt = st.hotAt end
		st.hotAt, st.c, st.still = nil, nil, false
	end
end

-- Is a body that is at the water within `reach` units of (x, y), from its box?
function R.HotNear(x, y, reach)
	for i = 1, #R.hot do
		local st = R.tracked[R.hot[i]]
		if st and st.x and st.plane then
			local r = reach + 16 * (st.size or 1)
			if (st.x - x) ^ 2 + (st.y - y) ^ 2 < r * r then return true end
		end
	end
	return false
end

local function forget(ent)
	local st = R.tracked[ent]
	if st then
		setHot(ent, st, false)
		if st.entry then R.byId[st.entry[1]] = nil end
		if W.Sounds then W.Sounds.Forget(ent) end
	end
	R.candidates[ent], R.tracked[ent] = nil, nil
end

-- One look at an entity near the water: whether the frames have to watch it, and when to look again.
local function look(ent, st, now, eye)
	local mins, maxs = ent:WorldSpaceAABB()
	local x0, y0, z0, x1, y1, z1 = mins.x, mins.y, mins.z, maxs.x, maxs.y, maxs.z
	local cx, cy, cz = (x0 + x1) * 0.5, (y0 + y1) * 0.5, (z0 + z1) * 0.5
	local dt, speed = now - (st.lookedAt or now), 0
	if dt > 0 and dt < 1.5 then
		st.vx, st.vy, st.vz = (cx - st.x) / dt, (cy - st.y) / dt, (cz - st.z) / dt
		speed = sqrt(st.vx * st.vx + st.vy * st.vy + st.vz * st.vz)
	else
		st.vx, st.vy, st.vz = 0, 0, 0
	end
	st.x, st.y, st.z, st.lookedAt = cx, cy, cz, now
	-- (it lay still, and moves: its parts are read again from the next frame on, cl_bodies.lua)
	if st.still and speed > 20 then W.Bodies.Stir(st, now) end
	st.size = math.Clamp(max(x1 - x0, y1 - y0) / 32, 0.4, 4)
	-- (what was held or lay and is thrown now is faster than on the average since the last look)
	if st.dash then
		speed, st.vx, st.vy, st.vz = max(speed, st.dash), st.dashX, st.dashY, st.dashZ
		st.dash = nil
	end
	local out = 12 + speed * 0.06
	local plane, gap = nearestPlane(x0, y0, z0, x1, y1, z1, out)
	local margin = HOT + HOT_SPEED * speed
	local dx, dy, dz = cx - eye.x, cy - eye.y, cz - eye.z
	local far = (R.far or FAR) + LOOK_FAR
	local seen = dx * dx + dy * dy + dz * dz < far * far
	local at = plane ~= nil and seen and gap <= margin
	st.plane, st.gap = at and plane or nil, gap
	-- In the water when its parts were read last, and not at the surface now: it has sunk, or it is somewhere else (carried off while
	-- nobody looked, or in a dry room under the lake).
	if st.inWater and not at and st.lastPlane then
		local level = st.lastPlane.z
		if z0 > level + 2 or bit.band(util.PointContents(Vector(cx, cy, min(z1, level - 1))), CONTENTS_WATER + CONTENTS_SLIME) == 0 then
			st.inWater, st.head, st.share, st.wetAt = false, false, 0, now
		end
	end
	-- Which side of the surface it was on when it was asked last, wholly over it (1) or under it (2): is it through by the first
	-- sample of its parts, then that one makes the hit (C.Step), as fast as it was.
	if at and not st.hotAt then
		local dz = st.stepAt == now and st.stepZ or 0
		st.side, st.sideAt = (z0 - dz > plane.z and 1) or (z1 - dz < plane.z and 2) or 0, now
	end
	if at then
		-- does the water end near it? Then each part is asked whether it is over water or beside it (cl_contacts.lua).
		local has = S.PlaneContains
		st.edge = not (has(plane, cx, cy) and has(plane, x0 - out, cy) and has(plane, x1 + out, cy) and has(plane, cx, y0 - out) and has(plane, cx, y1 + out))
	end
	st.reach = at and gap <= REACH
	-- (one whose parts nobody can read, because another add-on hides it while the frame is drawn, does not drip for ever)
	if at or (st.dripping and seen and now - (st.ct or 0) < 2) then
		setHot(ent, st, true)
		st.due = now
		return plane
	end
	setHot(ent, st, false)
	-- about the earliest it could be at the surface; what lies still has to be pushed or dropped first
	-- (at the first look its speed is not known: the next look comes at once)
	st.due = now + (dt > 0 and dt < 1.5 and (plane and seen and math.Clamp((gap - HOT) / (speed > 4 and speed + 600 or 300), SCAN, 0.5) or 0.5) or SCAN)
	return nil
end

local function splash(plane, x, y, vz, size)
	local a = math.Clamp(0.1 + vz / 250, 0.1, 3.5) * sqrt(size)
	R.Add(plane, x, y, a * 1.3, 14 * size ^ 0.3, 36, 1.6)
	R.Add(plane, x, y, a, 10, 28, 1.8, 0.1)
	R.Add(plane, x, y, a * 0.5, 7, 20, 2.0, 0.25)
end

-- Without the native core: a wake while a body moves in the water, a ring now and then while it stands.
local function wake(ent, st, now)
	local plane = st.plane
	if not plane or (st.gap or 1) > 0 then return end
	local v = sqrt(st.vx * st.vx + st.vy * st.vy)
	if v > 6 and now >= (st.nextWake or 0) then
		-- a little ahead of the body: its front pushes the water
		local lead = 8 * st.size / max(v, 1)
		R.Add(plane, st.x + st.vx * lead, st.y + st.vy * lead, math.Clamp(v / 250, 0.08, 0.7) * sqrt(st.size), 9, 24, 1.3)
		st.nextWake = now + math.Clamp(0.16 - v / 3000, 0.05, 0.16)
	elseif v <= 6 and now >= (st.nextIdle or 0) and (ent:IsPlayer() or ent:IsNPC()) then
		R.Add(plane, st.x, st.y, 0.08 * st.size, 7, 18, 1.2)
		st.nextIdle = now + 1.2 + math.random() * 1.6
	end
end

local function track(ent)
	local st = { ent = ent, due = 0, thing = not W.Bodies.Animated(ent) }
	-- (who was here before and is still wet)
	local left = W.Contacts.left and W.Contacts.left[ent]
	if left then
		W.Contacts.GoOn(st, left)
		W.Contacts.left[ent] = nil
	end
	R.tracked[ent] = st
	if W.Sounds and not W.Sounds.told then W.Sounds.Ready() end
	return st
end

-- A new entity, or one that came into view: one near the water is watched from now on rather
-- than from its turn in the slices (a prop dropped in may be in the water by then).
local function consider(ent)
	if not IsValid(ent) or not candidate(ent) then return end
	R.candidates[ent] = true
	if not R.tracked[ent] and active(ent) and nearWater(ent:GetPos()) then
		local st = track(ent)
		look(ent, st, CurTime(), EyePos())
		W.Bodies.Want(ent, st)
	end
end

function R.Scan()
	if not R.enabled or #S.planes == 0 then return end
	local now = CurTime()
	R.scanCount = (R.scanCount or 0) + 1
	local eye
	for ent, st in pairs(R.tracked) do
		local go = now >= st.due or now < st.due - 2
		if not st.hotAt and IsValid(ent) then
			-- One question a scan: what has begun to move is looked at now, at the speed it has now. (Thrown at 1,400 units a
			-- second it is through the water before its next look would be due.)
			local at = ent:GetPos()
			local x, y, z, t = at.x, at.y, at.z, now - (st.askedAt or now)
			if t > 0 and t < 0.5 then
				local dx, dy, dz = x - st.px, y - st.py, z - st.pz
				if abs(dx) + abs(dy) + abs(dz) > 1.5 then
					go, st.dash, st.dashX, st.dashY, st.dashZ = true, sqrt(dx * dx + dy * dy + dz * dz) / t, dx / t, dy / t, dz / t
				end
				st.stepZ, st.stepAt = dz, now
			end
			st.px, st.py, st.pz, st.askedAt = x, y, z, now
		end
		if go then
			if not IsValid(ent) then
				forget(ent)
			elseif active(ent) and nearWater(ent:GetPos()) then
				eye = eye or EyePos()
				if look(ent, st, now, eye) and not R.native then wake(ent, st, now) end
				W.Bodies.Want(ent, st)
				if st.entry then R.byId[st.entry[1]] = st end
			else
				W.Contacts.Leave(ent, st)
				setHot(ent, st, false)
				if st.entry then R.byId[st.entry[1]] = nil end
				R.tracked[ent] = nil
			end
		end
	end
	local slice, i = R.scanCount % FAR_SLICES, 0
	for ent in pairs(R.candidates) do
		i = i + 1
		if i % FAR_SLICES == slice and not R.tracked[ent] then
			if not IsValid(ent) then
				forget(ent)
			elseif active(ent) and nearWater(ent:GetPos()) then
				track(ent)
			end
		end
	end
	if #R.hot > 0 then R.Wake() end
	-- shapes (for the core and the contacts) are made here, outside the frame
	W.Bodies.Prepare()
	if next(R.tracked) then W.Clouds.Prepare() end
	if #W.Under.list > 0 then W.Under.Think(now) end
	if #W.Reach.later > 0 then W.Reach.Think(now) end
end

---------------------------------------------------------------- going in and coming out

-- Going in, a body opens a cavity in the water, wider and deeper the harder it hits, which closes
-- about 1.4 sqrt(D / g) later into waves that grow with the speed. (The core's push of the body's
-- shape alone makes the same waves however fast it comes in; the cavity's impulse, landing while
-- that push is still forming, would make them smaller instead.) Coming out, a body lifts the water
-- under it, which falls back. Everything grows from nothing with speed: there is no speed below
-- which a body makes no wave, only one below which there is nothing to see.

local gravity = GetConVar("sv_gravity")
R.CLOSE = 1.4 -- a cavity closes this many sqrt(D / g) after the hit

-- The parts of a hit (cl_contacts.lua's events) as one thing: the middle, length and width of what met the
-- water and the axis it lies along, from the plans of the parts. Fills h.
local function gather(h, E, count, stride, what)
	local A, mx, my, xx, yy, xy = h.area, h.x, h.y, 0, 0, 0
	for p = 0, (count - 1) * stride, stride do
		if E[p + 1] == what then
			local a, dx, dy = E[p + 8], E[p + 3] - mx, E[p + 4] - my
			-- a box's plan has a third of its half axes' squares about its middle
			local ax, ay, bx, by, cx, cy = E[p + 10], E[p + 11], E[p + 12], E[p + 13], E[p + 14], E[p + 15]
			xx = xx + a * (dx * dx + (ax * ax + bx * bx + cx * cx) / 3)
			yy = yy + a * (dy * dy + (ay * ay + by * by + cy * cy) / 3)
			xy = xy + a * (dx * dy + (ax * ay + bx * by + cx * cy) / 3)
		end
	end
	xx, yy, xy = xx / A, yy / A, xy / A
	local angle = 0.5 * math.atan2(2 * xy, xx - yy)
	local ux, uy = math.cos(angle), math.sin(angle)
	local along = xx * ux * ux + 2 * xy * ux * uy + yy * uy * uy
	h.ux, h.uy = ux, uy
	h.len, h.wid = 2 * sqrt(3 * max(along, 1)), 2 * sqrt(3 * max(xx + yy - along, 1))
end
R.Gather = gather

-- Impulses along what went in: one where it is round or square, a row along a long one, each as wide
-- as it is. A few parts far apart (two feet) make one each.
local function eachDent(h, E, count, stride, what, fn)
	if h.count > 1 and h.count <= 3 and h.area < 0.4 * h.len * h.wid then
		for p = 0, (count - 1) * stride, stride do
			if E[p + 1] == what then fn(h, E[p + 3], E[p + 4], sqrt(E[p + 8]) * 0.5) end
		end
		return
	end
	local wid = max(min(h.wid, h.len), 2)
	-- (a body with its arms out covers less than the box round it)
	local re = min(wid * 0.5, sqrt(h.area) * 0.75)
	local n = math.Clamp(math.floor(h.len / max(2 * re, 2) + 0.5), 1, 8)
	local step = n > 1 and (h.len - 2 * re) / (n - 1) or 0
	for i = 1, n do
		local s = (i - (n + 1) * 0.5) * step
		fn(h, h.x + h.ux * s, h.y + h.uy * s, re)
	end
end
R.EachDent = eachDent

local function dent(h, x, y, re)
	local speed = h.speed
	if not R.native then
		splash(h.plane, x, y, speed, math.Clamp(re / 16, 0.4, 4))
		return
	end
	local g = gravity and gravity:GetFloat() or 600
	local sigma = min(re * (1 + sqrt(speed / 600)) + 4 * sqrt(speed / 300), 480) -- (the core takes 512 at most)
	local k = 0.55 * W.Splash.Amount(speed) * min(1, sqrt(16 / re))
	local depth = 0.35 * math.tanh(k / 0.35) * sigma * (R.strength or 1) * W.Splash.Jit(0.15)
	if depth <= 0.01 or #R.later >= 200 then return end
	-- along the body's path from where it went in, when that was at a slant
	local shift = 0.5 * re / sqrt(h.vx * h.vx + h.vy * h.vy + speed * speed)
	R.later[#R.later + 1] = { t = CurTime() + R.CLOSE * sqrt(2 * re / g), plane = h.plane,
		x = x + h.vx * shift, y = y + h.vy * shift, depth = depth, radius = sigma }
end

-- Parts of a body hit the water (h: cl_contacts.lua's C.hit, with the events it was made of).
function R.Hit(h, E, count, stride)
	gather(h, E, count, stride, 1)
	if h.speed > 90 and h.area > 60 then R.Stir() end
	eachDent(h, E, count, stride, 1, dent)
end

local function lift(h, x, y, re)
	local E = W.Splash.Amount(h.speed)
	if R.native then
		-- the water it lifts: a suction under it for one step
		-- (no more than a third of its width, however fast it was torn out)
		local sigma = min(re * 1.2 + 2, 480)
		RTXWaterNative.AddImpulse(h.plane.index, x, y, -0.35 * math.tanh(0.25 * E / 0.35) * sigma * (R.strength or 1), sigma)
	else
		R.Add(h.plane, x, y, (0.1 + 0.5 * E) * math.Clamp(re / 16, 0.4, 4), 9, 24, 1.2)
	end
end

-- Parts of a body left the water, going up.
function R.Pull(h, E, count, stride)
	gather(h, E, count, stride, 2)
	if h.speed > 90 and h.area > 60 then R.Stir() end
	eachDent(h, E, count, stride, 2, lift)
end

-- Something stirs the water so that others feel it (cl_ride.lua).
function R.Stir() R.stirredAt = CurTime() end

-- A blast at (x, y), `depth` units from the surface (under it positive), with the reach the game gives it: a
-- wide dent that throws a ring outwards.
function R.Blast(plane, x, y, depth, radius)
	R.Wake(6)
	R.Stir()
	local size = math.Clamp(radius / 200, 0.2, 2)
	local near = math.Clamp(1 - abs(depth) / max(radius, 1), 0, 1)
	if near <= 0 then return end
	if R.native then
		local s = R.strength or 1
		RTXWaterNative.AddImpulse(plane.index, x, y, min(13 * size * near * s, 26), 42 * size)
		R.later[#R.later + 1] = { t = CurTime() + 0.35, plane = plane, x = x, y = y, depth = min(16 * size * near * s, 40), radius = 22 * size }
	else
		splash(plane, x, y, 900 * near, 4 * size)
	end
	W.Splash.Blast(plane, x, y, depth, size, near)
end

-- Something blew up at pos (cl_sounds.lua hears it): the nearest water within its reach is thrown up.
local BLAST = 200 -- units: the reach of a hand grenade
-- late: it is only the thing that has gone (R.Burst); what was heard of it counts first.
function R.BlastAt(pos, under, late)
	if not R.enabled then return end
	local now = CurTime()
	local last = R.lastBlast
	-- (one explosion can have two sounds)
	if last and now - last.t < (late and 0.6 or 0.12) and now >= last.t and abs(last.x - pos.x) + abs(last.y - pos.y) + abs(last.z - pos.z) < (late and 200 or 40) then return end
	R.lastBlast = { t = now, x = pos.x, y = pos.y, z = pos.z }
	local plane, depth
	for _, p in ipairs(S.planes) do
		local d = p.z - pos.z
		if abs(d) < BLAST and (d > -4 or not under) and (not plane or abs(d) < abs(depth)) and S.PlaneContains(p, pos.x, pos.y) then plane, depth = p, d end
	end
	if plane then R.Blast(plane, pos.x, pos.y, depth, BLAST) end
end

-- A blast is noticed by its sound (cl_sounds.lua). Where another add-on answers for that sound first, a muffler for instance, nobody
-- hears of it: then the thing itself tells, when it is gone. (Only what goes by nothing but its blast.)
local BURSTS = { npc_grenade_frag = true, grenade_ar2 = true, rpg_missile = true }
function R.Burst(ent)
	if not R.enabled or not IsValid(ent) or not BURSTS[ent:GetClass()] then return end
	local pos = ent:GetPos()
	-- (a moment later, for the sound may still come)
	timer.Simple(0.05, function() if W.running then R.BlastAt(pos, false, true) end end)
end

-- White water on the surface: a disc of `radius` units at (x, y), or a ring from `inner` on, amount 0 to 1. The renderer
-- keeps it, spreads it and lets it fade; an older one has no foam. (The core foams the splashes of bodies by itself.)
function R.Foam(plane, x, y, radius, amount, inner)
	-- (how strongly foam shows is the renderer's: the player's percent goes there)
	if W.Share("foam") <= 0 or not R.native or not RTXWaterNative.Foam or not plane.index then return false end
	return RTXWaterNative.Foam(plane.index, x, y, radius, amount, inner or 0)
end

-- A splash drop of radius r coming down on the water at `speed`.
function R.Drop(plane, x, y, r, speed)
	if not R.enabled or R.dropRings >= DROPS_PER_FRAME then return end
	R.dropRings = R.dropRings + 1
	local k = min(speed / 250, 2)
	if R.native then
		RTXWaterNative.AddImpulse(plane.index, x, y, 0.25 * r * k * (R.strength or 1), max(1.5, 2 * r))
	elseif r >= 0.4 and R.dropRings <= 4 then
		R.Add(plane, x, y, 0.08 * r * k, 5, 18, 0.6)
	end
end

---------------------------------------------------------------- bullets

-- A bullet went into the water at (x, y) of plane, along dir; power is 1 for a pistol round,
-- more for heavier ones. A pressure impulse, of which the simulation makes the crater and its
-- train of rings, and a spout of spray.
function R.Shot(plane, x, y, dir, power)
	R.Wake()
	if R.native then
		-- the cavity runs along the shot's path under the water: at a slant, a row of dents
		-- along it, 3 units apart
		local hz = sqrt(dir.x * dir.x + dir.y * dir.y)
		local n = 1 + math.floor(2 * hz + 0.5)
		local sx, sy = hz > 1e-3 and dir.x / hz * 3 or 0, hz > 1e-3 and dir.y / hz * 3 or 0
		for i = 0, n - 1 do
			RTXWaterNative.AddImpulse(plane.index, x + sx * i, y + sy * i, 2.0 * (R.strength or 1) * power / n, 3.0 * sqrt(power))
		end
	else
		R.Add(plane, x, y, 0.6 * power, 6, 28, 1.0)
		R.Add(plane, x, y, 0.3 * power, 10, 34, 1.2, 0.05)
	end
	W.Splash.Shot(plane, x, y, dir, power)
end

-- The server reports every shot that reaches the water (sv_bullets.lua).
net.Receive("rtx_water_shots", function()
	for _ = 1, net.ReadUInt(5) do
		local pos, dir, power = net.ReadVector(), net.ReadNormal(), net.ReadUInt(8) / 32
		if R.enabled and R.bullets then
			local plane = S.PlaneAt(pos.x, pos.y, pos.z - 4, pos.z + 4)
			if plane then R.Shot(plane, pos.x, pos.y, dir, power) end
		end
	end
end)

-- On a server without RTX Water, the shots this client predicts (its own, in multiplayer)
-- are all it sees.
local function onBullets(ent, data)
	if not (R.enabled and R.bullets) or not data.Src or not data.Dir then return end
	if util.NetworkStringToID("rtx_water_shots") ~= 0 or not IsFirstTimePredicted() then return end
	local dir = data.Dir:GetNormalized()
	local hit = S.RayHit(data.Src, dir, min(data.Distance or 32768, 32768))
	if not hit then return end
	-- only if the shot reaches the water before anything solid
	local tr = util.TraceLine({ start = data.Src, endpos = data.Src + dir * hit.t, mask = MASK_SHOT, filter = ent })
	if tr.Hit then return end
	R.Shot(hit.plane, hit.x, hit.y, dir, 1)
end

function R.Start()
	R.tracked, R.candidates, R.byId = {}, {}, {}
	R.hot, R.resting, R.flying = {}, false, false
	for _, ent in ipairs(ents.GetAll()) do consider(ent) end
	-- an entity's class and type are settled a tick after it is created
	hook.Add("OnEntityCreated", "RTXWater_Candidates", function(ent)
		timer.Simple(0, function() consider(ent) end)
	end)
	hook.Add("EntityRemoved", "RTXWater_Candidates", function(ent, whole)
		if not whole then R.Burst(ent) end
		forget(ent)
	end)
	-- (one of the game's own characters dies: its body is as wet as it was)
	hook.Add("CreateClientsideRagdoll", "RTXWater_SameBody", function(ent, body) W.SameBody(ent, body) end)
	hook.Add("NotifyShouldTransmit", "RTXWater_Candidates", function(ent, transmit)
		if transmit then timer.Simple(0, function() consider(ent) end) end
	end)
	timer.Create("RTXWater_Scan", SCAN, 0, function()
		local t0 = SysTime()
		R.Scan()
		W.perf.scan = W.perf.scan * 0.95 + (SysTime() - t0) * 0.05
	end)
	hook.Add("EntityFireBullets", "RTXWater_Bullets", function(ent, data) onBullets(ent, data) end)
end

function R.Stop()
	R.enabled = false
	timer.Remove("RTXWater_Scan")
	hook.Remove("OnEntityCreated", "RTXWater_Candidates")
	hook.Remove("EntityRemoved", "RTXWater_Candidates")
	hook.Remove("CreateClientsideRagdoll", "RTXWater_SameBody")
	hook.Remove("NotifyShouldTransmit", "RTXWater_Candidates")
	hook.Remove("EntityFireBullets", "RTXWater_Bullets")
	R.Clear()
	R.tracked, R.candidates, R.byId = {}, {}, {}
	R.hot, R.resting, R.flying = {}, false, false
	if W.Bodies then W.Bodies.Reset() end
	if W.Splash then W.Splash.Clear() end
	if W.Under then W.Under.Clear() end
	if W.Reach then W.Reach.Clear() end
	if W.Things then W.Things.Clear() end
end
