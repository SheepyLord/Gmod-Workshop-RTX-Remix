-- ADR 0206. Two harnesses in one, see the adjacent .md. Usage:
--   luajit <this> <repo> trigger <scenario>   the companion's real autorun/server/nativeloader_leftovers.lua in a
--                                             mocked server realm, with a mocked RTX client module
--   luajit <this> <repo> gate <file> <rtx>    an autorun file whose first line of code is the RTX-start gate, in an
--                                             environment that fails on any other global; rtx is "yes" or "no"
local root, mode, a, b = ...

local function eq(x, y, what) if x ~= y then error((what or "value") .. ": expected " .. tostring(y) .. ", got " .. tostring(x), 2) end end

if mode == "gate" then
    -- ADR 0395: the file's head, up to and with its first line of code (the gate), then a line of its own work.
    -- Some of the package's files are GMod's dialect of Lua (!=, continue), which LuaJIT does not read; the head is
    -- plain Lua, and the test checks that the gate is the file's first line of code.
    local path, rtx, kind = a, b == "yes", arg[5] or "autorun"
    local f = assert(io.open(path, "rb"))
    local head = {}
    for line in f:lines() do
        head[#head + 1] = line
        local s = line:gsub("^%s+", "")
        if s ~= "" and s:sub(1, 2) ~= "--" then break end
    end
    f:close()
    local chunk = assert(loadstring(table.concat(head, "\n") .. "\nNL_PAST_THE_GATE = true", "=" .. path))
    local touched
    -- An entity, weapon or tool file may mark its own table (ENT, SWEP, TOOL) and nothing else; an entity's also names a
    -- type and base, without which the game refuses the table (with a console line) before the companion's hook sees
    -- it. A file that stands in for Sandbox's own class ("sandbox:<class>") runs Sandbox's file instead and marks nothing.
    local own = {}
    local sandbox = kind:match("^sandbox:(.+)$")
    local table_name = sandbox and "ENT" or kind
    local marks = setmetatable({}, {
        __index = function(_, key) touched = touched or ("read " .. tostring(key)) error("read " .. tostring(key), 2) end,
        __newindex = function(_, key, value)
            if sandbox then touched = touched or ("set " .. tostring(key)) error("set " .. tostring(key), 2) end
            if key == "NativeLoaderStandDown" and value == true then own.marked = true return end
            if kind == "ENT" and key == "Type" and value == "anim" then own.typed = true return end
            if kind == "ENT" and key == "Base" and value == "base_anim" then own.based = true return end
            error("set " .. tostring(key), 2)
        end,
    })
    local env = setmetatable({}, {
        __index = function(_, key)
            if key == "NativeLoaderRTXStart" then return function() return rtx end end
            if key == "NATIVELOADER_VERIFIED_MULTIPLAYER" then return nil end
            if key == table_name then return marks end
            if key == "include" and sandbox then
                return function(file)
                    if file ~= "sandbox/entities/entities/" .. sandbox .. ".lua" then error("included " .. tostring(file), 2) end
                    own.included = true
                end
            end
            touched = touched or key
            error("touched " .. tostring(key), 2)
        end,
        __newindex = function(_, key) touched = touched or key error("set " .. tostring(key), 2) end,
    })
    setfenv(chunk, env)
    local ok, err = pcall(chunk)
    if rtx then
        -- Past the gate the file goes on to its own work, which this empty environment refuses.
        if ok or not touched then error("the file did nothing past the gate: " .. tostring(err)) end
        if own.marked then error("an RTX start marked the class") end
    elseif not ok then
        error("a start without RTX ran past the gate: " .. tostring(err))
    elseif sandbox and not own.included then
        error("a start without RTX did not run Sandbox's own " .. sandbox)
    elseif kind ~= "autorun" and not sandbox and not own.marked then
        error("a start without RTX left the class unmarked")
    elseif kind == "ENT" and not (own.typed and own.based) then
        error("a start without RTX left the entity without a type and base, which the game refuses with a console line")
    end
    print("PASS gate " .. path .. " " .. b)
    return
end

local scenario = a
local SCRIPT = root .. "/companion/nativeloader/lua/autorun/server/nativeloader_leftovers.lua"
local WINDOW_FILE = root .. "/companion/nativeloader/lua/nativeloader/leftovers_window.lua"
local STATE = "nativeloader_companion/leftovers_state.json"
local lib = dofile(root .. "/tools/tests/leftovers_test_lib.lua")
local function readAll(path) local f = assert(io.open(path, "rb")) local s = f:read("*a") f:close() return s end
local WINDOW_SOURCE = readAll(WINDOW_FILE)
local written, sent = {}, {}
local REMOVED = "RTX Remix was removed from this game because its loader is gone. Restart Garry's Mod to finish."
local PARTLY = "RTX Remix was partly removed from this game because its loader is gone. Restart Garry's Mod; the console lists what stayed."

local hooks, required, commands, said, chat, removes = {}, {}, {}, {}, {}, 0
local results = {
    removed = { outcome = "removed", deleted = 12, restored = 1, former = 2, aside = 1, error = "",
        former_folder = "native-loader/backup/former-rtx/20261113T000000Z",
        aside_folder = "native-loader/backup/in-use/20261113T000000Z", notes = {}, restore = { { "r_3dsky", "1" } } },
    partly = { outcome = "partly removed", deleted = 3, restored = 0, former = 0, aside = 0, error = "",
        former_folder = "", aside_folder = "", notes = { "garrysmod/lua/bin/x.dll: could not be deleted yet" }, restore = {} },
    refused = { outcome = "refused", deleted = 0, restored = 0, former = 0, aside = 0, former_folder = "", aside_folder = "",
        error = "another Garry's Mod runs from this folder", notes = {}, restore = {} },
    ["not-needed"] = { outcome = "not needed", error = "the native loader is installed (bin/win64/winmm.dll or bin/win64/wsock32.dll)", notes = {},
        restore = {} },
}
local answer = results[scenario] or results.removed
if scenario == "french" then answer = results.removed end

local api = { Remove = function()
    removes = removes + 1
    if scenario == "module-error" then error("boom") end
    return answer
end }

local env = setmetatable({}, { __index = _G })
env._G = env
env.SERVER = true
env.istable = function(v) return type(v) == "table" end
env.isstring = function(v) return type(v) == "string" end
env.isfunction = function(v) return type(v) == "function" end
env.IsValid = function(v) return type(v) == "table" and v.valid ~= false end
env.game = { IsDedicated = function() return scenario == "dedicated" end, SinglePlayer = function() return true end }
env.NativeLoaderRTXStart = function() return scenario == "rtx-start" end
env.file = { Exists = function(path, where)
    -- Either of the loader's two files (ADR 0308) keeps the package in the game, on every branch (ADR 0459).
    if path == "bin/win64/winmm.dll" or path == "bin/win64/wsock32.dll" then
        eq(where, "BASE_PATH", "the loader's search path")
        if path == "bin/win64/winmm.dll" then return scenario == "loader-installed" end
        return scenario == "loader-installed-wsock32"
    end
    if path == "nativeloader/i18n_data.lua" then return where == "LUA" end
    error("unexpected file.Exists " .. tostring(path))
end, Read = function(path, where)
    -- ADR 0235: the window's source, read at load, before a removal takes it.
    eq(path, "nativeloader/leftovers_window.lua", "file.Read")
    eq(where, "LUA", "the window's search path")
    return WINDOW_SOURCE
end, Write = function(path, data)
    written[path] = data
end, CreateDir = function() end }
env.util = { TableToJSON = lib.encode }
env.include = function(path)
    eq(path, "nativeloader/i18n_data.lua", "include")
    return { fr = { [REMOVED] = "FR retiré", [PARTLY] = "FR en partie", ["RTX Remix was removed from this game"] = "FR titre" } }
end
env.GetConVar = function(name)
    if name == "gmod_language" then return { GetString = function() return scenario == "french" and "fr" or "en" end } end
    return nil  -- nativeloader_language: the client realm has not made it yet
end
env.MsgN = function(text) said[#said + 1] = text end
env.hook = {
    Add = function(event, id, fn) hooks[event] = hooks[event] or {} hooks[event][id] = fn end,
    Remove = function(event, id) if hooks[event] then hooks[event][id] = nil end end,
}
env.require = function(name)
    required[#required + 1] = name
    if scenario == "no-module" then error("Module not found!") end
    rawset(env, "NativeLoaderLeftovers", api)
end
env.RunConsoleCommand = function(name, value) commands[#commands + 1] = name .. " " .. value end

local chunk = assert(loadfile(SCRIPT))
setfenv(chunk, env)
chunk()

local function said_with(part)
    for _, line in ipairs(said) do if line:find(part, 1, true) then return true end end
    return false
end
local function initialize()
    for _, fn in pairs(hooks.Initialize or {}) do fn() end
end
-- What the server left for the client's window (ADR 0235).
local function state()
    local data = written[STATE]
    return data and lib.decode(data)
end
local function stateIs(outcome, why)
    local s = state()
    assert(s, "no state written for the client")
    eq(s.outcome, outcome, "the state's outcome")
    eq(s.error, why, "the state's reason")
    assert(type(s.at) == "number" and math.abs(s.at - os.time()) <= 2, "the state's time")
end
-- The Lua the server sent, run in a client realm with a VGUI stand-in: what the short window shows.
local function shortWindow()
    eq(sent[1], "NLLW={}", "the first line sent")
    for i, line in ipairs(sent) do
        assert(#line <= 254, "line " .. i .. " is " .. #line .. " bytes; Player:SendLua takes at most 254")
    end
    local vgui, record = lib.fakeVgui()
    local client = setmetatable({}, { __index = _G })
    client.util = { JSONToTable = lib.decode }
    client.isfunction = function(v) return type(v) == "function" end
    client.istable = function(v) return type(v) == "table" end
    client.isstring = function(v) return type(v) == "string" end
    client.IsValid = function(v) return type(v) == "table" and v.valid ~= false end
    client.vgui = vgui
    client.Color = function(r, g, bl, al) return { r = r, g = g, b = bl, a = al or 255 } end
    client.ScrW = function() return 1920 end
    client.ScrH = function() return 1080 end
    client.surface = { CreateFont = function() end, SetDrawColor = function() end, DrawRect = function() end }
    client.draw = { RoundedBox = function() end }
    local compiled
    client.CompileString = function(code, name)
        compiled = code
        local f, err = loadstring(code, name)
        if not f then return err end
        setfenv(f, client)
        return f
    end
    for _, line in ipairs(sent) do
        local f = assert(loadstring(line))
        setfenv(f, client)
        f()
    end
    eq(compiled, WINDOW_SOURCE, "the window's source as the client received it")
    eq(rawget(client, "NLLW"), nil, "the pieces are let go")
    eq(#record.frames, 1, "windows shown")
    return record.texts(record.frames[1]), record.buttons(record.frames[1])
end

-- The player arrives: their first own move, after a forced one, is when the chat shows the notice.
local function arrive()
    local ply = { valid = true, IsListenServerHost = function() return true end,
                  ChatPrint = function(_, text) chat[#chat + 1] = text end,
                  SendLua = function(_, code) sent[#sent + 1] = code end }
    for _, fn in pairs(hooks.PlayerInitialSpawn or {}) do fn(ply) end
    local move = (hooks.SetupMove or {})[ply]
    if move then
        move(ply, ply, nil, { IsForced = function() return true end })
        eq(#chat, 0, "chat before the player's own move")
        move(ply, ply, nil, { IsForced = function() return false end })
    end
end

if scenario == "rtx-start" or scenario == "dedicated" or scenario == "loader-installed" or scenario == "loader-installed-wsock32" then
    eq(hooks.Initialize, nil, "the Initialize hook")
    eq(#required, 0, "modules loaded")
    eq(next(written), nil, "files written")
elseif scenario == "no-module" then
    initialize()
    eq(#required, 1, "modules loaded")
    eq(required[1], "nlrtxclient", "module")
    eq(#said, 0, "console lines")
    eq(hooks.PlayerInitialSpawn, nil, "the arrival hook")
    stateIs("no module", "the RTX client module (garrysmod/lua/bin/gmsv_nlrtxclient_win64.dll) did not load")
elseif scenario == "not-needed" or scenario == "module-error" then
    initialize()
    eq(removes, 1, "removal calls")
    eq(#said, 0, "console lines")
    eq(#commands, 0, "console commands")
    eq(hooks.PlayerInitialSpawn, nil, "the arrival hook")
    if scenario == "not-needed" then
        stateIs("not needed", "the native loader is installed (bin/win64/winmm.dll or bin/win64/wsock32.dll)")
    else
        local s = state()
        eq(s and s.outcome, "failed", "the state's outcome")
        assert(tostring(s.error):find("boom", 1, true), "the state's reason")
    end
elseif scenario == "refused" then
    initialize()
    assert(said_with("were not removed now: another Garry's Mod runs from this folder. The next local game tries again."), table.concat(said, "\n"))
    eq(#commands, 0, "console commands")
    eq(hooks.PlayerInitialSpawn, nil, "the arrival hook")
    stateIs("refused", "another Garry's Mod runs from this folder")
elseif scenario == "removed" or scenario == "french" then
    initialize()
    eq(hooks.Initialize and next(hooks.Initialize), nil, "the Initialize hook removes itself")
    assert(said_with("RTX Remix removed. 12 files deleted, 1 of yours put back."), table.concat(said, "\n"))
    assert(said_with("2 files of an earlier RTX installation kept in native-loader/backup/former-rtx/20261113T000000Z."))
    assert(said_with("1 files this game holds open moved to native-loader/backup/in-use/20261113T000000Z"))
    assert(said_with("Console settings put back: r_3dsky 1"))
    eq(#commands, 1, "console commands")
    eq(commands[1], "r_3dsky 1", "the restored setting")
    stateIs("removed", nil)
    eq(#sent, 0, "Lua sent before the player is in")
    arrive()
    eq(#chat, 1, "chat lines")
    eq(chat[1], scenario == "french" and "FR retiré" or REMOVED, "the notice")
    -- ADR 0235: the short window, sent as Lua because this add-on's client files are gone.
    local texts, buttons = shortWindow()
    eq(texts[1], scenario == "french" and "FR titre" or "RTX Remix was removed from this game", "the window's title")
    eq(texts[2], "The native loader (winmm.dll and wsock32.dll in bin\\win64) is gone, so RTX Remix removed itself from this game. Restart Garry's Mod to finish.", "the window's text")
    eq(texts[3], "To use RTX Remix again, put both winmm.dll and wsock32.dll back into GarrysMod\\bin\\win64 and subscribe to RTX Remix on the Workshop.", "the way back")
    eq(#buttons, 1, "the window's buttons")
    eq(buttons[1].text, "OK", "the button")
elseif scenario == "partly" then
    initialize()
    assert(said_with("RTX Remix partly removed."))
    assert(said_with("  garrysmod/lua/bin/x.dll: could not be deleted yet"))
    stateIs("partly removed", nil)
    arrive()
    eq(chat[1], PARTLY, "the notice")
    local texts = shortWindow()
    eq(texts[2], "The native loader (winmm.dll and wsock32.dll in bin\\win64) is gone, so RTX Remix removed itself from this game, but some files stayed; the console lists them. Restart Garry's Mod.", "the window's text")
else
    error("unknown scenario " .. tostring(scenario))
end
print("PASS " .. scenario)
