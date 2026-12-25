-- Bodies: what each entity near the water is shaped like, and where its parts are now. The
-- native core's wave simulation gets every body's shape and pose, and cl_contacts.lua finds out
-- from the same matrices what each part does at the surface (slaps, comes out, drags, drips).
--
-- Props, vehicles and other physics objects use their collision hull (GetMeshConvexes of a
-- client-side copy of the model, made once per model). Players, NPCs and ragdolls use their
-- hitboxes, boxes that follow the animated bones, so wading legs and swimming arms push the
-- water where they actually are. Anything else falls back to its bounding box. The
-- simulation rasterises these shapes into the water every step (see source/rtx_water/wavesim.cpp).
--
-- Cost: only the bodies cl_ripples.lua holds "hot" (at the surface, or about to be) are read, at
-- most SEND_RATE times a second. One that lies still is only looked at now and then, and its
-- entry for the core is used again. Tables are filled in place: what is left to the garbage
-- collector is what the engine's own calls return.

local W = RTXWater
local R = W.Ripples
local S = W.Surface
local B = W.Bodies or {}
W.Bodies = B

local SEND_RATE = 60      -- body samples a second at most
local POSE_RATE = 30      -- poses a second of the local player in first person (setting its bones up costs ~50 us)
local POSE_CALM = 10      -- ... while it stands still
local REST_AFTER = 0.7    -- s without movement after which a body counts as lying still
local REST_MOVE = 0.05    -- units a part may move between two samples of a body that lies still
local REST_RATE = 12      -- looks a second at a body that lies still
local MAX_CONTACT = 8     -- a hull of more convex parts than this meets the water as one box

B.data = B.data or {}       -- "hull:model" / "hitbox:model" -> a shape (makeShape) or false
B.keys = B.keys or {}       -- the same names -> the core's shape key, once sent to it
B.pending = B.pending or {} -- entity -> shape name, to be made outside the frame
B.names = B.names or { hull = {}, hitbox = {} } -- model -> shape name
B.nextKey = B.nextKey or 0
B.list = B.list or {}       -- what SetBodies gets, used again

local abs, min, max = math.abs, math.min, math.max

