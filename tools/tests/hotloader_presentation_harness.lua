-- What the client does for a character that comes into view (AttachPresentation in mmdhl/instances.lua), loaded from the
-- shipped file, with natives that count and a JSON reader of its own for what they are given.
-- usage: luajit hotloader_presentation_harness.lua <mmdhl/instances.lua>
local function check(ok, why) if not ok then error("FAIL " .. why, 2) end end
function IsValid(v) return type(v) == "table" and v.valid ~= false end
function istable(v) return type(v) == "table" end
function LocalPlayer() return {} end
function RealTime() return 0 end
function CurTime() return 0 end
timer = {Simple = function() end}
hook = {Add = function() end, Remove = function() end}
local written, decoded = {}, 0
local function encode(v)
    if type(v) ~= "table" then return type(v) == "string" and string.format("%q", v) or tostring(v) end
    local out, array = {}, #v > 0 or next(v) == nil
    if array then for _, x in ipairs(v) do out[#out + 1] = encode(x) end return "[" .. table.concat(out, ",") .. "]" end
    local keys = {} for k in pairs(v) do keys[#keys + 1] = k end table.sort(keys)
    for _, k in ipairs(keys) do out[#out + 1] = string.format("%q:", k) .. encode(v[k]) end
    return "{" .. table.concat(out, ",") .. "}"
end
local function decode(s)
    local at, value = 1
    function value()
        local c = s:sub(at, at)
        if c == "{" or c == "[" then
            local out, close = {}, c == "{" and "}" or "]"
            at = at + 1
            while s:sub(at, at) ~= close do
                check(at <= #s, "text ends in the middle")
                local key
                if c == "{" then key = value() check(s:sub(at, at) == ":", "no colon at " .. at) at = at + 1 else key = #out + 1 end
                check(out[key] == nil, "twice: " .. tostring(key))
                out[key] = value()
                if s:sub(at, at) == "," then at = at + 1 else check(s:sub(at, at) == close, "no comma at " .. at) end
            end
            at = at + 1
            return out
        elseif c == '"' then
            local to = s:find('"', at + 1, true) local out = s:sub(at + 1, to - 1) at = to + 1 return out
        end
        local word = s:match("^[%w%.%-]+", at) check(word, "no value at " .. at) at = at + #word
        if word == "true" then return true elseif word == "false" then return false end
        return assert(tonumber(word), word)
    end
    local out = value()
    check(at == #s + 1, "text goes on after its end")
    return out
end
util = {TableToJSON = function(t) local text = encode(t) written[#written + 1] = text return text end}

local descriptions, made, ready = {person = '{"name":"person","boneList":["a","b"]}'}, {}, false
local native = {
    RequestAsset = function() end, RemoveSourceShadow = function() end, DestroyInstance = function() end,
    AssetInfo = function(id) if not ready then return nil, "loading" end return descriptions[id] end,
    CreateInstance = function(id, text) made[#made + 1] = {id = id, options = decode(text), text = text} return #made end,
}
mmdhl = {native = native, assets = {}, L = function(text) return text end, RenderAvailable = function() return true end, MountPackage = function() return true end,
    PresentationReleased = function() return false end, PresentationSuppressed = function() return false end,
    HostsServer = function() return true end,
    GetGlobalSettings = function() return {collisionFlags = 7, iterations = 10} end,
    Decode = function(text, err) if text == nil then return nil, err end decoded = decoded + 1 return decode(text) end,
    GetAsset = function(ent) return ent.asset end, GetRig = function(ent) return ent.rig end, NoteCharacter = function() end, SettleCharacters = function() end}
dofile(arg[1])
local count = 0
local function character(asset, rig)
    count = count + 1
    local ent = {asset = asset, rig = rig, index = count}
    function ent:GetClass() return "npc_citizen" end
    function ent:EntIndex() return self.index end
    function ent:GetNW2Int() return 0 end
    function ent:GetNW2String() return "" end
    function ent:GetNW2Float(_, default) return default end
    function ent:IsPlayer() return false end
    function ent:IsRagdoll() return false end
    function ent:GetModel() return self.rig.model end
    function ent:LookupBone() return 0 end
    function ent:InvalidateBoneCache() end
    function ent:CallOnRemove() end
    return ent
end
local rig = {key = "rig1", model = "models/a.mdl", materialGma = "a.gma", bones = {{name = "a"}, {name = "b"}}}
local first = character("person", rig)
-- While the natives still load, nothing is decoded and nothing written.
local ok, why, again = mmdhl.AttachPresentation(first)
check(ok == false and why == "loading" and again == true, "an unloaded model") check(decoded == 0 and #written == 0, "work for a model that is not there")
ready = true
check(mmdhl.AttachPresentation(first) == true, "the first one") check(decoded == 1, decoded .. " descriptions decoded")
local options = made[1].options
check(options.rigManifest.key == "rig1" and options.rigManifest.bones[2].name == "b", "the rig did not arrive")
check(options.backend == "source" and options.presentationDriven == true and options.collisionFlags == 7 and options.iterations == 10 and options.sourceEntity == 1, "the settings did not arrive")
check(mmdhl.assets.person.name == "person", "no description kept")
-- Two more of the same model, and the first again after it was out of view: the rig is not written again, the
-- description not decoded again, and the natives are told the same with their own entity.
local rigs = 0
local function rigWritten() rigs = 0 for _, text in ipairs(written) do if text:find("rig1", 1, true) then rigs = rigs + 1 end end return rigs end
check(rigWritten() == 1, rigs .. " times written")
check(mmdhl.AttachPresentation(character("person", rig)) and mmdhl.AttachPresentation(character("person", rig)), "the others")
mmdhl.ReleasePresentation(first) check(mmdhl.AttachPresentation(first), "the first one again")
check(#made == 4 and rigWritten() == 1 and decoded == 1, "four characters: " .. rigs .. " rigs written, " .. decoded .. " descriptions decoded")
check(made[3].options.sourceEntity == 3 and made[4].options.sourceEntity == 1 and made[4].options.rigManifest.key == "rig1", "the wrong entity")
-- Another rig of the same model is another text. A description that changed, or was forgotten, is decoded again.
check(mmdhl.AttachPresentation(character("person", {key = "rig2", model = "models/a.mdl", materialGma = "a.gma", bones = {}})), "another rig")
check(made[5].options.rigManifest.key == "rig2" and decoded == 1, "the other rig did not arrive")
descriptions.person = '{"name":"person","boneList":["a","b","c"]}'
check(mmdhl.AttachPresentation(character("person", rig)) and decoded == 2 and #mmdhl.assets.person.boneList == 3, "a new description was not read")
mmdhl.assets.person = nil
check(mmdhl.AttachPresentation(character("person", rig)) and decoded == 3 and mmdhl.assets.person, "a forgotten description was not read")
-- Natives that read the carrier from the cache themselves get its key, not its text. While they read, nothing is made and
-- the next frame asks again; without the file they get the text.
local asked, answer = 0
native.RequestRig = function(key) asked = asked + 1 check(key == "rig1", "which carrier") if answer == nil then return nil, "no file" end return answer end
local texts, worlds = #written, #made
answer = false
local late = character("person", rig)
for _ = 1, 3 do local done, reason, soon = mmdhl.AttachPresentation(late) check(done == false and reason == nil and soon == "soon", "it does not wait") end
check(asked == 3 and #made == worlds and #written == texts and not late.MMDHLClientInstance, "something was made meanwhile")
answer = true
check(mmdhl.AttachPresentation(late) and #made == worlds + 1, "it does not come")
options = made[#made].options
check(options.rigKey == "rig1" and options.rigManifest == nil and options.sourceEntity == late.index and options.iterations == 10, "the key did not arrive")
answer = nil
check(mmdhl.AttachPresentation(character("person", rig)), "without the file")
options = made[#made].options
check(options.rigKey == nil and options.rigManifest.key == "rig1", "the text did not arrive")
native.RequestRig = nil
-- A rig whose text is at hand is not written at all.
local known = {key = "rig3", model = "models/a.mdl", materialGma = "a.gma"}
local before = #written
check(mmdhl.RigText(known, '{"key":"rig3"}') == '{"key":"rig3"}' and mmdhl.RigText(known) == '{"key":"rig3"}' and #written == before, "a text at hand was not used")
print("PASS presentation")
