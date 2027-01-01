-- RTX Water sounds: what one hears of a body in water, by its size and its speed. A hand slaps, a foot is set
-- down, a crate booms, a body falls flat with a thump and the thrown-up water patters back half a second
-- later; what is dragged rushes, what is lifted pours, then drips.
--
-- The moments come from cl_contacts.lua. Each asks for a KIND of sound with its physical strength, 0 to 1.
-- The clips are the RTX package's own (its add-on nlsounds, "water.<kind>") where that is there and has the
-- kind, otherwise clips that are in every Garry's Mod, named here (Q.stock) and never shipped. The pitch
-- follows the size: a cavity of radius R rings at 3.26 / R (in metres).
--
-- The game itself plays one of three splashes, always as loud, for every thing that meets the water, however
-- small, and none for a ragdoll. Where RTX Water sounds instead, that one is left out (Q.Heard).
--
-- Bounds: at most 10 clips in a tenth of a second, one of a kind for a body in AGAIN seconds, none beyond HEAR
-- units; two loops at most for a body. Nothing runs while nothing sounds.

local W = RTXWater
local Q = W.Sounds or {}
W.Sounds = Q

local sqrt, min, max, floor, random = math.sqrt, math.min, math.max, math.floor, math.random

local HEAR = 1900          -- units from the ear beyond which nothing is played
local PLENTY = 500         -- units^2 of parts just out of the water that make the pouring as loud as it gets (a person lifted out: some 800)
local WINDOW, PER_WINDOW = 0.1, 10
local QUEUE = 48           -- sounds waiting for their moment at most
local LOOPS = 8            -- bodies with a loop at most
local LOOP_FADE = 0.35
local HOLD = 0.12          -- s the game's own splash waits for one of ours

Q.volumeCvar = Q.volumeCvar or CreateClientConVar("rtx_water_sounds", "1", true, false, "Water sounds: how loud splashes, strokes and drips are (0: the game's own)", 0, 1)
W.cv.sounds = Q.volumeCvar

-- The game's own: clips, sound level, volume at full strength, pitch for a thing 24 units across, random part of it
local function set(clips, level, volume, pitch, spread)
	return { clips = clips, level = level, volume = volume, pitch = pitch, spread = spread }
