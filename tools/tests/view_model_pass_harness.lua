-- ADR 0385: runs the companion's nativeloader_view_model_pass.lua (client) in a mocked Garry's Mod and checks which
-- screen reads it moves after the view models and which 2D draws it leaves out. Usage:
-- luajit view_model_pass_harness.lua <repo> <scenario>
local repo, scenario = arg[1], arg[2]
local function fail(fmt, ...) io.stdout:write("FAIL " .. scenario .. ": " .. string.format(fmt, ...) .. "\n") os.exit(1) end
local function check(cond, fmt, ...) if not cond then fail(fmt, ...) end end

local calls = {}       -- native calls, in order: "<api>(<first arg>)"
local callers = {}     -- for each native call: the Lua source the guard's wrapper would see as its caller
local said = {}
local hooks = {}
local target = nil     -- the bound render target (nil: the screen)
local settings = { nativeloader_guard_view_models = "1", nativeloader_guard = "1", nativeloader_guard_scene_ui = "1" }

local function recorder(api)
    return function(...)
        local info = debug.getinfo(2, "S")
        calls[#calls + 1] = api .. "(" .. tostring((...)) .. ")"
        callers[#callers + 1] = info and info.source or "?"
        if api == "render.UpdatePowerOfTwoTexture" then return "pow2-texture" end
    end
end
_G.CLIENT = true
_G.isfunction = function(v) return type(v) == "function" end
_G.istable = function(v) return type(v) == "table" end
-- As in Garry's Mod, inside a render target ScrW and ScrH answer the target's size.
_G.ScrW = function() return target and target:Width() or 1920 end
_G.ScrH = function() return target and target:Height() or 1080 end
_G.MsgN = function(text) said[#said + 1] = text end
_G.print = function(text) said[#said + 1] = text end
_G.unpack = unpack
_G.render = {
    GetRenderTarget = function() return target end,
    GetPowerOfTwoTexture = function() return "pow2-texture" end,
}
for _, api in ipairs({ "UpdateScreenEffectTexture", "UpdateRefractTexture", "UpdatePowerOfTwoTexture",
    "UpdateFullScreenDepthTexture", "CopyRenderTargetToTexture", "DrawScreenQuad", "DrawScreenQuadEx",
    "DrawTextureToScreen", "DrawTextureToScreenRect" }) do
    render[api] = recorder("render." .. api)
end
_G.surface = {}
for _, api in ipairs({ "DrawRect", "DrawTexturedRect", "DrawTexturedRectUV", "DrawTexturedRectRotated", "DrawText",
    "DrawPoly", "DrawLine", "DrawOutlinedRect", "DrawCircle", "SetDrawColor", "SetAlphaMultiplier" }) do
    surface[api] = recorder("surface." .. api)
end
-- The add-on's draw colour and alpha multiplier before the scene is composited (ADR 0431 puts them back).
surface.GetDrawColor = function() return { r = 10, g = 20, b = 30, a = 40 } end
surface.GetAlphaMultiplier = function() return 0.5 end
_G.cam = { Start2D = recorder("cam.Start2D"), End2D = recorder("cam.End2D"), Start3D2D = recorder("cam.Start3D2D"),
    End3D2D = recorder("cam.End3D2D") }
_G.hook = { Add = function(event, name, fn) hooks[event] = hooks[event] or {} hooks[event][name] = fn end }
_G.concommand = { Add = function() end }
_G.util = { TableToJSON = function() return "{}" end }
local function convar(name) return { GetBool = function() return settings[name] ~= "0" end } end
_G.CreateClientConVar = function(name) return convar(name) end
_G.GetConVar = function(name) return convar(name) end
_G.NativeLoaderRTXStart = function() return scenario ~= "no-rtx" end
local refuses = scenario == "guard-refuses"
_G.NativeLoaderRenderGuard = { WouldRefuse = function(level)
    -- The function `level` frames above the caller of this one is the add-on, as in the guard.
    local info = debug.getinfo(level + 2, "S")
    _G.WOULD_REFUSE_SOURCE = info and info.source
    return refuses
end }

local chunk, err = loadfile(repo .. "/companion/nativeloader/lua/autorun/client/nativeloader_view_model_pass.lua")
if not chunk then fail("cannot load: %s", tostring(err)) end
chunk()
local M = _G.NativeLoaderViewModelPass

if scenario == "no-rtx" then
    check(M == nil, "loaded in a start without RTX")
    check(hooks.PreRender == nil, "hooks added without RTX")
    io.stdout:write("PASS " .. scenario .. "\n") os.exit(0)
end
check(M ~= nil, "no NativeLoaderViewModelPass")

local function fire(event, ...) for _, fn in pairs(hooks[event] or {}) do fn(...) end end
-- An add-on's code, with its own chunk name, so the callers can be told apart.
local addon = assert(load([[
local api = ...
-- Statements, not tail calls: a tail call would leave no frame of this chunk to name.
return function(kind, a)
    local out
    if kind == "read" then render.UpdateScreenEffectTexture(a) end
    if kind == "refract" then render.UpdateRefractTexture() end
    if kind == "pow2" then out = render.UpdatePowerOfTwoTexture() end
    if kind == "copy" then render.CopyRenderTargetToTexture(a) end
    if kind == "quad" then render.DrawScreenQuad() end
    if kind == "2d" then cam.Start2D() surface.DrawRect(0, 0, 10, 10) cam.End2D() end
    if kind == "text3d" then surface.DrawText("x") end
    if kind == "box3d" then cam.Start3D2D(a) surface.DrawRect(0, 0, 10, 10) surface.DrawText("x") cam.End3D2D() end
    return out
end
]], "@lua/autorun/client/fake_addon.lua"))()
-- Garry's Mod's draw library: a site in it is not the add-on's. The add-on calls it as a statement, as above.
local drawLibrary = assert(load([[
return function() surface.DrawRect(0, 0, 4, 4) end
]], "@lua/includes/modules/draw.lua"))()
local viaLibrary = assert(load([[
local library = ...
return function() library() return nil end
]], "@lua/autorun/client/fake_library_user.lua"))(drawLibrary)
local function count(api) local n = 0 for _, c in ipairs(calls) do if c:find(api, 1, true) == 1 then n = n + 1 end end return n end
local function saidAbout(text) for _, line in ipairs(said) do if line:find(text, 1, true) then return line end end end
-- Calls of `api` made by `source` (a part of the caller's chunk name): the add-on's, or this file's own.
local function countFrom(api, source)
    local n = 0
    for i, c in ipairs(calls) do
        if c:find(api, 1, true) == 1 and callers[i]:find(source, 1, true) then n = n + 1 end
    end
    return n
end
local function indexOf(api) for i, c in ipairs(calls) do if c:find(api, 1, true) == 1 then return i end end end

if scenario == "world-read" then
    fire("PreRender")
    addon("read", 1)
    check(count("render.UpdateScreenEffectTexture") == 0, "the read was made before the view models")
    fire("PreDrawViewModels")
    fire("PreDrawEffects")
    check(calls[1] == "render.UpdateScreenEffectTexture(1)", "not made after the view models with its index: %s", tostring(calls[1]))
    local line = saidAbout("made after them")
    check(line and line:find("lua/autorun/client/fake_addon.lua:", 1, true), "the add-on was not named: %s", tostring(line))
    check(M.stats.moved == 1, "moved %d", M.stats.moved)
elseif scenario == "view-reads-in-order" then
    fire("PreRender") fire("PreDrawViewModels")
    addon("refract") addon("read", 0) addon("copy", "tex")
    check(#calls == 0, "%d reads made inside the view model pass", #calls)
    fire("PreDrawEffects")
    check(calls[1] == "render.UpdateRefractTexture(nil)" and calls[2] == "render.UpdateScreenEffectTexture(0)"
        and calls[3] == "render.CopyRenderTargetToTexture(tex)", "order: %s", table.concat(calls, ", "))
elseif scenario == "target-bound" then
    fire("PreRender") fire("PreDrawViewModels")
    target = { Width = function() return 256 end, Height = function() return 256 end }
    addon("read", 0) addon("2d")
    check(count("render.UpdateScreenEffectTexture") == 1, "a read inside a target was moved")
    check(count("surface.DrawRect") == 1, "a 2D draw into a 256 x 256 target was left out")
elseif scenario == "view-2d-dropped" then
    fire("PreRender") fire("PreDrawViewModels")
    addon("2d") addon("quad")
    check(count("surface.DrawRect") == 0 and count("render.DrawScreenQuad") == 0, "2D drawn into the screen: %s", table.concat(calls, ", "))
    check(count("cam.Start2D") == 1 and count("cam.End2D") == 1, "the 2D camera itself was left out")
    check(saidAbout("left out"), "the dropped draw was not named")
    target = { Width = function() return 1920 end, Height = function() return 1080 end }
    addon("quad")
    check(count("render.DrawScreenQuad") == 0, "a 2D draw into a target of the screen's size was drawn")
elseif scenario == "world-2d-named" then
    fire("PreRender")
    addon("2d")
    check(count("surface.DrawRect") == 1, "a 2D draw before the view models was left out")
    check(saidAbout("not path traced in those frames"), "it was not named")
elseif scenario == "perspective-text" then
    fire("PreRender") fire("PreDrawViewModels")
    addon("text3d")
    check(count("surface.DrawText") == 1, "a perspective (3D2D) text draw was left out")
elseif scenario == "after-view-models" then
    fire("PreRender") fire("PreDrawViewModels") fire("PreDrawEffects")
    addon("read", 0) addon("2d")
    check(count("render.UpdateScreenEffectTexture") == 1 and count("surface.DrawRect") == 1, "calls after the view models changed")
elseif scenario == "guard-refuses" then
    fire("PreRender") fire("PreDrawViewModels")
    addon("read", 0) addon("2d")
    check(count("render.UpdateScreenEffectTexture") == 1, "a read the guard refuses was moved instead of reaching it")
    check(count("surface.DrawRect") == 1, "a draw the guard refuses was left out instead of reaching it")
    check(_G.WOULD_REFUSE_SOURCE == "@lua/autorun/client/fake_addon.lua", "the guard was asked about %s", tostring(_G.WOULD_REFUSE_SOURCE))
    for i, source in ipairs(callers) do
        if calls[i]:find("render.UpdateScreenEffectTexture", 1, true) or calls[i]:find("surface.DrawRect", 1, true) then
            check(source == "@lua/autorun/client/fake_addon.lua", "the guard would see %s as the caller of %s", source, calls[i])
        end
    end
elseif scenario == "switch-off" then
    settings.nativeloader_guard_view_models = "0"
    fire("PreRender") fire("PreDrawViewModels")
    addon("read", 0) addon("2d")
    check(count("render.UpdateScreenEffectTexture") == 1 and count("surface.DrawRect") == 1, "the setting did not turn it off")
elseif scenario == "target-views" then
    fire("PreRender")
    addon("read", 0)
    target = { Width = function() return 512 end, Height = function() return 512 end }
    fire("PreDrawViewModels") fire("PreDrawEffects") -- a render.RenderView into a target
    check(count("render.UpdateScreenEffectTexture") == 0, "a view into a target flushed the main view's reads")
    target = nil
    fire("PreDrawViewModels") fire("PreDrawEffects")
    check(count("render.UpdateScreenEffectTexture") == 1, "the main view did not flush")
elseif scenario == "power-of-two" then
    fire("PreRender")
    check(addon("pow2") == "pow2-texture", "a moved UpdatePowerOfTwoTexture did not answer its texture")
    check(count("render.UpdatePowerOfTwoTexture") == 0, "it was made before the view models")
elseif scenario == "dispatcher-first" then
    -- The render guard runs BeforeEvent before every callback of the event: an add-on's PreDrawEffects callback that
    -- runs before this file's own hook finds the window closed.
    local before = NativeLoaderRenderGuard.BeforeEvent
    check(istable(before) and before.PreRender and before.PreDrawViewModels and before.PreDrawEffects and before.PostRender,
        "BeforeEvent was not filled in")
    before.PreRender() before.PreDrawViewModels()
    addon("read", 3)
    before.PreDrawEffects()
    check(calls[1] == "render.UpdateScreenEffectTexture(3)", "the read was not made when the view models ended")
    addon("2d") addon("read", 4)
    check(count("surface.DrawRect") == 1, "an add-on's 2D in PreDrawEffects was left out")
    check(calls[#calls] == "render.UpdateScreenEffectTexture(4)", "an add-on's read in PreDrawEffects was moved")
elseif scenario == "same-frame-begin" then
    _G.FrameNumber = function() return 7 end
    NativeLoaderRenderGuard.BeforeEvent.PreRender()
    addon("read", 5)
    fire("PreRender") -- the hook after the dispatcher's step, in the same frame: the queue stays
    fire("PreDrawEffects")
    check(count("render.UpdateScreenEffectTexture") == 1, "a read queued before the frame's own hook was lost")
elseif scenario == "hud-closes" then
    -- A frame without PreDrawEffects with the screen bound: the window ends before post-processing and the HUD.
    fire("PreRender") fire("PreDrawViewModels")
    addon("read", 6)
    fire("PreDrawHUD")
    check(count("render.UpdateScreenEffectTexture") == 1, "PreDrawHUD did not make the read")
    addon("2d")
    check(countFrom("surface.DrawRect", "fake_addon") == 1, "the HUD's 2D was left out")
    check(NativeLoaderRenderGuard.BeforeEvent.PreDrawHUD and NativeLoaderRenderGuard.BeforeEvent.RenderScreenspaceEffects,
        "the dispatcher's steps for post-processing and the HUD are missing")
elseif scenario == "post-render" then
    fire("PreRender")
    addon("read", 0)
    fire("PostRender")
    check(count("render.UpdateScreenEffectTexture") == 1, "PostRender did not make a read left over")
elseif scenario == "bounded" then
    fire("PreRender")
    for i = 1, 70 do addon("read", i) end
    check(count("render.UpdateScreenEffectTexture") == 70 - M.MAX_QUEUE, "past the queue's bound the reads were not made at once")
    fire("PreDrawEffects")
    check(count("render.UpdateScreenEffectTexture") == 70, "%d of 70 reads made", count("render.UpdateScreenEffectTexture"))
elseif scenario == "sky-2d-dropped" then
    -- ADR 0431: an add-on's tag drawn from a renderables hook without checking isDraw3DSkybox.
    fire("PreRender")
    fire("PreDrawOpaqueRenderables", false, false, true)
    addon("2d") addon("box3d", "pos") addon("quad")
    check(countFrom("surface.DrawRect", "fake_addon") == 0 and count("surface.DrawText") == 0
        and count("render.DrawScreenQuad") == 0, "2D drawn in the 3D skybox pass: %s", table.concat(calls, ", "))
    check(count("cam.Start3D2D") == 1 and count("cam.End3D2D") == 1, "the 3D2D camera itself was left out")
    check(saidAbout("3D skybox pass left out"), "the left-out draw was not named")
    check(M.stats.sky == 4, "sky count %d", M.stats.sky)
    fire("PostDrawTranslucentRenderables", false, false, false)
    addon("box3d", "pos")
    check(countFrom("surface.DrawRect", "fake_addon") == 1 and count("surface.DrawText") == 1,
        "the main view's 3D2D tag was not drawn")
    addon("2d")
    check(countFrom("surface.DrawRect", "fake_addon") == 2, "the main view's 2D before the view models was left out")
elseif scenario == "sky-from-dispatcher" then
    -- The render guard's dispatcher runs BeforeEvent with the event's arguments before every callback.
    local before = NativeLoaderRenderGuard.BeforeEvent
    check(before.PreDrawOpaqueRenderables and before.PostDrawOpaqueRenderables and before.PreDrawTranslucentRenderables
        and before.PostDrawTranslucentRenderables, "BeforeEvent has no renderables steps")
    before.PreRender()
    before.PostDrawTranslucentRenderables(false, false, true)
    addon("box3d")
    check(countFrom("surface.DrawRect", "fake_addon") == 0, "a 3D2D draw in the skybox pass was drawn")
    -- On a map with a 2D sky the main view's calls have bDrawingSkybox (the second argument) true: not the pass.
    before.PostDrawTranslucentRenderables(false, true, false)
    addon("box3d")
    check(countFrom("surface.DrawRect", "fake_addon") == 1, "bDrawingSkybox was taken for the 3D skybox pass")
elseif scenario == "sky-target" then
    fire("PreRender")
    fire("PreDrawTranslucentRenderables", false, false, true)
    target = { Width = function() return 256 end, Height = function() return 256 end }
    addon("2d")
    check(countFrom("surface.DrawRect", "fake_addon") == 1, "2D into a 256 x 256 target in the skybox pass was left out")
elseif scenario == "sky-switch-off" then
    settings.nativeloader_guard_scene_ui = "0"
    fire("PreRender")
    fire("PreDrawOpaqueRenderables", false, false, true)
    addon("box3d")
    check(countFrom("surface.DrawRect", "fake_addon") == 1, "nativeloader_guard_scene_ui 0 did not turn it off")
elseif scenario == "sky-reset" then
    fire("PreRender")
    fire("PostDrawTranslucentRenderables", false, false, true)
    fire("PreRender") -- the next frame
    addon("box3d")
    check(countFrom("surface.DrawRect", "fake_addon") == 1, "the skybox pass outlived its frame")
    fire("PostDrawTranslucentRenderables", false, false, true)
    fire("PreDrawViewModels")
    addon("box3d")
    check(countFrom("surface.DrawRect", "fake_addon") == 2, "the skybox pass reached into the view models")
elseif scenario == "scene-composited" then
    fire("PreRender") fire("PreDrawViewModels") fire("PreDrawEffects")
    -- GMod's order: PreDrawEffects, RenderScreenspaceEffects, PostDrawEffects, PreDrawHUD.
    fire("RenderScreenspaceEffects") fire("PostDrawEffects")
    check(count("surface.DrawRect") == 0, "composited before the effects were drawn")
    fire("PreDrawHUD")
    check(countFrom("surface.DrawRect", "nativeloader_view_model_pass") == 1, "the scene was not composited: %s",
        table.concat(calls, ", "))
    check(calls[indexOf("surface.DrawRect")] == "surface.DrawRect(0)", "not the corner pixel")
    check(count("cam.Start2D") == 1 and count("cam.End2D") == 1, "not inside cam.Start2D")
    local i = indexOf("surface.DrawRect")
    check(calls[i - 1] == "surface.SetDrawColor(0)" and calls[i - 2] == "surface.SetAlphaMultiplier(1)",
        "not drawn all but transparent: %s", table.concat(calls, ", "))
    check(calls[#calls] == "surface.SetDrawColor(10)" and calls[#calls - 1] == "surface.SetAlphaMultiplier(0.5)",
        "the add-on's colour and alpha multiplier were not put back: %s", table.concat(calls, ", "))
    check(M.stats.composited == 1, "composited %d", M.stats.composited)
elseif scenario == "scene-once" then
    fire("PreRender")
    NativeLoaderRenderGuard.BeforeEvent.PreDrawHUD()
    fire("RenderScreenspaceEffects") fire("PreDrawHUD")
    check(count("surface.DrawRect") == 1, "composited %d times in one frame", count("surface.DrawRect"))
    fire("PreRender") fire("PreDrawHUD")
    check(count("surface.DrawRect") == 2, "not composited in the next frame")
elseif scenario == "scene-vr" then
    _G.NLVR = {}
    fire("PreRender") fire("RenderScreenspaceEffects") fire("PreDrawHUD")
    check(count("surface.DrawRect") == 0, "composited while VR runs")
elseif scenario == "scene-target" then
    fire("PreRender")
    target = { Width = function() return 512 end, Height = function() return 512 end }
    fire("PreDrawHUD")
    check(count("surface.DrawRect") == 0, "composited into a render target")
    target = nil
    fire("PreDrawHUD")
    check(count("surface.DrawRect") == 1, "PreDrawHUD did not composite the main view")
elseif scenario == "scene-switch-off" then
    settings.nativeloader_guard_scene_ui = "0"
    fire("PreRender") fire("RenderScreenspaceEffects") fire("PreDrawHUD")
    check(count("surface.DrawRect") == 0, "nativeloader_guard_scene_ui 0 did not turn it off")
elseif scenario == "scene-after-reads" then
    -- A read moved after the view models is made before the image is composited.
    fire("PreRender")
    addon("read", 8)
    fire("PreDrawHUD")
    local read, drawn = indexOf("render.UpdateScreenEffectTexture"), indexOf("surface.DrawRect")
    check(read and drawn and read < drawn, "order: %s", table.concat(calls, ", "))
elseif scenario == "named-past-the-library" then
    -- A draw that comes through draw.RoundedBox names the add-on that called draw.lua, not draw.lua.
    fire("PreRender")
    fire("PreDrawOpaqueRenderables", false, false, true)
    cam.Start3D2D() viaLibrary() cam.End3D2D()
    local line = saidAbout("3D skybox pass left out")
    check(line and line:find("lua/autorun/client/fake_library_user.lua:", 1, true), "named: %s", tostring(line))
else
    fail("unknown scenario")
end
io.stdout:write("PASS " .. scenario .. "\n")
