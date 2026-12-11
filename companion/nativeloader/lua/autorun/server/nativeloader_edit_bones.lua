-- Why Edit Bones could not start (the QoL round of 2026-12-10, ADR 0383). Garry's Mod's Edit Bones
-- (lua/autorun/properties/bone_manipulate.lua) makes a widget_bones entity and, in its Setup, a widget_bone entity for
-- each bone it shows. When the engine refuses one of them, Edit Bones takes back what it made and says only "Failed to
-- initialize bone manipulation widget.", which is all it can say. The engine refuses an entity when the game has about
-- 8,180 of its 8,192 networked entities in use (server.dll's own check), or when no add-on registered the class. Then
-- this adds the reason to that player's chat: how many networked entities are in use, how many Edit Bones needed and
-- the classes that hold the most, so the player knows what to remove. Nothing else of Edit Bones changes. Server realm
-- of an RTX start. Edit the English text below; its translations are in companion/i18n/<language>.po. Documented in
-- nativeloader_edit_bones.lua.md.
if NativeLoaderRTXStart and not NativeLoaderRTXStart() then return end
if not SERVER or MENU_DLL then return end

local function N(text) return text end
local TEXT = {
    full = N"Edit Bones could not start: the game has %d of its 8192 networked entities in use and Edit Bones needs %d more for this one. The most: %s.",
    unknown = N"Edit Bones could not start: the game does not know the entity class widget_bone, which an add-on has replaced.",
    other = N"Edit Bones could not start, with %d of the game's 8192 networked entities in use. The console says why.",
}
-- From here up the engine may refuse an entity (Garry's Mod: somewhere between 8064 and 8176, by temporary entities).
local NEAR_LIMIT = 8064
local CHAT_LIMIT = 250

local M = { TEXT = TEXT, NEAR_LIMIT = NEAR_LIMIT }

-- The host's language, as nativeloader_leftovers.lua reads it: the server realm of a local game shares its settings.
local phrases
local function L(text)
    if phrases == nil then
        phrases = false
        local ok, data = pcall(function()
            if not file.Exists("nativeloader/i18n_data.lua", "LUA") then return nil end
            return include("nativeloader/i18n_data.lua")
        end)
        if ok and istable(data) then
            local aliases = { zh = "zh-CN", ["zh-cn"] = "zh-CN", ["zh-tw"] = "zh-TW" }
            local function code(name)
                local convar = GetConVar(name)
                local value = convar and convar:GetString() or ""
                return aliases[value:lower()] or value
            end
            local chosen = code("nativeloader_language")
            phrases = data[chosen ~= "" and chosen or code("gmod_language")] or false
        end
    end
    local translated = istable(phrases) and phrases[text]
    return isstring(translated) and translated ~= "" and translated or text
end

-- The entities Edit Bones makes for `ent`: its widget_bones and a widget_bone for each bone that has a parent and is
-- drawn at the model's first level of detail (as its Setup counts them).
function M.Needed(ent)
    local n = 1
    for bone = 0, ent:GetBoneCount() - 1 do
        if ent:GetBoneParent(bone) > 0 and ent:BoneHasFlag(bone, BONE_USED_BY_VERTEX_LOD0) then n = n + 1 end
    end
    return n
end

-- The classes with the most networked entities, "class count, ...".
function M.Busiest(limit)
    local counts = {}
    for _, ent in ipairs(ents.GetAll()) do
        if ent:EntIndex() > 0 then
            local class = ent:GetClass()
            counts[class] = (counts[class] or 0) + 1
        end
    end
    local list = {}
    for class, n in pairs(counts) do list[#list + 1] = { class, n } end
    table.sort(list, function(a, b) return a[2] > b[2] or (a[2] == b[2] and a[1] < b[1]) end)
    local out = {}
    for i = 1, math.min(limit, #list) do out[i] = list[i][1] .. " " .. list[i][2] end
    return table.concat(out, ", ")
end

-- The networked entities in use now.
local function inUse() return ents.GetEdictCount and ents.GetEdictCount() or #ents.GetAll() end

-- The line for a Setup that returned false on `ent`; `used`: the entities in use before it began (the widgets it made
-- before the refusal are removed only at the end of the tick), else now.
function M.Reason(ent, used)
    if not (scripted_ents.GetStored and scripted_ents.GetStored("widget_bone")) then return L(TEXT.unknown) end
    used = tonumber(used) or inUse()
    local need = IsValid(ent) and M.Needed(ent) or 0
    local text
    if used + need >= NEAR_LIMIT then
        text = string.format(L(TEXT.full), used, need, M.Busiest(3))
    else
        text = string.format(L(TEXT.other), used)
    end
    return #text > CHAT_LIMIT and text:sub(1, CHAT_LIMIT) or text
end

-- Tells `ply` why Edit Bones could not start on `ent`, in the chat and on the server console.
function M.Tell(ply, ent, used)
    local ok, text = pcall(M.Reason, ent, used)
    if not (ok and isstring(text)) then return end
    MsgN("[nativeloader] " .. text)
    if IsValid(ply) then ply:PrintMessage(HUD_PRINTTALK, text) end
end

-- Wraps Edit Bones' Receive (to know who asked, and to speak after its own line) and widget_bones' Setup (to see it
-- fail). Once; false while either is not loaded yet.
local asking, failed
function M.Install()
    local property = properties and properties.List and properties.List.bone_manipulate
    local stored = scripted_ents and scripted_ents.GetStored and scripted_ents.GetStored("widget_bones")
    local widget = stored and stored.t
    if not (istable(property) and istable(widget) and isfunction(property.Receive) and isfunction(widget.Setup)) then
        return false
    end
    if property.NativeLoaderEditBones then return true end
    property.NativeLoaderEditBones = true
    local receive, setup = property.Receive, widget.Setup
    property.Receive = function(self, length, ply)
        asking, failed = ply, nil
        local ok, err = pcall(receive, self, length, ply)
        local refused = failed
        asking, failed = nil, nil
        if refused then M.Tell(ply, refused.ent, refused.used) end
        if not ok then error(err, 0) end
    end
    widget.Setup = function(self, ent, ...)
        local before = asking ~= nil and inUse() or nil
        local made = setup(self, ent, ...)
        if not made and asking ~= nil then failed = { ent = ent, used = before } end
        return made
    end
    return true
end

hook.Add("InitPostEntity", "nativeloader_edit_bones", function() M.Install() end)
M.Install()
NativeLoaderEditBones = M
