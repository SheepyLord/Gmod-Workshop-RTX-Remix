-- RTX Water core: settings, water types, Remix options and the map's own water materials.
--
-- How it works under Remix:
-- * Source draws what lies below an opaque water surface only into its refraction
--   texture, so Remix sees no pool floor and the water renders black. The water
--   materials are flagged translucent, which makes Source draw the underwater world
--   in the main view.
-- * The map's water faces are not drawn (their materials' no-draw flag) and carry the
--   "hidden" tag texture (Remix hides that hash), and this addon draws every water
--   surface itself (cl_surface.lua), so it controls the wave pattern's scale and can
--   bend the surface into real waves (the native core's simulation fed by
--   cl_bodies.lua, or cl_ripples.lua's rings). The no-draw flag keeps the map's faces
--   away whatever Remix does with the hash (GitHub issue 46): a lost category, or a
--   tag the game loaded from another copy, left them drawn as the tag's grey noise.
-- * A self-check (W.CheckTags) reads each tag file as the game loads it against its
--   CRC-32 in cl_data.lua, names other add-ons that carry RTX Water's files, and keeps
--   trying categories Remix refused; rtx_water_status and the settings panel say so.
-- * The surface it draws carries the tag of the chosen water type and wave pattern;
--   the Remix mod has one translucent material per tag, so a type or wave change is
--   a texture swap. Wave strength, speed and direction are Remix animated-water
--   options, set while a map with water is loaded and restored afterwards.
-- * The engine's own water effects are flat sprites at the map's water height. Its ripple
--   and wake quads are hidden while this addon draws the surface (its waves are real), and
--   the spray of bullet and body splashes while it makes splashes of its own.
-- * While Source draws (the renderer switch) the map's own water is back with its textures, and so are
--   the engine's effects on it. The waves, bodies and marks go on: "While Source draws" below.
-- * What bodies do in the water is found part by part (cl_contacts.lua) and drives waves, splashes, white
--   water, sounds and drips. While nothing is at the water, nothing of all this runs (cl_ripples.lua).

RTXWater = RTXWater or {}
local W = RTXWater
local D = RTXWater_Data

local CAT_HIDDEN = bit.lshift(1, 9)
local CAT_ANIMATED_WATER = bit.lshift(1, 18)
local MATERIAL_VAR_NO_DRAW = 4
local MATERIAL_VAR_TRANSLUCENT = 2097152

-- The engine's water effect materials (client.dll's effects): FX_WaterRipple's quad, which
-- bullets, splashes and explosions leave on the water, and vehicles' wakes; the spray of
-- FX_GunshotSplash (bullets, and bodies going in). Explosions keep their columns (splash1,
-- splash3), which ours hide.
local EFFECT_WAKES = { "effects/splashwake1", "effects/splashwake3", "effects/splashwake4" }
local EFFECT_SPRAY = { "effects/splash2" }

function W.log(fmt, ...)
	MsgC(Color(90, 200, 255), "[RTXWater] ", Color(225, 225, 225), string.format(fmt, ...), "\n")
end
local log = W.log

-- How much of an effect the player wants: 1 as made, 0 none of it; and how many seconds a thing stays wet. (cl_options.lua,
-- which has the settings, puts its own in the place of these.) Asked where an effect is made, so a change shows at once.
W.Share = W.Share or function(id)
	local c = (id == "sounds" or id == "lens") and W.cv and W.cv[id]
	return c and c:GetFloat() or 1
end
W.WetSeconds = W.WetSeconds or function() return 90 end

-- Game-thread time, in seconds, averaged over recent frames and scans (rtx_water_status).
W.perf = W.perf or { draw = 0, scan = 0 }

---------------------------------------------------------------- settings

local function cvar(name, default, help, lo, hi)
	return CreateClientConVar(name, default, true, false, help, lo, hi)
end

W.cv = {
	enable = cvar("rtx_water_enable", "1", "Draw water with RTX Water (needs RTX Remix)", 0, 1),
	type = cvar("rtx_water_type", "auto", "Water type: auto, " .. table.concat(D.order.types, ", ")),
	waves = cvar("rtx_water_waves", "auto", "Wave pattern: auto, " .. table.concat(D.order.waves, ", ")),
	strength = cvar("rtx_water_wave_strength", "1", "Wave height multiplier", 0, 3),
	speed = cvar("rtx_water_wave_speed", "1", "Wave speed multiplier", 0, 5),
	direction = cvar("rtx_water_wave_direction", "35", "Direction the waves travel, degrees", 0, 360),
	scale = cvar("rtx_water_wave_scale", "1", "Wave size multiplier", 0.25, 4),
	light = cvar("rtx_water_light", "100", "How much the water itself glows and how strong the shafts of light in it are, percent (100: as made)", 0, 200),
	interaction = cvar("rtx_water_interaction", "1", "Waves from players, NPCs and objects", 0, 1),
	interactionStrength = cvar("rtx_water_interaction_strength", "1", "How hard bodies and bullets push the water", 0, 3),
	reach = cvar("rtx_water_interaction_reach", "1", "How far waves from bodies and bullets travel before they die out (multiplier)", 0.25, 4),
	quality = cvar("rtx_water_interaction_quality", "3", "Water simulation quality: 1 low, 2 medium, 3 high, 4 ultra", 1, 4),
	bullets = cvar("rtx_water_bullets", "1", "Bullet impacts make waves", 0, 1),
	splashes = cvar("rtx_water_splashes", "1", "Splashes: white water, drops, sheets and jets thrown up by bodies and bullets", 0, 1),
	splashStrength = cvar("rtx_water_splash_strength", "1", "How high and how much water splashes (multiplier)", 0, 3),
	splashDrops = cvar("rtx_water_splash_drops", "200", "How many drops may fly at once (200: normal; the native core flies ten times as many, 4096 at most)", 0, 1000),
	splashRandom = cvar("rtx_water_splash_randomness", "0.5", "How much splashes vary (0: the same every time)", 0, 1),
	mesh = cvar("rtx_water_mesh", "1", "Draw the water surface with RTX Water (0: the map's own faces, no waves from interaction)", 0, 1),
}

