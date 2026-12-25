-- RTX Water, white water without a native core that can let it fly (none installed, an older one, rtx_water_native 0):
-- the clouds cl_white.lua throws are drawn from here. The clear strings, drips and drops are the core's alone.
--
-- Everything in a cloud leaves one point at one moment, each card with its own speed. After t seconds a
-- card is at (its speed) times s(t), plus what gravity has pulled all of them down alike, with air drag
-- too. So a cloud is ONE fixed mesh in the space of speeds, drawn under a matrix that grows with s(t): one
-- draw, no work for each card. What does change, which moment of the tearing the cards show and which have
-- fallen back into the water already, comes from STAGES meshes that take turns. The clock is the fall itself: u runs
-- from 0 at the hit to 1 when the fastest card is back at the surface, and a card thrown at the share w of the fastest
-- speed is back at u = w, whatever the speed, the gravity and the drag.
--
-- Drops do not grow while they fly: a card grows with its cloud only until it has its real size (CARD units);
-- from then on only as its own drops draw apart, which the picture shows as smaller ones. How large that is
-- against the cloud depends on the speed, and a bottle throws smaller clumps than a crate, a blast larger ones: so
-- there is a set of meshes for each class of speeds and each of three sizes, made when it is first needed.

local W = RTXWater
local C = W.Clouds or {}
W.Clouds = C

local sqrt, exp, sin, cos, min, max, floor = math.sqrt, math.exp, math.sin, math.cos, math.min, math.max, math.floor
local random = math.random
local TAU = 2 * math.pi

local STAGES = 20         -- meshes a cloud runs through, closer together at the beginning
local BEND = 1.6
local CLASSES, CLASS_LOW, CLASS_STEP = 6, 90, 1.5 -- speed classes: 90, 135, 200, 300, 460, 680 units/s
local ROWS, COLUMNS = 8, 4 -- of the picture: moments of the tearing, clumps of spray
local AIR_ROWS, AIR_COLUMNS = 4, 4 -- ... of the bubbles: dense to few, clusters
local CARDS = 32          -- cards of a cloud
local CARD = { 2.2, 8.5, 20 } -- half a card's side in units: of a small splash, a large one, a blast
local CARD_REL = 0.32     -- ... and at most this share of its cloud's size
local MAX = 56            -- clouds in the air at most
local CLOSE = 14          -- units from the camera within which none is drawn
local DRAG = 0.55         -- 1/s
local BUILD = 2           -- meshes made in one scan until the usual ones are there

