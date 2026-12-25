-- RTX Water, below the surface: somebody whose head is under breathes out strings of bubbles, which rise
-- and burst at the surface with a small ring, a fleck of foam and a pop. (The air a splash drags down is
-- cl_white.lua's, the dull sound of it cl_sounds.lua's.) And blood under water is a soft cloud.
--
-- The living breathe out every few seconds for as long as they are under; a ragdoll lets go of what air it
-- has, a few strings with longer and longer pauses. Another add-on may take a body's breath over (RTXWater.OwnBreath) and say
-- itself when it lets go of air (RTXWater.Bubbles): the Model Hotloader's characters can drown. Nothing runs while nobody is under.

local W = RTXWater
local U = W.Under or {}
W.Under = U

local random, min, max, sqrt = math.random, math.min, math.max, math.sqrt

local BREATHERS = 12       -- heads looked after at once at most
local AIR = 6              -- strings of bubbles a ragdoll has
local SHALLOW = 5          -- units under the surface from which a breath is worth drawing

U.list = U.list or {}
U.mouths = U.mouths or {}  -- air that is let go for a while (RTXWater.Bubbles)
U.own = U.own or setmetatable({}, { __mode = "k" })  -- bodies whose breath another add-on looks after

-- The bone the head hangs on. A body that sinks deep is not read any more (cl_ripples.lua), so its head is asked for
-- by itself, once a breath.
local function headBone(st)
	local d = W.Bodies.data[st.name]
	for i = 1, d and d.kinds and d.bones and #d.kinds or 0 do
		if d.kinds[i] == W.Bodies.HEAD then return d.bones[i] end
	end
end

-- The head of a body went under, or came up after `seconds` (cl_contacts.lua).
function U.Head(ent, st, plane, under, seconds, x, y, now)
	local list = U.list
	if under then
		st.breath = (st.breath or 0) + 1
		if #list < BREATHERS and not U.own[ent] and W.Share("bubbles") > 0 then
			local alive = ent:IsPlayer() or ent:IsNPC() or ent:IsNextBot()
			list[#list + 1] = { ent = ent, st = st, plane = plane, breath = st.breath, due = now + 0.35 + 0.4 * random(),
				alive = alive, left = AIR, pause = alive and 2.6 or 0.9, bone = headBone(st) }
		end
	else
		st.breath = (st.breath or 0) + 1
		-- the last of the air goes with the head through the surface
		if seconds > 0.6 and W.White and W.Share("bubbles") > 0 then W.White.Pop(plane, x, y, 5) end
	end
end