-- Defaults that changed. A game keeps archived settings as they were, so one that still holds an old
-- default is moved to the new one once; a value the player chose otherwise stays.
-- * Version 2 (GitHub issue 32, ADR 0374): High simulation quality and 60 wave updates a second.
-- * Version 3 (ADR 0540): what the RTX package's first-run table had given every new player, the values of
--   its author's old install: splashes off, waves and splashes three times as strong, 1,000 drops, and a
--   custom look that bends light by 1.099 only and hides the map's own kind of water. Splashes are on for
--   everybody once; whoever turns them off after that has them off. The look goes back to the map's only
--   where all four of its values are the old ones.
-- rtx_water_defaults records the version of the defaults the settings were moved to; it is not
-- a setting (rtx_water_reset leaves it alone).
W.DEFAULTS_VERSION = 3
W.OLD_DEFAULTS = {
	{ since = 2, name = "rtx_water_interaction_quality", old = "2", new = "3" },
	{ since = 2, name = "rtx_water_interaction_rate", old = "30", new = "60" },
	{ since = 3, name = "rtx_water_splashes", old = "0", new = "1" },
	{ since = 3, name = "rtx_water_splash_strength", old = "3", new = "1" },
	{ since = 3, name = "rtx_water_splash_drops", old = "1000", new = "200" },
	{ since = 3, name = "rtx_water_interaction_strength", old = "3", new = "1" },
	{ since = 3, name = "rtx_water_custom", old = "1", new = "0",
		with = { rtx_water_color = "0.62 0.89 0.97", rtx_water_clarity = "150", rtx_water_ior = "1.099" } },
	{ since = 3, name = "rtx_water_ior", old = "1.099", new = "1.333",
		with = { rtx_water_color = "0.62 0.89 0.97", rtx_water_clarity = "150" } },
}
local defaultsVersion = CreateClientConVar("rtx_water_defaults", "0", true, false,
	"Version of RTX Water's defaults the settings were moved to (set by the game)", 0, 1000)

-- The game saves "3" as "3.000000" once a slider has touched it.
local function holds(name, value)
	local c = GetConVar(name)
	if not c then return false end
	local now = c:GetString()
	local a, b = tonumber(now), tonumber(value)
	if a and b then return math.abs(a - b) < 1e-4 end
	return now == value
end

function W.MoveOldDefaults()
	local from = defaultsVersion:GetInt()
	if from >= W.DEFAULTS_VERSION then return false end
	-- all of them are looked at before any is changed: some go only together
	local move = {}
	for _, d in ipairs(W.OLD_DEFAULTS) do
		local same = d.since > from and holds(d.name, d.old)
		for name, value in pairs(same and d.with or {}) do same = same and holds(name, value) end
		if same then move[#move + 1] = d end
	end
	for _, d in ipairs(move) do
		local c = GetConVar(d.name)
		if c.SetString then c:SetString(d.new) else RunConsoleCommand(d.name, d.new) end
	end
	if defaultsVersion.SetInt then defaultsVersion:SetInt(W.DEFAULTS_VERSION)
	else RunConsoleCommand("rtx_water_defaults", tostring(W.DEFAULTS_VERSION)) end
	return true
end

-- Map profiles. Map addons can answer hook "RTXWater_MapProfile" (map name) with a
-- table: type, waves, wave_strength, wave_speed, wave_scale, interaction, lapping (how lively the water laps at its shores,
-- 0 to 1: foam comes and goes there; without it that goes by the waves), kinds (which water is a pool, a lake, a river or
-- the sea: one of these names for all of it, or a list of { x, y, z, "pool" }; without it cl_kinds.lua looks).
-- Water is calm unless the player or a map's profile asks for waves (the user's request of 2026-12-19, ADR 0430).
W.DEFAULT_WAVES = "calm"
-- How lively the water laps at its shores for each wave pattern. Calm water leaves them clean.
W.LAPPING = { calm = 0, ripple = 0.35, swell = 0.8 }
W.BuiltinProfiles = {
	gm_construct = { type = "lake" },
}

function W.Resolve()
	local p = W.profile or {}
	local t = W.cv.type:GetString()
	if not D.types[t] then t = (D.types[p.type or ""] and p.type) or W.detectedType or "lake" end
	local w = W.cv.waves:GetString()
	if not D.waves[w] then w = (D.waves[p.waves or ""] and p.waves) or W.DEFAULT_WAVES end
	-- the native core draws the surface itself, so it needs the redrawn surface
	local mesh = W.cv.mesh:GetBool()
	local native = mesh and W.Native ~= nil and W.Native.Wanted()
	-- Without the native core, water too large for Lua's own meshes keeps the map's faces (with this
	-- material, no waves from bodies): a map's whole sea would cost Lua seconds and hundreds of MB.
	if mesh and not native and not W.Surface.LuaFits() then mesh = false end
	local interaction = W.cv.interaction:GetBool() and p.interaction ~= false and mesh
	return {
		type = t,
		waves = w,
		strength = W.cv.strength:GetFloat() * (p.wave_strength or 1),
		speed = W.cv.speed:GetFloat() * (p.wave_speed or 1),
		direction = W.cv.direction:GetFloat(),
		scale = math.max(W.cv.scale:GetFloat() * (p.wave_scale or 1), 0.05),
		interaction = interaction,
		interactionStrength = W.cv.interactionStrength:GetFloat(),
		reach = math.Clamp(W.cv.reach:GetFloat(), 0.25, 4),
		quality = math.Clamp(W.cv.quality:GetInt(), 1, 4),
		bullets = W.cv.bullets:GetBool(),
		-- splashes come from what the interaction tracks
		splashes = interaction and W.cv.splashes:GetBool() and W.Share("splashes") > 0,
		splashStrength = math.Clamp(W.cv.splashStrength:GetFloat(), 0, 3),
		splashDrops = math.Clamp(W.cv.splashDrops:GetInt(), 0, 1000),
		splashRandom = math.Clamp(W.cv.splashRandom:GetFloat(), 0, 1),
		mesh = mesh,
		native = native,
		lapping = math.Clamp(tonumber(p.lapping) or W.LAPPING[w] * W.cv.strength:GetFloat() * (p.wave_strength or 1), 0, 1),
	}