-- A box as a triangle soup.
local function boxTris(mins, maxs)
	local x0, y0, z0, x1, y1, z1 = mins.x, mins.y, mins.z, maxs.x, maxs.y, maxs.z
	local c = { { x0, y0, z0 }, { x1, y0, z0 }, { x1, y1, z0 }, { x0, y1, z0 },
		{ x0, y0, z1 }, { x1, y0, z1 }, { x1, y1, z1 }, { x0, y1, z1 } }
	local faces = { 1, 3, 2, 1, 4, 3, 5, 6, 7, 5, 7, 8, 1, 2, 6, 1, 6, 5, 2, 3, 7, 2, 7, 6, 3, 4, 8, 3, 8, 7, 4, 1, 5, 4, 5, 8 }
	local v = {}
	for _, i in ipairs(faces) do
		v[#v + 1] = c[i][1]
		v[#v + 1] = c[i][2]
		v[#v + 1] = c[i][3]
	end
	return v
end

-- The collision hull of a model, in entity space.
local function hull(model)
	if string.sub(model, 1, 1) == "*" then return nil end -- a brush model has none
	local p = ents.CreateClientProp(model)
	if not IsValid(p) then return nil end
	p:Spawn()
	local po = p:GetPhysicsObject()
	local parts
	if IsValid(po) then
		for _, convex in ipairs(po:GetMeshConvexes() or {}) do
			local v = {}
			for _, vert in ipairs(convex) do
				local pos = vert.pos
				v[#v + 1] = pos.x
				v[#v + 1] = pos.y
				v[#v + 1] = pos.z
			end
			if #v >= 9 then
				parts = parts or {}
				parts[#parts + 1] = v
			end
		end
	end
	p:Remove()
	return parts
end

-- What a hitbox is, by its bone's name: hands and feet touch the water slower than the rest and
-- still show; the head says when a body is under.
B.FOOT, B.HAND, B.HEAD, B.TRUNK = 1, 2, 3, 4
local function kindOf(ent, bone)
	local n = string.lower(ent:GetBoneName(bone) or "")
	if n:find("foot", 1, true) or n:find("toe", 1, true) then return B.FOOT end
	if n:find("hand", 1, true) or n:find("finger", 1, true) then return B.HAND end
	if n:find("head", 1, true) then return B.HEAD end
	if n:find("spine", 1, true) or n:find("pelvis", 1, true) or n:find("hip", 1, true) or n:find("chest", 1, true) then return B.TRUNK end
	return 0
end

-- Hitbox boxes, each in its bone's space.
local function hitboxes(ent)
	local set = ent:GetHitboxSet() or 0
	local parts, bones, kinds = {}, {}, {}
	for i = 0, (ent:GetHitBoxCount(set) or 0) - 1 do
		local bone = ent:GetHitBoxBone(i, set)
		local mins, maxs = ent:GetHitBoxBounds(i, set)
		if bone and mins and maxs then
			parts[#parts + 1] = boxTris(mins, maxs)
			bones[#bones + 1] = bone
			kinds[#kinds + 1] = kindOf(ent, bone)
		end
	end
	if #parts == 0 then return nil end
	return parts, bones, kinds
end

local function animated(ent)
	return ent:IsPlayer() or ent:IsNPC() or ent:IsNextBot() or ent:IsRagdoll()
end
B.Animated = animated

local function shapeName(ent)
	local model = ent:GetModel()
	if not model or model == "" then return nil end
	local kind = animated(ent) and "hitbox" or "hull"
	local name = B.names[kind][model]
	if not name then
		name = kind .. ":" .. model
		B.names[kind][model] = name
	end
	return name
end

-- The parts as boxes for the contacts: { cx, cy, cz, ex, ey, ez, ... }, middle and half size of
-- each in the space of the matrix that places it. A hull of many parts is one box round them all.
local function boxes(parts, one)
	local f = {}
	local x0, y0, z0, x1, y1, z1
	local function start() x0, y0, z0, x1, y1, z1 = math.huge, math.huge, math.huge, -math.huge, -math.huge, -math.huge end
	local function finish()
		local n = #f
		f[n + 1], f[n + 2], f[n + 3] = (x0 + x1) * 0.5, (y0 + y1) * 0.5, (z0 + z1) * 0.5
		f[n + 4], f[n + 5], f[n + 6] = max((x1 - x0) * 0.5, 0.25), max((y1 - y0) * 0.5, 0.25), max((z1 - z0) * 0.5, 0.25)
	end
	start()
	for _, v in ipairs(parts) do
		if not one then start() end
		for k = 1, #v - 2, 3 do
			x0, x1 = min(x0, v[k]), max(x1, v[k])
			y0, y1 = min(y0, v[k + 1]), max(y1, v[k + 1])
			z0, z1 = min(z0, v[k + 2]), max(z1, v[k + 2])
		end
		if not one then finish() end
	end
	if one then finish() end
	return f
end

-- The shape of an entity, made the first time its model is seen. A hull comes from a
-- client-side prop, which must not be spawned or removed while a frame is drawn, and B.Step
-- runs in the draw hook: so it only looks shapes up, and the scan (a timer) makes the missing
-- ones with B.Prepare.
--   parts    triangle soups for the core     bones  the bone of each part, nil: one matrix for all
--   flat, n  the boxes that meet the water   kinds  what each of them is (B.FOOT ...), nil: things
local function makeShape(ent, name)
	local parts, bones, kinds
	if animated(ent) then
		parts, bones, kinds = hitboxes(ent)
	else
		parts = hull(ent:GetModel())
	end
	if not parts then
		local mins, maxs = ent:OBBMins(), ent:OBBMaxs()
		if (maxs - mins):LengthSqr() < 1 then
			B.data[name] = false
			return
		end
		parts, bones, kinds = { boxTris(mins, maxs) }, nil, nil
	end
	local flat = boxes(parts, not bones and #parts > MAX_CONTACT)
	B.data[name] = { parts = parts, bones = bones, kinds = kinds, flat = flat, n = #flat / 6 }
end

-- Asks for an entity's shape to be made (by the next B.Prepare).
function B.Want(ent, st)
	local name = shapeName(ent)
	if st and st.name ~= name then st.name, st.entry, st.still = name, nil, false end
	if name and B.data[name] == nil then B.pending[ent] = name end
end

function B.Prepare()
	for ent, name in pairs(B.pending) do
		B.pending[ent] = nil
		if IsValid(ent) and B.data[name] == nil then makeShape(ent, name) end
	end
end

local function bodyId(ent)
	local id = ent:EntIndex()
	if id >= 0 then return id end
	if not ent.RTXWaterBodyId then
		B.nextId = (B.nextId or 1000000) + 1
		ent.RTXWaterBodyId = B.nextId
	end
	return ent.RTXWaterBodyId
end

-- The key of a shape in the core, which gets the shape the first time it is used.
local function keyOf(name, d)
	local key = B.keys[name]
	if not key then
		B.nextKey = B.nextKey + 1
		key = B.nextKey
		RTXWaterNative.SetShape(key, d.parts)
		B.keys[name] = key
	end
	return key
end

local AT = Vector()

-- The local player's hitbox matrices in first person. Its model is not drawn then, so nothing
-- sets its bones up: that is done POSE_RATE times a second, and in between the last pose moves
-- with the player. Returns whether the pose is a new one.
local function firstPersonPose(lp, bones, ms, now)
	local pos = lp:GetPos()
	local pose = B.pose
	if not pose then
		pose = { m = {} }
		B.pose = pose
	end
	local valid = pose.bones == bones and now >= pose.t
	local moving = lp:GetVelocity():LengthSqr() >= 400
	if not valid or now - pose.t >= 1 / (moving and POSE_RATE or POSE_CALM) then
		lp:SetupBones()
		for i = 1, #bones do
			local m = lp:GetBoneMatrix(bones[i])
			if not m then return nil end
			pose.m[i], ms[i] = m, m
		end
		for i = #bones + 1, #pose.m do pose.m[i] = nil end
		pose.bones, pose.t, pose.x, pose.y, pose.z = bones, now, pos.x, pos.y, pos.z
		pose.moved = false
		return true
	end
	local dx, dy, dz = pos.x - pose.x, pos.y - pose.y, pos.z - pose.z
	if dx * dx + dy * dy + dz * dz > 0.01 or pose.moved then
		pose.moved = true
		local out = pose.out
		if not out then
			out = {}
			pose.out = out
		end
		for i, m in ipairs(pose.m) do
			local c = out[i]
			if c then c:Set(m) else
				c = Matrix(m)
				out[i] = c
			end
			local t = m:GetTranslation()
			AT:SetUnpacked(t.x + dx, t.y + dy, t.z + dz)
			c:SetTranslation(AT)
			ms[i] = c
		end
	end
	return false
end

-- Where the parts of a body are now, into ms: one matrix for all of them, or one per hitbox.
-- Returns whether there are any, and whether they are only the last pose moved along.
local function place(ent, d, lp, ms, now)
	local bones = d.bones
	if not bones then
		ms[1] = ent:GetWorldTransformMatrix()
		return ms[1] ~= nil, false
	end
	if ent == lp and not lp:ShouldDrawLocalPlayer() then
		local fresh = firstPersonPose(lp, bones, ms, now)
		return fresh ~= nil, fresh == false
	end
	for i = 1, #bones do
		local m = ent:GetBoneMatrix(bones[i])
		if not m then
			ent:SetupBones()
			m = ent:GetBoneMatrix(bones[i])
			if not m then return false end
		end
		ms[i] = m
	end
	return true, false
end

-- Has a body that lay still moved? Three of its parts are asked in turn, so that each is asked a few times a second.
local function stirred(ent, st, d)
	local bones, c = d.bones, st.c
	if not c then return true end
	local K = W.Contacts.FIELDS
	local count = bones and #bones or 1
	local step = max(1, math.ceil(count / 3))
	st.ask = (st.ask or 0) % step + 1
	for i = st.ask, count, step do
		local m
		if bones then m = ent:GetBoneMatrix(bones[i]) else m = ent:GetWorldTransformMatrix() end
		if not m then return true end
		local f, q = d.flat, (i - 1) * 6
		local a, b, cc, x, dd, e, ff, y, g, j, k, z = m:Unpack()
		x = a * f[q + 1] + b * f[q + 2] + cc * f[q + 3] + x
		y = dd * f[q + 1] + e * f[q + 2] + ff * f[q + 3] + y
		z = g * f[q + 1] + j * f[q + 2] + k * f[q + 3] + z
		local o = (i - 1) * K
		if not c[o + 2] or abs(x - c[o + 2]) + abs(y - c[o + 3]) + abs(z - c[o + 4]) > REST_MOVE * 2 then return true end
		-- a thing may turn on the spot: the box's reach upwards tells
		if not bones and abs((abs(g) * f[q + 4] + abs(j) * f[q + 5] + abs(k) * f[q + 6]) - (c[o + 8] or 0)) > REST_MOVE then return true end
	end
	return false
end

-- A body that lay still moves. Until the last look at which it did not, it lay where it was sampled last: from there its first
-- sample counts, or what is torn out of the water is out before anything notices.
function B.Stir(st, now) st.still, st.ct = false, max(st.lay or 0, now - 1.5 / REST_RATE) end

-- Up to SEND_RATE times a second: where the hot bodies are now, what their parts do at the surface
-- (cl_contacts.lua), and, for the native core, all of them. The core interpolates between these
-- samples, so its steps see smooth motion.
function B.Step()
	local now = CurTime()
	local since = now - (B.last or 0)
	-- (a little early rather than a frame late: at 60 frames a second every frame samples)
	if since >= 0 and since < 0.8 / SEND_RATE then return end
	B.last = now
	local hot, native, list, n = R.hot, R.native, B.list, 0
	local K = W.Contacts
	if #hot > 0 then
		local lp = LocalPlayer()
		K.Begin(now)
		for i = 1, #hot do
			local ent = hot[i]
			local st = R.tracked[ent]
			local d = st and st.name and B.data[st.name]
			if d and IsValid(ent) and R.Active(ent) then
				local ms = st.ms
				if not ms then
					ms = {}
					st.ms = ms
				end
				local fresh = false
				if st.still and now >= (st.lookAt or 0) then
					st.lookAt = now + 1 / REST_RATE
					if stirred(ent, st, d) then B.Stir(st, now) else st.lay = now end
				end
				if not st.still then
					local there, along = place(ent, d, lp, ms, now)
					if there then
						fresh = true
						if not along then
							local moved = K.Step(ent, st, d, ms, now)
							if moved > REST_MOVE then st.movedAt = now
							elseif now - (st.movedAt or now) > REST_AFTER and not st.wake and not (st.runs and #st.runs > 0) then
								st.still, st.lookAt, st.lay = true, now + 1 / REST_RATE, now
							end
							st.movedAt = st.movedAt or now
						end
					end
				else
					K.Rest(ent, st, d, ms, now) -- it may still drip
				end
				if native and st.reach then
					local e = st.entry
					if not e then
						e = { bodyId(ent), keyOf(st.name, d) }
						st.entry, fresh = e, #ms > 0
					end
					if fresh then
						for k = 1, #ms do e[k + 2] = ms[k] end
						for k = #ms + 3, #e do e[k] = nil end
					end
					if #e > 2 then
						n = n + 1
						list[n] = e
					end
				end
			end
		end
		K.Finish(now)
	end
	for i = n + 1, #list do list[i] = nil end
	if not native then B.sentAny = false return end -- (the core was switched off: it has forgotten them)
	if n == 0 and not B.sentAny then return end
	B.sentAny = n > 0
	RTXWaterNative.SetBodies(now, list)
end

-- (the shapes themselves stay: they do not change, and the core gets them again by key)
function B.Reset()
	B.keys, B.pending, B.nextKey, B.sentAny, B.last, B.pose, B.list = {}, {}, 0, false, nil, nil, {}
end
