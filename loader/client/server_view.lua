-- Same-CLIENT view for authenticated server-delivered Lua in RTX remote games.
local real = _G
local realCompile = CompileString
local filtered = rawget(real, "__NATIVELOADER_VIEW_FILTER") == true
local privateHookProbe = rawget(real, "__NATIVELOADER_VIEW_PRIVATE_HOOKS") == true
local stockApiProbe = rawget(real, "__NATIVELOADER_VIEW_STOCK_API") == true
local carrierProbe = rawget(real, "__NATIVELOADER_VIEW_CARRIER") == true
local globalSnapshotProbe = rawget(real, "__NATIVELOADER_VIEW_GLOBAL_SNAPSHOT") == true
local reviewedHook = rawget(real, "__NATIVELOADER_VIEW_REVIEWED_HOOK") == true
local cloneNative = rawget(real, "__NATIVELOADER_VIEW_CLONE")
local ownedPathNative = rawget(real, "__NATIVELOADER_VIEW_OWNED")
local ownedWorkshopNative = rawget(real, "__NATIVELOADER_VIEW_WORKSHOP")
local ownedConvarNative = rawget(real, "__NATIVELOADER_VIEW_CONVAR")
local serverLuaNative = rawget(real, "__NATIVELOADER_VIEW_SERVER_LUA")
local includeNative = rawget(real, "__NATIVELOADER_VIEW_INCLUDE")
local diagnostic = rawget(real, "__NATIVELOADER_VIEW_DIAGNOSTIC") == true
rawset(real, "__NATIVELOADER_VIEW_FILTER", nil)
rawset(real, "__NATIVELOADER_VIEW_PRIVATE_HOOKS", nil)
rawset(real, "__NATIVELOADER_VIEW_STOCK_API", nil)
rawset(real, "__NATIVELOADER_VIEW_CARRIER", nil)
rawset(real, "__NATIVELOADER_VIEW_GLOBAL_SNAPSHOT", nil)
rawset(real, "__NATIVELOADER_VIEW_REVIEWED_HOOK", nil)
rawset(real, "__NATIVELOADER_VIEW_CLONE", nil)
rawset(real, "__NATIVELOADER_VIEW_OWNED", nil)
rawset(real, "__NATIVELOADER_VIEW_WORKSHOP", nil)
rawset(real, "__NATIVELOADER_VIEW_CONVAR", nil)
rawset(real, "__NATIVELOADER_VIEW_SERVER_LUA", nil)
rawset(real, "__NATIVELOADER_VIEW_INCLUDE", nil)
rawset(real, "__NATIVELOADER_VIEW_DIAGNOSTIC", nil)
local environment = {}
local function note(message)
    if diagnostic then real.MsgN(message) end
end
local wrappers = {}
local syncServerHooks
local runningDepth = 0
local refreshServerGlobals
environment._G = environment
local function refreshDynamicGamemode()
    for _, name in ipairs({"GM", "GAMEMODE"}) do
        local current = rawget(real, name)
        if rawget(environment, name) ~= current then rawset(environment, name, current) end
    end
end
local function snapshot(value)
    local result = {}
    if type(value) == "table" then
        for key, entry in pairs(value) do result[key] = entry == value and result or entry end
    end
    return result
end
local function copySnapshot(target, source)
    for key, value in pairs(source) do target[key] = value == source and target or value end
end
local stockRender = stockApiProbe and snapshot(real.render)
local stockSurface = stockApiProbe and snapshot(real.surface)
local stockCam = stockApiProbe and snapshot(real.cam)
local stockMesh = stockApiProbe and snapshot(real.mesh)
local stockTimer = carrierProbe and snapshot(real.timer)
local stockHookAdd = carrierProbe and real.hook.Add
local stockHookTable = carrierProbe and snapshot(real.hook)
local stockFile = carrierProbe and snapshot(real.file)
local stockDebug = carrierProbe and snapshot(real.debug)
local stockString = carrierProbe and snapshot(real.string)
local stockJit = carrierProbe and snapshot(real.jit)
local stockJitUtil = carrierProbe and type(real.jit) == "table" and snapshot(real.jit.util)
local stockHookRemove = carrierProbe and real.hook.Remove
local stockHookCall = carrierProbe and real.hook.Call
local stockHookRun = carrierProbe and real.hook.Run
local stockHookGetTable = carrierProbe and real.hook.GetTable
local function sourceOf(value)
    if type(value) ~= "function" then return type(value) end
    local info = real.debug.getinfo(value, "S") or {}
    return tostring(info.source)
end
note("NL_VIEW_INIT_SOURCES hook_add=" .. sourceOf(real.hook and real.hook.Add)
    .. " hook_call=" .. sourceOf(real.hook and real.hook.Call)
    .. " render_quad=" .. sourceOf(real.render and real.render.DrawScreenQuad)
    .. " render_model=" .. sourceOf(real.render and real.render.Model)
    .. " surface_rect=" .. sourceOf(real.surface and real.surface.DrawRect)
    .. " cam_start=" .. sourceOf(real.cam and real.cam.Start3D)
    .. " mesh_end=" .. sourceOf(real.mesh and real.mesh.End))
if not filtered then
    setmetatable(environment, {__index = real, __newindex = real})
