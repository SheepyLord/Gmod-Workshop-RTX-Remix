MMDVMDNPC = MMDVMDNPC or {}
-- Parsed-motion cache. Cleared unconditionally when this file (re)loads: the
-- cache validity key is mtime+path+realm only, so an autorefresh that changes
-- read_motion_file itself (new fields, new parsing) would otherwise keep
-- serving objects in the OLD shape — and MotionMetadata would then persist
-- that stale shape into _meta_index.dat under the new schema stamp.
MMDVMDNPC.Cache = {}
-- The same without their tracks, for playback (LoadMotionForPlayback).
MMDVMDNPC.PlaybackMotions = {}
MMDVMDNPC.FlexAliases = MMDVMDNPC.FlexAliases or nil
MMDVMDNPC.FlexOverrides = MMDVMDNPC.FlexOverrides or nil
MMDVMDNPC.FlexOverrideUnassigned = MMDVMDNPC.FlexOverrideUnassigned or "__mmd_vmd_npc_unassigned__"

local EXPECTED_FORMAT = "mmd_vmd_npc_parent_corrected_axis_v1"
local FLEX_MAPPING_DATA_PATH = "mmd_vmd_npc/flex_mapping_table.json"
local FLEX_MAPPING_STATIC_PATH = "data_static/mmd_vmd_npc/flex_mapping_table.json"
local STATIC_MOTION_ROOT = "data_static/" .. MMDVMDNPC.MotionRoot
local FLEX_OVERRIDE_UNASSIGNED = MMDVMDNPC.FlexOverrideUnassigned

local function number_or(value, fallback)
    local out = tonumber(value)
    if out == nil then return fallback end
    return out
end

local function validate_key(raw, trackName)
    if not istable(raw) then
        return nil, "bad keyframe in " .. trackName
    end

    return {
        frame = number_or(raw[1], 0),
        x = number_or(raw[2], 0),
        y = number_or(raw[3], 0),
        z = number_or(raw[4], 0),
        px = number_or(raw[5], 0),
        py = number_or(raw[6], 0),
        pz = number_or(raw[7], 0),
    }
end

