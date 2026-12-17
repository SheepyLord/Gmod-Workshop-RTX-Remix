-- ADR 0417: the companion's translations for the client realm, put together from the parts the package build writes
-- beside the whole table (nativeloader/i18n_data/<language>_<n>.lua and addons_<language>_<n>.lua). A server sends no
-- client Lua file over 64 KB compressed, and the whole table (nativeloader/i18n_data.lua, which the menu and the
-- server read from their own disk) is about five times that: a player whose copy of the package differs from the
-- host's would get none of it. Returns the table i18n_data.lua returns: {<language> = {...}, addons = {...}}.
-- Documented in i18n_parts.lua.md beside this file.
local data = { addons = {} }
local names = file.Find("nativeloader/i18n_data/*.lua", "LUA") or {}
table.sort(names)
for _, name in ipairs(names) do
    local language = name:match("^(.-)_%d+%.lua$")
    local target = data
    if language and language:sub(1, 7) == "addons_" then target, language = data.addons, language:sub(8) end
    if language and language ~= "" and language ~= "addons" then
        local ok, part = pcall(include, "nativeloader/i18n_data/" .. name)
        if ok and type(part) == "table" then
            local phrases = target[language] or {}
            for text, translated in pairs(part) do phrases[text] = translated end
            target[language] = phrases
        end
    end
end
return data
