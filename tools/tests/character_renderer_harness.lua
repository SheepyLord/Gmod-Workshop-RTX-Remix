-- The real client controller between ImGui, a delayed renderer and the material reload.
-- A single step contains one Think and one submitted frame. The game can consume an
-- ImGui click only on a later step, including one in which a newer click has arrived.
local controller, scenario = arg[1], arg[2]
local now, frame, hooks, timers, vars, changed, commands = 0, 0, {}, {}, {}, {}, {}
local scene, active, request, family, reload = true, false, false, false, false
local preference = scenario == "launch"
local server, poster = scenario == "server" or scenario:find("guest", 1, true), false
local blockFrame, blockShader, refuse, badWrite, race, covered, missingShader
local unconfirmed = 0
if scenario == "startup" then scene, blockFrame = false, false end
local calls, reloads, replays, announced = 0, 0, 0, 0
local id, wanted, effective, state, reads, choices = 0, false, false, "offline", 0, 0

function CurTime() return now end
function RealTime() return now end
function FrameNumber() return frame end
function IsValid(obj) return obj ~= nil end
function LocalPlayer() return { IsListenServerHost = function() return false end } end
function MsgN(line) print(line) end
function GetConVar(key) return vars[key] end
function CreateClientConVar(key, value, saved)
    if key == "nativeloader_rtx" then assert(not saved) end
    local v = { value = value }
    function v:GetBool() return self.value == "1" end
    function v:GetInt() return tonumber(self.value) end
    function v:GetString() return self.value end
    function v:SetBool(on) self:SetString(on and "1" or "0") end
    function v:SetString(text)
        if self.value == text then return end
        local old = self.value
        self.value = text
        if changed[key] then changed[key](key, old, text) end
    end
    vars[key] = v
    return v
end
local shadows = CreateClientConVar("r_shadows", "0")
local sky = CreateClientConVar("r_3dsky", "0")
function RunConsoleCommand(key, value) vars[key]:SetString(value) end
game = { SinglePlayer = function() return not server end }
gui = { IsGameUIVisible = function() return covered end }
file = { Read = function() return nil end }
cvars = { AddChangeCallback = function(name, fn) changed[name] = fn end }
concommand = { Add = function(name, fn) commands[name] = fn end }
local function fire(name, ...)
    for _, fn in pairs(hooks[name] or {}) do fn(...) end
end
hook = {
    GetTable = function() return hooks end,
    Add = function(name, key, fn)
        hooks[name] = hooks[name] or {}
        hooks[name][key] = fn
    end,
    Remove = function(name, key) if hooks[name] then hooks[name][key] = nil end end,
    Run = function(name, mode)
        if name == "NativeLoaderShaderChanged" then
            assert(mode == family and replays == reloads, "shader event before the replay")
            announced = announced + 1
        end
        fire(name, mode)
    end
}
timer = {
    Simple = function(delay, fn) timers[fn] = {at = now + delay, fn = fn} end,
    Create = function(key, delay, _, fn) timers[key] = {at = now + delay, period = delay, fn = fn} end
}
NativeLoaderRenderGuard = { ReplayMaterials = function(tracing)
    assert(family ~= tracing and replays < reloads, "wrong replay")
    replays = replays + 1
    if badWrite then badWrite = nil return 15, 1 end
    return 16, 0
end }
-- Any attempt to write a graphics setting fails the scenario.
RemixConfig = { SetRaytracing = error, SetConfigVariable = error }
local function choose(source)
    if state ~= "offline" and wanted ~= source then
        id, wanted, state = id + 1, source, "pending"
    end
end
local function bridge(op, ticket, source)
    if not op then
        reads = reads + 1
    elseif op == "open" then
        assert(state == "offline" and type(ticket) == "boolean", "two owners")
        id, wanted, effective = id + 1, ticket, false
        state = (ticket or not scene) and "pending" or "ready"
    elseif op == "choose" then
        assert(type(ticket) == "boolean")
        choices = choices + 1
        choose(ticket)
    else
        if race and op == "confirm" then race = false choose(not wanted) end
        if ticket == id then
            if op == "confirm" then
                assert(scene and request == active and active == source and family == source)
                assert(sky:GetBool() == source and shadows:GetBool() == source, "settings not restored")
                assert(replays == reloads and announced == reloads, "missing material event")
                if unconfirmed > 0 then
                    -- The mode changed between the earlier frame read and the confirmation.
                    -- A scene exists, but the runtime declined to confirm this request.
                    unconfirmed = unconfirmed - 1
                    return id, wanted, "pending", effective, true
                end
                effective = source
                if wanted == effective then state = "ready" end
            else
                assert(op == "frame" or op == "shaders" or op == "replay", tostring(op))
                wanted, state = effective, op
            end
        end
    end
    return id, wanted, state, effective, scene and active == request
