-- Tool overlays in the world under RTX (GitHub issues 27 and 29, ADR 0375). Documented in
-- nativeloader_tool_overlays.lua.md beside this file.
--
-- GMod draws its widgets (Edit Bones' bones, its move and scale arrows and rotation discs, and every add-on's widget
-- entities) from PostDrawEffects, inside the 3D scene. Under RTX that scene is path traced: the arrows vanished and
-- the rest did not draw over the character as the widgets ask. They are drawn after the HUD instead, over the
-- finished picture, as in a game without RTX; they still take the mouse the same way. With the HUD hidden
-- (cl_drawhud 0) the game draws no HUD at all, so the widgets stay where GMod puts them.
--
-- Ragdoll Mover (Workshop 104575630) draws its rotation discs with shaders of its own, which the path tracer cannot
-- run: the render guard leaves them out (ADR 0279), and drawn anyway they come out as white outlines (the shader reads
-- the distances it needs from the lighting a hidden model leaves behind). Its own earlier way of drawing them,
-- ragdollmover_disc_old, uses a plain material: in RTX sessions it is used while the setting is at its default, and
-- the setting is put back when the session ends.

-- ADR 0206: nothing in a start where this machine's loader did not activate RTX (NativeLoaderRTXStart, set by
-- !!!!nativeloader_engine_guard.lua, which runs first).
if NativeLoaderRTXStart and not NativeLoaderRTXStart() then return end
if not CLIENT then return end

local M = NativeLoaderToolOverlays or {}
NativeLoaderToolOverlays = M

-- ---- GMod's widgets after the HUD ----
local drawHud = GetConVar("cl_drawhud")
-- GMod's RenderWidgets while it is drawn after the HUD; nil while it stays in PostDrawEffects or there is none.
M.widgets = M.widgets
local function hudShown() return drawHud == nil or drawHud:GetBool() end

-- Each frame before anything draws: take GMod's widget pass out of the scene (widget.lua adds it again whenever a
-- widget is created), or give it back while the HUD is hidden.
function M.Place()
    local effects = hook.GetTable().PostDrawEffects
    local fn = effects and effects.RenderWidgets
    if hudShown() then
        if fn ~= nil then
            hook.Remove("PostDrawEffects", "RenderWidgets")
            M.widgets = fn
        end
    elseif M.widgets ~= nil then
        if fn == nil then hook.Add("PostDrawEffects", "RenderWidgets", M.widgets) end
        M.widgets = nil
    end
end
-- The main view, from RenderScene: after the HUD, EyePos() and EyeAngles() can answer another view than the one the
-- player sees (measured in the PoC: the overlay 14 degrees of pitch off), and GMod's widget pass and its widgets read
-- them. They answer the main view's while the pass draws.
M.view = M.view or {}
function M.Scene(origin, angles, fov)
    local v = M.view
    v.origin, v.angles, v.fov, v.frame = origin, angles, fov, FrameNumber()
end
local function drawWithMainView(fn)
    local v = M.view
    if v.frame ~= FrameNumber() or v.origin == nil or v.angles == nil then return fn() end
    local eyePos, eyeAngles, eyeVector = EyePos, EyeAngles, EyeVector
    local origin, angles = v.origin, v.angles
    EyePos = function() return origin end
    EyeAngles = function() return angles end
    EyeVector = function() return angles:Forward() end
    local ok, err = pcall(fn)
    EyePos, EyeAngles, EyeVector = eyePos, eyeAngles, eyeVector
    if not ok then error(err, 0) end
end
function M.Draw()
    local fn = M.widgets
    if fn ~= nil then drawWithMainView(fn) end
end
hook.Add("RenderScene", "NativeLoaderToolOverlays", M.Scene)
-- The last widget gone: widget.lua removes its pass, which is no longer in PostDrawEffects; let it go here too.
function M.Removed(ent)
    if M.widgets == nil or not IsValid(ent) or not ent.IsWidget or not ent:IsWidget() then return end
    timer.Simple(0, function()
        for _, other in ipairs(ents.GetAll()) do
            if other ~= ent and IsValid(other) and other.IsWidget and other:IsWidget() then return end
        end
        M.widgets = nil
    end)
end
hook.Add("PreRender", "NativeLoaderToolOverlays", M.Place)
hook.Add("PostDrawHUD", "NativeLoaderToolOverlays", M.Draw)
hook.Add("EntityRemoved", "NativeLoaderToolOverlays", M.Removed)

-- ---- Ragdoll Mover's rotation discs ----
local DISC_OLD = "ragdollmover_disc_old"
-- true once this session switched the discs to the plain drawing, so the end of the session puts the setting back.
M.discSwitched = M.discSwitched or false
-- Switch once Ragdoll Mover has made its setting and its gizmo: its own change callback reads the gizmo and fails
-- before the tool was first taken out.
function M.Discs()
    local cv = GetConVar(DISC_OLD)
    if cv == nil then return false end
    local mover = rawget(_G, "RAGDOLLMOVER")
    local own = istable(mover) and mover[LocalPlayer()]
    if not (istable(own) and IsValid(own.Axis)) then return false end
    if cv:GetString() == "0" then
        if cv.SetString then cv:SetString("1") else RunConsoleCommand(DISC_OLD, "1") end
        M.discSwitched = true
    end
    return true
end
timer.Create("NativeLoaderToolOverlays.Discs", 1, 0, function()
    if M.Discs() then timer.Remove("NativeLoaderToolOverlays.Discs") end
end)
-- Put back only while Ragdoll Mover's gizmo is still there for its change callback; otherwise the setting stays on its
-- plain discs, which also draw without RTX.
function M.ShutDown()
    if not M.discSwitched then return end
    local cv = GetConVar(DISC_OLD)
    local mover = rawget(_G, "RAGDOLLMOVER")
    local own = istable(mover) and mover[LocalPlayer()]
    if cv and cv:GetString() == "1" and istable(own) and IsValid(own.Axis) then
        if cv.SetString then cv:SetString("0") else RunConsoleCommand(DISC_OLD, "0") end
    end
    M.discSwitched = false
end
hook.Add("ShutDown", "NativeLoaderToolOverlays", M.ShutDown)
