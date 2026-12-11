-- ADR 0383: runs the companion's nativeloader_edit_bones.lua (server) in a mocked Garry's Mod and checks the reason it
-- gives when Edit Bones cannot start. Usage: luajit edit_bones_harness.lua <repo> <scenario>
local repo, scenario = arg[1], arg[2]
local function fail(fmt, ...) io.stdout:write("FAIL " .. scenario .. ": " .. string.format(fmt, ...) .. "\n") os.exit(1) end
local function check(cond, fmt, ...) if not cond then fail(fmt, ...) end end

local hooks = {}
local edicts = 300
local entities = {}
local function entity(class, index)
    local e = { class = class, index = index or (#entities + 1), valid = true }
    function e:GetClass() return self.class end
    function e:EntIndex() return self.index end
    function e:IsValid() return self.valid end
    entities[#entities + 1] = e
    return e
end
-- A ragdoll of 6 bones: 0 the root (no parent), 1 a child of the root (skipped by Setup, as GMod does), 2-4 drawn
-- children of 1, 5 a child of 1 not drawn at the first level of detail.
local ragdoll = entity("prop_ragdoll")
function ragdoll:GetBoneCount() return 6 end
function ragdoll:GetBoneParent(bone) return bone == 0 and -1 or 0 + (bone > 1 and 1 or 0) end
function ragdoll:BoneHasFlag(bone) return bone ~= 5 end
for _ = 1, 3 do entity("prop_physics") end
for _ = 1, 2 do entity("npc_citizen") end
entity("info_target", -1)

local said = {}
local player = { valid = true }
function player:IsValid() return self.valid end
function player:PrintMessage(kind, text) said[#said + 1] = { kind = kind, text = text } end

_G.SERVER = true
_G.HUD_PRINTTALK = 3
_G.BONE_USED_BY_VERTEX_LOD0 = 0x400
_G.IsValid = function(e) return e ~= nil and e.IsValid ~= nil and e:IsValid() end
_G.isfunction = function(v) return type(v) == "function" end
_G.istable = function(v) return type(v) == "table" end
_G.isstring = function(v) return type(v) == "string" end
_G.MsgN = function() end
_G.hook = { Add = function(event, name, fn) hooks[event] = hooks[event] or {} hooks[event][name] = fn end }
_G.NativeLoaderRTXStart = function() return scenario ~= "no-rtx" end
_G.ents = { GetAll = function() return entities end, GetEdictCount = function() return edicts end }
_G.table.sort = table.sort
_G.math = math
_G.string = string

-- Translations: nativeloader/i18n_data.lua, chosen by nativeloader_language.
local language = scenario == "translated" and "fr" or ""
_G.GetConVar = function(name)
    if name == "nativeloader_language" then return { GetString = function() return language end } end
    if name == "gmod_language" then return { GetString = function() return "en" end } end
end
local french = "Edit Bones n'a pas pu démarrer : %d sur 8192, %d de plus. Les plus nombreuses : %s."
_G.file = { Exists = function(path) return scenario == "translated" and path == "nativeloader/i18n_data.lua" end }
_G.include = function(path)
    check(path == "nativeloader/i18n_data.lua", "included %s", path)
    return { fr = {
        ["Edit Bones could not start: the game has %d of its 8192 networked entities in use and Edit Bones needs %d more for this one. The most: %s."] = french,
    } }
end

-- Garry's Mod's Edit Bones, as far as this script reaches it: Receive makes a widget_bones and calls its Setup.
local setupResult = true
local widgetStored = { t = {} }
function widgetStored.t:Setup(ent) self.target = ent return setupResult end
local stored = { widget_bones = widgetStored, widget_bone = { t = {} } }
if scenario == "unknown-class" then stored.widget_bone = nil end
_G.scripted_ents = { GetStored = function(name) return stored[name] end }
local receiveError
local property = {}
function property:Receive(length, ply)
    if receiveError then error(receiveError) end
    local widget = setmetatable({}, { __index = widgetStored.t })
    if not widget:Setup(ragdoll) then
        ply:PrintMessage(HUD_PRINTTALK, "Failed to initialize bone manipulation widget.")
    end
end
_G.properties = { List = { bone_manipulate = property } }
if scenario == "late" then _G.properties = { List = {} } end

local chunk, err = loadfile(repo .. "/companion/nativeloader/lua/autorun/server/nativeloader_edit_bones.lua")
if not chunk then fail("cannot load: %s", tostring(err)) end
chunk()
local M = _G.NativeLoaderEditBones

if scenario == "no-rtx" then
    check(M == nil, "loaded in a start without RTX")
    check(property.NativeLoaderEditBones == nil, "Edit Bones was wrapped without RTX")
    io.stdout:write("PASS " .. scenario .. "\n") os.exit(0)
end
check(M ~= nil, "no NativeLoaderEditBones")
local mode = scenario

if scenario == "late" then
    -- Edit Bones not loaded yet at load time: InitPostEntity installs it.
    check(not property.NativeLoaderEditBones, "wrapped before Edit Bones existed")
    _G.properties = { List = { bone_manipulate = property } }
    hooks.InitPostEntity.nativeloader_edit_bones()
    check(property.NativeLoaderEditBones, "InitPostEntity did not wrap Edit Bones")
    mode = "full"
end

check(M.Needed(ragdoll) == 4, "Needed counted %d, not 4 (the widget_bones and 3 bones)", M.Needed(ragdoll))
local receive = property.Receive
check(M.Install() == true and property.Receive == receive, "a second Install wrapped Edit Bones again")

if mode == "success" then
    setupResult = true
    property:Receive(0, player)
    check(#said == 0, "said %d lines when Edit Bones started", #said)
elseif mode == "full" then
    setupResult, edicts = false, 8170
    property:Receive(0, player)
    check(#said == 2, "said %d lines, not GMod's and the reason", #said)
    check(said[1].text == "Failed to initialize bone manipulation widget.", "GMod's line came second: %s", said[1].text)
    local text = said[2].text
    check(said[2].kind == HUD_PRINTTALK, "the reason is not in the chat")
    check(text:find("8170 of its 8192", 1, true), "no count in: %s", text)
    check(text:find("needs 4 more for this one", 1, true), "no need in: %s", text)
    check(text:find("prop_physics 3, npc_citizen 2, prop_ragdoll 1", 1, true), "no classes in: %s", text)
    check(not text:find("info_target", 1, true), "a server-only entity was counted: %s", text)
elseif mode == "unknown-class" then
    setupResult = false
    property:Receive(0, player)
    check(#said == 2 and said[2].text:find("does not know the entity class widget_bone", 1, true), "said: %s",
        tostring(said[2] and said[2].text))
elseif mode == "other" then
    setupResult, edicts = false, 412
    property:Receive(0, player)
    check(#said == 2 and said[2].text:find("with 412 of the game's 8192", 1, true), "said: %s", tostring(said[2] and said[2].text))
elseif mode == "nobody-asked" then
    -- Setup called by another path than Edit Bones' request: nobody to tell.
    setupResult, edicts = false, 8170
    local widget = setmetatable({}, { __index = widgetStored.t })
    check(widget:Setup(ragdoll) == false, "the wrapper changed Setup's answer")
    check(#said == 0, "told a player %d lines outside a request", #said)
elseif mode == "receive-error" then
    receiveError = "boom"
    local ok, err2 = pcall(property.Receive, property, 0, player)
    check(not ok and tostring(err2):find("boom", 1, true), "the original's error was not raised again: %s", tostring(err2))
    receiveError = nil
    setupResult, edicts = false, 8170
    local widget = setmetatable({}, { __index = widgetStored.t })
    widget:Setup(ragdoll)
    check(#said == 0, "the asking player stayed after an error")
elseif mode == "translated" then
    setupResult, edicts = false, 8170
    property:Receive(0, player)
    check(#said == 2 and said[2].text:find("n'a pas pu", 1, true) and said[2].text:find("8170 sur 8192", 1, true),
        "not translated: %s", tostring(said[2] and said[2].text))
elseif mode == "long" then
    setupResult, edicts = false, 8170
    for i = 1, 3 do for _ = 1, 5 do entity(string.rep("x", 90) .. i) end end
    property:Receive(0, player)
    check(#said == 2 and #said[2].text <= 250, "a line of %d characters", said[2] and #said[2].text or -1)
else
    fail("unknown scenario")
end
io.stdout:write("PASS " .. scenario .. "\n")
