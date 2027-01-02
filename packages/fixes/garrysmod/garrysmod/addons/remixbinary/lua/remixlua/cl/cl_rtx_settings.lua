-- Localized by the native-loader companion when bundled; standalone use keeps the English.
local bundle_i18n = CLIENT and file.Exists("nativeloader/i18n.lua", "LUA")
    and include("nativeloader/i18n.lua") or nil
local NL = bundle_i18n and bundle_i18n.A or function(text) return text end
local NP = bundle_i18n and bundle_i18n.P or function(text) return text end
local function NN(text) return text end
if not CLIENT then return end

-- ConVars
local CONVARS = {
    SHOW_3DSKY_WARNING = CreateClientConVar("rtx_show_3dsky_warning", "1", true, false, "Show warning when enabling r_3dsky")
}

local HL2RTX_MOUNT_MARKER = ".rtxlauncher-hl2rtx-overlay.json"

local function IsHL2RTXMounted()
    return file.Exists(HL2RTX_MOUNT_MARKER, "GAME")
end

-- Force enable lightupdaters on 32-bit (API lights not available)
-- Native loader (ADR 0329): the 64-bit game is told by jit.arch, not by BRANCH, which says "unknown" on the public
-- branch. Until then that branch's 64-bit game was taken for 32-bit and this line saved rtx_lightupdater 1 (the Remix
-- API lights off) at every start; off the x86-64 beta, where nobody could have chosen it, the default comes back once.
local is32Bit = not (jit.arch == "x64")
if is32Bit then
    RunConsoleCommand("rtx_lightupdater", "1")
elseif BRANCH ~= "x86-64" and BRANCH ~= "chromium" then
    local reset = CreateClientConVar("rtx_lightupdater_branch_reset", "0", true, false)
    if not reset:GetBool() then
        local updaters = GetConVar("rtx_lightupdater")
        if updaters and updaters:GetBool() then RunConsoleCommand("rtx_lightupdater", "0") end
        RunConsoleCommand("rtx_lightupdater_branch_reset", "1")
    end
end

hook.Add( "PopulateToolMenu", "RTXOptionsClient_BaseOptions", function()
    spawnmenu.AddToolMenuOption( "Utilities", "RTX Remix", "RTX_Client_BaseOptions", NL("Base Options"), "", "", function( panel )
        panel:ClearControls()

        panel:CheckBox( NL("Pseudoplayer Enabled"), "rtx_pseudoplayer" )
        panel:ControlHelp( NL("Pseudoplayer allows you to see your own playermodel, this when marked as a 'Playermodel Texture' in remix allows you to see your own shadow and reflection.") )
        panel:CheckBox( NL("Pseudoweapon Enabled"), "rtx_pseudoweapon" )
        panel:ControlHelp( NL("Similar to above, but for the weapon you're holding.") )

        local hardwareSkinningCheckbox = panel:CheckBox( NL("Hardware Skinning"), "r_forcehwskin" )
        panel:ControlHelp( NL("Enables hardware skinning so dynamic mesh replacements can work in Remix.") )
        if IsHL2RTXMounted() then
            hardwareSkinningCheckbox:SetEnabled( false )
            panel:ControlHelp( NL("Required and forced on while Half-Life 2 RTX is mounted.") )
        else
            panel:ControlHelp( NL("Highly experimental, may cause issues with some models or not work at all.") )
        end

        panel:CheckBox( NL("Fix Skybox Leaking"), "rtx_sbr_enable" )
        panel:ControlHelp( NL("Hides geometry behind the skybox to prevent it from leaking through, doesn't allow light_enviornment entities to pass through though.") )
        panel:ControlHelp( NL("Also breaks HDRIs."))

        -- Only show lightupdater option on 64-bit (32-bit must use lightupdaters)
        local is64Bit = (jit.arch == "x64")
        if is64Bit then
            panel:CheckBox( NL("Disable Remix API Lights"), "rtx_lightupdater" )
            panel:ControlHelp( NL("Enables lightupdaters, which will make Remix use the detected d3d9 lights from the game instead of API lights.") )
        else
        end

        local mapFixCategory = vgui.Create("DCollapsibleCategory", panel)
        mapFixCategory:SetLabel(NL("Map Fixes"))
        mapFixCategory:SetExpanded(true)
        mapFixCategory:Dock(TOP)
        mapFixCategory:DockMargin(0, 8, 0, 0)

        local mapFixList = vgui.Create("DPanelList", mapFixCategory)
        mapFixList:SetAutoSize(true)
        mapFixList:SetSpacing(4)
        mapFixList:DockPadding(8, 4, 8, 4)
        mapFixCategory:SetContents(mapFixList)

        local mapFixHelp1 = vgui.Create("DLabel")
        mapFixHelp1:SetText(NL("Fixes broken geometry rendering for the current map, can lower FPS."))
        mapFixHelp1:SetWrap(true)
        mapFixHelp1:SetAutoStretchVertical(true)
        mapFixHelp1:SetTextColor(Color(0, 0, 0))
        mapFixList:AddItem(mapFixHelp1)

        local mapFixHelp2 = vgui.Create("DLabel")
        mapFixHelp2:SetText(NL("This is only used for engine rendered world geometry."))
        mapFixHelp2:SetWrap(true)
        mapFixHelp2:SetAutoStretchVertical(true)
        mapFixHelp2:SetTextColor(Color(0, 0, 0))
        mapFixList:AddItem(mapFixHelp2)

        local enableBtn = vgui.Create("DButton")
        enableBtn:SetText(NL("Enable Map Fixes"))
        enableBtn.DoClick = function() RunConsoleCommand("rtx_mf_enable_current_map") end
        mapFixList:AddItem(enableBtn)

        local disableBtn = vgui.Create("DButton")
        disableBtn:SetText(NL("Disable Map Fixes"))
        disableBtn.DoClick = function() RunConsoleCommand("rtx_mf_disable_current_map") end
        mapFixList:AddItem(disableBtn)

        local cv_custom_base = GetConVar("rtx_custom_render")
        local colorEnabled = Color(0, 0, 0)
        local colorDisabled = Color(140, 140, 140)
        mapFixCategory.Think = function(self)
            local perfMode = cv_custom_base and cv_custom_base:GetBool() or false
            self:SetAlpha(perfMode and 128 or 255)
            local col = perfMode and colorDisabled or colorEnabled
            mapFixHelp1:SetTextColor(col)
            mapFixHelp2:SetTextColor(col)
            enableBtn:SetEnabled(not perfMode)
            disableBtn:SetEnabled(not perfMode)
        end

        panel:AddItem(mapFixCategory)
    end )
end )

