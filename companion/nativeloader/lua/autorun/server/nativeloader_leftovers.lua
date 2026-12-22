-- RTX a removed loader left in the game (ADR 0206). The loader removes the RTX package at the first start after it
-- goes, but only a start that runs the loader does: with the loader's two files deleted from bin/win64 first,
-- everything it deployed stays, and Garry's Mod runs the package's add-ons without the runtime (the RTX Remix tab, the
-- fixes' sky). In the server realm of a local game, when this machine's loader did not start RTX and both its files are
-- gone, the RTX client module (gmsv_nlrtxclient) removes it with the loader's own uninstall: once the server's Lua has
-- loaded (Initialize), so that no autorun of this start loses its file half-way, and before the player's client realm
-- starts. The console settings RTX sessions changed are put back, and the player is told to restart. Edit the English
-- text below; its translations are in companion/i18n/<language>.po. Documented in nativeloader_leftovers.lua.md.
if not SERVER or MENU_DLL or NativeLoaderLeftoversAutorun then return end
NativeLoaderLeftoversAutorun = true
if game.IsDedicated() then return end
if NativeLoaderRTXStart and NativeLoaderRTXStart() then return end
-- The loader is still installed (a start through an off switch): it removes what it deployed itself, and a start
-- through an off switch loads none of the package's native code, so the module is not loaded at all. It checks again.
do
    -- Either of the loader's two files (ADR 0308) keeps the package in the game, also where it takes both to start: a
    -- player who has one put it there, or lost the other (Windows Defender removed loader 1.0.4's wsock32.dll). The
    -- client's window tells them which file is missing (nativeloader_leftovers_popup.lua, ADR 0459).
    for _, name in ipairs({ "bin/win64/winmm.dll", "bin/win64/wsock32.dll" }) do
        local ok, found = pcall(file.Exists, name, "BASE_PATH")
        if not ok or found then return end
    end
end

local function N(text) return text end
local TEXT = {
    -- The chat lines: Player:ChatPrint takes at most 255 bytes, in every language. The window names the files.
    removed = N"RTX Remix was removed from this game because its loader is gone. Restart Garry's Mod to finish.",
    partly = N"RTX Remix was partly removed from this game because its loader is gone. Restart Garry's Mod; the console lists what stayed.",
    -- The short window after a removal (ADR 0235).
    title = N"RTX Remix was removed from this game",
    windowRemoved = N"The native loader (winmm.dll and wsock32.dll in bin\\win64) is gone, so RTX Remix removed itself from this game. Restart Garry's Mod to finish.",
    windowPartly = N"The native loader (winmm.dll and wsock32.dll in bin\\win64) is gone, so RTX Remix removed itself from this game, but some files stayed; the console lists them. Restart Garry's Mod.",
    again = N"To use RTX Remix again, put both winmm.dll and wsock32.dll back into GarrysMod\\bin\\win64 and subscribe to RTX Remix on the Workshop.",
    ok = N"OK",
}

-- What this start did, for the client's window (nativeloader_leftovers_popup.lua, ADR 0235): the server and the
-- player's client realm of a local game share this machine's data folder.
local STATE = "nativeloader_companion/leftovers_state.json"
local function record(outcome, why)
    pcall(function()
        file.CreateDir("nativeloader_companion")
        file.Write(STATE, util.TableToJSON({ outcome = outcome, error = why and tostring(why) or nil, at = os.time() }))
    end)
end

-- The window's source, read now: the removal takes this add-on's files, the client's copy with them, so the short
-- window goes to the player as Lua (ADR 0235).
local WINDOW = file.Read("nativeloader/leftovers_window.lua", "LUA")

-- The player's language, read now: the removal takes this add-on's files, its translations with them.
local phrases
do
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
        phrases = data[chosen ~= "" and chosen or code("gmod_language")]
    end
end
local function L(text)
    local translated = istable(phrases) and phrases[text]
    return isstring(translated) and translated ~= "" and translated or text
end

local function say(text) MsgN("[nativeloader] " .. text) end

-- The short window on the player's screen. Garry's Mod sends at most 254 characters of Lua at a time
-- (Player:SendLua), so the window's source and its text go as hexadecimal in pieces, and a last line runs them.
local function sendWindow(ply, spec)
    if not isstring(WINDOW) or WINDOW == "" then return false end
    local payload = util.TableToJSON({ source = WINDOW, spec = spec })
    if not isstring(payload) then return false end
    local hex = payload:gsub(".", function(c) return string.format("%02x", string.byte(c)) end)
    ply:SendLua("NLLW={}")
    for i = 1, #hex, 200 do ply:SendLua("NLLW[#NLLW+1]='" .. hex:sub(i, i + 199) .. "'") end
    ply:SendLua("local d=util.JSONToTable((table.concat(NLLW):gsub('..',function(h)return string.char(tonumber(h,16))end)))" ..
        "NLLW=nil local f=d and CompileString(d.source,'nativeloader_leftovers_window',false)" ..
        " if isfunction(f) then f().Show(d.spec) end")
    return true
end

-- In the chat once the player is in the game (their first own move, as the RTX fixes tell a full load), in a single
-- player game or to a listen server's host; Garry's Mod's own chat shows it, so no Lua of this add-on is needed there.
-- With `window`, the short window too.
local function tell(text, window)
    local function show(ply)
        if IsValid(ply) and (game.SinglePlayer() or ply:IsListenServerHost()) then
            ply:ChatPrint(text)
            if window then sendWindow(ply, window) end
        end
    end
    hook.Add("PlayerInitialSpawn", "nativeloader_leftovers", function(ply)
        hook.Add("SetupMove", ply, function(self, mover, _, cmd)
            if self ~= mover or cmd:IsForced() then return end
            hook.Remove("SetupMove", self)
            show(self)
        end)
    end)
end

hook.Add("Initialize", "nativeloader_leftovers", function()
    hook.Remove("Initialize", "nativeloader_leftovers")
    local loaded = pcall(require, "nlrtxclient")
    local api = loaded and rawget(_G, "NativeLoaderLeftovers")
    if not istable(api) or not isfunction(api.Remove) then
        record("no module", "the RTX client module (garrysmod/lua/bin/gmsv_nlrtxclient_win64.dll) did not load")
        return
    end
    local ok, result = pcall(api.Remove)
    if not ok or not istable(result) then
        record("failed", ok and "no answer" or result)
        return
    end
    if result.outcome == "not needed" then
        record("not needed", result.error)
        return
    end
    local outcome = tostring(result.outcome)
    if outcome ~= "removed" and outcome ~= "partly removed" then
        record(outcome, result.error)
        say("The native loader (winmm.dll and wsock32.dll in bin/win64) is gone, but RTX Remix's files were not removed now: " ..
            tostring(result.error) .. ". The next local game tries again.")
        return
    end
    record(outcome)
    say(string.format("The native loader (winmm.dll and wsock32.dll in bin/win64) is gone: RTX Remix %s. %d files deleted, %d of yours put back.",
        outcome, tonumber(result.deleted) or 0, tonumber(result.restored) or 0))
    if (tonumber(result.former) or 0) > 0 then
        say(string.format("%d files of an earlier RTX installation kept in %s.", result.former, tostring(result.former_folder)))
    end
    if (tonumber(result.aside) or 0) > 0 then
        say(string.format("%d files this game holds open moved to %s; delete that folder whenever you like.",
            result.aside, tostring(result.aside_folder)))
    end
    if outcome == "partly removed" then
        for _, line in ipairs(istable(result.notes) and result.notes or {}) do say("  " .. tostring(line)) end
    end
    -- The player's own values of the console settings RTX sessions changed (the loader puts them back at a start
    -- without RTX; it is gone).
    local restored = {}
    for _, pair in ipairs(istable(result.restore) and result.restore or {}) do
        if istable(pair) and isstring(pair[1]) and isstring(pair[2]) then
            RunConsoleCommand(pair[1], pair[2])
            restored[#restored + 1] = pair[1] .. " " .. pair[2]
        end
    end
    if #restored > 0 then say("Console settings put back: " .. table.concat(restored, ", ")) end
    tell(L(outcome == "removed" and TEXT.removed or TEXT.partly), {
        title = L(TEXT.title),
        paragraphs = { L(outcome == "removed" and TEXT.windowRemoved or TEXT.windowPartly), L(TEXT.again) },
        buttons = { { text = L(TEXT.ok), close = true } },
    })
end)
