-- RTX Water, who is reached by the water that flies: somebody who stands beside a splash gets wet on the side it comes from, up
-- to where its drops fly, a moment after the hit; and by the rain, which wets what looks up.
--
-- Nobody asks where each drop lands. A splash is a dome of flying water, `reach` units wide across the surface and `top` high
-- in its middle. Whoever stands in it, and in its sight, is told with how much of it lands there, when it has flown that far.
-- Things and the game's own bodies are wetted by cl_wet.lua (Things.Splash); others listen to the hook
--
--   RTXWater_Touch(ent, kind, x, y, z, reach, top, amount)
--     kind    "splash" (something fell in, a blast), "spray" (the bow of something that is dragged past), "drip" (water falls
--             on it from right above, `reach` units wide) or "rain"
--     x, y, z the splash's middle, at the surface; of rain the way it comes from (length 1)
--     amount  0 to 1: how much of it lands on that body; of rain how hard it is, twice a second while it lasts
--
-- which the Model Hotloader's characters do (their natives wet the parts that face it).
--
-- The cost is a distance for each body near the water and each splash, one trace for each body that is reached, and nothing while
-- nothing flies, it does not rain, or nobody may get wet (RTXWater.Share "wet").

local W = RTXWater
local T = W.Reach or {}
W.Reach = T

local sqrt, min, max = math.sqrt, math.min, math.max

local FAR = 1800           -- units from the eye beyond which nobody is asked
local MOST, WINDOW = 6, 0.25 -- splashes looked at in a window of so many seconds
local BODIES = 12          -- bodies one splash reaches at most
local LEAST = 14           -- units: what flies less far reaches nobody
local SPEED = 260          -- units/s across the water, for when it arrives
local RAINED = 24          -- characters the rain falls on at most
local RAIN, WHO = 0.5, 5   -- s between two looks at who stands in it, and at who there is at all

T.later = {}

local trace, result = { mask = MASK_SOLID_BRUSHONLY }, {}
trace.output = result
local from, to = Vector(), Vector()

-- How much of a splash lands on a body, 0 for none; and how far away it stands.
local function lands(ent, x, y, z, reach, top)
	local lo, hi = ent:WorldSpaceAABB()
	local dx, dy = min(max(x, lo.x), hi.x) - x, min(max(y, lo.y), hi.y) - y
	local d = sqrt(dx * dx + dy * dy)
	if d >= reach then return 0, d end
	local out = d / reach
	if lo.z > z + top * (1 - out * out) or hi.z < z - 2 then return 0, d end
	-- (not through a wall, nor from a pool to who stands behind its rim)
	from:SetUnpacked(x, y, z + min(top * 0.5, 24) + 2)
	to:SetUnpacked((lo.x + hi.x) * 0.5, (lo.y + hi.y) * 0.5, min(max(from.z, lo.z), hi.z))
	trace.start, trace.endpos = from, to
	util.TraceLine(trace)
	if result.Hit then return 0, d end
	return (1 - out) ^ 0.7, d
end

