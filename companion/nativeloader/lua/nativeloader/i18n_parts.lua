-- ADR 0418: the companion's translations for the client realm, put together from the parts the package build writes
-- beside the whole table (nativeloader/i18n_data/*.lua). A server sends no client Lua file over 64 KB compressed, and
-- the whole table (nativeloader/i18n_data.lua, which the menu and the server read from their own disk) is about five
-- times that: a player whose copy of the package differs from the host's would get none of it. Each part names what
-- it holds, { language = "zh-CN", addons = true or nil, phrases = {...} }: the package keeps file names in lower case.
-- Returns the table i18n_data.lua returns: {<language> = {...}, addons = {<language> = {...}}}.
-- Documented in i18n_parts.lua.md beside this file.
local data = { addons = {} }
local names = file.Find("nativeloader/i18n_data/*.lua", "LUA") or {}
table.sort(names)
for _, name in ipairs(names) do
    local ok, part = pcall(include, "nativeloader/i18n_data/" .. name)
    if ok and type(part) == "table" and type(part.language) == "string" and part.language ~= ""
        and type(part.phrases) == "table" then
        local target = part.addons == true and data.addons or data
        local phrases = target[part.language] or {}
        for text, translated in pairs(part.phrases) do phrases[text] = translated end
        target[part.language] = phrases
    end
end
return data
