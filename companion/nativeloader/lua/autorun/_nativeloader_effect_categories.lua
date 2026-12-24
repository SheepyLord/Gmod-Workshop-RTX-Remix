-- Observe ordinary Source effects; publish only transient Remix categories (ADR 0121).
if not CLIENT or not NativeLoaderRenderGuard then return end
if NativeLoaderEffectCategories then return end
local LIMIT, WORK, TTL = 4096, 12, 120
local HASHES_PER_MATERIAL, PUBLISHED_HASHES = 64, 4096
-- Nearly all drawn materials are no effect, and what makes one an effect (its shader, flags and base texture) changes
-- only through Lua, which the render guard reports (MaterialChanged). So the names found ordinary are kept, and the draw
-- cache is read again when a material or a hash came or went (the tracker's revision). SAFETY seconds later both are
-- looked at all the same. Before, every drawn material was looked up and asked again every two seconds.
local SAFETY, REVISION_POLL = 20, 0.25
local ordinary = {}
local revision, nextRevision, scanned, nextFull = nil, 0, nil, 0
local names, list, cursor, bound = {}, {}, 1, nil
local sent, retry, delay = {}, {}, {}
local nextScan, nextWrite, cache, cacheIndex = 0, 0, nil, 1
-- R28: the published lists are built again only after a material's hashes or kinds changed, a material left, or
-- a write failed. Building them four times a second from thousands of observed materials took up to 4.7 ms of
-- a frame with 654 add-ons (the issue 2 report).
local dirty = true
local options = {
    particle = "rtx.gmod.particleTexturesForSession",
    decal = "rtx.gmod.decalTexturesForSession",
    color = "rtx.gmod.legacyEffectTexturesForSession"
}
-- Emitters often repeat one noncanonical name for an entire particle burst.
local previous, normalized
local function normalize(value)
    if value == previous then return normalized end
    if value:find("%z") then return end
    local name = value:lower():gsub("\\", "/"):gsub("^!", ""):gsub("%.vmt$", "")
    if name == "" then return end
    previous, normalized = value, name
    return name
end
local function observe(value, kind)
    if type(value) ~= "string" then
        if not value or not value.GetName then return end
        value = value:GetName()
    end
    if type(value) ~= "string" or #value > 260 then return end
    local state = names[value]
    if not state or not state.canonical then
        local known = not kind and ordinary[value]
        if known and RealTime() - known < SAFETY then return end
        local name = normalize(value)
        if not name then return end
        state = names[name]
        if not state then
            known = not kind and ordinary[name]
            if known and RealTime() - known < SAFETY then return end
            if #list >= LIMIT then return end
            state = {name = name, due = 0}
            names[name], list[#list + 1] = state, state
        end
        -- Only a name that normalized to itself can skip that step for the next
        -- sprite. A double prefix or extension could otherwise hit a different key.
        if value == name then state.canonical = true end
    end
    state.seen = RealTime()
    if kind and not state[kind] then state[kind], state.due = true, 0 end
end
-- These functions preserve the engine's arguments, object identity, errors and returns.
local emitter = FindMetaTable("CLuaEmitter")
if emitter and emitter.Add then
    local original = emitter.Add
    emitter.Add = function(self, material, ...)
        local result = original(self, material, ...)
        if result ~= nil then observe(material, "particle") end
        return result
    end
end
local particle = FindMetaTable("CLuaParticle")
if particle and particle.SetMaterial then
    local original = particle.SetMaterial
    particle.SetMaterial = function(self, material, ...)
        observe(material, "particle")
        return original(self, material, ...)
    end
end
if util.DecalEx then
    local original = util.DecalEx
    util.DecalEx = function(material, ...)
        observe(material, "decal")
        return original(material, ...)
    end
end
-- Named util.Decal variants are discovered through their drawn material metadata. Calling
-- DecalMaterial just to observe them would choose another random variant and advance native RNG.
if render.SetMaterial then
    local original = render.SetMaterial
    -- Keep the guard's caller attribution: forwarding must stay in tail position.
    render.SetMaterial = function(material, ...)
        bound = material
        return original(material, ...)
    end
end
for _, api in ipairs({"SetColorMaterial", "SetColorMaterialIgnoreZ"}) do
    local original = render[api]
    if original then
        render[api] = function(...)
            bound = nil -- the engine's shared white texture must not inherit the previous material's tag
            return original(...)
        end
    end
end
for _, api in ipairs({"DrawSprite", "DrawBeam", "StartBeam"}) do
    local original = render[api]
    if original then
        render[api] = function(...)
            observe(bound, "particle")
            return original(...)
        end
    end
end

-- Source stores VMT boolean flags in $flags; GetInt("$translucent") etc. can return nil.
local FLAGS = {["$vertexcolor"] = 16, ["$vertexalpha"] = 32, ["$additive"] = 128,
    ["$decal"] = 65536, ["$translucent"] = 2097152}
local function flag(mat, key, packed)
    return bit.band(packed, FLAGS[key]) ~= 0 or (mat:GetInt(key) or 0) ~= 0
end
local function digitsOf(hash)
    if type(hash) ~= "string" or #hash > 18 then return end
    local digits = hash:match("^0[xX](%x+)$")
    if digits and digits:find("[^0]") then return digits end
end
local function firstHash(values)
    if not values then return end
    for i = 1, math.min(#values, HASHES_PER_MATERIAL) do
        local digits = digitsOf(values[i])
        if digits then return i, digits end
    end
end
local function canonicalHash(digits)
    return "0x" .. string.rep("0", 16 - #digits) .. digits:lower()
end
local function hashList(values, first, digits)
    local hashes = {}
    hashes[canonicalHash(digits)] = true
    for i = first + 1, math.min(#values, HASHES_PER_MATERIAL) do
        digits = digitsOf(values[i])
        if digits then hashes[canonicalHash(digits)] = true end
    end
    return hashes
end
local function sameKeys(a, b)
    if a == b then return true end
    if not a or not b then return false end
    for key in pairs(a) do if not b[key] then return false end end
    for key in pairs(b) do if not a[key] then return false end end
    return true
end
local function sameKinds(a, b)
    if a == b then return true end
    if not a or not b then return false end
    return (not a.decal) == (not b.decal) and (not a.particle) == (not b.particle) and (not a.color) == (not b.color)
end
local function inspect(state, now)
    -- Hash queries read only the existing draw cache. Never load undrawn materials or characters.
    local values = RemixMaterial.GetAllTextureHashes(state.name)
    local first, digits = firstHash(values)
    state.hashes, state.kinds, state.waiting = nil, nil, nil
    if not first then
        -- A hash that comes changes the revision; without one it is asked for again and again.
        state.waiting, state.due = revision, now + (revision and 8 or 0.5)
        return
    end
    local mat = Material(state.name)
    -- Generated materials may require a ! reference; both lookups are now warm.
    if not mat or mat:IsError() then mat = Material("!" .. state.name) end
    if not mat or mat:IsError() then state.due = now + 1 return end
    local tex = mat:GetTexture("$basetexture")
    if not tex or tex:IsError() then state.due = now + 1 return end
    local texture = tex:GetName():lower():gsub("\\", "/")
    -- Texture categories affect every draw sharing a hash, including shared engine fallback colors.
    if texture == "white" or texture == "vgui/white" or texture == "color/white" or texture == "dev/white" or
        texture == "debug/debugwhite" or texture == "models/debug/debugwhite" or
        texture:find("error", 1, true) or texture == "_rt_fullframefb" then
        state.due = now + 8 return
    end
    local shader = (mat:GetShader() or ""):lower():gsub("_dx%d+$", "")
    local packed = mat:GetInt("$flags") or 0
    local decal = state.decal or flag(mat, "$decal", packed) or shader == "decalmodulate"
    local sprite = shader == "sprite" or shader == "spritecard"
    local color = shader == "unlitgeneric" and flag(mat, "$vertexcolor", packed) and flag(mat, "$vertexalpha", packed) and
        (flag(mat, "$translucent", packed) or flag(mat, "$additive", packed))
    local particle = not decal and (state.particle or sprite)
    state.irrelevant = not (decal or particle or color)
    -- The same draw cache holds ordinary world materials. A first valid hash
    -- authorizes inspection, but only an effect needs the full set of variants.
    if not state.irrelevant then
        state.hashes = hashList(values, first, digits)
        state.kinds = {decal = decal, particle = particle, color = color}
    end
    state.due = now + 2
end
local function lookup(state, now)
    local hashes, kinds = state.hashes, state.kinds
    inspect(state, now)
    if not sameKeys(hashes, state.hashes) or not sameKinds(kinds, state.kinds) then dirty = true end
end
local function sync()
    if not RemixConfig or not RemixConfig.SetConfigVariable or not RemixMaterial or
        not RemixMaterial.GetAllTextureHashes or not RemixMaterial.GetCachedMaterials then return end
    local now = RealTime()
    if now >= nextRevision then
        nextRevision = now + REVISION_POLL
        local poll = RemixMaterial.GetMaterialHashRevision
        revision = poll and poll() or nil -- nil: the tracker cannot say now, so the cache is read every two seconds
    end
    if not cache and now >= nextScan and (not revision or revision ~= scanned or now >= nextFull) then
        if now >= nextFull then
            nextFull = now + SAFETY
            for name, at in pairs(ordinary) do if now - at > SAFETY * 3 then ordinary[name] = nil end end
        end
        cache, cacheIndex, nextScan, scanned = RemixMaterial.GetCachedMaterials() or {}, 1, now + 2, revision
    end
    if cache then
        for _ = 1, WORK do
            local value = cache[cacheIndex]
            if value == nil then cache = nil break end
            cacheIndex = cacheIndex + 1
            observe(value)
        end
    end
    for _ = 1, math.min(WORK, #list) do
        if cursor > #list then cursor = 1 end
        local state = list[cursor]
        if now - state.seen > TTL then
            if state.hashes then dirty = true end
            names[state.name], list[cursor] = nil, list[#list]
            list[#list] = nil
        else
            if now >= state.due or (state.waiting and state.waiting ~= revision) then lookup(state, now) end
            if state.irrelevant and not state.particle and not state.decal then
                ordinary[state.name] = now
                if state.hashes then dirty = true end
                names[state.name], list[cursor] = nil, list[#list]
                list[#list] = nil
            else cursor = cursor + 1 end
        end
    end
    if now < nextWrite then return end
    nextWrite = now + 0.25
    if not dirty then return end
    local pending = false
    local sets, counts = {particle = {}, decal = {}, color = {}}, {particle = 0, decal = 0, color = 0}
    for _, state in ipairs(list) do
        if state.hashes then
            for kind, enabled in pairs(state.kinds) do
                if enabled and counts[kind] < PUBLISHED_HASHES then
                    for hash in pairs(state.hashes) do
                        if not sets[kind][hash] then
                            sets[kind][hash], counts[kind] = true, counts[kind] + 1
                            if counts[kind] == PUBLISHED_HASHES then break end
                        end
                    end
                end
            end
        end
    end
    for kind, set in pairs(sets) do
        local values = {}
        for hash in pairs(set) do values[#values + 1] = hash end
        table.sort(values)
        local value = table.concat(values, ", ")
        if sent[kind] ~= value then
            if now < (retry[kind] or 0) then
                pending = true
            elseif RemixConfig.SetConfigVariable(options[kind], value) then
                sent[kind], retry[kind], delay[kind] = value, 0, 1
            else
                delay[kind] = math.min((delay[kind] or 0.5) * 2, 60)
                retry[kind] = now + delay[kind]
                pending = true
            end
        end
    end
    dirty = pending
end
-- A material whose shader, flags or base texture Lua is about to change: an ordinary one is looked at again in the next
-- frame. The others are looked at every two seconds anyway.
local function materialName(mat) return mat:GetName() end
NativeLoaderRenderGuard.MaterialChanged = function(mat)
    local ok, name = pcall(materialName, mat)
    if not ok or type(name) ~= "string" then
        ordinary, scanned = {}, nil -- which one is not known: all of them are looked at again
        return
    end
    name = #name <= 260 and normalize(name)
    if name and ordinary[name] then
        ordinary[name] = nil
        observe(name)
    end
end
NativeLoaderEffectCategories = {Status = function()
    local L = include("nativeloader/i18n.lua").L
    print("[nativeloader] " .. string.format(L("Effect categories: %d observed materials"), #list))
    for kind, option in pairs(options) do print(option .. "=" .. (sent[kind] or "pending")) end
    return #list
end}
hook.Add("Think", "nativeloader_effect_categories", sync)
