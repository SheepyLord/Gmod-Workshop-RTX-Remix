-- RTX Water, floating things ride the waves: the server's half (cl_ride.lua sends what the water does).
--
-- The engine floats a body on flat water at rest. Where a wave stands `level` units over that, water that is
-- really there is missing from its sum: a body `draft` units deep in the water is lifted g * level / draft
-- less than it should be. That lift is added here, with a pull along the wave's slope and a drag towards the
-- speed of the water, tick by tick, to each part of the body that is at the surface. Under the surface a wave
-- fades with the depth.
--
-- Only the player who hosts this game may send it: nobody can push things in another's game. A message is good
-- for STALE seconds; then the engine's own water has the body again. Bodies that are held by the physics gun,
-- frozen, or moved by the Model Hotloader's active ragdoll engine, which has water of its own, are left alone, and so
-- are vehicles: a boat has springs of its own to the water.

util.AddNetworkString("rtx_water_ride")

RTXWater = RTXWater or {}

local STALE = 0.15
local MOST = 16
local DRAG = 2.4          -- 1/s: how firmly the water carries a floating body along with its up and down
local SLOPE = 0.55        -- share of the slope's pull that a floating body follows
local WAKES = 3           -- units/s of rising water that wake a body the physics has put to sleep
local LIFT = 0.85         -- of gravity, the most a wave lifts or drops a part
local PARTS = 16          -- of one body in one tick at most, in turn

local riders, count = {}, 0
local push = Vector()

local function ragdollEngine()
	local a = mmdhl and mmdhl.active
	return a and a.Driven and a.Driven() or nil
end

local function tick()
	local now, dt = CurTime(), engine.TickInterval()
	local g = -physenv.GetGravity().z
	local driven
	for ent, r in pairs(riders) do
		if not IsValid(ent) or now - r.t > STALE or now < r.t - 1 then
			riders[ent], count = nil, count - 1
		else
			driven = driven or ragdollEngine() or {}
			if not driven[ent] and not ent:IsPlayerHolding() then
				-- (of many parts each gets its turn, and the push of the ticks it missed)
				local all = ent:GetPhysicsObjectCount()
				local turns = math.ceil(all / PARTS)
				r.turn = ((r.turn or -1) + 1) % turns
				for i = r.turn, all - 1, turns do
					local ph = ent:GetPhysicsObjectNum(i)
					if IsValid(ph) and ph:IsMotionEnabled() then
						local z = ph:GetPos().z
						local half = r.half[i]
						if not half then
							local mins, maxs = ph:GetAABB()
							half = mins and math.Clamp((maxs - mins):Length() * 0.22, 2, 24) or 4
							r.half[i] = half
						end
						-- how far under the moving surface the part's middle is
						local under = r.z + r.level - z
						if under > -half and ph:IsAsleep() and math.abs(r.speed) > WAKES then ph:Wake() end
						if under > -half and not ph:IsAsleep() then
							local fade = under > half and math.exp((half - under) / 24) or (under + half) / (2 * half)
							local lift = math.Clamp(r.level / (1.4 * half), -LIFT, LIFT) * g
							local v = ph:GetVelocity()
							-- (gravity's own change belongs to the engine; only what the wave adds is given)
							push:SetUnpacked(-r.sx * g * SLOPE, -r.sy * g * SLOPE, lift + DRAG * (r.speed - v.z))
							push:Mul(fade * dt * turns * ph:GetMass())
							ph:ApplyForceCenter(push)
						end
					end
				end
			end
		end
	end
	if count <= 0 then
		riders, count = {}, 0
		hook.Remove("Tick", "RTXWater_Ride")
	end
end

net.Receive("rtx_water_ride", function(_, ply)
	if not game.SinglePlayer() and not ply:IsListenServerHost() then return end
	local n, now = math.min(net.ReadUInt(5), MOST), CurTime()
	for _ = 1, n do
		local ent = Entity(net.ReadUInt(13))
		local z, level, speed, sx, sy = net.ReadFloat(), net.ReadInt(11) / 16, net.ReadInt(11) / 4, net.ReadInt(9) / 255, net.ReadInt(9) / 255
		if IsValid(ent) and not ent:IsPlayer() and not ent:IsNPC() and not ent:IsVehicle() and ent:GetPhysicsObjectCount() > 0 and z == z and math.abs(z) < 32768 then
			local r = riders[ent]
			if not r then
				r = { half = {} }
				riders[ent], count = r, count + 1
				if count == 1 then hook.Add("Tick", "RTXWater_Ride", tick) end
			end
			r.t, r.z, r.level, r.speed, r.sx, r.sy = now, z, level, speed, sx, sy
		end
	end
end)

---------------------------------------------------------------- how high the water stands, for others

local REACH = 80           -- units under a dry point within which water still counts
local INTO = 5             -- units over a point in the ground that count for it (a face pressed to the floor of a puddle)
local DEEPEST = 8192

local at, down, result = Vector(), { mask = MASK_WATER }, {}
down.output = result

local function wet(x, y, z)
	at:SetUnpacked(x, y, z)
	return bit.band(util.PointContents(at), CONTENTS_WATER + CONTENTS_SLIME) ~= 0
end

-- RTXWater.SurfaceAt(pos, ent): the height of the water's surface over a point in it, or under one within REACH units; nil without
-- water there. It is the map's own water, however shallow; with `ent` the waves count which this game rides that body on. A dozen
-- questions to the engine: made for a few bodies a few times a second (the Model Hotloader's characters can drown).
function RTXWater.SurfaceAt(pos, ent)
	if not isvector(pos) then return nil end
	local x, y, z = pos.x, pos.y, pos.z
	local height
	local low = wet(x, y, z) and z or (wet(x, y, z + INTO) and bit.band(util.PointContents(pos), CONTENTS_SOLID) ~= 0 and z + INTO)
	if low then
		-- up in steps that double until it is dry, then the step halved until it is a sixteenth of a unit
		local step = 2
		while wet(x, y, low + step) do
			low, step = low + step, step * 2
			if low - z > DEEPEST then return nil end
		end
		while step > 0.0625 do
			step = step * 0.5
			if wet(x, y, low + step) then low = low + step end
		end
		height = low
	else
		down.start, down.endpos = pos, Vector(x, y, z - REACH)
		util.TraceLine(down)
		if not result.Hit or result.StartSolid then return nil end
		height = result.HitPos.z
	end
	local r = ent and riders[ent]
	if r and CurTime() - r.t <= STALE and math.abs(r.z - height) < 2 then height = height + r.level end
	return height
end
