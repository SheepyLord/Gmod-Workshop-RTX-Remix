-- Surface materials (PBR): the client driver of MaterialPipeline.ToPBR.
--
-- The native module converts the game's own textures into normal, roughness and metal maps on its own threads. It reads
-- the player's rtx_pbr settings itself, reads the map's own list of materials and models itself, and publishes. This
-- file only names what the module cannot know (the entities in the game), and shows what came of it. The second half
-- is for imported characters that bring PBR maps from their game.
--
-- Console commands: rtx_pbr_stats, rtx_pbr_look [material], rtx_pbr_choose <texture> <surface|auto>, rtx_pbr_free,
-- rtx_topbr_clear (drop what was converted and name everything again), rtx_topbr_game_editor.

if SERVER then return end

if not (jit.arch == "x64") then return end

RTXToPBR = RTXToPBR or {}

-- Every setting: name, default, lowest, highest, help. The menu's "Back to defaults" uses this table.
RTXToPBR.Settings = {
    {"rtx_pbr", "1", 0, 1, "Give the game's own textures relief, shine and metal"},
    {"rtx_pbr_map", "1", 0, 1, "Surface materials for the map"},
    {"rtx_pbr_props", "1", 0, 1, "Surface materials for props"},
    {"rtx_pbr_weapons", "1", 0, 1, "Surface materials for weapons"},
    {"rtx_pbr_hands", "1", 0, 1, "Surface materials for first-person hands"},
    {"rtx_pbr_characters", "1", 0, 1, "Surface materials for NPCs, players and ragdolls"},
    {"rtx_pbr_vehicles", "1", 0, 1, "Surface materials for vehicles"},
    {"rtx_pbr_other", "1", 0, 1, "Surface materials for everything else"},
    {"rtx_pbr_relief", "1", 0, 2, "Strength of the relief (0 to 2)"},
    {"rtx_pbr_shine", "0", -1, 1, "Duller (-1) or glossier (1)"},
    {"rtx_pbr_metal", "1", 0, 1, "How metallic metal is (0 to 1)"},
    {"rtx_pbr_height", "1", 0, 2, "Parallax height depth for tiling world surfaces (0 to 2)"},
    {"rtx_pbr_style", "1", 0, 2, "PBR style: 0 subtle, 1 vivid, 2 aggressive"},
    {"rtx_pbr_detail", "1", 0, 2, "Map size: 0 low, 1 standard, 2 high"},
    {"rtx_pbr_gpu", "1", 0, 1, "Use cross-GPU DINOv2 DirectML engine when installed (0 = CPU only)"},
    {"rtx_pbr_disk", "4096", 0, 32768, "Disk limit for the maps in MiB (0 = auto 5% of free space)"},
}
for _, setting in ipairs(RTXToPBR.Settings) do
    CreateClientConVar(setting[1], setting[2], true, false, setting[5], setting[3], setting[4])
end
CreateClientConVar("rtx_topbr_debug", "0", true, false, "Enable debug output")

local function GetProcessor()
    return MaterialPipeline and MaterialPipeline.ToPBR
end
local function GetConVarBoolSafe(name, default)
    local cv = GetConVar(name)
    if cv then return cv:GetBool() end
    return default or false
end
local function Say(text) print("[RTX PBR] " .. text) end

-- =============================================================================
-- What the module is told about
-- =============================================================================
-- Kinds are the module's bits.
local MAP, PROPS, WEAPONS, HANDS, CHARACTERS, VEHICLES, OTHER = 1, 2, 4, 8, 16, 32, 64
local KINDS = {MAP, PROPS, WEAPONS, HANDS, CHARACTERS, VEHICLES, OTHER}
local PER_FRAME, ROUND, MOST = 16, 3, 4096

-- In a table: no local a server's Lua could swap (test_lua_open_locals).
local state = {startedMap = false}
local born, ready = {}, {}
local index, roundStart, nextSend = 1, -ROUND, 0
local initDone, worldDone = false, false

-- Names everything again (at load, and after the converted files were dropped).
local function Forget()
    state.offered, state.pending = {models = {}, materials = {}}, {models = {}, materials = {}}
    for _, kind in ipairs(KINDS) do
        state.offered.models[kind], state.offered.materials[kind] = {}, {}
        state.pending.models[kind], state.pending.materials[kind] = {}, {}
    end
    state.seenModel = setmetatable({}, {__mode = "k"})
    state.seenSkin = setmetatable({}, {__mode = "k"})
    state.seenKind = setmetatable({}, {__mode = "k"})
    state.seenSubs = setmetatable({}, {__mode = "k"})
    state.sweep, index, roundStart, worldDone = {}, 1, -ROUND, false
end
Forget()

