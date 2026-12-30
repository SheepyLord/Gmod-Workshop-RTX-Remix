-- "New effects" on the RTX Remix tab: the large switches of what the package draws, plays and brings to life, each with a line
-- that says what it does and a button to its own page, where the rest of its settings are. The names and the explanations are
-- those of the pages they lead to, in the same words and languages.
--
-- One effect has no add-on of its own and lives here: the light on the game's see-through sprites, smoke, dust, spray and mist
-- (the renderer's, rtx.gmod.particleLight*). Nothing here runs while the page is closed.
-- Documented in nativeloader_effects.lua.md beside this file.
-- ADR 0206: nothing in a start where this machine's loader did not activate RTX (NativeLoaderRTXStart, set by
-- !!!!nativeloader_engine_guard.lua, which runs first).
if NativeLoaderRTXStart and not NativeLoaderRTXStart() then return end
local i18n = include("nativeloader/i18n.lua")
local renderer = include("nativeloader/renderer_options.lua")
local L, N = i18n.L, i18n.N

local lit = CreateClientConVar("nativeloader_lit_smoke", "1", true, false,
    "Smoke, dust, spray and mist are lit by the sun, lamps and the sky (0: smoke and dust are dark)", 0, 1)
local bright = CreateClientConVar("nativeloader_lit_smoke_brightness", "100", true, false,
    "How bright lit smoke, dust and spray are, percent", 50, 150)
local glow = CreateClientConVar("nativeloader_lit_smoke_glow", "100", true, false,
    "How much smoke, dust and spray glow against the light, percent", 0, 200)
local function share(option, convar)
    return function() return { [option] = string.format("%.3f", convar:GetFloat() / 100) } end
end
renderer.Add("smoke", { lit }, function() return { ["rtx.gmod.particleLight"] = lit:GetBool() and "True" or "False" } end)
renderer.Add("smoke.brightness", { bright }, share("rtx.gmod.particleLightStrength", bright))
renderer.Add("smoke.glow", { glow }, share("rtx.gmod.particleLightGlow", glow))

-- What the host of a game decides for everybody.
local function host()
    if game.SinglePlayer() then return true end
    local player = LocalPlayer()
    return IsValid(player) and player:IsListenServerHost()
end

-- The words of the water page, the glass page, the page about fire and smoke, and the character library.
local function water(text) return function() return i18n.A(text) end end
local function glass(text) return NLGlass and NLGlass.I18n and NLGlass.I18n.L(text) or L(text) end
local function fluid(text) return function() return RTXFluid and RTXFluid.I18n and RTXFluid.I18n.L(text) or L(text) end end
local function character(key) return function() return mmdhl.L(key) end end
-- (From the window of nativeloader_effects the spawn menu is opened first; Q closes it.)
local function page(name)
    return function()
        if IsValid(g_SpawnMenu) and not g_SpawnMenu:IsVisible() then g_SpawnMenu:Open() end
        spawnmenu.ActivateTool(name, true)
    end
end
local function library(sub) return function() mmdhl.Open("physics", sub) end end

