-- The server view (ADR 0356, reworked by ADR 0364): the environment the server's own client Lua runs in on another
-- player's server, in RTX starts on the checked builds. It is a live window on GMod's real globals and libraries, not
-- a copy of them: what the server's Lua writes lands in the real tables, what it reads is current, its hook library
-- is the game's (a ULib, DLib or Srlion hook library takes over exactly as without RTX), its metatables and colours
-- are the game's. Only the package's own globals, hook entries, commands, convars, files, binary modules and
-- functions are left out of the answers the server's Lua gets, and the package's functions read like C functions.
-- Lua's own functions as locals, taken while the view is built, before any server script runs in it: a server that
-- puts its own rawget or pairs in place of GMod's cannot hand the view's machinery anything.
local type, rawget, rawset, rawequal, pairs, ipairs, next, select, unpack = type, rawget, rawset, rawequal, pairs,
    ipairs, next, select, unpack
local pcall, xpcall, error, tostring, assert = pcall, xpcall, error, tostring, assert
local setmetatable, getmetatable, setfenv, getfenv = setmetatable, getmetatable, setfenv, getfenv
local real = _G
local realCompile = CompileString
local realCompileFile = CompileFile
local getinfo, getupvalue, getlocal = debug.getinfo, debug.getupvalue, debug.getlocal
local setupvalue, upvalueid, upvaluejoin = debug.setupvalue, debug.upvalueid, debug.upvaluejoin
local setlocal, getregistry, traceback = debug.setlocal, debug.getregistry, debug.traceback
local concat = table.concat
local debugGetmetatable, debugSetmetatable = debug.getmetatable, debug.setmetatable
local lower, find, match, gsub, sub = string.lower, string.find, string.match, string.gsub, string.sub
local realStringDump = string.dump
local realFindMetaTable, realRegisterMetaTable = FindMetaTable, RegisterMetaTable
local realRequire = require
local realGetConVar, realGetConVarNumber, realGetConVarString = GetConVar, GetConVarNumber, GetConVarString
local realConVarExists, realGetConVarInternal = ConVarExists, GetConVar_Internal

local ownedPathNative = rawget(real, "__NATIVELOADER_VIEW_OWNED")
local ownedWorkshopNative = rawget(real, "__NATIVELOADER_VIEW_WORKSHOP")
local ownedConvarNative = rawget(real, "__NATIVELOADER_VIEW_CONVAR")
local serverLuaNative = rawget(real, "__NATIVELOADER_VIEW_SERVER_LUA")
local includeNative = rawget(real, "__NATIVELOADER_VIEW_INCLUDE")
local diagnostic = rawget(real, "__NATIVELOADER_VIEW_DIAGNOSTIC") == true
local noteKeysNative = rawget(real, "__NATIVELOADER_VIEW_NOTE_KEYS")
local keyNamedNative = rawget(real, "__NATIVELOADER_VIEW_KEY_NAMED")
for _, key in ipairs({"__NATIVELOADER_VIEW_FILTER", "__NATIVELOADER_VIEW_PRIVATE_HOOKS",
    "__NATIVELOADER_VIEW_STOCK_API", "__NATIVELOADER_VIEW_CARRIER", "__NATIVELOADER_VIEW_GLOBAL_SNAPSHOT",
    "__NATIVELOADER_VIEW_REVIEWED_HOOK", "__NATIVELOADER_VIEW_CLONE", "__NATIVELOADER_VIEW_OWNED",
    "__NATIVELOADER_VIEW_WORKSHOP", "__NATIVELOADER_VIEW_CONVAR", "__NATIVELOADER_VIEW_SERVER_LUA",
    "__NATIVELOADER_VIEW_INCLUDE", "__NATIVELOADER_VIEW_DIAGNOSTIC", "__NATIVELOADER_VIEW_NOTE_KEYS",
    "__NATIVELOADER_VIEW_KEY_NAMED"}) do
    rawset(real, key, nil)
end
local function note(message)
    if diagnostic then real.MsgN(message) end
end

local environment = {}

-- The package's names: its globals, convars, hook ids, registry keys. A server may use such words too; what it
-- defines under them itself stays readable to its own Lua (the view keeps it, see viewNewIndex).
local ownedWords = {"rtx", "remix", "nativeloader", "native-loader", "mmdhl", "advmat", "nlglass",
    "nlprivatecarrier_", "nlserverviewcarrier_", "nlserverviewsync"}
local ownedExact = {materialpipeline = true, shaderfixes = true, hashcollisionfixer = true,
    getforcestaticlighting = true, setforcestaticlighting = true, nlengineguard = true, nlfsaccel = true,
    nlaudio = true}
local ownedCache, ownedCount = {}, 0
local function ownedName(value)
    if type(value) ~= "string" then return false end
    local cached = ownedCache[value]
    if cached ~= nil then return cached end
    local text = lower(value)
    local result = ownedExact[text] == true
    if not result then
        for index = 1, #ownedWords do
            if find(text, ownedWords[index], 1, true) then result = true break end
        end
    end
    if ownedCount > 8192 then ownedCache, ownedCount = {}, 0 end
    ownedCache[value], ownedCount = result, ownedCount + 1
    return result
end
-- The package's functions: the view's and the bootstraps' own chunks ("@nativeloader/..."), the companion's prelude,
-- and everything the verified catalog compiled (its environments carry NATIVELOADER_VERIFIED_MULTIPLAYER). Not a
-- server add-on's, whatever its file is called.
local ownedFunctions = setmetatable({}, {__mode = "k"})
local function ownedFunction(fn)
    if type(fn) ~= "function" then return false end
    local cached = ownedFunctions[fn]
    if cached ~= nil then return cached end
    local result = false
    local info = getinfo(fn, "S")
    if info and info.what ~= "C" then
        result = type(info.source) == "string" and find(lower(info.source), "nativeloader", 1, true) ~= nil
        if not result then
            local env = getfenv(fn)
            result = type(env) == "table" and rawget(env, "NATIVELOADER_VERIFIED_MULTIPLAYER") == true
        end
    end
    ownedFunctions[fn] = result
    return result