local function OfferModel(model, kind)
    if not isstring(model) or state.offered.models[kind][model] ~= nil then return end
    state.offered.models[kind][model] = true
    if not string.find(model, "%.[mM][dD][lL]$") then return end
    local waiting = state.pending.models[kind]
    waiting[#waiting + 1] = model
end

-- "!name" is a material made in Lua (no file); mmd/ belongs to imported characters.
local function OfferMaterial(name, kind)
    if not isstring(name) or name == "" or state.offered.materials[kind][name] ~= nil then return end
    state.offered.materials[kind][name] = true
    if string.find(name, "^!") or string.find(name, "^[mM][mM][dD][/\\]") then return end
    local waiting = state.pending.materials[kind]
    waiting[#waiting + 1] = name
end

local function KindOf(ent)
    if ent:IsWeapon() then return WEAPONS end
    local class = ent:GetClass()
    if class == "gmod_hands" then return HANDS end
    if class == "viewmodel" then return WEAPONS end
    if ent:IsPlayer() or ent:IsNPC() or ent:IsNextBot() or ent:IsRagdoll() or class == "prop_ragdoll"
        or class == "class C_ClientRagdoll" or class == "class C_HL2MPRagdoll" then
        return CHARACTERS
    end
    if ent:IsVehicle() or ent.LVS or ent.IsSimfphyscar or ent.IsGlideVehicle then return VEHICLES end
    if string.find(class, "^prop_") then return PROPS end
    return OTHER
end

-- A new or changed model or skin reads the model's materials; the overrides are looked at each time.
local function Inspect(ent)
    if not IsValid(ent) then return end
    local model = ent:GetModel()
    if not model then return end
    local skin = ent:GetSkin() or 0
    if state.seenModel[ent] ~= model or state.seenSkin[ent] ~= skin then
        state.seenModel[ent], state.seenSkin[ent] = model, skin
        if not string.find(model, "%.[mM][dD][lL]$") then
            state.seenKind[ent] = false -- brush models ("*12") and sprites
            return
        end
        local kind = KindOf(ent)
        state.seenKind[ent] = kind
        OfferModel(model, kind)
        local materials = ent:GetMaterials()
        state.seenSubs[ent] = materials and math.min(#materials, 32) or 0
        for i = 1, materials and #materials or 0 do OfferMaterial(materials[i], kind) end
        if ent:IsWeapon() then
            if ent.GetWeaponViewModel then OfferModel(ent:GetWeaponViewModel(), WEAPONS) end
            if ent.GetWeaponWorldModel then OfferModel(ent:GetWeaponWorldModel(), WEAPONS) end
        end
    end
    local kind = state.seenKind[ent]
    if not kind then return end
    OfferMaterial(ent:GetMaterial(), kind)
    for i = 0, state.seenSubs[ent] - 1 do OfferMaterial(ent:GetSubMaterial(i), kind) end
end

local function Send(call, waiting, kind)
    local count = #waiting
    if count == 0 then return end
    if count <= MOST then
        call(waiting, kind)
    else
        for first = 1, count, MOST do
            local part = {}
            for i = first, math.min(first + MOST - 1, count) do part[#part + 1] = waiting[i] end
            call(part, kind)
        end
    end
    for i = count, 1, -1 do waiting[i] = nil end
end

-- With RTX off the game draws with its own shaders and needs none of this.
local function Pause(p)
    local paused = NativeLoaderRasterActive == true or NativeLoaderDX9Active == true
    if paused ~= state.paused and p.SetEnabled then
        state.paused = paused
        p.SetEnabled(not paused)
    end
end

local function Start()
    local p = GetProcessor()
    if not (p and p.StartMap) then return end
    Pause(p)
    local map = game.GetMap()
    if isstring(map) and map ~= "" and p.StartMap(map) then state.startedMap = map end
end

local function Offer()
    local p = GetProcessor()
    if not (p and p.OfferModels and p.OfferMaterials) or not GetConVarBoolSafe("rtx_pbr", false) or state.paused then return end
    -- The world's own list, for a map whose file the module cannot read.
    if initDone and not worldDone then
        worldDone = true
        local world = game.GetWorld()
        local materials = world and world:GetMaterials()
        for i = 1, materials and #materials or 0 do OfferMaterial(materials[i], MAP) end
    end
    local budget = PER_FRAME
    -- Entities created before the last frame have their model by now.
    while budget > 0 and #ready > 0 do
        Inspect(table.remove(ready))
        budget = budget - 1
    end
    if #ready == 0 then ready, born = born, ready end
    local now = RealTime()
    if index > #state.sweep and now >= roundStart + ROUND then
        state.sweep, index, roundStart = ents.GetAll(), 1, now
        local ply = LocalPlayer()
        if IsValid(ply) then
            Inspect(ply:GetViewModel())
            Inspect(ply:GetHands())
        end
    end
    while budget > 0 and index <= #state.sweep do
        Inspect(state.sweep[index])
        index, budget = index + 1, budget - 1
    end
    if now >= nextSend then
        nextSend = now + 1
        for _, kind in ipairs(KINDS) do
            Send(p.OfferModels, state.pending.models[kind], kind)
            Send(p.OfferMaterials, state.pending.materials[kind], kind)
        end
    end
end

hook.Add("OnEntityCreated", "RTXToPBR_Born", function(ent)
    if GetConVarBoolSafe("rtx_pbr", false) then born[#born + 1] = ent end
end)
hook.Add("Think", "RTXToPBR_Offer", Offer)
hook.Add("InitPostEntity", "RTXToPBR_Start", function()
    initDone, worldDone = true, false
    Start()
end)
-- The module reads the settings itself, four times a second, from this.
hook.Add("Think", "RTXToPBR_Snapshots", function()
    local p = GetProcessor()
    if not p then return end
    Pause(p)
    if not state.startedMap then Start() end
    if p.PumpSnapshots then p.PumpSnapshots() end
end)

-- =============================================================================
-- What the player sees and chooses
-- =============================================================================
-- The materials drawn where the crosshair is: all of an entity's, else the surface's own.
function RTXToPBR.LookedAt()
    local names, seen = {}, {}
    local function add(name)
        if isstring(name) and name ~= "" and not seen[name] and not string.find(name, "^%*%*") then
            seen[name] = true
            names[#names + 1] = name
        end
    end
    local ply = LocalPlayer()
    if not IsValid(ply) then return names end
    local trace = ply.GetEyeTraceNoCursor and ply:GetEyeTraceNoCursor() or ply:GetEyeTrace()
    if not trace or not trace.Hit then return names end
    local ent = trace.Entity
    local model = IsValid(ent) and not ent:IsWorld() and ent:GetModel() or nil
    if model and not string.find(model, "^%*") then
        local whole = ent:GetMaterial()
        if isstring(whole) and whole ~= "" then
            add(whole)
        else
            for i, name in ipairs(ent:GetMaterials() or {}) do
                local sub = ent:GetSubMaterial(i - 1)
                add(isstring(sub) and sub ~= "" and sub or name)
            end
        end
    end
    -- A trace names no static prop: the smallest whose box holds the point is it.
    if #names == 0 and trace.HitTexture == "**studio**" and RTXMap and RTXMap.Ready() then
        local best, size
        for _, prop in ipairs(RTXMap.StaticPropsNear(trace.HitPos, 1024)) do
            local point = WorldToLocal(trace.HitPos, angle_zero, prop.origin, prop.angles)
            local low, high = prop.mins, prop.maxs
            local length = low:Distance(high)
            if (not size or length < size) and point.x > low.x - 2 and point.y > low.y - 2 and point.z > low.z - 2
                and point.x < high.x + 2 and point.y < high.y + 2 and point.z < high.z + 2 then
                best, size = prop, length
            end
        end
        if best then
            for _, name in ipairs(RTXMap.ModelMaterials(best.model)) do add(name) end
        end
    end
    if #names == 0 then add(trace.HitTexture) end
    return names
end

concommand.Add("rtx_pbr_stats", function()
    local p = GetProcessor()
    local stats = p and p.SurfaceStats and p.SurfaceStats()
    if not stats then Say("The RTX module is not loaded.") return end
    Say(string.format("converted %d, reused %d, left %d, other %d, failed %d, waiting %d",
        stats.converted or 0, stats.reused or 0, stats.left or 0, stats.other or 0, stats.failed or 0, stats.waiting or 0))
    Say(string.format("maps %.1f MiB, on disk %.1f MiB, map ready after %.1f s, worker busy %.1f s, picture judge %s",
        (stats.mapBytes or 0) / 1048576, (stats.diskBytes or 0) / 1048576, stats.mapSeconds or 0, stats.busySeconds or 0,
        tostring(stats.network or 0)))
    local kinds = stats.kinds or {}
    Say(string.format("by kind: map %d, props %d, weapons %d, hands %d, characters %d, vehicles %d, other %d",
        kinds[MAP] or 0, kinds[PROPS] or 0, kinds[WEAPONS] or 0, kinds[HANDS] or 0, kinds[CHARACTERS] or 0,
        kinds[VEHICLES] or 0, kinds[OTHER] or 0))
end, nil, "What the surface materials cover on this map")

concommand.Add("rtx_pbr_look", function(_, _, args)
    local p = GetProcessor()
    if not (p and p.LookSurface) then Say("The RTX module is not loaded.") return end
    local names = args[1] and {args[1]} or RTXToPBR.LookedAt()
    if #names == 0 then Say("Look at a surface, or name a material: rtx_pbr_look <material>") return end
    for _, name in ipairs(names) do
        local v = p.LookSurface(name) or {}
        Say(string.format("%s: %s, texture %s, taken for %s (%s%s%s), sure %d %%, metal %.2f, bump map %s, mask %s", name,
            tostring(v.state), tostring(v.texture), tostring(v.surface), tostring(v.because),
            isstring(v.word) and v.word ~= "" and (" " .. v.word) or "", v.chosen and ", chosen by you" or "",
            math.floor((v.sure or 0) * 100 + .5), v.metal or 0, v.bump and "yes" or "no", v.mask and "yes" or "no"))
    end
end, nil, "What a material is taken for: rtx_pbr_look [material]")

concommand.Add("rtx_pbr_choose", function(_, _, args)
    local p = GetProcessor()
    if not (p and p.ChooseSurface and p.SurfaceNames) then Say("The RTX module is not loaded.") return end
    local texture = args[1]
    local surface = table.concat(args, " ", 2)
    local known = surface == "auto"
    for _, name in ipairs(p.SurfaceNames()) do known = known or name == surface end
    if not texture or not known then
        Say("rtx_pbr_choose <texture> <surface|auto>. Surfaces: " .. table.concat(p.SurfaceNames(), ", "))
        return
    end
    p.ChooseSurface(texture, surface == "auto" and "" or surface)
    Say(texture .. ": " .. surface)
end, nil, "Choose what a texture is: rtx_pbr_choose <texture> <surface|auto>")

concommand.Add("rtx_pbr_free", function()
    local p = GetProcessor()
    if p and p.FreeSurfaces then p.FreeSurfaces() Say("Deleting the files other maps left.") end
end, nil, "Delete the converted files other maps left")

cvars.AddChangeCallback("rtx_topbr_debug", function(_, _, value)
    local p = GetProcessor()
    if p and p.SetDebugOutput then p.SetDebugOutput(tobool(value)) end
end, "RTXToPBR_rtx_topbr_debug")

local gameAssets, gameKey, gameParts, gameSlot, gameSubmitted, gameNext = nil, nil, nil, 1, {}, 0
-- R23: submitted materials whose native view still says "waiting", and how many this batch had.
local gamePending, gamePendingCount, gameBatchTotal = {}, 0, 0
function RTXToPBR.ClearCache()
    local processor = GetProcessor()
    if processor then
        processor.ClearCache()
    end
    gameAssets, gameKey, gameParts, gameSlot, gameSubmitted, gameNext = nil, nil, nil, 1, {}, 0
    gamePending, gamePendingCount, gameBatchTotal = {}, 0, 0
    Forget()
    Say("Cache cleared")
end

concommand.Add("rtx_topbr_clear", function()
    RTXToPBR.ClearCache()
end, nil, "Clear PBR conversion cache")

do
    local p = GetProcessor()
    if p then
        -- The module usually initialises itself with the Remix API; this is for when it has not.
        if p.IsInitialized and not p.IsInitialized() and p.Initialize then p.Initialize() end
        if p.SetDebugOutput then p.SetDebugOutput(GetConVarBoolSafe("rtx_topbr_debug", false)) end
    end
    Start()
end


-- The source path is local-only hotloader data; no network or importer hook is needed.
CreateClientConVar("rtx_topbr_game_maps", "1", true, false, "Use shipped packed game PBR maps on imported characters")
local function syncGameMaps()
    local p = GetProcessor()
    if p and p.SetGameEnabled then p.SetGameEnabled(GetConVarBoolSafe("rtx_topbr_game_maps", true)) end
end
cvars.AddChangeCallback("rtx_topbr_game_maps", syncGameMaps, "RTXToPBRGameMaps")
-- The Model Hotloader's library keeps a small row for each character and reads a manifest's materials when they are
-- asked for (the native loader's ADR 0514). An older Hotloader has whole manifests in library.entries.
local function LibraryRow(id)
    local library = mmdhl and mmdhl.library
    if not library or not id then return nil end
    if isfunction(library.Row) then return library.Row(id) end
    return library.entries and library.entries[id]
end
local function LibraryMaterials(id)
    local library = mmdhl and mmdhl.library
    if library and id and isfunction(library.Materials) then return library.Materials(id) end
    local entry = LibraryRow(id)
    return entry and entry.info and entry.info.materials
end
hook.Add("Think", "RTXToPBR_GameMaps", function()
    local p = GetProcessor()
    if not p or not p.QueueGameMaterial then return end
    syncGameMaps()
    if not GetConVarBoolSafe("rtx_topbr_game_maps", true) then return end
    if not gameAssets then
        if RealTime() < gameNext then return end
        gameAssets = mmdhl and mmdhl.assets or {}
        gameKey, gameParts, gameSlot = nil, nil, 1
    end
    for _ = 1, 8 do
        if gameParts and gameParts[gameSlot] then
            local slot = gameSlot
            local part = gameParts[slot]
            gameSlot = slot + 1
            local name = istable(part) and part.path
            if isstring(name) and not gameSubmitted[name] then
                local entry = LibraryRow(gameKey)
                local originals = entry and LibraryMaterials(gameKey)
                local original = originals and originals[slot]
                local source = entry and entry.source
                local base = original and original.base
                -- Native restores only recorded, validated maps for the live texture identity.
                if p.QueueGameMaterial(name, isstring(source) and source or "", isstring(base) and base or "") then
                    gameSubmitted[name] = true
                    if not gamePending[name] then
                        gamePending[name], gamePendingCount, gameBatchTotal = true, gamePendingCount + 1, gameBatchTotal + 1
                    end
                end
            end
        else
            if gameKey and gameAssets[gameKey] == nil then gameKey = nil end
            local info
            gameKey, info = next(gameAssets, gameKey)
            if not gameKey then
                gameAssets, gameParts, gameNext = nil, nil, RealTime() + 5
                break
            end
            gameParts, gameSlot = istable(info) and info.materials or {}, 1
        end
    end
end)

-- The native loader's ADR 0263: a character imported again in the same game. An unchanged PMX keeps its asset id, so
-- its materials keep their names (mmd/<the id's first 16 hex digits>/...) and were submitted once for the session:
-- maps put beside the model after its first import were not looked for until a restart. The Model Hotloader runs
-- MMDHL.Imported with the asset id after each character import and Reload: the native converter forgets the
-- character's submissions and has its worker read the model's folder again (ToPBR.RescanGameSource), and a pass
-- started at once submits the character's materials again. With a module that has no RescanGameSource only the
-- submissions start again; a failing rescan changes nothing. The hook returns nothing (hook.Run stops at a value).
-- The code validation of 2026-12-01 (F2): RescanGameSource takes one call a second and none while its queue is full,
-- and a refused rescan was never asked again, so the new maps waited for the next import or a restart. A refused
-- rescan is now asked again a second later, one character a second, at most 30 times; a newer import of the same
-- character replaces its waiting retry.
local rescanRetries, rescanRetrying = {}, false
local function SubmitAgain(prefix)
    for name in pairs(gameSubmitted) do
        if name:sub(1, #prefix) == prefix then gameSubmitted[name] = nil end
    end
    -- Out of the progress batch until submitted again, so each counts once.
    for name in pairs(gamePending) do
        if name:sub(1, #prefix) == prefix then
            gamePending[name], gamePendingCount, gameBatchTotal = nil, gamePendingCount - 1, gameBatchTotal - 1
        end
    end
    if gamePendingCount <= 0 then gamePending, gamePendingCount, gameBatchTotal = {}, 0, 0 end
    gameAssets, gameNext = nil, 0
end
local function RetryRescans()
    rescanRetrying = false
    local id, retry = next(rescanRetries)
    if not id then return end
    local p = GetProcessor()
    local ok, rescanned = false, nil
    if p and p.RescanGameSource then ok, rescanned = pcall(p.RescanGameSource, retry.source, retry.prefix) end
    if ok and rescanned == true then
        rescanRetries[id] = nil
        SubmitAgain(retry.prefix)
    elseif not ok or retry.tries >= 30 then
        rescanRetries[id] = nil
    else
        retry.tries = retry.tries + 1
    end
    if next(rescanRetries) ~= nil then
        rescanRetrying = true
        timer.Simple(1.05, RetryRescans)
    end
end
hook.Add("MMDHL.Imported", "RTXToPBR_GameRescan", function(id)
    if not isstring(id) or #id ~= 64 or id:find("[^0-9a-f]") then return end
    local entry = LibraryRow(id)
    local source = istable(entry) and entry.source or nil
    if not isstring(source) or source == "" then return end
    local prefix = "mmd/" .. id:sub(1, 16) .. "/"
    rescanRetries[id] = nil
    local p = GetProcessor()
    if p and p.RescanGameSource then
        local ok, rescanned = pcall(p.RescanGameSource, source, prefix)
        if not ok then return end
        if rescanned ~= true then
            rescanRetries[id] = {source = source, prefix = prefix, tries = 1}
            if not rescanRetrying then
                rescanRetrying = true
                timer.Simple(1.05, RetryRescans)
            end
            return
        end
    end
    SubmitAgain(prefix)
end)

-- R23 (the user's item 3): how many imported game materials are still converting, for the companion's
-- progress notice. Returns pending, total of the current batch; the batch ends when none is pending.
-- At most 4 calls a second are useful: each pending material is one native view read.
function RTXGamePBRProgress()
    local p = GetProcessor()
    if gamePendingCount > 0 and p and p.GetGameMaterial then
        for name in pairs(gamePending) do
            local ok, view = pcall(p.GetGameMaterial, name)
            if not ok or not istable(view) or view.state ~= "waiting" then
                gamePending[name], gamePendingCount = nil, gamePendingCount - 1
            end
        end
    end
    if gamePendingCount <= 0 then gamePending, gamePendingCount, gameBatchTotal = {}, 0, 0 end
    return gamePendingCount, gameBatchTotal
end

-- BEGIN R12 IMPORTED GAME PBR PANEL
do
-- GPL-2.0. Imported-game PBR choices, shared by the actual base texture.
if SERVER or not (jit.arch == "x64") then return end
RTXGamePBRPanel = RTXGamePBRPanel or {}
local P = RTXGamePBRPanel
local i18n = file.Exists("nativeloader/i18n.lua", "LUA") and include("nativeloader/i18n.lua") or nil
-- New panel phrases live in the GPL part; use the bundle catalog first.
local panelPhrases = {
    ["zh-CN"] = {
        ["For characters imported with the Model Hotloader: uses the PBR maps their game shipped beside the model. For maps and props, see Surface materials (PBR)."] = "用于通过 Model Hotloader 导入的角色：使用其游戏随模型附带的 PBR 贴图。地图和道具请见“表面材质 (PBR)”。",
        ["Character"] = "角色",
        ["Selected maps use another game layout."] = "所选贴图使用另一种游戏格式。",
        ["Imported game PBR"] = "导入的游戏 PBR",
        ["Look at a character, then list its materials. Choices apply to every character sharing the same texture."] = "看向角色后列出材质。选择适用于所有共用此纹理的角色。",
        ["Authored Remix replacements take priority. Face and eye protection stays active."] = "手工制作的 Remix 替换优先。脸和眼睛保护仍然有效。",
        ["Select a material"] = "选择材质",
        ["Map family"] = "贴图组",
        ["Normal map"] = "法线贴图",
        ["Packed map"] = "打包贴图",
        ["Emission map"] = "自发光贴图",
        ["Game layout"] = "游戏格式",
        ["List looked-at character"] = "列出所看角色",
        ["Use selected family"] = "使用所选贴图组",
        ["Use individual maps"] = "使用单独贴图",
        ["No game maps for this texture"] = "此纹理不使用游戏贴图",
        ["Return to automatic"] = "恢复自动",
        ["None"] = "无",
        ["waiting"] = "等待中",
        ["automatic"] = "自动",
        ["cached"] = "已缓存",
        ["override"] = "手动覆盖",
        ["none"] = "无",
        ["error"] = "错误",
        ["Each material shows the PBR Remix draws for it: a Remix mod such as a character's PBR pack, an Advanced Material Editor profile, or the game maps set up here."] = "每个材质都显示 Remix 为其绘制的 PBR：Remix 模组（如角色的 PBR 包）、高级材质编辑器配置，或在此设置的游戏贴图。",
        ["Remix mod: %s"] = "Remix 模组：%s",
        ["Advanced Material Editor profile"] = "高级材质编辑器配置",
        ["Game maps: %s"] = "游戏贴图：%s",
        ["Game maps"] = "游戏贴图",
        ["No PBR"] = "无 PBR",
        ["Not drawn yet"] = "尚未绘制",
        ["In effect: %s"] = "当前生效：%s",
        ["Texture hash %s"] = "纹理哈希 %s",
        ["No character: spawn one, or look at one and list it."] = "没有角色：生成一个，或看向一个角色后列出。",
        ["values only"] = "仅数值",
        ["albedo"] = "反照率",
        ["normal"] = "法线",
        ["roughness"] = "粗糙度",
        ["metallic"] = "金属度",
        ["height"] = "高度",
        ["emission"] = "自发光",
    },
    ["zh-TW"] = {
        ["For characters imported with the Model Hotloader: uses the PBR maps their game shipped beside the model. For maps and props, see Surface materials (PBR)."] = "用於透過 Model Hotloader 匯入的角色：使用其遊戲隨模型附帶的 PBR 貼圖。地圖和道具請見「表面材質 (PBR)」。",
        ["Character"] = "角色",
        ["Selected maps use another game layout."] = "所選貼圖使用另一種遊戲格式。",
        ["Imported game PBR"] = "匯入的遊戲 PBR",
        ["Look at a character, then list its materials. Choices apply to every character sharing the same texture."] = "看向角色後列出材質。選擇適用於所有共用此紋理的角色。",
        ["Authored Remix replacements take priority. Face and eye protection stays active."] = "手工製作的 Remix 替換優先。臉和眼睛保護仍然有效。",
        ["Select a material"] = "選擇材質",
        ["Map family"] = "貼圖組",
        ["Normal map"] = "法線貼圖",
        ["Packed map"] = "打包貼圖",
        ["Emission map"] = "自發光貼圖",
        ["Game layout"] = "遊戲格式",
        ["List looked-at character"] = "列出所看角色",
        ["Use selected family"] = "使用所選貼圖組",
        ["Use individual maps"] = "使用個別貼圖",
        ["No game maps for this texture"] = "此紋理不使用遊戲貼圖",
        ["Return to automatic"] = "恢復自動",
        ["None"] = "無",
        ["waiting"] = "等待中",
        ["automatic"] = "自動",
        ["cached"] = "已快取",
        ["override"] = "手動覆寫",
        ["none"] = "無",
        ["error"] = "錯誤",
        ["Each material shows the PBR Remix draws for it: a Remix mod such as a character's PBR pack, an Advanced Material Editor profile, or the game maps set up here."] = "每個材質都顯示 Remix 為其繪製的 PBR：Remix 模組（如角色的 PBR 包）、高階材質編輯器設定檔，或在此設定的遊戲貼圖。",
        ["Remix mod: %s"] = "Remix 模組：%s",
        ["Advanced Material Editor profile"] = "高階材質編輯器設定檔",
        ["Game maps: %s"] = "遊戲貼圖：%s",
        ["Game maps"] = "遊戲貼圖",
        ["No PBR"] = "無 PBR",
        ["Not drawn yet"] = "尚未繪製",
        ["In effect: %s"] = "目前生效：%s",
        ["Texture hash %s"] = "紋理雜湊 %s",
        ["No character: spawn one, or look at one and list it."] = "沒有角色：生成一個，或看向一個角色後列出。",
        ["values only"] = "僅數值",
        ["albedo"] = "反照率",
        ["normal"] = "法線",
        ["roughness"] = "粗糙度",
        ["metallic"] = "金屬度",
        ["height"] = "高度",
        ["emission"] = "自發光",
    },
    ["ja"] = {
        ["For characters imported with the Model Hotloader: uses the PBR maps their game shipped beside the model. For maps and props, see Surface materials (PBR)."] = "Model Hotloader で取り込んだキャラクター用：そのゲームがモデルと一緒に収録している PBR マップを使います。マップとプロップは「表面の質感 (PBR)」を参照してください。",
        ["Character"] = "キャラクター",
        ["Selected maps use another game layout."] = "選択したマップは別のゲーム形式です。",
        ["Imported game PBR"] = "インポートしたゲームの PBR",
        ["Look at a character, then list its materials. Choices apply to every character sharing the same texture."] = "キャラクターを見て材質を一覧表示します。同じテクスチャを使う全キャラクターに適用されます。",
        ["Authored Remix replacements take priority. Face and eye protection stays active."] = "作成済みの Remix 置換が優先されます。顔と目の保護は有効です。",
        ["Select a material"] = "材質を選択",
        ["Map family"] = "マップの組",
        ["Normal map"] = "法線マップ",
        ["Packed map"] = "パックマップ",
        ["Emission map"] = "発光マップ",
        ["Game layout"] = "ゲーム形式",
        ["List looked-at character"] = "見ているキャラを一覧表示",
        ["Use selected family"] = "選択した組を使用",
        ["Use individual maps"] = "個別のマップを使用",
        ["No game maps for this texture"] = "このテクスチャのゲームマップを無効化",
        ["Return to automatic"] = "自動に戻す",
        ["None"] = "なし",
        ["waiting"] = "待機中",
        ["automatic"] = "自動",
        ["cached"] = "キャッシュ済み",
        ["override"] = "手動設定",
        ["none"] = "なし",
        ["error"] = "エラー",
        ["Each material shows the PBR Remix draws for it: a Remix mod such as a character's PBR pack, an Advanced Material Editor profile, or the game maps set up here."] = "各マテリアルには Remix が描画する PBR が表示されます：Remix MOD（キャラクターの PBR パックなど）、高機能マテリアルエディターのプロファイル、またはここで設定するゲームのマップです。",
        ["Remix mod: %s"] = "Remix MOD：%s",
        ["Advanced Material Editor profile"] = "高機能マテリアルエディターのプロファイル",
        ["Game maps: %s"] = "ゲームのマップ：%s",
        ["Game maps"] = "ゲームのマップ",
        ["No PBR"] = "PBR なし",
        ["Not drawn yet"] = "まだ描画されていません",
        ["In effect: %s"] = "適用中：%s",
        ["Texture hash %s"] = "テクスチャハッシュ %s",
        ["No character: spawn one, or look at one and list it."] = "キャラクターがいません：スポーンするか、キャラクターを見て一覧表示してください。",
        ["values only"] = "数値のみ",
        ["albedo"] = "アルベド",
        ["normal"] = "法線",
        ["roughness"] = "粗さ",
        ["metallic"] = "金属度",
        ["height"] = "高さ",
        ["emission"] = "発光",
    },
    ["ko"] = {
        ["For characters imported with the Model Hotloader: uses the PBR maps their game shipped beside the model. For maps and props, see Surface materials (PBR)."] = "Model Hotloader로 가져온 캐릭터용: 게임이 모델 옆에 함께 제공한 PBR 맵을 사용합니다. 맵과 프롭은 '표면 재질 (PBR)'을 참고하세요.",
        ["Character"] = "캐릭터",
        ["Selected maps use another game layout."] = "선택한 맵은 다른 게임 형식입니다.",
        ["Imported game PBR"] = "가져온 게임 PBR",
        ["Look at a character, then list its materials. Choices apply to every character sharing the same texture."] = "캐릭터를 바라본 뒤 재질을 나열하세요. 같은 텍스처를 쓰는 모든 캐릭터에 적용됩니다.",
        ["Authored Remix replacements take priority. Face and eye protection stays active."] = "제작된 Remix 교체가 우선합니다. 얼굴과 눈 보호는 유지됩니다.",
        ["Select a material"] = "재질 선택",
        ["Map family"] = "맵 그룹",
        ["Normal map"] = "노멀 맵",
        ["Packed map"] = "패킹 맵",
        ["Emission map"] = "발광 맵",
        ["Game layout"] = "게임 형식",
        ["List looked-at character"] = "바라보는 캐릭터 나열",
        ["Use selected family"] = "선택한 그룹 사용",
        ["Use individual maps"] = "개별 맵 사용",
        ["No game maps for this texture"] = "이 텍스처의 게임 맵 끄기",
        ["Return to automatic"] = "자동으로 복귀",
        ["None"] = "없음",
        ["waiting"] = "대기 중",
        ["automatic"] = "자동",
        ["cached"] = "캐시됨",
        ["override"] = "수동 설정",
        ["none"] = "없음",
        ["error"] = "오류",
        ["Each material shows the PBR Remix draws for it: a Remix mod such as a character's PBR pack, an Advanced Material Editor profile, or the game maps set up here."] = "각 재질에는 Remix가 그리는 PBR이 표시됩니다: Remix 모드(캐릭터의 PBR 팩 등), 고급 재질 편집기 프로필, 또는 여기서 설정한 게임 맵.",
        ["Remix mod: %s"] = "Remix 모드: %s",
        ["Advanced Material Editor profile"] = "고급 재질 편집기 프로필",
        ["Game maps: %s"] = "게임 맵: %s",
        ["Game maps"] = "게임 맵",
        ["No PBR"] = "PBR 없음",
        ["Not drawn yet"] = "아직 그려지지 않음",
        ["In effect: %s"] = "적용 중: %s",
        ["Texture hash %s"] = "텍스처 해시 %s",
        ["No character: spawn one, or look at one and list it."] = "캐릭터 없음: 하나를 스폰하거나, 캐릭터를 바라본 뒤 나열하세요.",
        ["values only"] = "값만",
        ["albedo"] = "알베도",
        ["normal"] = "노멀",
        ["roughness"] = "거칠기",
        ["metallic"] = "금속성",
        ["height"] = "높이",
        ["emission"] = "발광",
    },
    ["fr"] = {
        ["For characters imported with the Model Hotloader: uses the PBR maps their game shipped beside the model. For maps and props, see Surface materials (PBR)."] = "Pour les personnages importés avec Model Hotloader : utilise les textures PBR que leur jeu fournit à côté du modèle. Pour les cartes et objets, voir Matériaux des surfaces (PBR).",
        ["Character"] = "Personnage",
        ["Selected maps use another game layout."] = "Ces cartes utilisent un autre format de jeu.",
        ["Imported game PBR"] = "PBR des jeux importés",
        ["Look at a character, then list its materials. Choices apply to every character sharing the same texture."] = "Visez un personnage, puis listez ses matériaux. Les choix concernent tous les personnages partageant cette texture.",
        ["Authored Remix replacements take priority. Face and eye protection stays active."] = "Les remplacements Remix créés ont priorité. La protection du visage et des yeux reste active.",
        ["Select a material"] = "Choisir un matériau",
        ["Map family"] = "Famille de cartes",
        ["Normal map"] = "Carte normale",
        ["Packed map"] = "Carte groupée",
        ["Emission map"] = "Carte émissive",
        ["Game layout"] = "Format du jeu",
        ["List looked-at character"] = "Lister le personnage visé",
        ["Use selected family"] = "Utiliser cette famille",
        ["Use individual maps"] = "Utiliser des cartes séparées",
        ["No game maps for this texture"] = "Aucune carte de jeu pour cette texture",
        ["Return to automatic"] = "Revenir au mode automatique",
        ["None"] = "Aucune",
        ["waiting"] = "en attente",
        ["automatic"] = "automatique",
        ["cached"] = "en cache",
        ["override"] = "personnalisé",
        ["none"] = "aucune",
        ["error"] = "erreur",
        ["Each material shows the PBR Remix draws for it: a Remix mod such as a character's PBR pack, an Advanced Material Editor profile, or the game maps set up here."] = "Chaque matériau indique le PBR que Remix dessine pour lui : un mod Remix comme le pack PBR d'un personnage, un profil de l'Éditeur de matériaux avancé, ou les maps du jeu réglées ici.",
        ["Remix mod: %s"] = "Mod Remix : %s",
        ["Advanced Material Editor profile"] = "Profil de l'Éditeur de matériaux avancé",
        ["Game maps: %s"] = "Maps du jeu : %s",
        ["Game maps"] = "Maps du jeu",
        ["No PBR"] = "Pas de PBR",
        ["Not drawn yet"] = "Pas encore dessiné",
        ["In effect: %s"] = "En vigueur : %s",
        ["Texture hash %s"] = "Hachage de texture %s",
        ["No character: spawn one, or look at one and list it."] = "Aucun personnage : faites-en apparaître un, ou visez-en un et listez-le.",
        ["values only"] = "valeurs seules",
        ["albedo"] = "albédo",
        ["normal"] = "normale",
        ["roughness"] = "rugosité",
        ["metallic"] = "métallique",
        ["height"] = "hauteur",
        ["emission"] = "émission",
    },
    ["ru"] = {
        ["For characters imported with the Model Hotloader: uses the PBR maps their game shipped beside the model. For maps and props, see Surface materials (PBR)."] = "Для персонажей, импортированных через Model Hotloader: использует PBR-текстуры, которые их игра поставляет рядом с моделью. Для карт и объектов см. «Материалы поверхностей (PBR)».",
        ["Character"] = "Персонаж",
        ["Selected maps use another game layout."] = "Выбранные карты используют другой формат игры.",
        ["Imported game PBR"] = "PBR импортированных игр",
        ["Look at a character, then list its materials. Choices apply to every character sharing the same texture."] = "Посмотрите на персонажа и откройте список материалов. Выбор применяется ко всем персонажам с этой текстурой.",
        ["Authored Remix replacements take priority. Face and eye protection stays active."] = "Авторские замены Remix имеют приоритет. Защита лица и глаз сохраняется.",
        ["Select a material"] = "Выберите материал",
        ["Map family"] = "Набор карт",
        ["Normal map"] = "Карта нормалей",
        ["Packed map"] = "Упакованная карта",
        ["Emission map"] = "Карта свечения",
        ["Game layout"] = "Формат игры",
        ["List looked-at character"] = "Материалы выбранного персонажа",
        ["Use selected family"] = "Применить набор",
        ["Use individual maps"] = "Применить отдельные карты",
        ["No game maps for this texture"] = "Без игровых карт для этой текстуры",
        ["Return to automatic"] = "Вернуть автоматический выбор",
        ["None"] = "Нет",
        ["waiting"] = "ожидание",
        ["automatic"] = "автоматически",
        ["cached"] = "из кеша",
        ["override"] = "переопределение",
        ["none"] = "нет",
        ["error"] = "ошибка",
        ["Each material shows the PBR Remix draws for it: a Remix mod such as a character's PBR pack, an Advanced Material Editor profile, or the game maps set up here."] = "Для каждого материала показан PBR, который рисует Remix: мод Remix (например, PBR-пакет персонажа), профиль Расширенного редактора материалов или карты игры, настроенные здесь.",
        ["Remix mod: %s"] = "Мод Remix: %s",
        ["Advanced Material Editor profile"] = "Профиль Расширенного редактора материалов",
        ["Game maps: %s"] = "Карты игры: %s",
        ["Game maps"] = "Карты игры",
        ["No PBR"] = "Нет PBR",
        ["Not drawn yet"] = "Ещё не отрисован",
        ["In effect: %s"] = "Действует: %s",
        ["Texture hash %s"] = "Хеш текстуры %s",
        ["No character: spawn one, or look at one and list it."] = "Нет персонажа: создайте его или посмотрите на него и выведите список.",
        ["values only"] = "только значения",
        ["albedo"] = "альбедо",
        ["normal"] = "нормали",
        ["roughness"] = "шероховатость",
        ["metallic"] = "металличность",
        ["height"] = "высота",
        ["emission"] = "свечение",
    },
}
local function L(text)
    local translated = i18n and i18n.A(text) or text
    if translated ~= text then return translated end
    local cv = GetConVar("nativeloader_language")
    local code = cv and cv:GetString() or ""
    if code == "" then local game = GetConVar("gmod_language") code = game and game:GetString() or "en" end
    code = ({zh="zh-CN", ["zh-cn"]="zh-CN", ["zh-tw"]="zh-TW"})[code] or code
    local phrases = panelPhrases[code]
    return phrases and phrases[text] or text
end
local function processor() return MaterialPipeline and MaterialPipeline.ToPBR end
local actionErrors = {}

function P.Materials(ent)
    local id = IsValid(ent) and mmdhl and mmdhl.GetAsset and mmdhl.GetAsset(ent)
    local asset = id and mmdhl.assets and mmdhl.assets[id]
    local entry = id and LibraryRow(id)
    local originals = entry and LibraryMaterials(id)
    local rows = {}
    for slot, part in ipairs(asset and asset.materials or {}) do
        local original = originals and originals[slot] or {}
        if isstring(part.path) then rows[#rows + 1] = {name=part.path, source=entry and entry.source or "",
            base=original.base or "", label=original.name or part.name or original.base or part.path} end
    end
    return rows
end
function P.Targets()
    local targets = {}
    for _, ent in ipairs(mmdhl and mmdhl.Entities and mmdhl.Entities() or {}) do
        if #targets >= 128 then break end
        if IsValid(ent) and not (mmdhl.PresentationSuppressed and mmdhl.PresentationSuppressed(ent)) and #P.Materials(ent) > 0 then
            local id = mmdhl.GetAsset(ent)
            local entry = LibraryRow(id)
            local asset = mmdhl.assets[id]
            local label = entry and (entry.name or entry.info and entry.info.name) or asset and asset.name
            if not isstring(label) or label == "" then label = L("Character") end
            if mmdhl.names and mmdhl.names.Display then label = mmdhl.names.Display(label, id) end
            targets[#targets + 1] = {entity=ent, label=label}
        end
    end
    return targets
end
function P.Action(row, action, maps)
    local p = processor()
    if not p or not p.GameMaterialAction or not row then return false end
    maps = maps or {}
    if action == "maps" and p.GetGameMaterial then
        local function path(value) return (value or ""):gsub("\\", "/"):lower() end
        for _, choice in ipairs(p.GetGameMaterial(row.name).choices or {}) do
            if choice.layout ~= (maps.layout or 0) then
                for _, selected in ipairs({maps.normal or "", maps.packed or "", maps.emission or ""}) do
                    if selected ~= "" then
                        for _, known in ipairs({choice.normal or "", choice.packed or "", choice.emission or ""}) do
                            if path(selected) == path(known) then
                                actionErrors[row.name] = L("Selected maps use another game layout.")
                                return false
                            end
                        end
                    end
                end
            end
        end
    end
    actionErrors[row.name] = nil
    return p.GameMaterialAction(row.name, row.source, row.base, action,
        maps.normal or "", maps.packed or "", maps.emission or "", maps.layout or 0)
end
function P.State(row)
    local p = processor()
    local view = p and p.GetGameMaterial and p.GetGameMaterial(row.name) or {state="waiting", identity=""}
    if actionErrors[row.name] then view.error = actionErrors[row.name] end
    return view
end

-- What Remix draws for a material (the user's report of 2026-11-16: the page named only the game maps, so every
-- material of a character whose PBR comes from a Remix mod read "none"): the material's live texture hash, and the mod
-- in rtx-remix/mods that supplies that hash, from the Advanced Material Editor's index of the mods in the runtime's own
-- order (AdvMat.RTX.Enhance.Lookup). A material that has not been drawn has no hash yet.
local MAP_INPUTS = {{"inputs:diffuse_texture", "albedo"}, {"inputs:normalmap_texture", "normal"},
    {"inputs:reflectionroughness_texture", "roughness"}, {"inputs:metallic_texture", "metallic"},
    {"inputs:height_texture", "height"}, {"inputs:emissive_mask_texture", "emission"}}
function P.Effective(row)
    local info = {}
    local remix = RemixMaterial
    if remix and remix.GetTextureHash then
        local ok, number, hex = pcall(remix.GetTextureHash, row.name)
        if ok and (tonumber(number) or 0) ~= 0 and isstring(hex) and hex ~= "" then info.hash = hex end
    end
    local index = AdvMat and AdvMat.RTX and AdvMat.RTX.Enhance
    if not info.hash or not (index and index.Lookup) then return info end
    local ok, look = pcall(index.Lookup, {info.hash})
    local entry = ok and istable(look) and look.effective or nil
    if not entry then return info end
    info.mod, info.own, info.automatic = entry.folder, entry.own == true, entry.automatic == true
    info.maps = {}
    local inputs = istable(entry.material) and istable(entry.material.inputs) and entry.material.inputs or {}
    for _, pair in ipairs(MAP_INPUTS) do
        local opinion = inputs[pair[1]]
        if istable(opinion) and isstring(opinion.asset) and opinion.asset ~= "" then info.maps[#info.maps + 1] = L(pair[2]) end
    end
    return info
end
-- One line for what a material shows under RTX, the group the page's summary counts it in, and for a mod the maps it
-- has (a row puts the source and its maps on lines of their own).
function P.Describe(info, view)
    view = view or {}
    if info.mod and not info.automatic then
        local source = info.own and L("Advanced Material Editor profile") or string.format(L("Remix mod: %s"), info.mod)
        local detail = info.maps and #info.maps > 0 and table.concat(info.maps, ", ") or L("values only")
        return source .. " (" .. detail .. ")", source, detail
    end
    if info.automatic or view.state == "automatic" or view.state == "cached" or view.state == "override" then
        local family = isstring(view.family) and view.family ~= "" and view.family or L(view.state or "automatic")
        return string.format(L("Game maps: %s"), family), L("Game maps")
    end
    if info.hash then return L("No PBR"), L("No PBR") end
    return L("Not drawn yet"), L("Not drawn yet")
end
-- A material's picture for its row: its base texture in an interface material (a model material draws nothing in a
-- 2D image), only for a drawn material, whose texture is loaded already: nothing unseen is loaded for a picture.
local pictures, pictureCount = {}, 0
local function picture(row)
    local known = pictures[row.name]
    if known ~= nil then return known or nil end
    local ok, mat = pcall(Material, row.name)
    local texture = ok and mat and not mat:IsError() and mat:GetTexture("$basetexture")
    if not texture or texture:IsError() then pictures[row.name] = false return nil end
    pictureCount = pictureCount + 1
    local made = CreateMaterial("rtx_gamepbr_picture_" .. pictureCount, "UnlitGeneric", {["$basetexture"] = texture:GetName()})
    pictures[row.name] = made or false
    return made
end
local function entityKey(ent)
    return tostring(ent.EntIndex and ent:EntIndex() or ent) .. ":" .. tostring(ent.GetCreationID and ent:GetCreationID() or 0)
end

function P.Build(panel)
    panel:Clear()
    panel:CheckBox(L("Imported game PBR"), "rtx_topbr_game_maps")
    -- Issue 6 (ADR 0212): which of the two PBR pages is which.
    panel:Help(L("For characters imported with the Model Hotloader: uses the PBR maps their game shipped beside the model. For maps and props, see Surface materials (PBR)."))
    panel:Help(L("Look at a character, then list its materials. Choices apply to every character sharing the same texture."))
    panel:Help(L("Authored Remix replacements take priority. Face and eye protection stays active."))
    panel:Help(L("Each material shows the PBR Remix draws for it: a Remix mod such as a character's PBR pack, an Advanced Material Editor profile, or the game maps set up here."))
    local characters = panel:ComboBox(L("Character"))
    local summary = panel:Help("")
    local list = vgui.Create("DScrollPanel", panel)
    list:SetTall(240) panel:AddItem(list)
    local current, selected, signature, family, files = nil, nil, nil, nil, nil
    local rows, rowUpdates = {}, {}
    local status = panel:Help(L("Select a material"))
    local families = panel:ComboBox(L("Map family"))
    local normal = panel:ComboBox(L("Normal map"))
    local packed = panel:ComboBox(L("Packed map"))
    local emission = panel:ComboBox(L("Emission map"))
    local layout = panel:ComboBox(L("Game layout"))
    for i, name in ipairs({"Wuthering Waves", "Endfield", "Silver Palace"}) do layout:AddChoice(name, i-1) end
    layout:ChooseOptionID(1)
    local function lookedAt()
        local ply = LocalPlayer()
        local trace = IsValid(ply) and (ply.GetEyeTraceNoCursor and ply:GetEyeTraceNoCursor() or ply:GetEyeTrace())
        local ent = trace and trace.Entity
        return IsValid(ent) and #P.Materials(ent) > 0 and ent or nil
    end
    local function rebuild(target)
        list:Clear() rows, rowUpdates = {}, {}
        current = IsValid(target) and target or nil
        selected, signature, family, files = nil, nil, nil, nil
        local default, seen
        for _, row in ipairs(P.Materials(current)) do
            rows[#rows + 1] = row
            local button = list:Add("DButton")
            button:Dock(TOP) button:SetTall(64) button:DockMargin(0, 0, 0, 4)
            button:SetText("")
            local image = vgui.Create("DImage", button) image:Dock(LEFT) image:SetWide(60)
            local label = vgui.Create("DLabel", button) label:Dock(FILL) label:DockMargin(6, 0, 0, 0) label:SetWrap(true) label:SetDark(true)
            local pictured = false
            local function update()
                local info = P.Effective(row)
                local text, group, detail = P.Describe(info, P.State(row))
                if info.hash and not pictured then
                    pictured = true
                    local made = picture(row)
                    if made then image:SetMaterial(made) end
                end
                -- Short lines (a wrapped line lost its first letter in the game's labels).
                local lines = {tostring(row.label), detail and group or text}
                if detail then lines[#lines + 1] = detail end
                if info.hash then lines[#lines + 1] = info.hash end
                label:SetText(table.concat(lines, "\n"))
                return info, group
            end
            rowUpdates[#rowUpdates + 1] = update
            local info = update()
            button.DoClick = function()
                selected, signature, family, files = row, nil, nil, nil
                P.Action(row, "options")
            end
            -- The first drawn material, else the first the native view has seen.
            if not default and info.hash then default = button end
            if not seen and (P.State(row).identity or "") ~= "" then seen = button end
        end
        default = default or seen
        if default then default.DoClick() list:ScrollToChild(default) else status:SetText(L("Select a material")) end
        if not current then summary:SetText(L("No character: spawn one, or look at one and list it.")) end
    end
    -- The characters in the game. The spawn menu builds this page once, so the list follows them while it stays
    -- built: a character spawned later appears, a removed one goes, and the page never lists a removed one.
    local targetsKey, filling = nil, false
    local function fillCharacters(prefer)
        local targets = P.Targets()
        local want = IsValid(prefer) and prefer or current
        local keys, index = {}, nil
        for number, target in ipairs(targets) do
            keys[#keys + 1] = entityKey(target.entity) .. "=" .. tostring(target.label)
            if target.entity == want then index = number end
        end
        index = index or (#targets > 0 and 1 or nil)
        local key = table.concat(keys, ",") .. "|" .. tostring(index)
        if key ~= targetsKey then
            targetsKey = key
            filling = true
            characters:Clear()
            for _, target in ipairs(targets) do characters:AddChoice(target.label, target.entity) end
            if index then characters:ChooseOptionID(index) end
            filling = false
        end
        return index and targets[index].entity or nil
    end
    characters.OnSelect = function(_, _, _, target) if not filling then rebuild(target) end end
    -- The character looked at, or the one shown when the eyes are on no character (the spawn menu is usually open).
    local refresh = panel:Button(L("List looked-at character")) refresh.DoClick = function() rebuild(fillCharacters(lookedAt())) end
    families.OnSelect = function(_, _, _, data) family = data if data then layout:ChooseOptionID(data.layout + 1) end end
    local function chosen(combo) local _, data = combo:GetSelected() return data or "" end
    local useFamily = panel:Button(L("Use selected family"))
    useFamily.DoClick = function() if family then P.Action(selected, "maps", family) end end
    local useFiles = panel:Button(L("Use individual maps"))
    useFiles.DoClick = function()
        local _, gameLayout = layout:GetSelected()
        P.Action(selected, "maps", {normal=chosen(normal), packed=chosen(packed), emission=chosen(emission), layout=gameLayout or 0})
    end
    local none = panel:Button(L("No game maps for this texture")) none.DoClick = function() P.Action(selected, "none") end
    local automatic = panel:Button(L("Return to automatic")) automatic.DoClick = function() P.Action(selected, "automatic") end
    local nextPoll = 0
    if not panel.RTXGamePBRThinkInstalled then
        panel.RTXGamePBRThinkInstalled = true
        panel.RTXGamePBRBaseThink = panel.Think
    end
    panel.Think = function(self)
        if self.RTXGamePBRBaseThink then self:RTXGamePBRBaseThink() end
        if RealTime() < nextPoll then return end
        nextPoll = RealTime() + .5
        local wanted = fillCharacters()
        if wanted ~= current then rebuild(wanted) end
        local counts, order = {}, {}
        for _, update in ipairs(rowUpdates) do
            local _, group = update()
            if not counts[group] then counts[group] = 0 order[#order + 1] = group end
            counts[group] = counts[group] + 1
        end
        if current then
            local lines = {}
            for _, group in ipairs(order) do lines[#lines + 1] = string.format("%d × %s", counts[group], group) end
            summary:SetText(table.concat(lines, "\n"))
        end
        if not selected then return end
        local view = P.State(selected)
        local info = P.Effective(selected)
        status:SetText(tostring(selected.label) .. "\n" .. string.format(L("In effect: %s"), (P.Describe(info, view))) .. "\n" ..
            (info.hash and string.format(L("Texture hash %s"), info.hash) or L("Not drawn yet")) .. "\n" ..
            L("Game maps") .. ": " .. L(view.state or "waiting") .. (isstring(view.family) and view.family ~= "" and (" " .. view.family) or "") ..
            (view.error and ("\n" .. view.error) or ""))
        local key = tostring(selected.name) .. ":" .. #(view.choices or {}) .. ":" .. #(view.files or {})
        if signature == key then return end
        signature = key families:Clear() normal:Clear() packed:Clear() emission:Clear()
        for index, choice in ipairs(view.choices or {}) do
            families:AddChoice(choice.name, choice)
            if choice.name == view.family then families:ChooseOptionID(index) end
        end
        for _, combo in ipairs({normal, packed, emission}) do
            combo:AddChoice(L("None"), "")
            for _, path in ipairs(view.files or {}) do combo:AddChoice(path, path) end
            combo:ChooseOptionID(1)
        end
    end
    rebuild(fillCharacters(lookedAt()))
end
hook.Add("PopulateToolMenu", "RTXImportedGamePBR", function()
    spawnmenu.AddToolMenuOption("Utilities", "RTX Remix", "RTX_ImportedGamePBR", L("Imported game PBR"), "", "", P.Build)
end)
concommand.Add("rtx_topbr_game_editor", function()
    local frame = vgui.Create("DFrame") frame:SetSize(math.min(620, ScrW()-40), math.min(820, ScrH()-40)) frame:Center()
    P.Frame = frame
    frame:SetTitle(L("Imported game PBR")) frame:MakePopup()
    local scroll = vgui.Create("DScrollPanel", frame) scroll:Dock(FILL)
    local panel = vgui.Create("DForm", scroll) panel:SetName(L("Imported game PBR")) panel:Dock(TOP)
    if NATIVELOADER_I18N then NATIVELOADER_I18N.PreparePanel(panel) end
    P.Build(panel)
end)

end
-- END R12 IMPORTED GAME PBR PANEL

-- =============================================================================
-- Surface PBR v2: 3D crosshair UV picker & interactive Sub-Region PBR Editor
-- =============================================================================
local function RayTriUV(ro, rd, p0, p1, p2, u0, v0, u1, v1, u2, v2)
    local e1, e2 = p1 - p0, p2 - p0
    local h = rd:Cross(e2)
    local a = e1:Dot(h)
    if a > -1e-6 and a < 1e-6 then return nil end
    local f = 1 / a
    local s = ro - p0
    local u = f * s:Dot(h)
    if u < 0 or u > 1 then return nil end
    local q = s:Cross(e1)
    local v = f * rd:Dot(q)
    if v < 0 or u + v > 1 then return nil end
    local t = f * e2:Dot(q)
    if t <= 0 then return nil end
    local w = 1 - u - v
    return t, w * u0 + u * u1 + v * u2, w * v0 + u * v1 + v * v2
end

-- Skins a bind-pose MeshVertex into world space using live * pose-to-bone matrices
-- (same convention as cl_58_meshuv.lua::WorldPositions), falling back to ent:LocalToWorld.
local function SkinVertWorld(ent, skinMats, cache, v)
    local hit = cache[v]
    if hit then return hit end
    local p = v.pos
    local out
    if skinMats and istable(v.weights) then
        local acc, total = Vector(0, 0, 0), 0
        for _, bw in ipairs(v.weights) do
            local m = skinMats[bw.bone]
            if m then
                acc = acc + (m * p) * bw.weight
                total = total + bw.weight
            end
        end
        if total > 0.001 then
            out = acc / total
        end
    end
    if not out then out = ent:LocalToWorld(p) end
    cache[v] = out
    return out
end

-- Traces the player's crosshair against the aimed entity's skinned model mesh to obtain exact (material, model, u, v).
function RTXToPBR.PickUV()
    local ply = LocalPlayer()
    if not IsValid(ply) then return nil end
    local trace = ply.GetEyeTraceNoCursor and ply:GetEyeTraceNoCursor() or ply:GetEyeTrace()
    if not trace or not trace.Hit then return nil end
    local ent = trace.Entity
    local model = IsValid(ent) and not ent:IsWorld() and ent:GetModel() or nil
    if model and string.find(model, "%.[mM][dD][lL]$") and util and util.GetModelMeshes and ent.LocalToWorld then
        local meshes, binds = util.GetModelMeshes(model, 0, 0)
        if istable(meshes) then
            if ent.SetupBones then ent:SetupBones() end
            local skinMats = nil
            local bones = ent.GetBoneCount and ent:GetBoneCount() or 0
            if bones > 1 and istable(binds) and ent.GetBoneMatrix then
                local built, found = {}, 0
                for b = 0, bones - 1 do
                    local bp = binds[b] or binds[tostring(b)]
                    local live = ent:GetBoneMatrix(b)
                    if istable(bp) and bp.matrix and live then
                        built[b] = live * bp.matrix
                        found = found + 1
                    end
                end
                if found > 0 then skinMats = built end
            end
            local ro = ply:EyePos()
            local rd = ply:EyeAngles():Forward()
            local skinned = {}
            local bestT, bestMat, bestU, bestV = math.huge, nil, 0.5, 0.5
            for _, m in ipairs(meshes) do
                local tris = m.triangles
                if istable(tris) then
                    for i = 1, #tris - 2, 3 do
                        local v0, v1, v2 = tris[i], tris[i + 1], tris[i + 2]
                        local p0 = SkinVertWorld(ent, skinMats, skinned, v0)
                        local p1 = SkinVertWorld(ent, skinMats, skinned, v1)
                        local p2 = SkinVertWorld(ent, skinMats, skinned, v2)
                        local t, u, v = RayTriUV(ro, rd, p0, p1, p2,
                            v0.u or 0, v0.v or 0, v1.u or 0, v1.v or 0, v2.u or 0, v2.v or 0)
                        if t and t < bestT then
                            bestT, bestMat, bestU, bestV = t, m.material, u, v
                        end
                    end
                end
            end
            if bestMat then
                return {material = bestMat, model = model, u = bestU % 1, v = bestV % 1}
            end
        end
    end
    local names = RTXToPBR.LookedAt()
    if #names > 0 then
        return {material = names[1], model = model or "", u = 0.5, v = 0.5}
    end
    return nil
end

local REGION_PRESETS = {
    {"Auto / Keep", "", nil},
    {"Chrome", "chrome", {roughness = 0.06, metallic = 1.0, normal = 0.4}},
    {"Gold / Bare Metal", "metal", {roughness = 0.22, metallic = 0.95, normal = 1.0, anisotropy = 0.25}},
    {"Gunmetal", "gear", {roughness = 0.34, metallic = 0.85, normal = 1.0, anisotropy = 0.15}},
    {"Leather", "leather", {roughness = 0.32, metallic = 0.0, normal = 1.1}},
    {"Stockings / Silk", "stockings", {roughness = 0.36, metallic = 0.0, normal = 0.7, anisotropy = 0.25}},
    {"Matte Cloth", "fabric", {roughness = 0.82, metallic = 0.0, normal = 1.1}},
    {"Plastic", "plastic", {roughness = 0.38, metallic = 0.0, normal = 0.6}},
    {"Gem / Iridescent", "gem", {roughness = 0.06, metallic = 0.0, normal = 0.4, thinFilm = true, thinFilmThickness = 340}},
    {"Emissive Glow", "lamp", {roughness = 0.25, metallic = 0.0, emissive = 2.0}},
    {"Leave Original (Skin/Face)", "", {original = true}},
}

local function FormatRuleSummary(r)
    local mode = r.mode or "island"
    local sel = mode == "all" and "All"
        or mode == "island" and ("Island #" .. tostring(r.island or 0))
        or mode == "hsv" and string.format("HSV H=%.0f..%.0f", r.hMin or 0, r.hMax or 360)
        or mode == "island_hsv" and string.format("Isl#%d + HSV", r.island or 0)
        or string.format("Rect %.2f,%.2f", r.u0 or 0, r.v0 or 0)
    local eff = r.original and "Original"
        or (isstring(r.preset) and r.preset ~= "" and r.preset or "Custom")
    return (isstring(r.name) and r.name ~= "" and (r.name .. " | ") or "") .. sel .. " -> " .. eff
end

-- Interactive 2D texture + UV-island + HSV magic-wand Sub-Region PBR Editor.
-- All mutable window state lives inside the `ui` table to avoid LuaJIT open-local GC hazards.
function RTXToPBR.OpenRegionEditor(materialName, modelPath, hitU, hitV)
    local p = GetProcessor()
    if not (p and p.LookSurface and p.GetRegionRules and p.SetRegionRules) then
        Say("Surface PBR v2 native module is not loaded.")
        return
    end
    local picked = (not materialName or materialName == "") and RTXToPBR.PickUV() or nil
    local mat = (materialName and materialName ~= "") and materialName or (picked and picked.material) or ""
    if mat == "" then
        Say("Aim at a surface or pass a material: rtx_pbr_regions <material>")
        return
    end
    local view = p.LookSurface(mat) or {}
    local tex = (isstring(view.texture) and view.texture ~= "") and view.texture or mat
    local mdl = (isstring(modelPath) and modelPath ~= "") and modelPath
        or (picked and picked.model) or (isstring(view.model) and view.model) or ""
    local u0 = isnumber(hitU) and hitU or (picked and picked.u) or 0.5
    local v0 = isnumber(hitV) and hitV or (picked and picked.v) or 0.5

    local ui = {
        material = mat,
        texture = tex,
        model = mdl,
        rules = {},
        selectedIdx = 0,
        uv = p.InspectTextureUV and p.InspectTextureUV(mdl, mat, u0, v0) or {ok = false, islands = {}, hitIsland = 0},
        pickedH = 45, pickedS = 0.6, pickedV = 0.7, pickedR = 220, pickedG = 180, pickedB = 60,
        hueTol = 22, satTol = 0.28, valTol = 0.30,
        dragStart = nil,
        filling = false,
    }
    if ui.uv.texture and ui.uv.texture ~= "" then ui.texture = ui.uv.texture end
    local rawJson = p.GetRegionRules(ui.texture)
    if isstring(rawJson) and rawJson ~= "" and util and util.JSONToTable then
        local decoded = util.JSONToTable(rawJson)
        if istable(decoded) then ui.rules = decoded end
    end

    if IsValid(RTXToPBR.RegionFrame) then RTXToPBR.RegionFrame:Remove() end
    local frame = vgui.Create("DFrame")
    RTXToPBR.RegionFrame = frame
    frame:SetSize(math.min(920, ScrW() - 40), math.min(680, ScrH() - 40))
    frame:Center()
    frame:SetTitle("Surface PBR Sub-Region Editor — " .. ui.texture)
    frame:MakePopup()

    local left = vgui.Create("DPanel", frame)
    left:Dock(LEFT)
    left:SetWide(420)
    left:DockMargin(4, 4, 4, 4)

    local infoLabel = vgui.Create("DLabel", left)
    infoLabel:Dock(TOP)
    infoLabel:SetTall(44)
    infoLabel:DockMargin(6, 4, 6, 4)
    infoLabel:SetWrap(true)
    infoLabel:SetText(string.format("Texture: %s\nUV Islands: %d (Hit #%d)  |  Click texture to pick island / color; drag for UV rect.",
        ui.texture, #(ui.uv.islands or {}), ui.uv.hitIsland or 0))

    local canvas = vgui.Create("DButton", left)
    canvas:Dock(TOP)
    canvas:SetSize(400, 400)
    canvas:DockMargin(8, 4, 8, 4)
    canvas:SetText("")
    ui.previewMat = CreateMaterial("rtx_pbr_region_prev_" .. util.CRC(ui.texture), "UnlitGeneric", {["$basetexture"] = ui.texture})

    local swatch = vgui.Create("DPanel", left)
    swatch:Dock(TOP)
    swatch:SetTall(36)
    swatch:DockMargin(8, 6, 8, 4)
    swatch.Paint = function(_, w, h)
        surface.SetDrawColor(32, 32, 36, 255)
        surface.DrawRect(0, 0, w, h)
        surface.SetDrawColor(ui.pickedR, ui.pickedG, ui.pickedB, 255)
        surface.DrawRect(4, 4, 48, h - 8)
        draw.SimpleText(string.format("Picked HSV: H=%.0f°  S=%.2f  V=%.2f  (Click canvas to sample)",
            ui.pickedH, ui.pickedS, ui.pickedV), "DermaDefault", 60, h * 0.5, Color(235, 235, 235), TEXT_ALIGN_LEFT, TEXT_ALIGN_CENTER)
    end

    local right = vgui.Create("DScrollPanel", frame)
    right:Dock(FILL)
    right:DockMargin(4, 4, 4, 4)

    local listBox = vgui.Create("DListView", right)
    listBox:Dock(TOP)
    listBox:SetTall(110)
    listBox:SetMultiSelect(false)
    listBox:AddColumn("Active sub-region rules (applied top to bottom)")

    local btnRow = vgui.Create("DPanel", right)
    btnRow:Dock(TOP)
    btnRow:SetTall(28)
    btnRow:DockMargin(0, 4, 0, 6)
    btnRow.Paint = function() end
    local addBtn = vgui.Create("DButton", btnRow)
    addBtn:Dock(LEFT) addBtn:SetWide(110) addBtn:SetText("+ Add Rule")
    local delBtn = vgui.Create("DButton", btnRow)
    delBtn:Dock(LEFT) delBtn:SetWide(90) delBtn:DockMargin(6, 0, 0, 0) delBtn:SetText("Remove")
    local clearBtn = vgui.Create("DButton", btnRow)
    clearBtn:Dock(LEFT) clearBtn:SetWide(90) clearBtn:DockMargin(6, 0, 0, 0) clearBtn:SetText("Clear All")
    local applyBtn = vgui.Create("DButton", btnRow)
    applyBtn:Dock(RIGHT) applyBtn:SetWide(135) applyBtn:SetText("Apply & Reload")

    local form = vgui.Create("DForm", right)
    form:Dock(TOP)
    form:SetName("Selected Rule Properties")

    local nameEntry = form:TextEntry("Rule Name")
    local modeCombo = form:ComboBox("Selection Mode")
    if modeCombo.SetSortItems then modeCombo:SetSortItems(false) end
    local MODES = {
        {"UV Island", "island"},
        {"UV Island + Color (Magic Wand)", "island_hsv"},
        {"Color Range (HSV)", "hsv"},
        {"UV Rectangle (Drag)", "rect"},
        {"Whole Texture", "all"},
    }
    for _, m in ipairs(MODES) do modeCombo:AddChoice(m[1], m[2]) end

    local islandSlider = form:NumSlider("UV Island #", nil, 0, math.max(1, #(ui.uv.islands or {})), 0)
    local hueTolSlider = form:NumSlider("Color Hue Tol (°)", nil, 4, 90, 0)
    local satTolSlider = form:NumSlider("Color Sat Tol", nil, 0.05, 0.80, 2)
    local valTolSlider = form:NumSlider("Color Val Tol", nil, 0.05, 0.80, 2)

    local presetCombo = form:ComboBox("Material Preset")
    if presetCombo.SetSortItems then presetCombo:SetSortItems(false) end
    for i, pr in ipairs(REGION_PRESETS) do presetCombo:AddChoice(pr[1], i) end

    local origCheck = form:CheckBox("Leave Original (Protect Skin / Face)")
    local roughSlider = form:NumSlider("Roughness", nil, 0.04, 1.0, 2)
    local metalSlider = form:NumSlider("Metallic", nil, 0.0, 1.0, 2)
    local normalSlider = form:NumSlider("Normal Strength", nil, 0.0, 2.5, 2)
    local heightSlider = form:NumSlider("Height / POM", nil, 0.0, 0.015, 4)
    local anisoSlider = form:NumSlider("Anisotropy", nil, -1.0, 1.0, 2)
    local thinCheck = form:CheckBox("Enable Thin Film (Iridescence)")
    local thinSlider = form:NumSlider("Thin Film (nm)", nil, 150, 600, 0)
    local emitSlider = form:NumSlider("Emissive Glow", nil, 0.0, 5.0, 2)

    local function CurRule()
        return ui.selectedIdx >= 1 and ui.rules[ui.selectedIdx] or nil
    end

    local function RefreshList()
        listBox:Clear()
        for i, r in ipairs(ui.rules) do
            local line = listBox:AddLine(FormatRuleSummary(r))
            line.ruleIdx = i
        end
        if ui.selectedIdx >= 1 and ui.selectedIdx <= #ui.rules then
            listBox:SelectItem(listBox:GetLine(ui.selectedIdx))
        end
    end

    local function SyncForm()
        local r = CurRule()
        ui.filling = true
        if r then
            nameEntry:SetValue(r.name or "")
            for i, m in ipairs(MODES) do if m[2] == (r.mode or "island") then modeCombo:ChooseOptionID(i) break end end
            islandSlider:SetValue(r.island or 0)
            hueTolSlider:SetValue(ui.hueTol)
            satTolSlider:SetValue(ui.satTol)
            valTolSlider:SetValue(ui.valTol)
            origCheck:SetChecked(r.original == true)
            roughSlider:SetValue((r.roughness and r.roughness >= 0) and r.roughness or 0.35)
            metalSlider:SetValue((r.metallic and r.metallic >= 0) and r.metallic or 0.0)
            normalSlider:SetValue((r.normal and r.normal >= 0) and r.normal or 1.0)
            heightSlider:SetValue((r.height and r.height >= 0) and r.height or 0.0)
            anisoSlider:SetValue((r.anisotropy and r.anisotropy >= -1.5) and r.anisotropy or 0.0)
            thinCheck:SetChecked(r.thinFilm == true)
            thinSlider:SetValue(r.thinFilmThickness or 300)
            emitSlider:SetValue((r.emissive and r.emissive >= 0) and r.emissive or 0.0)
        end
        ui.filling = false
    end

    local function UpdateHsvWindow(r)
        r.hMin = (ui.pickedH - ui.hueTol) % 360
        r.hMax = (ui.pickedH + ui.hueTol) % 360
        r.sMin = math.max(0, ui.pickedS - ui.satTol)
        r.sMax = math.min(1, ui.pickedS + ui.satTol)
        r.vMin = math.max(0, ui.pickedV - ui.valTol)
        r.vMax = math.min(1, ui.pickedV + ui.valTol)
    end

    local function PushRule(mode)
        local r = {
            name = "Region " .. tostring(#ui.rules + 1),
            mode = mode or ((#(ui.uv.islands or {}) > 0) and "island" or "hsv"),
            island = ui.uv.hitIsland or ((#(ui.uv.islands or {}) > 0) and 1 or 0),
            hMin = 0, hMax = 360, sMin = 0, sMax = 1, vMin = 0, vMax = 1, feather = 0.08,
            u0 = 0.1, v0 = 0.1, u1 = 0.4, v1 = 0.4,
            roughness = 0.28, metallic = 0.0, normal = 1.0,
        }
        UpdateHsvWindow(r)
        ui.rules[#ui.rules + 1] = r
        ui.selectedIdx = #ui.rules
        RefreshList()
        SyncForm()
    end

    canvas.Paint = function(_, w, h)
        surface.SetDrawColor(255, 255, 255, 255)
        surface.SetMaterial(ui.previewMat)
        surface.DrawTexturedRect(0, 0, w, h)
        local r = CurRule()
        local selIsl = r and (r.mode == "island" or r.mode == "island_hsv") and (r.island or 0) or 0
        for _, isl in ipairs(ui.uv.islands or {}) do
            local x0, y0 = math.floor(isl.u0 * w), math.floor(isl.v0 * h)
            local x1, y1 = math.ceil(isl.u1 * w), math.ceil(isl.v1 * h)
            if isl.id == selIsl then
                surface.SetDrawColor(40, 235, 255, 55)
                surface.DrawRect(x0, y0, math.max(2, x1 - x0), math.max(2, y1 - y0))
                surface.SetDrawColor(40, 235, 255, 255)
                surface.DrawOutlinedRect(x0, y0, math.max(2, x1 - x0), math.max(2, y1 - y0), 2)
            else
                surface.SetDrawColor(255, 255, 255, 80)
                surface.DrawOutlinedRect(x0, y0, math.max(2, x1 - x0), math.max(2, y1 - y0), 1)
            end
        end
        if r and r.mode == "rect" then
            local rx0, ry0 = math.floor(math.min(r.u0, r.u1) * w), math.floor(math.min(r.v0, r.v1) * h)
            local rx1, ry1 = math.ceil(math.max(r.u0, r.u1) * w), math.ceil(math.max(r.v0, r.v1) * h)
            surface.SetDrawColor(80, 255, 120, 60)
            surface.DrawRect(rx0, ry0, math.max(2, rx1 - rx0), math.max(2, ry1 - ry0))
            surface.SetDrawColor(80, 255, 120, 255)
            surface.DrawOutlinedRect(rx0, ry0, math.max(2, rx1 - rx0), math.max(2, ry1 - ry0), 2)
        end
    end

    canvas.OnMousePressed = function(self, code)
        if code ~= MOUSE_LEFT then return end
        local cx, cy = self:CursorPos()
        local cu, cv = math.Clamp(cx / math.max(1, self:GetWide()), 0, 1), math.Clamp(cy / math.max(1, self:GetTall()), 0, 1)
        if #ui.rules == 0 then PushRule() end
        local r = CurRule()
        if not r then return end
        if r.mode == "rect" then
            ui.dragStart = {u = cu, v = cv}
            r.u0, r.v0, r.u1, r.v1 = cu, cv, cu, cv
        else
            if p.InspectTextureUV and ui.model ~= "" then
                local hit = p.InspectTextureUV(ui.model, ui.material, cu, cv)
                if hit and hit.ok and (hit.hitIsland or 0) > 0 then
                    r.island = hit.hitIsland
                    ui.uv.hitIsland = hit.hitIsland
                end
            end
            if p.SampleTextureHSV then
                local c = p.SampleTextureHSV(ui.texture, cu, cv)
                if c and c.ok then
                    ui.pickedR, ui.pickedG, ui.pickedB = c.r or 0, c.g or 0, c.b or 0
                    ui.pickedH, ui.pickedS, ui.pickedV = c.h or 0, c.s or 0, c.v or 0
                    UpdateHsvWindow(r)
                end
            end
            RefreshList()
            SyncForm()
        end
    end

    canvas.OnCursorMoved = function(self, cx, cy)
        if not ui.dragStart then return end
        local r = CurRule()
        if not r or r.mode ~= "rect" then ui.dragStart = nil return end
        r.u1 = math.Clamp(cx / math.max(1, self:GetWide()), 0, 1)
        r.v1 = math.Clamp(cy / math.max(1, self:GetTall()), 0, 1)
    end
    canvas.OnMouseReleased = function() ui.dragStart = nil RefreshList() end

    listBox.OnRowSelected = function(_, _, row)
        if row and row.ruleIdx then ui.selectedIdx = row.ruleIdx SyncForm() end
    end
    addBtn.DoClick = function() PushRule() end
    delBtn.DoClick = function()
        if ui.selectedIdx >= 1 and ui.selectedIdx <= #ui.rules then
            table.remove(ui.rules, ui.selectedIdx)
            ui.selectedIdx = math.min(ui.selectedIdx, #ui.rules)
            RefreshList()
            SyncForm()
        end
    end
    clearBtn.DoClick = function()
        ui.rules = {} ui.selectedIdx = 0 RefreshList()
        if p.ClearRegionRules then p.ClearRegionRules(ui.texture) end
        Say("Cleared sub-region rules for " .. ui.texture)
    end
    applyBtn.DoClick = function()
        if not (util and util.TableToJSON) then return end
        local ok = p.SetRegionRules(ui.texture, util.TableToJSON(ui.rules, false))
        Say((ok and "Applied " or "Failed to apply ") .. tostring(#ui.rules) .. " sub-region rule(s) to " .. ui.texture)
    end

    nameEntry.OnChange = function(self) local r = CurRule() if not ui.filling and r then r.name = self:GetValue() RefreshList() end end
    modeCombo.OnSelect = function(_, _, _, val) local r = CurRule() if not ui.filling and r then r.mode = val RefreshList() end end
    islandSlider.OnValueChanged = function(_, val) local r = CurRule() if not ui.filling and r then r.island = math.floor(val + 0.5) RefreshList() end end
    hueTolSlider.OnValueChanged = function(_, val) ui.hueTol = val local r = CurRule() if not ui.filling and r then UpdateHsvWindow(r) RefreshList() end end
    satTolSlider.OnValueChanged = function(_, val) ui.satTol = val local r = CurRule() if not ui.filling and r then UpdateHsvWindow(r) end end
    valTolSlider.OnValueChanged = function(_, val) ui.valTol = val local r = CurRule() if not ui.filling and r then UpdateHsvWindow(r) end end
    presetCombo.OnSelect = function(_, _, _, idx)
        local r = CurRule()
        local pr = REGION_PRESETS[idx]
        if ui.filling or not r or not pr then return end
        r.preset = pr[2]
        r.original = false
        r.thinFilm = nil
        r.emissive = nil
        if pr[3] then
            for k, v in pairs(pr[3]) do r[k] = v end
        end
        RefreshList()
        SyncForm()
    end
    origCheck.OnChange = function(_, v) local r = CurRule() if not ui.filling and r then r.original = v RefreshList() end end
    roughSlider.OnValueChanged = function(_, v) local r = CurRule() if not ui.filling and r then r.roughness = math.Round(v, 3) end end
    metalSlider.OnValueChanged = function(_, v) local r = CurRule() if not ui.filling and r then r.metallic = math.Round(v, 3) end end
    normalSlider.OnValueChanged = function(_, v) local r = CurRule() if not ui.filling and r then r.normal = math.Round(v, 3) end end
    heightSlider.OnValueChanged = function(_, v) local r = CurRule() if not ui.filling and r then r.height = v > 0.0005 and math.Round(v, 4) or nil end end
    anisoSlider.OnValueChanged = function(_, v) local r = CurRule() if not ui.filling and r then r.anisotropy = math.abs(v) > 0.02 and math.Round(v, 2) or nil end end
    thinCheck.OnChange = function(_, v) local r = CurRule() if not ui.filling and r then r.thinFilm = v and true or nil end end
    thinSlider.OnValueChanged = function(_, v) local r = CurRule() if not ui.filling and r then r.thinFilmThickness = math.floor(v + 0.5) end end
    emitSlider.OnValueChanged = function(_, v) local r = CurRule() if not ui.filling and r then r.emissive = v > 0.02 and math.Round(v, 2) or nil end end

    if #ui.rules > 0 then ui.selectedIdx = 1 end
    RefreshList()
    SyncForm()
end

concommand.Add("rtx_pbr_regions", function(_, _, args)
    RTXToPBR.OpenRegionEditor(args[1], args[2])
end, nil, "Open the interactive Surface PBR sub-region editor for the looked-at or named material")

concommand.Add("rtx_pbr_uv", function()
    local p = GetProcessor()
    local picked = RTXToPBR.PickUV()
    if not picked then Say("Aim at a model surface first.") return end
    local res = p and p.InspectTextureUV and p.InspectTextureUV(picked.model, picked.material, picked.u, picked.v)
    if res and res.ok then
        Say(string.format("%s (%s): UV=(%.3f, %.3f) -> Island #%d of %d",
            picked.material, picked.model, picked.u, picked.v, res.hitIsland or 0, res.islandCount or 0))
    else
        Say(string.format("%s (%s): UV=(%.3f, %.3f) (no UV island map)", picked.material, picked.model, picked.u, picked.v))
    end
end, nil, "Inspect UV coordinates and UV island ID under the crosshair")

return RTXToPBR
