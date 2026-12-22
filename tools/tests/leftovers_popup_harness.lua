-- ADR 0235: the companion's real autorun/client/nativeloader_leftovers_popup.lua and nativeloader/leftovers_window.lua
-- in a mocked client realm (data folder, game folder, the loader's journal, translations, timers, VGUI). See the
-- adjacent .md. Usage: luajit <this> <repo> <scenario>
local root, scenario = ...
local lib = dofile(root .. "/tools/tests/leftovers_test_lib.lua")
local POPUP = root .. "/companion/nativeloader/lua/autorun/client/nativeloader_leftovers_popup.lua"
local WINDOW = root .. "/companion/nativeloader/lua/nativeloader/leftovers_window.lua"
local STATE = "nativeloader_companion/leftovers_state.json"
local DISMISSED = "nativeloader_companion/leftovers_popup.txt"
local JOURNAL = "native-loader/state.json"
local RELEASES = "https://github.com/SheepyLord/Gmod-Workshop-RTX-Remix/releases/latest"
local NOW = 1800000000
-- The game folder, by scenario: the loader's two files (ADR 0308) and the Lua engine of the default, prerelease and dev
-- branches (the x86-64 branch keeps its own in bin/win64). Every other scenario: the default branch without the loader.
local WINMM, WSOCK32 = "bin/win64/winmm.dll", "bin/win64/wsock32.dll"
local ENGINE = "garrysmod/bin/win64/lua_shared.dll"
local FOLDERS = {
    ["loader"] = { [ENGINE] = true, [WINMM] = true, [WSOCK32] = true },
    ["loader-x64"] = { [WINMM] = true },
    ["loader-x64-both"] = { [WINMM] = true, [WSOCK32] = true },
    ["gone-x64"] = {},
    ["no-wsock32"] = { [ENGINE] = true, [WINMM] = true },
    ["no-wsock32-french"] = { [ENGINE] = true, [WINMM] = true },
    ["no-winmm"] = { [ENGINE] = true, [WSOCK32] = true },
    ["no-winmm-x64"] = { [WSOCK32] = true },
}
local folder = FOLDERS[scenario] or { [ENGINE] = true }
-- With one of the two files there: the one that is missing, and the one to delete by hand.
local MISSING = { ["no-wsock32"] = "wsock32.dll", ["no-wsock32-french"] = "wsock32.dll", ["no-winmm"] = "winmm.dll",
    ["no-winmm-x64"] = "winmm.dll" }
local LEFT = { ["wsock32.dll"] = "winmm.dll", ["winmm.dll"] = "wsock32.dll" }
local missing = MISSING[scenario]
local MISSING_INTRO = "The native loader is two files in bin\\win64, winmm.dll and wsock32.dll, and %s is missing. Without it, RTX Remix can neither start nor remove itself, so parts of it may still show or look wrong."

local function eq(x, y, what) if x ~= y then error((what or "value") .. ": expected " .. tostring(y) .. ", got " .. tostring(x), 2) end end

local data, base, hooks, opened, clipboard, included = {}, {}, {}, {}, {}, {}
-- On another machine's server ("remote", "joined") this file comes from that server, which sends the translations
-- without their content: an include of them fails there, and Garry's Mod tells the player the add-on is creating errors.
local away = scenario == "remote" or scenario == "joined"
local vgui, record = lib.fakeVgui()
local env = setmetatable({}, { __index = _G })
env._G = env
env.CLIENT = true
env.os = { time = function() return NOW end }
env.istable = function(v) return type(v) == "table" end
env.isstring = function(v) return type(v) == "string" end
env.isfunction = function(v) return type(v) == "function" end
env.IsValid = function(v) return type(v) == "table" and v.valid ~= false end
env.Color = function(r, g, b, a) return { r = r, g = g, b = b, a = a or 255 } end
env.ScrW = function() return 3840 end
env.ScrH = function() return 2160 end
env.surface = { CreateFont = function() end, SetDrawColor = function() end, DrawRect = function() end }
env.draw = { RoundedBox = function() end }
env.vgui = vgui
env.gui = { OpenURL = function(url) opened[#opened + 1] = url end }
env.SetClipboardText = function(text) clipboard[#clipboard + 1] = text end
env.util = { JSONToTable = lib.decode }
env.NativeLoaderRTXStart = function() return scenario == "rtx" end
env.game = { SinglePlayer = function() return not away and scenario ~= "host" end }
env.LocalPlayer = function() return { valid = true, IsListenServerHost = function() return scenario == "host" end } end
env.GetConVar = function(name)
    local french = scenario == "french" or scenario == "no-wsock32-french"
    if name == "gmod_language" then return { GetString = function() return french and "fr" or "en" end } end
    return nil
end
env.hook = {
    Add = function(event, id, fn) hooks[event] = hooks[event] or {} hooks[event][id] = fn end,
    Remove = function(event, id) if hooks[event] then hooks[event][id] = nil end end,
}
env.timer = { Simple = function(_, fn) fn() end }
env.file = {
    Exists = function(path, where)
        if where == "BASE_PATH" then
            assert(path == WINMM or path == WSOCK32 or path == ENGINE, "the game folder file asked: " .. tostring(path))
            if scenario == "unreadable" then error("the game folder cannot be read") end
            return folder[path] == true
        end
        if where == "LUA" then return path == "nativeloader/i18n_data.lua" end
        if where == "DATA" then return data[path] ~= nil end
        error("unexpected file.Exists " .. tostring(path) .. " " .. tostring(where))
    end,
    Read = function(path, where)
        if where == "DATA" then return data[path] end
        if where == "BASE_PATH" then return base[path] end
        error("unexpected file.Read " .. tostring(path) .. " " .. tostring(where))
    end,
    Write = function(path, text) data[path] = text end,
    CreateDir = function() end,
}
env.include = function(path)
    included[#included + 1] = path
    if path == "nativeloader/i18n_data.lua" then
        if away then error("Couldn't include file 'nativeloader\\i18n_data.lua' - File not found or is empty") end
        return { fr = { ["RTX Remix is still in this game, but its loader is gone"] = "FR toujours là",
            ["RTX Remix is still in this game, but a file of its loader is missing"] = "FR fichier manquant",
            [MISSING_INTRO] = "FR %s manque" } }
    end
    eq(path, "nativeloader/leftovers_window.lua", "include")
    local chunk = assert(loadfile(WINDOW))
    setfenv(chunk, env)
    return chunk()
end

-- The loader's journal: the package's files in each place, another package's beside them.
local function journal()
    local files = {}
    for _, path in ipairs({ "garrysmod/addons/remixbinary/lua/autorun/cl_rtx.lua", "garrysmod/addons/nativeloader/addon.json",
        "garrysmod/addons/!advanced_material_editor/lua/x.lua", "garrysmod/lua/bin/gmsv_nlrtxclient_win64.dll",
        "garrysmod/lua/bin/gmcl_RTXFixesBinary_win64.dll", "rtx-remix/mods/base_mod/mod.usda",
        "rtx-remix/mods/nativeloader_ui/startup_message.txt", "garrysmod/data/remix_map_configs/default.txt",
        "native-loader/packages/gmod-rtx-remix/1/native/manifest.json" }) do
        files[#files + 1] = { path = path, package = "gmod-rtx-remix" }
    end
    files[#files + 1] = { path = "garrysmod/addons/house_rtx/lua/a.lua", package = "modern-house-rtx" }
    files[#files + 1] = { path = "rtx-remix/mods/house/mod.usda", package = "modern-house-rtx" }
    return lib.encode({ schema = 1, current = { files = files } })
end

local function setState(outcome, why, at)
    data[STATE] = lib.encode({ outcome = outcome, error = why, at = at or NOW - 20 })
end

-- What each scenario finds.
if scenario == "refused" or scenario == "french" or scenario == "host" or scenario == "remote" or scenario == "click" or
        scenario == "gone-x64" then
    setState("refused", "another Garry's Mod runs from this folder")
    base[JOURNAL] = journal()
elseif scenario == "removed" or scenario == "partly" then
    setState(scenario == "removed" and "removed" or "partly removed")
    base[JOURNAL] = journal()
elseif scenario == "stale" then
    setState("removed", nil, NOW - 3600)
    base[JOURNAL] = journal()
elseif scenario == "no-journal" then
    setState("not needed", "the loader has deployed nothing here (no native-loader/state.json)")
elseif scenario == "dismissed" then
    setState("refused", "another Garry's Mod runs from this folder")
    base[JOURNAL] = journal()
    data[DISMISSED] = "dismissed\n"
elseif scenario == "no-state" then
    base[JOURNAL] = journal()
elseif missing then
    -- The server did nothing in this start (ADR 0459); what an earlier game wrote a moment ago is not about this one.
    setState(scenario == "no-winmm" and "removed" or "refused", "another Garry's Mod runs from this folder")
    base[JOURNAL] = journal()
end

local chunk = assert(loadfile(POPUP))
setfenv(chunk, env)
chunk()

local function arrive()
    for _, fn in pairs(hooks.InitPostEntity or {}) do fn() end
end
local function window() return record.frames[#record.frames] end
local function has(texts, text)
    for _, t in ipairs(texts) do if t == text then return true end end
    return false
end
local function includes(path)
    local n = 0
    for _, p in ipairs(included) do if p == path then n = n + 1 end end
    return n
end

if scenario == "rtx" or scenario == "loader" or scenario == "loader-x64" or scenario == "loader-x64-both" or
        scenario == "unreadable" then
    eq(hooks.InitPostEntity, nil, "the hook")
    eq(#included, 0, "files included")
elseif scenario == "remote" or scenario == "joined" or scenario == "removed" or scenario == "partly" or scenario == "dismissed" then
    -- No window, and nothing read for one: neither the window nor the translations (a failed include on another
    -- machine's server is an error Garry's Mod shows the player).
    eq(#included, 0, "files included before the map")
    arrive()
    eq(#record.frames, 0, "windows")
    eq(#included, 0, "files included")
elseif scenario == "refused" or scenario == "host" or scenario == "french" or scenario == "stale" or scenario == "no-state" or
        scenario == "click" or scenario == "gone-x64" or missing then
    eq(#included, 0, "files included before the map")
    arrive()
    eq(#record.frames, 1, "windows")
    eq(includes("nativeloader/i18n_data.lua"), 1, "the translations read once, for the window")
    local frame = window()
    eq(frame.popup, true, "the window takes the mouse")
    local texts = record.texts(frame)
    local other = "Delete the loader's other file from GarrysMod\\bin\\win64: "
    if missing then
        local french = scenario == "no-wsock32-french"
        eq(texts[1], french and "FR fichier manquant" or "RTX Remix is still in this game, but a file of its loader is missing", "the title")
        eq(texts[2], french and "FR wsock32.dll manque" or string.format(MISSING_INTRO, missing), "the explanation names the missing file")
        assert(has(texts, other .. LEFT[missing]), "the file that is left, to delete by hand")
    else
        eq(texts[1], scenario == "french" and "FR toujours là" or "RTX Remix is still in this game, but its loader is gone", "the title")
        eq(texts[2], "The native loader (winmm.dll and wsock32.dll in bin\\win64) was removed while RTX Remix's files stayed in this game. Without the loader, RTX Remix can neither start nor remove itself, so parts of it may still show or look wrong.", "the explanation")
        for _, t in ipairs(texts) do assert(not t:find(other, 1, true), "a file of the loader to delete with both gone") end
    end
    if scenario == "stale" or scenario == "no-state" or missing then
        for _, t in ipairs(texts) do assert(not t:find("It could not remove itself now", 1, true), "a reason from another game") end
    else
        assert(has(texts, "It could not remove itself now: another Garry's Mod runs from this folder."), "the server's reason")
    end
    assert(has(texts, "Recommended: put the native loader back"), "the recommendation")
    assert(has(texts, "1. Download the loader's zip from the latest release (Open the release page) and put both winmm.dll and wsock32.dll from it into GarrysMod\\bin\\win64."), "both files to put back")
    assert(has(texts, "3. To remove RTX Remix: unsubscribe from it, start Garry's Mod once and quit. The loader removes everything it installed and puts your own files back. Then delete winmm.dll and wsock32.dll from GarrysMod\\bin\\win64."), "both files to delete at the end")
    assert(has(texts, "Delete these folders from GarrysMod\\garrysmod\\addons: !advanced_material_editor, nativeloader, remixbinary"), "the add-ons, sorted, the package's only")
    assert(has(texts, "Delete these files from GarrysMod\\garrysmod\\lua\\bin: gmcl_RTXFixesBinary_win64.dll, gmsv_nlrtxclient_win64.dll"), "the modules")
    assert(has(texts, "Delete these folders from GarrysMod\\rtx-remix\\mods: base_mod, nativeloader_ui"), "the package's mods only")
    assert(has(texts, "Delete these folders from GarrysMod\\garrysmod\\data: remix_map_configs"), "the data folders")
    assert(has(texts, "Last, delete GarrysMod\\native-loader. Your own files the loader had moved aside are in its backup folder: take back what you need first."))
    local buttons = record.buttons(frame)
    eq(#buttons, 4, "the buttons")
    eq(buttons[1].text, "Open the release page", "button 1")
    eq(buttons[2].text, "Copy these steps", "button 2")
    eq(buttons[3].text, "Don't show this again", "button 3")
    eq(buttons[4].text, "Close", "button 4")
    if scenario == "click" then
        buttons[1].DoClick()
        eq(opened[1], RELEASES, "the release page")
        eq(frame.valid, true, "the window stays after opening the page")
        buttons[2].DoClick()
        assert(clipboard[1] and clipboard[1]:find("Recommended: put the native loader back", 1, true)
            and clipboard[1]:find(RELEASES, 1, true), "the steps on the clipboard")
        eq(buttons[2].text, "Copied", "the copy button says so")
        buttons[3].DoClick()
        eq(data[DISMISSED], "dismissed\n", "Don't show this again remembered")
        eq(frame.valid, false, "the window closed")
    end
elseif scenario == "no-journal" then
    arrive()
    eq(includes("nativeloader/i18n_data.lua"), 1, "the translations read once, for the window")
    local texts = record.texts(window())
    assert(has(texts, "The loader's record of what it installed is gone. Delete the RTX Remix folders from GarrysMod\\garrysmod\\addons (nativeloader, remixbinary and the others it added), its files from GarrysMod\\garrysmod\\lua\\bin and its mods from GarrysMod\\rtx-remix\\mods; the uninstall steps on GitHub list them: https://github.com/SheepyLord/Gmod-Workshop-RTX-Remix#uninstalling"), "the steps without a journal")
    for _, t in ipairs(texts) do assert(not t:find("Delete these folders from", 1, true), "a list without a journal") end
elseif scenario == "window-paths" then
    -- The window writes nothing outside the companion's data folder, whatever a spec says.
    local show = env.include("nativeloader/leftovers_window.lua").Show
    for _, path in ipairs({ "../cfg/autoexec.cfg", "nativeloader_companion/../x.txt", "other/x.txt" }) do
        local frame = show({ title = "t", buttons = { { text = "x", dismiss = path } } })
        record.buttons(frame)[1].DoClick()
        eq(data[path], nil, "written to " .. path)
        eq(frame.valid, false, "closed")
    end
    local frame = show({ title = "t", buttons = { { text = "x", url = "file:///c:/windows" } } })
    record.buttons(frame)[1].DoClick()
    eq(#opened, 0, "a page that is not https")
else
    error("unknown scenario " .. tostring(scenario))
end
print("PASS " .. scenario)