end
-- What debug.getinfo answers for a C function, the fields `what` asks for only (all without it), as Lua does.
local function cInfo(fn, what)
    local all = type(what) ~= "string"
    local info = {}
    if all or find(what, "S", 1, true) then
        info.what, info.source, info.short_src, info.linedefined, info.lastlinedefined = "C", "=[C]", "[C]", -1, -1
    end
    if all or find(what, "l", 1, true) then info.currentline = -1 end
    if all or find(what, "u", 1, true) then info.nups = 0 end
    if all or find(what, "n", 1, true) then info.namewhat = "" end
    if all or find(what, "f", 1, true) then info.func = fn end
    return info
end
local function ownedPath(value, realm)
    if type(value) ~= "string" then return false end
    if type(ownedPathNative) == "function" then return ownedPathNative(value, realm) end
    value = lower(gsub(value, "\\", "/"))
    return ownedName(value)
end
local function realmOf(realm, default)
    if realm == true then return "GAME" end  -- file.Read's legacy boolean: the game's search path
    if type(realm) == "string" then return realm end
    return default
end
local function ownedWorkshop(item)
    return type(ownedWorkshopNative) == "function" and ownedWorkshopNative(tostring(item)) == true
end
local function isOwnedConvar(name)
    return type(ownedConvarNative) == "function" and ownedConvarNative(name) == true
end
local function luaRealm(realm)
    return type(realm) == "string" and realm:upper() == "LUA"
end
-- An owned path under lua/ that the server itself sent (it runs the same add-on): its Lua may see that file.
local function serverVisibleLua(path)
    if type(path) ~= "string" or type(serverLuaNative) ~= "function" or type(realCompileFile) ~= "function" then
        return false, nil
    end
    local before = serverLuaNative(path)
    local chunk = realCompileFile(path, false)
    local after, serverBytes = serverLuaNative(path)
    return type(chunk) == "function" and type(after) == "number" and after > before and serverBytes == true, chunk
end
-- A copy of a table with the package's entries left out (string keys of the package's names, its functions, and
-- records whose `fn` is one, as ULib keeps them), to the given depth. Values are shared, never copied.
-- Every table to that depth is a copy, also one that holds nothing of the package's (ADR 0370): the server's files
-- run before the package's late start, so an event's own table handed over then would show the package's hook to a
-- script that kept it. The price is known: an edit of what hook.GetTable() answers does not reach the game.
local function withoutOwned(source, depth)
    if type(source) ~= "table" then return source end
    local result = {}
    for key, value in pairs(source) do
        local owned = ownedName(key) or ownedFunction(value)
            or (type(value) == "table" and ownedFunction(rawget(value, "fn")))
        if not owned then
            if depth > 1 and type(value) == "table" then value = withoutOwned(value, depth - 1) end
            result[key] = value
        end
    end
    return result
end

-- Facades: the server's Lua gets these in place of a few real libraries. Each reads the real library live (a server
-- that replaces the library is followed), writes into it, and answers a handful of calls without the package.
local special = {}  -- global name -> what the view answers for it
local facadeSource, facadeOverrides = setmetatable({}, {__mode = "k"}), setmetatable({}, {__mode = "k"})
local function facade(name, overrides)
    local view = {}
    facadeSource[view] = name
    facadeOverrides[view] = overrides
    setmetatable(view, {
        __index = function(_, key)
            local source = rawget(real, name)
            if type(source) ~= "table" or ownedName(key) then return nil end
            local value = source[key]
            -- The view's answer only where the library has the function: hook.GetULibTable is there with ULib only.
            if value == nil then return nil end
            local override = overrides[key]
            if override ~= nil then return override end
            return value
        end,
        __newindex = function(_, key, value)
            local source = rawget(real, name)
            if type(source) == "table" then source[key] = value end
        end,
        __metatable = false,
    })
    special[name] = view
    return view
end
local function library(name)
    local source = rawget(real, name)
    return type(source) == "table" and source or nil
end

-- Hooks. One hook library, the game's own table, whoever installed it: the engine dispatches it, the server's Lua adds
-- to, removes from and runs it, and a ULib, DLib or Srlion library replaces or redefines it as it would without RTX,
-- keeping its identity (DLib's ghook is the game's table, where the render guard finds it). Only the functions that
-- answer with the hook tables are wrapped where they are held: when the server's Lua asks, the package's entries are
-- left out. A library that takes over imports what GetTable answered, so after the server file that installed it the
-- package's entries are put into the new library and its answering functions are wrapped again (keepOwnedHooks).
local hookWrappers = setmetatable({}, {__mode = "k"})
-- Whether the Lua function that called a wrapper (directly, or through pcall or xpcall) runs in the view.
local function calledFromView()
    for level = 3, 6 do
        local info = getinfo(level, "f")
        if not info then return false end
        local fn = info.func
        local source = fn and getinfo(fn, "S")
        if source and source.what ~= "C" then return getfenv(fn) == environment end
    end
    return false