-- Kinds of clouds (cl_white.lua's numbers): { how many, how they are thrown: along the way out, along the outline, up }
local COLUMN, BREATH = 3, 5
local KINDS = {
	{ count = 2, throw = function(q, g) return q * (0.27 + 0.15 * g()), q * 0.24 * g(), q * (0.93 + 0.07 * g()) end },
	{ count = 1, throw = function(q, g) return q * (0.95 + 0.12 * g()), q * 0.30 * g(), q * (0.34 + 0.12 * g()) end, top = 0.55 },
	{ count = 1, throw = function(q, g) return q * 0.075 * g(), q * 0.075 * g(), q end },
	-- a breath: a loose string going up, the same from the mouth to the surface
	[BREATH] = { count = 2, cards = 5, throw = function(q, g) return 0.16 * g(), 0.16 * g(), q - 0.5 end },
}
local EVERY = { 1, 2, COLUMN, BREATH }

C.list, C.pool = {}, {}
C.meshes = C.meshes or {}
local clouds = C.list

local gravity = GetConVar("sv_gravity")
local function grav() return gravity and gravity:GetFloat() or 600 end

---------------------------------------------------------------- the meshes

local V, N = Vector(), Vector()

-- The same dice for each stage of a cloud: its cards stay the same ones. (Two fixed functions with their state in
-- a table: made anew for each mesh they would have LuaJIT compile the builder again each time, ADR 0521.)
local DICE = { x = 1, spare = false }
local function roll()
	DICE.x = (DICE.x * 16807) % 2147483647
	return DICE.x / 2147483647
end
local function gauss()
	local g = DICE.spare
	if g then
		DICE.spare = false
		return g
	end
	local a, b = sqrt(-2 * math.log(max(roll(), 1e-6))), TAU * roll()
	DICE.spare = min(max(a * sin(b), -1.6), 1.6)
	return min(max(a * cos(b), -1.6), 1.6)
end

local CORNERS = { -1, -1, 1, -1, 1, 1, -1, 1 }
local ORDER = { 1, 2, 3, 1, 3, 4 }

-- The clock at the middle of a stage, and the stage of a clock.
local function clockOf(stage) return ((stage - 0.5) / STAGES) ^ BEND end
local function stageOf(u) return min(max(floor(max(u, 0) ^ (1 / BEND) * STAGES) + 1, 1), STAGES) end

local function classOf(speed)
	return min(max(floor(math.log(max(speed, 1) / CLASS_LOW) / math.log(CLASS_STEP) + 1.5), 1), CLASSES)
end

local function build(kind, variant, class, grade, stage)
	local k = KINDS[kind]
	DICE.x, DICE.spare = 7919 * kind + 104729 * variant, false
	local u = clockOf(stage)
	-- the cloud's size at that moment, for the middle speed of the class under the game's usual gravity
	local v = CLASS_LOW * CLASS_STEP ^ (class - 1)
	local along = 2 * u * (k.top or 1) * v / 600
	local size = min(CARD_REL, CARD[grade] * (0.9 + 1.1 * u) / (v * ((1 - exp(-DRAG * along)) / DRAG + 0.008)))
	local rows, columns = k.cards and AIR_ROWS or ROWS, k.cards and AIR_COLUMNS or COLUMNS
	local row = min(floor(u ^ 0.8 * rows), rows - 1)
	if k.cards then size, row = 0.32, 2 + variant % 2 end
	local m = Mesh(k.cards and C.airMat or C.mat)
	mesh.Begin(m, MATERIAL_TRIANGLES, CARDS * 2)
	for i = 1, CARDS do
		-- most of the water is slow, little of it flies high
		local q = 0.14 + 0.86 * ((i - roll()) / CARDS) ^ 0.85
		local x, y, z = k.throw(q, gauss)
		local s = size * (0.6 + 0.75 * roll())
		-- spray is drawn out along its way: fingers rather than balls, the furthest the largest
		local long, across = s, s
		if not k.cards then
			s = s * (0.8 + 0.45 * q)
			long, across = s * 1.4, s * 0.85
		end
		-- the card's upright along its way (the picture is drawn out along it), its face anywhere round that
		local l = 1 / max(sqrt(x * x + y * y + z * z), 1e-3)
		local ux, uy, uz = x * l + 0.35 * gauss(), y * l + 0.35 * gauss(), z * l + 0.2 * gauss()
		l = 1 / max(sqrt(ux * ux + uy * uy + uz * uz), 1e-3)
		ux, uy, uz = ux * l, uy * l, uz * l
		local nx, ny, nz = gauss() + 0.8, gauss(), 0.5 * gauss()
		local d = nx * ux + ny * uy + nz * uz
		nx, ny, nz = nx - d * ux, ny - d * uy, nz - d * uz
		l = 1 / max(sqrt(nx * nx + ny * ny + nz * nz), 1e-3)
		nx, ny, nz = nx * l, ny * l, nz * l
		local rx, ry, rz = uy * nz - uz * ny, uz * nx - ux * nz, ux * ny - uy * nx
		local column, turn = floor(roll() * columns), roll() < 0.5 and -1 or 1
		-- back in the water: gone (its place in the mesh stays, without a surface)
		if k.cards then
			if i > k.cards then s = 0 end
		elseif z < u * (k.top or 1) - s * 0.5 then
			s = 0
		end
		if s == 0 then long, across = 0, 0 end
		local u0, v0 = column / columns, row / rows
		local e = 1 / (columns * 256)
		for j = 1, 6 do
			local c = ORDER[j]
			local a, b = CORNERS[2 * c - 1], CORNERS[2 * c]
			a, b = a * across, b * long
			V:SetUnpacked(x + rx * a + ux * b, y + ry * a + uy * b, z + rz * a + uz * b)
			mesh.Position(V)
			N:SetUnpacked(nx, ny, nz)
			mesh.Normal(N)
			mesh.TexCoord(0, u0 + (0.5 + 0.5 * CORNERS[2 * c - 1] * turn) * (1 / columns - 2 * e) + e, v0 + (0.5 - 0.5 * CORNERS[2 * c]) * (1 / rows - 2 * e) + e)
			mesh.Color(255, 255, 255, 255)
			mesh.AdvanceVertex()
		end
	end
	mesh.End()
	return m
end

local function keyOf(kind, variant, class, grade, stage)
	return (((kind * 10 + variant) * 10 + class) * 10 + grade) * 100 + stage
end

local function meshOf(kind, variant, class, grade, stage)
	local key = keyOf(kind, variant, class, grade, stage)
	local m = C.meshes[key]
	if not m then
		m = build(kind, variant, class, grade, stage)
		C.meshes[key] = m
	end
	return m
end

-- Called by the scan, outside the frame, once something is near water: makes the usual ones a few at a time, those of
-- large splashes first. (Others are made when a splash needs them, one a stage.)
function C.Prepare()
	if C.ready or not C.enabled then return end
	local left = BUILD
	for grade = 2, 1, -1 do
		for _, kind in ipairs(EVERY) do
			local air = kind == BREATH
			for class = air and 1 or grade + 1, air and (grade == 2 and 1 or 0) or grade + 3 do
				for variant = 1, KINDS[kind].count do
					for stage = 1, air and 1 or STAGES do
						if not C.meshes[keyOf(kind, variant, class, grade, stage)] then
							if left == 0 then return end
							left = left - 1
							meshOf(kind, variant, class, grade, stage)
						end
					end
				end
			end
		end
	end
	C.ready = true
end

-- on: white water is wanted, and no core lets it fly.
function C.Configure(on)
	C.enabled = on
	if on and not C.mat then
		C.mat = CreateMaterial("RTXWater_Spray", "UnlitGeneric", { ["$basetexture"] = RTXWater_Data.spray.cloud.texture, ["$nocull"] = 1 })
		C.airMat = CreateMaterial("RTXWater_Air", "UnlitGeneric", { ["$basetexture"] = RTXWater_Data.spray.air.texture, ["$nocull"] = 1 })
	end
	if not on then C.Free() end
end

function C.Clear()
	for i = #clouds, 1, -1 do
		C.pool[#C.pool + 1] = clouds[i]
		clouds[i] = nil
	end
end

-- Gives the meshes back: RTX Water stops, splashes are off, or a core has come.
function C.Free()
	C.Clear()
	for _, m in pairs(C.meshes) do m:Destroy() end
	C.meshes, C.ready = {}, false
end

function C.Busy() return #clouds > 0 end

---------------------------------------------------------------- throwing

-- A cloud, asked for as of the core (cl_white.lua, A.Throw).
function C.Throw(kind, plane, x, y, z, nx, ny, speed, wide, dx, dy, dz, delay, size, amount, life)
	if not C.enabled or #clouds >= MAX or (amount < 1 and kind <= COLUMN and random() > amount) then return end
	local air = kind == BREATH
	if not air and (speed < 30 or kind > COLUMN) then return end
	local c = C.pool[#C.pool]
	if c then C.pool[#C.pool] = nil else c = {} end
	c.kind, c.variant, c.plane = kind, random(1, KINDS[kind].count), plane
	c.class = air and 1 or classOf(speed)
	c.x, c.y, c.z, c.nx, c.ny = x, y, plane.z + 0.2, nx, ny
	c.speed, c.wide, c.dx, c.dy = speed, wide, dx, dy
	c.t0 = CurTime() + delay
	c.flip = random() < 0.5 and -1 or 1
	c.early = 0.94 + 0.12 * random() -- not all change their pictures in one frame
	c.grade = air and 2 or (size < 0.62 and 1 or (size > 1.7 and 3 or 2))
	c.u = nil
	if air then c.deep, c.z, c.life = speed, z, max((plane.z - speed * 0.6 - z) / 34, 0.05) end
	clouds[#clouds + 1] = c
end

---------------------------------------------------------------- per frame

local function gone(i)
	C.pool[#C.pool + 1] = clouds[i]
	clouds[i] = clouds[#clouds]
	clouds[#clouds] = nil
end

function C.Think(now)
	local g = grav()
	for i = #clouds, 1, -1 do
		local c = clouds[i]
		local t = now - c.t0
		if t >= 0 and c.kind == BREATH then
			-- (the water stops at once what was blown out; from then on it only rises)
			c.u, c.s, c.D, c.fallen = t / c.life, (1 - exp(-9 * t)) / 9, c.deep, -34 * t
			if c.u >= 1 then gone(i) end
		elseif t >= 0 then
			-- how far the drag has let it come, and how far it has fallen
			local s = (1 - exp(-DRAG * t)) / DRAG
			local fallen = (g / DRAG) * (t - s)
			local D = c.speed * (s + 0.008)
			local u = fallen / D
			local top = KINDS[c.kind].top or 1
			if u >= top or t > 4 then gone(i) else c.D, c.fallen, c.s, c.u = D, fallen, s, u / top end
		elseif t < -4 then
			c.t0 = now -- the clock went back
		end
	end
end

local M = Matrix()

function C.Draw()
	if #clouds == 0 then return end
	local eye = EyePos()
	local ex, ey, ez = eye.x, eye.y, eye.z
	local inAir
	for i = 1, #clouds do
		local c = clouds[i]
		if c.u then
			local x, y, z = c.x + c.dx * c.s, c.y + c.dy * c.s, c.z - c.fallen
			if (x - ex) ^ 2 + (y - ey) ^ 2 + (c.z - ez) ^ 2 > CLOSE * CLOSE then
				local air = c.kind == BREATH
				if air ~= inAir then
					inAir = air
					render.SetMaterial(air and C.airMat or C.mat)
				end
				local stage = air and 1 or stageOf(c.u * c.early)
				local D, w, f = c.D, c.D * c.wide, c.D * c.flip
				M:SetUnpacked(c.nx * w, -c.ny * f, 0, x, c.ny * w, c.nx * f, 0, y, 0, 0, D, z, 0, 0, 0, 1)
				cam.PushModelMatrix(M)
				meshOf(c.kind, c.variant, c.class, c.grade, stage):Draw()
				cam.PopModelMatrix()
			end
		end
	end
end
