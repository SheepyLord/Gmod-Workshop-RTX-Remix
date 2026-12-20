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
-- splash3).
local EFFECT_WAKES = { "effects/splashwake1", "effects/splashwake3", "effects/splashwake4" }
local EFFECT_SPRAY = { "effects/splash2" }

function W.log(fmt, ...)
	MsgC(Color(90, 200, 255), "[RTXWater] ", Color(225, 225, 225), string.format(fmt, ...), "\n")
end
local log = W.log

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
	interaction = cvar("rtx_water_interaction", "1", "Waves from players, NPCs and objects", 0, 1),
	interactionStrength = cvar("rtx_water_interaction_strength", "1", "How hard bodies and bullets push the water", 0, 3),
	reach = cvar("rtx_water_interaction_reach", "1", "How far waves from bodies and bullets travel before they die out (multiplier)", 0.25, 4),
	quality = cvar("rtx_water_interaction_quality", "3", "Water simulation quality: 1 low, 2 medium, 3 high, 4 ultra", 1, 4),
	bullets = cvar("rtx_water_bullets", "1", "Bullet impacts make waves", 0, 1),
	splashes = cvar("rtx_water_splashes", "1", "Splashes: drops, sheets and jets thrown up by bodies and bullets", 0, 1),
	splashStrength = cvar("rtx_water_splash_strength", "1", "How high and how much water splashes (multiplier)", 0, 3),
	splashDrops = cvar("rtx_water_splash_drops", "200", "Splash drops in the air at most", 0, 1000),
	splashRandom = cvar("rtx_water_splash_randomness", "0.5", "How much splashes vary (0: the same every time)", 0, 1),
	mesh = cvar("rtx_water_mesh", "1", "Draw the water surface with RTX Water (0: the map's own faces, no waves from interaction)", 0, 1),
}

-- GitHub issue 32 (ADR 0374): the defaults became High simulation quality and 60 wave updates a
-- second. A game keeps archived settings as they were, so one that still holds an old default
-- (Medium, 30) is moved to the new one once; a value the player chose otherwise stays.
-- rtx_water_defaults records the version of the defaults the settings were moved to; it is not
-- a setting (rtx_water_reset leaves it alone).
W.DEFAULTS_VERSION = 2
W.OLD_DEFAULTS = {
	{ name = "rtx_water_interaction_quality", old = "2", new = "3" },
	{ name = "rtx_water_interaction_rate", old = "30", new = "60" },
}
local defaultsVersion = CreateClientConVar("rtx_water_defaults", "0", true, false,
	"Version of RTX Water's defaults the settings were moved to (set by the game)", 0, 1000)
function W.MoveOldDefaults()
	if defaultsVersion:GetInt() >= W.DEFAULTS_VERSION then return false end
	for _, d in ipairs(W.OLD_DEFAULTS) do
		local c = GetConVar(d.name)
		if c and c:GetString() == d.old then
			if c.SetString then c:SetString(d.new) else RunConsoleCommand(d.name, d.new) end
		end
	end
	if defaultsVersion.SetInt then defaultsVersion:SetInt(W.DEFAULTS_VERSION)
	else RunConsoleCommand("rtx_water_defaults", tostring(W.DEFAULTS_VERSION)) end
	return true
end

-- Map profiles. Map addons can answer hook "RTXWater_MapProfile" (map name) with a
-- table: type, waves, wave_strength, wave_speed, wave_scale, interaction.
-- Water is calm unless the player or a map's profile asks for waves (the user's request of 2026-12-19, ADR 0430).
W.DEFAULT_WAVES = "calm"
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
		splashes = interaction and W.cv.splashes:GetBool(),
		splashStrength = math.Clamp(W.cv.splashStrength:GetFloat(), 0, 3),
		splashDrops = math.Clamp(W.cv.splashDrops:GetInt(), 0, 1000),
		splashRandom = math.Clamp(W.cv.splashRandom:GetFloat(), 0, 1),
		mesh = mesh,
		native = native,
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
	pcall(RemixConfig.SetConfigVariable, key, value)
end

local function restoreOptions()
	for key, v in pairs(W.saved) do
		if v then pcall(RemixConfig.SetConfigVariable, key, v) end
	end
	W.saved = {}
end

local function vec2(x, y) return string.format("%.4f, %.4f", x, y) end

local function rotate(m, deg)
	local a = math.rad(deg)
	local c, s = math.cos(a), math.sin(a)
	return m[1] * c - m[2] * s, m[1] * s + m[2] * c
end

local function applyOptions(s)
	local wave = D.waves[s.waves]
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
	hideEffects(EFFECT_SPRAY, s.splashes)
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

function W.Refresh(force)
	if not W.running then return end
	local s = W.Resolve()
	local old = W.state
	W.state = s
	setCategories()
	applyOptions(s)
	local n = applyMaterials(s)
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
	hook.Run("RTXWater_StateChanged", s, old)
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
	W.Ripples.Start()
	hook.Add("PreDrawTranslucentRenderables", "RTXWater_Draw", function(depth, sky)
		if depth or sky then return end
		local t0 = SysTime()
		-- ripples first: they decide which tiles the static meshes leave out
		W.Ripples.Update()
		-- the native core keeps its meshes in persistent Remix instances: nothing to draw
		if W.state and not W.state.native then
			W.Surface.Draw()
			W.Ripples.Draw()
		end
		W.Splash.Draw()
		W.Native.Frame()
		W.perf.draw = W.perf.draw * 0.98 + (SysTime() - t0) * 0.02
	end)
	-- gmRTX's material fixers can rebind textures; keep ours, and try again categories Remix refused
	timer.Create("RTXWater_Maintain", 5, 0, function()
		if W.running and W.state then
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
	timer.Remove("RTXWater_Maintain")
	timer.Remove("RTXWater_Health")
	W.Ripples.Stop()
	W.Surface.Destroy()
	if W.state and W.state.native then W.Native.Stop() end
	if unloading then W.original = {} else restoreMaterials() end
	clearCategories()
	restoreOptions()
	local old = W.state
	W.state = nil
	hook.Run("RTXWater_StateChanged", nil, old)
	log("stopped")
end

-- Public helpers for other addons
function W.GetState() return W.state end
function W.IsCalm() return not W.state or W.state.waves == "calm" or W.state.strength <= 0.01 end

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
	log("wave reach %.2f; splashes %s, %d drops in the air%s", s.reach, s.splashes and "on" or "off", W.Splash.Count(),
		(s.native and RTXWaterNative.Stats().cameraInWater) and "; the camera is in the water" or "")
	-- the self-check, again now (GitHub issue 46)
	W.CheckTags(false)
	for _, line in ipairs(W.HealthLines()) do log("%s", line) end
end)
