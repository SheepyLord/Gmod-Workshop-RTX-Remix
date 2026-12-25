-- RTX Water native core (lua/bin/gmcl_rtxwater_win64.dll), when installed.
--
-- The module builds the water surface and its ripples in C++ and hands them to
-- Remix through its C API: calm water sits in persistent Remix instances (no
-- per-frame work at all), ripple tiles are tessellated on a worker thread, and the
-- water material is a Remix API material, so its colour, clarity and refraction can
-- be set freely (rtx_water_custom), and the camera can start inside it while the view
-- is under water. Its Remix calls that must not run on this thread go out to the
-- render thread from the draw hook (N.Frame). Without the module, cl_surface.lua and
-- cl_ripples.lua draw the water through GMod meshes and the Remix mod's materials.

local W = RTXWater
local D = RTXWater_Data
local N = W.Native or {}
W.Native = N

local LIQUID = bit.bor(CONTENTS_WATER, CONTENTS_SLIME)
local PATIENCE = 3         -- s for which the engine's render queue may refuse before the core is stopped
local REFUSALS = 5         -- how often it is taken back after that

local function cvar(name, default, help, lo, hi)
	local c = CreateClientConVar(name, default, true, false, help, lo, hi)
	W.cv[name] = c
	return c
end

N.cvNative = cvar("rtx_water_native", "1", "Use the RTX Water native core when it is installed", 0, 1)
N.cvCustom = cvar("rtx_water_custom", "0", "Use rtx_water_color/clarity/ior instead of the water type's look (native core only)", 0, 1)
N.cvColor = cvar("rtx_water_color", "0.62 0.89 0.97", "Custom water colour: what survives the clarity distance (r g b, 0-1)")
N.cvClarity = cvar("rtx_water_clarity", "150", "Custom water clarity: distance in units for the colour above", 5, 5000)
N.cvIor = cvar("rtx_water_ior", "1.333", "Custom water index of refraction", 1, 2)
-- GitHub issue 46: without it Remix takes an underwater camera for one in air, so the sky seen from below is black.
N.cvUnderwater = cvar("rtx_water_underwater_camera", "1",
	"Under water the camera starts inside the water (native core): Snell's window overhead, the sky through it; 0 treats it as in air", 0, 1)

for _, c in ipairs({ N.cvNative, N.cvCustom, N.cvColor, N.cvClarity, N.cvIor }) do
	cvars.AddChangeCallback(c:GetName(), function() if W.ScheduleRefresh then W.ScheduleRefresh() end end, "RTXWater")
end

local function selector()
	return RTXFixesLoadNative or (RTXFixesXNativeReady == true and include("rtx_water/previous_native.lua"))
end

function N.Load()
	local load = selector()
	if not load then return false end
	if N.tried then return N.ok end
	local ok, name, why = pcall(load, "rtxwater")
	if ok and not name then
		N.error = why -- a missing installation can be retried later
		return false
	end
	N.tried = true
	if not ok then
		N.error = tostring(name)
		error(name, 0)
	end
	if not RTXWaterNative then
		N.error = "RTXWaterNative was not registered"
		return false
	end
	local inited, why = RTXWaterNative.Init()
	if not inited then
		N.error = why
		return false
	end
	N.ok, N.error = true, nil
	return true
end

function N.Wanted()
	if not N.cvNative:GetBool() then return false end
	local ok, loaded = pcall(N.Load)
	if ok then return loaded end
	ErrorNoHalt("[RTX Water] " .. tostring(loaded) .. "\n")
	return false
end

local function customColor()
	local t = string.Explode(" ", string.Trim(N.cvColor:GetString()))
	local r, g, b = tonumber(t[1]), tonumber(t[2]), tonumber(t[3])
	if not (r and g and b) then return nil end
	return { math.Clamp(r, 0.001, 1), math.Clamp(g, 0.001, 1), math.Clamp(b, 0.001, 1) }
end

-- Material for the native core from the resolved state.
function N.MaterialFor(s)
	local m = D.types[s.type].material
	local wave = D.waves[s.waves]
	local color, distance, ior = m.color, m.distance, m.ior
	if N.cvCustom:GetBool() then
		color = customColor() or color
		distance = math.Clamp(N.cvClarity:GetFloat(), 5, 5000)
		ior = math.Clamp(N.cvIor:GetFloat(), 1, 2)
	end
	return {
		color = color, distance = distance, ior = ior,
		normal = wave.texture or "", diffuse = m.diffuse or "",
		animated = wave.motion ~= nil,
	}
end

