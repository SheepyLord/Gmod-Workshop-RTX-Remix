-- MIT. The words of the page, in the language of the game or the one chosen for the RTX Remix tab; made from fluid/i18n by tools/fluid_i18n.py.
local data = include("nlfluid/i18n_data.lua")
local I = {}
local aliases = {zh = "zh-CN", ["zh-cn"] = "zh-CN", ["zh-tw"] = "zh-TW"}
function I.Language()
    local own = GetConVar("nativeloader_language")
    local code = own and own:GetString() or ""
    if code == "" then
        local game = GetConVar("gmod_language")
        code = game and game:GetString() or "en"
    end
    return aliases[string.lower(code)] or code
end
function I.L(text)
    local words = data[I.Language()]
    return words and words[text] or text
end
return I
