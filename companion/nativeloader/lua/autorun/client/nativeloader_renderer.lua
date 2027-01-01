-- One local switch for the lifetime of this game process. An ordinary Remix start still selects RTX.
-- RasterV1 reads the renderer that submitted the last frame, separately from a pending request.
if NativeLoaderRTXStart and not NativeLoaderRTXStart() then return end
if not nlengineguard or type(nlengineguard.RasterV1) ~= "function" then return end
local ID = "nativeloader_renderer"
local leaving

-- A remaster's PreRender can immediately undo Source's sky and visibility
-- settings. Match the active hook to its owner, not an arbitrary table left
-- over from a previous map. The older Backrooms script has no stock mode.
local function findRemaster()
    if not hook.GetTable then return end
    -- For a map's first seconds the load accelerator measures the callbacks: its function stands in the place of each.
    local guard = NativeLoaderRenderGuard
    local measured = guard and guard.timed or {}
    for id, callback in pairs(hook.GetTable().PreRender or {}) do
        local name = type(id) == "string" and id:match("^([A-Z0-9]+RTX)_EngineSettings$")
        local map = name and name ~= "BRRTX" and rawget(_G, name)
        callback = measured[callback] or callback
        if type(map) == "table" and type(callback) == "function" and rawget(map, "ApplyEngineSettings") == callback
            and type(rawget(map, "RestoreEngineSettings")) == "function" and type(rawget(map, "scopedSaved")) == "table"
            and not map.stock and (not map.map or map.map == game.GetMap())
            and (name ~= "AGRTX" or game.GetMap() == "gm_csgoagency") then
            return name, map
        end
    end
end
local function run(state, name, on)
    local call = rawget(state.owner, name)
    if type(call) ~= "function" then return end
    local ok, problem = pcall(call, on)
    if not ok then MsgN("[nativeloader] " .. state.name .. "." .. name .. " at the switch: " .. tostring(problem)) end
