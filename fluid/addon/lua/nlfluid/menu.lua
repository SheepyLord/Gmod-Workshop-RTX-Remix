-- MIT. The page "Fire, smoke and blood" of the spawn menu's RTX Remix tab, in the group of the water's and the glass's pages; its words are in fluid/i18n.
local F = RTXFluid
local L = F.I18n.L
local function N(text) return text end
local cv = F.cv

-- A row that does something now, or is grey. (The game's check box with a label hands SetEnabled on to nobody.)
local function enable(row, able)
    row:SetEnabled(able)
    for _, part in ipairs(row:GetChildren()) do part:SetEnabled(able) end
    row:SetAlpha(able and 255 or 110)
    if IsValid(row.NativeLoaderLabel) then row.NativeLoaderLabel:SetAlpha(able and 255 or 110) end
end

local STATUS = {
    off = N("Switched off: you see the game's own effects."),
    source = N("Vanilla (Source) draws the map now, with the game's own effects."),
    module = N("A part of the RTX package is missing, so you see the game's own effects. Install the package again."),
    renderer = N("This renderer cannot do it yet, so you see the game's own effects. Update the RTX package."),
    nothing = N("Nothing burns or smokes near you now."),
}
local function status()
    local key, sources, volumes, ms, memory = F.Status()
    if STATUS[key] then return L(STATUS[key]) end
    local text = string.format(L("Simulated now: %d sources in %d volumes. Graphics card: %.1f ms a frame, %d MB."), sources, volumes, ms, memory)
    if key == "lowered" then text = text .. " " .. L("Made coarser for a moment, to keep the frame rate.") end
    return text
end

-- (what the companion's page New effects says beside the large switch, nativeloader_effects.lua)
F.LARGE = N("Explosions, fire, smoke and steam burn, drift and throw light. Off: the game's own flat pictures.")

local QUALITY = {{-1, N("By your graphics card")}, {0, N("Low")}, {1, N("Medium")}, {2, N("High")}, {3, N("Ultra")}}
local function quality(panel)
    local box = panel:ComboBox(L("Quality"))
    local shown
    local function show()
        local now = math.floor(cv.quality:GetFloat() + 0.5)
        if now == shown then return end
        shown = now
        for _, q in ipairs(QUALITY) do if q[1] == now then box:SetValue(L(q[2])) end end
    end
    for _, q in ipairs(QUALITY) do box:AddChoice(L(q[2]), q[1]) end
    box.OnSelect = function(_, _, _, value) shown = value RunConsoleCommand("rtx_fluid_quality", tostring(value)) end
    show()
    return box, show
end

function F.BuildSettings(panel)
    local rows = {}
    local function when(row, on) rows[#rows + 1] = {row = row, on = on} return row end
    local function all() return cv.enable:GetBool() end
    local function fires() return F.Wants("fire") or F.Wants("explosions") end

    panel:Help(L("Explosions, fire, smoke and steam are simulated: they burn, rise, drift round things and people, and throw light and shadow. While RTX draws they take the place of the game's flat pictures."))
    panel:CheckBox(L("Simulated fire and smoke"), "rtx_fluid_enable")
    panel:ControlHelp(L("Off: the game's own effects, at once. What you set below is kept."))
    local now = panel:Help("")

    when(panel:CheckBox(L("Explosions"), "rtx_fluid_explosions"), all)
    panel:ControlHelp(L("A fireball that burns out into smoke, dust from the ground, embers, and a wave that pushes the smoke near by. Grenades, barrels, rockets and most add-ons' bombs."))
    when(panel:CheckBox(L("Fire"), "rtx_fluid_fire"), all)
    panel:ControlHelp(L("Burning things and people, and the fires of maps."))
    when(panel:CheckBox(L("Smoke and steam"), "rtx_fluid_smoke"), all)
    panel:ControlHelp(L("Chimneys, steam pipes, smoke grenades, and the trails of rockets and wrecks."))

    local box, show = quality(panel)
    when(box, all)
    panel:ControlHelp(L("How fine flames and smoke are. The finer, the more time and memory of the graphics card they take: at most 64 MB at low, 128 at medium, 256 at high and ultra while something burns, nothing otherwise."))
    when(panel:NumSlider(L("Amount of smoke (%)"), "rtx_fluid_amount", 25, 200, 0), all)
    when(panel:NumSlider(L("How long smoke stays (%)"), "rtx_fluid_smoke_time", 25, 300, 0), all)
    when(panel:NumSlider(L("Brightness of fire (%)"), "rtx_fluid_fire_brightness", 25, 200, 0), fires)
    when(panel:NumSlider(L("Light of fire around it (%)"), "rtx_fluid_fire_light", 0, 200, 0), fires)
    when(panel:NumSlider(L("Embers (%)"), "rtx_fluid_embers", 0, 200, 0), fires)

    panel:CheckBox(L("Liquid blood"), "rtx_fluid_blood")
    panel:ControlHelp(L("Blood flies in threads and drops, splashes, runs down walls and drips. Off: single drops, as before."))
    if GetConVar("nativeloader_blood_amount") then
        local open = panel:Button(L("Amount, colours and patterns of blood"))
        open.DoClick = function() spawnmenu.ActivateTool("bloodoverhaul_settings", true) end
    end

    local back = panel:Button(L("Reset to Defaults"))
    back.DoClick = function()
        for _, s in ipairs(F.SETTINGS) do RunConsoleCommand(s[1], s[2]) end
    end

    -- What is grey, what is simulated: looked at five times a second while the page is open.
    local think, at = panel.Think, 0
    panel.Think = function(self, ...)
        if think then think(self, ...) end
        if RealTime() < at then return end
        at = RealTime() + 0.2
        for _, r in ipairs(rows) do
            local able = r.on()
            if r.able ~= able then r.able = able enable(r.row, able) end
        end
        show()
        local text = status()
        if text ~= now.RTXFluidText then now.RTXFluidText = text now:SetText(text) end
    end
end

hook.Add("PopulateToolMenu", "RTXFluid", function()
    -- (Whoever has these files from a server alone has neither the module nor RTX.)
    if not NativeLoaderRTXStart and not F.Open() then return end
    local companion = file.Exists("autorun/client/nativeloader_menu.lua", "LUA")
    spawnmenu.AddToolMenuOption(companion and "RTX Remix" or "Utilities", companion and "Water and glass" or "User", "rtx_fluid_settings", L("Fire, smoke and blood"), "", "", F.BuildSettings)
end)