end

-- Closest water type to the map's own water colour ($fogcolor), so maps look like
-- their authors meant: murky ponds stay murky, swimming pools stay blue.
function W.DetectType(materialNames)
	local best, bestD
	for name in pairs(materialNames) do
		local m = Material(name)
		local fc = (not m:IsError()) and m:GetVector("$fogcolor")
		if fc and (fc.x + fc.y + fc.z) > 0 then
			local fogEnd = m:GetFloat("$fogend") or 0
			for id, t in pairs(D.types) do
				local c = t.match
				local d = (fc.x - c[1]) ^ 2 + (fc.y - c[2]) ^ 2 + (fc.z - c[3]) ^ 2
				-- short fog (under ~200 units) reads as cloudy water
				if fogEnd > 0 and fogEnd < 200 and (id == "murky" or id == "muddy") then d = d * 0.5 end
				if not bestD or d < bestD then best, bestD = id, d end
			end
			break
		end
	end
	return best
end

---------------------------------------------------------------- Remix options

W.saved = W.saved or {}

local function setOption(key, value)
	if W.saved[key] == nil then
		-- GetConfigVariable reports the rtx.conf value, which is what to restore
		local ok, v = pcall(RemixConfig.GetConfigVariable, key)
		W.saved[key] = (ok and v ~= nil and v ~= "") and tostring(v) or false
	end
	local ok, taken = pcall(RemixConfig.SetConfigVariable, key, value)
	return ok and taken ~= false
end

W.SetOption = setOption

local LIGHT = "rtx.gmod.water.lightInWater"
local function restoreOptions()
	if W.lightGiven and not W.saved[LIGHT] then W.saved[LIGHT] = "1.00" end
	for key, v in pairs(W.saved) do
		if v then pcall(RemixConfig.SetConfigVariable, key, v) end
	end
	W.saved, W.lightGiven = {}, nil
end

local function vec2(x, y) return string.format("%.4f, %.4f", x, y) end

local function rotate(m, deg)
	local a = math.rad(deg)
	local c, s = math.cos(a), math.sin(a)
	return m[1] * c - m[2] * s, m[1] * s + m[2] * c
end

-- How much light the water itself throws back, a metre: next to none in a spring, all of it in mud (a renderer that knows
-- rtx.gmod.water; another refuses the option). For a look of one's own the renderer goes by its clarity itself.
local SCATTERING = { pool = 0.05, clear = 0.05, ocean = 0.2, lake = 0.17, murky = 3, muddy = 15 }
local function scattering(s)
	local own = s.native and W.Native and W.Native.cvCustom and W.Native.cvCustom:GetBool()
	return not own and SCATTERING[s.type] or 0.08
end

-- Seconds until white water is nearly gone. A bubble lasts some two seconds in fresh water and nearly four in the sea, and dirty water keeps it
-- longer (whitecaps: Callaghan and others 2012).
local FOAM_SECONDS = { pool = 5, clear = 5, lake = 6, ocean = 9, murky = 9, muddy = 11 }
local function foamSeconds(s)
	local c = GetConVar("rtx_water_foam_time")
	return (FOAM_SECONDS[s.type] or 6) * math.Clamp(c and c:GetFloat() or 100, 25, 400) / 100
end

-- The page's slider for the light in the water. RTX Remix has the same one in its own menu: at 100, as made, that one is
-- left alone, and written only once when the page's comes back to 100.
local function applyLight()
	local percent = math.floor(math.Clamp(W.cv.light:GetFloat(), 0, 200) + 0.5)
	if percent == (W.lightGiven or 100) then return end
	setOption(LIGHT, string.format("%.2f", percent / 100))
	W.lightGiven = percent
end

local function applyOptions(s)
	local wave = D.waves[s.waves]
	-- (a renderer that knows the one knows the other)
	W.knowsLight = setOption("rtx.gmod.water.scattering", string.format("%.3f", scattering(s)))
	applyLight()
	if W.knowsLight then
		setOption("rtx.gmod.water.foamSeconds", string.format("%.2f", foamSeconds(s)))
		setOption("rtx.gmod.water.foamLapping", string.format("%.2f", s.lapping))
	end
	setOption("rtx.translucentMaterial.animatedWaterEnable", "True")
	setOption("rtx.translucentMaterial.normalIntensity", string.format("%.3f", s.strength))
	if wave.motion then
		-- motion is in texture repeats per second: scale it so the waves keep their
		-- world speed when the pattern is resized, and turn it to the chosen heading
		local base = math.deg(math.atan2(wave.motion[1][2], wave.motion[1][1]))
		local k = s.speed / s.scale
		local px, py = rotate(wave.motion[1], s.direction - base)
		local sx, sy = rotate(wave.motion[2], s.direction - base)
		setOption("rtx.translucentMaterial.animatedWaterPrimaryNormalMotion", vec2(px * k, py * k))
		setOption("rtx.translucentMaterial.animatedWaterSecondaryNormalMotion", vec2(sx * k, sy * k))
	end
end

---------------------------------------------------------------- texture categories

-- What the self-check found on this map (setCategories, W.CheckTags); reset at each start.
W.health = W.health or {}

