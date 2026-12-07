local api = __NATIVELOADER_CLIENT_API
__NATIVELOADER_CLIENT_API = nil
if not api or not CLIENT_DLL or SERVER or MENU_DLL then return end
-- Missing lifecycle APIs never appear later: finish rather than be compiled again on every poll.
if not hook or not CompileString then api.finish(0, 0, 'the client realm has no hook library or CompileString') return end
if not GAMEMODE or not IsValid(LocalPlayer()) then return end
if game.SinglePlayer() then api.finish(0, 0, 'normal single-player loading') return end
-- The packaged cl_rtx.lua says when normal loading already ran it; a second run would register its
-- hooks, convar callbacks and entities again. A listen host and an sv_allowcslua 1 server ran every
-- local add-on that way. Any other server delivered its own copy of that add-on: leave out just it.
local normalLoad = rawget(_G, 'NATIVELOADER_RTX_NORMAL_LOAD') == true
if normalLoad then
    local _, host = pcall(function() return LocalPlayer():IsListenServerHost() end)
    local _, allowed = pcall(function() return GetConVar('sv_allowcslua'):GetBool() end)
    if host == true or allowed == true then
        api.finish(0, 0, 'normal loading already ran the RTX payload')
        return
    end
end

local files, keys = {}, api.list()
for _, key in ipairs(keys) do files[key] = true end
local normallyLoaded, normallyLoadedList = {}, {}
if normalLoad then
    for _, key in ipairs(keys) do
        local owner = key:match('^([^/]+)/autorun/cl_rtx%.lua$')
        if owner and not normallyLoaded[owner] then
            normallyLoaded[owner] = true
            normallyLoadedList[#normallyLoadedList + 1] = owner
        end
    end
end
local originalInclude, originalRequire, originalFile = include, require, file
local originalConcommand, originalRunConsoleCommand = concommand, RunConsoleCommand
local originalCreateClientConVar, originalCreateConVar, originalConVarExists =
    CreateClientConVar, CreateConVar, ConVarExists
-- The verified payload's completion record is for our own scripts. Keep it in their environment so a remote
-- server's client Lua cannot enumerate package ids, errors or missing channels through the public global table.
-- Live (review of 2026-12-06): the scripts read the game's current globals through it, never a copy of them taken at
-- this late start (g_SpawnMenu after a spawn menu reload, an add-on's table defined later). Their rawget(_G, name)
-- reads their own globals, then the game's (packageRawget, set in each environment).
local realGlobal, realRawget = _G, rawget
local privateGlobal = setmetatable({}, {__index = _G})
privateGlobal._G = privateGlobal
local function packageRawget(value, key)
    if value == privateGlobal then
        local own = realRawget(privateGlobal, key)
        if own ~= nil then return own end
        return realRawget(realGlobal, key)
    end
    return realRawget(value, key)
end
local errors, loaded, loading, required = {}, 0, {}, {}
local originalHook = hook
local privateHookProbe = api.private_hooks_probe == true
local carrierProbe = privateHookProbe and api.carrier_probe == true
local privateHooks = {}
local carrierInstalled = {}
-- As GMod's hook.Call: up to six return values, and an object's hook goes with its object.
local function dispatchPrivate(event, ...)
    local entries = privateHooks[event]
    if not entries then return end
    for id, fn in pairs(entries) do
        if type(id) == 'string' then
            local a, b, c, d, e, f = fn(...)
            if a ~= nil then return a, b, c, d, e, f end
        elseif IsValid(id) then
            local a, b, c, d, e, f = fn(id, ...)
            if a ~= nil then return a, b, c, d, e, f end
        else
            entries[id] = nil
        end
    end
end
local function ensureCarrier(event)
    if not carrierProbe or carrierInstalled[event] then return end
    carrierInstalled[event] = true
    originalHook.Add(event, 'NLPrivateCarrier_' .. event, function(...)
        return dispatchPrivate(event, ...)
    end)
end
-- The package's client commands are the engine's again (review of 2026-12-06): menu buttons (DButton's console
-- command), binds and the console reach them as on any server. The server view keeps their names out of what a
-- server's Lua lists (concommand.GetTable), and none matches an anti-cheat signature (ADR 0343).
-- Loading events that already happened before this late initialization, in the order they are
-- replayed. Only owned registrations are tracked and replayed.
local replayed = {'OnGamemodeLoaded', 'PostGamemodeLoaded', 'Initialize', 'InitPostEntity'}
local registrations = {}
for _, event in ipairs(replayed) do registrations[event] = {} end
-- Remote rendering does not require owned client-to-server messages. Keep them local even when a remote server
-- happens to pool one of the bundled tools' channels; never replace the global net used by server scripts.
local missingChannels, suppressedChannels, droppedMessage, originalNet = {}, {}, false, net
local scopedNet = setmetatable({}, {__index = function(_, name)
    local value = originalNet[name]
    if type(value) == 'function' and type(name) == 'string' and name:match('^Write') then
        return function(...) if not droppedMessage then return value(...) end end
    end
    return value
end})
-- A remote server does not provide the verified package's server half. Do not publish its client receivers in
-- GMod's shared table, where a server-sent client probe can list them or a colliding server channel can invoke them.
scopedNet.Receive = function(name, callback)
    if type(name) == 'string' and type(callback) == 'function' then return end
    return originalNet.Receive(name, callback)
end
scopedNet.Start = function(name, ...)
    droppedMessage = false
    local unreliable = select(1, ...)
    if type(name) == 'string' and name ~= '' and not name:find('%z')
        and (unreliable == nil or type(unreliable) == 'boolean') then
        local id = util and util.NetworkStringToID and util.NetworkStringToID(name)
        if id == 0 then missingChannels[name] = true else suppressedChannels[name] = true end
        droppedMessage = true
        return false
    end
    return originalNet.Start(name, ...)
end
scopedNet.BytesWritten = function(...)
    if droppedMessage then return 0, 0 end
    return originalNet.BytesWritten(...)
end
for _, name in ipairs({'SendToServer', 'Send', 'SendOmit', 'Broadcast', 'Abort'}) do
    local operation = name
    scopedNet[operation] = function(...)
        local dropped = droppedMessage
        droppedMessage = false
        if not dropped then return originalNet[operation](...) end
    end
end
local function normalize(path)
    if type(path) ~= 'string' or path:find('%z') or path:find(':', 1, true) then return end
    path = path:gsub('\\', '/')
    if path:sub(1, 1) == '/' then return end
    local parts = {}
    for item in path:gmatch('[^/]+') do
        if item == '..' then if #parts == 0 then return end table.remove(parts)
        elseif item ~= '.' then parts[#parts + 1] = item:lower() end
    end
    return table.concat(parts, '/')
end
local function resolve(owner, path, from)
    local global = normalize(path)
    local localPath = normalize((from and from:match('^(.*)/') or '') .. '/' .. path)
    if localPath and files[owner .. '/' .. localPath] then return owner .. '/' .. localPath end
    if global and files[owner .. '/' .. global] then return owner .. '/' .. global end
    local found
    if global then for _, key in ipairs(keys) do
        if key:sub(-#global - 1) == '/' .. global then
            local holder, virtual = key:match('^([^/]+)/(.*)$')
            if virtual == global then if found then return end found = key end
            -- The server's own copy of a normally loaded add-on serves it through the engine.
            if found == key and normallyLoaded[holder] then return end
        end
    end end
    return found
end
local run
local function environment(key, special)
    local owner, path = key:match('^([^/]+)/(.*)$')
    local env = setmetatable({}, {__index = privateGlobal, __newindex = privateGlobal})
    rawset(env, 'NATIVELOADER_VERIFIED_MULTIPLAYER', true)
    rawset(env, 'CreateClientConVar', function(name, ...)
        local existed = type(name) == 'string' and originalConVarExists(name)
        local result = originalCreateClientConVar(name, ...)
        if not existed and result and type(name) == 'string' then api.mark_convar(name) end
        return result
    end)
    rawset(env, 'CreateConVar', function(name, ...)
        local existed = type(name) == 'string' and originalConVarExists(name)
        local result = originalCreateConVar(name, ...)
        if not existed and result and type(name) == 'string' then api.mark_convar(name) end
        return result
    end)
    if special then for name, value in pairs(special) do rawset(env, name, value) end end
    rawset(env, 'include', function(name)
        if name == 'mmdhl/debug.lua' then return end
        local target = resolve(owner, name, path)
        if target then return run(target, special) end
        return originalInclude(name)
    end)
    rawset(env, 'require', function(name)
        local target = resolve(owner, 'includes/modules/' .. tostring(name):gsub('%.', '/') .. '.lua')
        if not target then target = resolve(owner, 'includes/modules/' .. tostring(name):gsub('%.', '/') .. '/init.lua') end
        if not target then return originalRequire(name) end
        if required[target] ~= nil then return required[target] end
        local value = run(target)
        required[target] = value == nil and true or value
        return required[target]
    end)
    local scopedFile = setmetatable({}, {__index = originalFile})
    scopedFile.Exists = function(name, realm)
        if realm == 'LUA' and resolve(owner, name, path) then return true end
        return originalFile.Exists(name, realm)
    end
    scopedFile.Read = function(name, realm)
        local target = realm == 'LUA' and resolve(owner, name, path)
        if target then return api.read(target) end
        return originalFile.Read(name, realm)
    end
    scopedFile.Find = function(pattern, realm, sorting)
        local ordinary, dirs = originalFile.Find(pattern, realm, sorting)
        if realm ~= 'LUA' then return ordinary, dirs end
        local result, seen, folders, seenDirs = {}, {}, {}, {}
        for _, name in ipairs(ordinary or {}) do result[#result + 1] = name seen[name] = true end
        for _, name in ipairs(dirs or {}) do folders[#folders + 1] = name seenDirs[name] = true end
        local folder, mask = pattern:match('^(.-)([^/]*)$')
        folder, mask = folder:lower(), mask:lower()
        local match = '^' .. mask:gsub('([%.%+%-%?%^%$%(%)%[%]%%])', '%%%1'):gsub('%*', '.*') .. '$'
        for _, candidate in ipairs(keys) do
            local _, virtual = candidate:match('^([^/]+)/(.*)$')
            local name = virtual:sub(1, #folder) == folder and virtual:sub(#folder + 1)
            if name then
                local directory = name:match('^([^/]+)/')
                if directory and directory:match(match) and not seenDirs[directory] then
                    folders[#folders + 1] = directory seenDirs[directory] = true
                elseif not directory and name:match(match) and not seen[name] then
                    result[#result + 1] = name seen[name] = true
                end
            end
        end
        table.sort(result) table.sort(folders)
        return result, folders
    end
    rawset(env, 'file', scopedFile)
    rawset(env, 'net', scopedNet)
    rawset(env, 'rawget', packageRawget)
    local scopedHook = setmetatable({}, {__index = originalHook})
    -- A private hook is removed as a public one is; the package's own GetTable lists both (review of 2026-12-06).
    scopedHook.Remove = function(event, name, ...)
        local entries = privateHooks[event]
        if entries and name ~= nil and entries[name] ~= nil then
            entries[name] = nil
            local tracked = registrations[event]
            if tracked then tracked[name] = nil end
            return
        end
        return originalHook.Remove(event, name, ...)
    end
    scopedHook.GetTable = function(...)
        local result = {}
        for event, entries in pairs(originalHook.GetTable(...) or {}) do
            local copy = {}
            for id, fn in pairs(entries) do copy[id] = fn end
            result[event] = copy
        end
        for event, entries in pairs(privateHooks) do
            local copy = result[event] or {}
            for id, fn in pairs(entries) do copy[id] = fn end
            result[event] = copy
        end
        return result
    end
    scopedHook.Add = function(event, name, fn, ...)
        if privateHookProbe and type(event) == 'string' and name ~= nil and type(fn) == 'function' then
            privateHooks[event] = privateHooks[event] or {}
            privateHooks[event][name] = fn
            ensureCarrier(event)
            local tracked = registrations[event]
            if tracked then tracked[name] = fn end
            return
        end
        local tracked = registrations[event]
        if tracked and name ~= nil then tracked[name] = fn end
        return originalHook.Add(event, name, fn, ...)
    end
    rawset(env, 'hook', scopedHook)
    return env
end
run = function(key, special)
    if loading[key] then error('RTX include cycle: ' .. key) end
    local text, reason = api.read(key)
    if not text then error(reason or ('Unverified RTX script: ' .. key)) end
    local chunk = CompileString(text, '@lua/' .. key:match('^[^/]+/(.*)$'), false)
    if type(chunk) ~= 'function' then error(chunk) end
    loading[key] = true
    setfenv(chunk, environment(key, special))
    local result = {pcall(chunk)}
    loading[key] = nil
    if not result[1] then error(result[2]) end
    return unpack(result, 2)
end
local function safely(key, special)
    local ok, reason = pcall(run, key, special)
    if ok then loaded = loaded + 1 else errors[#errors + 1] = key .. ': ' .. tostring(reason) end
    return ok
end
local autoruns = {}
for _, key in ipairs(keys) do
    local owner, path = key:match('^([^/]+)/(.*)$')
    local area = path:match('^(.*)/[^/]+%.lua$')
    if (area == 'autorun' or area == 'autorun/client') and not normallyLoaded[owner] then autoruns[#autoruns + 1] = key end
end
table.sort(autoruns, function(a, b)
    local x, y = a:match('^[^/]+/(.*)$'), b:match('^[^/]+/(.*)$')
    local cx, cy = x:sub(1, 15) == 'autorun/client/', y:sub(1, 15) == 'autorun/client/'
    if cx ~= cy then return not cx end
    return x == y and a < b or x < y
end)
for _, key in ipairs(autoruns) do
    local path = key:match('^[^/]+/(.*)$')
    safely(key)
end
if privateHookProbe then
    if api.diagnostic then
        privateHooks.NeedsDepthPass = privateHooks.NeedsDepthPass or {}
        privateHooks.NeedsDepthPass.NLPrivateDepthProbe = function() return false end
        local privateTicks = 0
        privateHooks.Think = privateHooks.Think or {}
        privateHooks.Think.NLPrivateThinkProbe = function() privateTicks = privateTicks + 1 end
        timer.Simple(15, function() MsgN('NL_PRIVATE_TICKS after15=' .. privateTicks) end)
        timer.Simple(30, function() MsgN('NL_PRIVATE_TICKS after30=' .. privateTicks) end)
    end
    local known = {nativeloader_guard_hooks = true, nativeloader_guard_sky_methods = true,
        nativeloader_model_preview = true, nativeloader_guard = true}
    local adopted = {}
    for event, entries in pairs(originalHook.GetTable()) do
        for id, fn in pairs(entries) do
            if type(id) == 'string' and known[id] and type(fn) == 'function' then
                local ok, env = pcall(getfenv, fn)
                if ok and type(env) == 'table' and rawget(env, 'NATIVELOADER_VERIFIED_MULTIPLAYER') == true then
                    adopted[#adopted + 1] = {event, id, fn}
                end
            end
        end
    end
    for _, entry in ipairs(adopted) do
        local event, id, fn = entry[1], entry[2], entry[3]
        privateHooks[event] = privateHooks[event] or {}
        privateHooks[event][id] = fn
        originalHook.Remove(event, id)
    end
    if api.diagnostic then
        MsgN('NL_PRIVATE_ADOPTED count=' .. #adopted)
        privateHooks.NLPrivateProbeEvent = {NLPrivateProbe = function() return 'private-ok' end}
    end
    if carrierProbe then
        for event in pairs(privateHooks) do ensureCarrier(event) end
        if api.diagnostic then
            local count = 0
            for _ in pairs(carrierInstalled) do count = count + 1 end
            MsgN('NL_PRIVATE_CARRIERS count=' .. count)
        end
    else
        local originalCall = originalHook.Call
        originalHook.Call = function(event, gm, ...)
            local a, b, c = dispatchPrivate(event, ...)
            if a ~= nil then return a, b, c end
            return originalCall(event, gm, ...)
        end
    end
    if api.diagnostic then
        timer.Simple(2, function()
            MsgN('NL_PRIVATE_HOOK result=' .. tostring(hook.Run('NLPrivateProbeEvent'))
                .. ' public=' .. tostring((hook.GetTable().NLPrivateProbeEvent or {}).NLPrivateProbe ~= nil))
        end)
    end
end
-- Definitions follow their libraries. A class the server already delivered keeps its definition.
local delivered = {}
for _, key in ipairs(keys) do
    local owner, path = key:match('^([^/]+)/(.*)$')
    local name = path:match('^entities/([^/]+)%.lua$') or path:match('^entities/([^/]+)/cl_init%.lua$')
    if name and not normallyLoaded[owner] then
        if scripted_ents and scripted_ents.GetStored and scripted_ents.GetStored(name) then
            delivered[#delivered + 1] = name
        else
            local ent = {Type = 'anim', Base = 'base_anim', ClassName = name}
            if safely(key, {ENT = ent}) and scripted_ents then scripted_ents.Register(ent, name) end
        end
    end
end
-- Only our newly installed loading callbacks are replayed, event by event.
for _, event in ipairs(replayed) do
    for name, fn in pairs(registrations[event]) do
        local entries = privateHookProbe and privateHooks[event] or (hook.GetTable()[event] or {})
        if entries[name] == fn and (type(name) == 'string' or IsValid(name)) then
            local ok, reason
            if type(name) == 'string' then ok, reason = pcall(fn) else ok, reason = pcall(fn, name) end
            if not ok then errors[#errors + 1] = event .. '/' .. tostring(name) .. ': ' .. tostring(reason) end
        end
    end
end
-- The stock Sandbox spawn menu was built before this late verified bootstrap.
-- Run only our tab callbacks in their normal order, then let the server view
-- add them to the already-created Sandbox ToolMenu without replaying its callbacks.
if next(privateHooks.AddToolMenuTabs or {}) or next(privateHooks.AddToolMenuCategories or {}) or
    next(privateHooks.PopulateToolMenu or {}) then
    timer.Simple(0, function()
        local ok, reason = pcall(function()
            if not spawnmenu or type(spawnmenu.GetTools) ~= 'function' then return end
            dispatchPrivate('AddToolMenuTabs')
            dispatchPrivate('AddToolMenuCategories')
            dispatchPrivate('PopulateToolMenu')
            local privateTools = {}
            for index, item in ipairs(spawnmenu.GetTools()) do privateTools[index] = item end
            local function refreshMenu(attempt)
                if type(api.refresh_view) == 'function' then api.refresh_view(privateTools) end
                if attempt < 60 then
                    timer.Simple(0.5, function() refreshMenu(attempt + 1) end)
                end
            end
            refreshMenu(0)
        end)
        if not ok then
            errors[#errors + 1] = 'spawn menu: ' .. tostring(reason)
            MsgN('[NativeLoader RTX client] ' .. errors[#errors])
        end
    end)
end
if api.diagnostic then
    local tabs = 0
    for _ in pairs(privateHooks.AddToolMenuTabs or {}) do tabs = tabs + 1 end
    MsgN('NL_MENU_DIAG loaded=' .. loaded .. ' errors=' .. #errors .. ' private_tabs=' .. tabs
        .. ' reload=' .. tostring(originalConcommand.GetTable and
            originalConcommand.GetTable().spawnmenu_reload ~= nil))
    timer.Simple(1, function()
        local found = false
        local menus = spawnmenu and spawnmenu.GetTools and spawnmenu.GetTools() or {}
        for _, menu in ipairs(menus) do if menu.Name == 'RTX Remix' then found = true end end
        MsgN('NL_MENU_DIAG after_attach=' .. tostring(found) .. ' menu_count=' .. #menus)
    end)
end
-- ADR 0336: the other verified RTX packages whose Lua joined the RTX package's here.
local packages = {}
for i, id in ipairs(type(api.packages) == 'table' and api.packages or {}) do packages[i] = id end
privateGlobal.NATIVELOADER_CLIENT_PAYLOAD = {identity = api.identity, loaded = loaded, errors = errors, multiplayer = true,
    missing_server_channels = missingChannels, suppressed_server_channels = suppressedChannels,
    server_entities = delivered, normally_loaded = normallyLoadedList,
    packages = packages}
for _, reason in ipairs(errors) do MsgN('[NativeLoader RTX client] ' .. reason) end
if type(api.refresh_view) == 'function' then api.refresh_view() end
api.finish(loaded, #errors, 'verified client payload loaded', privateGlobal.NATIVELOADER_CLIENT_PAYLOAD,
    privateGlobal)