end
-- The table that holds library[key]: the library itself, or the table its __index leads to (DLib's).
local function holderOf(library, key)
    local current = library
    for _ = 1, 4 do
        if type(current) ~= "table" then return nil end
        if rawget(current, key) ~= nil then return current end
        local meta = debugGetmetatable(current)
        local index = meta and rawget(meta, "__index")
        if type(index) ~= "table" then return nil end
        current = index
    end
end
local hookAnswers = {GetTable = 2, GetULibTable = 3}
local function wrapHookAnswers()
    local hook = rawget(real, "hook")
    if type(hook) ~= "table" then return end
    for key, depth in pairs(hookAnswers) do
        local holder = holderOf(hook, key)
        local original = holder and rawget(holder, key)
        if type(original) == "function" and not hookWrappers[original] then
            local wrapper = function(...)
                if calledFromView() then return withoutOwned(original(...), depth) end
                return original(...)
            end
            hookWrappers[wrapper], ownedFunctions[wrapper] = true, true
            rawset(holder, key, wrapper)
        end
    end
    local holder = holderOf(hook, "GetPriority")
    local original = holder and rawget(holder, "GetPriority")
    if type(original) == "function" and not hookWrappers[original] then
        local wrapper = function(event, id, ...)
            if calledFromView() then
                local getTable = hook.GetTable
                local entries = type(getTable) == "function" and getTable() or nil
                local entry = type(entries) == "table" and type(entries[event]) == "table" and entries[event][id]
                if ownedFunction(entry) or (type(entry) == "table" and ownedFunction(rawget(entry, "fn"))) then
                    return nil
                end
            end
            return original(event, id, ...)
        end
        hookWrappers[wrapper], ownedFunctions[wrapper] = true, true
        rawset(holder, "GetPriority", wrapper)
    end
end
wrapHookAnswers()
local function hookState()
    local hook = rawget(real, "hook")
    if type(hook) ~= "table" then return nil end
    local ok, entries = pcall(function() return hook.GetTable() end)
    return {library = hook, call = hook.Call, add = hook.Add, entries = ok and entries or nil}
end
local function keepOwnedHooks(before)
    local hook = rawget(real, "hook")
    if not before or type(hook) ~= "table" or type(before.entries) ~= "table" then return end
    if hook == before.library and hook.Call == before.call and hook.Add == before.add then return end
    wrapHookAnswers()
    if type(hook.Add) ~= "function" then return end
    local current = type(hook.GetTable) == "function" and hook.GetTable() or {}
    local kept = 0
    for event, entries in pairs(before.entries) do
        if type(entries) == "table" then
            for id, callback in pairs(entries) do
                local present = type(current[event]) == "table" and current[event][id] ~= nil
                if ownedFunction(callback) and not present then
                    hook.Add(event, id, callback)
                    kept = kept + 1
                end
            end
        end
    end
    note("NL_HOOK_TAKEOVER kept=" .. kept)
end

-- Files, add-ons, binary modules, convars and commands: the package's are not there for the server's Lua.
local function fileLibrary() return library("file") or {} end
local fileOverrides = {}
fileOverrides.Exists = function(path, realm)
    if ownedPath(path, realmOf(realm, "GAME")) and not (luaRealm(realm) and serverVisibleLua(path)) then return false end
    return fileLibrary().Exists(path, realm)
end
fileOverrides.Read = function(path, realm)
    if ownedPath(path, realmOf(realm, "DATA")) then return nil end
    return fileLibrary().Read(path, realm)
end
fileOverrides.Open = function(path, mode, realm)
    if ownedPath(path, realmOf(realm, "GAME")) then return nil end
    return fileLibrary().Open(path, mode, realm)
end
fileOverrides.Size = function(path, realm)
    if ownedPath(path, realmOf(realm, "GAME")) then return -1 end
    return fileLibrary().Size(path, realm)
end
fileOverrides.Time = function(path, realm)
    if ownedPath(path, realmOf(realm, "GAME")) then return 0 end
    return fileLibrary().Time(path, realm)
end
fileOverrides.IsDir = function(path, realm)
    if ownedPath(path, realmOf(realm, "GAME")) then return false end
    return fileLibrary().IsDir(path, realm)
end
for _, name in ipairs({"Append", "CreateDir", "Delete", "Write"}) do
    local method = name
    fileOverrides[method] = function(path, ...)
        if ownedPath(path, "DATA") then return false end
        return fileLibrary()[method](path, ...)
    end
end
fileOverrides.Rename = function(first, second)
    if ownedPath(first, "DATA") or ownedPath(second, "DATA") then return false end
    return fileLibrary().Rename(first, second)
end
fileOverrides.Find = function(pattern, realm, sorting)
    local files, folders = fileLibrary().Find(pattern, realm, sorting)
    if type(pattern) ~= "string" then return files, folders end
    local where = realmOf(realm, "GAME")
    if ownedPath(pattern, where) and not luaRealm(realm) then return {}, {} end
    local folder = gsub(pattern, "[^/]*$", "")
    local function keep(source)
        if type(source) ~= "table" then return source end
        local result = {}
        for _, name in ipairs(source) do
            local candidate = folder .. tostring(name)
            local hidden = ownedPath(candidate, where)
            if not hidden or (luaRealm(realm) and serverVisibleLua(candidate)) then result[#result + 1] = name end
        end
        return result
    end
    return keep(files), keep(folders)
end
facade("file", fileOverrides)

local utilOverrides = {}
utilOverrides.IsBinaryModuleInstalled = function(name)
    if type(name) == "string" and match(name, "^[%w_]+$") then
        for _, prefix in ipairs({"gmcl_", "gmsv_"}) do
            if ownedPath("lua/bin/" .. prefix .. name .. "_win64.dll", "GAME") then return false end
        end
    end
    return (library("util") or {}).IsBinaryModuleInstalled(name)
end
facade("util", utilOverrides)

local engineOverrides = {}
engineOverrides.GetAddons = function(...)
    local addons = (library("engine") or {}).GetAddons(...)
    if type(addons) ~= "table" then return addons end
    local visible = {}
    for _, addon in ipairs(addons) do
        if type(addon) ~= "table" or not ownedWorkshop(addon.wsid or "") then visible[#visible + 1] = addon end
    end
    return visible
end
facade("engine", engineOverrides)

if library("steamworks") then
    local steamworksOverrides = {}
    steamworksOverrides.IsSubscribed = function(item)
        if ownedWorkshop(item) then return false end
        return library("steamworks").IsSubscribed(item)
    end
    steamworksOverrides.ShouldMountAddon = function(item)
        if ownedWorkshop(item) then return library("steamworks").ShouldMountAddon("999999999999999") end
        return library("steamworks").ShouldMountAddon(item)
    end
    steamworksOverrides.FileInfo = function(item, callback, extraInfo)
        if not ownedWorkshop(item) or type(callback) ~= "function" then
            return library("steamworks").FileInfo(item, callback, extraInfo)
        end
        return library("steamworks").FileInfo(item, function(data, ...)
            if type(data) ~= "table" then return callback(data, ...) end
            local visible = {}
            for key, value in pairs(data) do visible[key] = value end
            visible.installed, visible.disabled = false, false
            return callback(visible, ...)
        end, extraInfo)
    end
    facade("steamworks", steamworksOverrides)
end

local concommandOverrides = {}
concommandOverrides.GetTable = function(...)
    local commands, completes = (library("concommand") or {}).GetTable(...)
    return withoutOwned(commands, 1), withoutOwned(completes, 1)
end
facade("concommand", concommandOverrides)

local cvarsOverrides = {}
cvarsOverrides.GetConVarCallbacks = function(name, ...)
    if isOwnedConvar(name) then return nil end
    return (library("cvars") or {}).GetConVarCallbacks(name, ...)
end
cvarsOverrides.AddChangeCallback = function(name, ...)
    if isOwnedConvar(name) then return end
    return (library("cvars") or {}).AddChangeCallback(name, ...)
end
cvarsOverrides.RemoveChangeCallback = function(name, ...)
    if isOwnedConvar(name) then return end
    return (library("cvars") or {}).RemoveChangeCallback(name, ...)
end
if library("cvars") then facade("cvars", cvarsOverrides) end

special.GetConVar = function(name)
    if isOwnedConvar(name) then return nil end
    return realGetConVar(name)
end
special.GetConVarNumber = function(name, ...)
    if isOwnedConvar(name) then return 0 end
    return realGetConVarNumber(name, ...)
end
special.GetConVarString = function(name, ...)
    if isOwnedConvar(name) then return "" end
    return realGetConVarString(name, ...)
end
special.ConVarExists = function(name)
    if isOwnedConvar(name) then return false end
    return realConVarExists(name)
end
if type(realGetConVarInternal) == "function" then
    special.GetConVar_Internal = function(name)
        if isOwnedConvar(name) then return nil end
        return realGetConVarInternal(name)
    end
end

-- `render` is the game's own table, the render guard's functions included, so server add-ons draw through the guard as
-- they would without the view. Its shader checks answer what RTX can draw (ADR 0246, ADR 0367): answered true, a
-- server's menus chose shader effects the renderer cannot run, and their panels, icons and text came out white or as
-- blocks (the user's server, 2026-12-06).

-- Introspection: the package's functions read like C functions, its upvalues, locals and environments are not there.
-- Every other function's upvalues are the live values, as without the view: a library may keep a table it finds there
-- and use it from then on (DLib keeps vgui's panel table and creates every panel from it), so a copy would leave it
-- with a table nothing else writes to.
local debugOverrides = {}
debugOverrides.getinfo = function(target, what, ...)
    if type(target) == "number" then
        local asked = type(what) == "string" and what or nil
        local info = getinfo(target + 1, asked and asked .. "f" or "flnSu")
        if info and ownedFunction(info.func) then return cInfo(info.func, asked) end
        if info and asked and not find(asked, "f", 1, true) then info.func = nil end
        return info
    end
    if ownedFunction(target) then return cInfo(target, what) end
    return getinfo(target, what, ...)
end
debugOverrides.getupvalue = function(fn, index)
    if ownedFunction(fn) then return nil end
    return getupvalue(fn, index)
end
debugOverrides.setupvalue = function(fn, index, value)
    if ownedFunction(fn) then return nil end
    return setupvalue(fn, index, value)
end
debugOverrides.upvalueid = function(fn, index)
    if ownedFunction(fn) then error("bad argument #1 to 'upvalueid' (Lua function expected)", 2) end
    return upvalueid(fn, index)
end
debugOverrides.upvaluejoin = function(first, firstIndex, second, secondIndex)
    if ownedFunction(first) then error("bad argument #1 to 'upvaluejoin' (Lua function expected)", 2) end
    if ownedFunction(second) then error("bad argument #3 to 'upvaluejoin' (Lua function expected)", 2) end
    return upvaluejoin(first, firstIndex, second, secondIndex)
end
-- The coroutine forms (getlocal(thread, level, n), setlocal(thread, level, n, value)) keep all their arguments.
debugOverrides.getlocal = function(...)
    local target, index = ...
    if type(target) == "number" then
        local info = getinfo(target + 1, "f")
        if info and ownedFunction(info.func) then return nil end
        return getlocal(target + 1, index)
    end
    if ownedFunction(target) then return nil end
    return getlocal(...)
end
debugOverrides.setlocal = function(...)
    local level, index, value = ...
    if type(level) == "number" then
        local info = getinfo(level + 1, "f")
        if info and ownedFunction(info.func) then return nil end
        return setlocal(level + 1, index, value)
    end
    return setlocal(...)
end
local visibleGlobalMeta  -- the server's own metatable on its _G (see special.setmetatable)
debugOverrides.getmetatable = function(value)
    if value == environment then return visibleGlobalMeta end
    local name = facadeSource[value]
    if name then
        local source = rawget(real, name)
        if source == nil then return nil end
        return debugGetmetatable(source)
    end
    return debugGetmetatable(value)
end
debugOverrides.setmetatable = function(value, meta)
    if value == environment then return special.setmetatable(value, meta) end
    local name = facadeSource[value]
    if name then
        local source = rawget(real, name)
        if source ~= nil then debugSetmetatable(source, meta) end
        return value
    end
    return debugSetmetatable(value, meta)
end
-- package.loaded without the package's modules. A module's entry is what the view answers for that module (ADR
-- 0370): `_G` is the view, not the game's global table, and a library the view answers through a facade is that
-- facade, so package.loaded.debug is the debug the server's Lua has.
local function loadedView()
    local package = library("package")
    if not package then return nil end
    local result = withoutOwned(package.loaded, 1)
    for key, value in pairs(result) do
        if value == real then
            result[key] = environment
        elseif type(key) == "string" and facadeSource[special[key]] == key and value == rawget(real, key) then
            result[key] = special[key]
        end
    end
    return result
end
-- GMod's own debug.getregistry (includes/util.lua) is not Lua's registry: it returns one table that finds a
-- metatable by name through FindMetaTable and registers a table written into it. The view's answers the same way
-- through the view's FindMetaTable and RegisterMetaTable, so old code's `local reg = debug.getregistry()` and
-- `reg.Player.X` work (CW 2.0 and its KK INS2 bases on the user's server, 2026-12-06: a copy of GMod's table, which is
-- empty, had no Player, and every weapon built on them failed), and a metatable the package registered under its own
-- name is not found.
local registryView = setmetatable({}, {
    __index = function(_, key) return special.FindMetaTable(key) end,
    __newindex = function(self, key, value)
        rawset(self, key, value)
        if type(key) == "string" and type(value) == "table" then special.RegisterMetaTable(key, value) end
    end,
})
debugOverrides.getregistry = function() return registryView end
-- A traceback leaves out the package's frames (the view's runner is under every server file it runs, the render
-- guard under hook calls), as its other introspection does. Lua tells debug.traceback() from debug.traceback(nil):
-- the first is the traceback, the second returns its nil message, so the call keeps its argument count (live check
-- of 2026-12-06: a server's hook.Add that reads debug.traceback() failed on every call, and the client was kicked for
-- too many Lua errors).
debugOverrides.traceback = function(...)
    local count, first, second = select("#", ...), ...
    local text
    if type(first) == "thread" then
        text = traceback(...)
    elseif count == 0 then
        text = traceback("", 2)
        if type(text) == "string" and sub(text, 1, 1) == "\n" then text = sub(text, 2) end
    else
        text = traceback(first, (type(second) == "number" and second or 1) + 1)
    end
    if type(text) ~= "string" then return text end
    local lines = {}
    for line in (text .. "\n"):gmatch("(.-)\n") do
        if not find(lower(line), "nativeloader", 1, true) then lines[#lines + 1] = line end
    end
    return concat(lines, "\n")
end
facade("debug", debugOverrides)

local stringOverrides = {}
stringOverrides.dump = function(fn, ...)
    if ownedFunction(fn) then error("unable to dump given function", 2) end
    return realStringDump(fn, ...)
end
facade("string", stringOverrides)

if library("jit") and type(rawget(library("jit"), "util")) == "table" then
    local jitUtilView = {}
    local jitUtilOverrides = {}
    jitUtilOverrides.funcinfo = function(fn, ...)
        if ownedFunction(fn) then return {source = "=[C]", loc = "[C]", upvalues = 0} end
        return real.jit.util.funcinfo(fn, ...)
    end
    jitUtilOverrides.funcbc = function(fn, ...)
        if ownedFunction(fn) then return nil end
        return real.jit.util.funcbc(fn, ...)
    end
    jitUtilOverrides.funck = function(fn, ...)
        if ownedFunction(fn) then return nil end
        return real.jit.util.funck(fn, ...)
    end
    jitUtilOverrides.funcuvname = function(fn, ...)
        if ownedFunction(fn) then return nil end
        return real.jit.util.funcuvname(fn, ...)
    end
    setmetatable(jitUtilView, {__index = function(_, key)
        local override = jitUtilOverrides[key]
        if override ~= nil then return override end
        return real.jit.util[key]
    end, __newindex = function(_, key, value) real.jit.util[key] = value end, __metatable = false})
    facade("jit", {util = jitUtilView})
end

local packageOverrides = {}
facade("package", packageOverrides)
setmetatable(packageOverrides, {__index = function(_, key)
    if key == "loaded" then return loadedView() end
    return nil
end})
packageOverrides.seeall = function(moduleTable)
    local meta = getmetatable(moduleTable)
    if meta == nil then meta = {} setmetatable(moduleTable, meta) end
    meta.__index = environment
end

-- Metatables are the game's: a server's methods (ULib's Player:IsAdmin, DarkRP's Player:Nick) are everyone's, as
-- without the view. Only a metatable the package registered under its own name is not found.
local serverMetas = {}
special.FindMetaTable = function(name)
    if ownedName(name) and serverMetas[name] == nil then return nil end
    -- GMod's FindMetaTable reads the registry by name, so "_LOADED" is package.loaded: the view's, without the package.
    if name == "_LOADED" then return loadedView() end
    return realFindMetaTable(name)
end
special.RegisterMetaTable = function(name, value)
    if type(name) == "string" then serverMetas[name] = value end
    return realRegisterMetaTable(name, value)
end

special.require = function(name)
    if type(name) == "string" and match(name, "^[%w_]+$") then
        for _, prefix in ipairs({"gmcl_", "gmsv_"}) do
            if ownedPath("lua/bin/" .. prefix .. name .. "_win64.dll", "GAME") then error("Module not found!", 2) end
        end
    end
    return realRequire(name)
end

-- Compiling: the chunk runs in the view. An error is raised by GMod's own CompileString in a tail call, so no frame
-- of the view's is in its traceback.
local function compileIn(source, identifier, handleError)
    if type(source) ~= "string" or type(identifier) ~= "string" then
        return realCompile(source, identifier, handleError)
    end
    if type(noteKeysNative) == "function" then pcall(noteKeysNative, source) end  -- ADR 0368
    local chunk = realCompile(source, identifier, false)
    if type(chunk) == "function" then
        setfenv(chunk, environment)
        return chunk
    end
    if handleError == false then return chunk end
    return realCompile(source, identifier, handleError)
end
special.CompileString = compileIn
-- GMod's RunString with error handling on (the default) reports a chunk's error and returns: the calling function
-- goes on (ADR 0370). The view's raised it into the caller, so a server's receiver that runs sent code stopped at
-- the first chunk that failed. The report is GMod's own ErrorNoHalt, with the chunk's stack and none of the view's.
local function reportError(reason)
    local lines = {}
    for line in (tostring(reason) .. "\n"):gmatch("(.-)\n") do
        if not find(lower(line), "nativeloader", 1, true) then lines[#lines + 1] = line end
    end
    local text = concat(lines, "\n") .. "\n"
    local report = rawget(real, "ErrorNoHalt")
    if type(report) ~= "function" then report = rawget(real, "MsgN") end
    if type(report) == "function" then pcall(report, text) end
end
local function withStack(message) return traceback(tostring(message), 2) end
local function runString(code, identifier, handleError)
    if type(identifier) ~= "string" then identifier = "RunString" end
    if type(code) ~= "string" then return realCompile(code, identifier, handleError) end
    local chunk = compileIn(code, identifier, false)
    if type(chunk) ~= "function" then
        if handleError == false then return chunk end
        reportError(chunk)
        return
    end
    if handleError == false then
        local ok, reason = pcall(chunk)
        if not ok then return tostring(reason) end
        return nil
    end
    local ok, reason = xpcall(chunk, withStack)
    if not ok then reportError(reason) end
end
special.RunString = runString
special.RunStringEx = runString
special.CompileFile = function(path, showError)
    if type(path) ~= "string" or type(realCompileFile) ~= "function" then return realCompileFile(path, showError) end
    if ownedPath(path, "LUA") then
        local allowed, chunk = serverVisibleLua(path)
        if not allowed then return nil end
        if type(chunk) == "function" then setfenv(chunk, environment) end
        return chunk
    end
    local chunk = realCompileFile(path, false)
    if type(chunk) == "function" then
        setfenv(chunk, environment)
        return chunk
    end
    if showError == false then return chunk end
    return realCompileFile(path, showError)
end
special.include = assert(includeNative, "native server include is unavailable")

-- Lua 5.1's module(), on the real tables: a module that already exists (GMod's hook library for ULib's
-- module("hook")) is that module, a new one is a real global.
special.module = function(name, ...)
    if type(name) ~= "string" then
        error("bad argument #1 to 'module' (string expected, got " .. type(name) .. ")", 2)
    end
    local package = library("package")
    local loaded = package and package.loaded
    local current = type(loaded) == "table" and loaded[name] or nil
    if type(current) ~= "table" then
        current = environment
        for part in name:gmatch("[^%.]+") do
            local child = current[part]
            if child == nil then
                child = {}
                current[part] = child
            elseif type(child) ~= "table" then
                error("name conflict for module '" .. name .. "'", 2)
            end
            current = child
        end
        if type(loaded) == "table" then loaded[name] = current end
    end
    if current._NAME == nil then
        current._M, current._NAME = current, name
        current._PACKAGE = match(name, "^(.*%.)") or ""
    end
    setfenv(2, current)
    for index = 1, select("#", ...) do
        local option = select(index, ...)
        option(current)
    end
end

-- Environments: a server's function has the view; the package's read as a C function's would.
special.getfenv = function(target)
    if target == nil then target = 1 end
    if type(target) == "number" then
        if target == 0 then return environment end
        local info = getinfo(target + 1, "f")
        if not info then error("bad argument #1 to 'getfenv' (invalid level)", 2) end
        target = info.func
    end
    if ownedFunction(target) then return environment end
    local value = getfenv(target)
    if value == real then return environment end
    return value
end
special.setfenv = function(target, env)
    if type(target) == "number" then
        if target == 0 then return end
        local info = getinfo(target + 1, "f")
        if not info then error("bad argument #1 to 'setfenv' (invalid level)", 2) end
        target = info.func
    end
    if ownedFunction(target) then error("'setfenv' cannot change environment of given object", 2) end
    return setfenv(target, env)
end
debugOverrides.getfenv = special.getfenv
debugOverrides.setfenv = special.setfenv

-- The server's own metatable on its _G (strict-mode add-ons set one): it sees its undefined globals and new ones,
-- as on the real table, and stays in the view.
special.getmetatable = function(value)
    if value == environment then return visibleGlobalMeta end
    local name = facadeSource[value]
    if name then
        local source = rawget(real, name)
        if source == nil then return nil end
        return getmetatable(source)
    end
    return getmetatable(value)
end
special.setmetatable = function(value, meta)
    if value == environment then
        if meta ~= nil and type(meta) ~= "table" then error("bad argument #2 to 'setmetatable' (nil or table expected)", 2) end
        visibleGlobalMeta = meta
        return value
    end
    local name = facadeSource[value]
    if name then
        local source = rawget(real, name)
        if source ~= nil then setmetatable(source, meta) end
        return value
    end
    return setmetatable(value, meta)
end

-- The global environment itself: a live proxy on the real _G. Reads see the current real value (the package's names
-- left out, a facade or view function where the view has one); writes go into the real table, except a name of the
-- package's words or a view function the server replaces, which stay in the view for the server's own Lua.
local function viewIndex(_, key)
    local value = rawget(real, key)
    local view = special[key]
    if view ~= nil then return view end
    if value ~= nil then
        if ownedName(key) then return nil end
        if value == real then return environment end
        if key == "_MODULES" and type(value) == "table" then return withoutOwned(value, 1) end
        return value
    end
    local meta = visibleGlobalMeta
    local index = meta and rawget(meta, "__index")
    if type(index) == "function" then return index(environment, key) end
    if type(index) == "table" then return index[key] end
    return nil
end
local function store(key, value, raw)
    if type(special[key]) == "function" or ownedName(key) then
        rawset(environment, key, value)
        return
    end
    if not raw and rawget(real, key) == nil then
        local meta = visibleGlobalMeta
        local newindex = meta and rawget(meta, "__newindex")
        if type(newindex) == "function" then return newindex(environment, key, value) end
        if type(newindex) == "table" then newindex[key] = value return end
    end
    rawset(real, key, value)
end
special._G = environment
setmetatable(environment, {__index = viewIndex, __newindex = function(_, key, value) store(key, value, false) end,
    __metatable = false})

-- pairs, next, rawget and rawset on the view and its facades see the real table behind them, without the package.
local function realNext(source, key, skipShadowed)
    local value
    repeat
        key, value = next(source, key)
    until key == nil or (not ownedName(key) and not (skipShadowed and rawget(environment, key) ~= nil))
    return key, value
end
local function viewNext(view, key)
    if view == environment then
        if key == nil or rawget(environment, key) == nil then
            local found, value = realNext(real, key, true)
            if found ~= nil then
                local alternative = special[found]
                if alternative ~= nil then value = alternative elseif value == real then value = environment end
                return found, value
            end
            key = nil
        end
        return next(environment, key)
    end
    local source = rawget(real, facadeSource[view])
    if type(source) ~= "table" then return nil end
    local found, value = realNext(source, key, false)
    if found ~= nil then
        local override = facadeOverrides[view][found]
        if override ~= nil then value = override end
    end
    return found, value
end
special.next = function(value, key)
    if value == environment or facadeSource[value] then return viewNext(value, key) end
    return next(value, key)
end
special.pairs = function(value)
    if value == environment or facadeSource[value] then return viewNext, value, nil end
    return pairs(value)
end
special.rawget = function(value, key)
    if value == environment then
        local own = rawget(environment, key)
        if own ~= nil then return own end
        return viewIndex(environment, key)
    end
    local name = facadeSource[value]
    if name then
        local source = rawget(real, name)
        if type(source) ~= "table" or ownedName(key) then return nil end
        local item = rawget(source, key)
        if item == nil then return nil end
        local override = facadeOverrides[value][key]
        if override ~= nil then return override end
        return item
    end
    return rawget(value, key)
end
special.rawset = function(value, key, item)
    if value == environment then
        store(key, item, true)
        return value
    end
    local name = facadeSource[value]
    if name then
        local source = rawget(real, name)
        if type(source) == "table" then rawset(source, key, item) end
        return value
    end
    return rawset(value, key, item)
end

-- The RTX Remix tab the package adds after a late start: the server's Sandbox built its tool menu before it, so the
-- menu is rebuilt once the tab is there (ADR 0357).
local function syncOwnedToolMenu(source)
    local spawnmenu = library("spawnmenu")
    if type(source) ~= "table" or not spawnmenu or type(spawnmenu.GetTools) ~= "function"
        or type(spawnmenu.AddToolTab) ~= "function" or type(spawnmenu.GetToolMenu) ~= "function" then return end
    local target = spawnmenu.GetTools()
    if type(target) ~= "table" then return end
    local changed = 0
    for _, tab in ipairs(source) do
        if type(tab) == "table" and type(tab.Name) == "string" then
            local found = false
            for _, current in ipairs(target) do
                if type(current) == "table" and current.Name == tab.Name then found = true break end
            end
            if not found then
                spawnmenu.AddToolTab(tab.Name, tab.Label, tab.Icon)
                changed = changed + 1
            end
            local items = spawnmenu.GetToolMenu(tab.Name)
            if type(items) == "table" and type(tab.Items) == "table" and items ~= tab.Items then
                for category, entries in pairs(tab.Items) do
                    if items[category] == nil then
                        items[category] = entries
                        changed = changed + 1
                    elseif type(items[category]) == "table" and type(entries) == "table" then
                        for name, entry in pairs(entries) do
                            if items[category][name] == nil then
                                items[category][name] = entry
                                changed = changed + 1
                            end
                        end
                    end
                end
            end
        end
    end
    local spawn = rawget(real, "g_SpawnMenu")
    local isValid = real.IsValid
    local menu = isValid(spawn) and spawn:GetToolMenu()
    local divider = isValid(spawn) and spawn.HorizontalDivider
    if not isValid(menu) or not isValid(divider) then return end
    local panelCount = 0
    for _ in pairs(type(menu.ToolPanels) == "table" and menu.ToolPanels or {}) do panelCount = panelCount + 1 end
    if changed == 0 and panelCount == #target then return end
    local replacement = real.vgui.Create("ToolMenu", divider)
    if not isValid(replacement) then return end
    spawn.ToolMenu = replacement
    divider:SetRight(replacement)
    menu:Remove()
    spawn:InvalidateLayout()
    note("NL_MENU_SYNC changed=" .. changed .. " tabs=" .. #target .. " panels=" .. panelCount)
end

local function refresh(privateTools)
    pcall(wrapHookAnswers)
    local ok, reason = pcall(syncOwnedToolMenu, privateTools)
    if not ok then note("NL_MENU_SYNC failed=" .. tostring(reason)) end
end

-- Keys the server's own Lua uses (ADR 0368). A server's mode or interface may take keys of its own: P for voice, F3
-- for a menu. On a key whose enum the server's client Lua names (KEY_P, MOUSE_4; the module notes each name in what
-- the view compiles and in packed code), the player's own bind runs only where it is one of GMod's controls, a
-- setting, a command of the server's own Lua or of the game's, or an alias of those. Another add-on's command, the
-- package's own, or one this game does not have gives way there, so the key does what the server's mode does with it
-- and nothing else. Binds on every other key run as always. Single-player and a server the player hosts have no view.
local keyEnumNames = {}
for name, value in pairs(real) do
    if type(name) == "string" and type(value) == "number"
        and (sub(name, 1, 4) == "KEY_" or sub(name, 1, 6) == "MOUSE_") then
        local names = keyEnumNames[value]
        if not names then
            names = {}
            keyEnumNames[value] = names
        end
        names[#names + 1] = name
    end
end
local function serverUsesKey(code)
    local names = type(code) == "number" and keyEnumNames[code]
    if not names or type(keyNamedNative) ~= "function" then return false end
    for index = 1, #names do
        if keyNamedNative(names[index]) == true then return true end
    end
    return false
end
-- GMod's own controls: what its keyboard options and default binds run (cfg/config_default.cfg, kb_act.lst), chat,
-- the Sandbox spawn and tool commands.
local gameControls = {}
for _, name in ipairs({"+forward", "+back", "+moveleft", "+moveright", "+moveup", "+movedown", "+left", "+right",
    "+lookup", "+lookdown", "+strafe", "+klook", "+mlook", "+jlook", "+jump", "+duck", "+speed", "+walk", "+attack",
    "+attack2", "+attack3", "+reload", "+use", "+zoom", "+showscores", "+score", "+voicerecord", "+menu",
    "+menu_context", "+graph", "impulse", "lastinv", "invnext", "invprev", "phys_swap", "use", "cancelselect",
    "toggleconsole", "showconsole", "hideconsole", "pause", "jpeg", "screenshot", "save", "load", "quit", "exit",
    "disconnect", "retry", "kill", "explode", "say", "say_team", "messagemode", "messagemode2", "gm_showhelp",
    "gm_showteam", "gm_showspare1", "gm_showspare2", "gmod_undo", "undo", "gmod_cleanup", "noclip", "incrementvar",
    "toggle", "gm_spawn", "gm_spawnsent", "gm_spawnswep", "gm_spawnvehicle", "gm_spawnnpc", "gm_giveswep",
    "gmod_tool", "gmod_camera"}) do
    gameControls[name] = true
end
-- The commands of a bind: split at semicolons outside quotes.
local function bindCommands(bind)
    local commands, start, quoted = {}, 1, false
    for index = 1, #bind do
        local ch = sub(bind, index, index)
        if ch == "\"" then
            quoted = not quoted
        elseif ch == ";" and not quoted then
            commands[#commands + 1] = sub(bind, start, index - 1)
            start = index + 1
        end
    end
    commands[#commands + 1] = sub(bind, start)
    return commands
end
local bindAllowed
local function commandAllowed(command, depth)
    local name = match(command, "^%s*([^%s\"]+)")
    if not name then return true end
    name = lower(name)
    if sub(name, 1, 1) == "-" then name = "+" .. sub(name, 2) end
    if gameControls[name] or match(name, "^slot%d+$") then return true end
    -- A command of Lua: the server's own, or GMod's, may run; the package's gives way.
    local commands = library("concommand")
    local list = commands and type(commands.GetTable) == "function" and commands.GetTable()
    local callback = type(list) == "table" and list[name]
    if callback ~= nil then return not ownedFunction(callback) end
    if realConVarExists(name) == true then return true end
    local input = library("input")
    local alias = input and type(input.TranslateAlias) == "function" and input.TranslateAlias(name)
    if type(alias) == "string" and depth < 4 then return bindAllowed(alias, depth + 1) end
    return false
end
bindAllowed = function(bind, depth)
    local commands = bindCommands(bind)
    for index = 1, #commands do
        if not commandAllowed(commands[index], depth) then return false end
    end
    return true
end
local function serverKeys(_, bind, _, code)
    if type(bind) ~= "string" or not serverUsesKey(code) then return end
    local ok, allowed = pcall(bindAllowed, bind, 0)
    if ok and allowed == false then return true end
end
do
    local hook = library("hook")
    if hook and type(hook.Add) == "function" then
        pcall(hook.Add, "PlayerBindPress", "NativeLoaderServerKeys", serverKeys)
    end
end

-- One server file or LuaCmd. prepare compiles it into the view; the module runs it through GMod's own protected call,
-- so its error is printed, counted and sent to the server as a vanilla client does (ADR 0366), then calls finish,
-- which gives a hook library the file installed the package's hooks. A syntax error returns nothing: the module
-- leaves it to GMod's own RunStringEx, which finds and reports it the same way and runs nothing.
local runningDepth = 0
local function prepare(source, identifier)
    local chunk = compileIn(source, identifier, false)
    if type(chunk) ~= "function" then return nil end
    local before = runningDepth == 0 and hookState() or false
    runningDepth = runningDepth + 1
    return chunk, before
end
local function finish(before)
    if runningDepth > 0 then runningDepth = runningDepth - 1 end
    if before then
        local ok, reason = pcall(keepOwnedHooks, before)
        if not ok then note("NL_HOOK_TAKEOVER failed=" .. tostring(reason)) end
    end
end

note("NL_SERVER_VIEW live")
return prepare, finish, refresh, environment