-- Called by the scan, 20 times a second, while somebody is under.
function U.Think(now)
	local list = U.list
	for i = #list, 1, -1 do
		local b = list[i]
		local st = b.st
		if not IsValid(b.ent) or U.own[b.ent] or not st.inWater or st.breath ~= b.breath or not b.bone or W.Ripples.tracked[b.ent] ~= st or (not b.alive and b.left <= 0) then
			list[i] = list[#list]
			list[#list] = nil
		elseif now >= b.due or now < b.due - 60 then
			local m = not b.ent:IsDormant() and b.ent:GetBoneMatrix(b.bone)
			local at = m and m:GetTranslation()
			if at and b.plane.z - at.z > SHALLOW then
				local x, y, z = at.x, at.y, at.z
				-- two or three strings close together, the last ones of a ragdoll thin
				local size = b.alive and 7 + 4 * random() or 4 + b.left
				W.White.Breath(b.plane, x + (random() - 0.5) * 3, y + (random() - 0.5) * 3, z + 2, size)
				if W.Sounds then W.Sounds.Breath(x, y, z, size) end
				b.left = b.left - 1
			end
			b.due = now + b.pause * (0.75 + 0.5 * random())
			if not b.alive then b.pause = b.pause * 1.45 end
		end
	end
end

---------------------------------------------------------------- a mouth under water, for others

-- What is let go of: a string at once, `first` units long, `amount` times as dense as usual; then for `lasts` seconds one of `long`
-- units every so many seconds (up to 2 units: one to three single bubbles). blown: units/s at which the first is blown out, all of it
-- within a quarter of a second.
local AIR_KINDS = {
	few = { lasts = 1.5, every = 0.5, long = 1.5 },                                          -- a breath is held
	string = { first = 8, amount = 1, lasts = 2, every = 0.4, long = 2 },                    -- one that thins out
	burst = { first = 6, amount = 3, blown = 90, lasts = 0.5, every = 0.16, long = 3 },      -- the air runs out
	last = { first = 4, amount = 0.8, lasts = 4, every = 0.8, long = 1.2 },                  -- a handful, then single ones
}
local MOUTHS = 8

-- A string of bubbles from a mouth at pos, blown along dir (nil: upwards). False when it is no longer under water.
local function letGo(pos, dir, long, amount, blown)
	if not isvector(pos) then return false end
	local x, y, z = pos.x, pos.y, pos.z
	local level, plane = W.Level(x, y, z, 1e5)
	if not level or z > level - 0.5 then return false end
	if z > plane.z - (W.White.bubbles and 1 or long) - 0.5 then
		-- hardly under: it breaks at once
		W.White.Pop(plane, x, y, long)
	else
		local dx, dy, dz = 0, 0, 0
		if blown then
			if isvector(dir) then dx, dy, dz = dir.x, dir.y, dir.z else dz = 1 end
			local l = blown / max(sqrt(dx * dx + dy * dy + dz * dz), 1e-3)
			dx, dy, dz = dx * l, dy * l, dz * l
		end
		W.White.Breath(plane, x + (random() - 0.5), y + (random() - 0.5), z, long, amount, dx, dy, dz, blown and 0.25 or 0)
		if W.Sounds and amount then W.Sounds.Breath(x, y, z, long) end -- (once a call of W.Bubbles)
	end
	return true
end

local function mouths()
	local list, now = U.mouths, CurTime()
	for i = #list, 1, -1 do
		local m = list[i]
		local k, t = m.kind, now - m.t0
		if t > k.lasts or t < 0 then
			m.over = true
		elseif now >= m.due then
			m.due = now + k.every * (0.7 + 0.6 * random()) / sqrt(m.strength)
			local pos, dir = m.at, nil
			if isfunction(pos) then pos, dir = pos() end
			if not letGo(pos, dir, k.long * (0.8 + 0.4 * random())) then
				m.over = true
			elseif not k.first and not m.heard and W.Sounds then
				m.heard = true
				W.Sounds.Breath(pos.x, pos.y, pos.z, k.long, 0.6)
			end
		end
		if m.over then
			list[i] = list[#list]
			list[#list] = nil
		end
	end
	if #list == 0 then hook.Remove("Think", "RTXWater_Mouths") end
end

-- Air from a mouth under water. at: where the mouth is, or a function that says where it is now and which way it faces (nil ends it);
-- kind: "few", "string", "burst" or "last"; strength: 0.3 to 2, how much, 1 as made. False when there is nothing to see: the place is
-- not under water, bubbles are switched off, or MOUTHS others let go of air already.
function W.Bubbles(at, kind, strength)
	local k = AIR_KINDS[kind]
	if not k or not W.state or not W.White.air or W.Share("bubbles") <= 0 or #U.mouths >= MOUTHS then return false end
	local pos, dir = at, nil
	if isfunction(at) then pos, dir = at() end
	if not isvector(pos) or not W.DepthAt(pos) then return false end
	strength = math.Clamp(tonumber(strength) or 1, 0.3, 2)
	W.Ripples.Wake(2)
	if k.first then letGo(pos, dir, k.first * sqrt(strength), k.amount * sqrt(strength), k.blown) end
	local now = CurTime()
	U.mouths[#U.mouths + 1] = { at = at, kind = k, strength = strength, t0 = now, due = now + k.every * random() }
	hook.Add("Think", "RTXWater_Mouths", mouths)
	return true
end

-- From now on another add-on says when this body lets go of air under water (on true), or RTX Water again (false).
function W.OwnBreath(ent, on)
	if IsValid(ent) then U.own[ent] = on and true or nil end
end

-- `new` goes on where `old` was (W.SameBody): whoever looked after that breath looks after this one.
function U.SameBody(old, new) U.own[new] = U.own[old] end

-- Bubbles are switched off: nobody breathes any.
function U.Quiet()
	U.list, U.mouths = {}, {}
	hook.Remove("Think", "RTXWater_Mouths")
end

-- Somebody bleeds at pos, dir the way the blood flies, scale how much (the companion's blood_impacts.lua asks): in
-- water it does not fly, it hangs there as a soft cloud that spreads and is gone. True: this is drawn here.
function U.Blood(pos, dir, scale, colour)
	local M = W.Mist
	if not W.state or not M or not M.enabled then return end
	local depth = W.DepthAt(pos)
	if not depth or depth < 1.5 then return end
	local n = min(math.floor(3 + 2.5 * scale), 9)
	for i = 1, n do
		local v = 14 + 40 * random()
		local p = M.Puff(pos.x, pos.y, pos.z, dir.x * v + (random() - 0.5) * 24, dir.y * v + (random() - 0.5) * 24, dir.z * v + (random() - 0.5) * 24,
			2 + 2 * random(), 12 + 9 * random() * scale, 60 + 40 * random(), 2.5 + 3 * random())
		if p then
			p.r, p.g, p.b, p.sink = colour.r, colour.g, colour.b, -2.5 - 3 * random()
		end
	end
	return true
end

function U.Start() hook.Add("NativeLoaderBloodImpact", "RTXWater_Blood", U.Blood) end

function U.Clear()
	U.Quiet()
	hook.Remove("NativeLoaderBloodImpact", "RTXWater_Blood")
end

-- For other add-ons: RTXWater.DepthAt(pos): how deep a point is under water in units, nil when it is not. (The engine says
-- whether it is in water at all: a cellar under a lake is dry.)
local over, INTO = Vector(), 5
function W.DepthAt(pos)
	local what = util.PointContents(pos)
	if bit.band(what, CONTENTS_WATER + CONTENTS_SLIME) == 0 then
		-- (a face pressed to the ground may be a little in it: what is just over it counts)
		if bit.band(what, CONTENTS_SOLID) == 0 then return nil end
		over:SetUnpacked(pos.x, pos.y, pos.z + INTO)
		if bit.band(util.PointContents(over), CONTENTS_WATER + CONTENTS_SLIME) == 0 then return nil end
	end
	local level = W.Level(pos.x, pos.y, pos.z, 1e5)
	return level and level > pos.z and level - pos.z or nil
end
