--[[
================================================================================
    RTX Material Processing Pipeline - Lua/C++ Hybrid
    
    This pipeline processes materials through two phases:
    
    PHASE 1 - LUA FIXERS (run on InitPostEntity and new entities):
    ==============================================================
    These modify Source Engine IMaterial properties BEFORE D3D9 sees them:
    - RTXFixPBR.ProcessMaterial()        → Fix ExoPBR/GPBR materials
    - RTXFixRefract.ProcessMaterial()    → Fix Refract shader materials
    - RTXRemoveDetail.ProcessMaterial()  → Remove detail textures
    - RTXFixSolidColor.ProcessMaterial() → Fix solid-color texture hash collisions
                                           (uses C++ HashCollisionFixer for detection)
    
    PHASE 2 - C++ PIPELINE (runs every frame via Think hook):
    =========================================================
    Processes textures AFTER D3D9 captures them:
    1. ShaderFixes        → Handle Refract shaders, proxies
    2. HashCollisionFixer → Detect solid-color textures (API for Lua fixer)
    3. AutoCategorisation → Classify particles, decals, emissive
    4. ToPBR              → VTF→DDS, PBR extraction, USDA output
    
    FLOW:
    =====
    InitPostEntity / Entity spawned:
      └── Lua discovers materials from entities/world
          └── Lua fixers run (RTXFixPBR, RTXFixRefract, RTXRemoveDetail, RTXFixSolidColor)
    
    D3D9 Hook detects texture:
      └── Pipeline::OnNewMaterialDetected() adds to pending queue (C++)
    
    Every frame (Think hook):
      └── MaterialPipeline.ProcessPendingMaterials() (C++)
          └── Runs C++ stages asynchronously
    
    AUTHORS: RTX Remix GMod Team
    VERSION: 4.1 - Lua/C++ Hybrid Pipeline with Solid Color Hash Collision Fixer
================================================================================
]]--

if not CLIENT then return end
if not (jit.arch == "x64") then return end

-- =============================================================================
-- GLOBAL PIPELINE MODULE
-- =============================================================================

RTXMaterialPipeline = RTXMaterialPipeline or {}

-- =============================================================================
-- CONVARS
-- =============================================================================

CreateClientConVar("rtx_mat_enabled", "1", true, false, 
    "Enable/disable the material processing pipeline")

CreateClientConVar("rtx_mat_debug", "0", true, false, 
    "Enable debug output for material pipeline")

-- =============================================================================
-- INTERNAL STATE
-- =============================================================================

local State = {
    initialized = false,
    thinkHookActive = false,
    lastProcessTime = 0,
    luaProcessedMaterials = {},  -- Track which materials Lua fixers have processed
    luaFixersRun = false,
    -- Batched processing state to avoid freeze
    pendingLuaMaterials = {},
    luaBatchProcessing = false,
    luaBatchIndex = 1
}

-- =============================================================================
-- UTILITY FUNCTIONS
-- =============================================================================

local function DebugPrint(...)
    if GetConVar("rtx_mat_debug"):GetBool() then
        MsgC(Color(100, 200, 255), "[RTX Pipeline] ", Color(255, 255, 255), ...)
        MsgC(Color(255, 255, 255), "\n")
    end
end

local function InfoPrint(...)
    MsgC(Color(100, 255, 150), "[RTX Pipeline] ", Color(255, 255, 255), ...)
    MsgC(Color(255, 255, 255), "\n")
end

-- =============================================================================
-- LUA FIXERS - Run on materials BEFORE D3D9 sees them
-- =============================================================================

