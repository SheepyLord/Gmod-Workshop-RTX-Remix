-- Blood Overhaul RTX patterns, colour schemes and mixer (resources by permission, ADR 0124).
local BO = BloodOverhaul
local cv = {
    enable = CreateClientConVar("bloodoverhaul_enable", "1", true, false),
    scheme = CreateClientConVar("bloodoverhaul_scheme", "realistic", true, false),
    variety = CreateClientConVar("bloodoverhaul_variety", "1", true, false),
    size = CreateClientConVar("bloodoverhaul_size", "1", true, false, "Splat size", 0.25, 3),
    droplets = CreateClientConVar("bloodoverhaul_droplets", "1", true, false),
}
for family, defaults in pairs({ red = {150, 16, 14}, alien = {199, 179, 61} }) do
    for i, channel in ipairs({ "r", "g", "b" }) do
        local name = family .. "_" .. channel
        cv[name] = CreateClientConVar("bloodoverhaul_" .. name, tostring(defaults[i]), true, false, "Blood colour", 0, 255)
    end
end
BO.ConVars = cv
local STOCK = { [0] = Color(150, 16, 14), [1] = Color(199, 179, 61), [2] = Color(110, 140, 30),
    [4] = Color(199, 179, 61), [5] = Color(110, 140, 30), [6] = Color(170, 210, 35) }
local FAMILIES = { [0] = "red", [1] = "alien", [2] = "green", [4] = "alien", [5] = "green", [6] = "worker" }
local CODES = { red = 0, alien = 1, green = 2, worker = 6 }
local function custom(family)
    return Color(cv[family .. "_r"]:GetInt(), cv[family .. "_g"]:GetInt(), cv[family .. "_b"]:GetInt())
end
-- Whether a scheme gives every pattern a colour of its own.
function BO.ColourVaries(code)
    if not cv.enable:GetBool() or cv.scheme:GetString() == "realistic" then return false end
    local scheme = BO.GetScheme(cv.scheme:GetString())
    return (code == 0 and scheme.red or scheme.alien) == "rainbow"
end
function BO.Colour(code, index)
    if not STOCK[code] then return end
    local scheme = BO.GetScheme(cv.scheme:GetString())
    local mode = code == 0 and scheme.red or scheme.alien
    if not cv.enable:GetBool() or cv.scheme:GetString() == "realistic" then return STOCK[code] end
    if mode == "rainbow" then return HSVToColor(((index or 1) * 0.6180339887 * 360) % 360, 0.78, 0.95) end
    if mode == "custom" then return custom(code == 0 and "red" or "alien") end
    return IsColor(mode) and mode or STOCK[code]
end
BO.Family = function(code) return FAMILIES[code] end
BO.StockColour = function(code) return STOCK[code] end
-- One palette index per impact. A flat palette still allows different stain silhouettes.
function BO.DropColour(code, index)
    return cv.droplets:GetBool() and BO.Colour(code, index) or STOCK[code]