end
local DRAWS = "PreDrawTranslucentRenderables"
local function suspendMap()
    local name, map = findRemaster()
    if not map then return end
    local state = { name = name, owner = map, stock = map.stock, timers = {}, draws = {} }
    map.stock = true
    -- For its first minutes a remaster applies its settings and hides its glow sprites again and again. The timers of
    -- Construct and Flatgrass ignore stock mode and would bind their textures to the native materials in the middle of a
    -- Source visit.
    for _, task in ipairs({ name .. "_Settings", name .. "_Sprites" }) do
        if (timer.TimeLeft(task) or 0) > 0 then
            -- Pause can change the timer without returning true.
            -- A negative remaining time is the engine's acknowledgement.
            timer.Pause(task)
            if (timer.TimeLeft(task) or 0) < 0 then state.timers[#state.timers + 1] = task end
        end
    end
    -- What it draws itself is there for Remix. Not all of it knows stock mode: its mirrors are grey boards in Source.
    for id, draw in pairs(hook.GetTable()[DRAWS] or {}) do
        if type(id) == "string" and id:sub(1, #name + 1) == name .. "_" then state.draws[id] = draw end
    end
    for id in pairs(state.draws) do hook.Remove(DRAWS, id) end
    run(state, "HideSprites", false)
    return state
end

-- What a remaster leaves out or takes back in stock mode, by the names of the functions of its own start, and in their
-- order. Its textures and hidden faces need none of this: the render guard writes them again.
local RESUME = { "HideSprites", "ApplySettings", "UpdateCity", "StripDetails", "OpaqueMaterials", "SyncTagCategories" }
local function resumeMap(state)
    if not state or rawget(_G, state.name) ~= state.owner then return end
    local map = state.owner
    local owned = map.stock == true
    if owned then map.stock = state.stock end
    if leaving then return end
    for _, task in ipairs(state.timers) do
        if (timer.TimeLeft(task) or 0) < 0 then timer.UnPause(task) end
    end
    local draws = hook.GetTable()[DRAWS] or {}
    for id, draw in pairs(state.draws) do
        if not draws[id] then hook.Add(DRAWS, id, draw) end
    end
    -- Only after the fixed materials are back and before the first traced frame. Never
    -- modify world materials while disconnecting.
    if not (owned and map.started) then return end
    for _, name in ipairs(RESUME) do run(state, name, true) end
    -- The RTX fixes go through all materials again from now on, some at each frame, and give a solid colour a texture of
    -- their own. A remaster that has a better one puts it back every two seconds at first and every thirty later. After a
    -- switch it does so ten times a second for a while, at the end of a frame: asking for a material waits for the game's
    -- render thread, which has nothing left to do then.
    if type(rawget(map, "KeepMapTextures")) ~= "function" then return end
    local ends, due = CurTime() + 10, 0
    hook.Add("PostRender", ID, function()
        local now = CurTime()
        if now < due then return end
        due = now + 0.1
        if now > ends or map.stock or rawget(_G, state.name) ~= map then hook.Remove("PostRender", ID) return end
        run(state, "KeepMapTextures", true)
    end)
end

-- A guest keeps the host's controller (ADR 0643). The guest's own map pack may have replaced
-- ApplyEngineSettings in the same table but registered it on a private hook. Only this copy can
-- match that hook. Follow the active controller's events without starting a second controller.
-- findRemaster skips a pack the host already suspended.
if NATIVELOADER_VERIFIED_MULTIPLAYER and NativeLoaderRenderer then
    local paused
    hook.Add("NativeLoaderRendererChanged", ID .. "_guest_map", function(traced)
        if traced then
            resumeMap(paused)
            paused = nil
        elseif not paused then
            paused = suspendMap()
        end
    end)
    hook.Add("ShutDown", ID .. "_guest_map", function()
        leaving = true
        resumeMap(paused)
        paused = nil
    end)
    return
end

local control = nlengineguard.RasterV1
local shaders = nlengineguard.SourceShadersV1
local profile = nlengineguard.SourceProfileV1
local enabled = CreateClientConVar("nativeloader_rtx", "1", false, false,
    "Use RTX path tracing this session. 0 draws the map with Source lighting.", 0, 1)
-- Source removes Lua convars at a change of level. Read the process choice, then wait for this
-- map to finish initialising before applying it to a fresh set of lighting and visibility settings.
local startSource = select(7, control()) == true and not NLVR
if startSource then enabled:SetBool(false) end
local ready, saved, enterFrame, shadowsAt, shadowsFrame, resumeAt, resumeFrame, returning
local nextCheck, changedAt, dirty = 0, 0, false
-- The choice this controller is carrying out (true is Source), whether somebody changed it on this map, when the last
-- such change began and when it was complete. `before`: the same of the change before it.
local accepted, asked, begun, finished = startSource, false, 0, nil
local before = { asked = false, begun = 0 }
local intent = shaders and not NLVR and nlengineguard.RendererIntentV1
if type(intent) ~= "function" then intent = nil end
-- Initial observation can run before this file finishes loading. Keep the
-- native reply in table fields throughout the controller's lifetime.
local reply = {}
local pending, reflecting, firstTrace
local stalled, stalledAt, stalledFrame, replayFailed

-- With RTX on nothing runs from frame to frame. A change of a setting wakes the poll, and it goes away again once the
-- traced view has settled. The change can come from another Think hook, so a timer adds the poll.
local update
local awake = false
local function wake()
    if awake or leaving then return end
    awake = true
    timer.Simple(0, function() if awake and not leaving then hook.Add("Think", ID, update) end end)
end
local function sleep()
    awake = false
    hook.Remove("Think", ID)
end
-- The checkbox in Remix never changes a renderer itself. A new ticket selects an absolute
-- cvar value on this thread. Reflecting that choice must not publish it as a second click.
local function reflect(source)
    if enabled:GetBool() ~= source then return end
    reflecting = true
    enabled:SetBool(not source)
    reflecting = false
end
local function observe(number, want, state, good, scene)
    if not number or state == "offline" then
        intent, pending = nil, false
        return
    end
    pending, reply.effective, reply.submitted = state == "pending", good, scene
    if number == reply.ticket then
        if firstTrace and scene and pending then wake() end
        return
    end
    reply.ticket, stalled, reply.failure, firstTrace = number, nil, nil, nil
    reflect(want)
    if pending then wake() end
end
local function schedule()
    if intent and not reflecting and not leaving then observe(intent("choose", not enabled:GetBool())) end
    changedAt = RealTime() + 0.12
    nextCheck = 0
    wake()
end
cvars.AddChangeCallback("nativeloader_rtx", schedule, ID)
-- Other Lua can reach RasterV1 as well. Take back a view nobody asked this controller for.
timer.Create(ID, 1, 0, function()
    if awake or leaving then return end
    if intent then observe(intent()) end
    local active, requested = control()
    if active or requested then wake() end
end)

-- Keep the D3D device, HDR and the map's lightmaps. Only the confirmed DX9 path needs the
-- reflection cameras. Clear the traced water replacements before the native material reload.
-- The game refuses r_waterforceexpensive, r_worldlights, mat_antialias and mat_aaquality to client Lua: Source uses the
-- player's own Water detail, and the menu script (nativeloader/menu/renderer.lua) looks after the other three.
-- For a change of r_radiosity the engine computes the light of all props again, which takes a second on a map with
-- thousands. The engine guard changes it within the reload, where that costs nothing; `late` is for when it could not.
local settings = {
    { "r_3dsky", "1" }, { "r_novis", "0" }, { "r_frustumcullworld", "1" }, { "r_occlusion", "1" },
    { "r_entityclips", "1" }, { "r_radiosity", "4", late = shaders ~= nil }, { "r_lightinterp", "5" },
    { "rtx_patch_forcenovis", "0" }, { "rtx_patch_vis_pas", "0" }, { "rtx_patch_frustumcull_engine", "0" },
    { "rtx_patch_frustumcull_client", "0" }, { "rtx_patch_cullnode", "0" },
    { "rtx_patch_brush_backfaces", "0" }, { "rtx_patch_world_backfaces1", "0" },
    { "rtx_patch_world_backfaces2", "0" }, { "rtx_patch_skip_world_draw", "0" },
}
if shaders then
    settings[#settings+1] = { "r_WaterDrawReflection", "1" }
    settings[#settings+1] = { "r_WaterDrawRefraction", "1" }
    settings[#settings+1] = { "r_drawmodeldecals", "1" }
    settings[#settings+1] = { "mat_disable_bloom", "0" }
    settings[#settings+1] = { "mat_softwareskin", "0" }
    settings[#settings+1] = { "r_dynamiclighting", "1" } -- lightmaps follow moving and flickering lights
    -- None of mat_specular, mat_bumpmap, mat_reducefillrate, mat_softwarelighting and r_flashlightdepthtexture: for a
    -- change of one of them the game reads all its materials once more.
end
local function value(name)
    local cv = GetConVar(name)
    return cv and cv:GetString() or nil
end
-- The game's hardware file (bin/dxsupport.cfg) has an NVIDIA card draw the map into the depth buffer first. The session
-- turns that off, for a traced frame drops it. The loader's report names the cards of this computer.
local function nvidia()
    local ok, report = pcall(function() return file.Read("native-loader/status.json", "DATA") end)
    return ok and type(report) == "string" and report:find('"gpu_vendors"%s*:%s*%[[^%]]*4318') ~= nil
end
-- A rapid reversal can arrive before the game applies a console command. Append
-- the restore to that same queue even if the convar still shows the saved value.
local queued = {}
local function set(name, target)
    local cv = GetConVar(name)
    if not cv or not target then return end
    if queued[name] then
        queued[name] = nil
        RunConsoleCommand(name, target)
        return
    end
    if cv:GetString() == target then return end
    if name == "r_3dsky" and target ~= "0" then
        local warning = value("rtx_show_3dsky_warning")
        if warning and warning ~= "0" then
            queued[name] = true
            RunConsoleCommand("rtx_show_3dsky_warning", "0")
            RunConsoleCommand(name, target)
            RunConsoleCommand("rtx_show_3dsky_warning", warning)
            return
        end
    end
    if not pcall(cv.SetString, cv, target) then
        queued[name] = true
        RunConsoleCommand(name, target)
    end
end
local function sync()
    if type(RTX_SyncPatches) == "function" then pcall(RTX_SyncPatches) end
end

-- Source quality is independent even when the upscaler and interpolator
-- follow the live RTX choices. Publish all three together on the next tick.
local method, quality, generator
local function publish()
    dirty = false
    profile(method:GetInt(), quality:GetInt(), generator:GetInt())
end
if profile then
    local function changed()
        dirty, nextCheck = true, 0
        wake()
    end
    local function choice(key, description, limit)
        local name = "nativeloader_source_" .. key
        local cv = CreateClientConVar(name, "0", true, false, description, 0, limit)
        cvars.AddChangeCallback(name, changed, ID)
        return cv
    end
    method = choice("upscaler", "Source upscaler. 0 follows RTX, 1 off, 2 DLSS, 3 FSR.", 3)
    quality = choice("quality", "Source input. 0 full resolution, 1 quality, 2 balanced, 3 performance, 4 ultra performance.", 4)
    generator = choice("frame_generation", "Source frame generation. 0 follows RTX, 1 off, 2 DLSS-G, 3 FSR.", 3)
    concommand.Add("nativeloader_source_reset", function()
        method:SetInt(0)
        quality:SetInt(0)
        generator:SetInt(0)
    end)
    publish()
end
-- Select Source before the first playable view. Keep material changes behind the usual map-ready and frame barriers,
-- including for menu launches. The first frame of such a map is rasterised already, so say so at once: what starts
-- with the map (the water, the glass) would otherwise prepare for a traced picture.
if startSource and profile and shaders then
    local _, requested = control(true)
    if requested then NativeLoaderRasterActive = true end
end
if intent then
    observe(intent("open", not enabled:GetBool()))
    -- No player has asked for a switch yet. A first trace can wait minutes for shaders.
    if pending and enabled:GetBool() then firstTrace = true sleep() end
end

-- The engine makes its materials anew at the start of a picture, after Think, and what Lua had written on them is gone
-- then. PreRender is the first to run after that: the render guard writes the values again there
-- (_nativeloader_material_writes.lua), so no picture shows the materials without them. The event follows in the next
-- Think, for a script may add hooks when it hears it.
local source, told, watching = false, false, false -- Source's materials are in place; so the event said; a change is due
-- Only the matching server add-on needs this guest's choice. Vanilla clients keep the game's normal transmission.
local MIRRORS = "nl_mirror_view_v1"
local function mirrorView(traced)
    if NATIVELOADER_VERIFIED_MULTIPLAYER or game.SinglePlayer() or not net or not util or
        not util.NetworkStringToID or util.NetworkStringToID(MIRRORS) == 0 then return end
    local me = LocalPlayer()
    if not IsValid(me) or me:IsListenServerHost() then return end
    if net.Start(MIRRORS) == false then return end
    net.WriteBool(traced)
    net.SendToServer()
end
local function look()
    local now = shaders()
    if now == nil then return end
    if now == source then return end
    source, watching = now, false
    -- The result belongs to this material reload, even if the user changes their
    -- choice twice before the next Think. Only a fresh family can replace it.
    replayFailed = false
    hook.Remove("PreRender", ID)
    NativeLoaderDX9Active = now
    local guard = NativeLoaderRenderGuard
    if guard and guard.ReplayMaterials then
        local ok, result, failed = pcall(guard.ReplayMaterials, not now)
        if not ok or (tonumber(failed) or 0) > 0 then
            replayFailed = true
            MsgN("[nativeloader] material restore: " .. (ok and (tostring(failed) .. " failed writes") or tostring(result)))
        end
    end
end
local function ask(for_source)
    if watching ~= (source ~= for_source) then
        watching = not watching
        if watching then hook.Add("PreRender", ID, look) else hook.Remove("PreRender", ID) end
    end
    return shaders(for_source)
end
local function tell(now)
    told = source
    mirrorView(not source)
    if source then shadowsAt, shadowsFrame = now + 0.55, FrameNumber() + 4 end
    hook.Run("NativeLoaderShaderChanged", source)
end

-- Remasters start three seconds after the map, a moment after this controller is ready, and what a start leaves out in
-- stock mode (settings, sun, lights) never comes later. Let one that is about to start finish first. The same after a
-- reload from the spawn menu, which says until when that may take (!nativeloader_map_reload.lua).
local function remasterStarts()
    local _, map = findRemaster()
    local deadline = NativeLoaderRenderer.mapReloadEnds or 0
    -- A pack can remove its identifying hook between shutdown and start. A guest's hook can also be private.
    if not map then return CurTime() < deadline end
    return not map.started and type(rawget(map, "Start")) == "function"
        and CurTime() < math.max(ready + 3, deadline)
end
local function enter()
    enterFrame = FrameNumber()
    if shaders and not settings.complete then
        settings.complete = true
        if nvidia() then settings[#settings+1] = { "r_fastzreject", "1" } end
    end
    saved = { r_shadows = value("r_shadows") }
    NativeLoaderRasterActive = true
    for _, setting in ipairs(settings) do saved[setting[1]] = value(setting[1]) end
    saved.remaster = suspendMap()
    saved.late = shaders ~= nil
    for _, setting in ipairs(settings) do
        if not setting.late then set(setting[1], setting[2]) end
    end
    sync()
    -- Enabling shadows in the same frame as the visibility change can terminate the Source renderer.
    -- Wait for both elapsed time and actual frame progress. A second press cancels the pending work.
    shadowsAt, shadowsFrame = RealTime() + 0.55, FrameNumber() + 4
    hook.Run("NativeLoaderRendererChanged", false)
end
local function restore()
    shadowsAt, shadowsFrame, returning = nil, nil, nil
    if not saved and not NativeLoaderRasterActive then return end
    if saved then
        if saved.r_shadows then RunConsoleCommand("r_shadows", saved.r_shadows) end
        for _, setting in ipairs(settings) do set(setting[1], saved[setting[1]]) end
        resumeMap(saved.remaster)
        saved, queued = nil, {}
        sync()
    end
    NativeLoaderDX9Active, NativeLoaderSM3Active = false, false
    NativeLoaderRasterActive = false
    if not leaving then hook.Run("NativeLoaderRendererChanged", true) end
end
local function postering()
    local poster = nlengineguard.PosterStatus and nlengineguard.PosterStatus()
    return poster and (poster.state == "starting" or poster.state == "rendering")
end
-- Every switch stops the game for a while, and a server can run console commands on a player's computer. On another
-- player's server a further change therefore waits until the last one has been complete for this long, or has not come
-- to an end in this time. The first change is never held back, and a map that starts in Source is not a change.
local PAUSE = 20
local function pause(now)
    if not asked or game.SinglePlayer() then return 0 end
    local me = LocalPlayer()
    if IsValid(me) and me:IsListenServerHost() then return 0 end
    return math.max(0, (finished or begun) + PAUSE - now)
end
local faults = {
    frame = "no world frame from the selected renderer",
    shaders = "the engine did not load the selected shaders",
    replay = "the render guard could not restore material values",
}
local function rollback(good)
    accepted, returning, resumeAt, resumeFrame = good, nil, nil, nil
    -- The failed attempt may have turned shadows off while Source's materials stayed in place.
    if good and saved and source then
        NativeLoaderDX9Active = true
        shadowsAt, shadowsFrame = RealTime() + 0.55, FrameNumber() + 4
    end
end
local function reject(reason)
    if not pending then return end
    local number, want, state, good, scene = intent(reason, reply.ticket)
    if number ~= reply.ticket or state ~= reason then
        observe(number, want, state, good, scene)
        return
    end
    pending, stalled, reply.failure = false, nil, reason
    rollback(good)
    reflect(good)
    MsgN("[nativeloader] renderer switch failed: " .. faults[reason] .. ". Returning to " ..
        (good and "Source" or "RTX") .. ".")
end
-- Count only a handoff that has actually begun. Neither a long blocking reload nor the
-- server pause, a remaster start, a map load or a poster alone can exhaust the deadline.
local function blocked(reason, now)
    if not pending then return end
    if gui and gui.IsGameUIVisible and gui.IsGameUIVisible() then stalled = nil return end
    if stalled ~= reason then
        stalled, stalledAt, stalledFrame = reason, now, FrameNumber()
    elseif now - stalledAt >= 6 and FrameNumber() - stalledFrame >= 8 then
        reject(reason)
    end
end
local function confirm(mode, now)
    if not pending then return true end
    if firstTrace and not reply.submitted then sleep() return false end
    -- The current view is confirmed and the opposite choice still waits for its server pause.
    if reply.effective == mode and enabled:GetBool() == mode then return true end
    if not reply.submitted then blocked("frame", now) return false end
    local old = reply.ticket
    observe(intent("confirm", old, mode))
    if reply.ticket ~= old then return false end
    -- Another batch can have taken over between the read and the acknowledgement.
    if not reply.submitted or reply.effective ~= mode or (pending and enabled:GetBool() ~= mode) then
        blocked("frame", now)
        return false
    end
    stalled = nil
    return true
end
local function requestTraced()
    local _, stillSource = control(false)
    if stillSource ~= false then reject("frame") end
end
update = function()
    if leaving then return end
    local now = RealTime()
    if intent and now >= nextCheck then observe(intent()) end
    if shaders and now >= nextCheck then look() end
    if told ~= source then tell(now) end
    if replayFailed and pending then
        if enabled:GetBool() ~= source then reject("replay") return end
        -- The newer ticket asks for the last good family already. Reinstall it now
        -- even on a guest, and keep the normal pause before the next change.
        if source ~= reply.effective and accepted == source then rollback(reply.effective) end
    end
    if now < nextCheck or now < changedAt then return end
    nextCheck = now + 0.1
    if dirty then publish() end
    if not ready or CurTime() < ready then return end
    local active, requested = control()
    if active == nil then reject("frame") sleep() return end
    -- Once a return has begun, finish it even if a click or a renderer hook has
    -- changed the user's choice. The fixed water and lighting commands must run
    -- before tracing. Do not begin another reload on the old raster presentation.
    if resumeAt then
        if now < resumeAt or FrameNumber() < resumeFrame then return end
        if requested then requestTraced() return end
        if active then blocked("frame", now) return end
        if not confirm(false, now) then return end
        resumeAt, resumeFrame = nil, nil
        finished = finished or now
        return
    end
    local want = not returning and not enabled:GetBool()
    if want and (NLVR or postering()) then
        stalled = nil
        if NLVR then enabled:SetBool(true) end
        return
    end
    if want ~= accepted then
        if accepted and not saved then
            -- Taken back before it began: as if nobody had asked.
            accepted, asked, begun, finished = want, before.asked, before.begun, before.finished
        elseif pause(now) == 0 then
            before.asked, before.begun, before.finished = asked, begun, finished
            accepted, asked, begun, finished = want, true, now, nil
            stalled = nil
        end
    end
    if accepted then
        if not saved and remasterStarts() then stalled = nil return end
        -- The rasterised picture is up from the frame that answers the request. Say so in the next one.
        if not requested or not active then
            nextCheck = 0
            if not requested then
                local _, sent = control(true)
                if not sent then reject("frame") return end
            end
            blocked("frame", now)
            return
        end
        if not saved then enter() end
        if shaders then
            -- Let Source apply the reflection and skinning settings and finish
            -- releasing the traced water before asking for a new vertex layout.
            if FrameNumber() == enterFrame then return end
            local installed, observed = ask(true)
            if installed == nil and pending then reject("shaders") return end
            if not installed then nextCheck = 0 blocked("shaders", now) return end
            -- Screen effects need the stock DX9 family. A particular material
            -- can use an older shader even on a device that supports model 3.
            NativeLoaderSM3Active = observed == true
            if saved.late then
                saved.late = nil
                for _, setting in ipairs(settings) do
                    if setting.late then set(setting[1], setting[2]) end
                end
            end
        end
        if not pending then finished = finished or now end
        if shadowsAt and now >= shadowsAt and FrameNumber() >= shadowsFrame then
            shadowsAt = nil
            if saved.r_shadows == "0" then RunConsoleCommand("r_shadows", "1") end
            return
        end
        if not shadowsAt and told and confirm(true, now) then finished = finished or now end
        return
    end
    if saved or NativeLoaderRasterActive then
        if saved and shaders then
            if not returning then
                returning = true
                -- Lua can render another screen effect between the native
                -- change and the next poll. Stop those draws before the change.
                NativeLoaderDX9Active, NativeLoaderSM3Active = false, false
                if saved.r_shadows == "0" then RunConsoleCommand("r_shadows", "0") end
            end
            local installed = ask(false)
            if installed == nil and pending then reject("shaders") return end
            if installed then nextCheck = 0 blocked("shaders", now) return end
        end
        restore()
        -- Let queued cvars and the water materials reach the engine before tracing any world draws.
        resumeAt, resumeFrame = RealTime() + 0.2, FrameNumber() + 1
        return
    end
    if requested then requestTraced() return end
    if active then blocked("frame", now) return end
    if not confirm(false, now) then return end
    finished = finished or now
    if enabled:GetBool() then sleep() else nextCheck = now + 0.25 end
end
hook.Add("InitPostEntity", ID, function()
    -- Map water finishes collecting its surfaces two game seconds after InitPostEntity.
    -- Wall time can elapse inside a blocking load before those timers or the sky settings run.
    ready = CurTime() + 2.75
    changedAt = RealTime()
    mirrorView(not (startSource and shaders))
    if not enabled:GetBool() then wake() end
end)
hook.Add("ShutDown", ID, function()
    leaving = true
    hook.Remove("PreRender", ID)
    -- A choice that still waits (for the pause on a server, for a poster) holds for the next map.
    local want = not enabled:GetBool() and not NLVR
    if not intent and want ~= accepted then control(want) end
    if shaders then shaders(false) end
    restore()
    control(false, true)
end)

local function toggle()
    enabled:SetBool(not enabled:GetBool())
end
concommand.Add("nativeloader_rtx_toggle", toggle)
-- Why the player's choice has not taken effect, for the panel: "server" and the seconds left, "poster", or nothing.
local function waiting()
    local want = not enabled:GetBool()
    if want ~= accepted then
        if want and postering() then return "poster" end
        local left = finished and pause(RealTime()) or 0
        if left > 0 then return "server", math.ceil(left) end
    end
    if pending then return "switch" end
end
-- Whether MSAA keeps the chosen Source upscaler or frame generator from working, which need single samples.
local function msaa()
    if not profile or not NativeLoaderDX9Active or (tonumber(value("mat_antialias")) or 0) <= 1 then return false end
    local up, fg = method:GetInt(), generator:GetInt()
    if up > 1 or fg > 1 then return true end
    if not RemixConfig or type(RemixConfig.GetUpscalingState) ~= "function" then return false end
    local ok, rtx = pcall(RemixConfig.GetUpscalingState)
    if not ok or type(rtx) ~= "table" or not rtx.ready then return false end
    -- Source follows DLSS (1) and FSR (5) only. With another RTX upscaler it draws without one.
    return up == 0 and (rtx.upscaler == 1 or rtx.upscaler == 5) or fg == 0 and rtx.frame_generation ~= 0
end
NativeLoaderRenderer = { toggle = toggle, status = control, profiles = profile ~= nil, waiting = waiting, msaa = msaa,
    failure = function() return reply.failure end }