-- The limits of the module's SetSurface (its surface_limits.h). A core with MaxTiles (the large-water
-- patch) takes a map's whole sea and counts the tiles itself; an older one is sent no more than
-- before (8,192 tiles, against the faces' area).
local LIMITS_LARGE = { planes = 192, faces = 6144, vertices = 75000 }
local LIMITS_OLD = { planes = 128, faces = 4096, vertices = 50000, tiles = 8192 }

-- The discovered water planes in the module's format (same order as S.planes).
function N.SurfaceTable()
	local maxTiles = RTXWaterNative and tonumber(RTXWaterNative.MaxTiles)
	local limit = maxTiles and LIMITS_LARGE or LIMITS_OLD
	local planes = {}
	local tiles, faces, vertices = 0, 0, 0
	for i, plane in ipairs(W.Surface.planes) do
		if i > limit.planes then return nil, "native water plane limit" end
		faces = faces + #plane.polys
		if faces > limit.faces then return nil, "native water face limit" end
		for _, poly in ipairs(plane.polys) do
			vertices = vertices + #poly / 2
			if vertices > limit.vertices then return nil, "native water vertex limit" end
		end
		tiles = tiles + (plane.tileEstimate or 0)
		if tiles > (maxTiles or limit.tiles) then return nil, "native water tile limit" end
		plane.index = i
		planes[i] = { z = plane.z, polys = plane.polys }
	end
	return planes
end

function N.Apply(s, surfaceChanged)
	N.retiring, N.drained, N.inWater = false, false, nil
	local mat = N.MaterialFor(s)
	local key = table.concat({ mat.color[1], mat.color[2], mat.color[3], mat.distance, mat.ior, mat.normal, mat.diffuse, tostring(mat.animated) }, "|")
	if key ~= N.materialKey then
		RTXWaterNative.SetMaterial(mat)
		N.materialKey = key
	end
	local repeatUnits = (D.waves[s.waves].repeatUnits or 256) * s.scale
	if surfaceChanged or not N.surfaceSet then
		local planes, why = N.SurfaceTable()
		local tiles
		if planes then tiles, why = RTXWaterNative.SetSurface(planes, repeatUnits) end
		if not tiles then
			N.ok, N.error = false, why or "native surface limit"
			N.Stop()
			W.ScheduleRefresh()
			return
		end
		N.tiles = tiles
		N.surfaceSet = true
		N.repeatUnits = repeatUnits
	elseif math.abs((N.repeatUnits or 0) - repeatUnits) > 0.01 then
		RTXWaterNative.SetRepeat(repeatUnits)
		N.repeatUnits = repeatUnits
	end
end

-- This unsaved client convar carries unfinished retirement across a Lua-state
-- change. A never-started or already drained core costs no native open.
local pending = CreateClientConVar("rtx_water_cleanup_pending", "0", false, false, "Native water retirement pending", 0, 1)
local function retryCleanup()
	hook.Add("PreDrawTranslucentRenderables", "RTXWater_NativeStop", function(depth, sky)
		if depth or sky or not RTXWaterNative then return end
		local ok, drained = RTXWaterNative.Flush(FrameNumber())
		if not ok then return end
		if drained == nil then
			local stats = RTXWaterNative.Stats()
			drained = stats.pendingDestroys == 0 and stats.jobsRun == stats.jobsQueued
		end
		if not drained then return end
		N.retiring = false
		pending:SetBool(false)
		hook.Remove("PreDrawTranslucentRenderables", "RTXWater_NativeStop")
		-- (it had been stopped because the queue refused; now it takes calls again)
		if N.refused then
			N.refused = nil
			N.ok, N.error = true, nil
			if W.running then W.ScheduleRefresh() end
		end
	end)
end

function N.Stop()
	if N.tried and RTXWaterNative and not N.retiring then
		RTXWaterNative.Shutdown()
		N.retiring = true
		pending:SetBool(true)
		retryCleanup()
	end
	N.surfaceSet, N.materialKey, N.repeatUnits = false, nil, nil
end

hook.Add("InitPostEntity", "RTXWater_ResumeRetirement", function()
	if not pending:GetBool() then return end
	local load = selector()
	if load and load("rtxwater") and RTXWaterNative then retryCleanup() end
end)

-- Once per drawn frame, from the draw hook: the core destroys meshes it no longer uses
-- and hands its Remix calls to the render thread (Remix must not be called from here
-- while GMod renders on its own thread). First it learns whether the view is in the
-- water: the camera then starts inside the water material, so seen from below the surface shows
-- Snell's window and mirrors everything past the critical angle. rtx_water_underwater_camera 0 leaves the camera
-- in air (the view before native core 5, kept for comparison: the sky seen from below is black).
-- While RTX Water rests (cl_ripples.lua) and the core has nothing left to hand over, it is not called at all.
function N.Frame()
	if not N.ok then return end
	local frame = FrameNumber()
	if frame ~= N.frame and RTXWaterNative.SetCameraInWater then
		N.frame = frame
		local inWater = N.cvUnderwater:GetBool() and bit.band(util.PointContents(EyePos()), LIQUID) ~= 0
		-- (in the water it is told again every frame; in air once)
		if inWater or N.inWater ~= false then
			RTXWaterNative.SetCameraInWater(inWater)
			if W.Lens and N.inWater ~= inWater then W.Lens.View(inWater) end
			N.inWater, N.drained = inWater, false
		end
	end
	if N.drained and W.Ripples and W.Ripples.resting then return end
	local ok, drained = RTXWaterNative.Flush(frame)
	N.drained = drained == true
	if ok then
		N.failing = nil
		return
	end
	-- A picture in which the engine's queue cannot be used is not the end: what waits goes with the next one. Only when it stays so
	-- RTX Water goes on without the core, and says so; and takes the core back as soon as the queue does, a few times on a map.
	local now = RealTime()
	if not N.failing or now < N.failing then N.failing = now end
	if now - N.failing < PATIENCE then return end
	N.failing = nil
	-- (which of its questions the queue did not answer: a core of 24 December says so)
	local which = RTXWaterNative.Stats and RTXWaterNative.Stats().refused
	N.ok, N.error = false, "the game's render queue could not be used" .. (which and which ~= "" and " (" .. which .. ")" or "")
	N.refusals = (N.refusals or 0) + 1
	N.refused = N.refusals <= REFUSALS or nil
	MsgN("[RTXWater] the native core stops: " .. N.error .. (N.refused and "; it goes on as soon as it can" or ""))
	N.Stop()
	W.ScheduleRefresh()
end