-- A call Remix refused (its API not ready, or the runtime refusing the hash) is no longer taken as done: the
-- maintenance timer tries again every 5 seconds (GitHub issue 46). W.health.categories is true once every
-- category was taken, else what went wrong.
local function setCategories()
	if W.categoriesSet then return true end
	local failed, why = 0, nil
	local function set(hash, category)
		local ok, res = pcall(RemixMaterial.SetHashCategory, hash, category)
		if not ok or res == false then
			failed = failed + 1
			why = why or (ok and "the runtime refused it" or tostring(res))
		end
	end
	set(D.hidden.hash, CAT_HIDDEN)
	for _, picture in pairs(D.spray) do
		if picture.category then set(picture.hash, bit.lshift(1, picture.category)) end
	end
	for _, t in pairs(D.types) do
		for wid, tag in pairs(t.tags) do
			if D.waves[wid].motion then set(tag.hash, CAT_ANIMATED_WATER) end
		end
	end
	local h = W.health
	h.categoryTries = (h.categoryTries or 0) + 1
	W.categoriesSet = failed == 0
	if W.categoriesSet then
		if h.categories ~= nil and h.categories ~= true then
			log("RTX Remix took RTX Water's texture categories after %d tries", h.categoryTries)
		end
		h.categories = true
	else
		if h.categories == nil or h.categories == true then
			log("RTX Remix did not take %d of RTX Water's texture categories (%s); trying again every 5 seconds",
				failed, why)
		end
		h.categories = why
	end
	return W.categoriesSet
end

local function clearCategories()
	if not W.categoriesSet then return end
	pcall(RemixMaterial.RemoveHashCategory, D.hidden.hash)
	for _, picture in pairs(D.spray) do
		if picture.category then pcall(RemixMaterial.RemoveHashCategory, picture.hash) end
	end
	for _, t in pairs(D.types) do
		for _, tag in pairs(t.tags) do pcall(RemixMaterial.RemoveHashCategory, tag.hash) end
	end
	W.categoriesSet = false
end

---------------------------------------------------------------- the map's water materials

W.original = W.original or {}

-- A material's flags. GetInt gives nil for a material that has none set yet (seen on the default branch's game
-- at a map's start, for a material nothing had drawn): that is no flag, not an error.
local function flagsOf(m)
	return m:GetInt("$flags") or 0
end

local function texName(m, key)
	local t = m:GetTexture(key)
	if not t or t:IsError() then return nil end
	return t:GetName()
end

-- names: material name -> true; tag: texture bound to the map's own water faces
-- The original textures and flags of the materials we change are kept on disk as well:
-- they are not restored while a map unloads (see W.Stop), and a water material another
-- map shares may still be cached, with our tags, when the next map starts.
local ORIGINALS = "rtx_water/originals.json"

local function saveOriginals()
	if next(W.original) == nil then
		file.Delete(ORIGINALS)
		return
	end
	file.CreateDir("rtx_water")
	file.Write(ORIGINALS, util.TableToJSON(W.original))
end

local function isOurTag(name)
	if not name then return false end
	if name == D.hidden.texture then return true end
	for _, t in pairs(D.types) do
		for _, tag in pairs(t.tags) do
			if tag.texture == name then return true end
		end
	end
	return false
end

-- Puts back materials a previous map left with our tags, or effects it left hidden.
local function recoverOriginals()
	local saved = util.JSONToTable(file.Read(ORIGINALS, "DATA") or "") or {}
	local n = 0
	for name, o in pairs(saved) do
		local m = Material(name)
		if m:IsError() then
			-- gone
		elseif o.effect then
			if bit.band(flagsOf(m), MATERIAL_VAR_NO_DRAW) ~= 0 then
				m:SetInt("$flags", o.flags or 0)
				n = n + 1
			end
		elseif isOurTag(texName(m, "$basetexture")) or isOurTag(texName(m, "$normalmap"))
			or bit.band(flagsOf(m), bit.bnot(o.flags or 0), MATERIAL_VAR_NO_DRAW) ~= 0 then
			if o.normal then m:SetTexture("$normalmap", o.normal) end
			if o.base then m:SetTexture("$basetexture", o.base) end
			m:SetInt("$flags", o.flags or 0)
			n = n + 1
		end
	end
	file.Delete(ORIGINALS)
	if n > 0 then log("restored %d water materials an earlier map left changed", n) end
end

-- hide: the faces are this addon's to draw, so the engine draws none of them (MATERIAL_VAR_NO_DRAW). The material
-- stays translucent, which is what makes Source draw the world below the water in the main view. Without hide, a
-- no-draw flag this addon set is taken off again; one the material had of its own stays.
local function fixMaterials(names, tag, hide)
	local n = 0
	for name in pairs(names) do
		local m = Material(name)
		if not m:IsError() then
			if not W.original[name] then
				W.original[name] = { flags = flagsOf(m), normal = texName(m, "$normalmap"), base = texName(m, "$basetexture") }
				saveOriginals()
			end
			-- the Water shader binds $normalmap, which gives the draw its Remix hash
			if texName(m, "$normalmap") ~= tag then m:SetTexture("$normalmap", tag) end
			if texName(m, "$basetexture") ~= tag then m:SetTexture("$basetexture", tag) end
			local f = flagsOf(m)
			local want = bit.bor(f, MATERIAL_VAR_TRANSLUCENT)
			if hide then
				want = bit.bor(want, MATERIAL_VAR_NO_DRAW)
			elseif bit.band(W.original[name].flags or 0, MATERIAL_VAR_NO_DRAW) == 0 then
				want = bit.band(want, bit.bnot(MATERIAL_VAR_NO_DRAW))
			end
			if want ~= f then m:SetInt("$flags", want) end
			n = n + 1
		end
	end
	return n
end

