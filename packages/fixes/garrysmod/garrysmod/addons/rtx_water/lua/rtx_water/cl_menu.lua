-- Localized by the native-loader companion when bundled; standalone use keeps the English.
local bundle_i18n = CLIENT and file.Exists("nativeloader/i18n.lua", "LUA")
    and include("nativeloader/i18n.lua") or nil
local NL = bundle_i18n and bundle_i18n.A or function(text) return text end
local NP = bundle_i18n and bundle_i18n.P or function(text) return text end
local function NN(text) return text end
-- RTX Water settings panel: Spawn menu > Utilities > RTX > RTX Water.

local W = RTXWater
local D = RTXWater_Data

local function combo(panel, label, convar, choices)
	local box = panel:ComboBox(label)
	local current = GetConVar(convar):GetString()
	for _, c in ipairs(choices) do
		box:AddChoice(NL(c[1]), c[2], c[2] == current)
	end
	box.OnSelect = function(_, _, _, data) RunConsoleCommand(convar, data) end
	return box
end

-- How the water foams, in one choice: each sets these settings, and a player's own mix shows as such.
W.FOAMS = {
	{ name = NN("None"), rtx_water_foam = "0", rtx_water_wind = "0" },
	{ name = NN("Subtle"), rtx_water_foam = "60", rtx_water_foam_time = "75", rtx_water_foam_shore = "60", rtx_water_foam_crests = "60", rtx_water_foam_wakes = "50", rtx_water_foam_thickness = "60", rtx_water_wind = "0" },
	{ name = NN("Natural"), rtx_water_foam = "100", rtx_water_foam_time = "100", rtx_water_foam_shore = "100", rtx_water_foam_crests = "100", rtx_water_foam_wakes = "100", rtx_water_foam_thickness = "100", rtx_water_wind = "0" },
	{ name = NN("Stormy sea"), rtx_water_foam = "130", rtx_water_foam_time = "140", rtx_water_foam_shore = "160", rtx_water_foam_crests = "150", rtx_water_foam_wakes = "140", rtx_water_foam_thickness = "125", rtx_water_wind = "100" },
}

-- How lively the water is, in one choice: each sets these settings, and a player's own mix shows as such.
W.LIVELY = {
	{ name = NN("Gentle"), rtx_water_interaction_strength = "0.6", rtx_water_splash_strength = "0.5", rtx_water_splash_drops = "120", rtx_water_interaction_reach = "0.8" },
	{ name = NN("Natural"), rtx_water_interaction_strength = "1", rtx_water_splash_strength = "1", rtx_water_splash_drops = "200", rtx_water_interaction_reach = "1" },
	{ name = NN("Wild"), rtx_water_interaction_strength = "1.6", rtx_water_splash_strength = "2", rtx_water_splash_drops = "400", rtx_water_interaction_reach = "1.4" },
}
function W.Lively() return W.Chosen(W.LIVELY) end

-- A row that can do something, or is grey. (The game's check box with a label disables neither its box nor its words, and none
-- of its controls looks different.)
local function enable(row, able)
	row:SetEnabled(able)
	for _, part in ipairs(row:GetChildren()) do part:SetEnabled(able) end
	row:SetAlpha(able and 255 or 110)
	-- (words too long for the row stand above it)
	if IsValid(row.NativeLoaderLabel) then row.NativeLoaderLabel:SetAlpha(able and 255 or 110) end
end

-- A group of rows with a title, open or folded.
local function group(panel, title, open)
	local form = vgui.Create("DForm", panel)
	form:SetName(title)
	-- (long labels are wrapped here as on the page itself)
	if bundle_i18n and bundle_i18n.PreparePanel then bundle_i18n.PreparePanel(form) end
	form:SetExpanded(open)
	panel:AddItem(form)
	return form
end

