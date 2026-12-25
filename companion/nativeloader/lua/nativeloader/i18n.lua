-- Translations of the companion's text: the RTX Remix tab, the guide and the update notice. People
-- review and edit them in companion/i18n/<language>.po of the loader's repository;
-- tools/companion_i18n.py builds those into nativeloader/i18n_data.lua when the RTX package is made, and the same
-- table in parts, which this file reads through nativeloader/i18n_parts.lua (ADR 0418).
-- The language follows Garry's Mod's (gmod_language) unless nativeloader_language names another.
-- include("nativeloader/i18n.lua") returns the module: L(text) translates now, N(text) only marks
-- text that is translated where it is shown. Documented in i18n.lua.md beside this file.
if NATIVELOADER_I18N then return NATIVELOADER_I18N end

-- The languages, each named in itself.
local LANGUAGES = {
    { "en", "English" }, { "zh-CN", "简体中文" }, { "zh-TW", "繁體中文" }, { "ja", "日本語" },
    { "ko", "한국어" }, { "fr", "Français" }, { "ru", "Русский" },
}
local LANGUAGE_ALIASES = { zh = "zh-CN", ["zh-cn"] = "zh-CN", ["zh-tw"] = "zh-TW" }

-- The parts, not the whole table: a server sends no client Lua file over 64 KB compressed, so a player whose copy of
-- the package differs from the host's could not get the whole table (ADR 0418).
local data = {}
do
    local ok, loaded = pcall(include, "nativeloader/i18n_parts.lua")
    if ok and istable(loaded) then data = loaded end
end

local chosen = CreateClientConVar("nativeloader_language", "", true, false,
    "Language of the RTX Remix tab and guide: empty follows Garry's Mod; en, zh-CN, zh-TW, ja, ko, fr, ru")
local phrase_api = language

local function language()
    local code = chosen:GetString()
    if code == "" then
        local gmod = GetConVar("gmod_language")
        code = gmod and gmod:GetString() or "en"
    end
    return code
end

local function L(text)
    local phrases = data[language()]
    local translated = phrases and phrases[text]
    if translated and translated ~= "" then return translated end
    return text
end

local function N(text)
    return text
end

-- The bundled add-ons keep a separate catalog: "Clear" is an action there, weather here.
local function A(text, code)
    code = code or language()
    code = LANGUAGE_ALIASES[code] or code
    local phrases = data.addons and data.addons[code]
    return phrases and phrases[text] or text
end

local registered = {}
local function RegisterPhrase(key, text)
    registered[key] = text
    phrase_api.Add(key, A(text))
end

local function P(text)
    local key = "nativeloader.bundle." .. util.CRC(text)
    RegisterPhrase(key, text)
    return "#" .. key
end

-- A slider's box shows the setting as the game has saved it, "0.500000", which is cut off: here it is written with the slider's
-- own decimals.
local function plainNumbers(control, decimals)
    local box = type(control) ~= "string" and control and control.TextArea
    if not box or not box.SetValue or not decimals then return end
    local set, form = box.SetValue, "%." .. math.floor(decimals) .. "f"
    box.SetValue = function(self, value)
        local number = tonumber(value)
        return set(self, number and number == number and string.format(form, number) or value)
    end
end

