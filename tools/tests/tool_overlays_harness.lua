-- GitHub issues 27 and 29 (ADR 0375): the companion's nativeloader_tool_overlays.lua under LuaJIT with GMod's hook
-- library, convars, timers and entities stood in. luajit tool_overlays_harness.lua <file> <scenario>; prints
-- PASS <scenario>. Scenarios: widgets, hidden_hud, main_view, released, discs, not_rtx.
local file, scenario = arg[1], arg[2]
assert(file and scenario, "usage: tool_overlays_harness.lua <nativeloader_tool_overlays.lua> <scenario>")
local function eq(a, b, why) if a ~= b then error((why or "") .. ": " .. tostring(a) .. " ~= " .. tostring(b), 2) end end
CLIENT, SERVER = true, false
function istable(v) return type(v) == "table" end
function IsValid(v) return type(v) == "table" and v.valid ~= false end
local frame = 1
function FrameNumber() return frame end

-- GMod's hook library: event -> id -> function.
local hooks = {}
hook = {
    Add = function(event, id, fn) hooks[event] = hooks[event] or {} hooks[event][id] = fn end,
    Remove = function(event, id) if hooks[event] then hooks[event][id] = nil end end,
    GetTable = function() return hooks end,
}
local function run(event, ...) for _, fn in pairs(hooks[event] or {}) do fn(...) end end
local convars = {cl_drawhud = "1"}
local changes = {}
local function convar(name)
    return {
        GetString = function() return convars[name] end,
        GetBool = function() return convars[name] ~= "0" end,
        SetString = function(_, v) convars[name] = v changes[#changes + 1] = name .. "=" .. v end,
    }
end
function GetConVar(name) if convars[name] ~= nil then return convar(name) end end
function RunConsoleCommand(name, v) convars[name] = v changes[#changes + 1] = name .. "=" .. v end
local timers = {}
timer = {
    Create = function(name, _, _, fn) timers[name] = fn end,
    Remove = function(name) timers[name] = nil end,
    Simple = function(_, fn) fn() end,
}
local all = {}
ents = {GetAll = function() return all end}
local me = {valid = true}
function LocalPlayer() return me end
-- The view GMod reports by default after the HUD: not the main view (measured: 14 degrees of pitch off).
local function angle(p, y, r)
    local a = {p = p, y = y, r = r}
    function a.Forward() return {x = 1, y = 0, z = -p / 90} end
    return a
end
local HUD_POS, HUD_ANG = {x = 0, y = 0, z = 0}, angle(0, 0, 0)
function EyePos() return HUD_POS end
function EyeAngles() return HUD_ANG end
function EyeVector() return HUD_ANG.Forward() end

local rtx = scenario ~= "not_rtx"
NativeLoaderRTXStart = function() return rtx end

-- GMod's widget pass, as widget.lua installs it when a widget is created.
local drawn = {}
local function RenderWidgets() drawn[#drawn + 1] = {pos = EyePos(), ang = EyeAngles(), vec = EyeVector()} end
hook.Add("PostDrawEffects", "RenderWidgets", RenderWidgets)

dofile(file)
local M = NativeLoaderToolOverlays

if scenario == "not_rtx" then
    assert(M == nil, "the overlays loaded in a start without RTX")
    assert(hooks.PostDrawEffects.RenderWidgets == RenderWidgets, "GMod's pass was moved without RTX")
elseif scenario == "widgets" then
    -- Each frame: GMod's pass leaves the scene and draws after the HUD, once.
    run("PreRender")
    eq(hooks.PostDrawEffects.RenderWidgets, nil, "the pass stayed in the path-traced scene")
    run("PostDrawEffects")
    eq(#drawn, 0, "drawn inside the scene")
    run("PostDrawHUD")
    eq(#drawn, 1, "not drawn after the HUD")
    -- widget.lua adds the pass again when another widget is created: it moves again, still one draw a frame.
    hook.Add("PostDrawEffects", "RenderWidgets", RenderWidgets)
    frame = frame + 1
    run("PreRender") run("PostDrawEffects") run("PostDrawHUD")
    eq(#drawn, 2, "a re-added pass drew twice or not at all")
elseif scenario == "hidden_hud" then
    -- With the HUD hidden the game draws no HUD: the pass goes back where GMod puts it.
    run("PreRender")
    convars.cl_drawhud = "0"
    frame = frame + 1
    run("PreRender")
    eq(hooks.PostDrawEffects.RenderWidgets, RenderWidgets, "the pass did not go back with the HUD hidden")
    eq(M.widgets, nil, "still drawn after a HUD that is not drawn")
    convars.cl_drawhud = "1"
    frame = frame + 1
    run("PreRender")
    eq(hooks.PostDrawEffects.RenderWidgets, nil, "not moved again with the HUD back")
elseif scenario == "main_view" then
    -- After the HUD the pass and its widgets see the main view RenderScene gave, and the globals come back after.
    local origin, ang = {x = 10, y = 20, z = 64}, angle(14, 30, 0)
    run("PreRender")
    run("RenderScene", origin, ang, 75)
    run("PostDrawHUD")
    eq(drawn[1].pos, origin, "the pass saw another view's position")
    eq(drawn[1].ang, ang, "the pass saw another view's angles")
    eq(drawn[1].vec.z, ang.Forward().z, "EyeVector was not the main view's")
    eq(EyePos(), HUD_POS, "EyePos not restored")
    eq(EyeAngles(), HUD_ANG, "EyeAngles not restored")
    -- A frame whose main view was not seen (RenderScene answered by another hook) draws with what GMod gives.
    frame = frame + 1
    run("PostDrawHUD")
    eq(drawn[2].ang, HUD_ANG, "a stale main view was used")
    -- An error in the pass still restores the globals.
    hooks.PostDrawEffects = {RenderWidgets = function() error("widget failed") end}
    frame = frame + 1
    run("PreRender") run("RenderScene", origin, ang, 75)
    local ok = pcall(run, "PostDrawHUD")
    assert(not ok, "the pass's error was swallowed")
    eq(EyeAngles(), HUD_ANG, "EyeAngles not restored after an error")
elseif scenario == "released" then
    -- The last widget removed: the moved pass is let go; another widget keeps it.
    run("PreRender")
    local a, b = {valid = true, IsWidget = function() return true end}, {valid = true, IsWidget = function() return true end}
    all = {a, b}
    run("EntityRemoved", a)
    assert(M.widgets ~= nil, "let go while a widget remained")
    all = {a}
    run("EntityRemoved", a)
    eq(M.widgets, nil, "kept after the last widget")
    run("PostDrawHUD")
    eq(#drawn, 0, "drawn with no widget left")
    -- Not a widget: nothing changes.
    hook.Add("PostDrawEffects", "RenderWidgets", RenderWidgets)
    run("PreRender")
    run("EntityRemoved", {valid = true, IsWidget = function() return false end})
    assert(M.widgets ~= nil, "a removed prop let the pass go")
elseif scenario == "discs" then
    -- Ragdoll Mover's setting: switched once its gizmo exists, put back at the session's end; a player's 1 stays.
    assert(timers["NativeLoaderToolOverlays.Discs"], "no check for Ragdoll Mover")
    timers["NativeLoaderToolOverlays.Discs"]()
    eq(#changes, 0, "switched before Ragdoll Mover made its setting")
    convars.ragdollmover_disc_old = "0"
    RAGDOLLMOVER = {}
    timers["NativeLoaderToolOverlays.Discs"]()
    eq(#changes, 0, "switched before the gizmo existed (its callback reads the gizmo)")
    RAGDOLLMOVER[me] = {Axis = {valid = true}}
    timers["NativeLoaderToolOverlays.Discs"]()
    eq(convars.ragdollmover_disc_old, "1", "the discs were not switched to the plain drawing")
    eq(timers["NativeLoaderToolOverlays.Discs"], nil, "the check kept running")
    run("ShutDown")
    eq(convars.ragdollmover_disc_old, "0", "the setting was not put back at the end")
    -- A player who chose the plain discs keeps them, also after the session.
    changes = {}
    convars.ragdollmover_disc_old = "1"
    M.discSwitched = false
    M.Discs()
    run("ShutDown")
    eq(convars.ragdollmover_disc_old, "1", "the player's choice was changed")
    eq(#changes, 0, "the player's choice was written")
    -- The gizmo gone at the end: the setting stays on the plain discs rather than fail in Ragdoll Mover's callback.
    convars.ragdollmover_disc_old = "0"
    M.Discs()
    RAGDOLLMOVER[me].Axis.valid = false
    run("ShutDown")
    eq(convars.ragdollmover_disc_old, "1", "put back with no gizmo for Ragdoll Mover's callback")
else
    error("unknown scenario " .. tostring(scenario))
end
print("PASS " .. scenario)
