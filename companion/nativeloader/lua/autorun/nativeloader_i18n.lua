-- Sends the companion's translations to clients: the RTX Remix tab, the guide and the update notice
-- include them (nativeloader/i18n.lua). The guide's pages go with them. Documented in
-- nativeloader_i18n.lua.md beside this file.
-- ADR 0206: nothing in a start where this machine's loader did not activate RTX (NativeLoaderRTXStart, set by
-- !!!!nativeloader_engine_guard.lua, which runs first).
if NativeLoaderRTXStart and not NativeLoaderRTXStart() then return end
if SERVER then
    AddCSLuaFile("nativeloader/i18n.lua")
    -- The translations in parts, which nativeloader/i18n_parts.lua puts together in the client realm: a server sends
    -- no client Lua file over 64 KB compressed, and the whole table (i18n_data.lua) is larger (ADR 0418).
    AddCSLuaFile("nativeloader/i18n_parts.lua")
    for _, name in ipairs(file.Find("nativeloader/i18n_data/*.lua", "LUA") or {}) do
        AddCSLuaFile("nativeloader/i18n_data/" .. name)
    end
    if file.Exists("nativeloader/guide_pages.lua", "LUA") then AddCSLuaFile("nativeloader/guide_pages.lua") end
    -- The rules the client controllers include (eye whites, painted shadows, solid hair), and the
    -- top-right notice and the engine guard's message (R23); what the pages say to the renderer (New effects, RTX Water, glass).
    for _, name in ipairs({"renderer_options", "panel_rows", "eye_white_names", "eye_white_vtf", "painted_shadows", "solid_hair", "notice", "engine_guard_words"}) do
        if file.Exists("nativeloader/" .. name .. ".lua", "LUA") then AddCSLuaFile("nativeloader/" .. name .. ".lua") end
    end
    util.AddNetworkString("nativeloader_localized_chat")
    function NATIVELOADER_LOCALIZED_CHAT(player, text, arguments)
        net.Start("nativeloader_localized_chat")
        net.WriteString(text)
        net.WriteTable(arguments or {})
        net.Send(player)
    end
else
    local i18n = include("nativeloader/i18n.lua")
    net.Receive("nativeloader_localized_chat", function()
        local text, arguments = net.ReadString(), net.ReadTable()
        local ok, message = pcall(string.format, i18n.A(text), unpack(arguments))
        if ok then chat.AddText(message) end
    end)
end
