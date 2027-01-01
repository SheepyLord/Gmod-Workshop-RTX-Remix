-- The page "3D audio" of the RTX Remix tab, and the start of it (ADR 0690). The work is in nativeloader/audio.lua and the module nlaudio.
if NativeLoaderRTXStart and not NativeLoaderRTXStart() then return end
-- A matching server has already started this client's controller. The verified
-- replay has its own hooks, but both controllers would feed the same map job.
if NATIVELOADER_VERIFIED_MULTIPLAYER and NativeLoaderAudio then return end
local i18n = include("nativeloader/i18n.lua")
local L, N = i18n.L, i18n.N
local A = include("nativeloader/audio.lua")
if not A then return end  -- An older server may send the page without its controller.
NativeLoaderAudio = A

local OUTPUTS = { headphones = N("Headphones"), stereo = N("Loudspeakers"), quad = "4.0", five = "5.1" }
local function status()
    if A.state == "missing" then return L("The sound module is missing. Reinstall the RTX package, then restart Garry's Mod.") end
    if A.state == "failed" then return L("3D audio does not know this version of the game's sound engine yet. The game's own sound plays as always.") end
    local s = A.state == "running" and A.Stats()
    if not s then return L("Off: the game's own sound.") end
    if s.broken then return L("3D audio stopped after a fault. The game's own sound plays; load a map to start it again.") end
    local text = string.format(L("Output: %s."), L(OUTPUTS[s.output] or s.output)) .. " " .. string.format(L("Sounds with a place now: %d."), A.playing or 0)
    if A.map then return text .. " " .. string.format(L("This place echoes for %.1f s."), s.decay) end
    return text .. " " .. (A.no_map and L("No walls and rooms on this map: its file could not be read.") or L("Reading the map's walls..."))
end
local function choice(panel, label, name, options)
    local box = panel:ComboBox(L(label), name)
    local now = GetConVar(name):GetInt()
    for _, o in ipairs(options) do box:AddChoice(L(o[2]), o[1], o[1] == now) end
    return box
end
local function build(panel)
    panel:CheckBox(L("3D audio"), "rtx_audio")
    panel:ControlHelp(L("Every sound comes from where it is, also from above and behind. Walls dull it, open doors let it round the corner, rooms ring as they are built."))
    local line = panel:Help("")
    local at = 0
    line.Think = function(self)
        if RealTime() < at then return end
        at = RealTime() + 0.5
        self:SetText(status())
        self:SizeToContentsY()
    end
    local test = panel:Button("")
    test.Think = function(self)
        if RealTime() < (self.at or 0) then return end
        self.at = RealTime() + 0.25
        self:SetText(A.Testing() and L("Stop the test sound") or L("Play a sound that circles you"))
        self:SetEnabled(A.state == "running")
    end
    test.DoClick = A.Test
    panel:ControlHelp(L("Clockwise once round your head from the front, then up over it to the back. Try the heads below until it does."))
    choice(panel, N("You listen with"), "rtx_audio_output", { { 0, N("Automatic") }, { 1, N("Headphones") }, { 2, N("Loudspeakers") } })
    choice(panel, N("Ears"), "rtx_audio_head", { { 1, N("Studio head (KU 100)") }, { 2, N("Average head (KEMAR)") }, { 3, N("A small person's head") } })
    panel:NumSlider(L("Head size (%)"), "rtx_audio_head_size", 80, 120, 0)
    panel:ControlHelp(L("Headphones only. Larger moves sounds at your side further out."))
    panel:NumSlider(L("Rooms (%)"), "rtx_audio_room", 0, 200, 0)
    panel:ControlHelp(L("Reflections, echoes and reverb of the place you are in. 0: none, and the game's own reverb is back."))
    panel:NumSlider(L("Walls (%)"), "rtx_audio_walls", 0, 200, 0)
    panel:ControlHelp(L("How much a wall takes from a sound behind it, by what it is made of and how thick it is. 0: walls take nothing."))
    choice(panel, N("Rays"), "rtx_audio_quality", { { 0, N("Few (slow processors)") }, { 1, N("Normal") }, { 2, N("Many") } })
    panel:Help(L("Which sounds. What is off here, music, menus and voice chat play as the game plays them."))
    for _, kind in ipairs({ { N("Weapons and explosions"), "weapons" }, { N("Voices of characters"), "voices" }, { N("Footsteps and bodies"), "steps" },
        { N("Objects, doors and vehicles"), "objects" }, { N("Ambient sounds"), "ambience" } }) do
        panel:CheckBox(L(kind[1]), "rtx_audio_" .. kind[2])
    end
    local reset = panel:Button(L("Reset to Defaults"))
    reset.DoClick = function() for _, s in ipairs(A.Settings) do RunConsoleCommand(s[1], s[2]) end end
end
-- An older host hooked the menu without a controller, a page that only fails. The verified copy's own hook does not replace it,
-- nor the page in the menu that was built before. (The game looks a page up by its name when it is clicked.)
if NATIVELOADER_VERIFIED_MULTIPLAYER then
    hook.Remove("PopulateToolMenu", "nativeloader_audio")
    for _, tab in ipairs(spawnmenu and spawnmenu.GetTools and spawnmenu.GetTools() or {}) do
        for _, category in ipairs(tab.Items) do
            for i = #category, 1, -1 do
                if category[i].ItemName == "nativeloader_audio" then table.remove(category, i) end
            end
        end
    end
end
hook.Add("PopulateToolMenu", "nativeloader_audio", function()
    spawnmenu.AddToolMenuOption("RTX Remix", N("Sound"), "nativeloader_audio", L("3D audio"), "", "", build)
end)