end
nlengineguard = {
    PosterStatus = function() return poster and { state = "rendering" } end,
    SourceProfileV1 = function() return true end,
    RendererIntentV1 = bridge,
    RasterV1 = function(source, leaving)
        if leaving then
            preference, request, state = wanted, false, "offline"
        elseif source ~= nil then
            calls = calls + 1
            if source ~= refuse then preference, request = source, source end
        end
        return active, request, 0, 0, "", "", preference
    end,
    SourceShadersV1 = function(source)
        if source ~= nil then
            if missingShader == source then return end
            assert(not source or (active and request and NativeLoaderRasterActive))
            reload = source
        end
        return family, family
    end
}
if scenario == "missing" then nlengineguard.RendererIntentV1 = nil end
if scenario == "fixed" then nlengineguard.SourceShadersV1 = nil end
if scenario == "vr" then NLVR = true end
local function step(count)
    for _ = 1, count do
        frame, now = frame + 1, now + 0.05
        for key, t in pairs(timers) do
            if now >= t.at then
                if t.period then t.at = now + t.period else timers[key] = nil end
                t.fn()
            end
        end
        fire("Think")
        if active ~= request then active, scene = request, false end
        if family ~= reload and blockShader ~= reload then
            reloads, family, scene = reloads + 1, reload, false
        end
        fire("PreRender")
        assert(reloads == replays, "the first picture lost its material values")
        if active == family and blockFrame ~= active then scene = true end
        fire("PostRender")
    end
end
local function idle()
    assert(not (hooks.Think or {}).nativeloader_renderer, "idle RTX keeps polling")
end
local function settled(source)
    assert(state == "ready" and scene and wanted == source and effective == source, state)
    assert(request == source and active == source and family == source and sky:GetBool() == source)
    assert(vars.nativeloader_rtx:GetBool() ~= source, "wrong spawn menu indication")
    if not source then idle() end
end
local function open()
    dofile(controller)
    fire("InitPostEntity")
    step(100)
end
open()
local cv = vars.nativeloader_rtx
if scenario == "missing" or scenario == "fixed" or scenario == "vr" then
    assert(state == "offline")
    cv:SetBool(false)
    step(60)
    assert(active == (scenario ~= "vr"))
    cv:SetBool(true)
    step(60)
    assert(not active and not family)
elseif scenario == "launch" then
    settled(true)
    choose(false)
    step(60)
    settled(false)
elseif scenario == "startup" then
    -- Shader compilation can keep the initial world out of sight long after the map loads.
    step(400)
    assert(state == "pending" and not NativeLoaderRenderer.failure() and calls == 0)
    idle()
    blockFrame = nil
    step(50)
    settled(false)
    assert(calls == 0 and choices == 0)
