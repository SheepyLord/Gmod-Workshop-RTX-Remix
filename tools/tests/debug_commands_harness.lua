-- Runs companion/nativeloader/lua/autorun/client/nativeloader_debug.lua (ADR 0336) under LuaJIT with stand-ins for
-- the GMod functions it uses. arg[1]: the script; arg[2]: a scenario. Prints "PASS <scenario>".
local script, scenario = arg[1], arg[2]
local function check(value, message) if not value then error(message or 'check failed', 2) end end

-- An in-memory DATA folder: path -> {text, time}.
local data, reads = {}, {}
local now = os.time()
file = {
    Exists = function(path, where) check(where == 'DATA', 'only DATA is read') return data[path] ~= nil end,
    Time = function(path) return data[path] and data[path].time or 0 end,
    Size = function(path) return data[path] and #data[path].text or -1 end,
    Read = function(path, where)
        check(where == 'DATA', 'only DATA is read')
        reads[#reads + 1] = path
        return data[path] and data[path].text
    end,
    Write = function(path, text) data[path] = {text = text, time = now} end,
    Append = function(path, text) local f = data[path] or {text = '', time = now} f.text = f.text .. text data[path] = f end,
    CreateDir = function() end,
}
local commands, console = {}, {}
concommand = {
    Add = function(name, fn) commands[name] = fn end,
    Remove = function(name) commands[name] = nil end,
}
local hooks, timers = {}, {}
hook = {
    Add = function(event, id, fn) hooks[event] = hooks[event] or {} hooks[event][id] = fn end,
    Remove = function(event, id)
        if hooks[event] then
            hooks[event][id] = nil
            if next(hooks[event]) == nil then hooks[event] = nil end
        end
    end,
    Run = function(event)
        for _, fn in pairs(hooks[event] or {}) do fn() end
    end,
}
timer = {Create = function(id, _, _, fn) timers[id] = fn end}
local function capture(prefix) return function(...)
    local parts = {}
    for i = 1, select('#', ...) do parts[#parts + 1] = tostring((select(i, ...))) end
    console[#console + 1] = prefix .. table.concat(parts, ' ')
end end
print, Msg, MsgN, MsgC = capture(''), capture('Msg:'), capture('MsgN:'), capture('MsgC:')
local originals = {print = print, Msg = Msg, MsgN = MsgN, MsgC = MsgC}
RealTime = function() return 100 end
SysTime = os.clock
CompileString = function(code, name) local fn, problem = loadstring(code, name) return fn or problem end
istable = function(v) return type(v) == 'table' end
isfunction = function(v) return type(v) == 'function' end
isstring = function(v) return type(v) == 'string' end
IsColor = function(v) return type(v) == 'table' and v.r ~= nil end
IsValid = function(v) return v ~= nil end
SortedPairs = function(t) local keys = {} for k in pairs(t) do keys[#keys + 1] = k end table.sort(keys)
    local i = 0 return function() i = i + 1 local k = keys[i] if k ~= nil then return k, t[k] end end end
-- ADR 0343: the scenarios decide who owns the server. remote/multiplayer: another player's server (no commands at
-- all); single: single-player; every other scenario: a listen host (the player's own server).
local remote = scenario == 'remote' or scenario == 'multiplayer'
local single = scenario == 'single'
local listenHost = not remote and not single
local localPlayerReady = scenario ~= 'late_host'
local singlePlayer = single
game = {GetMap = function() return 'gm_construct' end, SinglePlayer = function() return singlePlayer end,
    MaxPlayers = function() return singlePlayer and 1 or 32 end}
local players = {{Nick = function() return 'Alice' end}, {Nick = function() return 'Bob' end}}
player = {GetAll = function() return players end}
LocalPlayer = function()
    if not localPlayerReady then return nil end
    return {IsListenServerHost = function() return listenHost end}
end
engine = {ActiveGamemode = function() return 'sandbox' end}
local cvars = {sv_allowcslua = '0', sv_cheats = '0', r_novis = '0', rtx_lightupdater = '0'}
GetConVar = function(name) return cvars[name] and {GetString = function() return cvars[name] end} end
NATIVELOADER_CLIENT_PAYLOAD = {loaded = 44, errors = {}, packages = {'gm-construct-rtx'}, normally_loaded = {},
    missing_server_channels = {rtx_missing = true}, server_entities = {}}
NATIVELOADER_SKY = {status = function() return {'[nativeloader] sky: physical; Remix API ready'} end,
    sentOptions = function() return {['rtx.skyMode'] = '2', ['rtx.atmosphere.numos.sunElevation'] = '42.8'} end}
NativeLoaderRTXStart = function() return scenario ~= 'no_rtx' end

dofile(script)

if scenario == 'no_rtx' then
    check(next(commands) == nil, 'no command without an RTX start')
    print = originals.print
    io.write('PASS ', scenario, '\n')
    return
end
if remote then
    -- ADR 0343: nothing exists in another player's client realm, so a server-side probe can neither list nor run it.
    check(next(commands) == nil, 'no debug command on another player\'s server')
    timers.nativeloader_debug_host()
    check(next(commands) == nil, 'still no debug command after host check')
    check(not hooks.ShutDown and not hooks.InitPostEntity, 'no debug lifecycle hooks on a remote client')
    check(next(data) == nil, 'no debug file on another player\'s server')
    print = originals.print
    io.write('PASS ', scenario, '\n')
    return
end
if scenario == 'late_host' then
    check(next(commands) == nil, 'wait until the listen host exists')
    localPlayerReady = true
    timers.nativeloader_debug_host()
end
check(commands.nativeloader_debug_run and commands.nativeloader_debug_report,
    'both commands registered in a game this player hosts')
local function run(name) console = {} commands.nativeloader_debug_run(nil, 'nativeloader_debug_run', {name}) return console end
local function last() return console[#console] or '' end
local function probe(name, code, age) data['nativeloader_debug/probes/' .. name .. '.txt'] = {text = code, time = now - (age or 0)} end
local function output(name) local f = data['nativeloader_debug/out/' .. name .. '.txt'] return f and f.text end

if scenario == 'probe' then
    probe('hello', 'PROBE_RAN = (PROBE_RAN or 0) + 1 print("count", 3) MsgN("line") debugout("direct", DEBUG_PROBE)\n' ..
        'LATE = debugout')
    run('hello')
    check(PROBE_RAN == 1, 'the probe ran once')
    local out = output('hello')
    check(out and out:find('count\t3', 1, true) and out:find('line', 1, true) and out:find('direct\thello', 1, true),
        'prints and debugout reach the output: ' .. tostring(out))
    check(out:find('-- done in', 1, true), 'the run time ends the output')
    check(last():find('debug probe hello (unsigned', 1, true) and last():find('ran in', 1, true), last())
    for name, fn in pairs(originals) do check(_G[name] == fn, 'restored ' .. name) end
    LATE('later', 1)
    check(output('hello'):find('later\t1', 1, true), 'debugout appends after the run')
    -- The probe's global writes reach _G, as an ordinary chunk's would.
    check(rawget(_G, 'PROBE_RAN') == 1)
elseif scenario == 'stale' then
    probe('old', 'STALE_RAN = true', 200)  -- written before the game started (RealTime 100, slack 5)
    run('old')
    check(STALE_RAN == nil, 'a probe from before this game is not run')
    check(last():find('written before this game started', 1, true), last())
    check(output('old') == nil, 'no output for a refused probe')
    probe('edge', 'EDGE_RAN = true', 103)  -- within the slack
    run('edge')
    check(EDGE_RAN == true, 'a probe within the slack runs')
elseif scenario == 'names' then
    for _, name in ipairs({'', '../../addons/x', 'a b', 'x/y', string.rep('a', 49), 'lua/autorun/x'}) do
        run(name)
        check(last():find('give a name of letters', 1, true), 'refused name: ' .. name .. ' -> ' .. last())
    end
    check(#reads == 0, 'no file read for an invalid name')
    run('missing')
    check(last():find('there is no data/nativeloader_debug/probes/missing.txt', 1, true), last())
    probe('MixedCase', 'MIXED_RAN = true')
    data['nativeloader_debug/probes/mixedcase.txt'] = data['nativeloader_debug/probes/MixedCase.txt']
    run('MixedCase')
    check(MIXED_RAN == true, 'names are lower case, as GMod writes DATA files')
    for _, path in ipairs(reads) do check(path:find('^nativeloader_debug/probes/'), 'read outside the probes folder: ' .. path) end
elseif scenario == 'errors' then
    probe('boom', 'local function f() error("intentional probe failure") end f()')
    run('boom')
    local out = output('boom')
    check(out:find('error: ', 1, true) and out:find('intentional probe failure', 1, true) and out:find('traceback', 1, true),
        'the error and its traceback reach the output: ' .. tostring(out))
    check(last():find('failed in', 1, true), last())
    for name, fn in pairs(originals) do check(_G[name] == fn, 'restored after an error: ' .. name) end
    probe('syntax', 'this is not lua (')
    run('syntax')
    check(last():find('it does not compile', 1, true), last())
    check(output('syntax'):find('compile error', 1, true))
    probe('big', string.rep('x', 1024 * 1024 + 1))
    run('big')
    check(last():find('larger than 1 MiB', 1, true), last())
    probe('nul', 'A = 1\0B = 2')
    run('nul')
    check(last():find('could not be read as text', 1, true), last())
    -- A probe cannot start another while it runs.
    probe('outer', 'RunConsoleInner()')
    RunConsoleInner = function() commands.nativeloader_debug_run(nil, '', {'inner'}) end
    probe('inner', 'INNER_RAN = true')
    run('outer')
    check(INNER_RAN == nil, 'no probe inside a probe')
elseif scenario == 'left_host' then
    -- The realm outlived its host state: unregister both commands; an old callback still refuses.
    probe('late', 'LATE_PROBE_RAN = true')
    local oldRun, oldReport = commands.nativeloader_debug_run, commands.nativeloader_debug_report
    listenHost = false
    timers.nativeloader_debug_host()
    check(next(commands) == nil, 'no debug command after leaving a listen host')
    console = {}
    oldRun(nil, 'nativeloader_debug_run', {'late'})
    check(LATE_PROBE_RAN == nil and output('late') == nil, 'no probe once the host state is gone')
    check(last():find('run only in a game this player hosts', 1, true), last())
    console = {}
    oldReport(nil, 'nativeloader_debug_report', {'session'})
    check(last():find('another player\'s server', 1, true), last())
    check(data['nativeloader_debug/reports/session.txt'] == nil, 'no report once the host state is gone')
elseif scenario == 'late_host' then
    probe('late', 'LATE_HOST_RAN = true')
    run('late')
    check(LATE_HOST_RAN == true, 'listen host can run a late-registered probe')
elseif scenario == 'host_exit' then
    hook.Run('ShutDown')
    check(next(commands) == nil, 'commands removed at map exit')
    timers.nativeloader_debug_host()
    check(next(commands) == nil, 'paused until the next map has entities')
    hook.Run('InitPostEntity')
    check(commands.nativeloader_debug_run and commands.nativeloader_debug_report,
        'host commands return after the next map starts')
elseif scenario == 'single' then
    probe('sp', 'SP_PROBE_RAN = true')
    run('sp')
    check(SP_PROBE_RAN == true, 'a probe runs in single-player')
elseif scenario == 'reports' then
    console = {}
    commands.nativeloader_debug_report(nil, 'nativeloader_debug_report', {})
    for _, name in ipairs({'session', 'sky', 'lights', 'remix'}) do
        check(data['nativeloader_debug/reports/' .. name .. '.txt'], 'report written: ' .. name)
    end
    local session = data['nativeloader_debug/reports/session.txt'].text
    check(session:find('players now 2', 1, true), session)
    check(not session:find('Alice', 1, true) and not session:find('Bob', 1, true), 'no player names')
    check(session:find('other RTX packages\' Lua (ADR 0336): gm-construct-rtx', 1, true), session)
    check(session:find('sv_allowcslua = 0', 1, true) and session:find('r_novis = 0', 1, true), session)
    check(session:find('net channels the server lacks: rtx_missing', 1, true), session)
    local sky = data['nativeloader_debug/reports/sky.txt'].text
    check(sky:find('rtx.skyMode = 2', 1, true) and sky:find('sky: physical', 1, true), sky)
    check(data['nativeloader_debug/reports/remix.txt'].text:find('RemixConfig: not available', 1, true))
    check(data['nativeloader_debug/reports/lights.txt'].text:find('Light2RTX: not loaded', 1, true))
    check(last():find('debug report: data/nativeloader_debug/reports/{session,sky,lights,remix}.txt', 1, true), last())
    data = {}
    commands.nativeloader_debug_report(nil, 'nativeloader_debug_report', {'unknown'})
    check(next(data) == nil and last():find('one of all, session', 1, true), 'unknown report refused')
    commands.nativeloader_debug_report(nil, 'nativeloader_debug_report', {'SKY'})
    local count = 0
    for _ in pairs(data) do count = count + 1 end
    check(data['nativeloader_debug/reports/sky.txt'] and count == 1, 'one report')
else
    error('unknown scenario ' .. tostring(scenario))
end
print = originals.print
io.write('PASS ', scenario, '\n')
