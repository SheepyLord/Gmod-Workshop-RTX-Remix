-- RTX Water, floating things ride the waves: the client's half (the other is sv_ride.lua).
--
-- The engine's physics floats a body on water that is flat and never moves. The waves are this computer's, in
-- the native core, which can tell how high the water stands and how fast it rises under every body it was
-- sent. When this computer also runs the game (single player, or the host of a listen server), that goes to
-- the server's physics, RATE times a second, for the few bodies whose water moves. In somebody else's game
-- nothing is sent.
--
-- What floats makes small waves itself, and being carried by those it would never come to rest. So things ride as long as
-- something has stirred the water lately (a hit, a blast, somebody who moves through it: R.Stir), and then less and less.

local W = RTXWater
local Ride = W.Ride or {}
W.Ride = Ride

local abs, min, max, floor = math.abs, math.min, math.max, math.floor

local RATE = 30
local MOST = 16            -- bodies in one message
local STILL, CALM = 0.35, 1.2 -- units and units/s below which the water under a body counts as still
local LASTS, FADES = 12, 5 -- s after the water was stirred last during which things ride; the last of them ever less

Ride.cvar = Ride.cvar or CreateClientConVar("rtx_water_ride", "1", true, false,
	"Floating things ride RTX Water's waves (single player and the host's game)", 0, 1)
W.cv.ride = Ride.cvar

local function host()
	if game.SinglePlayer() then return true end
	local lp = LocalPlayer()
	return IsValid(lp) and lp:IsListenServerHost()
end

local list = {}
-- After an update of the core: out holds n bodies of nine numbers (id, plane, level, speed, slope x and y, tilt x and y, share).
function Ride.Sample(out, n)
	local now = CurTime()
	if now - (Ride.at or 0) < 0.9 / RATE and now >= (Ride.at or 0) then return end
	Ride.at = now
	if not Ride.cvar:GetBool() or util.NetworkStringToID("rtx_water_ride") == 0 or not host() then return end
	local left = LASTS - (now - (W.Ripples.stirredAt or -1e9))
	if left <= 0 or left > LASTS then return end
	local gain = min(left / FADES, 1)
	local count = 0
	for k = 0, n - 1 do
		local o = k * 9
		local st = W.Ripples.byId[out[o + 1]]
		local share = out[o + 9]
		if st and st.plane and st.ent and share > 0.02 and count < MOST and (abs(out[o + 3]) > STILL or abs(out[o + 4]) > CALM) then
			local idx = st.ent:EntIndex()
			if idx > 0 and not st.ent:IsPlayer() and not st.ent:IsNPC() and not st.ent:IsVehicle() then
				count = count + 1
				local e = list[count]
				if not e then
					e = {}
					list[count] = e
				end
				e.idx, e.z, e.level, e.speed, e.sx, e.sy = idx, st.plane.z, out[o + 3] * gain, out[o + 4] * gain, out[o + 5] * gain, out[o + 6] * gain
			end
		end
	end
	if count == 0 then return end
	net.Start("rtx_water_ride", true)
	net.WriteUInt(count, 5)
	for i = 1, count do
		local e = list[i]
		net.WriteUInt(e.idx, 13)
		net.WriteFloat(e.z)
		net.WriteInt(floor(max(min(e.level, 60), -60) * 16 + 0.5), 11)
		net.WriteInt(floor(max(min(e.speed, 250), -250) * 4 + 0.5), 11)
		net.WriteInt(floor(max(min(e.sx, 1), -1) * 255 + 0.5), 9)
		net.WriteInt(floor(max(min(e.sy, 1), -1) * 255 + 0.5), 9)
	end
	net.SendToServer()
end
