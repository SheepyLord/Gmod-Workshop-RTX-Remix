-- MIT. When all of this runs: in an RTX start, with the module and a renderer that can, while path tracing draws the map and the large switch is on. Everything
-- else hangs on Start and Stop. After Stop the renderer has forgotten every source and all matter, no hook, timer or watch of the game's explosions is left, and
-- the game's own effects are what one sees.
local F = RTXFluid
local S, W, B = F.Sources, F.Watch, F.Blasts
F.running = false

-- The module, asked for once. F.native is its table, or false.
function F.Open()
    if F.native ~= nil then return F.native end
    F.native = false
    if util.IsBinaryModuleInstalled and not util.IsBinaryModuleInstalled("nlfluid") then F.why = "module" return false end
    local ok, problem = pcall(require, "nlfluid")
    local native = RTXFluidNative
    if not ok or not istable(native) or not isfunction(native.State) then
        F.why = "module"
        MsgN("[nlfluid] The module does not load: " .. tostring(problem or "it gave nothing"))
        return false
    end
    F.native = native
    return native
end

-- Does Source draw the map, or is it asked to? (A map that was chosen to start in Source is drawn by it before the switch says so.)
local function inSource()
    if NativeLoaderRasterActive == true then return true end
    local status = NativeLoaderRenderer and NativeLoaderRenderer.status
    if not status then return false end
    local drawn, asked = status()
    return drawn == true or asked == true
end
local function anything() return F.Wants("explosions") or F.Wants("fire") or F.Wants("smoke") end

-- F.why says why nothing runs: "off", "source", "module", "renderer" (with F.reason, the module's words), or nil.
function F.Start()
    if F.running then return true end
    F.why, F.reason = nil, nil
    if not F.ready then return false end
    if not anything() then F.why = "off" return false end
    if inSource() then F.why = "source" return false end
    if not F.Open() then F.why = "module" return false end
    local can, why = F.native.State()
    if not can then F.why, F.reason = "renderer", why return false end
    F.running = true
    B.Wrap()
    B.Start()
    W.Start()
    return true
end
function F.Stop()
    if not F.running then return end
    W.Stop()
    B.Stop()
    F.running = false
    F.native.Clear()
    S.Forget()
end
-- A switch was changed. The kinds that are off now lose their sources with this look, the others go on.
function F.Changed()
    if not anything() then
        F.Stop()
        F.why = "off"
    elseif not F.running then F.Start()
    else
        B.Start()
        if W.count > 0 then W.Look() end
    end
end

-- Path tracing and Vanilla (Source) (ADR 0630). On the way back to path tracing the event comes a moment before it draws, so Source is asked for until it has gone.
local RETURN = "RTXFluid.Return"
local function comeBack(tries)
    if F.Start() or F.why ~= "source" or tries <= 0 then return end
    timer.Create(RETURN, 0.25, 1, function() comeBack(tries - 1) end)
end
hook.Add("NativeLoaderRendererChanged", "RTXFluid", function(traced)
    timer.Remove(RETURN)
    if traced then comeBack(80) else F.Stop() F.why = "source" end
end)
hook.Add("InitPostEntity", "RTXFluid", function()
    -- (a moment later: the add-ons' own effects are loaded, and the entities have their variables)
    timer.Simple(0.5, function()
        F.ready = true
        F.Start()
    end)
end)
-- The map is put back to how it was: what drifted about is gone with everything else. Its fires come into being anew, and are met as they do.
hook.Add("PostCleanupMap", "RTXFluid", function()
    if not F.running then return end
    F.Stop()
    timer.Simple(0, function() F.Start() end)
end)
hook.Add("ShutDown", "RTXFluid", function() F.Stop() end)

-- What stands on the page: how it is going, as a key and up to five numbers (menu.lua has the words).
function F.Status()
    if not F.running then return F.why or "off" end
    local s = F.native.Stats()
    if not s then return "renderer" end
    if s.running == 0 then return "nothing" end
    return s.lowered > 0 and "lowered" or "running", s.sources, s.volumes, s.ms, s.memory / 1048576
end
concommand.Add("rtx_fluid_status", function()
    local can, why, noticed, noticedWhy, asks, asksWhy
    if F.Open() then can, why, noticed, noticedWhy, asks, asksWhy = F.native.State() end
    local s = F.running and F.native.Stats() or {}
    MsgN(string.format("[nlfluid] %s; renderer %s; the game's explosions %s; entities %s", F.running and "runs" or "rests (" .. tostring(F.why) .. ")",
        can and "ready" or tostring(why or F.why), noticed and "noticed" or tostring(noticedWhy), asks and "can be asked" or tostring(asksWhy)))
    MsgN(string.format("[nlfluid] watched %d, sources %d (told %d times, refused %d), blasts %d of %d (%d came twice), bodies %d", W.count, S.count, S.told, S.refused,
        B.told, B.seen, B.twice, F.Bodies.told))
    if s.volumes then
        MsgN(string.format("[nlfluid] simulated: %d sources in %d volumes of %d cells, %d lights, %d sprites left out, %.2f ms, %.0f MB, lowered %d", s.sources, s.volumes,
            s.cells, s.lights, s.hidden, s.ms, s.memory / 1048576, s.lowered))
    end
end, nil, "How simulated fire and smoke is doing")
-- (Loaded again in a running game.)
if IsValid(LocalPlayer()) then
    F.ready = true
    F.Start()
end