end
function BO.ImpactSample(code)
    if not FAMILIES[code] then return end
    local varies = BO.ColourVaries(code)
    local variety = cv.variety:GetBool()
    local index = varies and variety and math.random(#BO.Shapes) or 1
    return { code = code, index = index, colour = BO.DropColour(code, index), mixed = variety and not varies }
end
function BO.SourceActive()
    return NativeLoaderRasterActive == true or NativeLoaderDX9Active == true
end
local cached, originals = {}, {}
local function remember(mat, model)
    -- Separate Lua userdata can refer to the same engine material. Key by its canonical name.
    local name = string.lower(mat:GetName())
    if originals[name] then return end
    local key = model and "$color2" or "$color"
    local colour = mat:GetVector(key) or Vector(1, 1, 1)
    local texture = mat:GetTexture("$basetexture")
    originals[name] = { mat = mat, texture = texture, texture_name = texture and texture:GetName(),
        colour = Vector(colour.x, colour.y, colour.z), key = key }
end
local function restore()
    for _, original in pairs(originals) do
        local mat = original.mat
        -- Retain the original ITexture above, but rebind by name like normal scheme painting.
        -- Passing the userdata back left native engine decal draws missing under RTX in QA.
        if original.texture_name then mat:SetTexture("$basetexture", original.texture_name) end
        mat:SetVector(original.key, original.colour)
    end
    originals = {}
end
local function paint(name, texture, col, model)
    local mat = Material(name)
    if not mat or mat:IsError() then return end
    -- Subrect shares its parent's variables. Other add-ons' shaders must not be retinted.
    local shader = string.lower(mat:GetShader())
    if not shader:find(model and "vertexlitgeneric" or "lightmappedgeneric", 1, true) then return end
    remember(mat, model)
    mat:SetTexture("$basetexture", texture)
    mat:SetVector(model and "$color2" or "$color", Vector(col.r / 255, col.g / 255, col.b / 255))
    return mat
end
function BO.Pattern(code, index)
    local family, shape = FAMILIES[code], BO.Shapes[index]
    if not family or not shape then return end
    local name = "decals/bloodoverhaul/" .. family .. "/" .. shape.key
    if not cv.enable:GetBool() then return Material(name) end
    if not cached[name] then
        local col = BO.Colour(code, index)
        local natural = code == 0 and cv.scheme:GetString() == "realistic"
        local tex = "decals/bloodoverhaul/tex/" .. shape.key .. (natural and "" or "_n")
        cached[name] = paint(name, tex, natural and color_white or col)
        cached[name .. "_model"] = paint(name .. "_model", tex, natural and color_white or col, true)
    end
    return cached[name]
end
function BO.ModelPattern(code, index)
    local mat = BO.Pattern(code, index)
    if mat and cached["decals/bloodoverhaul/" .. FAMILIES[code] .. "/" .. BO.Shapes[index].key .. "_model"] then return mat end
end
-- A pattern is two materials and a texture of 1.4 MB. Loaded at the first landing of a drop of it, in the middle of a
-- frame, it held that frame up for some 25 ms, and the first fights of a map had 26 such frames. An impact knows the
-- patterns of its drops when it is made, so they are loaded while the drops still fly, one material at the end of each
-- frame, where the game waits for its render thread anyway (ADR 0520).
-- `place`, if given, is called once the pattern is there.
local due, waiting, tried = {first = 1, last = 0}, {}, {}
function BO.Ready(code, index)
    local family, shape = FAMILIES[code], BO.Shapes[index]
    if not family or not shape or not cv.enable:GetBool() then return true end
    local name = "decals/bloodoverhaul/" .. family .. "/" .. shape.key
    return cached[name] ~= nil or tried[name] == true
end
function BO.Prepare(code, index, place)
    if BO.Ready(code, index) then
        if place then place() end
        return
    end
    local key = code * 64 + index
    local entry = waiting[key]
    if not entry then
        entry = {code = code, index = index, key = key, places = {}}
        waiting[key], due.last = entry, due.last + 1
        due[due.last] = entry
    end
    if place then entry.places[#entry.places + 1] = place end
end
hook.Add("PostRender", "nativeloader_blood_patterns", function()
    local entry = due[due.first]
    if not entry then return end
    local name = "decals/bloodoverhaul/" .. FAMILIES[entry.code] .. "/" .. BO.Shapes[entry.index].key
    if not entry.half then
        entry.half = Material(name) -- with its texture; the model's material comes with the next frame
        return
    end
    due[due.first], waiting[entry.key] = nil, nil
    due.first = due.first + 1
    BO.Pattern(entry.code, entry.index)
    tried[name] = true
    for _, place in ipairs(entry.places) do place() end
end)
local stock = {}
local TEX = "decals/bloodoverhaul/tex/"
for code, count in pairs({ [0] = 8, [1] = 6 }) do
    for i = 1, count do
        local family = FAMILIES[code]
        stock[#stock + 1] = { code = code, index = i,
            world = (code == 0 and "decals/blood" or "decals/yblood") .. i .. "_subrect",
            model = "decals/bloodoverhaul/" .. family .. "/bo_blood" .. i .. "_model",
            natural = code == 0 and TEX .. "bo_blood" .. i, neutral = TEX .. "bo_blood" .. i .. "_n" }
    end
end
for i = 1, 5 do
    for _, family in ipairs({ "flesh", "alienflesh", "antlion" }) do
        local name = "decals/" .. family .. "/" .. (family == "flesh" and "blood" or "shot") .. i
        stock[#stock + 1] = { code = family == "flesh" and 0 or 1, index = i + 26,
            world = name .. "_subrect", model = name, natural = family == "flesh" and name,
            neutral = TEX .. (family == "flesh" and "flesh" or "alienflesh") .. i .. "_n" }
    end
end
local function apply_stock()
    -- These are exactly the engine/flesh materials recoloured by the original cl_core.lua.
    -- Stains and legacy DecalModulate base materials retain their published textures/PBR.
    for _, entry in ipairs(stock) do
        local natural = entry.natural and cv.scheme:GetString() == "realistic"
        local texture = natural and entry.natural or entry.neutral
        local colour = natural and color_white or BO.Colour(entry.code, entry.index)
        paint(entry.world, texture, colour)
        paint(entry.model, texture, colour, true)
    end
end
-- A different add-on may win the same path with a shared Subrect or replace the
-- texture later. Only the neutral tintable material painted here can be mixed.
function BO.StockWorld(code, index)
    local name = (code == 0 and "decals/blood" or "decals/yblood") .. index .. "_subrect"
    local original = originals[name]
    local mat = original and original.mat
    if not mat or mat:IsError() then return false end
    local shader = string.lower(mat:GetShader())
    if shader ~= "lightmappedgeneric" and not shader:match("^lightmappedgeneric_dx%d+$") then return false end
    local tint, expected = mat:GetVector("$color"), BO.Colour(code, index)
    if not tint or not expected or math.abs(tint.x - expected.r / 255) > .0001
        or math.abs(tint.y - expected.g / 255) > .0001 or math.abs(tint.z - expected.b / 255) > .0001 then return false end
    local texture = mat:GetTexture("$basetexture")
    return texture and string.lower(texture:GetName()) == TEX .. "bo_blood" .. index .. "_n"
end
function BO.Apply()
    local previous = cached
    cached = {}
    -- Enabled palette changes follow R20's paint-only path. Retain the original baseline
    -- until disabling instead of restoring/repainting every already-used decal material.
    if cv.enable:GetBool() then apply_stock() else restore() end
    -- Only already-used materials need retinting. Do not load every shape/PBR map at startup.
    for family, code in pairs(CODES) do
        for i, s in ipairs(BO.Shapes) do
            if cv.enable:GetBool() and previous["decals/bloodoverhaul/" .. family .. "/" .. s.key] then BO.Pattern(code, i) end
        end
    end
    hook.Run("NativeLoaderBloodColoursChanged")
end
hook.Add("InitPostEntity", "nativeloader_blood_materials", BO.Apply)
timer.Simple(0, BO.Apply)
for name in pairs(cv) do
    cvars.AddChangeCallback("bloodoverhaul_" .. name, BO.Apply, "nativeloader_blood")
end

local incoming = {}
for code, count in pairs({ [0] = 8, [1] = 6 }) do
    for i = 1, count do
        local prefix = code == 0 and "decals/blood" or "decals/yblood"
        incoming[prefix .. i], incoming[prefix .. i .. "_subrect"] = { code, i }, { code, i }
    end
end
local original_decal = util.DecalEx
BO.OrigDecalEx = original_decal
function util.DecalEx(mat, ent, pos, normal, colour, w, h)
    local entry = mat and incoming[string.lower(mat:GetName())]
    if entry and cv.enable:GetBool() and not BO.SourceActive() then
        local index = cv.variety:GetBool() and math.random(#BO.Shapes) or ((entry[2] - 1) % #BO.Shapes + 1)
        local replacement = BO.Pattern(entry[1], index)
        if replacement then
            mat = replacement
            local scale = math.Clamp(cv.size:GetFloat(), 0.25, 3)
            w, h = (w or 1) * scale, (h or 1) * scale
        end
    end
    return original_decal(mat, ent, pos, normal, colour, w, h)
end
local emitter_meta = FindMetaTable("CLuaEmitter")
if emitter_meta and emitter_meta.Add then
    local original_add = emitter_meta.Add
    BO.OrigEmitterAdd = original_add
    emitter_meta.Add = function(self, mat, pos, ...)
        local name = type(mat) == "string" and mat or (mat and mat:GetName())
        local entry = name and incoming[string.lower(name)]
        if entry and cv.enable:GetBool() and cv.droplets:GetBool() and BO.ParticleMaterial and not BO.SourceActive() then
            local index = cv.variety:GetBool() and math.random(#BO.Shapes) or 1
            local particle = original_add(self, mat, pos, ...)
            -- Standard SetMaterial also lets generic observers see the final material when they
            -- wrap Add outside this mixer. No per-add-on RTX registration is needed.
            local replacement = particle and BO.ParticleMaterial(entry[1], index, false)
            if replacement then particle:SetMaterial(replacement) end
            return particle
        end
        return original_add(self, mat, pos, ...)
    end
end
concommand.Add("bloodoverhaul_apply", BO.Apply)
concommand.Add("bloodoverhaul_reset", function()
    for _, c in pairs(cv) do RunConsoleCommand(c:GetName(), c:GetDefault()) end
    RunConsoleCommand("nativeloader_blood_impacts", "1")
    RunConsoleCommand("nativeloader_blood_amount", "1")
end)
concommand.Add("bloodoverhaul_test", function()
    local ply = LocalPlayer()
    if not IsValid(ply) then return end
    local tr = ply:GetEyeTrace()
    if not tr.Hit or tr.HitSky then return end
    local side = tr.HitNormal:Cross(Vector(0, 0, 1))
    if side:LengthSqr() < 0.01 then side = Vector(1, 0, 0) end
    for i, code in ipairs({ 0, 1 }) do
        local m = BO.Pattern(code, math.random(#BO.Shapes))
        if m then util.DecalEx(m, tr.Entity, tr.HitPos + side * (i * 32 - 48), tr.HitNormal, color_white, 1, 1) end
    end
end)
