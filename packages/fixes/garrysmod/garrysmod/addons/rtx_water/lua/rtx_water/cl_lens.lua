-- RTX Water, water on the view: when your own head comes out of the water, the last of it runs off your hair and falls through your
-- view: some twenty small drops within a second, from half a metre in front of the eye on, fewer and fewer. In your own first person
-- view only.
--
-- They are drops like all others (the native core's): it draws them round and clear, a fast one as a short streak, and they fall into
-- the water before you and make their rings. This file only says where they leave; nothing runs while none does.

local W = RTXWater
local L = W.Lens or {}
W.Lens = L

local random, min, max = math.random, math.min, math.max

local NEAR, DEEP = 28, 34  -- units in front of the eye (half a metre), and how much further away the last of them are
local DROPS = 26           -- after a dive of a second and more
local LASTS = 0.9          -- s in which they leave, most of them at first
local SMALL, LARGE = 0.09, 0.2 -- radius in units: four to eight millimetres across

L.cvar = L.cvar or CreateClientConVar("rtx_water_lens", "1", true, false, "Drops fall past your eyes when you come up out of the water", 0, 1)
W.cv.lens = L.cvar
L.started = nil

function L.Clear() L.started = nil end
function L.Busy() return L.started ~= nil end

-- Water runs off your head: `much` 0 to 1.
function L.Start(much)
	local s = W.state
	if not s or not s.splashes or not W.Splash.core or W.Share("lens") <= 0 then return end
	local now = CurTime()
	if L.started and now - L.started < 1.5 and now >= L.started then return end
	L.started, L.drops, L.owed, L.at = now, DROPS * min(max(much, 0.3), 1), 0, now
	W.Ripples.Wake(LASTS + 1)
end

-- The view came out of the water (cl_native.lua tells when it goes in and out).
function L.View(inWater)
	if inWater then
		L.inAt = CurTime()
		L.Clear()
	elseif L.inAt then
		local lp = LocalPlayer()
		local mine = IsValid(lp) and lp:Alive() and lp:GetViewEntity() == lp and not lp:ShouldDrawLocalPlayer()
		if mine and CurTime() - L.inAt > 0.15 then L.Start(CurTime() - L.inAt) end
		L.inAt = nil
	end
end

-- Once a frame while some leave: those of this frame.
function L.Draw()
	local now = CurTime()
	local u = (now - L.started) / LASTS
	local eye = EyePos()
	local _, plane = W.Level(eye.x, eye.y, eye.z, 1e4)
	if u >= 1 or u < 0 or not plane then
		L.started = nil
		return
	end
	-- (fewer and fewer: 0.4 is what the falling rate leaves of them)
	L.owed = L.owed + L.drops * (1 - u) ^ 1.5 / 0.4 * min(max(now - L.at, 0), 0.1) / LASTS
	L.at = now
	if L.owed < 1 then return end
	local ang, v = EyeAngles(), LocalPlayer():GetVelocity()
	local f, r, t = ang:Forward(), ang:Right(), ang:Up()
	while L.owed >= 1 do
		L.owed = L.owed - 1
		-- just over what one sees, anywhere across it, so that each comes in from above
		local ahead = NEAR + DEEP * random() ^ 1.4
		local aside, high = (2 * random() - 1) * 0.8 * ahead, (0.58 + 0.2 * random()) * ahead
		W.Splash.Drop(plane, eye.x + f.x * ahead + r.x * aside + t.x * high, eye.y + f.y * ahead + r.y * aside + t.y * high, eye.z + f.z * ahead + r.z * aside + t.z * high,
			v.x + (random() - 0.5) * 16, v.y + (random() - 0.5) * 16, min(v.z, 60) - 30 - 60 * random(), SMALL + (LARGE - SMALL) * random() ^ 1.5, 2)
	end
end