local function restoreMaterials()
	for name, o in pairs(W.original) do
		local m = Material(name)
		if not m:IsError() then
			if o.normal then m:SetTexture("$normalmap", o.normal) end
			if o.base then m:SetTexture("$basetexture", o.base) end
			m:SetInt("$flags", o.flags or 0)
		end
	end
	W.original = {}
	saveOriginals()
end

-- Hides (or shows again) engine effect materials; their flags are kept with the water's.
local function hideEffects(names, hide)
	for _, name in ipairs(names) do
		local m = Material(name)
		local o = W.original[name]
		if m:IsError() then
			-- not in this game
		elseif hide then
			local f = flagsOf(m)
			if not o then
				W.original[name] = { flags = bit.band(f, bit.bnot(MATERIAL_VAR_NO_DRAW)), effect = true }
				saveOriginals()
			end
			if bit.band(f, MATERIAL_VAR_NO_DRAW) == 0 then m:SetInt("$flags", bit.bor(f, MATERIAL_VAR_NO_DRAW)) end
		elseif o then
			m:SetInt("$flags", o.flags or 0)
			W.original[name] = nil
			saveOriginals()
		end
	end
end

local function applyMaterials(s)
	local S = W.Surface
	local tag = D.types[s.type].tags[s.waves].texture
	-- faces this addon redraws are hidden; the rest (water on brush entities, or
	-- everything with rtx_water_mesh 0) shows the chosen material directly
	local n = fixMaterials(S.worldMaterials, s.mesh and D.hidden.texture or tag, s.mesh)
	n = n + fixMaterials(S.entityMaterials, tag, false)
	hideEffects(EFFECT_WAKES, s.mesh)
	hideEffects(EFFECT_SPRAY, s.splashes and s.splashStrength > 0)
	return n
end

---------------------------------------------------------------- self-check (GitHub issue 46)

-- Remix knows RTX Water's water only by the hashes of its tag textures, so the files the game loads must be the RTX
-- package's. Another copy of RTX Water (an older one in another add-on, a manual install) has other pixels or lacks
-- the NOLOD flag, and its water is not replaced. Each tag file is read as the game reads it and checked against the
-- CRC-32 cl_data.lua records for it; the texture's loaded size shows a Texture Detail that halved a copy.

local CRC_TABLE
local function crc32(s)
	if not CRC_TABLE then
		CRC_TABLE = {}
		for i = 0, 255 do
			local c = i
			for _ = 1, 8 do
				c = bit.band(c, 1) ~= 0 and bit.bxor(bit.rshift(c, 1), 0xEDB88320) or bit.rshift(c, 1)
			end
			CRC_TABLE[i] = c
		end
	end
	local c, byte = -1, string.byte
	for i = 1, #s do
		c = bit.bxor(bit.rshift(c, 8), CRC_TABLE[bit.band(bit.bxor(c, byte(s, i)), 0xFF)])
	end
	c = bit.bnot(c)
	return c < 0 and c + 4294967296 or c
end
W.crc32 = crc32

local function readGameFile(path)
	local f = file.Open(path, "rb", "GAME")
	if not f then return nil end
	local data = f:Read(f:Size())
	f:Close()
	return data
end

local checker
local function loadedSize(texture)
	if not checker then
		checker = CreateMaterial("RTXWater_TagCheck", "UnlitGeneric", { ["$basetexture"] = D.hidden.texture })
	end
	checker:SetTexture("$basetexture", texture)
	local t = checker:GetTexture("$basetexture")
	if not t or t:IsError() then return nil end
	return t:Width(), t:Height()
end