end
local function numbered(name, from, to)
	local t = {}
	for i = from, to do t[#t + 1] = name .. i .. ".wav" end
	return t
end
Q.stock = {
	drip = set(numbered("ambient/water/drip", 1, 4), 60, 0.55, 104, 20),
	plop = set({ "ambient/water/drip2.wav", "ambient/water/drip3.wav" }, 66, 0.9, 58, 10),
	foot = set(numbered("player/footsteps/slosh", 1, 4), 68, 0.6, 108, 10),
	hand = set(numbered("player/footsteps/slosh", 1, 4), 70, 0.7, 118, 10),
	limb = set(numbered("player/footsteps/wade", 1, 8), 72, 0.75, 104, 9),
	body = set(numbered("ambient/water/water_splash", 1, 3), 78, 0.95, 92, 8),
	belly = set(numbered("ambient/water/water_splash", 1, 3), 80, 1, 84, 6),
	dive = set(numbered("ambient/water/water_splash", 1, 3), 76, 0.8, 112, 6),
	crate = set(numbered("ambient/water/water_splash", 1, 3), 78, 0.95, 100, 8),
	fallback = set(numbered("ambient/water/rain_drip", 1, 4), 66, 0.55, 100, 18),
	rise = set(numbered("player/footsteps/wade", 5, 8), 72, 0.7, 98, 8),
	wade = set(numbered("player/footsteps/wade", 1, 8), 68, 0.5, 100, 8),
	under = set({ "weapons/underwater_explode3.wav", "weapons/underwater_explode4.wav" }, 76, 0.22, 60, 6),
	bubbles = set({ "ambient/water/drip3.wav" }, 60, 0.4, 70, 20),
	pop = set({ "ambient/water/drip1.wav", "ambient/water/drip4.wav" }, 58, 0.35, 130, 25),
	spit = set(numbered("player/footsteps/slosh", 1, 4), 60, 0.35, 128, 12),
	blast = set({ "weapons/underwater_explode3.wav", "weapons/underwater_explode4.wav" }, 95, 1, 92, 5),
	pour = set({ "ambient/water/water_run1.wav" }, 64, 0.5, 112, 0),
	drag = set({ "vehicles/airboat/pontoon_fast_water_loop1.wav", "vehicles/airboat/pontoon_fast_water_loop2.wav" }, 70, 0.45, 108, 0),
}
-- what the size does to the pitch, of the package's clips (they are takes of the real thing: only things differ much)
local SIZED = { crate = 0.34, plop = 0.3, drip = 0.25, pop = 0.25 }

local function pitchOf(kind, size) return (24 / max(size, 1)) ^ (SIZED[kind] or 0.1) end

local gravity = GetConVar("sv_gravity")
Q.queue = {}
Q.held = {}                -- the game's own splashes that wait whether ours sounds there
Q.played, Q.windowAt = 0, 0
Q.lately, Q.latelyAt = {}, 0 -- admitted splash positions and times
Q.reportsHits = true
Q.loops = {}

local ear = Vector()
local AT = Vector()

local function on()
	local s = W.state
	return s ~= nil and s.interaction and W.Share("sounds") > 0
end
Q.On = on

-- The game takes a clip up when it plays for the first time, and stands still meanwhile: 1 to 11 ms, right at the impact. So the
-- package's sounds are told when the first body comes near the water of a map (cl_ripples.lua), and have the likeliest ready then.
function Q.Ready()
	if Q.told or not on() then return end
	Q.told = true
	if NLSounds and NLSounds.Ready then NLSounds.Ready("water.") end
end

-- Plays one clip of a kind at (x, y, z). size: units across what made it; strength: 0 to 1.
local SPLASH = { plop = true, blast = true, belly = true }
function Q.Play(kind, x, y, z, size, strength, hit)
	if strength <= 0 then return false end
	local now = CurTime()
	if now - Q.windowAt >= WINDOW or now < Q.windowAt then Q.windowAt, Q.played = now, 0 end
	if Q.played >= PER_WINDOW then return false end
	local e = EyePos()
	if (x - e.x) ^ 2 + (y - e.y) ^ 2 + (z - e.z) ^ 2 > HEAR * HEAR then return false end
	Q.played = Q.played + 1
	strength = min(strength, 1)
	local all = W.Share("sounds")
	local pitch = pitchOf(kind, size)
	AT:SetUnpacked(x, y, z)
	Q.mine = true
	local ours, name = NLSounds, "water." .. kind
	local played
	if ours and ours.Has(name) then
		played = ours.Play(name, AT, strength, math.Clamp(100 * pitch, 70, 145), min(all, 1))
	else
		local k = Q.stock[kind]
		if k then
			-- never the same clip twice
			local n = #k.clips
			local i = random(1, n)
			if n > 1 and i == k.last then i = i % n + 1 end
			k.last = i
			sound.Play(k.clips[i], AT, k.level, math.Clamp(k.pitch * pitch + (random() - 0.5) * 2 * k.spread, 40, 180),
				math.Clamp(k.volume * (0.12 + 0.88 * strength ^ 0.7) * all, 0, 1))
			played = true
		end
	end
	Q.mine = false
	if not played then return false end
	if hit or SPLASH[kind] then
		local l, i = Q.lately, Q.latelyAt % 32 * 4
		l[i + 1], l[i + 2], l[i + 3], l[i + 4], Q.latelyAt = x, y, z, now, Q.latelyAt + 1
		if hit then hook.Run("RTXWater_Sounded", hit.ent, kind, x, y, z, hit.now) end
	end
	return true
end

-- The same in `delay` seconds.
function Q.Later(delay, kind, x, y, z, size, strength)
	local q = Q.queue
	if #q >= QUEUE then return end
	q[#q + 1] = { t = CurTime() + delay, kind = kind, x = x, y = y, z = z, size = size, strength = strength }
	if #q == 1 then hook.Add("Think", "RTXWater_Sounds", Q.Think) end
end

local function again(st, kind, now, gap)
	local t = st.heard
	if not t then
		t = {}
		st.heard = t
	end
	if now - (t[kind] or -9) < gap then return false end
	t[kind] = now
	return true
end

---------------------------------------------------------------- the moments

local function share(v, from, to) return math.Clamp((v - from) / (to - from), 0, 1) end

-- Parts of a body hit the water (h: cl_contacts.lua's C.hit).
function Q.Hit(h)
	if not on() then return end
	if not h.thing and hook.Run("RTXWater_HitTaken", h.ent, h.now) == true then return end
	local st, x, y, z, v, now = h.st, h.x, h.y, h.plane.z, h.speed, h.now
	local size = sqrt(h.area)
	local B = W.Bodies
	if h.thing then
		if size < 10 then
			if again(st, "plop", now, 0.1) then Q.Play("plop", x, y, z, size, share(v, 60, 600) + 0.06, h) end
			return
		end
	elseif h.count <= 2 and (h.kind == B.FOOT or h.kind == B.HAND) then
		if h.ent:IsPlayer() and h.kind == B.FOOT then return end -- the game has a player's steps in water
		local kind = h.kind == B.FOOT and "foot" or "hand"
		if now - (st.bodyHeard or -9) > 0.15 and again(st, kind, now, 0.12) then Q.Play(kind, x, y, z, size, share(v, 30, 450) + 0.05, h) end
		return
	elseif h.count <= 3 and size < 15 then
		if now - (st.bodyHeard or -9) > 0.15 and again(st, "limb", now, 0.12) then Q.Play("limb", x, y, z, size, share(v, 30, 450) + 0.05, h) end
		return
	end
	if not again(st, "body", now, 0.18) then return end
	local kind, extra = "body", 0.05
	if h.thing then kind = "crate"
	elseif v > 280 and h.flat > 0.55 and size > 18 then kind, extra = "belly", 0
	elseif v > 280 and size < 13 then kind, extra = "dive", 0 end
	local strength = share(v, 60, 700)
	if not Q.Play(kind, x, y, z, size, strength + extra, h) then return end
	st.bodyHeard = now
	if W.Native and W.Native.inWater then Q.Play("under", x, y, z - 20, size, strength) end
	-- what was thrown up comes down again
	if v > 120 then
		local back = math.Clamp(1.1 * v / max(gravity and gravity:GetFloat() or 600, 50), 0.3, 0.7)
		local much = strength * min(size / 24, 1.4)
		Q.Later(back, "fallback", x, y, z, size, much + 0.08)
		-- (the game's own clips are single drops: a handful of them)
		if not (NLSounds and NLSounds.Has("water.fallback")) then
			for _ = 1, floor(min(1 + 6 * much, 6)) do
				Q.Later(back * (0.75 + 0.8 * random()), "fallback", x + (random() - 0.5) * size * 3, y + (random() - 0.5) * size * 3, z, 8, 0.3 + 0.6 * much * random())
			end
		end
	end
end

function Q.Pull(h)
	if not on() or h.speed < 30 then return end
	local size = sqrt(h.area)
	if again(h.st, "rise", h.now, 0.2) then Q.Play("rise", h.x, h.y, h.plane.z, size, share(h.speed, 20, 320) * min(size / 16, 1) + 0.04) end
end

function Q.Head(ent, st, plane, under, seconds, x, y, now)
	if not on() then return end
	if under then
		if again(st, "bubbles", now, 1) then Q.Later(0.25, "bubbles", x, y, plane.z - 8, 10, 0.5) end
	elseif seconds > 0.6 and again(st, "rise", now, 0.4) then
		Q.Play("rise", x, y, plane.z, 10, 0.6)
	end
end

-- Somebody under water lets air go (cl_under.lua): louder with the ear under water too.
-- much: 0 to 1, nil: all of it.
function Q.Breath(x, y, z, size, much)
	if on() then Q.Play("bubbles", x, y, z, size, (W.Native and W.Native.inWater and 0.7 or 0.3) * (much or 1)) end
end

-- Bubbles burst at (x, y): three of them are heard in a second, as many as the eye can follow.
function Q.Pop(x, y, z, size)
	if not on() then return end
	local now = CurTime()
	if not Q.popAt or now - Q.popAt >= 1 or now < Q.popAt then Q.popAt, Q.pops = now, 0 end
	if Q.pops >= 3 then return end
	Q.pops = Q.pops + 1
	Q.Play("pop", x, y, z, size, 0.5)
end

function Q.Shot(x, y, z, power)
	if on() then Q.Play("plop", x, y, z, 5 * sqrt(power), 0.55 + 0.25 * min(power, 1.8)) end
end

function Q.Blast(x, y, z, depth, size, near)
	if not on() then return end
	Q.Play("blast", x, y, z, 30 * size, near)
	Q.Play("belly", x, y, z, 60 * size, near)
	Q.Later(0.85, "fallback", x, y, z, 50 * size, near)
	Q.Later(1.3, "fallback", x, y, z, 50 * size, 0.6 * near)
end

-- A drop leaves a body `from - z` units over the water; one in four is heard where it lands.
function Q.Drip(ent, st, x, y, z, from, pour, land)
	if not on() then return end
	local now = CurTime()
	if pour then
		-- as loud as there is water that runs off: a body lifted out pours, an arm that swims or a back at the surface hardly does
		local much = min((st.flow or 0) / PLENTY, 1)
		if much > 0.12 then Q.Loop(ent, st, "pour", x, y, z, 0.8 * much, 1, now) end
		return
	end
	if random() > (land and 0.12 or 0.28) or not again(st, "drip", now, 0.05) then return end
	local high = from - z
	if high > 1 and high < 400 then Q.Later(sqrt(2 * high / 600), "drip", x, y, z, 6 + 5 * random(), 0.25 + 0.6 * min(high / 60, 1)) end
end

function Q.Drag(ent, st, x, y, z, v, front, now)
	if not on() then return end
	if v < 90 and not (st.loops and st.loops.drag) then
		-- a slow stroke, a leg that wades
		if not ent:IsPlayer() and again(st, "wade", now, 0.42) then Q.Play("wade", x, y, z, sqrt(front), share(v, 40, 300) + 0.1) end
		return
	end
	Q.Loop(ent, st, "drag", x, y, z, share(v, 60, 480) * min(0.35 + front / 220, 1), 0.88 + min(v / 1400, 0.3), now)
end

---------------------------------------------------------------- loops

-- Keeps a loop on a body alive for the next moments; its strength (0 to 1) and pitch (1: as it is) follow.
function Q.Loop(ent, st, kind, x, y, z, strength, pitch, now)
	local l = st.loops and st.loops[kind]
	if not l then
		if #Q.loops >= LOOPS or strength < 0.04 then return end
		local e = EyePos()
		if (x - e.x) ^ 2 + (y - e.y) ^ 2 + (z - e.z) ^ 2 > HEAR * HEAR * 0.4 then return end
		l = { ent = ent, st = st, kind = kind, strength = 0, want = 0, sentAt = 0 }
		local ours, name = NLSounds, "water." .. kind
		Q.mine = true
		if ours and ours.Loop and ours.Has(name) then
			l.ours = ours.Loop(name, ent)
			if not l.ours then -- (too many: be silent)
				Q.mine = false
				return
			end
		else
			local k = Q.stock[kind]
			local patch = CreateSound(ent, k.clips[random(1, #k.clips)])
			if patch then
				patch:SetSoundLevel(k.level)
				patch:PlayEx(0.01, k.pitch)
			end
			l.patch, l.basis = patch, k
		end
		Q.mine = false
		if not l.ours and not l.patch then return end
		st.loops = st.loops or {}
		st.loops[kind] = l
		Q.loops[#Q.loops + 1] = l
		hook.Add("Think", "RTXWater_Sounds", Q.Think)
	end
	l.want, l.pitch, l.till = max(strength, l.till == now and l.want or 0), pitch, now
end

local function stopLoop(i)
	local l = Q.loops[i]
	if l.ours then l.ours:Stop(0.1) else l.patch:Stop() end
	if l.st.loops then l.st.loops[l.kind] = nil end
	Q.loops[i] = Q.loops[#Q.loops]
	Q.loops[#Q.loops] = nil
end

function Q.Forget(ent)
	for i = #Q.loops, 1, -1 do
		if Q.loops[i].ent == ent then stopLoop(i) end
	end
end

function Q.Stop()
	for i = #Q.loops, 1, -1 do stopLoop(i) end
	Q.queue, Q.held = {}, {}
	Q.lately, Q.latelyAt = {}, 0
	hook.Remove("Think", "RTXWater_Sounds")
	hook.Remove("EntityEmitSound", "RTXWater_Sounds")
end

-- Did we play a splash near the same waterline in this short window?
local function soundedAt(x, y, z, since)
	local l = Q.lately
	for i = 1, #l, 4 do
		if l[i + 3] >= since and l[i + 3] <= since + 2 * HOLD and math.abs(l[i + 2] - z) <= 32
			and (l[i] - x) ^ 2 + (l[i + 1] - y) ^ 2 < 64 * 64 then return true end
	end
	return false
end

-- Only while something waits or loops.
function Q.Think()
	local now = CurTime()
	local q = Q.queue
	for i = #q, 1, -1 do
		local s = q[i]
		if now >= s.t or now < s.t - 5 then
			q[i] = q[#q]
			q[#q] = nil
			if now < s.t + 1 then Q.Play(s.kind, s.x, s.y, s.z, s.size, s.strength) end
		end
	end
	-- the game's own splashes, held for a moment: nothing of ours sounded there, so they are played after all
	local held = Q.held
	for i = #held, 1, -1 do
		local s = held[i]
		if now >= s.t or now < s.t - 5 then
			held[i] = held[#held]
			held[#held] = nil
			if now < s.t + 1 and not soundedAt(s.x, s.y, s.z, s.t - 2 * HOLD) then
				Q.mine = true
				AT:SetUnpacked(s.x, s.y, s.z)
				sound.Play(s.name, AT, s.level, s.pitch, s.volume)
				Q.mine = false
			end
		end
	end
	local all = W.Share("sounds")
	for i = #Q.loops, 1, -1 do
		local l = Q.loops[i]
		if not IsValid(l.ent) or all <= 0 then stopLoop(i) else
			local dt = min(FrameTime(), 0.1)
			local want = now - l.till < 0.12 and l.want or 0
			local step = dt / LOOP_FADE
			if want > l.strength then l.strength = min(l.strength + step * 1.6, want) else l.strength = max(l.strength - step, want) end
			if l.strength <= 0 and now - l.till > 0.2 then stopLoop(i)
			elseif now - l.sentAt > 0.05 or now < l.sentAt then
				l.sentAt = now
				Q.mine = true
				if l.ours then
					l.ours:Set(l.strength * min(all, 1), 100 * l.pitch, 0.06)
				else
					l.patch:ChangeVolume(math.Clamp(l.strength * l.basis.volume * all, 0, 1), 0)
					l.patch:ChangePitch(math.Clamp(l.basis.pitch * l.pitch, 40, 180), 0)
				end
				Q.mine = false
			end
		end
	end
	if #q == 0 and #held == 0 and #Q.loops == 0 then hook.Remove("Think", "RTXWater_Sounds") end
end

---------------------------------------------------------------- the game's own

-- The game plays one of three clips at one loudness for a bottle and a car, with its splash effect on this
-- computer. Ours goes by size and speed; both together would be a double.
-- And an explosion's sound, played here at its place by the same kind of effect, is how RTX Water learns of
-- blasts, on any server and from any weapon.
function Q.Heard(d)
	local name = d.SoundName
	if Q.mine or not name then return end
	if name:find("ambient/water/water_splash", 1, true) then
		-- (at water that RTX Water does not have, a moving pool for instance, it is the game's; so is one without a place)
		local pos = d.Pos
		if W.source and pos then W.Ripples.Splashed(pos) end
		if not pos or not on() or not W.Surface.PlaneAt(pos.x, pos.y, pos.z - 32, pos.z + 32) then return end
		-- A body here may have made no sound, e.g. when the bank had no free channel.
		if soundedAt(pos.x, pos.y, pos.z, CurTime() - HOLD) then return false end
		if #Q.held < 16 then
			Q.held[#Q.held + 1] = { t = CurTime() + HOLD, name = name, x = pos.x, y = pos.y, z = pos.z,
				level = d.SoundLevel or 75, pitch = d.Pitch or 100, volume = d.Volume or 1 }
			hook.Add("Think", "RTXWater_Sounds", Q.Think)
			return false
		end
	elseif d.Pos and name:find("explode", 1, true) then
		W.Ripples.BlastAt(d.Pos, name:find("underwater", 1, true) ~= nil)
	end
end

function Q.Start()
	hook.Add("EntityEmitSound", "RTXWater_Sounds", Q.Heard)
end
