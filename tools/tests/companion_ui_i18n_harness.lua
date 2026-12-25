-- Exercise the built catalogs, metadata phrases, language changes and server-to-client notices.
local dataPath, modulePath, autorunPath = ...
local values = {gmod_language = "zh-CN", nativeloader_language = ""}
local callbacks, phrases, queued = {}, {}, nil
local data = dofile(dataPath)
local function convar(name) return {GetString = function() return values[name] end} end
file = {Exists = function() return true end, Find = function() return {} end}  -- Find: the parts (ADR 0418)
include = function() return data end
istable = function(v) return type(v) == "table" end
isstring = function(v) return type(v) == "string" end
CreateClientConVar = function(name) return convar(name) end
GetConVar = function(name) return convar(name) end
language = {Add = function(key, text) phrases[key] = text end}
util = {CRC = function(text) return tostring(#text) end, AddNetworkString = function() end}
cvars = {AddChangeCallback = function(name, fn) callbacks[name] = fn end}
timer = {Create = function(_, _, _, fn) queued = fn end}
RunConsoleCommand = function(command) assert(command == "spawnmenu_reload") end
surface = {SetFont = function() end, GetTextSize = function(text) return #text * 10 end}
local i18n = dofile(modulePath)
for _, code in ipairs({"zh-CN", "zh-TW", "ja", "ko", "fr", "ru"}) do
    values.nativeloader_language = code
    assert(i18n.L("Sky and weather") ~= "Sky and weather", code .. " companion lookup")
    assert(i18n.A("Settings") ~= "Settings", code .. " add-on lookup")
    assert(i18n.A("player-model.mdl") == "player-model.mdl", "user data fallback")
end
assert(i18n.A("Settings", "zh-tw") == "設定", "add-on language alias")
values.nativeloader_language = "zh-CN"
local token = i18n.P("Settings")
assert(phrases[token:sub(2)] == "设置", "initial metadata translation")
values.nativeloader_language = "fr"
callbacks.nativeloader_language()
queued()
assert(phrases[token:sub(2)] == "Paramètres", "metadata language switch")
values.nativeloader_language = ""
values.gmod_language = "zh-TW"
callbacks.gmod_language()
queued()
assert(phrases[token:sub(2)] == "設定", "follow game language")
local panel = {labels = {}}
panel.Help = function(self, text) self.labels[#self.labels + 1] = text end
panel.NumSlider = function(_, text, name, minimum, maximum)
    assert(text == "" and name == "example" and minimum == 0 and maximum == 1)
    return "slider"
end
i18n.PreparePanel(panel)
i18n.PreparePanel(panel)
assert(panel:NumSlider("A long translated label", "example", 0, 1) == "slider")
assert(#panel.labels == 1, "long labels are shown once without changing control values")
-- A slider's box says a number as the slider does, and a long label belongs to its control.
local shown
local real = {Help = function(_, text) return {words = text} end, NumSlider = function(_, text, name, minimum, maximum, decimals) assert(maximum == 3 and minimum == 0 and name == "example") return {TextArea = {SetValue = function(_, v) shown = v end}} end}
i18n.PreparePanel(real)
local slider = real:NumSlider("A long translated label", "example", 0, 3, 2)
assert(slider.NativeLoaderLabel.words == "A long translated label", "the words above a control are known to it")
slider.TextArea:SetValue("0.500000") assert(shown == "0.50", "two decimals: " .. tostring(shown)) slider.TextArea:SetValue("12") assert(shown == "12.00") slider.TextArea:SetValue("") assert(shown == "", "what is no number stays")
real:NumSlider("Short", "example", 0, 3, 0).TextArea:SetValue("100.000000") assert(shown == "100", "none: " .. tostring(shown))
-- A group is a form in the page: put into it, it is prepared like the page itself; any other item is only passed on.
local items = {}
local outer = {AddItem = function(_, item, right) items[#items + 1] = item return right end, Help = function(_, text) return {words = text} end, NumSlider = function() return {} end}
i18n.PreparePanel(outer)
local inner = {Help = function(_, text) return {words = text} end, ComboBox = function() return {} end, CheckBox = function() return {} end, NumSlider = function(_, text) return {text = text} end}
assert(outer:AddItem(inner, "kept") == "kept" and items[1] == inner, "it goes where it should")
local groupSlider = inner:NumSlider("A long translated label", "example", 0, 1, 0) assert(groupSlider.text == "" and groupSlider.NativeLoaderLabel.words == "A long translated label", "a group's rows are the page's")
local plain = {} outer:AddItem(plain) assert(items[2] == plain and next(plain) == nil, "nothing is done to what is no form") assert(outer:AddItem(nil) == nil, "nor to nothing")
-- A name with a text field or a key beside it gets the row of a choice, a list with columns its own; a choice's pair is ComboBox's.
do
    local asked, before = {}, include
    local rows = {Slider = function(c) return c end, Button = function(c) return c end,
        Choice = function(control, name) asked[#asked + 1] = "pair" assert(control.field and name.ClassName == "DLabel") end, List = function() asked[#asked + 1] = "list" end}
    include = function(path) return path == "nativeloader/panel_rows.lua" and rows or before(path) end
    local page = {AddItem = function() end} i18n.PreparePanel(page) include = before
    page:AddItem({ClassName = "DLabel"}, {field = true}) page:AddItem({ClassName = "DLabel"}, {Choices = {}}) page:AddItem({ClassName = "DButton"}, {field = true})
    page:AddItem({ClassName = "DLabel"}) page:AddItem({GetDataHeight = function() return 17 end}) assert(table.concat(asked, " ") == "pair list", table.concat(asked, " "))
end

local sent, receive, displayed = {}, nil, nil
AddCSLuaFile = function() end
net = {
    Start = function(name) sent.name = name end,
    WriteString = function(text) sent.text = text end,
    WriteTable = function(arguments) sent.arguments = arguments end,
    Send = function(player) sent.player = player end,
    Receive = function(_, fn) receive = fn end,
    ReadString = function() return sent.text end,
    ReadTable = function() return sent.arguments end,
}
SERVER = true
dofile(autorunPath)
NATIVELOADER_LOCALIZED_CHAT("recipient", "Glass damage: %d / %d", {12, 30})
assert(sent.player == "recipient" and sent.text == "Glass damage: %d / %d")
SERVER = false
include = function() return i18n end
chat = {AddText = function(text) displayed = text end}
dofile(autorunPath)
receive()
assert(displayed == "玻璃損傷：12 / 30", displayed)
print("Companion catalog, metadata, layout and localized notice checks passed")