hook.Add( "PopulateToolMenu", "RTXOptionsClient_Performance", function()
    spawnmenu.AddToolMenuOption( "Utilities", "RTX Remix", "RTX_Client_Performance", NL("Performance"), "", "", function( panel )
        panel:ClearControls()   
        
        panel:CheckBox(NL("Performance Mode"), "rtx_custom_render")
        panel:ControlHelp(NL("Enables custom renderers to replace engine rendered world geometry and static props. Also controls engine culling patches. This will break mesh replacements in Remix when enabled."))

        -- PVS Culling settings (only relevant when custom rendering is enabled)
        local cullingCategory = vgui.Create("DCollapsibleCategory", panel)
        cullingCategory:SetLabel(NL("Culling"))
        cullingCategory:SetExpanded(false)
        cullingCategory:Dock(TOP)
        cullingCategory:DockMargin(0, 8, 0, 0)

        local pvsList = vgui.Create("DPanelList", cullingCategory)
        pvsList:SetAutoSize(true)
        pvsList:SetSpacing(4)
        pvsList:DockPadding(8, 4, 8, 4)
        cullingCategory:SetContents(pvsList)

        local pvsCb = vgui.Create("DCheckBoxLabel")
        pvsCb:SetText(NL("Static Props"))
        pvsCb:SetConVar("rtx_spr_use_pvs")
        pvsCb:SetTextColor(Color(0, 0, 0))
        pvsCb:SizeToContents()
        pvsList:AddItem(pvsCb)

        local pvsHelp = vgui.Create("DLabel")
        pvsHelp:SetText(NL("Enables PVS culling for static props. May cause some props to cull incorrectly."))
        pvsHelp:SetWrap(true)
        pvsHelp:SetAutoStretchVertical(true)
        pvsHelp:SetTextColor(Color(0, 0, 0))
        pvsList:AddItem(pvsHelp)

        local pvsSlider = vgui.Create("DNumSlider")
        pvsSlider:SetText(NL("PVS Safety Distance"))
        pvsSlider:SetConVar("rtx_spr_pvs_safety_distance")
        pvsSlider:SetMin(0)
        pvsSlider:SetMax(8192)
        pvsSlider:SetDecimals(0)
        if pvsSlider.Label then pvsSlider.Label:SetTextColor(Color(0, 0, 0)) end
        pvsList:AddItem(pvsSlider)

        local pvsSliderHelp = vgui.Create("DLabel")
        pvsSliderHelp:SetText(NL("Props within this distance always render, bypassing PVS. (0 = disabled)"))
        pvsSliderHelp:SetWrap(true)
        pvsSliderHelp:SetAutoStretchVertical(true)
        pvsSliderHelp:SetTextColor(Color(0, 0, 0))
        pvsList:AddItem(pvsSliderHelp)

        local distSlider = vgui.Create("DNumSlider")
        distSlider:SetText(NL("Distance Culling"))
        distSlider:SetConVar("rtx_spr_cull_distance")
        distSlider:SetMin(0)
        distSlider:SetMax(32768)
        distSlider:SetDecimals(0)
        if distSlider.Label then distSlider.Label:SetTextColor(Color(0, 0, 0)) end
        pvsList:AddItem(distSlider)

        local distSliderHelp = vgui.Create("DLabel")
        distSliderHelp:SetText(NL("Sphere-based culling for static props. With PVS on: applied after PVS as an extra filter. With PVS off: sole culling method. (0 = disabled)"))
        distSliderHelp:SetWrap(true)
        distSliderHelp:SetAutoStretchVertical(true)
        distSliderHelp:SetTextColor(Color(0, 0, 0))
        pvsList:AddItem(distSliderHelp)

        -- Gray out PVS section when custom rendering is disabled
        local cv_custom = GetConVar("rtx_custom_render")
        local colorEnabled = Color(0, 0, 0)
        local colorDisabled = Color(140, 140, 140)
        cullingCategory.Think = function(self)
            local enabled = cv_custom and cv_custom:GetBool() or false
            self:SetEnabled(enabled)
            self:SetAlpha(enabled and 255 or 128)
            local col = enabled and colorEnabled or colorDisabled
            pvsCb:SetTextColor(col)
            if pvsSlider.Label then pvsSlider.Label:SetTextColor(col) end
            if distSlider.Label then distSlider.Label:SetTextColor(col) end
        end

        panel:AddItem(cullingCategory)

        -- 3D Skybox toggle
        local skyCategory = vgui.Create("DCollapsibleCategory", panel)
        skyCategory:SetLabel(NL("3D Sky"))
        skyCategory:SetExpanded(true)
        skyCategory:Dock(TOP)
        skyCategory:DockMargin(0, 8, 0, 0)

        local skyList = vgui.Create("DPanelList", skyCategory)
        skyList:SetAutoSize(true)
        skyList:SetSpacing(4)
        skyList:DockPadding(8, 4, 8, 4)
        skyCategory:SetContents(skyList)

        local skyCb = vgui.Create("DCheckBoxLabel")
        skyCb:SetText(NL("Enable 3D Sky"))
        skyCb:SetConVar("rtx_3dsky")
        skyCb:SetTextColor(Color(0, 0, 0))
        skyCb:SizeToContents()
        skyList:AddItem(skyCb)

        local skyHelp = vgui.Create("DLabel")
        skyHelp:SetText(NL("Renders 3D skybox map faces, displacements, and static props projected into world space. This does not include anything dynamic like particles, entities, etc. This is still WIP so there might be rendering issues on some maps."))
        skyHelp:SetWrap(true)
        skyHelp:SetAutoStretchVertical(true)
        skyHelp:SetTextColor(Color(0, 0, 0))
        skyList:AddItem(skyHelp)

        skyCategory.Think = function(self)
            local enabled = cv_custom and cv_custom:GetBool() or false
            self:SetEnabled(enabled)
            self:SetAlpha(enabled and 255 or 128)
            skyCb:SetTextColor(enabled and colorEnabled or colorDisabled)
        end

        panel:AddItem(skyCategory)

        local patchCategory = vgui.Create("DCollapsibleCategory", panel)
        patchCategory:SetLabel(NL("Advanced: Engine Patches"))
        patchCategory:SetExpanded(false)
        patchCategory:Dock(TOP)
        patchCategory:DockMargin(0, 8, 0, 0)

        local patchList = vgui.Create("DPanelList", patchCategory)
        patchList:SetAutoSize(true)
        patchList:SetSpacing(2)
        patchList:DockPadding(8, 4, 8, 4)
        patchCategory:SetContents(patchList)

        local function AddPatchCheckBox(label, cvar)
            local cb = vgui.Create("DCheckBoxLabel")
            cb:SetText(label)
            cb:SetConVar(cvar)
            cb:SetTextColor(Color(0, 0, 0))
            cb:SizeToContents()
            patchList:AddItem(cb)
        end

        AddPatchCheckBox(NL("Disable Engine Frustum Culling"), "rtx_patch_frustumcull_engine")
        AddPatchCheckBox(NL("Force Brush Entity Backfaces"), "rtx_patch_brush_backfaces")
        AddPatchCheckBox(NL("Force World Backfaces #1"), "rtx_patch_world_backfaces1")
        AddPatchCheckBox(NL("Force World Backfaces #2"), "rtx_patch_world_backfaces2")
        AddPatchCheckBox(NL("Disable BSP Culling"), "rtx_patch_cullnode")
        AddPatchCheckBox(NL("Disable Client Frustum Culling"), "rtx_patch_frustumcull_client")
        AddPatchCheckBox(NL("Force NoVis (Disable Engine PVS)"), "rtx_patch_forcenovis")
        AddPatchCheckBox(NL("Hide the 3D Skybox's Room"), "rtx_patch_hide_skybox_room")

        panel:AddItem(patchCategory)

    end )
end )

