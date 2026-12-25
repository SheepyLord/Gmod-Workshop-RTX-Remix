-- Native loader (ADR 0206): only in this machine's RTX starts, as the companion's first autorun says, or under the
-- verified multiplayer initializer; an off switch, a removed loader or files a loader left behind run none of this.
if not (NATIVELOADER_VERIFIED_MULTIPLAYER or NativeLoaderRTXStart and NativeLoaderRTXStart()) then return end
if not CLIENT then return end

local function engineLineMismatch(reason, name)
    local prefix = name .. ": engine line mismatch"
    -- Lua can prepend the calling source and line to a native error.
    if type(reason) ~= "string" then return false end
    local message = reason:match("^[^:\n]+:%d+: (.*)") or reason:match("^%a:[/\\][^:\n]+:%d+: (.*)") or reason
    return message:sub(1, #prefix) == prefix
end

local function loadNative(name, checkInstalled)
    local first, other = name, name .. "Main"
    if file.Exists("garrysmod/bin/win64/lua_shared.dll", "BASE_PATH") then first, other = other, first end
    if checkInstalled and not util.IsBinaryModuleInstalled(first) and not util.IsBinaryModuleInstalled(other) then
        return nil, "not installed"
    end
    local ok, reason = pcall(require, first)
    if ok then return first end
    if not engineLineMismatch(reason, name) then error(reason, 0) end
    ok, reason = pcall(require, other)
    if ok then return other end
    if engineLineMismatch(reason, name) then
        print("[gmRTX-cl] Both modules reported an engine line mismatch. Tried " .. first .. " then " .. other .. ".")
    end
    error(reason, 0)
end

-- The client autorun runs before either optional add-on. Publish the helper
-- only after this Lua state actually opened a fixes client.
RTXFixesLoadNative = nil
RTXFixesXNativeReady = false
local fixesName = loadNative("RTXFixesBinary", not game.SinglePlayer())
if not fixesName then
    print("[gmRTX-cl] RTX Fixes binary module not installed, skipping client side code load.")
    return
end
RTXFixesXNativeReady = fixesName == "RTXFixesBinary"
RTXFixesLoadNative = function(name)
    if name == "rtxwater" or name == "rtxdebug" then return loadNative(name, true) end
    error("Unknown RTX native module", 2)
end

-- NATIVELOADER-GETTEXTURE-RETRY (ADR 0332): with this module loaded under queued rendering, the engine's material
-- variable lookup can miss for one call while another thread searches the same name table (the module's own render
-- thread lookups no longer do, ADR 0331; a rarer remainder was measured in a map's first seconds), and
-- IMaterial:GetTexture then answers nil for a texture the material has. A menu opened then (the spawn menu paints
-- hundreds of skin parts a frame) raised lua/derma/derma_gwen.lua:14 "attempt to index local 'tex'". A nil is
-- asked again, at most twice; a material without that texture still answers nil, after three calls.
do
    local meta = type(FindMetaTable) == "function" and FindMetaTable("IMaterial")
    if type(meta) == "table" and type(meta.GetTexture) == "function" and not meta.NativeLoaderGetTexture then
        local getTexture = meta.GetTexture
        meta.NativeLoaderGetTexture = getTexture
        meta.GetTexture = function(material, name, ...)
            local texture = getTexture(material, name, ...)
            if texture ~= nil then return texture end
            texture = getTexture(material, name, ...)
            if texture ~= nil then return texture end
            return getTexture(material, name, ...)
        end
    end
end
-- END-NATIVELOADER-GETTEXTURE-RETRY

-- Tells the native loader's verified multiplayer initializer that normal loading already ran this
-- payload (a listen host, sv_allowcslua 1, a server shipping these add-ons), so it is not run twice.
if not NATIVELOADER_VERIFIED_MULTIPLAYER then NATIVELOADER_RTX_NORMAL_LOAD = true end

-- The fixes read the map through their own map interface, remixlua/rtx_map.lua (ADR 0390): NikNaks' public methods
-- when NikNaks is loaded (the player's subscription, or a server that sends it), otherwise the fixes' own reader in the
-- binary module (ADR 0388). The package carries no NikNaks (ADR 0389). rtx_map_source reader uses the reader even with
-- NikNaks loaded (for tests; from the next map).
local nikNaksError
-- A missing Lua module raises an engine error even inside pcall. Use the built-in reader when
-- the client has no NikNaks, whether this is an ordinary start or the verified multiplayer loader.
if NikNaks == nil and (file.Exists("includes/modules/niknaks.lua", "LUA")
        or file.Exists("includes/modules/niknaks/init.lua", "LUA")) then
    local loaded, reason = pcall(function() require("niknaks") end)
    if not loaded then nikNaksError = tostring(reason) end
end
include("remixlua/rtx_map.lua")
local mapSource = RTXMap and RTXMap.Start()
if mapSource == "reader" and nikNaksError then
    print("[gmRTX-cl] Reading the map with the RTX fixes' own reader: NikNaks did not load (" .. nikNaksError .. ").")
elseif mapSource == nil then
    print("[gmRTX-cl] The RTX fixes cannot read this map; their map features are off.")
end

-- The room of the map's 3D skybox stays out of the whole-map drawing (the native loader's ADR 0457). It hung in the sky
-- over gm_construct and kept the midday sun off the ground. The binary module finds the room in the map's file. Before
-- the map's first frame: Remix keeps what it has once seen. rtx_patch_hide_skybox_room 0 draws the room again.
if RTX_FindSkyboxRoom then
    local path = "maps/" .. game.GetMap() .. ".bsp"
    local handle, said = file.Open(path, "rb", "GAME"), "cannot open " .. path
    if handle then
        local ok, found, text = pcall(RTX_FindSkyboxRoom, handle:Size(), function(offset, length)
            handle:Seek(offset)
            return handle:Read(length)
        end)
        handle:Close()
        said = ok and text or found
    end
    print("[gmRTX-cl] " .. tostring(said))
end

-- Create debug ConVar here so it's available for DebugPrint
local cv_debug = CreateClientConVar("rtx_rt_debug", "0", true, false, "Enable debug messages for RT States")

-- Helper function for debug printing (moved up before sub-addon loading)
-- Made global so sub-addons can use it
function DebugPrint(message)
    if cv_debug:GetBool() then
        print(message)
    end
end

-- Master toggle for applying a preset of render cvars
local cv_custom_render = CreateClientConVar("rtx_custom_render", "0", true, false, "Toggle Remix custom render preset")

local function ApplyCustomRenderPreset(enable)
    -- r_drawworld and r_drawopaqueworld stay at 1 so the engine still collects
    -- surface data needed for overlay and decal rendering.  Shader_DrawChains is
    -- patched out instead to prevent double-drawing of world surface polygons.
    RunConsoleCommand("r_drawstaticprops", enable and "0" or "1")
    RunConsoleCommand("r_DrawDisp", enable and "0" or "1")
    RunConsoleCommand("r_DrawDetailProps", enable and "0" or "1")
    RunConsoleCommand("rtx_mwr_enable", enable and "1" or "0")
    RunConsoleCommand("rtx_spr_enable", enable and "1" or "0")
    RunConsoleCommand("rtx_dpr_enable", enable and "1" or "0")

    -- Patch out Shader_DrawChains so world surfaces aren't drawn by the engine,
    -- but overlays (OverlayMgr()->RenderOverlays) and decals (DecalSurfaceDraw)
    -- still render because they run after Shader_DrawChains in Shader_WorldEnd.
    -- RemixRenderCore owns the patch and only applies it once the custom world
    -- renderer has meshes to draw; until it has loaded, the engine draws the world.
    if RemixRenderCore and RemixRenderCore.SyncWorldDrawPatch then
        RemixRenderCore.SyncWorldDrawPatch()
    else
        RunConsoleCommand("rtx_patch_skip_world_draw", "0")
    end

    -- Engine patches: when custom rendering is on, only keep frustum culling + BSP culling patches
    -- When off, enable all patches since engine rendering needs them for RTX
    RunConsoleCommand("rtx_patch_frustumcull_engine", "1")
    RunConsoleCommand("rtx_patch_cullnode", "1")
    RunConsoleCommand("rtx_patch_brush_backfaces", enable and "0" or "1")
    RunConsoleCommand("rtx_patch_world_backfaces1", enable and "0" or "1")
    RunConsoleCommand("rtx_patch_world_backfaces2", enable and "0" or "1")
    RunConsoleCommand("rtx_patch_frustumcull_client", enable and "0" or "1")
    RunConsoleCommand("rtx_patch_forcenovis", enable and "0" or "1")
end

cvars.AddChangeCallback("rtx_custom_render", function(name, oldValue, newValue)
    local enable = tonumber(newValue) == 1
    ApplyCustomRenderPreset(enable)
end, "gmrtx_custom_render_preset_cb")

-- Apply initial state on load
ApplyCustomRenderPreset(cv_custom_render:GetBool())

local function LoadSubAddons()
    local foldersToLoad = {}
    
    -- Always load shared files first
    table.insert(foldersToLoad, "remixlua/sh/")
    
    -- Load client files when on client
    if CLIENT then
        table.insert(foldersToLoad, "remixlua/cl/")
        table.insert(foldersToLoad, "remixlua/cl/remixapi/")
        table.insert(foldersToLoad, "remixlua/cl/remixapi/wrappers/")
        table.insert(foldersToLoad, "remixlua/cl/customrender/")
    end
    
    -- Load server files when on server
    if SERVER then
        table.insert(foldersToLoad, "remixlua/sv/")
    end
    
    for _, folder in ipairs(foldersToLoad) do
        local files, _ = file.Find(folder .. "*.lua", "LUA")
        
        if files then
            DebugPrint("[gmRTX] Found " .. #files .. " files in " .. folder)
            
            for _, fileName in ipairs(files) do
                local filePath = folder .. fileName
                local success, err = pcall(include, filePath)

                if not success then
                    -- Always visible: a feature that failed to load is otherwise silently missing.
                    ErrorNoHalt("[gmRTX] Failed to load sub-addon " .. filePath .. ": " .. tostring(err) .. "\n")
                else
                    DebugPrint("[gmRTX] Successfully loaded sub-addon: " .. filePath)
                end
            end
        else
            DebugPrint("[gmRTX] No files found in " .. folder)
        end
    end
end

-- Sync engine patches with ConVar values periodically // Kinda cursed but it works :3 
local lastPatchSync = 0
hook.Add("Think", "RemixPatchSync", function()
    if not RTX_SyncPatches then return end
    local now = SysTime()
    if now - lastPatchSync > 0.5 then
        RTX_SyncPatches()
        lastPatchSync = now
    end
end)

local HL2RTX_MOUNT_MARKER = ".rtxlauncher-hl2rtx-overlay.json"
local hl2RTXMounted = file.Exists(HL2RTX_MOUNT_MARKER, "GAME")

-- stupidly cursed way to persist hw skin convar
local function PersistBinaryConVar(name, default, forcedValue)
    local saved = cookie.GetString(name, default)
    local desiredValue = forcedValue or saved

    RunConsoleCommand(name, desiredValue)
    cvars.AddChangeCallback(name, function(_, _, newValue)
        if forcedValue then
            if newValue ~= forcedValue then
                RunConsoleCommand(name, forcedValue)
            end
            return
        end

        cookie.Set(name, newValue)
    end, "persist_" .. name)
    return desiredValue
end

local desiredForceHardwareSkinning = PersistBinaryConVar(
    "r_forcehwskin",
    "0",
    hl2RTXMounted and "1" or nil
)

local function ReloadModelsAfterHardwareSkinningSetting(attempt)
    -- The verified multiplayer initializer runs after the world is active. Discarding
    -- hardware meshes here invalidates static-prop draw data already held by Source.
    -- Keep existing meshes alive; the installed VTX hooks handle subsequent loads.
    if NATIVELOADER_VERIFIED_MULTIPLAYER then return end
    local convar = GetConVar("r_forcehwskin")
    if convar and convar:GetString() == desiredForceHardwareSkinning then
        if RTX_ReloadModelsAfterHardwareSkinningSettings then
            RTX_ReloadModelsAfterHardwareSkinningSettings()
        end
        return
    end

    if attempt < 60 then
        timer.Simple(0, function()
            ReloadModelsAfterHardwareSkinningSetting(attempt + 1)
        end)
    else
        ErrorNoHalt("[gmRTX - Hardware Skinning] Timed out restoring r_forcehwskin before model reload\n")
    end
end

timer.Simple(0, function()
    ReloadModelsAfterHardwareSkinningSetting(1)
end)

-- The engine can still have model VTX jobs queued when the client module and
-- this autorun file first load. Those jobs may repopulate MDLCache with DX90
-- topology after the initial flush. Run one final hardware-data-only flush
-- once map initialization and its preload batch have completed.
--
-- The world is drawn by then. With queued rendering (mat_queue_mode 2, what
-- gmod_mcore_test 1 picks) the material system's own thread may be drawing the
-- very meshes the flush discards: about half of the native loader's PoC starts
-- crashed there in studiorender, "[HWSkin] CRASH in DrawGroupHWSkin" logged
-- during the flush (review R4, 2026-10-31). So queued rendering is switched off
-- for the flush (leaving that mode, the material system waits for its thread at
-- the next frame) and the player's value is put back after it. If the switch
-- does not take, the flush is skipped rather than raced.
local FINAL_RELOAD_FRAMES = 4

local function FinalModelReload()
    if not RTX_ReloadModelsAfterHardwareSkinningSettings then return end
    local queue = GetConVar("mat_queue_mode")
    local previous = queue and queue:GetString()
    if not previous or previous == "0" then
        RTX_ReloadModelsAfterHardwareSkinningSettings()
        return
    end

    RunConsoleCommand("mat_queue_mode", "0")
    local flushAt = FrameNumber() + FINAL_RELOAD_FRAMES
    hook.Add("Think", "RTXHardwareSkinning_FinalModelReload", function()
        if FrameNumber() < flushAt then return end
        hook.Remove("Think", "RTXHardwareSkinning_FinalModelReload")
        if queue:GetString() == "0" then
            RTX_ReloadModelsAfterHardwareSkinningSettings()
        else
            print("[gmRTX - Hardware Skinning] Queued rendering stayed on; the final model reload was skipped")
        end
        RunConsoleCommand("mat_queue_mode", previous)
    end)
end

hook.Add("InitPostEntity", "RTXHardwareSkinning_FinalModelReload", function()
    if NATIVELOADER_VERIFIED_MULTIPLAYER then return end
    timer.Simple(1, FinalModelReload)
end)

-- Load all sub-addons
LoadSubAddons()

-- Run before Garry's Mod tears down the client Lua state and unloads the binary
-- module. A VClient LevelShutdown hook is too late because the module is already
-- gone by then.
hook.Add("ShutDown", "RTXTextureCleanup_MapExit", function()
    if not RTX_CleanupMapTextures then
        return
    end

    -- Native loader (ADR 0262): the cleanup itself has the engine guard run the queued render calls first (any
    -- material setter queued before it would otherwise run on a destroyed variable), whoever calls it, and returns
    -- false with one console line when it could not.
    local ok, queued = pcall(RTX_CleanupMapTextures)
    if not ok then
        ErrorNoHalt("[RTX Texture Cleanup] Map-exit cleanup failed: " .. tostring(queued) .. "\n")
    elseif queued then
        print("[RTX Texture Cleanup] Map-exit renderer purge queued")
    end
end)

local patcherOk, patcherErr = pcall(include, "patcher/cl_init.lua")
if not patcherOk then
    ErrorNoHalt("[gmRTX] Failed to load runtime patcher: " .. tostring(patcherErr) .. "\n")
end