local PreparePanel
PreparePanel = function(panel)
    if panel.NativeLoaderFullLabels then return end
    panel.NativeLoaderFullLabels = true
    -- (rows that can be used in the narrow column of the spawn menu)
    local rows = file.Exists("nativeloader/panel_rows.lua", "LUA") and include("nativeloader/panel_rows.lua") or nil
    if not istable(rows) or not rows.Slider then rows = nil end
    for _, name in ipairs({"NumSlider", "ComboBox"}) do
        local original = panel[name]
        if original then
            panel[name] = function(self, label, ...)
                surface.SetFont("DermaDefault")
                local control, beside
                if isstring(label) and surface.GetTextSize(label) > 100 then
                    local above = self:Help(label)
                    control, beside = original(self, "", ...)
                    -- (whoever greys the control greys its words, too)
                    if type(control) ~= "string" and control then control.NativeLoaderLabel = above end
                else
                    control, beside = original(self, label, ...)
                end
                if name == "NumSlider" then plainNumbers(control, (select(4, ...))) end
                if rows and istable(control) or rows and ispanel and ispanel(control) then
                    if name == "NumSlider" then rows.Slider(control) else rows.Choice(control, beside) end
                end
                return control, beside
            end
        end
    end
    -- A group inside the page is a form of its own; whoever builds it puts it into the page before its rows (the toolgun screen's
    -- page does, and so do ours).
    local add = panel.AddItem
    if add then
        panel.AddItem = function(self, item, right, ...)
            if item and item.NumSlider and item.ComboBox and item.CheckBox then PreparePanel(item) end
            if rows and item and item.GetDataHeight then rows.List(item) end
            local made = add(self, item, right, ...)
            -- (a name with a text field or a key beside it; a list of choices gets its row from ComboBox, above)
            local pair = item and item.ClassName == "DLabel" and (istable(right) or ispanel and ispanel(right)) and not right.Choices
            if rows and pair then rows.Choice(right, item) end
            return made
        end
    end
    local button = panel.Button
    if button and rows then
        panel.Button = function(self, ...)
            local control = button(self, ...)
            if istable(control) or ispanel and ispanel(control) then rows.Button(control) end
            return control
        end
    end
    local checkbox = panel.CheckBox
    if checkbox then
        panel.CheckBox = function(self, label, ...)
            local control = checkbox(self, label, ...)
            if control.Label and control.Button then
                control.Label:SetWrap(true)
                control.Label:SetAutoStretchVertical(true)
                control.PerformLayout = function(box, width)
                    local indent = box:GetIndent() or 0
                    local left = indent + box.Button:GetWide() + 8
                    box.Button:SetPos(indent, 1)
                    box.Label:SetPos(left, 0)
                    box.Label:SetWide(math.max(1, width - left - 4))
                    box.Label:SizeToContentsY()
                    box:SetTall(math.max(17, box.Label:GetTall() + 2))
                end
            end
            return control
        end
    end
end

-- The tab is built once; build it again in the new language.
local function reload()
    timer.Create("nativeloader_language", 0.2, 1, function()
        for key, text in pairs(registered) do phrase_api.Add(key, A(text)) end
        RunConsoleCommand("spawnmenu_reload")
    end)
end

-- The main menu's Lua (the notice before the server browser, the load overlay) cannot see this client setting (R24):
-- a copy of it is kept for the menu in data/nativeloader_companion/language.txt, written only when it changes.
local LANGUAGE_FILE = "nativeloader_companion/language.txt"
local function remember()
    if not file or type(file.Read) ~= "function" or type(file.Write) ~= "function" then return end
    local value = chosen:GetString()
    if #value > 16 or not value:match("^[%w%-]*$") then return end
    -- Automatic has no file. An empty one, which this wrote until 2026-12-22, raises an error where GMod's menu reads it.
    local size = type(file.Size) == "function" and file.Size(LANGUAGE_FILE, "DATA") or nil
    if value == "" then
        if (size or -1) >= 0 or (size == nil and file.Exists(LANGUAGE_FILE, "DATA")) then file.Delete(LANGUAGE_FILE) end
        return
    end
    if size ~= 0 and file.Read(LANGUAGE_FILE, "DATA") == value then return end
    if type(file.CreateDir) == "function" then file.CreateDir("nativeloader_companion") end
    file.Write(LANGUAGE_FILE, value)
end
pcall(remember)
cvars.AddChangeCallback("nativeloader_language", function()
    reload()
    pcall(remember)
end, "nativeloader_i18n")
cvars.AddChangeCallback("gmod_language", function()
    if chosen:GetString() == "" then reload() end
end, "nativeloader_i18n")

NATIVELOADER_I18N = { L = L, N = N, A = A, P = P, RegisterPhrase = RegisterPhrase,
    PreparePanel = PreparePanel, language = language, languages = LANGUAGES }
return NATIVELOADER_I18N