local function Show3DSkyWarning()
    -- Don't show if user has disabled warnings
    if not CONVARS.SHOW_3DSKY_WARNING:GetBool() then return end
    
    -- Create the warning panel
    local frame = vgui.Create("DFrame")
    frame:SetTitle("Garry's Mod RTX Remixed")
    frame:SetSize(400, 200) 
    frame:Center()
    frame:MakePopup()
    
    local warningText = vgui.Create("DLabel", frame)
    warningText:SetPos(20, 40)
    warningText:SetSize(360, 80)
    warningText:SetText(NL("You have enabled r_3dsky which may cause rendering issues with RTX Remix due how the engine culls the skybox. It's recommended to keep r_3dsky disabled for best results."))
    warningText:SetWrap(true)
    
    local dontShowAgain = vgui.Create("DCheckBoxLabel", frame)
    dontShowAgain:SetPos(20, 130)
    dontShowAgain:SetText(NL("Don't show this warning again"))
    dontShowAgain:SetValue(false)
    dontShowAgain.OnChange = function(self, val)
        if val then
            RunConsoleCommand("rtx_show_3dsky_warning", "0")
        else
            RunConsoleCommand("rtx_show_3dsky_warning", "1")
        end
    end
    
    local okButton = vgui.Create("DButton", frame)
    okButton:SetText("OK")
    okButton:SetPos(150, 160)
    okButton:SetSize(100, 25)
    okButton.DoClick = function()
        frame:Close()
    end