-- A track's keys, each checked, in the order of their frames. The writer's are in order already: sorting six thousand of
-- them again took longer than reading them. pace: called now and then (a load in slices).
-- A load in slices (MotionForBuild) keeps what it is making here as well, not only on the stack of its coroutine.
local held
local function hold(value)
    if held then held[#held + 1] = value end
    return value
end

local function normalize_keys(list, validate, name, pace)
    local keys, ordered, last = hold({}), true, nil
    for _, rawKey in ipairs(list) do
        local key, err = validate(rawKey, name)
        if not key then return nil, err end
        if last and key.frame <= last then ordered = false end
        last = key.frame
        keys[#keys + 1] = key
        if pace and #keys % 512 == 0 then pace() end
    end
    if not ordered then table.sort(keys, function(a, b) return a.frame < b.frame end) end
    return keys
end

local function normalize_track(raw, index, pace)
    if not istable(raw) then return nil, "bad bone track" end

    local source = tostring(raw.g or raw.target or raw.source or "")
    local mmd = tostring(raw.m or raw.mmd or "")
    if source == "" then
        return nil, "bone track has no target GMod bone: " .. mmd
    end

    local keys, err = normalize_keys(raw.k or raw.keys or {}, validate_key, mmd ~= "" and mmd or source, pace)
    if not keys then return nil, err end
    if #keys <= 0 then
        return nil, "bone track has no keyframes: " .. source
    end

    return {
        index = index,
        source = source,
        mmd = mmd,
        role = tostring(raw.role or ""),
        keys = keys,
    }
end

local function validate_flex_key(raw, trackName)
    if not istable(raw) then
        return nil, "bad flex keyframe in " .. trackName
    end

    return {
        frame = number_or(raw[1], 0),
        weight = math.Clamp(number_or(raw[2], 0), 0, 1),
    }
end

local function normalize_flex_track(raw, index, pace)
    if not istable(raw) then return nil, "bad flex track" end

    local source = tostring(raw.g or raw.target or raw.source or raw.flex or "")
    local mmd = tostring(raw.m or raw.mmd or "")
    if source == "" then
        return nil, "flex track has no target Source flex: " .. mmd
    end

    local keys, err = normalize_keys(raw.k or raw.keys or {}, validate_flex_key, mmd ~= "" and mmd or source, pace)
    if not keys then return nil, err end
    if #keys <= 0 then
        return nil, "flex track has no keyframes: " .. source
    end

    return {
        index = index,
        source = source,
        mmd = mmd,
        keys = keys,
    }
end

local function normalize_flex_name(name)
    name = string.lower(tostring(name or ""))
    name = string.gsub(name, "[%s_%-]+", "")
    return name
end

local function exact_flex_on_entity(ent, flexName)
    if not IsValid(ent) or not ent.GetFlexNum or not ent.GetFlexName then return nil, nil end

    flexName = tostring(flexName or "")
    if flexName == "" then return nil, nil end

    local controllers = MMDVMDNPC.ModelFlexList(ent)
    for _, target in ipairs(controllers) do
        local flexID, current = target.id, target.name
        if current == flexName then
            return flexID, current
        end
    end

    local wantedLower = string.lower(flexName)
    for _, target in ipairs(controllers) do
        local flexID, current = target.id, target.name
        if string.lower(current) == wantedLower then
            return flexID, current
        end
    end

    return nil, nil
end

function MMDVMDNPC.FindExactFlexOnEntity(ent, flexName)
    return exact_flex_on_entity(ent, flexName)
end

-- A Model Hotloader character's mappings are kept under its build model (sv_skeletons.lua,
-- ADR 0259), like its builds: they follow it across sizes, imports and updates.
local function flex_override_model_key(modelPath)
    if MMDVMDNPC.BuildModelKey then modelPath = MMDVMDNPC.BuildModelKey(modelPath) end
    modelPath = string.lower(tostring(modelPath or ""))
    modelPath = string.gsub(modelPath, "\\", "/")
    return modelPath
end

function MMDVMDNPC.FlexOverrideModelKey(modelPath)
    return flex_override_model_key(modelPath)
end

function MMDVMDNPC.LoadFlexOverrides()
    if MMDVMDNPC.FlexOverrides then return MMDVMDNPC.FlexOverrides end

    local raw = file.Read(MMDVMDNPC.FlexOverridePath or (MMDVMDNPC.SettingsRoot .. "/flex_overrides.json"), "DATA")
    local parsed = raw and util.JSONToTable(raw) or nil
    MMDVMDNPC.FlexOverrides = istable(parsed) and parsed or {}
    return MMDVMDNPC.FlexOverrides
end

function MMDVMDNPC.SaveFlexOverrides()
    file.CreateDir(MMDVMDNPC.DataRoot)
    file.CreateDir(MMDVMDNPC.SettingsRoot)
    file.Write(
        MMDVMDNPC.FlexOverridePath or (MMDVMDNPC.SettingsRoot .. "/flex_overrides.json"),
        util.TableToJSON(MMDVMDNPC.LoadFlexOverrides(), false)
    )
end

-- A saved mapping is one model flex name (a plain string, the original
-- format) or a list of them when one morph drives several flexes.
local function override_flex_names(value)
    if istable(value) then
        local names = {}
        for _, name in ipairs(value) do
            name = tostring(name or "")
            if name ~= "" then names[#names + 1] = name end
        end
        return #names > 0 and names or nil
    end
    if value == nil then return nil end
    value = tostring(value)
    if value == "" then return nil end
    return { value }
end

-- Every model flex name saved for this morph (or the unassigned sentinel), or
-- nil when it has no manual mapping.
function MMDVMDNPC.FlexOverrideTargetsForModel(modelPath, sourceName, mmdName)
    local modelKey = flex_override_model_key(modelPath)
    if modelKey == "" then return nil end

    local modelOverrides = MMDVMDNPC.LoadFlexOverrides()[modelKey]
    if not istable(modelOverrides) then return nil end

    sourceName = tostring(sourceName or "")
    mmdName = tostring(mmdName or "")

    local function lookup(map, key)
        if not istable(map) or key == "" then return nil end
        return override_flex_names(map[key])
    end

    local saved = lookup(modelOverrides.by_mmd, mmdName)
        or lookup(modelOverrides.by_source, sourceName)
        or lookup(modelOverrides.by_mmd_norm, normalize_flex_name(mmdName))
        or lookup(modelOverrides.by_source_norm, normalize_flex_name(sourceName))
    if saved then return saved end
    local legacy = (MMDVMDNPC.MorphSemantics().legacy or {})[mmdName]
    if legacy then
        return lookup(modelOverrides.by_source, legacy)
            or lookup(modelOverrides.by_source_norm, normalize_flex_name(legacy))
    end
end

function MMDVMDNPC.FlexOverrideForModel(modelPath, sourceName, mmdName)
    local names = MMDVMDNPC.FlexOverrideTargetsForModel(modelPath, sourceName, mmdName)
    return names and names[1] or nil
end

-- flexNames: one model flex name or a list of them.
function MMDVMDNPC.SetFlexOverrideForModel(modelPath, mmdName, sourceName, flexNames)
    local modelKey = flex_override_model_key(modelPath)
    local names = override_flex_names(flexNames)
    mmdName = tostring(mmdName or "")
    sourceName = tostring(sourceName or "")

    if modelKey == "" or not names then return false end
    -- One flex stays a plain string so older addon versions still read it.
    local function stored()
        if #names == 1 then return names[1] end
        local copy = {}
        for i, name in ipairs(names) do copy[i] = name end
        return copy
    end

    local overrides = MMDVMDNPC.LoadFlexOverrides()
    local modelOverrides = overrides[modelKey] or {}
    modelOverrides.by_mmd = istable(modelOverrides.by_mmd) and modelOverrides.by_mmd or {}
    modelOverrides.by_source = istable(modelOverrides.by_source) and modelOverrides.by_source or {}
    modelOverrides.by_mmd_norm = istable(modelOverrides.by_mmd_norm) and modelOverrides.by_mmd_norm or {}
    modelOverrides.by_source_norm = istable(modelOverrides.by_source_norm) and modelOverrides.by_source_norm or {}

    if mmdName ~= "" then
        modelOverrides.by_mmd[mmdName] = stored()
        modelOverrides.by_mmd_norm[normalize_flex_name(mmdName)] = stored()
    end
    if sourceName ~= "" then
        modelOverrides.by_source[sourceName] = stored()
        modelOverrides.by_source_norm[normalize_flex_name(sourceName)] = stored()
    end

    overrides[modelKey] = modelOverrides
    MMDVMDNPC.SaveFlexOverrides()
    if MMDVMDNPC.NoteBuildModel then MMDVMDNPC.NoteBuildModel(modelPath) end
    return true
end

function MMDVMDNPC.SetFlexUnassignedForModel(modelPath, mmdName, sourceName)
    return MMDVMDNPC.SetFlexOverrideForModel(modelPath, mmdName, sourceName, FLEX_OVERRIDE_UNASSIGNED)
end

function MMDVMDNPC.ClearFlexOverrideForModel(modelPath, mmdName, sourceName)
    local modelKey = flex_override_model_key(modelPath)
    if modelKey == "" then return false end

    local overrides = MMDVMDNPC.LoadFlexOverrides()
    local modelOverrides = overrides[modelKey]
    if not istable(modelOverrides) then return false end

    mmdName = tostring(mmdName or "")
    sourceName = tostring(sourceName or "")

    -- Track whether anything actually existed: returning true for a no-op made
    -- "Clear Mapping" report success on morphs that had no saved mapping.
    local removedAny = false
    local function drop(map, key)
        if istable(map) and key ~= "" and map[key] ~= nil then
            map[key] = nil
            removedAny = true
        end
    end
    drop(modelOverrides.by_mmd, mmdName)
    drop(modelOverrides.by_source, sourceName)
    drop(modelOverrides.by_mmd_norm, mmdName ~= "" and normalize_flex_name(mmdName) or "")
    drop(modelOverrides.by_source_norm, sourceName ~= "" and normalize_flex_name(sourceName) or "")
    local legacy = (MMDVMDNPC.MorphSemantics().legacy or {})[mmdName]
    if legacy then
        drop(modelOverrides.by_source, legacy)
        drop(modelOverrides.by_source_norm, normalize_flex_name(legacy))
    end

    if not removedAny then return false end
    MMDVMDNPC.SaveFlexOverrides()
    return true
end

function MMDVMDNPC.LoadFlexAliases()
    if MMDVMDNPC.FlexAliases then return MMDVMDNPC.FlexAliases end

    local aliases = {}
    local raw = file.Read(FLEX_MAPPING_DATA_PATH, "DATA")
    if not raw then
        raw = file.Read(FLEX_MAPPING_STATIC_PATH, "GAME")
    end

    local parsed = raw and util.JSONToTable(raw) or nil
    local rows = istable(parsed) and (istable(parsed.aliases) and parsed.aliases or parsed) or {}

    local function ingest_alias_row(values)
        if not istable(values) then return end
        if #values > 0 then
            local canonical = values[1]
            local row = aliases[canonical] or {}
            local seen = {}
            for _, value in ipairs(row) do
                seen[normalize_flex_name(value)] = true
            end
            for _, value in ipairs(values) do
                local key = normalize_flex_name(value)
                if key ~= "" and not seen[key] then
                    row[#row + 1] = value
                    seen[key] = true
                end
            end
            for _, value in ipairs(row) do
                aliases[value] = row
            end
            aliases[canonical] = row
        end
    end

    for _, values in ipairs(rows) do
        ingest_alias_row(values)
    end

    -- Existing DATA copies predate the corrected native names. Extend the
    -- in-memory aliases from the bundled table without rewriting user files.
    local bundled = util.JSONToTable(file.Read(FLEX_MAPPING_STATIC_PATH, "GAME") or "") or {}
    for _, values in ipairs(bundled.aliases or {}) do ingest_alias_row(values) end

    MMDVMDNPC.FlexAliases = aliases
    return aliases
end

-- One pass over an entity's flex names: exact, lowercase and normalized name
-- -> first flex id carrying it. Resolving every track of a motion against one
-- index replaces a GetFlexName scan per candidate name per track.
function MMDVMDNPC.BuildFlexIndex(ent)
    local index = { exact = {}, lower = {}, normalized = {}, names = {}, original = {}, controllers = {} }
    if not IsValid(ent) or not ent.GetFlexNum or not ent.GetFlexName then return index end

    index.controllers = MMDVMDNPC.ModelFlexList(ent)
    index.pmx = #MMDVMDNPC.ModelMorphs(ent) > 0
    for _, target in ipairs(index.controllers) do
        local flexID, name = target.id, target.name
        if target.original and target.original ~= "" then
            local matches = index.original[target.original] or {}
            matches[#matches + 1] = target
            index.original[target.original] = matches
        end
        index.names[flexID] = name
        if index.exact[name] == nil then index.exact[name] = flexID end
        local lower = string.lower(name)
        if index.lower[lower] == nil then index.lower[lower] = flexID end
        local normalized = normalize_flex_name(name)
        if normalized ~= "" and index.normalized[normalized] == nil then index.normalized[normalized] = flexID end
    end
    return index
end

local function flex_name_candidates(sourceName, mmdName)
    local candidates = {}
    local seen = {}
    local function add_candidate(name)
        name = tostring(name or "")
        local key = normalize_flex_name(name)
        if key ~= "" and not seen[key] then
            candidates[#candidates + 1] = name
            seen[key] = true
        end
    end

    -- Ordinary Source models keep the old semantic hints when an importer
    -- canonical was corrected. Hotloader identities were handled before here.
    local semantics = MMDVMDNPC.MorphSemantics()
    local standard = semantics.standard[mmdName]
    local legacy = (semantics.legacy or {})[mmdName]
    if legacy and standard and (sourceName == standard.source or sourceName == mmdName) then add_candidate(legacy) end
    add_candidate(sourceName)
    if standard then add_candidate(standard.source) end
    add_candidate(mmdName)
    local aliases = MMDVMDNPC.LoadFlexAliases()
    for _, alias in ipairs(aliases[sourceName] or {}) do
        add_candidate(alias)
    end
    for _, alias in ipairs(aliases[mmdName] or {}) do
        add_candidate(alias)
    end
    return candidates
end

-- Best single flex for the candidate names, in priority order: an exact (then
-- case-insensitive) name, then the engine's name lookup, then the lowest flex
-- id whose normalized name matches any candidate.
local function resolve_flex_candidates(ent, index, candidates)
    for _, name in ipairs(candidates) do
        local flexID = index.exact[name] or index.lower[string.lower(name)]
        if flexID ~= nil then return flexID end
    end

    if ent.GetFlexIDByName then
        for _, name in ipairs(candidates) do
            local flexID = ent:GetFlexIDByName(name)
            if flexID and flexID >= 0 then return flexID end
        end
    end

    local best
    for _, name in ipairs(candidates) do
        local flexID = index.normalized[normalize_flex_name(name)]
        if flexID ~= nil and (best == nil or flexID < best) then best = flexID end
    end
    return best
end

-- Sides a model may split a combined controller into ("eye_blink_happy" ->
-- "eye_blink_happy_left" + "eye_blink_happy_right"), compared normalized.
local FLEX_SIDE_SUFFIXES = {
    { "left", "right" },
    { "l", "r" },
    { "左", "右" },
}

local function resolve_flex_sides(index, candidates)
    for _, name in ipairs(candidates) do
        local base = normalize_flex_name(name)
        if base ~= "" then
            for _, sides in ipairs(FLEX_SIDE_SUFFIXES) do
                local left = index.normalized[base .. sides[1]]
                local right = index.normalized[base .. sides[2]]
                if left ~= nil and right ~= nil and left ~= right then
                    return left, right
                end
            end
        end
    end
    return nil, nil
end

-- Every model flex a motion flex track drives, as a list of { id, name }:
-- the manual mapping (one or more flexes) when it resolves on this model, else
-- the single best name match, else both one-sided halves of a combined
-- controller the model lacks. Empty when unresolved or unassigned.
-- index: optional MMDVMDNPC.BuildFlexIndex(ent) shared across tracks.
function MMDVMDNPC.ResolveFlexTargets(ent, sourceName, mmdName, index)
    if not IsValid(ent) then return {} end
    index = index or MMDVMDNPC.BuildFlexIndex(ent)
    sourceName = tostring(sourceName or "")
    mmdName = tostring(mmdName or "")

    local targets, seen = {}, {}
    local function add_target(flexID)
        if flexID ~= nil and flexID >= 0 and not seen[flexID] then
            seen[flexID] = true
            local name = index.names[flexID]
            if name == nil and ent.GetFlexName then name = tostring(ent:GetFlexName(flexID) or "") end
            targets[#targets + 1] = { id = flexID, name = name or "" }
        end
    end

    local override = ent.GetModel and MMDVMDNPC.FlexOverrideTargetsForModel(ent:GetModel() or "", sourceName, mmdName) or nil
    if override then
        for _, name in ipairs(override) do
            if name == FLEX_OVERRIDE_UNASSIGNED then return {} end
        end
        for _, name in ipairs(override) do
            local id = resolve_flex_candidates(ent, index, { name })
            if id == nil then return {}, "missing manual target" end
            add_target(id)
        end
        return targets, "manual"
    end

    local modelTargets, reason = MMDVMDNPC.ResolveModelMorph(ent, sourceName, mmdName, index)
    if modelTargets then return modelTargets, reason end

    local candidates = flex_name_candidates(sourceName, mmdName)
    local flexID = resolve_flex_candidates(ent, index, candidates)
    if flexID ~= nil then
        add_target(flexID)
        return targets
    end

    local left, right = resolve_flex_sides(index, candidates)
    add_target(left)
    add_target(right)
    return targets
end

-- First resolved flex (kept for callers that expect a single flex).
function MMDVMDNPC.ResolveFlexID(ent, sourceName, mmdName, index)
    local target = MMDVMDNPC.ResolveFlexTargets(ent, sourceName, mmdName, index)[1]
    if not target then return -1, "" end
    return target.id, target.name
end

-- Display text for a track's targets ("a" or "a + b").
function MMDVMDNPC.FlexTargetsLabel(targets)
    local names = {}
    for i, target in ipairs(targets or {}) do
        names[i] = tostring(target.name or "")
    end
    return table.concat(names, " + ")
end

-- Optional MMD camera track exported by the importer: entity-local eye
-- position (source units), local view angles (degrees) and vertical fov per
-- sampled key. Invalid tracks are dropped silently so old motions keep loading.
local MAX_CAMERA_KEYS = 20000

local function normalize_camera_track(raw)
    if not istable(raw) or not istable(raw.keys) then return nil end

    local keys = {}
    for _, rawKey in ipairs(raw.keys) do
        if istable(rawKey) then
            keys[#keys + 1] = {
                frame = math.max(0, math.floor(number_or(rawKey[1], 0))),
                x = number_or(rawKey[2], 0),
                y = number_or(rawKey[3], 0),
                z = number_or(rawKey[4], 0),
                p = number_or(rawKey[5], 0),
                yw = number_or(rawKey[6], 0),
                r = number_or(rawKey[7], 0),
                fov = math.Clamp(number_or(rawKey[8], 30), 1, 179),
            }
            if #keys >= MAX_CAMERA_KEYS then break end
        end
    end
    if #keys <= 0 then return nil end

    table.sort(keys, function(a, b) return a.frame < b.frame end)
    return {
        fps = math.max(1, math.floor(number_or(raw.fps, MMDVMDNPC.VMDFPS or 30))),
        frameStart = math.floor(number_or(raw.frame_start, keys[1].frame)),
        frameEnd = math.floor(number_or(raw.frame_end, keys[#keys].frame)),
        keyCount = #keys,
        keys = keys,
    }
end

local function motion_file_info(motionID)
    local path, id = MMDVMDNPC.MotionPath(motionID)
    if not path or not id then return nil end

    if file.Exists(path, "DATA") then
        return {
            id = id,
            path = path,
            realm = "DATA",
            isAddon = false,
            modified = file.Time(path, "DATA") or 0,
        }
    end

    local staticPath = STATIC_MOTION_ROOT .. "/" .. id .. MMDVMDNPC.CacheExtension
    if file.Exists(staticPath, "GAME") then
        return {
            id = id,
            path = staticPath,
            realm = "GAME",
            isAddon = true,
            modified = file.Time(staticPath, "GAME") or 0,
        }
    end

    return {
        id = id,
        path = path,
        realm = "DATA",
        isAddon = false,
        modified = 0,
    }
end

function MMDVMDNPC.MotionFileInfo(motionID)
    return motion_file_info(motionID)
end

-- Free-text fields sourced from motion JSON: strip NULs (net.WriteString
-- truncates at them) and bound the length.
local function clamp_meta_string(value, limit)
    value = string.gsub(tostring(value or ""), "%z", "")
    return string.sub(value, 1, limit or 256)
end

-- pace: called between two tracks and now and then in one (a load in slices).
local function build_motion_from_parsed(parsed, path, realm, info, pace)
    if parsed.format ~= EXPECTED_FORMAT then
        return nil, "unsupported motion JSON format: " .. tostring(parsed.format or "missing")
    end

    local motion = {
        format = parsed.format,
        fps = math.max(1, math.floor(number_or(parsed.fps, MMDVMDNPC.VMDFPS or 30))),
        frameStart = number_or(parsed.frame_start, 0),
        frameEnd = number_or(parsed.frame_end, 0),
        frameCount = math.max(1, math.floor(number_or(parsed.frame_count, 1))),
        displayName = tostring(parsed.display_name or parsed.motion_name or parsed.name
            or (istable(parsed.meta) and parsed.meta.display_name) or ""),
        sourceName = tostring(parsed.input_vmd or ""),
        sourcePath = tostring(parsed.baked_vmd or parsed.input_vmd or ""),
        modelPath = tostring(parsed.mmd_model or ""),
        isAddon = parsed.is_addon == true or (info and info.isAddon == true),
        -- Descriptive metadata block written by the importer (all optional).
        -- Values are free text from the importer table or third-party addon
        -- JSONs: clamp them here (NUL-stripped, bounded) so they can never
        -- blow up the persisted meta index or the chunked details net stream.
        meta = istable(parsed.meta) and {
            category = clamp_meta_string(parsed.meta.category, 128),
            englishName = clamp_meta_string(parsed.meta.english_name, 256),
            artist = clamp_meta_string(parsed.meta.artist, 256),
            language = clamp_meta_string(parsed.meta.language, 64),
            link = clamp_meta_string(parsed.meta.link, 512),
            motionArtist = clamp_meta_string(parsed.meta.motion_artist, 256),
        } or nil,
        filePath = path,
        fileRealm = realm,
        axis = parsed.axis or {},
        order = tostring(parsed.order or ""),
        columns = parsed.columns or {},
        music = istable(parsed.music) and {
            sound = tostring(parsed.music.sound or ""),
            sampleRate = number_or(parsed.music.sample_rate, 0),
            source = tostring(parsed.music.source or ""),
            offset = number_or(parsed.music.offset or parsed.music.default_offset, number_or(parsed.audio_offset, 0)),
        } or nil,
        defaultAudioOffset = number_or(parsed.audio_offset, istable(parsed.music) and number_or(parsed.music.offset or parsed.music.default_offset, 0) or 0),
        boneTracks = {},
        flexTracks = {},
        camera = normalize_camera_track(parsed.camera),
    }
    motion.duration = math.max(0, (motion.frameEnd - motion.frameStart) / motion.fps)
    hold(motion)

    local seenTargets = hold({})
    for index, rawTrack in ipairs(parsed.bones or {}) do
        local track, err = normalize_track(rawTrack, index, pace)
        if not track then return nil, err end
        if seenTargets[track.source] then
            return nil, "motion JSON has duplicate target GMod bone: " .. track.source
        end
        seenTargets[track.source] = true
        motion.boneTracks[#motion.boneTracks + 1] = track
        if pace then pace() end
    end

    table.sort(motion.boneTracks, function(a, b)
        return (a.index or 0) < (b.index or 0)
    end)

    for index, rawTrack in ipairs(parsed.flexes or parsed.morphs or {}) do
        local track, err = normalize_flex_track(rawTrack, index, pace)
        if not track then return nil, err end
        motion.flexTracks[#motion.flexTracks + 1] = track
        if pace then pace() end
    end

    table.sort(motion.flexTracks, function(a, b)
        return (a.index or 0) < (b.index or 0)
    end)

    return motion
end

local function read_motion_file(info)
    local path = info and info.path or ""
    local realm = info and info.realm or "DATA"
    local raw = file.Read(path, realm)
    if not raw then
        return nil, "motion json not found: " .. path
    end

    local parsed = util.JSONToTable(raw)
    if not istable(parsed) then
        return nil, "motion file is not valid JSON: " .. path
    end
    return build_motion_from_parsed(parsed, path, realm, info)
end

-- Header-only motion read ------------------------------------------------------
-- Motion JSONs are dozens of MB, but everything the meta derive needs lives in
-- the writer's small scalar HEAD (format .. bone_count, before the huge
-- "bones" array) and small TAIL ("flex_count", "music", "camera", the names,
-- "meta", "is_addon"). Splicing those two fragments around stubbed track
-- arrays yields a tiny valid JSON that goes through the exact same
-- normalization — so first-time indexing of a freshly subscribed pack costs
-- milliseconds per file instead of a multi-second util.JSONToTable of the
-- whole file (which froze the game for minutes on the first menu open).
-- Any layout mismatch fails closed: the caller falls back to the full parse.
--
-- The anchors are safe to locate with plain byte search: inside JSON string
-- values every quote is escaped (\"), so the raw sequences '"bones":' and
-- '"flex_count":' can only be real keys — and both are unique, top-level keys
-- in this format. A pathological file that still splices wrong produces
-- invalid JSON and falls back.
local MOTION_HEADER_HEAD_BYTES = 16384
local MOTION_HEADER_TAIL_BYTES = 524288
local MOTION_HEADER_TAIL_MAX = 8388608

local function parse_motion_header(info)
    local path = info and info.path or ""
    local realm = info and info.realm or "DATA"
    local f = file.Open(path, "rb", realm)
    if not f then return nil end
    local size = f:Size() or 0
    -- Small files parse quickly anyway; let them take the exact full path.
    if size <= MOTION_HEADER_TAIL_BYTES then f:Close() return nil end

    local head = f:Read(math.min(MOTION_HEADER_HEAD_BYTES, size)) or ""
    local bonesAt = string.find(head, '"bones":', 1, true)
    if not bonesAt then f:Close() return nil end
    local headPart = string.gsub(string.sub(head, 1, bonesAt - 1), ",%s*$", "")

    -- "flex_count" precedes "music"/"camera"/"meta" in the writer layout, so a
    -- splice anchored there provably contains every tail field; grow the tail
    -- window until the anchor is inside it (the camera block between it and
    -- EOF can be ~1.5MB at the 20000-key cap).
    local tailLen = MOTION_HEADER_TAIL_BYTES
    local anchorAt, tail
    while true do
        tailLen = math.min(tailLen, size)
        f:Seek(size - tailLen)
        tail = f:Read(tailLen) or ""
        anchorAt = string.find(tail, '"flex_count":', 1, true)
        if anchorAt or tailLen >= size or tailLen >= MOTION_HEADER_TAIL_MAX then break end
        tailLen = tailLen * 4
    end
    f:Close()
    if not anchorAt then return nil end

    -- Layout-order gate: in the writer layout "flex_count" immediately follows
    -- the flexes ARRAY (bytes '],'), which is what guarantees the splice keeps
    -- every remaining tail key. A re-serialized file with reordered keys (e.g.
    -- jq -S) can carry keys BETWEEN "bones" and "flex_count" that the splice
    -- would silently drop (a camera block, say — persisting hasCamera=false
    -- until the file changes); such files must take the full parse instead.
    if anchorAt < 3 or string.sub(tail, anchorAt - 2, anchorAt - 1) ~= "]," then return nil end

    local spliced = headPart .. ',"bones":[],"flexes":[],' .. string.sub(tail, anchorAt)
    local parsed = util.JSONToTable(spliced)
    if not istable(parsed) then return nil end
    -- The track arrays were stubbed out, so the meta derive must take its
    -- counts from the writer's scalars; without them this mode cannot match
    -- the full parse and must not be used. NaN is rejected and the use site
    -- clamps: one hand-edited "bone_count":1e999 must not put a value into
    -- _meta_index.dat that util.TableToJSON cannot round-trip (that would
    -- silently wipe the whole persisted index every session).
    local boneCount, flexCount = parsed.bone_count, parsed.flex_count
    if not isnumber(boneCount) or boneCount ~= boneCount then return nil end
    if not isnumber(flexCount) or flexCount ~= flexCount then return nil end
    return parsed
end

-- The same file whole, as util.JSONToTable gives it, but some keys at a time with pace() between them: a dance of three
-- and a half minutes is 13 MB of text and a freeze of a second in one piece. In the writer's layout a track is an object
-- with its names and "k", its keys. Keys are lists of numbers, so "],[" is always between two of them and the first "]]"
-- the end of the last. Any other layout, or not as many tracks as the header counts: nil, and the caller reads the motion
-- in one piece.
local MOTION_SLICE_BYTES = 16384

-- The track whose "{" is at `at`, and the place behind its "}".
local function parse_track(raw, at, pace)
    local _, keysAt = string.find(raw, '"k":[', at, true)
    if not keysAt or string.sub(raw, keysAt + 1, keysAt + 1) ~= "[" then return nil end
    local last = string.find(raw, "]]", keysAt, true)
    local stop = last and string.find(raw, "}", last, true)
    if not stop then return nil end
    -- The object without its keys (`last` is the last key's "]", the one behind it the list's).
    local track = util.JSONToTable(string.sub(raw, at, keysAt) .. string.sub(raw, last + 1, stop))
    if not istable(track) or not istable(track.k) then return nil end
    hold(track)
    local from, keys = keysAt + 1, track.k
    while from <= last do
        local to = last
        if last - from > MOTION_SLICE_BYTES then
            to = string.find(raw, "],[", from + MOTION_SLICE_BYTES, true)
            if not to or to > last then to = last end
        end
        local part = util.JSONToTable("[" .. string.sub(raw, from, to) .. "]")
        if not istable(part) then return nil end
        for i = 1, #part do keys[#keys + 1] = part[i] end
        from = to + 2
        pace()
    end
    return track, stop + 1
end

-- The tracks of the array whose first one starts at `at`, and the place of its "]".
local function parse_tracks(raw, at, count, pace)
    local list = hold({})
    if string.sub(raw, at, at) == "]" then return count == 0 and list or nil, at end
    while true do
        local track, after = parse_track(raw, at, pace)
        if not track then return nil end
        list[#list + 1] = track
        local mark = string.sub(raw, after, after)
        if mark == "]" then return #list == count and list or nil, after end
        if mark ~= "," or #list >= count then return nil end
        at = after + 1
    end
end

local function parse_motion_in_slices(info, pace)
    local parsed = hold(parse_motion_header(info) or nil)
    if not parsed then return nil end
    pace()
    local f = file.Open(info.path, "rb", info.realm)
    if not f then return nil end
    local parts, left = hold({}), f:Size() or 0
    while left > 0 do
        local part = f:Read(math.min(left, 2097152))
        if not part or part == "" then break end
        parts[#parts + 1], left = part, left - #part
        pace()
    end
    f:Close()
    if left > 0 then return nil end
    local raw = hold(table.concat(parts))
    for i = #parts, 1, -1 do parts[i] = nil end

    local bonesKey, flexesKey, countKey = '"bones":[', '],"flexes":[', '],"flex_count":'
    local bonesAt = string.find(raw, bonesKey, 1, true)
    if not bonesAt then return nil end
    local bones, flexesAt = parse_tracks(raw, bonesAt + #bonesKey, parsed.bone_count, pace)
    if not bones or string.sub(raw, flexesAt, flexesAt + #flexesKey - 1) ~= flexesKey then return nil end
    local flexes, countAt = parse_tracks(raw, flexesAt + #flexesKey, parsed.flex_count, pace)
    if not flexes or string.sub(raw, countAt, countAt + #countKey - 1) ~= countKey then return nil end
    parsed.bones, parsed.flexes = bones, flexes
    return parsed
end

-- Lightweight persistent header/metadata indexes -----------------------------
-- Parsing every motion or built-cache JSON in full (each can be several MB of
-- baked frames) just to read a handful of header fields is what made the first
-- menu open, motion deletion and built-cache clearing extremely slow. These
-- indexes remember the small header per file keyed by the file's mtime, persist
-- to a tiny sidecar (a ".dat" so it never matches the "*.json" motion/built
-- globs), and are only rebuilt for files that are new or have changed.

local MOTION_META_INDEX_PATH = MMDVMDNPC.MotionRoot .. "/_meta_index.dat"
local BUILT_HEADER_INDEX_PATH = MMDVMDNPC.BuiltRoot .. "/_headers.dat"

local function load_json_index(filePath)
    local raw = file.Read(filePath, "DATA")
    if not raw then return {} end
    local parsed = util.JSONToTable(raw)
    return istable(parsed) and parsed or {}
end

local function save_json_index(filePath, tbl)
    local dir = string.GetPathFromFilename(filePath)
    if dir and dir ~= "" then file.CreateDir(dir) end
    file.Write(filePath, util.TableToJSON(tbl or {}))
end

local function make_index(path, timerName)
    local cache
    local function get()
        if not cache then cache = load_json_index(path) end
        return cache
    end
    local dirty = false
    local function schedule_save()
        if dirty then return end
        dirty = true
        timer.Create(timerName, 1, 1, function()
            dirty = false
            save_json_index(path, get())
        end)
    end
    return get, schedule_save
end

local motion_meta_index, save_motion_meta_index = make_index(MOTION_META_INDEX_PATH, "MMDVMDNPCMotionMetaSave")
local built_header_index, save_built_header_index = make_index(BUILT_HEADER_INDEX_PATH, "MMDVMDNPCBuiltHeaderSave")

-- Bump when the derived meta gains fields: index entries persisted by an older
-- addon version lack them, and the mtime+size key alone would keep serving the
-- stale shape forever (the motion files themselves did not change).
local MOTION_META_SCHEMA = 2

-- True when MotionMetadata(id) would be served straight from the persisted
-- index — i.e. calling it costs no multi-MB JSON parse. Lets callers budget
-- the expensive derives (send_motion_details time-slices them per tick).
function MMDVMDNPC.HasMotionMetadataCached(motionID)
    local info = motion_file_info(motionID)
    if not info then return false end
    local cached = motion_meta_index()[info.id]
    if not istable(cached) or not istable(cached.meta) then return false end
    if cached.meta.schema ~= MOTION_META_SCHEMA then return false end
    return cached.modified == (info.modified or 0)
        and cached.size == (file.Size(info.path, info.realm) or -1)
end

-- Motion metadata: served from the index whenever the file's mtime is unchanged
-- so a full parse only happens for new/changed motions.
function MMDVMDNPC.MotionMetadata(motionID)
    local info = motion_file_info(motionID)
    if not info then return nil, "invalid motion id" end

    local modified = info.modified or 0
    -- Size is part of the validity key: file.Time is only whole-second, so a
    -- same-second content replacement (backup restore, cp -p, a re-import inside
    -- one second) would otherwise keep serving stale persisted metadata.
    local size = file.Size(info.path, info.realm) or -1
    local idx = motion_meta_index()
    local cached = idx[info.id]
    if istable(cached) and cached.modified == modified and cached.size == size
        and istable(cached.meta) and cached.meta.schema == MOTION_META_SCHEMA then
        return cached.meta
    end

    local hadCachedMotion = MMDVMDNPC.Cache[info.id] ~= nil

    -- Header fast path: splice the small head + tail of the file and run the
    -- same normalization, skipping the multi-MB track arrays entirely. Falls
    -- back to the exact full parse for any file that does not match the
    -- writer's layout. The header-mode motion has stubbed (empty) tracks and
    -- must NEVER enter MMDVMDNPC.Cache — a build would pose nothing. Known
    -- trade-off: track-level validation (duplicate targets, bad keyframes)
    -- is skipped here, so such a broken file gets listed and only errors when
    -- built — LoadMotion still full-parses on every build path.
    -- A motion already resident in the Cache skips the header I/O: LoadMotion
    -- serves it from memory when fresh, exactly like the old path.
    local motion, headerCounts
    if not hadCachedMotion then
        local parsedHeader = parse_motion_header(info)
        if parsedHeader then
            local headerMotion = build_motion_from_parsed(parsedHeader, info.path, info.realm, info)
            if headerMotion then
                motion = headerMotion
                headerCounts = {
                    bones = math.Clamp(math.floor(parsedHeader.bone_count), 0, 65535),
                    flexes = math.Clamp(math.floor(parsedHeader.flex_count), 0, 65535),
                }
            end
        end
    end
    if not motion then
        local loaded, err = MMDVMDNPC.LoadMotion(info.id)
        if not loaded then return nil, err end
        motion = loaded
    end

    -- Category rule: motions in the user's DATA folder are ALWAYS "User Import"
    -- (the realm decides, not the JSON — a local import that was also exported
    -- as a GMA carries is_addon=true but is still the user's own import). Only
    -- motions mounted from addons use their authored category, with a fallback
    -- bucket for addon motions that ship without one.
    local motionMeta = motion.meta or {}
    local category
    if info.isAddon == true then
        local authored = tostring(motionMeta.category or "")
        -- "__"-prefixed names are reserved for the sentinels; an authored
        -- category must not be able to impersonate "User Import".
        if string.sub(authored, 1, 2) == "__" then authored = "" end
        category = authored ~= "" and authored or MMDVMDNPC.CategoryAddonOther
    else
        category = MMDVMDNPC.CategoryUserImport
    end

    local meta = {
        schema = MOTION_META_SCHEMA,
        id = info.id,
        fps = motion.fps or MMDVMDNPC.VMDFPS or 30,
        frameStart = motion.frameStart or 0,
        frameEnd = motion.frameEnd or 0,
        frameCount = motion.frameCount or 0,
        duration = motion.duration or 0,
        boneCount = headerCounts and headerCounts.bones or #(motion.boneTracks or {}),
        flexCount = headerCounts and headerCounts.flexes or #(motion.flexTracks or {}),
        -- The name/source/music strings also come straight from the JSON and
        -- are netted per entry: clamp them like the meta block.
        displayName = clamp_meta_string((motion.displayName and motion.displayName ~= "") and motion.displayName or info.id, 256),
        sourceName = clamp_meta_string(motion.sourceName, 256),
        sourcePath = clamp_meta_string(motion.sourcePath, 256),
        modelPath = clamp_meta_string(motion.modelPath, 256),
        modified = modified,
        isAddon = motion.isAddon == true,
        fromAddon = info.isAddon == true,
        category = category,
        englishName = tostring(motionMeta.englishName or ""),
        artist = tostring(motionMeta.artist or ""),
        language = tostring(motionMeta.language or ""),
        link = tostring(motionMeta.link or ""),
        motionArtist = tostring(motionMeta.motionArtist or ""),
        musicSound = clamp_meta_string(motion.music and motion.music.sound, 256),
        musicSource = clamp_meta_string(motion.music and motion.music.source, 256),
        musicSampleRate = motion.music and motion.music.sampleRate or 0,
        musicOffset = motion.defaultAudioOffset or (motion.music and motion.music.offset) or 0,
        hasCamera = motion.camera ~= nil,
    }

    idx[info.id] = { modified = modified, size = size, meta = meta }
    save_motion_meta_index()
    -- The full parsed motion (multi-MB of baked tracks) was only needed to
    -- derive this small header. Keeping every such motion resident would run
    -- the game out of memory the first time a mounted pack brings dozens of
    -- dances (menu open -> details walk -> N full parses all retained).
    -- Playback/build reloads on demand; the persisted index makes this derive
    -- a one-time cost per file.
    if not hadCachedMotion then
        MMDVMDNPC.Cache[info.id] = nil
    end
    return meta
end

function MMDVMDNPC.ForgetMotionMeta(motionID)
    local id = MMDVMDNPC.NormalizeMotionID(motionID) or tostring(motionID or "")
    local idx = motion_meta_index()
    if idx[id] ~= nil then
        idx[id] = nil
        save_motion_meta_index()
    end
end

-- Built-cache header {motion_id, model, format} without parsing the whole file
-- once the index knows it. builtInMem is the in-memory BuiltCache entry, if any.
local function derive_built_header(built, modified)
    return {
        motion_id = tostring(built.motion_id or ""),
        model = tostring(built.model or ""),
        format = tostring(built.format or ""),
        modified = modified,
    }
end

function MMDVMDNPC.BuiltHeader(path, builtInMem)
    if not path or path == "" then return nil end
    local modified = file.Time(path, "DATA") or 0
    if modified == 0 and not file.Exists(path, "DATA") then return nil end

    local idx = built_header_index()
    local entry = idx[path]
    if istable(entry) and entry.modified == modified then
        return entry
    end

    local built = builtInMem
    if not istable(built) then
        local raw = file.Read(path, "DATA")
        built = raw and util.JSONToTable(raw) or nil
    end
    if not istable(built) then return nil end

    entry = derive_built_header(built, modified)
    idx[path] = entry
    save_built_header_index()
    return entry
end

function MMDVMDNPC.NoteBuiltHeader(path, built)
    if not path or path == "" or not istable(built) then return end
    built_header_index()[path] = derive_built_header(built, file.Time(path, "DATA") or 0)
    save_built_header_index()
end

function MMDVMDNPC.ForgetBuiltHeader(path)
    if not path then return end
    local idx = built_header_index()
    if idx[path] ~= nil then
        idx[path] = nil
        save_built_header_index()
    end
end

-- Drop index entries whose files no longer exist. Files removed outside the
-- addon's own delete/clear paths (manual deletion, MRU eviction then deletion)
-- would otherwise linger forever; a stale entry is never served (both lookups
-- re-validate against the live file) but the sidecars would grow unbounded.
-- Runs once, shortly after server start. Each folder the entries name is listed once and the entries are looked up in
-- its listing, a few milliseconds a tick: pace (optional) yields once this tick's share is used. A check of every
-- built motion's file in one tick froze the game for 1.3 s half a minute into a map in the user's game, and the same
-- checks spread over ticks still made a few seconds of frames of 70-100 ms there, one check taking 10 ms or more (the
-- stutter round, 2026-12-03). The entries are taken from a list of the keys, so an entry added or removed between two
-- ticks is left alone.
local function listed_exists()
    local listings = {}
    return function(path, realm)
        local folder, name = string.match(path, "^(.*)/([^/]+)$")
        if not folder then return file.Exists(path, realm) end
        local key = realm .. "|" .. folder
        local names = listings[key]
        if not names then
            names = {}
            for _, found in ipairs((file.Find(folder .. "/*", realm)) or {}) do names[string.lower(found)] = true end
            listings[key] = names
        end
        return names[string.lower(name)] == true
    end
end

function MMDVMDNPC.PruneStaleIndexes(pace)
    local exists = listed_exists()
    local built = built_header_index()
    local builtChanged = false
    local paths = {}
    for path in pairs(built) do paths[#paths + 1] = path end
    for _, path in ipairs(paths) do
        if pace then pace() end
        if built[path] ~= nil and not exists(path, "DATA") then
            built[path] = nil
            builtChanged = true
        end
    end
    if builtChanged then save_built_header_index() end

    local meta = motion_meta_index()
    local metaChanged = false
    local ids = {}
    for id in pairs(meta) do ids[#ids + 1] = id end
    for _, id in ipairs(ids) do
        if pace then pace() end
        if meta[id] ~= nil then
            -- motion_file_info's two places: the player's motion in DATA, a shipped one in GAME.
            local path, clean = MMDVMDNPC.MotionPath(id)
            if not path or not (exists(path, "DATA")
                or exists(STATIC_MOTION_ROOT .. "/" .. clean .. MMDVMDNPC.CacheExtension, "GAME")) then
                meta[id] = nil
                metaChanged = true
            end
        end
    end
    if metaChanged then save_motion_meta_index() end
end

-- The prune's share of a tick.
MMDVMDNPC.PruneBudget = 0.004

timer.Simple(30, function()
    if not MMDVMDNPC.PruneStaleIndexes then return end
    local started = SysTime()
    local prune = coroutine.create(function()
        MMDVMDNPC.PruneStaleIndexes(function()
            if SysTime() - started >= MMDVMDNPC.PruneBudget then
                coroutine.yield()
                started = SysTime()
            end
        end)
    end)
    local function step()
        local ok, err = coroutine.resume(prune)
        if not ok then
            ErrorNoHalt("[MMD VMD] pruning the motion indexes failed: " .. tostring(err) .. "\n")
            return
        end
        if coroutine.status(prune) ~= "dead" then timer.Simple(0, step) end
    end
    step()
end)

-- Where each motion of the last ListMotions lives ("DATA" or "GAME"), so the details walk reads a
-- listed motion's time and size without first testing both places for it.
MMDVMDNPC.MotionRealms = MMDVMDNPC.MotionRealms or {}

function MMDVMDNPC.ListMotions()
    local files = file.Find(MMDVMDNPC.MotionRoot .. "/*" .. MMDVMDNPC.CacheExtension, "DATA", "nameasc")
    local addonFiles = file.Find(STATIC_MOTION_ROOT .. "/*" .. MMDVMDNPC.CacheExtension, "GAME", "nameasc")
    local list = {}
    local seen = {}

    for _, name in ipairs(files or {}) do
        local id = MMDVMDNPC.NormalizeMotionID(name)
        if id and not seen[id] then
            seen[id] = "DATA"
            list[#list + 1] = id
        end
    end

    for _, name in ipairs(addonFiles or {}) do
        local id = MMDVMDNPC.NormalizeMotionID(name)
        if id and not seen[id] then
            seen[id] = "GAME"
            list[#list + 1] = id
        end
    end

    table.sort(list)
    MMDVMDNPC.MotionRealms = seen
    return list
end

-- A motion's persisted metadata when its file still has the indexed time and size, else nil (then
-- MotionMetadata derives it). Two file calls for a listed motion: HasMotionMetadataCached followed by
-- MotionMetadata made six to eight, for every motion, at every details request (the user's report of
-- 2026-11-14: 1,950 file calls in one tick per selection with 255 motions).
function MMDVMDNPC.CachedMotionMetadata(motionID)
    local id = MMDVMDNPC.NormalizeMotionID(motionID)
    if not id then return nil end
    local cached = motion_meta_index()[id]
    if not istable(cached) or not istable(cached.meta) or cached.meta.schema ~= MOTION_META_SCHEMA then return nil end
    local realm = MMDVMDNPC.MotionRealms[id]
    local path
    if realm == "DATA" then
        path = MMDVMDNPC.MotionRoot .. "/" .. id .. MMDVMDNPC.CacheExtension
    elseif realm == "GAME" then
        path = STATIC_MOTION_ROOT .. "/" .. id .. MMDVMDNPC.CacheExtension
    else
        local info = motion_file_info(id)
        if not info then return nil end
        path, realm = info.path, info.realm
    end
    if cached.modified ~= (file.Time(path, realm) or 0) then return nil end
    if cached.size ~= (file.Size(path, realm) or -1) then return nil end
    return cached.meta
end

-- Whole motions in memory: some 90 MB of tables for a dance of three and a half minutes, which only a build and the
-- debug window use. Two are kept, and none longer than this many seconds after the last build or debug window that needed
-- it: the next build reads it again while it counts down (the native loader's ADR 0516).
MMDVMDNPC.MotionCacheMost = 2
MMDVMDNPC.MotionCacheSeconds = 30
local MOTION_CACHE_TIMER = "MMDVMDNPCMotionCache"

-- A build that runs or waits needs it, or an open debug window, which asks for a frame at each step of its slider.
local function motion_needed(id)
    for _, job in pairs(MMDVMDNPC.BuildJobs or {}) do
        if job.motionID == id then return true end
    end
    for _, queue in pairs(MMDVMDNPC.BuildQueues or {}) do
        for _, request in ipairs(queue) do
            if request.motionID == id then return true end
        end
    end
    for ply, last in pairs(MMDVMDNPC.LastDebugFrame or {}) do
        if IsValid(ply) and MMDVMDNPC.NormalizeMotionID(last.motionID) == id then return true end
    end
    return false
end

local function trim_motions()
    local now, count, oldest = RealTime(), 0, nil
    for id, entry in pairs(MMDVMDNPC.Cache) do
        if motion_needed(id) then entry.used = now end
        if now - (entry.used or now) >= MMDVMDNPC.MotionCacheSeconds then
            MMDVMDNPC.Cache[id] = nil
        else
            count = count + 1
            if not oldest or (entry.used or now) < (MMDVMDNPC.Cache[oldest].used or now) then oldest = id end
        end
    end
    if count > MMDVMDNPC.MotionCacheMost then MMDVMDNPC.Cache[oldest] = nil end
    if count == 0 then timer.Remove(MOTION_CACHE_TIMER) end
end

local function same_file(entry, info, modified)
    return entry and entry.modified == modified and entry.path == info.path and entry.realm == info.realm
end

local function keep_motion(info, modified, motion)
    motion.id = info.id
    motion.modified = modified
    MMDVMDNPC.Cache[info.id] = {
        modified = modified,
        path = info.path,
        realm = info.realm,
        motion = motion,
        used = RealTime(),
    }
    trim_motions()
    if not timer.Exists(MOTION_CACHE_TIMER) then timer.Create(MOTION_CACHE_TIMER, 10, 0, trim_motions) end
    return motion
end

function MMDVMDNPC.LoadMotion(motionID)
    local info = motion_file_info(motionID)
    if not info then
        return nil, "invalid motion id"
    end

    local id = info.id
    local modified = info.modified or file.Time(info.path, info.realm) or 0
    local cached = MMDVMDNPC.Cache[id]
    if same_file(cached, info, modified) then
        cached.used = RealTime()
        return cached.motion
    end

    local motion, err = read_motion_file(info)
    if not motion then return nil, err end
    return keep_motion(info, modified, motion)
end

-- What a playback needs of a motion: its music, its camera path, its frames' range and its names, everything but the
-- tracks, which the built animation has replaced. Read from the head and the tail of the file as the details are; a file
-- laid out differently, and a small one, is read whole.
function MMDVMDNPC.LoadMotionForPlayback(motionID)
    local info = motion_file_info(motionID)
    if not info then
        return nil, "invalid motion id"
    end

    local id = info.id
    local modified = info.modified or file.Time(info.path, info.realm) or 0
    local cached = MMDVMDNPC.PlaybackMotions[id]
    if same_file(cached, info, modified) then return cached.motion end

    local whole, motion = MMDVMDNPC.Cache[id], nil
    if not same_file(whole, info, modified) then
        local parsed = parse_motion_header(info)
        motion = parsed and build_motion_from_parsed(parsed, info.path, info.realm, info) or nil
    end
    if not motion then
        local loaded, err = MMDVMDNPC.LoadMotion(motionID)
        if not loaded then return nil, err end
        motion = {}
        for key, value in pairs(loaded) do motion[key] = value end
        motion.boneTracks, motion.flexTracks = {}, {}
    end
    motion.id = id
    motion.modified = modified
    -- (A playback holds its own; a camera path can be a few megabytes.)
    if table.Count(MMDVMDNPC.PlaybackMotions) >= 16 then MMDVMDNPC.PlaybackMotions = {} end
    MMDVMDNPC.PlaybackMotions[id] = { modified = modified, path = info.path, realm = info.realm, motion = motion }
    return motion
end

-- What a load in slices has in hand is in a table, and the functions that work on it are this file's own. A function made
-- for one load would not go away after it: the game's LuaJIT keeps every function a call of which it has compiled, with
-- all that function can reach, until the map ends. That was 110 MB more for each build.
local sliceEnd = 0
local function pace()
    if SysTime() >= sliceEnd then coroutine.yield() end
end

local function motion_work(load)
    local info = load.info
    local parsed = parse_motion_in_slices(info, pace)
    if not parsed then return MMDVMDNPC.LoadMotion(load.id) end
    local motion, why = build_motion_from_parsed(parsed, info.path, info.realm, info, pace)
    if not motion then return nil, why end
    return keep_motion(info, load.modified, motion)
end

-- A motion for a build: the whole one when it is in memory. Otherwise the one a playback gets, and what LoadMotionSlice
-- needs to bring the whole one a few milliseconds at a time while the build counts down. A file that has to be read in
-- one piece is read here.
function MMDVMDNPC.MotionForBuild(motionID)
    local info = motion_file_info(motionID)
    if not info then return nil, "invalid motion id" end
    local modified = info.modified or file.Time(info.path, info.realm) or 0
    local function whole() return same_file(MMDVMDNPC.Cache[info.id], info, modified) end
    if whole() then return MMDVMDNPC.LoadMotion(motionID) end
    local light, err = MMDVMDNPC.LoadMotionForPlayback(motionID)
    if not light then return nil, err end
    if whole() then return MMDVMDNPC.LoadMotion(motionID) end
    MMDVMDNPC.WorkDone()
    return light, nil, { id = motionID, info = info, modified = modified, making = {}, work = coroutine.create(motion_work) }
end

-- Reads on for about this many seconds: false while there is more to do, then true and the motion, or true, nil and why.
function MMDVMDNPC.LoadMotionSlice(load, seconds)
    -- (Another build may have brought it meanwhile.)
    if same_file(MMDVMDNPC.Cache[load.info.id], load.info, load.modified) then
        return true, MMDVMDNPC.LoadMotion(load.id)
    end
    sliceEnd = SysTime() + seconds
    held = load.making
    local ok, motion, why = coroutine.resume(load.work, load)
    held = nil
    if not ok then return true, nil, tostring(motion) end
    if coroutine.status(load.work) ~= "dead" then return false end
    return true, motion, why
end

function MMDVMDNPC.ClearMotionCache()
    MMDVMDNPC.Cache = {}
    MMDVMDNPC.PlaybackMotions = {}
end

-- A built dance's frames, read while its countdown runs (the native loader's ADR 0516) ------------------------------
-- Eighteen megabytes of text for three and a half minutes: half a second in one piece, at the first dance of a session.
-- The writer (built_json in sv_commands.lua) puts the frames last and nothing but numbers in them, so "]},{" and the next
-- "frame" is always between two of them. Each frame is flattened as it comes (sh_core.lua, FlattenFrame).
-- Built table -> what is left to read of it: the text, where to go on in it and the seconds spent on it so far.
MMDVMDNPC.BuiltLoaders = {}
local BUILT_SLICE_BYTES = 16384

-- Reads the next frames into built.frames: true when there are no more, nil when they cannot be read.
local function read_built_slice(built, left)
    local raw, from, to, frames = left.raw, left.from, left.last, built.frames
    if left.last - from > BUILT_SLICE_BYTES then
        local cut = string.find(raw, ']},{"frame":', from + BUILT_SLICE_BYTES, true)
        if cut and cut < left.last then to = cut + 1 end
    end
    local part = util.JSONToTable("[" .. string.sub(raw, from, to) .. "]")
    if not istable(part) then
        local whole = util.JSONToTable(raw)
        if not istable(whole) or not istable(whole.frames) then return nil end
        for i = 1, math.max(#frames, #whole.frames) do frames[i] = MMDVMDNPC.FlattenFrame(whole.frames[i]) end
        return true
    end
    for i = 1, #part do frames[#frames + 1] = MMDVMDNPC.FlattenFrame(part[i]) end
    left.from = to + 2
    return left.from > left.last
end

-- The built animation in this text with its first frames, the others to come (LoadBuiltFrames); nil when it is laid out
-- in any other way.
function MMDVMDNPC.ReadBuilt(raw)
    local framesKey = '"frames":['
    local at = string.find(raw, framesKey .. '{"frame":', 1, true)
    if not at or string.sub(raw, -2) ~= "]}" then return nil end
    local built = util.JSONToTable(string.sub(raw, 1, at - 1) .. framesKey .. "]}")
    if not istable(built) or not istable(built.frames) or next(built.frames) ~= nil then return nil end

    local first, began = at + #framesKey, SysTime()
    local left = { raw = raw, first = first, from = first, last = #raw - 2 }
    local done = read_built_slice(built, left)
    if done == nil then return nil end
    left.spent = SysTime() - began
    MMDVMDNPC.WorkDone()
    if not done then MMDVMDNPC.BuiltLoaders[built] = left end
    return built
end

-- A piece of it in this tick, while a countdown runs: as large a share of the time as it takes to be done when the dance
-- begins, between a quarter and two thirds.
function MMDVMDNPC.LoadBuiltInCountdown(built, now)
    local left, starts = MMDVMDNPC.BuiltLoaders[built], nil
    if not left then return end
    for _, state in pairs(MMDVMDNPC.Playbacks) do
        if state.built == built then starts = math.min(starts or math.huge, tonumber(state.delayUntil) or now) end
    end
    local read, share = (left.from - left.first) / math.max(1, left.last - left.first), 0.35
    if starts and read > 0.02 then
        share = math.Clamp(left.spent * (1 - read) / read / math.max(0.05, starts - now - 0.25), 0.25, 0.67)
    end
    local seconds = MMDVMDNPC.WorkSeconds(share / (1 - share), 0.03)
    if not seconds then return end
    local began = SysTime()
    MMDVMDNPC.LoadBuiltFrames(built, seconds)
    left.spent = left.spent + SysTime() - began
    MMDVMDNPC.WorkDone()
end

-- Reads on for about this many seconds. True when every frame is there. A file that cannot be read further leaves none
-- and is marked: its dance ends with that message.
function MMDVMDNPC.LoadBuiltFrames(built, seconds)
    local left = MMDVMDNPC.BuiltLoaders[built]
    if not left then return built.unreadable ~= true end
    local stop, done = SysTime() + seconds, nil
    repeat done = read_built_slice(built, left) until done ~= false or SysTime() >= stop
    if done == false then return false end
    MMDVMDNPC.BuiltLoaders[built] = nil
    if done == nil then built.frames, built.unreadable = {}, true end
    return done == true
end