-- Other add-ons that carry a file of RTX Water: the game folder itself, loose folders under garrysmod/addons and
-- Workshop add-ons (an add-on's title is a search path of its own).
function W.OtherCopies(path)
	local found = {}
	if file.Exists(path, "MOD") then found[#found + 1] = "garrysmod/" .. path end
	local _, dirs = file.Find("addons/*", "MOD")
	for _, d in ipairs(dirs or {}) do
		if string.lower(d) ~= "rtx_water" and file.Exists("addons/" .. d .. "/" .. path, "MOD") then
			found[#found + 1] = "garrysmod/addons/" .. d
		end
	end
	for _, a in ipairs(engine.GetAddons and engine.GetAddons() or {}) do
		if a.mounted and isstring(a.title) and a.title ~= "" and file.Exists(path, a.title) then
			found[#found + 1] = string.format("%s (Workshop %s)", a.title, tostring(a.wsid))
		end
	end
	return found
end

local function tags()
	local list = { D.hidden }
	for _, picture in pairs(D.spray) do list[#list + 1] = picture end
	for _, id in ipairs(D.order.types) do
		for _, wid in ipairs(D.order.waves) do list[#list + 1] = D.types[id].tags[wid] end
	end
	return list
end

-- Fills W.health.tags: the tags whose file is not the package's (its CRC-32 and loaded size), and where else RTX
-- Water's files are. report: write what is wrong to the console (once a map, from W.Start).
function W.CheckTags(report)
	local wrong, unread = {}, 0
	for _, tag in ipairs(tags()) do
		local path = "materials/" .. tag.texture .. ".vtf"
		local data = readGameFile(path)
		local crc = data and crc32(data)
		if not data then
			unread = unread + 1
		elseif tag.crc and crc ~= tag.crc then
			local w, h = loadedSize(tag.texture)
			wrong[#wrong + 1] = { texture = tag.texture, path = path, crc = crc, expected = tag.crc, w = w, h = h }
		end
	end
	local others = #wrong > 0 and W.OtherCopies(wrong[1].path) or {}
	W.health.tags = { wrong = wrong, unread = unread, others = others }
	if report and #wrong > 0 then
		local w = wrong[1]
		log("%d of RTX Water's tag textures are not the RTX package's files (%s: CRC-32 %d, the package's %d%s), so "
			.. "RTX Remix may not know the water", #wrong, w.path, w.crc, w.expected,
			w.w and string.format(", loaded at %dx%d", w.w, w.h or 0) or "")
		log(#others > 0 and ("other copies: " .. table.concat(others, ", ") .. "; remove them and restart the game")
			or "no other add-on carries them: check garrysmod/materials/rtx_water and the add-ons you installed by hand")
	end
	return #wrong == 0
end

-- Lines for rtx_water_status: what draws the map's own water faces and what the self-check found.
function W.HealthLines()
	local lines = {}
	local h = W.health
	local mats, hidden = 0, 0
	for name in pairs(W.Surface.worldMaterials or {}) do
		local m = Material(name)
		if not m:IsError() then
			mats = mats + 1
			if bit.band(flagsOf(m), MATERIAL_VAR_NO_DRAW) ~= 0 and texName(m, "$basetexture") == D.hidden.texture then
				hidden = hidden + 1
			end
		end
	end
	lines[#lines + 1] = string.format("the map's own water faces: %d of %d materials not drawn (no-draw flag and the "
		.. "hidden tag)", hidden, mats)
	lines[#lines + 1] = h.categories == true and string.format("texture categories set (%d tries)", h.categoryTries or 0)
		or string.format("texture categories NOT set: %s (%d tries)", tostring(h.categories), h.categoryTries or 0)
	local t = h.tags
	if t then
		if #t.wrong == 0 then
			lines[#lines + 1] = string.format("tag textures: the RTX package's files%s",
				t.unread > 0 and string.format(" (%d not readable)", t.unread) or "")
		else
			local names = {}
			for _, w in ipairs(t.wrong) do
				names[#names + 1] = string.format("%s %s", w.texture, w.w and (w.w .. "x" .. (w.h or 0)) or "?")
			end
			lines[#lines + 1] = "tag textures NOT the RTX package's files: " .. table.concat(names, ", ")
			lines[#lines + 1] = #t.others > 0 and ("other copies: " .. table.concat(t.others, ", "))
				or "no other add-on carries them (garrysmod/materials/rtx_water, a manual install?)"
		end
	end
	local function cv(name)
		local c = GetConVar(name)
		return c and c:GetString() or "?"
	end
	lines[#lines + 1] = string.format("mat_picmip %s, r_waterforceexpensive %s, mat_dxlevel %s", cv("mat_picmip"),
		cv("r_waterforceexpensive"), cv("mat_dxlevel"))
	return lines
end

-- What the settings panel warns about (keys the menu translates), empty when nothing is wrong.
function W.Problems()
	local p = {}
	local h = W.health
	if h.tags and #h.tags.wrong > 0 then p[#p + 1] = "tags" end
	if h.categories ~= nil and h.categories ~= true then p[#p + 1] = "categories" end
	return p
end

---------------------------------------------------------------- lifecycle

function W.Available()
	return RemixConfig ~= nil and RemixMaterial ~= nil and RemixConfig.SetConfigVariable ~= nil
end

-- What the renderer switch says: does Source draw the picture, and is it asked to?
local function switch()
	local s = NativeLoaderRenderer
	if not s or not s.status then return false, false end
	local drawn, asked = s.status()
	return drawn == true, asked == true
end

-- Is this map's picture Source's? A map that was chosen to start in Source is drawn by it from its first frame on, a while
-- before the switch announces it (NativeLoaderRendererChanged).
local function inSource()
	local drawn, asked = switch()
	return NativeLoaderRasterActive == true or drawn or asked
end

-- Tells other add-ons what water RTX Water draws now, and which before: nil while it draws none, for it is off or Source
-- draws the map's own.
local function tellState()
	local was = W.told
	W.told = not W.source and W.state or nil
	if W.told or was then hook.Run("RTXWater_StateChanged", W.told, was) end
end

function W.Refresh(force)
	if not W.running then return end
	local s = W.Resolve()
	local old = W.state
	W.state = s
	local n = 0
	if not W.source then
		setCategories()
		applyOptions(s)
		-- (what was found while Source drew the picture)
		if W.Kinds and W.Kinds.told == nil then W.Kinds.Tell() end
		n = applyMaterials(s)
	end
	local S = W.Surface
	if s.native then
		if S.built then S.Destroy() end
		W.Native.Apply(s, force or not old or not old.native)
	else
		if old and old.native then W.Native.Stop() end
		S.SetTag(D.types[s.type].tags[s.waves].texture)
		local repeatUnits = (D.waves[s.waves].repeatUnits or 256) * s.scale
		if force or not old or old.mesh ~= s.mesh or old.native or math.abs((S.repeatUnits or 0) - repeatUnits) > 0.01 then
			if s.mesh then S.Build(repeatUnits) else S.Destroy() end
		end
	end
	W.Ripples.Configure(s)
	W.Splash.Configure(s)
	if force or not old or old.type ~= s.type or old.waves ~= s.waves then
		log("%s, %s waves on %d water materials", D.types[s.type].label, string.lower(D.waves[s.waves].label), n)
	end
	tellState()
end

local function scheduleRefresh()
	timer.Create("RTXWater_Refresh", 0.15, 1, function()
		if not W.cv.enable:GetBool() then
			W.Stop()
		elseif W.running then
			W.Refresh()
		else
			W.Start()
		end
	end)
end

W.ScheduleRefresh = scheduleRefresh

---------------------------------------------------------------- while Source draws

-- Source draws the cameras of its water before the view itself.
-- * With the eye over the water: the mirror, whose eye stands as far below the surface as the player's over it, and the refraction,
--   each into a target of its own. Each is drawn what it can show: the mirror nothing that is in the water, the refraction nothing
--   that is over it. (What one sees through a pane of func_reflective_glass goes into the refraction's target too, and lacks that.)
-- * With the eye under water: only what is over it, with the player's eye and straight to the screen, from where the game copies it.
--   (With the eye right at the surface one more like that comes after the view.)
-- So what is done once a frame from the player's eye (the bodies, the core, the medium the view is in, how far away a sound is)
-- is done in the first view that goes to the screen. The mirror's eye lies in the lake.
-- (What flies in the core is only in the traced picture, so there are no drops to let go before the player's eyes, cl_lens.lua.)
local IN_WATER = { ["_rt_waterreflection"] = false, ["_rt_waterrefraction"] = true }
local viewed, done = 0, 0 -- the last frame with a view to the screen, and the last one whose work is done
local timed, spent = 0, 0 -- the frame whose views are timed, and the seconds they have taken so far
local function drawInSource(t0)
	local target, frame = render.GetRenderTarget(), FrameNumber()
	if timed ~= frame then W.perf.draw, timed, spent = W.perf.draw * 0.98 + spent * 0.02, frame, 0 end
	local inWater -- true: only what is in the water, false: only what is over it, nil: everything
	if target then inWater = IN_WATER[string.lower(target:GetName())] else viewed = frame end
	-- (another add-on may draw the whole picture into a target: then its first view counts, as in RTX)
	local own = done ~= frame and (not target or inWater == nil and frame - viewed > 1)
	if own then
		done = frame
		W.Ripples.Update()
	end
	if NativeLoaderDX9Active then
		if inWater == nil then W.Ripples.DrawSource() end -- (they lie on the surface)
		if not W.Ripples.resting then W.Splash.Draw(inWater) end
		if W.Prints.count > 0 and not inWater then W.Prints.Draw() end -- (they dry while the water rests)
	end
	if own then W.Native.Frame() end
	spent = spent + SysTime() - t0
end

-- The switch gives its word a moment before it asks for tracing. Till then the picture is Source's, and the lake in it the map's.
-- So RTX is waited for picture by picture then, and nobody waits for it otherwise.
local awaited = false
local function settle()
	hook.Remove("PreRender", "RTXWater_Return")
	awaited, W.returning = false, nil
end

-- RTX draws from now on: rebind the current options before the first traced view. No surface rebuild.
local function traced()
	settle()
	W.source = false
	W.Refresh()
end

local function look()
	local _, asked = switch()
	if not asked then traced() end
end

-- The first picture that can be traced is the next one after the switch has asked, and PreRender comes before anything of it. (Should
-- another add-on answer for that hook first, the draw hook looks, too.)
local function await()
	awaited = true
	hook.Add("PreRender", "RTXWater_Return", look)
end

-- Release only the traced replacements. Plane identities, contact histories, the native
-- wave field, wet marks and particles must survive both directions of a live switch.
hook.Add("NativeLoaderRendererChanged", "RTXWater_Renderer", function(rtx)
	settle()
	if not W.running then
		W.source = not rtx
		if rtx and W.cv.enable:GetBool() then scheduleRefresh() end
		return
	end
	if not W.cv.enable:GetBool() then W.Stop() return end
	local _, asked = switch()
	if not rtx then
		W.source = true
		restoreMaterials()
		clearCategories()
		restoreOptions()
		W.White.Configure(W.state)
		-- (a tick later: whoever follows the switch himself has put his layers away by then, and keeps them for the way back)
		timer.Simple(0, function() if W.running and W.source then tellState() end end)
	elseif asked then
		-- what Source's picture does not show is made ready meanwhile (the core's meshes too, cl_ripples.lua)
		W.returning = true
		setCategories()
		applyOptions(W.state)
		await()
	else
		traced()
	end
end)
for _, c in pairs(W.cv) do
	cvars.AddChangeCallback(c:GetName(), scheduleRefresh, "RTXWater")
end

function W.Start()
	if W.running then W.Stop() end
	-- materials an earlier map left changed are put back even when RTX Water stays off here: a water material this map
	-- shares would otherwise keep the hidden tag and stay undrawn
	if not W.recovered then
		recoverOriginals()
		W.recovered = true
	end
	if not W.cv.enable:GetBool() then return end
	W.source = inSource()
	if not W.Available() then
		log("RTX Remix API not available; RTX Water stays off.")
		return
	end
	W.health = {}
	local map = game.GetMap()
	W.profile = hook.Run("RTXWater_MapProfile", map) or W.BuiltinProfiles[map]
	local found = W.Surface.Discover()
	if found.faces == 0 and table.Count(W.Surface.entityMaterials) == 0 then
		log("no water on %s", map)
		return
	end
	local all = table.Copy(W.Surface.worldMaterials)
	table.Merge(all, W.Surface.entityMaterials)
	W.detectedType = W.DetectType(all)
	W.running = true
	W.Refresh(true)
	-- (asked for, and the switch has not said a word yet: it may still be taken back)
	if W.source and NativeLoaderRasterActive ~= true then await() end
	if W.Kinds then W.Kinds.Start() end
	W.Ripples.Start()
	W.Sounds.Start()
	W.Under.Start()
	hook.Add("PreDrawTranslucentRenderables", "RTXWater_Draw", function(depth, sky)
		if depth or sky then return end
		local t0 = SysTime()
		if W.source then
			if awaited then look() end
			if W.source then drawInSource(t0) return end
		end
		-- ripples first: they decide which tiles the static meshes leave out
		W.Ripples.Update()
		-- the native core keeps its meshes in persistent Remix instances: nothing to draw
		if W.state and not W.state.native then
			W.Surface.Draw()
			W.Ripples.Draw()
		end
		if not W.Ripples.resting then W.Splash.Draw() end
		if W.Prints.count > 0 then W.Prints.Draw() end -- (they dry while the water rests)
		if W.Lens.Busy() then W.Lens.Draw() end
		W.Native.Frame()
		W.perf.draw = W.perf.draw * 0.98 + (SysTime() - t0) * 0.02
	end)
	-- gmRTX's material fixers can rebind textures; keep ours, and try again categories Remix refused
	timer.Create("RTXWater_Maintain", 5, 0, function()
		if W.running and not W.source and W.state then
			setCategories()
			applyMaterials(W.state)
		end
	end)
	-- the self-check, once the tags have loaded; it reads 19 small files and says on the console what is wrong
	timer.Create("RTXWater_Health", 3, 1, function()
		if W.running then W.CheckTags(true) end
	end)
	-- What draws the water, as it turned out: a surface the native core refused goes to Lua's meshes
	-- at the next refresh, one too large for them to the map's own faces.
	local how
	if W.state.native and W.Native.ok then
		how = string.format("native core, %d tiles", W.Native.tiles or found.tiles)
	else
		local why = W.Native.error and " (native core: " .. W.Native.error .. ")" or ""
		if W.Surface.LuaFits() and W.state.mesh ~= false then
			how = "Lua meshes" .. why
		else
			how = string.format("the map's own faces, about %d tiles being too many for Lua meshes%s", found.tiles, why)
		end
	end
	log("%d water faces on %d planes, type %s%s; %s", found.faces, found.planes, W.state.type,
		W.profile and " from the map profile" or (W.detectedType and " matched to the map's water" or ""), how)
	hook.Run("RTXWater_Started", W.state)
end

-- unloading: the map is going away. Its materials go with it, and changing them now
-- leaves queued render work that GMod runs after they are freed (a crash on map
-- change), so they are left alone; shared ones are put back by the next start.
function W.Stop(unloading)
	if not W.running then return end
	W.running = false
	hook.Remove("PreDrawTranslucentRenderables", "RTXWater_Draw")
	settle()
	timer.Remove("RTXWater_Maintain")
	timer.Remove("RTXWater_Health")
	if W.Kinds then W.Kinds.Stop() end
	W.Ripples.Stop()
	W.Sounds.Stop()
	W.White.Clear()
	W.Clouds.Free()
	W.Prints.Clear()
	W.Lens.Clear()
	W.Surface.Destroy()
	if W.state and W.state.native then W.Native.Stop() end
	if unloading then W.original = {} else restoreMaterials() end
	clearCategories()
	restoreOptions()
	W.state = nil
	tellState()
	log("stopped")
end

-- An effect was turned off or down (id, nil for all of them): what is there of it goes too, and the native core hears of its own.
hook.Add("RTXWater_OptionsChanged", "RTXWater_Parts", function(id)
	if not W.running or not W.state then return end
	local function off(name) return (id == nil or id == name) and W.Share(name) <= 0 end
	if off("mist") then W.Mist.Clear() end
	if off("prints") or off("wet") then W.Prints.Clear() end
	if off("bubbles") then W.Under.Quiet() elseif (id == nil or id == "bubbles") and #W.Under.list == 0 then
		for ent, st in pairs(W.Ripples.tracked) do
			if st.head and st.lastPlane and IsValid(ent) then W.Under.Head(ent, st, st.lastPlane, true, 0, st.x or 0, st.y or 0, CurTime()) end
		end
	end
	if off("lens") then W.Lens.Clear() end
	if off("drips") then W.Splash.Quiet() end
	if id == nil or id == "foam" then W.Splash.Configure(W.state) end
end)

-- Public helpers for other addons
-- What RTX Water is set to, nil while it is off. (It is that also while Source draws the map's own water.)
function W.GetState() return W.state end
-- Is no wave pattern of RTX Water's to be seen? None is while Source draws, which goes by the switch's own flag: it is set before
-- anybody hears of the change. (Hook RTXWater_StateChanged says when the answer is another one.)
function W.IsCalm()
	return NativeLoaderRasterActive == true or not W.state or W.state.waves == "calm" or W.state.strength <= 0.01
end

hook.Add("ShutDown", "RTXWater_Shutdown", function() W.Stop(true) end)

concommand.Add("rtx_water_reload", function() W.Start() end, nil, "Rebuild RTX Water for this map")
concommand.Add("rtx_water_reset", function()
	for _, c in pairs(W.cv) do RunConsoleCommand(c:GetName(), c:GetDefault()) end
end, nil, "Reset all RTX Water settings")
concommand.Add("rtx_water_status", function()
	local s = W.state
	if not s then log("not running") return end
	log("type %s, waves %s, strength %.2f, speed %.2f, direction %.0f, scale %.2f, interaction %s, %s %d",
		s.type, s.waves, s.strength, s.speed, s.direction, s.scale, tostring(s.interaction),
		s.native and "bodies in the water" or "ripples", W.Ripples.Count())
	local st = W.Ripples.stats or {}
	log("%s; game thread %.3f ms a frame drawing, %.3f ms a scan; %d tiles, %d vertices, %.2f ms per update%s",
		s.native and "native core" or "Lua meshes", W.perf.draw * 1000, W.perf.scan * 1000, st.tiles or 0, st.verts or 0,
		st.ms or 0, s.native and " (worker thread)" or "")
	log("%d of %d bodies near water are at it%s; %d clouds of white water thrown so far, %d sounds waiting or looping", #W.Ripples.hot,
		table.Count(W.Ripples.tracked), W.Ripples.resting and " (at rest)" or "", W.White.total, #W.Sounds.queue + #W.Sounds.loops)
	log("wave reach %.2f; splashes %s, %d drops in the air%s", s.reach, s.splashes and "on" or "off", W.Splash.Flying(),
		(s.native and RTXWaterNative.Stats().cameraInWater) and "; the camera is in the water" or "")
	-- the self-check, again now (GitHub issue 46)
	W.CheckTags(false)
	for _, line in ipairs(W.HealthLines()) do log("%s", line) end
	for _, line in ipairs(W.Kinds and W.Kinds.Lines() or {}) do log("%s", line) end
end)
