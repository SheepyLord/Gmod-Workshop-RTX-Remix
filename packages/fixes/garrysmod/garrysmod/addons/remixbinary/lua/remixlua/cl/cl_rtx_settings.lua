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

-- ToPBR Conversion Settings (Only show for 64-bit client)
if jit.arch == "x64" then
    hook.Add( "PopulateToolMenu", "RTXOptionsClient_ToPBR", function()
        -- Issue 6 (ADR 0212): what ToPBR does, next to Imported game PBR. Its metallic switch is gone from the page:
        -- since R11 darkness never makes a material metal, so rtx_topbr_metallic changes nothing.
        -- The user's request of 2026-11-16 (ADR 0229): ToPBR is marked experimental in the menu, and what it converts
        -- is a choice that starts at the map's own surfaces (rtx_topbr_scope, read by the native converter).
        spawnmenu.AddToolMenuOption( "Utilities", "RTX Remix", "RTX_Client_ToPBR", NL("Map and prop PBR (ToPBR, experimental)"), "", "", function( panel )
            panel:ClearControls()
            local experimental = panel:Help(NL("Experimental feature."))
            if experimental and experimental.SetTextColor then experimental:SetTextColor(Color(230, 140, 30)) end
            -- Master toggle
            local enabledCheckbox = panel:CheckBox(NL("Enable ToPBR (experimental)"), "rtx_topbr_enabled")
            panel:ControlHelp(NL("Builds PBR materials from what Source materials already have: bump and normal maps, Phong and envmap masks, and community PBR shaders."))
            panel:ControlHelp(NL("Off by default. A real PBR mod for a texture always wins over it. Imported characters use Imported game PBR instead."))
            panel:ControlHelp(NL("Conversion is experimental and cannot reproduce every material exactly."))
            panel:ControlHelp(NL("It writes textures into rtx-remix/mods/~gmod_topbr, which takes disk space and video memory. Materials appear a few seconds after they are first drawn."))

            -- What it converts
            local range = panel:ComboBox(NL("Apply to"))
            if range then
                if range.SetSortItems then range:SetSortItems(false) end
                range:AddChoice(NL("The map's own surfaces (default)"), 0)
                range:AddChoice(NL("The map's surfaces and props"), 1)
                range:AddChoice(NL("Everything ToPBR can convert"), 2)
                local scope = GetConVar("rtx_topbr_scope")
                local current = scope and scope:GetInt() or 0
                range:ChooseOptionID((current == 1 or current == 2) and current + 1 or 1)
                range.OnSelect = function(_, _, _, value)
                    RunConsoleCommand("rtx_topbr_scope", tostring(value or 0))
                end
            end
            panel:ControlHelp(NL("By default only the map's own surfaces are converted: walls, floors, ceilings, displacements and brush entities. Props, weapons, characters and effects keep their materials unless you widen the range."))
            panel:ControlHelp(NL("A narrower range removes what a wider one converted."))

            -- Debug output toggle
            panel:CheckBox(NL("Debug Output"), "rtx_topbr_debug")
            panel:ControlHelp(NL("Shows debug messages in console for troubleshooting."))

            -- Clear cache button
            local clearButton = panel:Button(NL("Clear Cache"))
            clearButton.DoClick = function()
                RunConsoleCommand("rtx_topbr_clear")
            end
            panel:ControlHelp(NL("Clear the conversion cache (useful after changing settings)."))

            -- Update controls based on enabled state
            local function UpdateControls()
                local enabled = GetConVar("rtx_topbr_enabled"):GetBool()
                if clearButton then clearButton:SetEnabled(enabled) end
            end

            -- Set initial state
            UpdateControls()

            -- Update when master checkbox changes
            if enabledCheckbox then
                enabledCheckbox.OnChange = function(self, value)
                    UpdateControls()
                end
            end
        end )
    end )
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
