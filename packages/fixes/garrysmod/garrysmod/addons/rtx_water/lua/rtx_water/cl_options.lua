-- RTX Water, what a player can turn down or off. Every effect has one number, a console variable of its own, and whoever makes
-- the effect asks for it where it is made: W.Share(id), 1 as made, 0 off. "Water effects" (rtx_water_effects) is the large
-- switch over all of them: while it is off every answer is 0, and the player's own numbers stay as they are.
--
-- Some effects are the renderer's. Their numbers go to its options through the companion's renderer_options.lua: what nobody
-- changed on our page is never written, so what somebody saved in the Remix menu (Alt+X) stays theirs. The large switch changes
-- all of them: from then on this page's numbers count. (What was there cannot be given back: Lua reads no option of Remix's.)
--
-- After every change hook RTXWater_OptionsChanged(id) runs, for an effect that holds something and has to let go of it.
-- rtx_water_reset (cl_core.lua) puts these back with all the others: they are in W.cv.

local W = RTXWater

local min, max = math.min, math.max

-- id; the console variable; most: percent at the end of its slider (100 is as made), nil for a switch or for one of the older
-- settings, which this table only names (there: its file makes it); drawn: what the renderer is to have for a share. At 100
-- percent that is the renderer's own default: test_effect_settings.py compares them.
local function number(option, whole)
	return function(share) return { [option] = string.format("%.3f", share * whole) } end
end
local function switch(option)
	return function(share) return { [option] = share > 0 and "True" or "False" } end
end
W.EFFECTS = {
	{ id = "wet", name = "rtx_water_wet", most = 150, help = "How wet things and characters look after they were in the water, percent (0: nobody gets wet)",
		drawn = number("rtx.gmod.wetStrength", 1) },
	{ id = "prints", name = "rtx_water_footprints", help = "Wet soles, spots and puddles on dry ground" },
	{ id = "shore", name = "rtx_water_shore", most = 200, help = "How far above the water ground and walls are wet, percent (0: dry)",
		drawn = number("rtx.gmod.water.shoreReach", 2) },
	{ id = "foam", name = "rtx_water_foam", most = 200, help = "Foam on the water, percent (0: none)",
		drawn = function(share)
			return { ["rtx.gmod.water.foam"] = share > 0 and "True" or "False", ["rtx.gmod.water.foamStrength"] = string.format("%.3f", share) }
		end },
	{ id = "mist", name = "rtx_water_mist", most = 200, help = "Mist over splashes, percent (0: none)" },
	{ id = "drips", name = "rtx_water_drips", help = "Strings and drops of water that run off bodies" },
	{ id = "bubbles", name = "rtx_water_bubbles", help = "Bubbles under water" },
	{ id = "rings", name = "rtx_water_rings", help = "Small rings where drops and rain fall on the water", drawn = switch("rtx.gmod.water.rings") },
	{ id = "caustics", name = "rtx_water_caustics", most = 200, help = "Net of sunlight on what lies under water, percent (0: even light)",
		drawn = number("rtx.gmod.water.lightStrength", 1) },
	{ id = "thrown", name = "rtx_water_thrown_light", most = 200, help = "Sunlight that the waves throw on walls and bridges, percent (0: none)",
		drawn = number("rtx.gmod.water.thrownLight", 1.5) },
	{ id = "shafts", name = "rtx_water_shafts", most = 200, help = "Shafts of sunlight under water, percent (0: none)", drawn = number("rtx.gmod.water.shafts", 1) },
	{ id = "splashes", name = "rtx_water_splashes", there = true },
	{ id = "lens", name = "rtx_water_lens", there = true },
	{ id = "sounds", name = "rtx_water_sounds", there = true },
}
W.EFFECT = {}
for _, e in ipairs(W.EFFECTS) do W.EFFECT[e.id] = e end

local function cvar(name, default, help, lo, hi)
	return CreateClientConVar(name, default, true, false, help, lo, hi)