-- convar; off: what it holds when the effect is off (0 without it); on: what it gets when nothing else is known; host: his
-- alone; needs: another switch without which it does nothing; label, help: their texts; open: where its other settings are, and what that place is called. An effect whose setting
-- does not exist (its add-on is not there, or older) has no row. They stand in the order of what they cost, the dearest first: the
-- page says so (numbers: nativeloader_effects.lua.md).
local EFFECTS = {
    { convar = "rtx_glass_windows", off = "game", on = "auto", host = true, label = function() return L("Windows break like glass") end,
        open = page("GlassSettings"), place = function() return glass("Glass settings") end,
        help = function() return L("Cracks, long shards, the little dice of safety glass, and what lies about afterwards. Off: the map's windows are the game's own.") end },
    { convar = "rtx_fluid_enable", label = fluid("Simulated fire and smoke"), open = page("rtx_fluid_settings"), place = fluid("Fire, smoke and blood"),
        help = fluid("Explosions, fire, smoke and steam burn, drift and throw light. Off: the game's own flat pictures.") },
    { convar = "mmdhl_active_ragdoll", host = true, characters = true, label = character("active.enable"), help = character("active.enable.tooltip"),
        open = library("active"), place = character("physics.subtab.active") },
    { convar = "rtx_water_effects", label = water("Water effects"), open = page("RTXWater"), place = water("RTX Water"),
        help = function() return L("Splashes, foam, mist, drips, bubbles, wet things and the sunlight in the water. Off: only the water and its waves.") end },
    { convar = "rtx_water_wet", on = "100", needs = "rtx_water_effects", label = water("Things and characters get wet"), open = page("RTXWater"), place = water("RTX Water"),
        help = function() return L("Whatever was in the water shines and drips until it is dry. How strong, how dark and how long stands on the page RTX Water, under Wet things.") end },
    { convar = "nativeloader_lit_smoke", label = function() return L("Light on smoke, dust and spray") end,
        help = function() return L("The sun, lamps and the sky light them, and against the light they glow. Off: smoke and dust are dark.") end },
    { convar = "mmdhl_realistic_ragdoll", host = true, characters = true, label = character("anatomy.enable"), help = character("anatomy.enable.tooltip"),
        open = library("ragdoll"), place = character("physics.subtab.ragdoll") },
    { convar = "mmdhl_life", host = true, characters = true, label = character("life.enable"), help = character("life.enable.tooltip"),
        open = library("life"), place = character("physics.subtab.life") },
    { convar = "mmdhl_life_body_sounds", host = true, characters = true, label = character("life.body_sounds"), help = character("life.body_sounds.tooltip"),
        open = library("life"), place = character("physics.subtab.life") },
    { convar = "mmdhl_damage", host = true, characters = true, label = character("damage.enable"), help = character("damage.enable.tooltip"),
        open = library("damage"), place = character("physics.subtab.damage") },
}

local function isOn(effect)
    local c = GetConVar(effect.convar)
    if effect.off then return c:GetString() ~= effect.off end
    return c:GetFloat() ~= 0
end
-- Off, or what it was before it was turned off here.
local function turn(effect, on)
    if on == isOn(effect) then return end
    local value = on and (effect.last or effect.on or "1") or effect.off or "0"
    if effect.host and not host() then return end
    RunConsoleCommand(effect.convar, value)
end