else
    settled(false)
    if scenario == "idle" then
        local start = reads
        step(1200)
        assert(reads - start <= 61 and choices == 0 and calls == 0 and reloads == 0)
        idle()
    elseif scenario == "mixed" then
        for i = 1, 4 do
            local source = i % 2 == 1
            if i == 1 or i == 4 then
                choose(source)
                choose(source)
            else
                cv:SetBool(not source)
            end
            step(60)
            settled(source)
            assert(calls == i and reloads == i and announced == i, "duplicate switch")
        end
        assert(choices == 2, "echoed an overlay click")
    elseif scenario == "rapid" then
        choose(true)
        choose(false)
        step(60)
        settled(false)
        assert(calls == 0 and reloads == 0)
        choose(true)
        step(60)
        settled(true)
        cv:SetBool(true)
        choose(true)
        step(60)
        settled(true)
        assert(reloads == 1, "a later overlay choice lost to the earlier cvar")
    elseif scenario == "race" then
        race = true
        choose(true)
        step(100)
        settled(false)
        assert(not race and reloads == 2, "a stale acknowledgement consumed a new click")
    elseif scenario == "confirmrace" then
        choose(true)
        step(60)
        settled(true)
        unconfirmed = 3
        choose(false)
        step(80)
        assert(unconfirmed == 0, "the controller slept through a refused acknowledgement")
        settled(false)
    elseif scenario:find("replayrace", 1, true) then
        local start = scenario:find("back", 1, true) ~= nil
        if start then choose(true) step(server and 520 or 60) settled(true) end
        local original = replays
        badWrite = true
        choose(not start)
        for _ = 1, 100 do
            step(1)
            if replays ~= original then break end
        end
        assert(not badWrite and family ~= start and replays == original + 1)
        -- Retarget before the Think following the failed PreRender. A new ticket does
        -- not repair the material values for the displayed family.
        choose(start)
        if not server then choose(not start) end
        step(65)
        assert(family == start and active == start and replays == original + 2, "lost failed replay")
        if server then
            settled(start)
            choose(not start)
            step(60)
            assert(state == "pending" and NativeLoaderRenderer.waiting() == "server")
            step(420)
        else
            assert(state == "replay" and NativeLoaderRenderer.failure() == "replay")
            choose(not start)
            step(65)
        end
        settled(not start)
    elseif scenario == "server" then
        choose(true)
        step(60)
        settled(true)
        choose(false)
        step(60)
        assert(active and effective and not wanted and state == "pending")
        assert(NativeLoaderRenderer.waiting() == "server")
        cv:SetBool(false)
        step(50)
        settled(true)
        assert(reloads == 1, "cancelled cooldown reloaded the world")
        choose(false)
        step(430)
        settled(false)
        assert(reloads == 2)
    elseif scenario == "poster" then
        poster = true
        choose(true)
        step(300)
        assert(wanted and state == "pending" and not effective and calls == 0)
        assert(NativeLoaderRenderer.waiting() == "poster")
        poster = false
        step(60)
        settled(true)
    elseif scenario == "covered" then
        blockFrame, covered = true, true
        choose(true)
        step(300)
        assert(wanted and state == "pending" and not effective)
        blockFrame, covered = nil, false
        step(60)
        settled(true)
    elseif scenario == "map" then
        choose(true)
        fire("ShutDown")
        assert(state == "offline" and preference and not request)
        hooks, timers, changed, commands = {}, {}, {}, {}
        NativeLoaderRenderer = nil
        open()
        settled(true)
    elseif scenario == "frame" then
        blockFrame = true
        choose(true)
        step(55)
        assert(family and not effective and state == "pending", "acknowledged before any real world submission")
        blockFrame = nil
        step(35)
        settled(true)
        blockFrame = false
        choose(false)
        step(55)
        assert(not active and effective and state == "pending", "acknowledged before a traced frame")
        blockFrame = nil
        step(35)
        settled(false)
    else
        local fromSource = scenario == "rtxfail" or scenario == "noreturn" or scenario == "replayback"
            or scenario == "refusedback" or scenario == "unavailableback"
        if fromSource then choose(true) step(60) settled(true) end
        if scenario == "sourcefail" or scenario == "rtxfail" then blockShader = not fromSource
        elseif scenario == "unavailable" or scenario == "unavailableback" then missingShader = not fromSource
        elseif scenario == "nosubmit" or scenario == "noreturn" then blockFrame = not fromSource
        elseif scenario == "refused" or scenario == "refusedback" then refuse = not fromSource
        elseif scenario == "replay" or scenario == "replayback" then badWrite = true
        else error(scenario) end
        choose(not fromSource)
        step(340)
        assert(NativeLoaderRenderer.failure(), "missing rejection")
        assert(state ~= "ready" and state ~= "pending" and state ~= "offline", state)
        assert(active == fromSource and request == active and family == active and wanted == active)
        assert(effective == active and cv:GetBool() ~= active and shadows:GetBool() == active)
        blockFrame, blockShader, refuse, missingShader = nil, nil, nil, nil
        choose(not fromSource)
        step(80)
        settled(not fromSource)
        assert(not NativeLoaderRenderer.failure(), "stale error after retry")
    end
end
print("PASS " .. scenario)
