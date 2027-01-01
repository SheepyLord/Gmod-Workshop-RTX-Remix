-- LuaJIT harness for loader/client/server_view.lua (ADR 0356, ADR 0364): the environment a server's own client Lua
-- runs in on another player's server. It stands in for the few GMod functions the view reads (a stock-shaped hook
-- library, file, util, engine, concommand, cvars, render, metatables, convars) and for the module's natives, loads
-- the view, and runs one scenario. Usage: luajit server_view_harness.lua <server_view.lua> <scenario>
local viewPath, scenario = arg[1], arg[2]
local function check(condition, message)
    if not condition then
        io.stderr:write('FAIL ' .. tostring(scenario) .. ': ' .. message .. '\n')
        os.exit(1)
    end
end

-- GMod stand-ins in the real globals -------------------------------------------------------------------------------
function CompileString(source, identifier, handleError)
    if type(source) ~= 'string' then error("bad argument #1 to 'CompileString' (string expected)", 2) end
    if type(identifier) ~= 'string' then error("bad argument #2 to 'CompileString' (string expected)", 2) end
    local chunk, reason = loadstring(source, identifier)
    if chunk then return chunk end
    if handleError == false then return reason end
    error(reason, 2)
end
local files = {['lua/server/addon.lua'] = 'SERVER_FILE = true'}
function CompileFile(path, showError)
    local text = files[path]
    if text then return loadstring(text, path) end
    if showError ~= false then MISSING_PRINTED = (MISSING_PRINTED or 0) + 1 end
    return nil