end
W.cv.effects = cvar("rtx_water_effects", "1", "Water effects: splashes, foam, mist, drips, bubbles, wet things, the light under water and their sounds (0: only the water and its waves)", 0, 1)
W.cv.wetSeconds = cvar("rtx_water_wet_seconds", "90", "Seconds until what came out of the water is dry", 5, 600)
W.cv.wetShine = cvar("rtx_water_wet_shine", "100", "How strong the light on wet things is: strands in hair, satin on cloth, points in drops, percent", 25, 200)
W.cv.wetDrops = cvar("rtx_water_wet_drops", "100", "How many drops sit and run on wet skin, leather, metal, hair and cloth, percent (0: none)", 0, 200)
W.cv.wetDark = cvar("rtx_water_wet_dark", "0", "How much darker wet cloth, hair and wood get, percent (0: colours stay)", 0, 100)
for _, e in ipairs(W.EFFECTS) do
	if not e.there then
		e.convar = cvar(e.name, e.most and "100" or "1", e.help, 0, e.most or 1)
		W.cv[e.id] = e.convar
	end
end

-- The foam in detail, in percent of what the renderer is made with: where it comes from and how it looks. How much there is of all of it
-- says the effect "foam" above. How long it lasts goes by the kind of water, too (cl_core.lua).
W.FOAM = {
	{ id = "foamShore", name = "rtx_water_foam_shore", option = "rtx.gmod.water.foamShore", least = 0, most = 200, help = "Foam that waves leave at shores, walls and whatever stands in the water, percent (0: none)" },
	{ id = "foamCrests", name = "rtx_water_foam_crests", option = "rtx.gmod.water.foamCrests", least = 0, most = 200, help = "Foam on waves that break, percent (0: none)" },
	{ id = "foamWakes", name = "rtx_water_foam_wakes", option = "rtx.gmod.water.foamWakes", least = 0, most = 200, help = "Foam behind swimmers, boats and things that are drawn through the water, percent (0: none)" },
	{ id = "foamSize", name = "rtx_water_foam_size", option = "rtx.gmod.water.foamScale", least = 25, most = 400, help = "Size of the holes and strings in foam, percent" },
	{ id = "foamThickness", name = "rtx_water_foam_thickness", option = "rtx.gmod.water.foamThickness", least = 0, most = 200, help = "How dense foam looks, percent (0: a thin lace, 200: a thick white)" },
}
for _, f in ipairs(W.FOAM) do W.cv[f.id] = cvar(f.name, "100", f.help, f.least, f.most) end
W.cv.foamTime = cvar("rtx_water_foam_time", "100", "How long foam lasts, percent of what is usual for this kind of water", 25, 400)
W.cv.foamQuality = cvar("rtx_water_foam_quality", "3", "What foam knows of the water around it: 1 splashes only, 2 also waves and wakes, 3 also shores and what stands in the water", 1, 3)
-- Pools, basins and tanks (cl_kinds.lua) lie still whatever waves are chosen.
W.cv.poolsCalm = cvar("rtx_water_pools_calm", "1", "Pools stay flat and keep no foam, whatever waves the map's water has", 0, 1)
-- Waves of the wind, far out as well: the renderer's own, on top of the wave pattern. Off, for water is calm unless somebody asks (ADR 0430).
W.cv.wind = cvar("rtx_water_wind", "0", "Rough water: waves of the wind with whitecaps, percent (0: none)", 0, 100)

-- Which of several choices the settings hold, nil for a mix.
function W.Chosen(choices)
	for i, choice in ipairs(choices) do
		local same = true
		for name, value in pairs(choice) do
			local c = name ~= "name" and GetConVar(name)
			if c and math.abs(c:GetFloat() - tonumber(value)) > 0.005 then same = false end
		end
		if same then return i end
	end
end

-- How much of an effect the player wants: 0 none, 1 as made, up to 2 where more is possible.
function W.Share(id)
	local e = W.EFFECT[id]
	if not e then return 1 end
	if not W.cv.effects:GetBool() then return 0 end
	local c = e.convar
	if not c then
		-- (an older setting, whose file loads after this one)
		c = GetConVar(e.name)
		if not c then return 1 end
		e.convar = c
	end
	local v = c:GetFloat()
	return e.most and min(max(v, 0), e.most) / 100 or min(max(v, 0), 1)