local function row(panel, effect)
    if not GetConVar(effect.convar) or effect.characters and not (mmdhl and mmdhl.L and mmdhl.Open) then return end
    local box = panel:CheckBox(effect.label())
    box:SetChecked(isOn(effect))
    box.OnChange = function(_, checked) turn(effect, checked) end
    -- Somebody else may change it: another page, the console, the host.
    local nextLook, sliders = 0, {}
    box.Think = function(self)
        if RealTime() < nextLook then return end
        nextLook = RealTime() + 0.2
        local on, mine = isOn(effect), not effect.host or host()
        local over = effect.needs and GetConVar(effect.needs)
        if over and not over:GetBool() then mine = false end
        if on then effect.last = GetConVar(effect.convar):GetString() end
        if self:GetChecked() ~= on then self:SetChecked(on) end
        if self.NativeLoaderMine ~= mine then
            -- (the game's check box with a label disables neither its box nor its words)
            self.NativeLoaderMine = mine
            for _, part in ipairs(self:GetChildren()) do part:SetEnabled(mine) end
            self:SetAlpha(mine and 255 or 110)
        end
        if self.NativeLoaderOn ~= on then
            self.NativeLoaderOn = on
            for _, slider in ipairs(sliders) do slider:SetEnabled(on) slider:SetAlpha(on and 255 or 110) end
        end
    end
    panel:ControlHelp(effect.help())
    if effect.convar == "nativeloader_lit_smoke" then
        sliders[1] = panel:NumSlider(L("Brightness (%)"), "nativeloader_lit_smoke_brightness", 50, 150, 0)
        sliders[2] = panel:NumSlider(L("Glow (%)"), "nativeloader_lit_smoke_glow", 0, 200, 0)
    end
    if effect.open then
        local button = panel:Button(string.format(L("Open %s"), effect.place()))
        button.DoClick = effect.open
    end
    return true
end

-- Everything back to how it came: every setting of water, glass, fire and smoke, lit smoke, active ragdolls, life and feelings, ragdoll
-- joints and bullet holes, on every page. What the host decides only he puts back. {setting, value}, ...
local function everything()
    local list = {}
    local function add(settings)
        for _, s in ipairs(settings or {}) do if GetConVar(s[1]) then list[#list + 1] = { s[1], s[2] } end end
    end
    local mine = host()
    if mmdhl then
        for _, part in ipairs({ mmdhl.life or false, mmdhl.active or false, mmdhl.anatomy or false, mmdhl.damage or false }) do
            if part then
                add(part.CLIENT_SETTINGS)
                if mine then add(part.SETTINGS) end
            end
        end
    end
    -- (Settings of other parts that those pages show: one's own, and the host's.)
    for name, hosts in pairs({ mmdhl_keep_drawn = false, nlsounds_muffler_last = true }) do
        local c = GetConVar(name)
        if c and (mine or not hosts) then list[#list + 1] = { name, c:GetDefault() } end
    end
    if NLGlass and NLGlass.Config then
        add(NLGlass.Config.Debris)
        if mine then add(NLGlass.Config.Settings) end
    end
    if RTXFluid then add(RTXFluid.SETTINGS) end
    for _, effect in ipairs(EFFECTS) do
        local c = GetConVar(effect.convar)
        if c and (mine or not effect.host) then list[#list + 1] = { effect.convar, effect.on or c:GetDefault() } end
    end
    for _, c in ipairs({ bright, glow }) do list[#list + 1] = { c:GetName(), c:GetDefault() } end
    return list
end
-- (Some twenty at a time: there are more than a hundred, and the game takes only so many commands in one go.)
local function putBack()
    local list, at = everything(), 0
    if GetConVar("rtx_water_effects") then RunConsoleCommand("rtx_water_reset") end
    timer.Create("nativeloader_effects_reset", 0.1, math.ceil(#list / 20), function()
        for i = at + 1, math.min(at + 20, #list) do
            local c = GetConVar(list[i][1])
            if c and c:GetString() ~= list[i][2] then RunConsoleCommand(list[i][1], list[i][2]) end
        end
        at = at + 20
    end)
end

local function build(panel)
    panel:Help(L("The large switches of the newest effects. All of them are on from the start; untick what you do not like. The button below a switch opens its page with the rest of its settings."))
    panel:Help(L("Where there is no water, no glass, no fire and no character, they cost nothing."))
    panel:Help(L("On a small computer start at the top: the switches stand in the order of what they cost."))
    if not host() then panel:Help(L("The host of this game decides about the glass and the characters: those switches are grey for you.")) end
    for _, effect in ipairs(EFFECTS) do row(panel, effect) end
    local back = panel:Button(L("Everything back to how it came"))
    back.DoClick = function()
        Derma_Query(L("All settings of water, glass, fire and smoke, lit smoke, active ragdolls, life and feelings, ragdoll joints and bullet holes go back to how they came, on every page. What you set yourself is lost."),
            L("Everything back to how it came"), L("Put everything back"), putBack, L("Leave it"), function() end)
    end
end

-- The page in a window of its own, for the guide's button and for whoever has not found the tab.
local window
concommand.Add("nativeloader_effects", function()
    if IsValid(window) then window:Remove() end
    window = vgui.Create("DFrame")
    window:SetTitle(L("New effects"))
    window:SetSize(math.min(ScrW() - 40, 600), math.min(ScrH() - 40, 960))
    window:Center()
    window:MakePopup()
    -- (A page's words are made for the light ground of the spawn menu; on the window's own dark grey nobody can read them.)
    local ground = vgui.Create("DPanel", window)
    ground:Dock(FILL)
    local scroll = vgui.Create("DScrollPanel", ground)
    scroll:Dock(FILL)
    local form = vgui.Create("DForm", scroll)
    form:Dock(TOP)
    form:SetName(L("New effects"))
    i18n.PreparePanel(form)
    build(form)
end, nil, "Open the large switches of water, glass, fire, smoke and characters in a window")
concommand.Add("nativeloader_effects_reset", putBack, nil,
    "Every setting of water, glass, fire and smoke, lit smoke, active ragdolls, life and feelings, ragdoll joints and bullet holes back to how it came")

hook.Add("PopulateToolMenu", "nativeloader_effects", function()
    spawnmenu.AddToolMenuOption("RTX Remix", N("Start here"), "nativeloader_effects", L("New effects"), "", "", build)
end)
