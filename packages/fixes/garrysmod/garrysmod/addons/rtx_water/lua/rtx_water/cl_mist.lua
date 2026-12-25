-- RTX Water, mist: the finest part of a splash, too fine to see as drops. It hangs over the place for a second
-- or two, drifts and is gone. Soft, see-through, white sprites, which the renderer lights as it lights
-- everything (sun, shade, lamps, and from behind: then it glows). A renderer that cannot light sprites
-- under the package's sky draws them black, so there is no mist with one (M.Ready).
--
-- All puffs are one mesh a frame, PUFFS quads at most; nothing while there are none.

local W = RTXWater
local M = W.Mist or {}
W.Mist = M

local sqrt, min, max, abs, sin, cos, exp, random = math.sqrt, math.min, math.max, math.abs, math.sin, math.cos, math.exp, math.random
local TAU = 2 * math.pi

local PUFFS = 48
local FAR = 1800
local DRAG = 3.2           -- 1/s: fine spray stops at once in the air
local SINK = 9             -- units/s at which it settles

M.puffs = {}
M.pool = {}

-- Is a see-through sprite lit? Not while the player has that light switched off (New effects, "Light on smoke, dust and
-- spray"). Else by a renderer that can: the one that can also shows wet things, and the native core finds that out by itself.
-- (The option rtx.gmod.particleLight is the player's: it is neither asked for by setting it nor changed.)
function M.Ready()
	local lit = GetConVar("nativeloader_lit_smoke")
	if lit and not lit:GetBool() then return false end
	if M.ready == nil then
		local stats = W.state and W.state.native and RTXWaterNative and RTXWaterNative.Stats and RTXWaterNative.Stats()
		if not stats then return false end
		M.ready = stats.rendererKnowsWet == true
	end
	return M.ready
end

function M.Configure(s)
	M.enabled = W.Splash.enabled == true and M.Ready()
	M.strength = s.splashStrength
	if not M.enabled then
		M.Clear()
		return
	end
	if not M.mat then
		M.mat = CreateMaterial("RTXWater_Mist", "UnlitGeneric", { ["$basetexture"] = RTXWater_Data.spray.mist.texture,
			["$translucent"] = 1, ["$vertexcolor"] = 1, ["$vertexalpha"] = 1, ["$nocull"] = 1 })
	end
end

cvars.AddChangeCallback("nativeloader_lit_smoke", function() if W.ScheduleRefresh then W.ScheduleRefresh() end end, "RTXWater_Mist")

function M.Clear()
	for i = #M.puffs, 1, -1 do
		M.pool[#M.pool + 1] = M.puffs[i]
		M.puffs[i] = nil
	end
end

function M.Busy() return #M.puffs > 0 end

-- One puff at (x, y, z) moving off with (vx, vy, vz), `size` units across at first and `grow` more in time. base: the height
-- of the water under it; its picture stays over that, which would cut it off in a straight line.
function M.Puff(x, y, z, vx, vy, vz, size, grow, alpha, life, base)
	local puffs = M.puffs
	if #puffs >= PUFFS then return end
	local p = M.pool[#M.pool]
	if p then M.pool[#M.pool] = nil else p = {} end
	p.x, p.y, p.z, p.vx, p.vy, p.vz, p.size, p.grow, p.alpha, p.life = x, y, z, vx, vy, vz, size, grow, alpha, life
	p.r, p.g, p.b, p.sink, p.base = 232, 236, 238, SINK, base
	p.t0, p.turn, p.spin, p.cell = CurTime(), random() * TAU, (random() - 0.5) * 0.5, random(0, 3)
	puffs[#puffs + 1] = p
	return p
end

local function near(x, y, z)
	local e = EyePos()
	return (x - e.x) ^ 2 + (y - e.y) ^ 2 + (z - e.z) ^ 2 < FAR * FAR
end

-- Parts of a body hit the water (h: cl_contacts.lua's C.hit, with its length, width and axis).
function M.Hit(h)
	if not M.enabled or h.speed < 150 or h.area < 60 or not near(h.x, h.y, h.plane.z) then return end
	local power, share = min((h.speed - 100) / 400, 1.3) * sqrt(min(M.strength, 3)), W.Share("mist")
	local D = sqrt(h.area)
	local n = share > 0 and math.floor(min(2 + D * 0.35, 11) * min(power, 1) * share + random()) or 0
	for _ = 1, n do
		local s, t = (random() - 0.5) * h.len, (random() - 0.5) * h.wid
		-- (it stays low, round the foot of the crown: over it, it would look like smoke)
		local a, up = random() * TAU, (40 + 90 * random()) * power
		local out = up * (0.6 + 0.9 * random())
		M.Puff(h.x + h.ux * s - h.uy * t, h.y + h.uy * s + h.ux * t, h.plane.z + 5 + 8 * random(), cos(a) * out + h.vx * 0.2, sin(a) * out + h.vy * 0.2, up,
			12 + 0.5 * D, 30 + 1.1 * D, 22 + 26 * power * random(), 0.9 + 1.1 * random(), h.plane.z)
	end
end

function M.Shot(plane, x, y, power)
	if not M.enabled or W.Share("mist") <= 0 or not near(x, y, plane.z) then return end
	M.Puff(x, y, plane.z + 6, 0, 0, 170 * power, 7, 18, 40, 0.8, plane.z)
end

function M.Blast(plane, x, y, size)
	if not M.enabled or not near(x, y, plane.z) then return end
	for _ = 1, 22 * W.Share("mist") do
		local a, up = random() * TAU, 150 + 700 * random()
		local out = 60 + 260 * random()
		M.Puff(x + cos(a) * 20 * size, y + sin(a) * 20 * size, plane.z + 12, cos(a) * out, sin(a) * out, up * sqrt(size), 45 * size, 120 * size, 40 + 40 * random(), 1.6 + 2 * random(), plane.z)
	end
end

local V = Vector()
local position, texcoord, color, advance = mesh.Position, mesh.TexCoord, mesh.Color, mesh.AdvanceVertex

function M.Draw()
	local puffs = M.puffs
	local n = #puffs
	if n == 0 or not M.mat then return end
	local now = CurTime()
	for i = n, 1, -1 do
		local p = puffs[i]
		local t = now - p.t0
		if t >= p.life or t < -0.5 then
			M.pool[#M.pool + 1] = p
			puffs[i] = puffs[n]
			puffs[n] = nil
			n = n - 1
		end
	end
	if n == 0 then return end
	local a = EyeAngles()
	local r, u = a:Right(), a:Up()
	local rx, ry, rz, ux, uy, uz = r.x, r.y, r.z, u.x, u.y, u.z
	render.SetMaterial(M.mat)
	mesh.Begin(MATERIAL_QUADS, n)
	for i = 1, n do
		local p = puffs[i]
		local t = max(now - p.t0, 0)
		local s = (1 - exp(-DRAG * t)) / DRAG
		local x, y, z = p.x + p.vx * s, p.y + p.vy * s, p.z + p.vz * s - p.sink * t
		local half = 0.5 * (p.size + p.grow * (1 - exp(-2.2 * t)))
		if p.base then z = max(z, p.base + 0.75 * half * abs(uz)) end -- (the rim of a puff is next to nothing)
		local cr, cg, cb = p.r, p.g, p.b
		local left = 1 - t / p.life
		local alpha = p.alpha * min(t / 0.05, 1) * left * sqrt(left)
		local ca, sa = cos(p.turn + p.spin * t) * half, sin(p.turn + p.spin * t) * half
		local ax, ay, az = rx * ca + ux * sa, ry * ca + uy * sa, rz * ca + uz * sa
		local bx, by, bz = ux * ca - rx * sa, uy * ca - ry * sa, uz * ca - rz * sa
		local u0, v0 = p.cell % 2 * 0.5 + 0.004, (p.cell >= 2 and 0.5 or 0) + 0.004
		local u1, v1 = u0 + 0.492, v0 + 0.492
		V:SetUnpacked(x - ax + bx, y - ay + by, z - az + bz)
		position(V) texcoord(0, u0, v0) color(cr, cg, cb, alpha) advance()
		V:SetUnpacked(x + ax + bx, y + ay + by, z + az + bz)
		position(V) texcoord(0, u1, v0) color(cr, cg, cb, alpha) advance()
		V:SetUnpacked(x + ax - bx, y + ay - by, z + az - bz)
		position(V) texcoord(0, u1, v1) color(cr, cg, cb, alpha) advance()
		V:SetUnpacked(x - ax - bx, y - ay - by, z - az - bz)
		position(V) texcoord(0, u0, v1) color(cr, cg, cb, alpha) advance()
	end
	mesh.End()
end