-- Process a single material through all Lua fixers
local function RunLuaFixers(matName)
    if not matName or matName == "" then return end
    if State.luaProcessedMaterials[matName] then return end
    
    State.luaProcessedMaterials[matName] = true
    
    local debug = GetConVar("rtx_mat_debug"):GetBool()
    
    -- Stage 0a: PBR Material Fixer (ExoPBR/GPBR)
    if RTXFixPBR and RTXFixPBR.IsEnabled and RTXFixPBR.IsEnabled() then
        local fixed = RTXFixPBR.ProcessMaterial(matName)
        if fixed and debug then
            DebugPrint("Lua Stage 0a FIXED (PBR): ", matName)
        end
    end
    
    -- Stage 0b: Refract Material Fixer
    if RTXFixRefract and RTXFixRefract.IsEnabled and RTXFixRefract.IsEnabled() then
        local fixed = RTXFixRefract.ProcessMaterial(matName)
        if fixed and debug then
            DebugPrint("Lua Stage 0b FIXED (Refract): ", matName)
        end
    end
    
    -- Stage 0c: Detail Texture Remover
    if RTXRemoveDetail and RTXRemoveDetail.IsEnabled and RTXRemoveDetail.IsEnabled() then
        local fixed = RTXRemoveDetail.ProcessMaterial(matName)
        if fixed and debug then
            DebugPrint("Lua Stage 0c FIXED (Detail): ", matName)
        end
    end
    
    -- Stage 0d: Solid Color Hash Collision Fixer
    if RTXFixSolidColor and RTXFixSolidColor.IsEnabled and RTXFixSolidColor.IsEnabled() then
        local fixed = RTXFixSolidColor.ProcessMaterial(matName)
        if fixed and debug then
            DebugPrint("Lua Stage 0d FIXED (SolidColor): ", matName)
        end
    end
end

-- Get all materials from an entity
local function GetEntityMaterials(ent)
    if not IsValid(ent) then return {} end
    
    local materials = {}
    
    -- Get materials from the entity's model
    local modelMats = ent:GetMaterials()
    if modelMats then
        for _, matName in ipairs(modelMats) do
            if matName and matName ~= "" then
                materials[matName] = true
            end
        end
    end
    
    -- Get sub-materials
    for i = 0, 31 do
        local subMat = ent:GetSubMaterial(i)
        if subMat and subMat ~= "" then
            materials[subMat] = true
        end
    end
    
    return materials
end

-- Process all materials of new entities through Lua fixers, at the end of a frame. Asking the game for a
-- material waits until its render thread has done all it has: 15 ms and more in the middle of a frame,
-- while at its end the game waits for that anyway. A character can bring a hundred materials at once:
-- a frame bears a millisecond of them, the next ones the rest.
local ENTITY_SHARE = 0.001
local waitingEntities, waitingMaterials, nextWaiting = {}, {}, 1

