-- Measure rendered frames in an isolated single-player game with a populated
-- Model Hotloader library. See character_frames.lua.md for the session setup.
local cfg = NL_CHARACTER_FRAMES or {}
local tag = "NL.CharacterFrames"
local seconds = math.Clamp(tonumber(cfg.seconds) or 20, 3, 120)
local saved, panels, samples, view, aim, angle, shotAck = {}, {}, nil, nil, nil, nil, false
local function emit(kind, data)
    data.time, data.frame = SysTime(), FrameNumber()
    print("NL_CHAR_" .. kind .. " " .. util.TableToJSON(data))
end

local function set(name, value)
    local var = assert(GetConVar(name), name)
    saved[name] = var:GetString()
    RunConsoleCommand(name, tostring(value))
end

local function waitFor(what, timeout, predicate)
    local deadline = SysTime() + timeout
    repeat
        local value = predicate()
        if value then return value end
        coroutine.yield()
    until SysTime() >= deadline
    error("Timed out waiting for " .. what)
end

local function wait(seconds)
    local deadline = SysTime() + seconds
    repeat coroutine.yield() until SysTime() >= deadline
end

local function photograph(label)
    if not cfg.photos then return end
    shotAck = false
    print("NL_SHOT " .. label)
    waitFor("screenshot", 20, function() return shotAck end)
    wait(1)
end

local function start(label)
    assert(not samples)
    samples = {label = label, ms = {}, frames = {}, draw = {}, focus = system.HasFocus(), changes = 0}
end

local function capture()
    local s = samples
    if not s then return end
    local frame = FrameNumber()
    if s.frame == frame then return end
    local now, focus = SysTime(), system.HasFocus()
    if focus ~= s.focus then s.changes = s.changes + 1 s.focus = focus end
    if s.last then
        local i = #s.ms + 1
        s.ms[i], s.frames[i] = (now - s.last) * 1000, frame
        s.draw[i] = s.pre and (now - s.pre) * 1000 or 0
    end
    s.frame, s.last, s.pre = frame, now, nil
end

