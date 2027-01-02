-- GMod MCP bridge, client realm (tools/gmod_mcp; see bridge_cl.lua.md).
--
-- Written by the GMod MCP server to data/gmod_mcp/bridge_cl.txt and loaded with RunString on the local client of a
-- game this copy hosts: by the server bridge (SendLua) or by the Lua channel. It registers no console command and no
-- network string. It holds a camera, hides the HUD for screenshots, draws NPCs' speech bubbles and reads client
-- settings; the server's snippets call it and read the results from data files.

GMODMCP = GMODMCP or {}
local M = GMODMCP
M.VERSION = 2
M.REALM = "client"
M.bubbles = M.bubbles or {}

local function vec(t, default)
    if isvector(t) then return t end
    if istable(t) then
        return Vector(tonumber(t[1] or t.x) or 0, tonumber(t[2] or t.y) or 0, tonumber(t[3] or t.z) or 0)
    end
    return default
end

local function ang(t, default)
    if isangle(t) then return t end
    if istable(t) then
        return Angle(tonumber(t[1] or t.p) or 0, tonumber(t[2] or t.y) or 0, tonumber(t[3] or t.r) or 0)
    end
    return default
end

function M.Hello()
    local p = LocalPlayer()
    return { version = M.VERSION, realm = "client", map = game.GetMap(), width = ScrW(), height = ScrH(),
             player = IsValid(p) and p:EntIndex() or nil, view = M.view ~= nil, hud_hidden = M.hudHidden or false,
             fps = math.Round(1 / math.max(RealFrameTime(), 1e-4), 1) }
end

-- Speech bubbles over an entity, drawn on this screen for `seconds`.
function M.Bubble(index, text, seconds)
    M.bubbles[index] = { text = tostring(text), untilT = CurTime() + (tonumber(seconds) or 4) }
end

hook.Add("HUDPaint", "gmod_mcp_bubbles", function()
    for index, b in pairs(M.bubbles) do
        local e = Entity(index)
        if not IsValid(e) or CurTime() > b.untilT then
            M.bubbles[index] = nil
        else
            local top = e:GetPos() + Vector(0, 0, e:OBBMaxs().z + 14)
            local s = top:ToScreen()
            if s.visible then
                draw.WordBox(6, s.x, s.y, b.text, "DermaDefaultBold", Color(0, 0, 0, 210), color_white,
                             TEXT_ALIGN_CENTER, TEXT_ALIGN_BOTTOM)
            end
        end
    end
end)

-- The HUD and the view model, hidden for a clean picture (screenshots) or shown again.
function M.HideHUD(on)
    M.hudHidden = on and true or false
    if on then
        hook.Add("HUDShouldDraw", "gmod_mcp_hud", function() return false end)
        hook.Add("PreDrawViewModel", "gmod_mcp_hud", function() return true end)
        gui.EnableScreenClicker(false)
    else
        hook.Remove("HUDShouldDraw", "gmod_mcp_hud")
        hook.Remove("PreDrawViewModel", "gmod_mcp_hud")
    end
    return { hud_hidden = M.hudHidden }
end

-- A held camera: View{pos=, ang=, fov=, hide_hud=}; ViewOff() lets the player's own view back.
function M.View(o)
    o = o or {}
    local p = LocalPlayer()
    local origin = vec(o.pos) or (IsValid(p) and p:EyePos()) or Vector()
    local angles = ang(o.ang)
    if not angles and o.at then
        angles = (vec(o.at, origin) - origin):Angle()
    end
    angles = angles or (IsValid(p) and p:EyeAngles()) or Angle()
    M.view = { origin = origin, angles = angles, fov = math.Clamp(tonumber(o.fov) or 75, 10, 150) }
    hook.Add("CalcView", "gmod_mcp_view", function()
        local v = M.view
        if v then return { origin = v.origin, angles = v.angles, fov = v.fov, drawviewer = true } end
    end)
    if o.hide_hud ~= false then M.HideHUD(true) end
    return { view = { pos = M.view.origin, ang = M.view.angles, fov = M.view.fov } }
end

function M.ViewOff()
    M.view = nil
    hook.Remove("CalcView", "gmod_mcp_view")
    M.HideHUD(false)
    return { view = false }
end

function M.ConVars(names)
    local out = {}
    for _, name in ipairs(istable(names) and names or {}) do
        local c = GetConVar(tostring(name))
        if c then
            out[#out + 1] = { name = c:GetName(), value = c:GetString(), default = c:GetDefault(),
                              help = c:GetHelpText(), cheat = c:IsFlagSet(FCVAR_CHEAT),
                              replicated = c:IsFlagSet(FCVAR_REPLICATED), archive = c:IsFlagSet(FCVAR_ARCHIVE),
                              userinfo = c:IsFlagSet(FCVAR_USERINFO), min = c:GetMin(), max = c:GetMax() }
        else
            out[#out + 1] = { name = tostring(name), missing = true }
        end
    end
    return { realm = "client", convars = out }
end

function M.Unload()
    M.ViewOff()
    M.bubbles = {}
    hook.Remove("HUDPaint", "gmod_mcp_bubbles")
    GMODMCP = nil
    return { unloaded = true }
end