end

cvars.AddChangeCallback("r_3dsky", function(_, _, newValue)
    if newValue == "1" then
        Show3DSkyWarning()
    end
end)

-- Function to apply lightupdater state to Remix variables
-- @param processImmediately: if true, manually process/clear lights (for user toggle). If false, just set autospawn (for map load)
local function ApplyLightupdaterState(processImmediately)
    if not RemixConfig or not RemixConfig.SetConfigVariable then
        -- Remix not ready yet
        return
    end
    
    local enabled = GetConVar("rtx_lightupdater"):GetBool()
    -- When lightupdater is enabled, we want Remix to NOT ignore game lights
    -- When disabled, we want Remix to ignore them (since we'll use API lights instead)
    local ignoreValue = enabled and "False" or "True"
    
    RemixConfig.SetConfigVariable("rtx.ignoreGamePointLights", ignoreValue)
    RemixConfig.SetConfigVariable("rtx.ignoreGameSpotLights", ignoreValue)
    RemixConfig.SetConfigVariable("rtx.ignoreGameDirectionalLights", ignoreValue)
    
    if enabled then
        -- Lightupdater ON: disable API lights autospawn
        RunConsoleCommand("rtx_api_map_lights_autospawn", "0")
        if processImmediately then
            -- Only clear existing lights when user manually toggles
            RunConsoleCommand("rtx_api_map_lights_clear")
            print("[RTX Settings] Lightupdater enabled - Using D3D9 game lights, cleared API lights")
        end
    else
        -- Lightupdater OFF: enable API lights autospawn
        RunConsoleCommand("rtx_api_map_lights_autospawn", "1")
        if processImmediately then
            -- Only manually process when user toggles (autospawn will handle it on map load)
            RunConsoleCommand("rtx_api_map_lights_process")
            print("[RTX Settings] Lightupdater disabled - Using API lights, processing map lights")
        end
    end
end

cvars.AddChangeCallback("rtx_lightupdater", function(_, _, newValue)
    -- User manually changed the setting, process immediately
    ApplyLightupdaterState(true)
end)

-- Apply lightupdater state on map load to ensure Remix variables are set correctly
-- Don't process immediately - let the autospawn system handle it
hook.Add("InitPostEntity", "RTX_ApplyLightupdaterState", function()
    timer.Simple(0.5, function() -- Small delay to ensure RemixConfig is ready
        ApplyLightupdaterState(false)
    end)
end)

-- Surface materials (PBR): the page of cl_rtx_topbr_conversion.lua's settings (64-bit only).
if jit.arch == "x64" then
    -- The module's names for what a surface is made of, as the page shows them.
    local SURFACES = {
        ["generic"] = NN("Plain surface"), ["concrete"] = NN("Concrete"), ["asphalt"] = NN("Asphalt"), ["brick"] = NN("Brick"),
        ["rock"] = NN("Rock"), ["ground"] = NN("Earth, sand or grass"), ["plaster"] = NN("Plaster"),
        ["ceiling tile"] = NN("Ceiling tile"), ["wallpaper"] = NN("Wallpaper"), ["carpet"] = NN("Carpet"),
        ["fabric"] = NN("Fabric"), ["leather"] = NN("Leather"), ["paper"] = NN("Paper or cardboard"), ["sign"] = NN("Sign"),
        ["wood"] = NN("Wood"), ["wood floor"] = NN("Wooden floor"), ["tile"] = NN("Tiles"), ["ceramic"] = NN("Ceramic"),
        ["marble"] = NN("Marble"), ["metal"] = NN("Bare metal"), ["painted metal"] = NN("Painted metal"),
        ["chrome"] = NN("Chrome"), ["plastic"] = NN("Plastic"), ["rubber"] = NN("Rubber"), ["foliage"] = NN("Leaves and plants"),
        ["bark"] = NN("Tree bark"), ["snow"] = NN("Snow"), ["ice"] = NN("Ice"), ["skin"] = NN("Skin"), ["hair"] = NN("Hair"),
        ["clothing"] = NN("Clothing"), ["gear"] = NN("Weapons and gear"), ["vehicle"] = NN("Vehicle"),
        ["painted glass"] = NN("Painted glass"), ["lamp"] = NN("Lamp"), ["picture"] = NN("Picture or screen"),
        ["stockings"] = NN("Stockings"), ["gem"] = NN("Gem"), ["none"] = NN("Leave it as it is"),
    }
    local BECAUSE = {
        nothing = NN("nothing says what it is"), place = NN("the folder it is in"), substance = NN("its name"),
        folder = NN("its folder"), surfaceprop = NN("what the game says it is made of"),
        modelprop = NN("what the game says the model is made of"), object = NN("the object it belongs to"),
        shader = NN("the way the game draws it"), picture = NN("what the picture looks like"),
    }
    local STATES = {
        converted = NN("Improved."), waiting = NN("Still working on it."),
        left = NN("Left as it is: see-through, or not a solid surface."),
        other = NN("A Remix mod or another feature already takes care of it."),
        missing = NN("Its picture could not be read."),
        unknown = NN("Not looked at yet. Check that its kind is ticked under Where."),
    }
    local WHERE = {
        {"rtx_pbr_map", 1, NN("Map"), NN("Walls, floors and everything built into the map.")},
        {"rtx_pbr_props", 2, NN("Props"), NN("Furniture, crates and other objects.")},
        {"rtx_pbr_weapons", 4, NN("Weapons"), NN("Weapons in your hands and in the world.")},
        {"rtx_pbr_hands", 8, NN("Your hands"), NN("The arms you see in first person.")},
        {"rtx_pbr_characters", 16, NN("Characters"), NN("NPCs, players and ragdolls.")},
        {"rtx_pbr_vehicles", 32, NN("Vehicles"), NN("Cars and other things you can drive.")},
        {"rtx_pbr_other", 64, NN("Other things"), NN("Any other object with a model.")},
    }
    -- {setting, label, help, lowest, highest, percent of the setting's value}
    local LOOK = {
        {"rtx_pbr_relief", NN("Relief (%)"), NN("How deep grooves and bumps look."), 0, 200},
        {"rtx_pbr_shine", NN("Shine"), NN("Left is duller, right is glossier."), -100, 100},
        {"rtx_pbr_metal", NN("Metal (%)"), NN("How much metal things look like metal."), 0, 100},
        {"rtx_pbr_height", NN("Height / POM (%)"), NN("Parallax depth on tiling masonry and floors."), 0, 200},
    }

    local function Module() return MaterialPipeline and MaterialPipeline.ToPBR end
    local function Value(name, fallback)
        local cv = GetConVar(name)
        return cv and cv:GetFloat() or fallback
    end
    local function Megabytes(bytes) return string.format("%d", math.floor((bytes or 0) / 1048576 + .5)) end

    local function Status(stats)
        if not stats then return NL("Not available: the RTX module is not loaded.") end
        if Value("rtx_pbr", 0) == 0 then return NL("Off: the game's textures are shown as they are.") end
        local any = false
        for _, where in ipairs(WHERE) do any = any or Value(where[1], 0) ~= 0 end
        if not any then return NL("Nothing happens: every box under Where is off.") end
        local done, waiting = stats.converted or 0, stats.waiting or 0 -- those found on the disk are among them
        local text
        if waiting > 0 then
            text = string.format(NL("Improved surfaces on this map: %s. Their maps use %s MB. Still working on %s."),
                done, Megabytes(stats.mapBytes), waiting)
        elseif done > 0 then
            text = string.format(NL("Improved surfaces on this map: %s. Their maps use %s MB. Ready after %s seconds."),
                done, Megabytes(stats.mapBytes), string.format("%.1f", stats.mapSeconds or 0))
        else
            text = NL("No surface has needed it on this map so far.")
        end
        if (stats.failed or 0) > 0 then
            text = text .. "\n" .. string.format(NL("Pictures that could not be read: %s."), stats.failed)
        end
        return text
    end

    local function Build(panel)
        panel:ClearControls()
        local shows, greyed, boxes = {}, {}, {}
        local function Control(control)
            greyed[#greyed + 1] = control
            return control
        end
        local function Heading(text)
            local label = panel:Help(text)
            if label and label.SetFont then label:SetFont("DermaDefaultBold") end
        end

        panel:Help(NL("Gives the game's own textures relief, shine and metal, judged from each picture and its name. A Remix mod made for a texture always wins."))
        local status = panel:Help("")
        local master = panel:CheckBox(NL("Surface materials (PBR)"), "rtx_pbr")
        panel:ControlHelp(NL("Turns the whole feature on or off."))

        Heading(NL("Where"))
        for _, where in ipairs(WHERE) do
            local box = Control(panel:CheckBox(NL(where[3]), where[1]))
            boxes[#boxes + 1] = {box = box, kind = where[2], name = NL(where[3])}
            shows[where[1]] = function(value) box:SetChecked(value ~= 0) end
            panel:ControlHelp(NL(where[4]))
        end

        Heading(NL("Look"))
        for _, look in ipairs(LOOK) do
            local name, slider = look[1], Control(panel:NumSlider(NL(look[2]), nil, look[4], look[5], 0))
            shows[name] = function(value) slider:SetValue(math.floor(value * 100 + .5)) end
            shows[name](Value(name, 0))
            slider.OnValueChanged = function(_, value)
                RunConsoleCommand(name, tostring(math.floor(value + .5) / 100))
            end
            panel:ControlHelp(NL(look[3]))
        end
        local style = Control(panel:ComboBox(NL("Style")))
        if style.SetSortItems then style:SetSortItems(false) end
        style:AddChoice(NL("Subtle"), 0)
        style:AddChoice(NL("Vivid"), 1)
        style:AddChoice(NL("Aggressive"), 2)
        shows.rtx_pbr_style = function(value) style:ChooseOptionID(math.floor(value) + 1) end
        shows.rtx_pbr_style(Value("rtx_pbr_style", 1))
        style.OnSelect = function(_, _, _, value) RunConsoleCommand("rtx_pbr_style", tostring(value)) end
        panel:ControlHelp(NL("Vivid gives clear path-traced separation on weapons, clothes and walls."))
        local detail = Control(panel:ComboBox(NL("Detail")))
        if detail.SetSortItems then detail:SetSortItems(false) end
        detail:AddChoice(NL("Low"), 0)
        detail:AddChoice(NL("Standard"), 1)
        detail:AddChoice(NL("High"), 2)
        shows.rtx_pbr_detail = function(value) detail:ChooseOptionID(math.floor(value) + 1) end
        shows.rtx_pbr_detail(Value("rtx_pbr_detail", 1))
        detail.OnSelect = function(_, _, _, value) RunConsoleCommand("rtx_pbr_detail", tostring(value)) end
        panel:ControlHelp(NL("Higher is sharper and uses more video memory."))
        local gpuBox = Control(panel:CheckBox(NL("GPU AI engine (DINOv2 DirectML)"), "rtx_pbr_gpu"))
        shows.rtx_pbr_gpu = function(value) gpuBox:SetChecked(value ~= 0) end
        panel:ControlHelp(NL("Uses the cross-GPU DirectML DINOv2 engine for higher-accuracy materials and fine normals; releases VRAM when idle."))

        Heading(NL("Disk"))
        local limit = Control(panel:NumSlider(NL("Limit (MB, 0 = Auto)"), "rtx_pbr_disk", 0, 32768, 0))
        shows.rtx_pbr_disk = function(value) limit:SetValue(value) end
        local used = panel:Help("")
        local free = Control(panel:Button(NL("Delete what other maps left")))
        free.DoClick = function()
            local p = Module()
            if p and p.FreeSurfaces then p.FreeSurfaces() end
        end
        panel:ControlHelp(NL("Frees disk space. Another map makes its files again when you play it. Files of the older Map and prop PBR go as well."))

        Heading(NL("The surface you look at"))
        local take = Control(panel:Button(NL("Take what I am looking at")))
        panel:ControlHelp(NL("Aim at a surface or object first."))
        local materials = Control(panel:ComboBox(NL("Material")))
        local picture = vgui.Create("DImage", panel)
        picture:SetTall(128)
        picture:SetKeepAspect(true)
        picture:SetVisible(false)
        panel:AddItem(picture)
        local about = panel:Help("")
        local really = Control(panel:ComboBox(NL("It is really")))
        if really.SetSortItems then really:SetSortItems(false) end
        panel:ControlHelp(NL("Correct it here if it was taken for the wrong thing."))
        local editRegions = Control(panel:Button(NL("Edit sub-regions (UV / color)...")))
        panel:ControlHelp(NL("Mark individual UV islands or colors on this texture as chrome, gold, leather, emissive, or keep skin untouched."))

        local lookState = {material = nil, texture = nil, model = nil, filling = false}
        local image = {} -- which texture the picture shows
        local function Describe()
            local p = Module()
            if not lookState.material or not p or not p.LookSurface then return end
            local view = p.LookSurface(lookState.material) or {}
            lookState.texture = isstring(view.texture) and view.texture ~= "" and view.texture or nil
            lookState.model = isstring(view.model) and view.model ~= "" and view.model or nil
            local texture = lookState.texture
            local lines = {texture or lookState.material, NL(STATES[view.state] or STATES.unknown)}
            if texture and isstring(view.surface) and view.surface ~= "" then
                lines[#lines + 1] = string.format(NL("Taken for: %s"), NL(SURFACES[view.surface] or view.surface))
                if view.chosen then
                    lines[#lines + 1] = NL("Why: you chose it.")
                else
                    local because = NL(BECAUSE[view.because] or BECAUSE.nothing)
                    if isstring(view.word) and view.word ~= "" then because = because .. " (" .. view.word .. ")" end
                    lines[#lines + 1] = string.format(NL("Why: %s"), because)
                    lines[#lines + 1] = string.format(NL("How sure: %s%%"), math.floor((view.sure or 0) * 100 + .5))
                end
                if (view.regionRules or 0) > 0 then
                    lines[#lines + 1] = string.format(NL("Sub-region rules: %s"), view.regionRules)
                end
            end
            about:SetText(table.concat(lines, "\n"))
            if texture ~= image.shown then
                image.shown = texture
                picture:SetVisible(texture ~= nil)
                if texture then
                    picture:SetMaterial(CreateMaterial("rtx_pbr_look_" .. util.CRC(texture), "UnlitGeneric",
                        {["$basetexture"] = texture}))
                end
                panel:InvalidateLayout()
            end
            local key = (texture or "") .. "|" .. (view.chosen and view.surface or "")
            if really.rtxKey == key then return end
            really.rtxKey = key
            lookState.filling = true
            really:Clear()
            if texture then
                really:AddChoice(NL("Automatic"), "")
                local chosen = 1
                for i, name in ipairs(p.SurfaceNames and p.SurfaceNames() or {}) do
                    really:AddChoice(NL(SURFACES[name] or name), name)
                    if view.chosen and name == view.surface then chosen = i + 1 end
                end
                really:ChooseOptionID(chosen)
            end
            lookState.filling = false
        end
        materials.OnSelect = function(_, _, _, name)
            lookState.material = name
            Describe()
        end
        really.OnSelect = function(_, _, _, surface)
            local p = Module()
            if lookState.filling or not lookState.texture or not p or not p.ChooseSurface then return end
            p.ChooseSurface(lookState.texture, surface)
        end
        editRegions.DoClick = function()
            if RTXToPBR and RTXToPBR.OpenRegionEditor then
                RTXToPBR.OpenRegionEditor(lookState.material, lookState.model)
            end
        end
        take.DoClick = function()
            local names = RTXToPBR and RTXToPBR.LookedAt() or {}
            materials:Clear()
            lookState.material = nil
            for _, name in ipairs(names) do materials:AddChoice(name, name) end
            if #names > 0 then
                materials:ChooseOptionID(1)
            else
                picture:SetVisible(false)
                really:Clear()
                image.shown, lookState.texture, lookState.model, really.rtxKey = nil, nil, nil, nil
                about:SetText(NL("Nothing there to read. Aim at a wall or an object."))
            end
        end

        local defaults = Control(panel:Button(NL("Back to defaults")))
        defaults.DoClick = function()
            for _, setting in ipairs(RTXToPBR and RTXToPBR.Settings or {}) do
                RunConsoleCommand(setting[1], setting[2])
                if shows[setting[1]] then shows[setting[1]](tonumber(setting[2])) end
            end
        end

        local enabled
        local function Refresh()
            local on = Value("rtx_pbr", 0) ~= 0
            if on ~= enabled then
                enabled = on
                for _, control in ipairs(greyed) do
                    control:SetEnabled(on)
                    if control.SetAlpha then control:SetAlpha(on and 255 or 110) end
                end
            end
            local p = Module()
            local stats = p and p.SurfaceStats and p.SurfaceStats() or nil
            status:SetText(Status(stats))
            for _, entry in ipairs(boxes) do
                local count = stats and stats.kinds and stats.kinds[entry.kind] or 0
                local text = entry.name .. " (" .. count .. ")"
                if entry.text ~= text then
                    entry.text = text
                    entry.box:SetText(text)
                    if entry.box.SizeToContents then entry.box:SizeToContents() end
                end
            end
            local limitMb = math.floor(Value("rtx_pbr_disk", 4096))
            if limitMb <= 0 then
                used:SetText(string.format(NL("In use: %s MB (Auto limit)."), Megabytes(stats and stats.diskBytes)))
            else
                used:SetText(string.format(NL("In use: %s of %s MB."), Megabytes(stats and stats.diskBytes), limitMb))
            end
            Describe()
        end
        master.OnChange = function() timer.Simple(0, Refresh) end

        -- Only while the page is on screen: an invisible panel does not think.
        local nextRefresh = 0
        if not panel.RTXSurfaceThinkInstalled then
            panel.RTXSurfaceThinkInstalled = true
            panel.RTXSurfaceBaseThink = panel.Think
        end
        panel.Think = function(self)
            if self.RTXSurfaceBaseThink then self:RTXSurfaceBaseThink() end
            if RealTime() < nextRefresh then return end
            nextRefresh = RealTime() + .5
            Refresh()
        end
        Refresh()
    end

    hook.Add("PopulateToolMenu", "RTXOptionsClient_ToPBR", function()
        spawnmenu.AddToolMenuOption("Utilities", "RTX Remix", "RTX_Client_ToPBR", NL("Surface materials (PBR)"), "", "", Build)
    end)
end

-- Auto-Categorization Settings (Only show for 64-bit client)
if jit.arch == "x64" then
    hook.Add( "PopulateToolMenu", "RTXOptionsClient_AutoCategorization", function()
        spawnmenu.AddToolMenuOption( "Utilities", "RTX Remix", "RTX_Client_AutoCategorization", NL("Auto-Categorization"), "", "", function( panel )
            panel:ClearControls()

            -- Master toggle
            local masterCheckbox = panel:CheckBox(NL("Enable Auto-Categorization"), "rtx_auto_categorize")
            panel:ControlHelp(NL("Automatically categorizes textures for RTX Remix."))
            -- ADR 0213: the player's own choices in the Remix developer menu stay.
            panel:ControlHelp(NL("A texture you take out of a category in the Remix developer menu and save to rtx.conf is never put back in it."))

            -- Delay slider
            local delaySlider = panel:NumSlider(NL("Delay (seconds)"), "rtx_auto_categorize_delay", 0, 10, 1)
            panel:ControlHelp(NL("How long to wait after map load before scanning (allows BSP data to load)."))

            -- World geometry toggle (read by every scan since ADR 0213)
            local worldCheckbox = panel:CheckBox(NL("World Geometry"), "rtx_auto_categorize_world")
            panel:ControlHelp(NL("Categorizes the map's walls, floors, ceilings, displacements and static props as Decals for proper blending."))
            
            -- Particles toggle
            local particlesCheckbox = panel:CheckBox(NL("Particles"), "rtx_auto_categorize_particles")
            panel:ControlHelp(NL("Categorizes particle effects (smoke, fire, sparks, etc) as Particles."))
            
            -- Decals toggle
            local decalsCheckbox = panel:CheckBox(NL("Overlay Decals"), "rtx_auto_categorize_decals")
            panel:ControlHelp(NL("Categorizes materials with $decal parameter (posters, graffiti, bullet holes, etc) as Decals."))
            
            -- Emissive toggle
            local emissiveCheckbox = panel:CheckBox(NL("Legacy Emissive"), "rtx_auto_categorize_emissive")
            panel:ControlHelp(NL("Categorizes materials with $selfillum parameter as Legacy Emissive."))
            panel:ControlHelp(NL("Materials that use $selfillum incorrectly may be misclassified."))
            
            panel:Help(NL("Debug Options"))
            -- Debug output toggle
            panel:CheckBox(NL("Debug Output"), "rtx_debug_categorization")
            panel:ControlHelp(NL("Shows debug messages in console for categorization activity (useful for troubleshooting)."))
            
            panel:Help(NL("Manual Controls"))
            -- Manual trigger button
            local scanButton = panel:Button(NL("Scan Now"))
            scanButton.DoClick = function()
                RunConsoleCommand("rtx_smart_mark_world", "force")
            end
            panel:ControlHelp(NL("Manually parse BSP and categorize world textures, decals, and emissive materials."))
            
            -- Update sub-controls based on master toggle
            local function UpdateControls()
                local enabled = GetConVar("rtx_auto_categorize"):GetBool()
                if delaySlider then delaySlider:SetEnabled(enabled) end
                if worldCheckbox then worldCheckbox:SetEnabled(enabled) end
                if particlesCheckbox then particlesCheckbox:SetEnabled(enabled) end
                if decalsCheckbox then decalsCheckbox:SetEnabled(enabled) end
                if emissiveCheckbox then emissiveCheckbox:SetEnabled(enabled) end
            end
            
            -- Set initial state
            UpdateControls()
            
            -- Update when master checkbox changes
            if masterCheckbox then
                masterCheckbox.OnChange = function(self, value)
                    UpdateControls()
                end
            end
        end )
    end )
end