local function ProcessWaitingMaterials()
    if waitingEntities[1] then
        for _, ent in ipairs(waitingEntities) do
            for matName, _ in pairs(GetEntityMaterials(ent)) do
                if not State.luaProcessedMaterials[matName] then
                    waitingMaterials[#waitingMaterials + 1] = matName
                end
            end
        end
        waitingEntities = {}
    end
    if not waitingMaterials[1] then return end
    local ends -- counted from after the first one, which may have waited
    while waitingMaterials[nextWaiting] do
        RunLuaFixers(waitingMaterials[nextWaiting])
        nextWaiting = nextWaiting + 1
        ends = ends or SysTime() + ENTITY_SHARE
        if waitingMaterials[nextWaiting] and SysTime() >= ends then return end
    end
    waitingMaterials, nextWaiting = {}, 1
end

-- Materials of a model, read from the .mdl header: its texture names and $cdmaterials
-- folders. RTXMap.ModelMaterials builds every mesh of the model (util.GetModelMeshes) to
-- find them; called once per static prop, that froze maps with thousands of props
-- (gm_br_pitfalls: 3250 props, several minutes) until Windows closed the game.
local modelMaterialCache = {}

local function ReadCString(f, offset, size)
    if type(offset) ~= "number" or offset < 0 or offset >= size then return "" end
    f:Seek(offset)
    local s = f:Read(math.min(256, size - offset)) or ""
    local z = string.find(s, "\0", 1, true)
    return z and string.sub(s, 1, z - 1) or s
end

local function GetModelMaterialNames(modelPath)
    local key = string.lower(modelPath or "")
    if key == "" then return {} end
    local cached = modelMaterialCache[key]
    if cached then return cached end

    local names = {}
    modelMaterialCache[key] = names
    local f = file.Open(key, "rb", "GAME")
    if not f then return names end
    local size = f:Size()
    if type(size) ~= "number" or size < 220 then
        f:Close()
        return names
    end
    if f:Read(4) ~= "IDST" then
        f:Close()
        return names
    end
    f:Seek(204)
    local numTex, texIndex, numCd, cdIndex = f:ReadLong(), f:ReadLong(), f:ReadLong(), f:ReadLong()
    if type(numTex) ~= "number" or type(texIndex) ~= "number"
        or type(numCd) ~= "number" or type(cdIndex) ~= "number"
        or numTex < 0 or numTex > 1024 or numCd < 0 or numCd > 64
        or texIndex < 0 or cdIndex < 0
        or texIndex + numTex * 64 > size or cdIndex + numCd * 4 > size then
        f:Close()
        return names
    end

    local folders = {}
    for i = 0, numCd - 1 do
        f:Seek(cdIndex + i * 4)
        local folderOffset = f:ReadLong()
        if type(folderOffset) == "number" then
            local folder = string.lower(string.gsub(ReadCString(f, folderOffset, size), "\\", "/"))
            if folder ~= "" and string.sub(folder, -1) ~= "/" then folder = folder .. "/" end
            folders[#folders + 1] = folder
        end
    end
    if #folders == 0 then folders[1] = "" end

    for i = 0, numTex - 1 do
        local base = texIndex + i * 64
        f:Seek(base)
        local nameOffset = f:ReadLong()
        if type(nameOffset) == "number" then
            local texture = string.lower(string.gsub(ReadCString(f, base + nameOffset, size), "\\", "/"))
            -- the engine takes the first folder that has the material
            if texture ~= "" then
                for _, folder in ipairs(folders) do
                    local name = folder .. texture
                    local material = Material(name)
                    if material and not material:IsError() then
                        names[#names + 1] = name
                        break
                    end
                end
            end
        end
    end
    f:Close()
    return names
end
-- ToPBR's range (ADR 0229) names a prop model's materials the same way.
RTXMaterialPipeline.ModelMaterialNames = GetModelMaterialNames

-- World and static prop materials of the current map. The BSP texture list already
-- holds every texture its faces use, so the faces themselves are not walked.
local function CollectBSPMaterials(add)
    local world = game.GetWorld()
    if IsValid(world) then
        for _, matName in ipairs(world:GetMaterials() or {}) do
            add(matName)
        end
    end

    if not (RTXMap and RTXMap.Ready()) then return end

    for _, texture in ipairs(RTXMap.MaterialNames()) do
        add(texture)
    end

    for _, modelPath in ipairs(RTXMap.StaticPropModels()) do
        for _, matName in ipairs(GetModelMaterialNames(modelPath)) do
            add(matName)
        end
    end
end

-- Process all existing entities - returns list of materials
local function CollectAllMaterials()
    local materials = {}
    local function add(matName)
        if matName and matName ~= "" then
            materials[matName] = true
        end
    end

    CollectBSPMaterials(add)

    -- Collect from all entities
    for _, ent in ipairs(ents.GetAll()) do
        if IsValid(ent) then
            for _, matName in ipairs(ent:GetMaterials() or {}) do
                add(matName)
            end
            for i = 0, 31 do
                add(ent:GetSubMaterial(i))
            end
        end
    end

    -- Convert to indexed table
    local result = {}
    for matName, _ in pairs(materials) do
        table.insert(result, matName)
    end

    return result
end

-- Batch size for processing (materials per frame)
local LUA_BATCH_SIZE = 50

-- Process one batch of Lua fixers (called from Think hook)
local function ProcessLuaFixersBatch()
    if not State.luaBatchProcessing then return false end
    if #State.pendingLuaMaterials == 0 then
        State.luaBatchProcessing = false
        return false
    end
    
    local startIdx = State.luaBatchIndex
    local endIdx = math.min(startIdx + LUA_BATCH_SIZE - 1, #State.pendingLuaMaterials)
    
    for i = startIdx, endIdx do
        local matName = State.pendingLuaMaterials[i]
        if matName then
            RunLuaFixers(matName)
        end
    end
    
    State.luaBatchIndex = endIdx + 1
    
    -- Check if we're done
    if State.luaBatchIndex > #State.pendingLuaMaterials then
        local count = table.Count(State.luaProcessedMaterials)
        InfoPrint(string.format("Lua fixers completed: %d materials processed", count))
        State.luaBatchProcessing = false
        State.luaFixersRun = true
        State.pendingLuaMaterials = {}
        return false
    end
    
    return true  -- Still processing
end

-- Start running Lua fixers in batches (non-blocking)
function RTXMaterialPipeline.RunLuaFixers()
    if State.luaBatchProcessing then
        InfoPrint("Lua fixers already running...")
        return
    end
    
    InfoPrint("Collecting materials for Lua fixers...")
    
    -- Collect all materials
    State.pendingLuaMaterials = CollectAllMaterials()
    State.luaBatchIndex = 1
    State.luaBatchProcessing = true
    
    InfoPrint(string.format("Starting batched Lua fixers on %d materials (%d per frame)...", 
        #State.pendingLuaMaterials, LUA_BATCH_SIZE))
end

-- Synchronous version for manual command (processes all at once)
function RTXMaterialPipeline.RunLuaFixersSync()
    InfoPrint("Running Lua fixers synchronously on all materials...")
    
    local startTime = SysTime()
    local materials = CollectAllMaterials()
    
    for _, matName in ipairs(materials) do
        RunLuaFixers(matName)
    end
    
    local elapsed = SysTime() - startTime
    local count = table.Count(State.luaProcessedMaterials)
    
    InfoPrint(string.format("Lua fixers processed %d materials in %.2fms", count, elapsed * 1000))
    State.luaFixersRun = true
end

-- =============================================================================
-- MAIN THINK HOOK - Process pending materials from C++ queue
-- =============================================================================

local function OnThink()
    -- Check if pipeline is enabled
    if not GetConVar("rtx_mat_enabled"):GetBool() then
        return
    end
    
    -- First, process any pending Lua fixers in batches (non-blocking)
    if State.luaBatchProcessing then
        ProcessLuaFixersBatch()
    end
    
    -- Check if C++ MaterialPipeline is available
    if not MaterialPipeline or not MaterialPipeline.ProcessPendingMaterials then
        return
    end
    
    -- Process any materials that were detected by D3D9 hooks
    -- This calls Pipeline::ProcessPendingMaterials() in C++ which:
    -- 1. Takes materials from the pending queue
    -- 2. Runs them through all 4 C++ pipeline stages
    -- 3. Returns count of processed materials
    local processed = MaterialPipeline.ProcessPendingMaterials()
    
    if processed > 0 then
        DebugPrint("Processed ", processed, " materials through C++ pipeline")
    end
end

-- =============================================================================
-- PUBLIC API
-- =============================================================================

-- Get stats from C++ pipeline
function RTXMaterialPipeline.GetStats()
    if MaterialPipeline and MaterialPipeline.GetStats then
        return MaterialPipeline.GetStats()
    end
    return {}
end

-- Process a single material through both Lua fixers and C++ pipeline
function RTXMaterialPipeline.ProcessMaterial(materialName)
    -- First run Lua fixers
    RunLuaFixers(materialName)
    
    -- Then process through C++ pipeline
    if MaterialPipeline and MaterialPipeline.ProcessMaterial then
        return MaterialPipeline.ProcessMaterial(materialName)
    end
    return false
end

-- Process all tracked materials through the C++ pipeline
function RTXMaterialPipeline.ProcessAllMaterials()
    if MaterialPipeline and MaterialPipeline.ProcessAllMaterials then
        return MaterialPipeline.ProcessAllMaterials()
    end
    return 0
end

-- Clear the cache
function RTXMaterialPipeline.ClearCache()
    State.luaProcessedMaterials = {}
    
    -- Clear Lua fixer caches
    if RTXFixPBR and RTXFixPBR.ClearCache then RTXFixPBR.ClearCache() end
    if RTXFixRefract and RTXFixRefract.ClearCache then RTXFixRefract.ClearCache() end
    if RTXRemoveDetail and RTXRemoveDetail.ClearCache then RTXRemoveDetail.ClearCache() end
    if RTXFixSolidColor and RTXFixSolidColor.ClearCache then RTXFixSolidColor.ClearCache() end
    
    -- Clear C++ cache
    if MaterialPipeline and MaterialPipeline.ClearCache then
        MaterialPipeline.ClearCache()
    end
end

-- Set debug output
function RTXMaterialPipeline.SetDebug(enabled)
    if MaterialPipeline and MaterialPipeline.SetDebugOutput then
        MaterialPipeline.SetDebugOutput(enabled)
    end
end

-- Check if C++ pipeline is available
function RTXMaterialPipeline.IsAvailable()
    return MaterialPipeline ~= nil and MaterialPipeline.ProcessPendingMaterials ~= nil
end

-- Get Lua fixer stats
function RTXMaterialPipeline.GetLuaStats()
    local stats = {
        luaProcessed = table.Count(State.luaProcessedMaterials),
        pbrFixed = 0,
        refractFixed = 0,
        detailRemoved = 0,
        solidColorFixed = 0
    }
    
    if RTXFixPBR and RTXFixPBR.GetStats then
        local s = RTXFixPBR.GetStats()
        stats.pbrFixed = s.fixed or 0
    end
    
    if RTXFixRefract and RTXFixRefract.GetStats then
        local s = RTXFixRefract.GetStats()
        stats.refractFixed = s.fixed or 0
    end
    
    if RTXRemoveDetail and RTXRemoveDetail.GetStats then
        local s = RTXRemoveDetail.GetStats()
        stats.detailRemoved = s.removed or 0
    end
    
    if RTXFixSolidColor and RTXFixSolidColor.GetStats then
        local s = RTXFixSolidColor.GetStats()
        stats.solidColorFixed = s.fixed or 0
    end
    
    return stats
end

-- =============================================================================
-- INITIALIZATION
-- =============================================================================

local function Initialize()
    if State.initialized then return end
    
    -- Add Think hook to process pending materials every frame
    hook.Add("Think", "RTXMaterialPipeline_ProcessQueue", OnThink)
    State.thinkHookActive = true
    State.initialized = true
    
    -- Check if C++ pipeline is available
    if RTXMaterialPipeline.IsAvailable() then
        InfoPrint("C++ MaterialPipeline connected - processing enabled")
        
        -- Sync debug setting
        if GetConVar("rtx_mat_debug"):GetBool() then
            RTXMaterialPipeline.SetDebug(true)
        end
        
        -- Sync ToPBR settings from convars
        local processor = MaterialPipeline and MaterialPipeline.ToPBR
        if processor then
            if processor.SetMetallicGeneration then
                local metallic = GetConVar("rtx_topbr_metallic")
                if metallic then
                    processor.SetMetallicGeneration(metallic:GetBool())
                end
            end
            if processor.SetAutoDiscover then
                local autodiscover = GetConVar("rtx_topbr_autodiscover")
                if autodiscover then
                    processor.SetAutoDiscover(autodiscover:GetBool())
                end
            end
            if processor.SetParseCommentedProperties then
                local parseCommented = GetConVar("rtx_topbr_parse_commented_properties")
                if parseCommented then
                    processor.SetParseCommentedProperties(parseCommented:GetBool())
                end
            end
            if processor.SetDebugOutput then
                local debug = GetConVar("rtx_topbr_debug")
                if debug then
                    processor.SetDebugOutput(debug:GetBool())
                end
            end
            DebugPrint("ToPBR settings synced from convars")
        end
    else
        InfoPrint("Waiting for C++ MaterialPipeline binary module...")
    end
    
    -- Run Lua fixers on existing materials (deferred to not block)
    timer.Simple(0.1, function()
        RTXMaterialPipeline.RunLuaFixers()
    end)
end

-- =============================================================================
-- CONSOLE COMMANDS
-- =============================================================================

concommand.Add("rtx_mat_status", function()
    local available = RTXMaterialPipeline.IsAvailable()
    print("\n=== RTX Material Pipeline Status ===")
    print("C++ Pipeline Available: " .. (available and "YES" or "NO"))
    
    if available then
        local stats = RTXMaterialPipeline.GetStats()
        print("Materials Tracked: " .. (stats.materialsTracked or 0))
        print("Materials Processed: " .. (stats.materialsProcessed or 0))
        print("Materials Queued: " .. (stats.materialsQueued or 0))
        print("Textures Converted: " .. (stats.texturesConverted or 0))
        print("Failed Conversions: " .. (stats.failedConversions or 0))
    end
    
    local luaStats = RTXMaterialPipeline.GetLuaStats()
    print("\n--- Lua Fixers ---")
    if State.luaBatchProcessing then
        local progress = State.luaBatchIndex / math.max(1, #State.pendingLuaMaterials) * 100
        print(string.format("Lua Fixers: PROCESSING... (%d/%d = %.0f%%)", 
            State.luaBatchIndex, #State.pendingLuaMaterials, progress))
    else
        print("Lua Fixers: " .. (State.luaFixersRun and "Complete" or "Not started"))
    end
    print("Lua Processed: " .. luaStats.luaProcessed)
    print("PBR Fixed: " .. luaStats.pbrFixed)
    print("Refract Fixed: " .. luaStats.refractFixed)
    print("Detail Removed: " .. luaStats.detailRemoved)
    print("Solid Color Fixed: " .. luaStats.solidColorFixed)
    print("=====================================\n")
end, nil, "Show material pipeline status")

concommand.Add("rtx_mat_process_all", function()
    -- First run Lua fixers synchronously (user requested, so blocking is OK)
    RTXMaterialPipeline.RunLuaFixersSync()
    
    -- Then process through C++ pipeline
    if not RTXMaterialPipeline.IsAvailable() then
        print("[RTX Pipeline] C++ MaterialPipeline not available")
        return
    end
    
    print("[RTX Pipeline] Processing all tracked materials through C++...")
    local count = RTXMaterialPipeline.ProcessAllMaterials()
    print("[RTX Pipeline] Processed " .. count .. " materials")
end, nil, "Process all tracked materials through the pipeline")

concommand.Add("rtx_mat_run_lua_fixers", function()
    -- Use sync version for manual command
    RTXMaterialPipeline.RunLuaFixersSync()
end, nil, "Run Lua material fixers on all materials (synchronous)")

concommand.Add("rtx_mat_clear", function()
    RTXMaterialPipeline.ClearCache()
    print("[RTX Pipeline] All caches cleared")
end, nil, "Clear the material pipeline cache")

-- =============================================================================
-- HOOKS
-- =============================================================================

-- Initialize when client connects
hook.Add("InitPostEntity", "RTXMaterialPipeline_Init", function()
    -- Small delay to ensure C++ module is loaded
    timer.Simple(0.5, Initialize)
end)

-- Re-initialize on map cleanup
hook.Add("PostCleanupMap", "RTXMaterialPipeline_Reinit", function()
    State.initialized = false
    State.luaProcessedMaterials = {}
    State.luaFixersRun = false
    timer.Simple(0.5, Initialize)
end)

-- Process new entities that spawn
hook.Add("OnEntityCreated", "RTXMaterialPipeline_NewEntity", function(ent)
    if not State.initialized then return end
    if not IsValid(ent) then return end
    
    -- Delay slightly to ensure entity is fully set up
    timer.Simple(0.1, function()
        if IsValid(ent) then
            waitingEntities[#waitingEntities + 1] = ent
        end
    end)
end)
hook.Add("PostRender", "RTXMaterialPipeline_NewEntity", ProcessWaitingMaterials)

-- =============================================================================
-- STARTUP MESSAGE
-- =============================================================================

print("\n========================================")
print(" RTX Material Pipeline v4.1 Loaded")
print(" Lua/C++ Hybrid Pipeline")
print(" Lua Fixers: PBR, Refract, Detail, SolidColor")
print(" C++ Stages: ShaderFix, Hash, Cat, ToPBR")
print("========================================\n")

-- Try to initialize immediately if already in game
if LocalPlayer and IsValid(LocalPlayer()) then
    timer.Simple(0.1, Initialize)
end