-- Water flies up at (x, y). much: 0 to 1, how dense; who: the body that threw it, wet by itself.
function T.Splash(plane, x, y, reach, top, much, who, kind)
	if reach < LEAST or W.Share("wet") <= 0 then return end
	local now, eye, z = CurTime(), EyePos(), plane.z
	if (x - eye.x) ^ 2 + (y - eye.y) ^ 2 + (z - eye.z) ^ 2 > FAR * FAR then return end
	if not T.at or now - T.at >= WINDOW or now < T.at then T.at, T.count = now, 0 end
	if T.count >= MOST then return end
	T.count = T.count + 1
	local left = BODIES
	for ent, st in pairs(W.Ripples.tracked) do
		-- (st.x, y: its middle at the last look; st.size: its half width in 16 units)
		local r = reach + 16 * (st.size or 1) + 24
		if ent ~= who and left > 0 and st.x and (st.x - x) ^ 2 + (st.y - y) ^ 2 < r * r and IsValid(ent) then
			local share, d = lands(ent, x, y, z, reach, top)
			local amount = min(share * much, 1)
			if amount > 0.02 then
				left = left - 1
				T.later[#T.later + 1] = { t = now + min(0.05 + d / SPEED, 0.5), ent = ent, kind = kind or "splash", x = x, y = y, z = z, reach = reach, top = top, amount = amount }
			end
		end
	end
end

local function tell(ent, kind, x, y, z, reach, top, amount)
	if W.Things.Splash and kind ~= "rain" then W.Things.Splash(ent, x, y, z, reach, top, amount) end
	hook.Run("RTXWater_Touch", ent, kind, x, y, z, reach, top, amount)
end

-- Water falls on a body from right above it: what somebody coughs up, who drips.
function T.Drip(ent, x, y, z, wide, amount)
	if IsValid(ent) and W.Share("wet") > 0 then tell(ent, "drip", x, y, z, wide, 0, amount) end
end

-- Called by the scan while something is on its way.
function T.Think(now)
	local later = T.later
	for i = #later, 1, -1 do
		local l = later[i]
		if now >= l.t or now < l.t - 5 then
			later[i] = later[#later]
			later[#later] = nil
			if IsValid(l.ent) then tell(l.ent, l.kind, l.x, l.y, l.z, l.reach, l.top, l.amount) end
		end
	end
end

function T.Clear() T.later = {} end

---------------------------------------------------------------- rain

-- How hard it rains, 0 to 1, under the package's sky. (Snow and sand wet nobody.)
local function raining()
	local sky = NATIVELOADER_SKY
	return sky and sky.rain and min(sky.rain(), 1) or 0
end

-- Does it rain on somebody whose highest point is at pos? How hard, or nil: it does not, a roof is over it, or nobody may get wet.
function W.RainAt(pos, filter)
	local hard = raining()
	if hard <= 0 or W.Share("wet") <= 0 then return nil end
	from:SetUnpacked(pos.x, pos.y, pos.z + 1)
	to:SetUnpacked(pos.x, pos.y, pos.z + 32768)
	-- (a roof of things is one too: what the sky itself asks for the player, nativeloader_sky.lua)
	trace.start, trace.endpos, trace.filter, trace.mask = from, to, filter, MASK_SOLID
	util.TraceLine(trace)
	trace.filter, trace.mask = nil, MASK_SOLID_BRUSHONLY
	if result.Hit and not result.HitSky then return nil end
	return hard
end

-- Twice a second on any map, with or without water: the Model Hotloader's characters that stand in the rain. One question
-- while it does not rain.
function T.Rain()
	if raining() <= 0 or W.Share("wet") <= 0 or not mmdhl or not mmdhl.IsMMD then return end
	local eye, left, now = EyePos(), RAINED, CurTime()
	-- (who there is, every few seconds)
	if not T.who or now >= T.whoAt + WHO or now < T.whoAt then
		T.who, T.whoAt = {}, now
		for _, ent in ipairs(ents.GetAll()) do
			if (ent:IsRagdoll() or ent:IsNPC() or ent:IsPlayer() or ent:IsNextBot()) and mmdhl.IsMMD(ent) then T.who[#T.who + 1] = ent end
		end
	end
	for _, ent in ipairs(T.who) do
		if IsValid(ent) and not ent:IsDormant() then
			local lo, hi = ent:WorldSpaceAABB()
			if (lo.x - eye.x) ^ 2 + (lo.y - eye.y) ^ 2 + (lo.z - eye.z) ^ 2 < FAR * FAR then
				to:SetUnpacked((lo.x + hi.x) * 0.5, (lo.y + hi.y) * 0.5, hi.z)
				local hard = W.RainAt(to, ent)
				if hard then tell(ent, "rain", 0, 0, 1, 0, 0, hard) end
				left = left - 1
				if left <= 0 then return end
			end
		end
	end
end

-- It is looked after only while anybody may get wet.
function T.Watch(id)
	if id ~= nil and id ~= "wet" then return end
	if W.Share("wet") > 0 then
		timer.Create("RTXWater_Rain", RAIN, 0, function() T.Rain() end)
	else
		timer.Remove("RTXWater_Rain")
		T.Clear()
	end
end
hook.Add("RTXWater_OptionsChanged", "RTXWater_Reach", T.Watch)
T.Watch()