end

-- Seconds until something that came out of the water is dry; everything about drying goes by this.
W.WET_SECONDS = 90
function W.WetSeconds()
	return min(max(W.cv.wetSeconds:GetFloat(), 5), 600)
end
-- What those who tell the renderer how wet something is multiply it by (0 to 1), before their power of 1.5. The strength of the
-- look is the renderer's own (rtx.gmod.wetStrength): then an amount says only how wet a thing is. One that does not have it
-- shows less when it is told less: it has a thing dark in full from an amount of 0.62 on, hence the power.
function W.WetAmount()
	local share = W.Share("wet")
	if share > 0 and W.Knows("wet", "rtx.gmod.wetStrength") then return 1 end
	return min(share, 1)
end

local function changed(id)
	hook.Run("RTXWater_OptionsChanged", id)
end
for _, e in ipairs(W.EFFECTS) do
	cvars.AddChangeCallback(e.name, function() changed(e.id) end, "RTXWater_Options")
end
for _, name in ipairs({ "rtx_water_wet_seconds", "rtx_water_wet_shine", "rtx_water_wet_drops", "rtx_water_wet_dark" }) do
	cvars.AddChangeCallback(name, function() changed("wet") end, "RTXWater_Options")
end
-- (how long foam lasts is a part of what the water is configured with)
cvars.AddChangeCallback("rtx_water_foam_time", function() if W.ScheduleRefresh then W.ScheduleRefresh() end end, "RTXWater_Options")
cvars.AddChangeCallback("rtx_water_pools_calm", function() if W.Kinds then W.Kinds.Tell() end end, "RTXWater_Options")
cvars.AddChangeCallback("rtx_water_effects", function()
	for _, e in ipairs(W.EFFECTS) do changed(e.id) end
	-- (splashes are a part of what the water is configured with)
	if W.ScheduleRefresh then W.ScheduleRefresh() end
end, "RTXWater_Options")

local R = file.Exists("nativeloader/renderer_options.lua", "LUA") and include("nativeloader/renderer_options.lua") or nil
if R then
	for _, e in ipairs(W.EFFECTS) do
		if e.drawn then R.Add("water." .. e.id, { e.convar, W.cv.effects }, function() return e.drawn(W.Share(e.id)) end) end
	end
	local function of(option, c) return function() return { [option] = string.format("%.3f", c:GetFloat() / 100) } end end
	R.Add("water.wetShine", { W.cv.wetShine }, of("rtx.gmod.wetLight", W.cv.wetShine))
	R.Add("water.wetDrops", { W.cv.wetDrops }, of("rtx.gmod.wetDrops", W.cv.wetDrops))
	R.Add("water.wetDark", { W.cv.wetDark }, of("rtx.gmod.wetDarkness", W.cv.wetDark))
	for _, f in ipairs(W.FOAM) do R.Add("water." .. f.id, { W.cv[f.id] }, of(f.option, W.cv[f.id])) end
	R.Add("water.foamQuality", { W.cv.foamQuality }, function() return { ["rtx.gmod.water.foamQuality"] = tostring(min(max(W.cv.foamQuality:GetInt(), 1), 3) - 1) } end)
	R.Add("water.wind", { W.cv.wind }, function()
		local share = min(max(W.cv.wind:GetFloat(), 0), 100) / 100
		return { ["rtx.gmod.water.wind"] = share > 0 and "True" or "False", ["rtx.gmod.water.windSlope"] = string.format("%.3f", 0.04 + 0.11 * share),
			["rtx.gmod.water.windLength"] = string.format("%.1f", 42 + 118 * share) }
	end)
end
-- Whether the renderer has an option of an effect: nil before anybody asked it.
function W.Knows(id, option)
	return R and R.Known("water." .. id, option)
end