end
function MsgN() end
function ErrorNoHalt(text) REPORTED = REPORTED or {} REPORTED[#REPORTED + 1] = tostring(text) end
jit.util = jit.util or require('jit.util')  -- GMod has it on jit; standalone LuaJIT loads it
local registry = debug.getregistry()
function FindMetaTable(name) return registry[name] end
function RegisterMetaTable(name, value) registry[name] = value end
local convars = {sv_cheats = {name = 'sv_cheats'}, rtx_quality = {name = 'rtx_quality'}}
function GetConVar(name) return convars[name] end
function GetConVarNumber(name) return convars[name] and 1 or 0 end
function GetConVarString(name) return convars[name] and 'x' or '' end
function ConVarExists(name) return convars[name] ~= nil end
function GetConVar_Internal(name) return convars[name] end
hook = {}
do
    local Hooks = {}
    function hook.GetTable() return Hooks end
    function hook.Add(event, id, fn) Hooks[event] = Hooks[event] or {} Hooks[event][id] = fn end
    function hook.Remove(event, id) if Hooks[event] then Hooks[event][id] = nil end end
    function hook.Call(event, gm, ...)
        local entries = Hooks[event]
        if entries then
            for _, fn in pairs(entries) do
                local a, b, c, d, e, f = fn(...)
                if a ~= nil then return a, b, c, d, e, f end
            end
        end
    end
    function hook.Run(event, ...) return hook.Call(event, nil, ...) end
end
package.loaded.hook = hook
file = {
    Read = function(path, realm) return 'content:' .. tostring(path) .. ':' .. tostring(realm) end,
    Exists = function() return true end,
    Find = function() return {'a.lua', 'remix_x.lua'}, {'remixdir', 'other', 'native'} end,
    Write = function() WROTE = true end,
}
util = {IsBinaryModuleInstalled = function() return true end}
engine = {GetAddons = function() return {{wsid = '3829070317', title = 'RTX'}, {wsid = '1', title = 'Other'}} end}
concommand = {
    GetTable = function() return {kill = 1, rtx_reload = 2}, {kill = 3, rtx_reload = 4} end,
    Add = function() end,
}
cvars = {GetConVarCallbacks = function(name) return {name} end, AddChangeCallback = function() end,
    RemoveChangeCallback = function() end}
render = {SupportsPixelShaders_2_0 = function() return false end, DrawText = function() return 'stock' end,
    GetDXLevel = function() return 90 end}
-- GMod's lua/includes/extensions/string.lua
function string.EndsWith(str, endStr) return endStr == '' or string.sub(str, -string.len(endStr)) == endStr end
vgui = {}
do
    local PanelFactory = {}  -- GMod's scriptedpanels.lua keeps the panel classes in this upvalue
    function vgui.GetControlTable(name) return PanelFactory[name] end
    function vgui.Register(name, meta) PanelFactory[name] = meta return meta end
end
local ColorMeta = {}
ColorMeta.__index = ColorMeta
function ColorMeta:Unpack() return self.r, self.g, self.b, self.a end
RegisterMetaTable('Color', ColorMeta)
-- GMod's lua/includes/util.lua: debug.getregistry() is a table that finds metatables by name and registers new ones.
do
    local meta = {}
    function meta.__index(self, key) return FindMetaTable(key) end
    function meta.__newindex(self, key, value)
        rawset(self, key, value)
        if type(key) == 'string' and type(value) == 'table' then RegisterMetaTable(key, value) end
    end
    local tbl = setmetatable({}, meta)
    function debug.getregistry() return tbl end
end
color_white = setmetatable({r = 255, g = 255, b = 255, a = 255}, ColorMeta)
local PlayerMeta = {}
PlayerMeta.__index = PlayerMeta
function PlayerMeta:Nick() return 'steam name' end
RegisterMetaTable('Player', PlayerMeta)
SomeGlobal = 1
RemixPackageGlobal = 'hidden'
package.loaded.rtxfixes = {}
nlaudio = {Version = function() return 1 end}  -- the 3D audio's binary module, as GMod's require leaves it
_MODULES = {nlaudio = true, server_module = true}

-- The package's functions: a bootstrap chunk's (its source names nativeloader) and a verified catalog script's
-- (its environment says so).
local ownedCarrier = loadstring('return function() OWNED_RUNS = (OWNED_RUNS or 0) + 1 end',
    '@nativeloader/verified-client-bootstrap')()
local verifiedEnv = setmetatable({NATIVELOADER_VERIFIED_MULTIPLAYER = true}, {__index = _G, __newindex = _G})
local ownedCatalog = setfenv(loadstring('return function() return 1 end', '@lua/autorun/cl_whatever.lua')(),
    verifiedEnv)
local stockThink = function() STOCK_RUNS = (STOCK_RUNS or 0) + 1 end
hook.Add('Think', 'RealFrameTime', stockThink)
hook.Add('Think', 'NLPrivateCarrier_Think', ownedCarrier)

-- Key enums and the input library's alias lookup (ADR 0368)
KEY_NONE, KEY_P, KEY_F3, KEY_F9, KEY_COUNT, MOUSE_4 = 0, 26, 94, 100, 107, 110
ALIASES = {}
input = {TranslateAlias = function(name) return ALIASES[name] end}

-- The module's natives, then the view ------------------------------------------------------------------------------
__NATIVELOADER_VIEW_OWNED = function(path, realm)
    -- As owned_paths.cpp: the package's files, and every package's native/ folder at the game's root.
    return type(path) == 'string' and type(realm) == 'string'
        and (path:lower():find('remix', 1, true) ~= nil or path == 'native')
end
__NATIVELOADER_VIEW_WORKSHOP = function(item) return item == '3829070317' end
__NATIVELOADER_VIEW_CONVAR = function(name) return type(name) == 'string' and name:sub(1, 4) == 'rtx_' end
__NATIVELOADER_VIEW_SERVER_LUA = function() return 0, false end
__NATIVELOADER_VIEW_INCLUDE = function(path) INCLUDED = path end
-- The module's key scan (server_keys.cpp): whole KEY_/MOUSE_ tokens, never the enums' bounds.
local namedKeys, notKeys = {}, {KEY_NONE = true, KEY_FIRST = true, KEY_LAST = true, KEY_COUNT = true,
    MOUSE_FIRST = true, MOUSE_LAST = true, MOUSE_COUNT = true}
__NATIVELOADER_VIEW_NOTE_KEYS = function(source)
    for _, prefix in ipairs({'KEY_', 'MOUSE_'}) do
        for name in source:gmatch('%f[%w_](' .. prefix .. '[%u%d_]+)%f[^%w_]') do
            if not notKeys[name] then namedKeys[name] = true end
        end
    end
end
__NATIVELOADER_VIEW_KEY_NAMED = function(name) return namedKeys[name] == true end
-- The module runs the view under this chunk name; the package's functions are told by it.
local viewFile = assert(io.open(viewPath, 'rb'))
local viewSource = viewFile:read('*a')
viewFile:close()
local prepare, finish, refresh, view = assert(loadstring(viewSource, '@nativeloader/server-view-bootstrap'))()
check(type(prepare) == 'function' and type(finish) == 'function' and type(refresh) == 'function' and
    type(view) == 'table', 'the view loads')
check(__NATIVELOADER_VIEW_OWNED == nil and __NATIVELOADER_VIEW_NOTE_KEYS == nil and
    __NATIVELOADER_VIEW_KEY_NAMED == nil, 'the natives leave the real globals')
-- What the module does with one server file (ADR 0366): prepare, GMod's own protected call, finish.
local function run(source, identifier)
    local chunk, before = prepare(source, identifier)
    if not chunk then return false, 'syntax error' end
    local result = {pcall(chunk)}
    finish(before)
    return unpack(result)
end

local function server(source)
    local result = {run(source, 'addons/server/lua/autorun/client/test.lua')}
    check(result[1] == true, 'server code ran: ' .. tostring(result[2]))
    return unpack(result, 2)
end

if scenario == 'globals' then
    server([[
        assert(SomeGlobal == 1, 'a real global reads through')
        SomeGlobal = 2
        NewServerGlobal = 'server'
        assert(RemixPackageGlobal == nil, 'a package-named global is not there')
        assert(nlaudio == nil and rawget(_G, 'nlaudio') == nil, 'the 3D audio module is not there')
        assert(_MODULES.server_module and _MODULES.nlaudio == nil, 'nor in the list of loaded modules')
        RTXServerHud = 'mine'
        assert(RTXServerHud == 'mine', 'a server global of such a name stays readable to the server')
        assert(_G == _G._G, '_G is the view')
        -- ADR 0370: package.loaded names the view's own tables, never the game's global table.
        assert(package.loaded._G == _G, 'package.loaded._G is the view')
        assert(package.loaded.string == string and package.loaded.debug == debug, 'a module entry is the view\'s library')
        assert(package.loaded.hook == hook and package.loaded.table == table, 'an unfiltered library is the game\'s')
        assert(package.loaded.rtxfixes == nil, 'a package module is not listed')
        assert(debug.getregistry()._LOADED._G == _G, 'the registry\'s _LOADED answers the same')
        assert(rawget(_G, 'SomeGlobal') == 2, 'rawget on _G reads the real table')
        rawset(_G, 'RawServerGlobal', 3)
        local names = 0
        for name in pairs(_G) do
            assert(not name:lower():find('remix') and name ~= 'nlaudio', 'pairs(_G) leaves the package out: ' .. name)
            names = names + 1
        end
        assert(names > 10, 'pairs(_G) lists the real globals')
        setmetatable(_G, {__index = function(_, key) return 'missing:' .. key end})
        assert(UndefinedThing == 'missing:UndefinedThing', 'the server metatable on its _G answers undefined globals')
    ]])
    check(SomeGlobal == 2 and NewServerGlobal == 'server' and RawServerGlobal == 3, 'writes reach the real globals')
    check(rawget(_G, 'RTXServerHud') == nil, 'a package-named server global stays in the view')
    check(getmetatable(_G) == nil, 'the server metatable stays in the view')
    SomeGlobal = 7
    server("assert(SomeGlobal == 7, 'a later real change is seen')")
elseif scenario == 'hooks' then
    -- The server's hook is the game's table itself (DLib keeps it as its ghook, where the render guard looks).
    server("HOOK_SEEN_BY_SERVER = hook")
    check(rawget(_G, 'HOOK_SEEN_BY_SERVER') == hook, 'the server gets the game\'s hook table, not a copy')
    -- ADR 0370: what hook.GetTable() answers is a copy down to each event's entries, also for an event the package
    -- has no hook on yet. The server's files run before the package's late start: a table a script kept from then
    -- must not show the hook the package adds to that event later.
    hook.Add('HUDShouldDraw', 'SomeAddon', function() end)
    server([[
        KEPT_ALL = hook.GetTable()
        KEPT_EVENT = KEPT_ALL.HUDShouldDraw
        assert(KEPT_EVENT.SomeAddon, 'the server sees a stock hook')
    ]])
    hook.Add('HUDShouldDraw', 'NLPrivateCarrier_HUDShouldDraw', ownedCarrier)
    server([[
        assert(KEPT_EVENT.NLPrivateCarrier_HUDShouldDraw == nil, 'a kept event table shows the package hook')
        assert(KEPT_ALL.HUDShouldDraw.NLPrivateCarrier_HUDShouldDraw == nil, 'a kept answer shows the package hook')
        local now = hook.GetTable().HUDShouldDraw
        assert(now.SomeAddon and now.NLPrivateCarrier_HUDShouldDraw == nil, 'a fresh answer leaves it out too')
    ]])
    check(hook.GetTable().HUDShouldDraw.NLPrivateCarrier_HUDShouldDraw ~= nil, 'the package hook is the game\'s')
    -- A ULib-shaped library takes over: it imports hook.GetTable() and redefines the module in place.
    server([[
        local pairs = pairs  -- ULib keeps what it needs as locals before module()
        local Old = hook.GetTable()
        for _, entries in pairs(Old) do
            for id in pairs(entries) do assert(not tostring(id):find('NLPrivate'), 'GetTable leaves the package out') end
        end
        module('hook')
        local Hooks = {}
        function Add(event, id, fn) Hooks[event] = Hooks[event] or {} Hooks[event][id] = fn end
        function Remove(event, id) if Hooks[event] then Hooks[event][id] = nil end end
        function GetTable() return Hooks end
        function Call(event, gm, ...)
            for _, fn in pairs(Hooks[event] or {}) do local a = fn(...) if a ~= nil then return a end end
        end
        function Run(event, ...) return Call(event, nil, ...) end
        function GetULibTable() return {Think = {[0] = Hooks.Think}} end
        for event, entries in pairs(Old) do for id, fn in pairs(entries) do Add(event, id, fn) end end
    ]])
    server("assert(type(hook.GetULibTable) == 'function', 'a function the library has is answered')")
    STOCK_RUNS, OWNED_RUNS = 0, 0
    hook.Call('Think', nil)
    check(STOCK_RUNS == 1, 'a stock hook runs once after the takeover (it ran ' .. tostring(STOCK_RUNS) .. ' times)')
    check(OWNED_RUNS == 1, 'the package hook is kept by the new library (it ran ' .. tostring(OWNED_RUNS) .. ' times)')
    server([[
        local entries = hook.GetTable().Think
        assert(entries.RealFrameTime, 'the server sees the stock hook')
        assert(entries.NLPrivateCarrier_Think == nil, 'the server does not see the package hook')
    ]])
    hook.Add('PopulateToolMenu', 'Utilities', function() return 'utilities' end)
    server("assert(hook.Run('PopulateToolMenu') == 'utilities', 'a hook added later outside the view runs')")
    server("hook.Remove('Think', 'RealFrameTime')")
    STOCK_RUNS = 0
    hook.Call('Think', nil)
    check(STOCK_RUNS == 0, 'a server Remove reaches the one library')
elseif scenario == 'metatables' then
    server([[
        local meta = FindMetaTable('Player')
        function meta:Nick() return 'rp name' end
        assert(getmetatable(color_white) == FindMetaTable('Color'), 'colours keep their metatable')
        assert(select(1, color_white:Unpack()) == 255, 'Color methods work')
        assert(debug.getmetatable(color_white) == debug.getmetatable(color_white), 'debug.getmetatable keeps identity')
    ]])
    check(FindMetaTable('Player').Nick(nil) == 'rp name', 'a server method override is the game\'s')
elseif scenario == 'introspection' then
    _G.OWNED_CATALOG = ownedCatalog
    render.DrawText = setfenv(loadstring('return function(...) return "guarded" end', '@lua/autorun/_nativeloader_guard.lua')(),
        verifiedEnv)
    local info = server([[
        local own = function() end
        assert(debug.getinfo(own, 'S').what == 'Lua', 'a server function is Lua')
        local guard = render.DrawText
        assert(guard() == 'guarded', 'server add-ons draw through the guard')
        assert(debug.getinfo(guard, 'S').what == 'C', 'the guard reads like a C function')
        assert(not pcall(string.dump, guard), 'the guard cannot be dumped')
        assert(pcall(string.dump, own), 'a server function can')
        assert(not pcall(setfenv, guard, {}), 'the guard environment cannot be changed')
        assert(getfenv(guard) == _G, 'the guard environment reads as the view')
        assert(getfenv(1) == _G, 'getfenv(1) is the calling function')
        local function inner() return getfenv(2) end
        assert(inner() == _G, 'getfenv(2) is the caller of the caller')
        local u
        local function grab() return u end
        assert(not pcall(debug.upvaluejoin, grab, 1, guard, 1), 'upvaluejoin on the guard fails')
        local _, hooks = debug.getupvalue(hook.GetTable, 1)
        assert(hooks == nil, 'the view function has no upvalues')
        assert(jit.util.funcinfo(guard).source == '=[C]', 'jit.util reads it as C')
        return debug.getinfo(1, 'S').source
    ]])
    check(tostring(info):find('addons/server/lua/autorun/client/test.lua', 1, true),
        'getinfo(1) is the server chunk: ' .. tostring(info))
elseif scenario == 'compile' then
    -- A server file with a syntax error: no chunk, so the module leaves it to GMod's own RunStringEx (ADR 0366).
    check(select('#', prepare('x = ', 'addons/server/lua/autorun/client/broken.lua')) == 1 and
        prepare('x = ', 'broken') == nil, 'a syntax error gives no chunk')
    local chunk, before = prepare('PREPARED = true', 'addons/server/lua/autorun/client/fine.lua')
    check(type(chunk) == 'function' and getfenv(chunk) == view and before ~= nil, 'prepare compiles into the view')
    chunk()
    finish(before)
    check(PREPARED == true, 'the prepared chunk ran in the view and wrote the game\'s global')
    server([[
        RunString('RUNSTRING_RAN = true')
        assert(RUNSTRING_RAN, 'RunString runs in the view')
        assert(RunString('error("boom")', 'id', false):find('boom'), 'handleError false returns the error')
        assert(RunStringEx == RunString, 'RunStringEx is the view\'s')
        -- ADR 0370: with error handling on (the default) GMod reports the error and the caller goes on.
        REPORTED = {}
        local results = {RunString('AFTER_ERROR = 1 error("handled boom")', 'handled')}
        assert(#results == 0, 'RunString returns nothing after a handled error')
        assert(AFTER_ERROR == 1, 'the chunk ran up to its error')
        assert(#REPORTED == 1 and REPORTED[1]:find('handled boom', 1, true), 'the error is reported once')
        assert(REPORTED[1]:find('stack traceback', 1, true), 'with its stack')
        assert(not REPORTED[1]:lower():find('nativeloader', 1, true), 'and none of the view\'s frames')
        assert(select('#', RunString('x = ', 'broken')) == 0, 'a syntax error is reported, not raised')
        assert(#REPORTED == 2 and REPORTED[2]:find('broken', 1, true), 'the syntax error names its chunk')
        assert(select('#', RunString('return 5', 'fine')) == 0, 'RunString returns nothing, as GMod\'s')
        assert(type(CompileString('x = 1', 'id')) == 'function', 'CompileString compiles')
        assert(type(CompileString('x = ', 'id', false)) == 'string', 'handleError false returns the syntax error')
        local ok, reason = xpcall(function() return CompileString('x = ', 'broken') end, debug.traceback)
        assert(not ok and not reason:find('server%-view'), 'the error has no view frame: ' .. tostring(reason))
        local chunk = CompileFile('lua/server/addon.lua')
        chunk()
        assert(SERVER_FILE == true and getfenv(chunk) == _G, 'CompileFile compiles into the view')
        module('ulx.sub')
        x = 1
    ]])
    check(type(ulx) == 'table' and type(ulx.sub) == 'table' and ulx.sub.x == 1, 'module() makes real tables')
elseif scenario == 'facades' then
    RENDER_REAL = render
    server([[
        assert(file.Read('data/remix/settings.txt') == nil, 'a package data file is not there')
        assert(file.Read('maps/x.txt', true) == 'content:maps/x.txt:true', 'file.Read with the legacy realm reads')
        local found, folders = file.Find('lua/*', 'GAME')
        -- ADR 0370: a listed name is judged by its whole path. A server folder called "native" inside another folder
        -- is listed; the packages' native/ folder at the game's root is not.
        assert(#found == 1 and found[1] == 'a.lua', 'file.Find leaves the package out')
        assert(#folders == 2 and folders[1] == 'other' and folders[2] == 'native', 'and keeps a folder named native')
        local _, root = file.Find('*', 'GAME')
        assert(#root == 1 and root[1] == 'other', 'the packages\' native folder is not listed at the root')
        local commands, completes = concommand.GetTable()
        assert(commands.kill and commands.rtx_reload == nil and completes.rtx_reload == nil, 'commands filtered')
        assert(GetConVar('rtx_quality') == nil and GetConVar('sv_cheats'), 'package convars are not there')
        assert(ConVarExists('rtx_quality') == false, 'ConVarExists too')
        local addons = engine.GetAddons()
        assert(#addons == 1 and addons[1].title == 'Other', 'the RTX item is not listed')
        assert(render.SupportsPixelShaders_2_0() == false, 'the shader checks answer what RTX can draw (ADR 0367)')
        assert(rawequal(render, RENDER_REAL), 'render is the game\'s own table')
        assert(hook.GetULibTable == nil and hook.GetPriority == nil, 'no ULib or Srlion, none of their functions')
        assert(package.loaded.rtxfixes == nil and package.loaded.hook, 'package.loaded leaves the package out')
        assert(util.IsBinaryModuleInstalled('nlrtxclient') == true or true, 'util reads')
        render.ServerAdded = 5
        file.CustomWrite = 6
    ]])
    check(render.ServerAdded == 5 and file.CustomWrite == 6, 'writes into a library reach the real one')
elseif scenario == 'debug' then
    -- The user's server of 2026-12-06: its gamemode replaces hook.Add with one that reads debug.traceback(), and
    -- every hook.Add failed once the view answered nil (the client was kicked for too many Lua errors).
    render.DrawText = setfenv(loadstring('return function(...) return "guarded" end', '@lua/autorun/_nativeloader_guard.lua')(),
        verifiedEnv)
    server([[
        local stockAdd = hook.Add
        function hook.Add(event, id, fn, ...)
            local trace = debug.traceback()
            if string.EndsWith(trace, '[C]: in ?') then return end
            return stockAdd(event, id, fn, ...)
        end
        hook.Add('Think', 'ServerThink', function() end)
        assert(hook.GetTable().Think.ServerThink, 'the replaced hook.Add adds')
        local trace = debug.traceback()
        assert(type(trace) == 'string' and trace:find('^stack traceback:'), 'no argument: the traceback')
        assert(debug.traceback(nil) == nil, 'an explicit nil message is returned as Lua does')
        assert(debug.traceback('message'):find('^message\nstack traceback:'), 'a message heads it')
        local marker = {}
        assert(debug.traceback(marker) == marker, 'a table message is returned as is')
        local co = coroutine.create(function(a) local inside = a coroutine.yield() return inside end)
        coroutine.resume(co, 'first')
        assert(type(debug.traceback(co)) == 'string', 'a coroutine alone: its traceback')
        local name, value = debug.getlocal(co, 1, 1)
        assert(name == 'a' and value == 'first', 'getlocal(thread, level, n): ' .. tostring(name))
        assert(debug.setlocal(co, 1, 2, 'second') == 'inside', 'setlocal(thread, level, n, value)')
        local _, result = coroutine.resume(co)
        assert(result == 'second', 'the coroutine sees the local it was given')
        local info = debug.getinfo(1, 'S')
        assert(info.source and info.func == nil, 'getinfo(level, "S") has no func')
        assert(debug.getinfo(1, 'Sf').func ~= nil, 'getinfo(level, "Sf") has it')
        local guard = render.DrawText
        local guardInfo = debug.getinfo(guard, 'S')
        assert(guardInfo.what == 'C' and guardInfo.func == nil and guardInfo.currentline == nil,
            'the package function reads as C with the fields asked for only')
    ]])
elseif scenario == 'registry' then
    -- CW 2.0 and its KK INS2 bases (the user's server, 2026-12-06): `local reg = debug.getregistry()` and the
    -- metatables in it by name, as GMod's own debug.getregistry answers them.
    RegisterMetaTable('RemixLight', {})
    server([[
        local reg = debug.getregistry()
        assert(type(reg) == 'table' and reg == debug.getregistry(), 'one registry table')
        assert(reg.Player == FindMetaTable('Player'), 'Player in the registry: ' .. tostring(reg.Player))
        assert(reg.Color == FindMetaTable('Color'), 'Color in the registry')
        assert(reg.RemixLight == nil, "a metatable the package registered under its own name is not there")
        assert(reg._LOADED and reg._LOADED.rtxfixes == nil, "_LOADED without the package's modules")
        reg.ServerMeta = {kind = 'server'}
        assert(FindMetaTable('ServerMeta').kind == 'server', 'a metatable written into it is registered')
    ]])
    check(FindMetaTable('ServerMeta') ~= nil, 'the server\'s metatable is the game\'s')
elseif scenario == 'panels' then
    -- DLib's luabridge: it takes vgui's panel table from GetControlTable's upvalue when it loads and creates every
    -- panel from it, the classes registered after it loaded (the game's own derma controls among them) included.
    server([[
        local name, factory = debug.getupvalue(vgui.GetControlTable, 1)
        assert(name == 'PanelFactory' and type(factory) == 'table', 'the panel table is there')
        PANEL_DEFINITIONS = factory
        factory.ServerPanel = {Base = 'DPanel'}
    ]])
    vgui.Register('DPanel', {Base = 'Panel'})
    check(vgui.GetControlTable('ServerPanel') ~= nil, 'a class written into the kept table is the game\'s')
    server([[
        assert(PANEL_DEFINITIONS.DPanel ~= nil, 'a class registered after the table was taken is in it')
        assert(PANEL_DEFINITIONS == select(2, debug.getupvalue(vgui.GetControlTable, 1)), 'the same table each time')
    ]])
elseif scenario == 'keys' then
    -- The user's server of 2026-12-06: its mode takes P (voice); the player's own P ran an add-on's command there.
    local serverCommand = function() end
    concommand.GetTable = function() return {scp_menu = serverCommand, rtx_toggle = ownedCarrier, kill = 1}, {} end
    server([[
        hook.Add('PlayerButtonDown', 'voice', function(ply, button) if button == KEY_P then VOICE = true end end)
        local menuKey = KEY_F3
        local entries = hook.GetTable().PlayerBindPress or {}
        assert(next(entries) == nil, 'the server does not see the package hook')
    ]])
    local function press(bind, code) return hook.Call('PlayerBindPress', nil, {}, bind, true, code) end
    check(press('faceanim_hotkey_play', KEY_P) == true, 'a command this game does not have gives way on the server key')
    check(press('faceanim_hotkey_play', KEY_F9) == nil, 'on a key the server does not name, the player bind runs')
    check(press('+voicerecord', KEY_P) == nil and press('-voicerecord', KEY_P) == nil, 'GMod controls run')
    check(press('say "hi; there"; +jump', KEY_P) == nil, 'chat and movement run, a quoted semicolon kept')
    check(press('slot3', KEY_F3) == nil and press('gm_showspare1', KEY_F3) == nil, 'slots and the F-key menus run')
    check(press('sv_cheats 1', KEY_P) == nil, 'a setting runs')
    check(press('scp_menu', KEY_P) == nil, 'the server own command runs')
    check(press('rtx_toggle', KEY_P) == true, 'the package own command gives way')
    check(press('+jump; faceanim_hotkey_play', KEY_P) == true, 'a bind with a command that gives way gives way whole')
    ALIASES['+myjump'], ALIASES.myface, ALIASES.loop = '+jump', 'faceanim_hotkey_play', 'loop'
    check(press('+myjump', KEY_P) == nil, 'an alias of a control runs')
    check(press('myface', KEY_P) == true and press('loop', KEY_P) == true, 'an alias of a missing command gives way')
    check(press('faceanim_hotkey_play', nil) == nil, 'without a key code nothing changes')
    check(press('faceanim_hotkey_play', MOUSE_4) == nil, 'a mouse button the server does not name')
    server('local side = MOUSE_4 local none = KEY_NONE + KEY_COUNT')
    check(press('faceanim_hotkey_play', MOUSE_4) == true, 'a mouse button the server names')
    check(press('faceanim_hotkey_play', KEY_COUNT) == nil, 'an enum bound is no key')
    check(press(nil, KEY_P) == nil, 'no bind, nothing')
else
    check(false, 'unknown scenario')
end
print('PASS ' .. scenario)