local function build(panel)
	panel:ClearControls()
	panel:Help(NL("Path-traced water for RTX Remix on any map: water type, waves, and the waves players, objects and bullets make in it."))
	panel:CheckBox(NL("Enable RTX Water"), "rtx_water_enable")
	panel:CheckBox(NL("Water effects"), "rtx_water_effects")
	panel:ControlHelp(NL("Splashes, foam, mist, drips, bubbles, wet things and the sunlight in the water. Off: only the water and its waves. What you set below is kept. Away from water none of it costs anything."))

	local types = { { NL("Auto (map default)"), "auto" } }
	for _, id in ipairs(D.order.types) do types[#types + 1] = { D.types[id].label, id } end
	combo(panel, NL("Water type"), "rtx_water_type", types)

	local waves = { { NL("Auto (map default)"), "auto" } }
	for _, id in ipairs(D.order.waves) do waves[#waves + 1] = { D.waves[id].label, id } end
	combo(panel, NL("Waves"), "rtx_water_waves", waves)
	panel:NumSlider(NL("Wave strength"), "rtx_water_wave_strength", 0, 3, 2)
	panel:NumSlider(NL("Wave speed"), "rtx_water_wave_speed", 0, 5, 2)
	panel:NumSlider(NL("Wave direction"), "rtx_water_wave_direction", 0, 360, 0)
	panel:NumSlider(NL("Wave size"), "rtx_water_wave_scale", 0.25, 4, 2)

	-- rows that do nothing while something else is off are greyed: { row, condition }
	local rows = {}
	local function when(row, fn) rows[#rows + 1] = { row = row, fn = fn } return row end
	when(panel:NumSlider(NL("Light in the water (%)"), "rtx_water_light", 0, 200, 0), function() return W.state == nil or W.knowsLight == true end)
	local function on(name) return function() return GetConVar(name):GetBool() end end
	local touched, effects = on("rtx_water_interaction"), on("rtx_water_effects")
	local splashes = function() return touched() and effects() and GetConVar("rtx_water_splashes"):GetBool() end
	local native = function() return W.Native.ok == true end
	-- the renderer's part: an older one has none of it (not known yet: before the first water)
	local lit = function() return effects() and (W.state == nil or W.knowsLight == true) end
	-- which water of the map is what (cl_kinds.lua), and the player's word for the one they look at
	-- (in a table, not in locals of their own: LuaJIT may store into a local that is gone, see test_lua_open_locals)
	local K, look = W.Kinds, {}
	when(panel:CheckBox(NL("Pools stay calm"), "rtx_water_pools_calm"), function() return K.told ~= false end)
	panel:ControlHelp(NL("Pools, fountains and tanks stay flat and keep no foam, whatever waves you choose. No wind blows under a roof."))
	local found = panel:Help("")
	local kind = when(panel:ComboBox(NL("The water you look at")), function() return look.body ~= nil and K.told ~= false end)
	kind:AddChoice(NL("Automatic"), "")
	for _, id in ipairs(K.ORDER) do kind:AddChoice(NL(K.LABELS[id]), id) end
	kind.OnSelect = function(_, _, _, id) if look.body then K.Choose(look.body, id) end end
	local MANY = { pool = NL("Pools"), lake = NL("Lakes"), river = NL("Rivers"), sea = NL("Seas") }
	local function showKinds()
		if not IsValid(found) then return end
		local n, parts = K.Count(), {}
		for _, id in ipairs(K.ORDER) do if n[id] then parts[#parts + 1] = MANY[id] .. ": " .. n[id] end end
		found:SetText(#parts > 0 and NL("On this map:") .. " " .. table.concat(parts, ", ") or "")
		if kind:IsMenuOpen() then return end
		local body = K.seen
		look.body = body
		K.Ask()
		local text = not body and NL("Look at some water") or (body.chosen and NL(K.LABELS[body.chosen]) or NL("Automatic") .. ": " .. NL(K.LABELS[K.Of(body)]))
		if text ~= look.shown then
			look.shown = text
			kind:SetValue(text)
		end
	end
	-- An effect of cl_options.lua: a check box, and under it how strong. The box is off at 0, and brings back what was there.
	-- (strength: when the slider can do something, if not always when the box can.)
	local boxes = {}
	local function effect(form, id, label, able, strength)
		local e = W.EFFECT[id]
		if not e.most then return when(form:CheckBox(label, e.name), able) end
		local box = when(form:CheckBox(label), able)
		boxes[#boxes + 1] = { box = box, convar = e.convar }
		box.OnChange = function(self, checked)
			local b = e.convar:GetFloat() > 0
			if checked ~= b then RunConsoleCommand(e.name, checked and tostring(self.RTXWaterLast or 100) or "0") end
		end
		when(form:NumSlider(NL("Strength (%)"), e.name, 0, e.most, 0), strength or able)
	end
	-- clear drops, strings and drips are the native core's; white water is there without it
	local clear = function() return splashes() and W.Splash.core == true end

	local bodies = group(panel, NL("Bodies in the water"), true)
	bodies:CheckBox(NL("Waves from players, NPCs and objects"), "rtx_water_interaction")
	local lively = when(bodies:ComboBox(NL("How lively the water is")), touched)
	for i, choice in ipairs(W.LIVELY) do lively:AddChoice(NL(choice.name), i) end
	lively.OnSelect = function(_, _, _, i)
		for name, value in pairs(W.LIVELY[i]) do
			if name ~= "name" then RunConsoleCommand(name, value) end
		end
	end
	local shown
	local function showLively()
		local i = W.Lively() or 0
		if i == shown or lively:IsMenuOpen() then return end
		shown = i
		lively:SetValue(i > 0 and NL(W.LIVELY[i].name) or NL("As set below"))
	end
	local foamShown
	local function showFoam(box)
		local i = W.Chosen(W.FOAMS) or 0
		if i == foamShown or box:IsMenuOpen() then return end
		foamShown = i
		box:SetValue(i > 0 and NL(W.FOAMS[i].name) or NL("As set below"))
	end
	when(bodies:CheckBox(NL("Splashes: drops, sheets and jets thrown up by bodies and bullets"), "rtx_water_splashes"), function() return touched() and effects() end)
	when(bodies:NumSlider(NL("Splash strength"), "rtx_water_splash_strength", 0, 3, 2), splashes)
	when(bodies:NumSlider(NL("Splash randomness (0 = the same every time)"), "rtx_water_splash_randomness", 0, 1, 2), splashes)
	when(bodies:NumSlider(NL("Maximum airborne droplets"), "rtx_water_splash_drops", 0, 1000, 0), clear)
	local why = bodies:Help("")
	when(bodies:NumSlider(NL("Loudness of splashes, strokes and drips (0 = the game's own splashes)"), "rtx_water_sounds", 0, 1, 2), function() return touched() and effects() end)
	when(bodies:NumSlider(NL("How hard bodies push the water"), "rtx_water_interaction_strength", 0, 3, 2), touched)
	when(bodies:NumSlider(NL("Wave reach (how far waves travel before they die out)"), "rtx_water_interaction_reach", 0.25, 4, 2), touched)
	when(bodies:CheckBox(NL("Bullet impacts make waves"), "rtx_water_bullets"), touched)
	when(bodies:CheckBox(NL("Drops fall past your eyes when you come up"), "rtx_water_lens"), clear)
	when(bodies:CheckBox(NL("Floating things ride the waves (in your own game)"), "rtx_water_ride"), touched)

	bodies:CheckBox(NL("Stand and walk on the water yourself (in your own game)"), "rtx_water_walk")
	bodies:ControlHelp(NL("Characters: hold C, right-click one and choose Stand on the water. Every step makes its ring."))

	local wet = group(panel, NL("Wet things"), true)
	-- (characters get wet by themselves, also where no body makes waves; soles and bubbles come from the bodies that do)
	effect(wet, "wet", NL("Things and characters get wet"), effects)
	local some = function() return effects() and W.Share("wet") > 0 end
	when(wet:NumSlider(NL("Shine (%)"), "rtx_water_wet_shine", 25, 200, 0), function() return some() and W.Knows("wetShine", "rtx.gmod.wetLight") ~= false end)
	when(wet:NumSlider(NL("Drops (%)"), "rtx_water_wet_drops", 0, 200, 0), function() return some() and W.Knows("wetDrops", "rtx.gmod.wetDrops") ~= false end)
	when(wet:NumSlider(NL("Darker when wet (%)"), "rtx_water_wet_dark", 0, 100, 0), function() return some() and W.Knows("wetDark", "rtx.gmod.wetDarkness") ~= false end)
	when(wet:NumSlider(NL("Dry again after (s)"), "rtx_water_wet_seconds", 5, 600, 0), some)
	effect(wet, "prints", NL("Wet footprints and puddles"), function() return touched() and some() end)
	effect(wet, "shore", NL("Wet edge where the water meets the ground"), lit)

	local white = group(panel, NL("Foam, mist and bubbles"), true)
	local foams = when(white:ComboBox(NL("How the water foams")), lit)
	for i, choice in ipairs(W.FOAMS) do foams:AddChoice(NL(choice.name), i) end
	foams.OnSelect = function(_, _, _, i)
		for name, value in pairs(W.FOAMS[i]) do
			if name ~= "name" then RunConsoleCommand(name, value) end
		end
	end
	white:ControlHelp(NL("Water at rest has no foam. It comes where waves break and reach a shore, behind what moves in the water, and in splashes. Stormy sea raises waves of the wind as well."))
	effect(white, "foam", NL("Foam on the water"), lit, function() return lit() and W.Knows("foam", "rtx.gmod.water.foamStrength") ~= false end)
	effect(white, "mist", NL("Mist over splashes"), splashes)
	effect(white, "drips", NL("Water runs off in strings and drops"), splashes)
	effect(white, "bubbles", NL("Bubbles under water"), function() return touched() and effects() and W.White ~= nil and W.White.air == true end)
	effect(white, "rings", NL("Small rings from drops and rain"), lit)

	local detail = group(panel, NL("Foam in detail"), false)
	local foaming = function() return lit() and W.Share("foam") > 0 and W.Knows("foamShore", "rtx.gmod.water.foamShore") ~= false end
	when(detail:NumSlider(NL("How long foam lasts (%)"), "rtx_water_foam_time", 25, 400, 0), foaming)
	when(detail:NumSlider(NL("Foam at shores and around things (%)"), "rtx_water_foam_shore", 0, 200, 0), foaming)
	when(detail:NumSlider(NL("Foam on breaking waves (%)"), "rtx_water_foam_crests", 0, 200, 0), foaming)
	when(detail:NumSlider(NL("Foam behind swimmers, boats and things (%)"), "rtx_water_foam_wakes", 0, 200, 0), foaming)
	when(detail:NumSlider(NL("Size of the holes in foam (%)"), "rtx_water_foam_size", 25, 400, 0), foaming)
	when(detail:NumSlider(NL("Density, from thin lace to thick white (%)"), "rtx_water_foam_thickness", 0, 200, 0), foaming)
	when(detail:NumSlider(NL("Rough water with whitecaps (%, 0 = calm)"), "rtx_water_wind", 0, 100, 0), function() return W.state == nil or W.knowsLight == true end)
	when(combo(detail, NL("Foam quality"), "rtx_water_foam_quality", {
		{ NL("Low"), "1" }, { NL("Medium"), "2" }, { NL("High"), "3" },
	}), foaming)

	local sun = group(panel, NL("Sunlight in the water"), true)
	effect(sun, "caustics", NL("Net of light on the ground under water"), lit)
	effect(sun, "thrown", NL("Light from the waves on walls and bridges"), lit)
	effect(sun, "shafts", NL("Shafts of light while you dive"), lit)

	local look = group(panel, NL("Custom water look"), GetConVar("rtx_water_custom"):GetBool())
	when(look:CheckBox(NL("Use a custom colour and clarity"), "rtx_water_custom"), native)
	local mixer = vgui.Create("DColorMixer", look)
	mixer:SetPalette(false)
	mixer:SetAlphaBar(false)
	mixer:SetTall(140)
	local c = string.Explode(" ", GetConVar("rtx_water_color"):GetString())
	mixer:SetColor(Color((tonumber(c[1]) or 0.6) * 255, (tonumber(c[2]) or 0.9) * 255, (tonumber(c[3]) or 1) * 255))
	mixer.ValueChanged = function(_, col)
		timer.Create("RTXWater_Color", 0.2, 1, function()
			RunConsoleCommand("rtx_water_color", string.format("%.3f %.3f %.3f", col.r / 255, col.g / 255, col.b / 255))
		end)
	end
	look:AddItem(mixer)
	local custom = function() return native() and GetConVar("rtx_water_custom"):GetBool() end
	when(look:NumSlider(NL("Clarity (units for that colour)"), "rtx_water_clarity", 5, 2000, 0), custom)
	when(look:NumSlider(NL("Refraction index"), "rtx_water_ior", 1, 2, 3), custom)

	local quality = group(panel, NL("Simulation quality"), false)
	when(combo(quality, NL("Simulation quality"), "rtx_water_interaction_quality", {
		{ NL("Low"), "1" }, { NL("Medium"), "2" }, { NL("High"), "3" }, { NL("Ultra"), "4" },
	}), touched)
	quality:ControlHelp(NL("Ultra: finer waves drawn out to farther water; with the native core also between the simulation's points, simulated 120 times a second and updated every frame."))
	when(quality:NumSlider(NL("Wave mesh updates per second (0 = every frame)"), "rtx_water_interaction_rate", 0, 120, 0), function()
		return touched() and not (native() and GetConVar("rtx_water_interaction_quality"):GetInt() >= 4)
	end)
	quality:CheckBox(NL("Draw the surface with RTX Water (off: the map's own faces, no waves from interaction)"), "rtx_water_mesh")
	quality:CheckBox(NL("Use the native core when installed (fastest)"), "rtx_water_native")

	local status = panel:Help("")
	-- what the self-check found (cl_core.lua, W.Problems; GitHub issue 46)
	local warn = panel:Help("")
	warn:SetTextColor(Color(230, 80, 60))
	local PROBLEMS = {
		tags = NL("Problem: RTX Water's tag textures are not the RTX package's files, so the water may look wrong. Remove other copies of RTX Water; rtx_water_status in the console says where they are."),
		categories = NL("Problem: RTX Remix has not taken RTX Water's texture categories yet; RTX Water keeps trying."),
	}
	local function refresh()
		if not IsValid(status) then return end
		showLively()
		showFoam(foams)
		showKinds()
		for _, b in ipairs(boxes) do
			local v = b.convar:GetFloat()
			if v > 0 then b.box.RTXWaterLast = v end
			if IsValid(b.box) and b.box:GetChecked() ~= (v > 0) then b.box:SetChecked(v > 0) end
		end
		if IsValid(why) then
			why:SetText(W.state and splashes() and not clear() and NL("Without the RTX package's native water core, splashes are white water only: no clear drops, no strings running off, no drips.") or "")
		end
		for _, r in ipairs(rows) do
			local able = r.fn() == true
			if IsValid(r.row) and r.able ~= able then
				r.able = able
				enable(r.row, able)
			end
		end
		if IsValid(warn) then
			local lines = {}
			for _, key in ipairs(W.state and W.Problems and W.Problems() or {}) do lines[#lines + 1] = PROBLEMS[key] end
			warn:SetText(table.concat(lines, "\n"))
		end
		local s = W.state
		if not s then
			status:SetText(W.Available() and NL("Not active on this map.") or NL("RTX Remix API not available."))
		else
			local st = W.Ripples.stats or {}
			local core = s.native and NL("native core") or (NL("Lua meshes") .. (W.Native.error and NL(" (native core: ") .. W.Native.error .. ")" or ""))
			status:SetText(string.format(NL("%s, %s; %s. %s: %d, %d tiles, %d vertices, %.2f ms per update%s. Splash drops: %d."),
				NL(D.types[s.type].label), NL(D.waves[s.waves].label), core,
				s.native and NL("Bodies in the water") or NL("Ripples"), W.Ripples.Count(),
				st.tiles or 0, st.verts or 0, st.ms or 0, s.native and NL(" (worker thread)") or "", W.Splash.Flying()))
		end
	end
	refresh()
	timer.Create("RTXWater_MenuStatus", 0.5, 0, function()
		if not IsValid(status) then timer.Remove("RTXWater_MenuStatus") return end
		refresh()
	end)

	panel:Button(NL("Reset settings"), "rtx_water_reset")
	panel:Button(NL("Rebuild water for this map"), "rtx_water_reload")
end

hook.Add("PopulateToolMenu", "RTXWater_Menu", function()
	spawnmenu.AddToolMenuOption("Utilities", "RTX", "RTXWater", NL("RTX Water"), "", "", build)
end)