else
    local function cloneProbe(fn, upvalue)
        if type(cloneNative) ~= "function" then return "native-clone-unavailable" end
        local ok, bytes = pcall(real.string.dump, fn)
        if not ok then return "dump-failed" end
        local source = real.debug.getinfo(fn, "S").source
        local replacement = {}
        local clone = cloneNative(fn, replacement, source, upvalue)
        if type(clone) ~= "function" then return "load-failed" end
        local first, second = real.debug.getinfo(fn, "S"), real.debug.getinfo(clone, "S")
        return tostring(bytes == real.string.dump(clone)) .. ":" .. tostring(first.source == second.source)
            .. ":" .. tostring(first.what) .. ":" .. tostring(second.what)
            .. ":" .. tostring(clone() == replacement)
    end
    note("NL_CLONE_PROBE hook=" .. cloneProbe(real.hook.GetTable, "Hooks")
        .. " registry=" .. cloneProbe(real.debug.getregistry, "tbl"))
    local ownedWords = {"rtx", "remix", "nativeloader", "native-loader", "mmdhl", "advmat", "nlglass",
        "nlprivatecarrier_", "nlserverviewcarrier_", "nlserverviewsync"}
    local ownedExact = {materialpipeline = true, shaderfixes = true,
        hashcollisionfixer = true, getforcestaticlighting = true,
        setforcestaticlighting = true, nlengineguard = true, nlfsaccel = true}
    local function ownedName(value)
        if type(value) ~= "string" then return false end
        value = value:lower()
        if ownedExact[value] then return true end
        for _, word in ipairs(ownedWords) do
            if value:find(word, 1, true) then return true end
        end
        return false
    end
    local function ownedPath(value, realm)
        if type(value) ~= "string" then return false end
        if type(ownedPathNative) == "function" then return ownedPathNative(value, realm or "GAME") end
        value = value:gsub("\\", "/"):lower()
        return ownedName(value) or value:find("lua/bin/gmsv_nlrtxclient", 1, true) ~= nil
    end
    local function ownedWorkshop(item)
        if type(ownedWorkshopNative) ~= "function" then return false end
        return ownedWorkshopNative(tostring(item)) == true
    end
    local function luaRealm(realm)
        return type(realm) == "string" and realm:upper() == "LUA"
    end
    local function serverVisibleLua(path)
        if type(path) ~= "string" or type(serverLuaNative) ~= "function"
            or type(real.CompileFile) ~= "function" then return false, nil end
        local before = serverLuaNative(path)
        local chunk = real.CompileFile(path, false)
        local after, serverBytes = serverLuaNative(path)
        return type(chunk) == "function" and type(after) == "number"
            and after > before and serverBytes == true, chunk
    end
    local function ownedFunction(value)
        if type(value) ~= "function" then return false end
        local info = real.debug.getinfo(value, "S")
        return info and ownedName(info.source)
    end
    local hookView, fileView, debugView, renderView, stringView, jitView, jitUtilView = {}, {}, {}, {}, {}, {}, {}
    local timerView = {}
    local surfaceView, camView, meshView, cvarsView, utilView, engineView, steamworksView =
        {}, {}, {}, {}, {}, {}, {}
    local viewHooks, registryView, registryMetaView, proxyHooks, proxyConVars, viewConVars
    local panelFactoryView, realPanelFactory
    local visibleGlobalMeta, visibleStringMeta
    local function sanitize(value, seen, remaining)
        if value == real then return environment end
        if value == real.hook then return hookView end
        if value == real.timer then return timerView end
        if value == real.file then return fileView end
        if type(real.util) == "table" and value == real.util then return utilView end
        if type(real.engine) == "table" and value == real.engine then return engineView end
        if type(real.steamworks) == "table" and value == real.steamworks then return steamworksView end
        if value == real.debug then return debugView end
        if value == real.render then return renderView end
        if stockApiProbe and type(real.surface) == "table" and value == real.surface then return surfaceView end
        if stockApiProbe and type(real.cam) == "table" and value == real.cam then return camView end
        if stockApiProbe and type(real.mesh) == "table" and value == real.mesh then return meshView end
        if type(real.cvars) == "table" and value == real.cvars then return cvarsView end
        if value == real.string then return stringView end
        if value == real.jit then return jitView end
        if type(real.jit) == "table" and value == real.jit.util then return jitUtilView end
        if ownedFunction(value) then return nil end
        if type(value) ~= "table" then return value end
        if seen[value] then return seen[value] end
        if remaining.count == 0 then return nil end
        remaining.count = remaining.count - 1
        local copy = {}
        seen[value] = copy
        for key, entry in pairs(value) do
            if not ownedName(key) then copy[key] = sanitize(entry, seen, remaining) end
        end
        return copy
    end
    local function clean(value)
        return sanitize(value, {}, {count = 4096})
    end
    local metaCopies = setmetatable({}, {__mode = "k"})
    local metaClones = setmetatable({}, {__mode = "k"})
    local serverMetas = {}
    local loadedView
    environment.FindMetaTable = function(name)
        if ownedName(name) then return nil end
        if name == "_LOADED" and loadedView then return loadedView end
        local original = real.FindMetaTable(name)
        if type(original) ~= "table" then return original end
        if serverMetas[name] == original then return original end
        if not metaCopies[original] then
            local clone = clean(original)
            local function read(_, key)
                if ownedName(key) then return nil end
                local value = original[key]
                return ownedFunction(value) and nil or value
            end
            local function write(tableValue, key, value)
                rawset(tableValue, key, value)
                if not ownedName(key) and not ownedFunction(original[key]) then
                    rawset(original, key, value)
                end
            end
            wrappers[read], wrappers[write] = true, true
            real.setmetatable(clone, {__index = read, __newindex = write, __metatable = false})
            metaCopies[original], metaClones[clone] = clone, true
        end
        return metaCopies[original]
    end
    environment.RegisterMetaTable = function(name, value)
        local result = real.RegisterMetaTable(name, value)
        if type(name) == "string" and type(value) == "table" then
            serverMetas[name], metaCopies[value] = value, value
        end
        return result
    end
    wrappers[environment.FindMetaTable] = true
    wrappers[environment.RegisterMetaTable] = true
    if carrierProbe then
        copySnapshot(hookView, stockHookTable)
    else
        setmetatable(hookView, {__index = real.hook, __metatable = false})
    end
    local function makeHookView()
        local result = {}
        local source = type(stockHookGetTable) == "function" and stockHookGetTable or real.hook.GetTable
        for event, entries in pairs(source() or {}) do
            if not ownedName(event) then
                local kept = {}
                for id, callback in pairs(entries) do
                    if not ownedName(id) and not ownedFunction(callback) then kept[id] = callback end
                end
                if next(kept) then result[event] = kept end
            end
        end
        return result
    end
    local armedHookEntries = setmetatable({}, {__mode = "k"})
    local hookClone, addClone
    if reviewedHook and carrierProbe then
        -- This reviewed hook library uses an `events` closure, not stock GMod's `Hooks`.
        -- Its public table is already a snapshot, so filter that answer and keep its
        -- real Add/Call order for server callbacks and the engine's dispatch.
        hookView.GetTable = makeHookView
        hookView.Add, hookView.Remove = stockHookAdd, stockHookRemove
        hookView.Call, hookView.Run = stockHookCall, stockHookRun
        wrappers[hookView.GetTable] = true
        if type(stockHookTable.GetULibTable) == "function" then
            hookView.GetULibTable = function(...)
                local result = {}
                for event, groups in pairs(stockHookTable.GetULibTable(...) or {}) do
                    if not ownedName(event) then
                        local kept = {}
                        for priority, entries in pairs(groups) do
                            kept[priority] = {}
                            for id, callback in pairs(entries) do
                                if not ownedName(id) and not ownedFunction(callback) then
                                    kept[priority][id] = callback
                                end
                            end
                        end
                        result[event] = kept
                    end
                end
                return result
            end
            wrappers[hookView.GetULibTable] = true
        end
        if type(stockHookTable.GetPriority) == "function" then
            hookView.GetPriority = function(event, id, ...)
                if ownedName(event) or ownedName(id) then return nil end
                return stockHookTable.GetPriority(event, id, ...)
            end
            wrappers[hookView.GetPriority] = true
        end
        hookClone, addClone = hookView.GetTable, hookView.Add
        note("NL_REVIEWED_HOOK_VIEW active")
    elseif privateHookProbe and carrierProbe then
        viewHooks = makeHookView()
        proxyHooks = {}
        local eventProxies = {}
        setmetatable(proxyHooks, {__index = function(_, event)
            if eventProxies[event] then return eventProxies[event] end
            local proxy = setmetatable({}, {
                __index = function(_, id)
                    local entries = rawget(viewHooks, event)
                    return type(entries) == "table" and rawget(entries, id) or nil
                end,
                __newindex = function(_, id, callback)
                    if callback == nil then real.hook.Remove(event, id)
                    else real.hook.Add(event, id, callback) end
                    local entries = rawget(viewHooks, event)
                    if callback ~= nil and type(entries) ~= "table" then
                        entries = {}
                        rawset(viewHooks, event, entries)
                    end
                    if type(entries) == "table" then
                        rawset(entries, id, callback)
                        if next(entries) == nil then rawset(viewHooks, event, nil) end
                    end
                end,
            })
            eventProxies[event] = proxy
            return proxy
        end})
        local function cloneHook(fn, tableValue)
            local source = real.debug.getinfo(fn, "S").source
            return cloneNative(fn, tableValue, source, "Hooks")
        end
        hookView.GetTable = cloneHook(stockHookGetTable, viewHooks)
        hookView.Add = cloneHook(stockHookAdd, proxyHooks)
        hookView.Remove = cloneHook(stockHookRemove, proxyHooks)
        hookView.Call = cloneHook(stockHookCall, viewHooks)
        local runSource = real.debug.getinfo(stockHookRun, "S").source
        hookView.Run = cloneNative(stockHookRun, {}, runSource, "")
        if type(hookView.Run) == "function" then real.setfenv(hookView.Run, hookView) end
        hookClone, addClone = hookView.GetTable, hookView.Add
        note("NL_CARRIER_VIEW get=" .. tostring(type(hookView.GetTable))
            .. " add=" .. tostring(type(hookView.Add))
            .. " remove=" .. tostring(type(hookView.Remove))
            .. " call=" .. tostring(type(hookView.Call))
            .. " run=" .. tostring(type(hookView.Run)))
    elseif privateHookProbe then
        viewHooks = real.hook.GetTable()
        hookView.GetTable = real.hook.GetTable
        local callSource = real.debug.getinfo(real.hook.Call, "S").source
        local callClone = cloneNative(real.hook.Call, viewHooks, callSource, "Hooks")
        if type(callClone) == "function" then hookView.Call = callClone end
        local runSource = real.debug.getinfo(real.hook.Run, "S").source
        local runClone = cloneNative(real.hook.Run, {}, runSource, "")
        if type(runClone) == "function" then
            real.setfenv(runClone, hookView)
            hookView.Run = runClone
        end
        hookClone, addClone = hookView.GetTable, real.hook.Add
    else
        viewHooks = makeHookView()
        local function armHookEntries(event, entries)
            if type(entries) ~= "table" or armedHookEntries[entries] or getmetatable(entries) ~= nil then return end
            armedHookEntries[entries] = true
            setmetatable(entries, {__newindex = function(list, id, callback)
                if callback == nil then real.hook.Remove(event, id)
                else real.hook.Add(event, id, callback) end
                rawset(list, id, callback)
            end})
        end
        for event, entries in pairs(viewHooks) do armHookEntries(event, entries) end
        setmetatable(viewHooks, {__newindex = function(table, event, entries)
            armHookEntries(event, entries)
            rawset(table, event, entries)
        end})
        local hookSource = real.debug.getinfo(real.hook.GetTable, "S").source
        hookClone = cloneNative(real.hook.GetTable, viewHooks, hookSource, "Hooks")
        hookView.GetTable = type(hookClone) == "function" and hookClone or makeHookView
        if type(hookClone) ~= "function" then wrappers[hookView.GetTable] = true end
        local addSource = real.debug.getinfo(real.hook.Add, "S").source
        addClone = cloneNative(real.hook.Add, viewHooks, addSource, "Hooks")
        if type(addClone) == "function" then hookView.Add = addClone end
        hookView.Remove = function(event, id)
            local result = real.hook.Remove(event, id)
            local entries = rawget(viewHooks, event)
            if type(entries) == "table" then rawset(entries, id, nil) end
            return result
        end
        wrappers[hookView.Remove] = true
    end
    if carrierProbe then
        copySnapshot(fileView, stockFile)
    else
        setmetatable(fileView, {__index = real.file, __metatable = false})
    end
    fileView.Exists = function(path, realm)
        if ownedPath(path, realm) and not (luaRealm(realm) and serverVisibleLua(path)) then return false end
        return real.file.Exists(path, realm)
    end
    fileView.Read = function(path, realm)
        if ownedPath(path, realm or "DATA") then return nil end
        return real.file.Read(path, realm)
    end
    fileView.Open = function(path, mode, realm)
        if ownedPath(path, realm) then return nil end
        return real.file.Open(path, mode, realm)
    end
    fileView.Size = function(path, realm)
        if ownedPath(path, realm) then return -1 end
        return real.file.Size(path, realm)
    end
    fileView.Time = function(path, realm)
        if ownedPath(path, realm) then return 0 end
        return real.file.Time(path, realm)
    end
    fileView.IsDir = function(path, realm)
        if ownedPath(path, realm) then return false end
        return real.file.IsDir(path, realm)
    end
    for _, name in ipairs({"Append", "CreateDir", "Delete", "Write"}) do
        if type(real.file[name]) == "function" then
            local method = name
            fileView[name] = function(path, ...)
                if ownedPath(path, "DATA") then return false end
                return real.file[method](path, ...)
            end
        end
    end
    fileView.Rename = function(first, second)
        if ownedPath(first, "DATA") or ownedPath(second, "DATA") then return false end
        return real.file.Rename(first, second)
    end
    fileView.Find = function(pattern, realm, sorting)
        if ownedPath(pattern, realm) and not luaRealm(realm) then return {}, {} end
        local files, folders = real.file.Find(pattern, realm, sorting)
        local function keep(source)
            local result = {}
            for _, name in ipairs(source or {}) do
                local candidate = pattern:gsub("[^/]*$", "") .. name
                local hidden = ownedPath(name, realm) or ownedPath(candidate, realm)
                if not hidden or (luaRealm(realm) and serverVisibleLua(candidate)) then
                    result[#result + 1] = name
                end
            end
            return result
        end
        return keep(files), keep(folders)
    end
    for _, fn in pairs(fileView) do
        if type(fn) == "function" then wrappers[fn] = true end
    end
    environment.CompileFile = function(path)
        local chunk
        if ownedPath(path, "LUA") then
            local allowed
            allowed, chunk = serverVisibleLua(path)
            if not allowed then return nil end
        else
            chunk = real.CompileFile(path, false)
        end
        if type(chunk) == "function" then real.setfenv(chunk, environment) end
        return chunk
    end
    environment.include = assert(includeNative, "native server include is unavailable")
    wrappers[environment.CompileFile] = true
    wrappers[environment.include] = true
    if type(real.util) == "table" then
        copySnapshot(utilView, real.util)
        if type(real.util.IsBinaryModuleInstalled) == "function" then
            local stockBinary = real.util.IsBinaryModuleInstalled
            local source = real.debug.getinfo(stockBinary, "S").source
            local clone = cloneNative(stockBinary, {}, source, "")
            if type(clone) == "function" then
                real.setfenv(clone, environment)
                utilView.IsBinaryModuleInstalled = clone
            end
            note("NL_BINARY_CLONE active=" .. tostring(type(clone) == "function"))
        end
        environment.util = utilView
    end
    if type(real.engine) == "table" then
        copySnapshot(engineView, real.engine)
        if type(real.engine.GetAddons) == "function" then
            engineView.GetAddons = function(...)
                local addons = real.engine.GetAddons(...)
                if type(addons) ~= "table" then return addons end
                local visible = {}
                for _, addon in ipairs(addons) do
                    if type(addon) ~= "table" or not ownedWorkshop(addon.wsid or "") then
                        visible[#visible + 1] = addon
                    end
                end
                return visible
            end
            wrappers[engineView.GetAddons] = true
        end
        environment.engine = engineView
    end
    if type(real.steamworks) == "table" then
        copySnapshot(steamworksView, real.steamworks)
        if type(real.steamworks.IsSubscribed) == "function" then
            steamworksView.IsSubscribed = function(item)
                if ownedWorkshop(item) then return false end
                return real.steamworks.IsSubscribed(item)
            end
            wrappers[steamworksView.IsSubscribed] = true
        end
        if type(real.steamworks.ShouldMountAddon) == "function" then
            steamworksView.ShouldMountAddon = function(item)
                if ownedWorkshop(item) then
                    return real.steamworks.ShouldMountAddon("999999999999999")
                end
                return real.steamworks.ShouldMountAddon(item)
            end
            wrappers[steamworksView.ShouldMountAddon] = true
        end
        if type(real.steamworks.FileInfo) == "function" then
            steamworksView.FileInfo = function(item, callback, extraInfo)
                if not ownedWorkshop(item) or type(callback) ~= "function" then
                    return real.steamworks.FileInfo(item, callback, extraInfo)
                end
                return real.steamworks.FileInfo(item, function(data, ...)
                    if type(data) ~= "table" then return callback(data, ...) end
                    local visible = {}
                    for key, value in pairs(data) do visible[key] = value end
                    visible.installed = false
                    visible.disabled = false
                    return callback(visible, ...)
                end, extraInfo)
            end
            wrappers[steamworksView.FileInfo] = true
        end
        environment.steamworks = steamworksView
    end
    if stockApiProbe then
        copySnapshot(renderView, stockRender)
        copySnapshot(surfaceView, stockSurface)
        copySnapshot(camView, stockCam)
        copySnapshot(meshView, stockMesh)
        environment.surface, environment.cam, environment.mesh = surfaceView, camView, meshView
    else
        setmetatable(renderView, {__index = real.render, __metatable = false})
    end
    local dxLevel = function(...) return real.render.GetDXLevel(...) end
    renderView.GetDXLevel = dxLevel
    renderView.SupportsPixelShaders_2_0 = function() return true end
    renderView.SupportsPixelShaders_1_4 = function() return true end
    renderView.SupportsVertexShaders_2_0 = function() return true end
    wrappers[dxLevel] = true
    wrappers[renderView.SupportsPixelShaders_2_0] = true
    wrappers[renderView.SupportsPixelShaders_1_4] = true
    wrappers[renderView.SupportsVertexShaders_2_0] = true
    if carrierProbe then
        copySnapshot(debugView, stockDebug)
    else
        setmetatable(debugView, {__index = real.debug, __metatable = false})
    end
    debugView.getinfo = function(target, options)
        if wrappers[target] then return {what = "C", source = "=[C]", short_src = "[C]"} end
        return real.debug.getinfo(target, options)
    end
    wrappers[debugView.getinfo] = true
    debugView.getmetatable = function(value)
        if value == registryView then return registryMetaView end
        if metaClones[value] then return nil end
        if value == environment then return visibleGlobalMeta end
        if value == stringView then return visibleStringMeta end
        if value == panelFactoryView then return nil end
        if value == hookView or value == fileView or value == utilView or value == engineView
            or value == steamworksView or value == debugView
            or value == renderView or value == surfaceView or value == camView or value == meshView
            or value == cvarsView or value == jitView or value == jitUtilView
            or value == viewHooks or armedHookEntries[value] then return nil end
        return clean(real.debug.getmetatable(value))
    end
    wrappers[debugView.getmetatable] = true
    registryView = clean(real.debug.getregistry())
    local stockRegistryMeta = real.debug.getmetatable(real.debug.getregistry())
    if type(registryView) == "table" and type(stockRegistryMeta) == "table" then
        registryMetaView = {}
        for key, value in pairs(stockRegistryMeta) do registryMetaView[key] = value end
        for _, key in ipairs({"__index", "__newindex"}) do
            local original = stockRegistryMeta[key]
            if type(original) == "function" then
                local source = real.debug.getinfo(original, "S").source
                local clone = cloneNative(original, {}, source, "")
                if type(clone) == "function" then
                    real.setfenv(clone, environment)
                    registryMetaView[key] = clone
                end
            end
        end
        setmetatable(registryView, registryMetaView)
    end
    local registrySource = real.debug.getinfo(real.debug.getregistry, "S").source
    local registryClone = cloneNative(real.debug.getregistry, registryView, registrySource, "tbl")
    debugView.getregistry = type(registryClone) == "function" and registryClone or function()
        local registry = clean(real.debug.getregistry())
        if type(registry) == "table" and type(registry._LOADED) == "table" then
            registry._LOADED._G = environment
        end
        return registry
    end
    debugView.getupvalue = function(fn, index)
        if wrappers[fn] then return nil end
        local name, value = real.debug.getupvalue(fn, index)
        if ownedName(name) or ownedFunction(value) then return nil end
        if name == "PanelFactory" and type(value) == "table"
            and type(real.vgui) == "table" and fn == real.vgui.GetControlTable then
            if realPanelFactory ~= value then
                realPanelFactory = value
                panelFactoryView = {}
                for className, definition in pairs(value) do
                    if not ownedName(className) then panelFactoryView[className] = clean(definition) end
                end
                real.setmetatable(panelFactoryView, {
                    __index = function(_, className)
                        if ownedName(className) then return nil end
                        return clean(realPanelFactory[className])
                    end,
                    __newindex = function(tableValue, className, definition)
                        rawset(tableValue, className, definition)
                        if not ownedName(className) then rawset(realPanelFactory, className, definition) end
                    end,
                    __metatable = false,
                })
            end
            return name, panelFactoryView
        end
        if proxyHooks and value == proxyHooks then return name, viewHooks end
        if proxyConVars and value == proxyConVars then return name, viewConVars end
        if value == viewHooks or value == registryView then return name, value end
        return name, clean(value)
    end
    if type(registryClone) ~= "function" then wrappers[debugView.getregistry] = true end
    wrappers[debugView.getupvalue] = true
    note("NL_CLONE_ACTIVE hook=" .. tostring(type(hookClone) == "function")
        .. " add=" .. tostring(type(addClone) == "function")
        .. " registry=" .. tostring(type(registryClone) == "function")
        .. " private=" .. tostring(privateHookProbe))
    environment.getfenv = function(target)
        local value = real.getfenv(target)
        return value == environment and environment or clean(value)
    end
    wrappers[environment.getfenv] = true
    debugView.getfenv = environment.getfenv
    if carrierProbe then
        copySnapshot(stringView, stockString)
        real.setmetatable(stringView, {__newindex = function(tableValue, key, value)
            rawset(tableValue, key, value)
            rawset(real.string, key, value)
        end, __metatable = false})
    else
        setmetatable(stringView, {__index = real.string, __metatable = false})
    end
    stringView.dump = function(fn, ...)
        if wrappers[fn] then error("unable to dump given function", 2) end
        return real.string.dump(fn, ...)
    end
    wrappers[stringView.dump] = true
    if type(real.jit) == "table" then
        if carrierProbe then
            copySnapshot(jitView, stockJit)
        else
            setmetatable(jitView, {__index = real.jit, __metatable = false})
        end
        if type(real.jit.util) == "table" then
            if carrierProbe then
                copySnapshot(jitUtilView, stockJitUtil)
            else
                setmetatable(jitUtilView, {__index = real.jit.util, __metatable = false})
            end
            jitUtilView.funcinfo = function(fn, ...)
                if wrappers[fn] then return {source = "=[C]", loc = "[C]", upvalues = 0} end
                return real.jit.util.funcinfo(fn, ...)
            end
            jitUtilView.funcbc = function(fn, ...)
                if wrappers[fn] then return nil end
                return real.jit.util.funcbc(fn, ...)
            end
            wrappers[jitUtilView.funcinfo] = true
            wrappers[jitUtilView.funcbc] = true
            jitView.util = jitUtilView
        end
        environment.jit = jitView
    end
    if carrierProbe and type(stockTimer) == "table" then
        copySnapshot(timerView, stockTimer)
        if type(stockTimer.GetTable) == "function" then
            timerView.GetTable = function(...)
                local current = stockTimer.GetTable(...)
                if type(current) ~= "table" then return current end
                local visible = {}
                for name, entry in pairs(current) do
                    if not ownedName(name) then visible[name] = clean(entry) end
                end
                return visible
            end
            wrappers[timerView.GetTable] = true
        end
        environment.timer = timerView
    end
    environment.hook = hookView
    environment.file = fileView
    environment.debug = debugView
    environment.render = renderView
    environment.string = stringView
    if type(real.package) == "table" then
        environment.package = clean(real.package)
        if type(environment.package) == "table" and type(environment.package.loaded) == "table"
            and type(registryView) == "table" then
            loadedView = environment.package.loaded
            loadedView._G = environment
            rawset(registryView, "_LOADED", loadedView)
            if type(real.package.loaded) == "table" then metaCopies[real.package.loaded] = loadedView end
        end
        environment.package.seeall = function(moduleTable)
            local meta = real.getmetatable(moduleTable)
            if meta == nil then meta = {} real.setmetatable(moduleTable, meta) end
            meta.__index = environment
        end
        wrappers[environment.package.seeall] = true
    end
    if type(real._MODULES) == "table" then environment._MODULES = clean(real._MODULES) end
    local function isOwnedConvar(name)
        return type(ownedConvarNative) == "function" and ownedConvarNative(name) == true
    end
    environment.GetConVar_Internal = function(name)
        if isOwnedConvar(name) then return nil end
        return real.GetConVar_Internal(name)
    end
    environment.ConVarExists = function(name)
        if isOwnedConvar(name) then return false end
        return real.ConVarExists(name)
    end
    wrappers[environment.GetConVar_Internal] = true
    wrappers[environment.ConVarExists] = true
    local function stockConvarClone(fn, replacement, upvalue)
        if type(fn) ~= "function" then return nil end
        local source = real.debug.getinfo(fn, "S").source
        local clone = cloneNative(fn, replacement, source, upvalue)
        if type(clone) == "function" then real.setfenv(clone, environment) end
        return clone
    end
    environment.GetConVar = stockConvarClone(real.GetConVar, {}, "ConVarCache")
    environment.GetConVarNumber = stockConvarClone(real.GetConVarNumber, {}, "")
    environment.GetConVarString = stockConvarClone(real.GetConVarString, {}, "")
    if type(real.cvars) == "table" and type(real.cvars.GetConVarCallbacks) == "function" then
        local realConVars
        for index = 1, 32 do
            local name, value = real.debug.getupvalue(real.cvars.GetConVarCallbacks, index)
            if name == nil then break end
            if name == "ConVars" and type(value) == "table" then realConVars = value break end
        end
        if type(realConVars) == "table" then
            local localConVars = {}
            viewConVars = {}
            for name, callbacks in pairs(realConVars) do
                if not isOwnedConvar(name) then viewConVars[name] = callbacks end
            end
            proxyConVars = setmetatable({}, {
                __index = function(_, name)
                    if isOwnedConvar(name) then return localConVars[name] end
                    return realConVars[name]
                end,
                __newindex = function(_, name, callbacks)
                    if isOwnedConvar(name) then localConVars[name] = callbacks
                    else realConVars[name] = callbacks end
                    viewConVars[name] = callbacks
                end,
            })
            copySnapshot(cvarsView, real.cvars)
            cvarsView.GetConVarCallbacks = stockConvarClone(real.cvars.GetConVarCallbacks,
                proxyConVars, "ConVars")
            for _, name in ipairs({"OnConVarChanged", "AddChangeCallback", "RemoveChangeCallback"}) do
                cvarsView[name] = stockConvarClone(real.cvars[name], {}, "")
                if type(cvarsView[name]) == "function" then real.setfenv(cvarsView[name], cvarsView) end
            end
            for _, name in ipairs({"String", "Number", "Bool"}) do
                cvarsView[name] = stockConvarClone(real.cvars[name], environment.GetConVar, "GetConVar")
                if type(cvarsView[name]) == "function" then real.setfenv(cvarsView[name], cvarsView) end
            end
            environment.cvars = cvarsView
        end
    end
    note("NL_CONVAR_VIEW get=" .. tostring(type(environment.GetConVar))
        .. " number=" .. tostring(type(environment.GetConVarNumber))
        .. " string=" .. tostring(type(environment.GetConVarString))
        .. " callbacks=" .. tostring(type(cvarsView.GetConVarCallbacks)))
    environment.require = function(name)
        if type(name) == "string" and name:match("^[%w_]+$") then
            for _, prefix in ipairs({"gmcl_", "gmsv_"}) do
                if ownedPath("lua/bin/" .. prefix .. name .. "_win64.dll", "GAME") then
                    error("Module not found!", 2)
                end
            end
        end
        return real.require(name)
    end
    wrappers[environment.require] = true
    environment.getmetatable = function(value)
        if metaClones[value] then return nil end
        if value == environment then return visibleGlobalMeta end
        if value == stringView then return visibleStringMeta end
        if value == panelFactoryView then return nil end
        return real.getmetatable(value)
    end
    wrappers[environment.getmetatable] = true
    environment.setmetatable = function(value, meta)
        if value == environment then
            if meta ~= nil and type(meta) ~= "table" then error("bad argument #2 to 'setmetatable'", 2) end
            visibleGlobalMeta = meta
            return value
        end
        if value == stringView then
            if meta ~= nil and type(meta) ~= "table" then error("bad argument #2 to 'setmetatable'", 2) end
            visibleStringMeta = meta
            return value
        end
        return real.setmetatable(value, meta)
    end
    wrappers[environment.setmetatable] = true
    if globalSnapshotProbe then
        local copied = 0
        local dynamicGlobals = {GM = true, GAMEMODE = true}
        local sharedTables = {net = true,
            concommand = true, gmod = true, game = true, engine = true,
            vgui = true}
        if reviewedHook then
            -- The reviewed hook library keys its priorities by these table identities.
            -- Their single numeric element is server-owned; a copy breaks hook.Add.
            for _, name in ipairs({"PRE_HOOK", "PRE_HOOK_RETURN", "NORMAL_HOOK",
                                   "POST_HOOK_RETURN", "POST_HOOK"}) do
                local sentinel = rawget(real, name)
                local single = type(sentinel) == "table" and type(rawget(sentinel, 1)) == "number"
                if single then
                    for key in pairs(sentinel) do
                        if key ~= 1 then single = false break end
                    end
                end
                if single then sharedTables[name] = true end
            end
        end
        for key, value in pairs(real) do
            if type(key) == "string" and not dynamicGlobals[key] and not ownedName(key)
                and rawget(environment, key) == nil then
                local visible = sharedTables[key] and value or clean(value)
                if visible ~= nil then
                    rawset(environment, key, visible)
                    copied = copied + 1
                end
            end
        end
        rawset(environment, "_G", environment)
        note("NL_GLOBAL_SNAPSHOT copied=" .. copied)
        refreshServerGlobals = function()
            local added = 0
            for key, value in pairs(real) do
                if type(key) == "string" and not dynamicGlobals[key] and not ownedName(key)
                    and rawget(environment, key) == nil then
                    local visible = sharedTables[key] and value or clean(value)
                    if visible ~= nil then
                        rawset(environment, key, visible)
                        added = added + 1
                    end
                end
            end
            if type(panelFactoryView) == "table" and type(realPanelFactory) == "table" then
                local panels = 0
                for className, definition in pairs(realPanelFactory) do
                    if not ownedName(className) and rawget(panelFactoryView, className) == nil then
                        rawset(panelFactoryView, className, clean(definition))
                        panels = panels + 1
                    end
                end
                if panels > 0 then note("NL_PANEL_REFRESH added=" .. panels) end
            end
            note("NL_VIEW_REFRESH copied=" .. added)
        end
    end
    environment.module = function(name, ...)
        if type(name) ~= "string" or name == "" then
            error("bad argument #1 to 'module' (string expected)", 2)
        end
        local current = environment
        for part in name:gmatch("[^%.]+") do
            local child = rawget(current, part)
            if type(child) ~= "table" then
                child = {}
                rawset(current, part, child)
            end
            current = child
        end
        current._M = current
        current._NAME = name
        current._PACKAGE = name:match("^(.*%.)") or ""
        if type(environment.package) == "table" and type(environment.package.loaded) == "table" then
            environment.package.loaded[name] = current
        end
        real.setfenv(2, current)
        for index = 1, select("#", ...) do
            local option = select(index, ...)
            option(current)
        end
    end
    wrappers[environment.module] = true
    setmetatable(environment, {__index = function(_, key)
        local visibleIndex = type(visibleGlobalMeta) == "table" and visibleGlobalMeta.__index
        if type(visibleIndex) == "function" then
            local value = visibleIndex(environment, key)
            if value ~= nil then return clean(value) end
        elseif type(visibleIndex) == "table" and visibleIndex[key] ~= nil then
            return clean(visibleIndex[key])
        end
        if ownedName(key) then return nil end
        return real[key]
    end, __newindex = function(_, key, value)
        local visibleNewIndex = type(visibleGlobalMeta) == "table" and visibleGlobalMeta.__newindex
        if type(visibleNewIndex) == "function" then
            visibleNewIndex(environment, key, value)
        elseif type(visibleNewIndex) == "table" then
            visibleNewIndex[key] = value
        else
            rawset(environment, key, value)
        end
        if rawget(environment, key) == value and not ownedName(key) then rawset(real, key, value) end
    end, __metatable = false})
    if carrierProbe then
        local stockCall = hookView.Call
        local installed, syncInstalled = {}, false
        syncServerHooks = function()
            refreshDynamicGamemode()
            local library = rawget(environment, "hook")
            if type(library) ~= "table" or type(library.Call) ~= "function"
                or library.Call == stockCall or type(library.GetTable) ~= "function" then return end
            local ok, hooks = pcall(library.GetTable)
            if not ok or type(hooks) ~= "table" then return end
            local added = 0
            for event, entries in pairs(hooks) do
                if type(event) == "string" and type(entries) == "table" and not installed[event] then
                    installed[event] = true
                    local eventName = event
                    real.hook.Add(eventName, "NLServerViewCarrier_" .. eventName, function(...)
                        local current = rawget(environment, "hook")
                        if type(current) == "table" and type(current.Call) == "function" then
                            return current.Call(eventName, nil, ...)
                        end
                    end)
                    added = added + 1
                end
            end
            if not syncInstalled then
                syncInstalled = true
                real.hook.Add("Think", "NLServerViewSync", function() syncServerHooks() end)
            end
            if added > 0 then note("NL_SERVER_BRIDGE added=" .. added) end
        end
    end
end

local function compile(source, identifier, handleError)
    local chunk = realCompile(source, identifier, handleError)
    if type(chunk) == "function" then setfenv(chunk, environment) end
    return chunk
end

environment.CompileString = compile
environment.RunString = function(source, identifier, handleError)
    local chunk = compile(source, identifier or "RunString(Ex)", handleError)
    if type(chunk) == "function" then return chunk() end
    return chunk
end
if filtered then
    wrappers[environment.CompileString] = true
    wrappers[environment.RunString] = true
end

local function syncOwnedToolMenu(source)
    local targetApi = rawget(environment, "spawnmenu")
    note("NL_MENU_SYNC context source=" .. type(source) .. " target=" .. type(targetApi)
        .. " get=" .. type(type(targetApi) == "table" and targetApi.GetTools)
        .. " add=" .. type(type(targetApi) == "table" and targetApi.AddToolTab))
    if type(source) ~= "table" or type(targetApi) ~= "table" or
        type(targetApi.GetTools) ~= "function" or
        type(targetApi.AddToolTab) ~= "function" or type(targetApi.GetToolMenu) ~= "function" then return end
    local target = targetApi.GetTools()
    note("NL_MENU_SYNC tables source=" .. #source .. " target=" ..
        (type(target) == "table" and #target or -1) .. " same=" .. tostring(source == target))
    if type(target) ~= "table" then return end
    local changed = 0
    for _, tab in ipairs(source) do
        if type(tab) == "table" and type(tab.Name) == "string" then
            local found = false
            for _, current in ipairs(target) do
                if type(current) == "table" and current.Name == tab.Name then found = true break end
            end
            if not found then
                targetApi.AddToolTab(tab.Name, tab.Label, tab.Icon)
                changed = changed + 1
            end
            local items = targetApi.GetToolMenu(tab.Name)
            if type(items) == "table" and type(tab.Items) == "table" then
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
    local spawn = rawget(environment, "g_SpawnMenu")
    local menu = real.IsValid(spawn) and spawn:GetToolMenu()
    local divider = real.IsValid(spawn) and spawn.HorizontalDivider
    if not real.IsValid(menu) or not real.IsValid(divider) then return end
    local panelCount = 0
    for _ in pairs(type(menu.ToolPanels) == "table" and menu.ToolPanels or {}) do
        panelCount = panelCount + 1
    end
    if changed == 0 and panelCount == #target then return end
    local replacement = real.vgui.Create("ToolMenu", divider)
    if not real.IsValid(replacement) then return end
    spawn.ToolMenu = replacement
    divider:SetRight(replacement)
    menu:Remove()
    spawn:InvalidateLayout()
    note("NL_MENU_SYNC changed=" .. changed .. " tabs=" .. #target .. " panels=" .. panelCount)
end

local function refresh(privateTools)
    refreshDynamicGamemode()
    if refreshServerGlobals then refreshServerGlobals() end
    local ok, reason = pcall(syncOwnedToolMenu, privateTools)
    if not ok then note("NL_MENU_SYNC failed=" .. tostring(reason)) end
end

local function run(source, identifier)
    refreshDynamicGamemode()
    local chunk = compile(source, identifier, false)
    if type(chunk) ~= "function" then return false, tostring(chunk) end
    local function pack(...) return {n = select("#", ...), ...} end
    runningDepth = runningDepth + 1
    local result = pack(pcall(chunk))
    runningDepth = runningDepth - 1
    if runningDepth == 0 and syncServerHooks then
        local synced, reason = pcall(syncServerHooks)
        if not synced then note("NL_SERVER_BRIDGE error=" .. tostring(reason)) end
    end
    if not result[1] then return false, tostring(result[2]) end
    return true, unpack(result, 2, result.n)
end

return run, refresh, environment