local function finish()
    local s = samples
    samples = nil
    local sorted, total, long = {}, 0, 0
    for i, ms in ipairs(s.ms) do
        sorted[i] = ms
        total = total + ms
        if ms > 50 then long = long + 1 end
    end
    assert(total > 0, "No rendered frames")
    table.sort(sorted)
    local function q(p) return sorted[math.ceil(#sorted * p)] end
    local record = {
        label = s.label, count = #sorted, fps = 1000 * #sorted / total, median = q(.5), p95 = q(.95),
        p99 = q(.99), maximum = q(1), over50 = long, focus = s.focus, focusChanges = s.changes,
        models = #mmdhl.Entities(), npc = #ents.FindByClass("npc_*"), error = mmdhl.renderError,
        installing = mmdhl.workshop and mmdhl.workshop.Busy(), luaKB = collectgarbage("count"),
        upscaling = RemixConfig and RemixConfig.GetUpscalingState and RemixConfig.GetUpscalingState(),
        vram = RemixResource and RemixResource.GetVramStats and RemixResource.GetVramStats()
    }
    emit("WINDOW", record)
    local out = {ms = s.ms, frame = s.frames, draw = s.draw, summary = record}
    local path = "nl_character_frames/" .. s.label .. ".json"
    file.Write(path, assert(util.TableToJSON(out)))
    assert(file.Size(path, "DATA") > 0, "No output for " .. s.label)
    assert(not record.error, tostring(record.error))
end

local function measure(label)
    start(label)
    wait(seconds)
    finish()
end

-- The library's rows. library.entries, all an older Hotloader has, would decode and keep every manifest here (ADR 0514).
local function rows()
    local library = mmdhl.library
    return library.Rows and library.Rows() or library.entries
end

local function asset(prefix)
    assert(isstring(prefix) and #prefix >= 8 and prefix:match("^%x+$"), "Provide a model ID or an unambiguous prefix")
    local id
    for key in pairs(rows()) do
        if key:sub(1, #prefix) == prefix:lower() then
            assert(not id, "Ambiguous model prefix")
            id = key
        end
    end
    return assert(id, "Model absent from this library")
end

local function spawn(label, id, yaw)
    local h = mmdhl
    local settings = h.GetGlobalSettings()
    local choice = rows()[id].settings.spawn
    settings.role, settings.gender = "citizen", "female"
    settings.scaleMultiplier = choice and choice.scaleMultiplier or 1
    settings.bodygroups = h.BodygroupSpawnState(id, h.BodygroupDefault(id))
    settings.armsParts = h.GetArmsParts(id)
    aim = Angle(33, yaw, 0)
    LocalPlayer():SetEyeAngles(aim)
    wait(1)
    start(label)
    wait(.15)
    local began, index, failure = SysTime()
    assert(h.library.Update(id, {spawn = {scaleMultiplier = settings.scaleMultiplier}}))
    local ok, why = h.RequestSpawn(id, settings, function(state, message, value)
        if state == "ready" then index = value end
        if state == "error" then failure = message end
    end)
    assert(ok, tostring(why))
    local actor = waitFor(label, 100, function()
        assert(not failure, tostring(failure))
        local e = index and Entity(index)
        if IsValid(e) and e.MMDHLClientInstance and e.MMDPresentationFrame then return e end
    end)
    emit("READY", {label = label, seconds = SysTime() - began, position = tostring(actor:GetPos())})
    wait(3)
    finish()
    return actor
end

local function measureGame()
    assert(CLIENT and game.SinglePlayer(), "Use a single-player test copy")
    waitFor("the library", 30, function() return IsValid(LocalPlayer()) and mmdhl and mmdhl.library end)
    file.CreateDir("nl_character_frames")
    concommand.Add("nl_shot_taken", function() shotAck = true end)
    hook.Add("InputMouseApply", tag, function() return true end)
    hook.Add("CreateMove", tag, function(cmd)
        if aim then cmd:ClearMovement() cmd:SetViewAngles(aim) end
    end)
    hook.Add("CalcView", tag, function()
        if view then return {origin = view, angles = angle, fov = 60, drawviewer = false} end
    end)
    hook.Add("PreDrawViewModel", tag, function() return true end)
    hook.Add("PreRender", tag, function() if samples then samples.pre = SysTime() end end)
    hook.Add("PostRender", tag, capture)
    set("nativeloader_sky_time_passes", 0)
    set("nativeloader_sky_follow_map", 0)
    set("nativeloader_weather", "partlyCloudy")
    wait(.35)
    set("nativeloader_sky_hour", 14.5)
    set("nativeloader_sky_direction", 0)
    wait(2)
    for _, panel in ipairs(vgui.GetWorldPanel():GetChildren()) do
        if IsValid(panel) and panel:IsVisible() and panel.GetTitle then
            panels[#panels + 1] = panel
            panel:SetVisible(false)
        end
    end
    local yaw = tonumber(cfg.yaw) or 0
    local oldAngles = LocalPlayer():EyeAngles()
    aim = Angle(33, yaw, 0)
    LocalPlayer():SetEyeAngles(aim)
    wait(1)
    view, angle = LocalPlayer():EyePos() + Vector(0, 0, -7), Angle(10, yaw, 0)
    emit("START", {eye = tostring(view), yaw = yaw, size = {ScrW(), ScrH()}, tick = engine.TickInterval(), map = game.GetMap()})
    wait(17)
    waitFor("Workshop installation", 180, function() return not mmdhl.workshop or not mmdhl.workshop.Busy() end)
    if mmdhl.library.Relist then mmdhl.library.Relist() else mmdhl.library.Refresh() end
    local first, second = asset(cfg.first), asset(cfg.second or cfg.first)
    assert(#mmdhl.Entities() == 0, "Use a map without existing Hotloader characters")
    wait(4)
    measure("empty")
    photograph("empty")
    local a = spawn("first", first, yaw)
    aim = angle
    wait(6)
    measure("one")
    photograph("one")
    photograph("repeatpicture")
    wait(2)
    measure("repeat")
    local began = SysTime()
    hook.Add("Think", tag .. ".turn", function()
        angle = Angle(10, yaw + 90 * math.sin((SysTime() - began) * .8), 0)
    end)
    measure("turn")
    hook.Remove("Think", tag .. ".turn")
    angle = Angle(10, yaw, 0)
    wait(2)
    local b = spawn("second", second, yaw + 32)
    aim, angle = Angle(10, yaw + 15, 0), Angle(10, yaw + 15, 0)
    wait(5)
    measure("two")
    assert(IsValid(a) and IsValid(b) and a ~= b, "Lost an actor")
    photograph("two")
    LocalPlayer():SetEyeAngles(oldAngles)
    emit("DONE", {ok = true})
end

local co = coroutine.create(measureGame)
hook.Add("Think", tag, function()
    local ok, message = coroutine.resume(co)
    if ok and coroutine.status(co) ~= "dead" then return end
    for _, name in ipairs({"InputMouseApply", "CreateMove", "CalcView", "PreDrawViewModel", "PreRender", "PostRender", "Think"}) do
        hook.Remove(name, tag)
    end
    hook.Remove("Think", tag .. ".turn")
    concommand.Remove("nl_shot_taken")
    for _, panel in ipairs(panels) do if IsValid(panel) then panel:SetVisible(true) end end
    for name, value in pairs(saved) do RunConsoleCommand(name, value) end
    if not ok then emit("ERROR", {message = tostring(message)}) end
    print("NL_SHOT_DONE")
end)
