-- Path tracing through the view models (the QoL round of 2026-12-10, items 7 and 9; ADR 0385) and through the whole
-- 3D scene (the user's report of 2026-12-20; ADR 0431). The RTX runtime path traces a frame up to its first 2D draw
-- into the screen or its first read of the screen, and rasterizes everything drawn after it (docs/RESEARCH.md, R25).
-- A read or 2D draw made before the player's view models, or while they are drawn, therefore leaves them unlit, a
-- magnified scope's lens black, and when it falls between a gun and its attachments the attachments are laid over the
-- gun out of place (a suppressor in front of the front sight). The RTX fixes' ARC9 patch moved ARC9's own reads after
-- the view models (R25); any other add-on could still do it.
--
-- In RTX starts, from the frame's start (PreRender) until its view models are drawn (PreDrawEffects, main view only):
--   * a read of the screen (render.UpdateScreenEffectTexture, UpdateRefractTexture, UpdatePowerOfTwoTexture,
--     UpdateFullScreenDepthTexture, CopyRenderTargetToTexture) while the screen is bound is made after the view models
--     instead, in the order it was asked; the add-on's texture then holds the frame up to there;
--   * while the view models are drawn (from PreDrawViewModels), a 2D draw into the screen or a target of its size
--     (surface's draws, render.DrawScreenQuad, DrawScreenQuadEx, DrawTextureToScreen, DrawTextureToScreenRect) is left
--     out: 2D belongs in a render target there, and on the screen it would end path tracing between the gun's parts.
--     Before the view models such a draw is left as it is (it may be an add-on's effect) and only named.
-- And, from ADR 0431:
--   * in the 3D skybox pass (the four renderables hooks with their third argument, isDraw3DSkybox, true; it comes
--     before the world), the same 2D draws are left out, surface's draws inside cam.Start3D2D too. An add-on that
--     draws tags or overlays from those hooks without checking that argument meant the main view, where it draws them
--     again; in the skybox pass a draw the runtime took for UI ended path tracing for the whole frame, and a 3D2D
--     label it path traces lands in the sky;
--   * once the 3D scene is drawn, effects included (PreDrawHUD, which comes after PostDrawEffects; the screen bound),
--     the path-traced image is composited by a one-pixel, all but transparent 2D draw the runtime takes for UI: from
--     there every HUD draw, a tilted 3D HUD's too, lies over the image. Since runtime patch 0143 a UI texture in a
--     perspective (3D2D) draw no longer ends path tracing, so without this a 3D HUD drawn before the frame's first 2D
--     draw would be path traced into the world instead of drawn over it. Not while VR runs.
-- Each call site is named once on the console. nativeloader_guard_view_models 0 turns the first two off,
-- nativeloader_guard_scene_ui 0 the last two. Documented in nativeloader_view_model_pass.lua.md.
if NativeLoaderRTXStart and not NativeLoaderRTXStart() then return end
if not CLIENT or NativeLoaderViewModelPass then return end

local setting = CreateClientConVar("nativeloader_guard_view_models", "1", true, false,
    "Keep add-ons' screen reads and 2D draws from ending path tracing before or inside the view models (RTX)")
local sceneSetting = CreateClientConVar("nativeloader_guard_scene_ui", "1", true, false,
    "Leave add-ons' 2D drawing out of the 3D skybox pass and composite the path-traced image once the 3D scene is drawn (RTX)")
local guard = GetConVar("nativeloader_guard")

local M = { stats = { moved = 0, dropped = 0, named = 0, sky = 0, composited = 0 }, sites = {}, MAX_QUEUE = 64,
    MAX_SITES = 128 }
NativeLoaderViewModelPass = M

local native = { render = {}, surface = {} }
for name, fn in pairs(render) do native.render[name] = fn end
for name, fn in pairs(surface) do native.surface[name] = fn end

local phase = "none" -- "world": before the view models; "view": while they are drawn
local queue = {}
local busy = false
-- The 3D skybox pass: the renderables hooks' third argument. Their second, bDrawingSkybox, is true in the main view on
-- maps with a 2D sky (docs/RESEARCH.md) and says nothing about the pass.
local sky3D = false
local composited = false

local function on()
    return setting:GetBool() and (guard == nil or guard:GetBool())
end
local function sceneOn()
    return sceneSetting:GetBool() and (guard == nil or guard:GetBool())
end

local function screenBound()
    local get = native.render.GetRenderTarget
    if not get then return true end
    local ok, target = pcall(get)
    return ok and target == nil
end

-- The screen's size, read while the screen is bound: inside a render target ScrW and ScrH answer the target's size.
local screenW, screenH = ScrW(), ScrH()
local function screenSized()
    local get = native.render.GetRenderTarget
    if not get then return true end
    local ok, target = pcall(get)
    if not ok then return false end
    if target == nil then return true end
    local sized, w, h = pcall(function() return target:Width(), target:Height() end)
    return sized and w == screenW and h == screenH
end

-- The first Lua caller outside this file and Garry's Mod's own libraries (draw.RoundedBox's draw.lua, Derma and its
-- skins), as "path:line": the add-on that asked for the draw. Failing that, the first caller outside this file.
local here = debug.getinfo(1, "S").source
local LIBRARIES = { "lua/includes/", "lua/derma/", "lua/skins/", "lua/vgui/" }
local function caller()
    local first
    for level = 3, 16 do
        local info = debug.getinfo(level, "Sl")
        if not info then break end
        if info.what ~= "C" and info.source ~= here then
            local src = tostring(info.short_src or info.source or "?"):gsub("\\", "/")
            local at = src:find("/lua/", 1, true)
            if at then src = src:sub(at + 1) end
            local site = src .. ":" .. tostring(info.currentline or 0)
            first = first or site
            local library = false
            for _, prefix in ipairs(LIBRARIES) do
                if src:sub(1, #prefix) == prefix then library = true break end
            end
            if not library then return site end
        end
    end
    return first or "<unknown>"
end

local SAID = {
    moved = "read of the screen before the view models made after them, so they stay path traced",
    dropped = "2D draw into the screen while the view models are drawn left out (it ended path tracing between a gun and its attachments)",
    named = "2D draw into the screen before the view models: they are not path traced in those frames",
    sky = "2D draw in the 3D skybox pass left out (there it ended path tracing for the whole frame; the main view draws it)",
}
local siteCount = 0
local function name(kind, api, source)
    local key = kind .. "|" .. api .. "|" .. source
    if M.sites[key] or siteCount >= M.MAX_SITES then return end
    siteCount = siteCount + 1
    M.sites[key] = { kind = kind, api = api, source = source }
    local what = kind == "sky" and "RTX scene" or "RTX view models"
    MsgN("[nativeloader] " .. what .. ": " .. api .. ": " .. SAID[kind] .. " (" .. source .. ")")
end

-- Reads: deferred while the window is open and the screen is bound.
-- The render guard's own refusal comes first: what it refuses reaches it with the add-on still its caller (a tail call
-- leaves no frame of this file between them).
local function refused()
    local g = NativeLoaderRenderGuard
    return g ~= nil and isfunction(g.WouldRefuse) and g.WouldRefuse(2) == true
end
local function read(api, fn)
    return function(...)
        if phase ~= "none" and not busy and on() and screenBound() and #queue < M.MAX_QUEUE and not refused() then
            queue[#queue + 1] = { fn = fn, args = { n = select("#", ...), ... } }
            M.stats.moved = M.stats.moved + 1
            name("moved", api, caller())
            if api == "render.UpdatePowerOfTwoTexture" and native.render.GetPowerOfTwoTexture then
                return native.render.GetPowerOfTwoTexture()
            end
            return
        end
        return fn(...)
    end
end
for _, api in ipairs({ "UpdateScreenEffectTexture", "UpdateRefractTexture", "UpdatePowerOfTwoTexture",
    "UpdateFullScreenDepthTexture", "CopyRenderTargetToTexture" }) do
    local fn = render[api]
    if isfunction(fn) then render[api] = read("render." .. api, fn) end
end

-- 2D draws into the screen: left out while the view models are drawn, named before them. surface's draws count only
-- inside cam.Start2D there: in cam.Start3D2D they are perspective draws in the world, which the runtime path traces
-- (with a UI texture too since runtime patch 0143). In the 3D skybox pass both are left out.
local depth2D, depth3D2D = 0, 0
for _, entry in ipairs({ { "Start2D", 1, false }, { "End2D", -1, false }, { "Start3D2D", 1, true },
    { "End3D2D", -1, true } }) do
    local fn, step, world = cam[entry[1]], entry[2], entry[3]
    if isfunction(fn) then
        cam[entry[1]] = function(...)
            if world then depth3D2D = math.max(depth3D2D + step, 0) else depth2D = math.max(depth2D + step, 0) end
            return fn(...)
        end
    end
end
local function draw(api, fn, needs2D)
    return function(...)
        if sky3D and not busy and (not needs2D or depth2D > 0 or depth3D2D > 0) and sceneOn() and screenSized()
            and not refused() then
            M.stats.sky = M.stats.sky + 1
            name("sky", api, caller())
            return
        end
        if phase ~= "none" and not busy and (not needs2D or depth2D > 0) and on() and screenSized() and not refused() then
            if phase == "view" then
                M.stats.dropped = M.stats.dropped + 1
                name("dropped", api, caller())
                return
            end
            M.stats.named = M.stats.named + 1
            name("named", api, caller())
        end
        return fn(...)
    end
end
for _, api in ipairs({ "DrawScreenQuad", "DrawScreenQuadEx", "DrawTextureToScreen", "DrawTextureToScreenRect" }) do
    local fn = render[api]
    if isfunction(fn) then render[api] = draw("render." .. api, fn) end
end
for _, api in ipairs({ "DrawRect", "DrawTexturedRect", "DrawTexturedRectUV", "DrawTexturedRectRotated", "DrawText",
    "DrawPoly", "DrawLine", "DrawOutlinedRect", "DrawCircle" }) do
    local fn = surface[api]
    if isfunction(fn) then surface[api] = draw("surface." .. api, fn, true) end
end

-- The deferred reads, in order, once the view models are drawn.
function M.Flush()
    phase = "none"
    if #queue == 0 then return end
    local list = queue
    queue = {}
    busy = true
    for _, item in ipairs(list) do
        local ok, err = pcall(item.fn, unpack(item.args, 1, item.args.n))
        if not ok then M.stats.error = tostring(err) end
    end
    busy = false
end

-- ADR 0431: the path-traced image composited once the 3D scene is drawn (GMod's order, measured: PreDrawEffects,
-- RenderScreenspaceEffects, PostDrawEffects, PreDrawHUD, HUDPaintBackground, HUDPaint), by a 2D draw the runtime
-- takes for UI (a fixed-function draw with an orthographic projection and depth writes off): one pixel at the
-- screen's corner, alpha 1 of 255. The draw colour and the alpha multiplier are put back for the add-ons that draw
-- next.
local function compositeScene()
    if composited or busy or not sceneOn() or rawget(_G, "NLVR") ~= nil or not screenBound() then return end
    composited = true
    local set, draw2D = native.surface.SetDrawColor, native.surface.DrawRect
    if not set or not draw2D then return end
    local getColor, getAlpha = native.surface.GetDrawColor, native.surface.GetAlphaMultiplier
    local setAlpha = native.surface.SetAlphaMultiplier
    local color = getColor and getColor() or nil
    local alpha = getAlpha and getAlpha() or nil
    busy = true
    local in2D = false
    local ok, err = pcall(function()
        cam.Start2D() in2D = true
        if setAlpha then setAlpha(1) end
        set(0, 0, 0, 1)
        draw2D(0, 0, 1, 1)
    end)
    if in2D then cam.End2D() end
    if setAlpha and alpha then setAlpha(alpha) end
    if color then set(color.r, color.g, color.b, color.a) end
    busy = false
    if ok then M.stats.composited = M.stats.composited + 1 else M.stats.error = tostring(err) end
end

-- Only the main view (the screen bound) opens and closes the window: a render.RenderView into a target runs these
-- hooks too. Each step may run twice in a frame (the render guard's dispatcher first, then the hook) and does its work
-- once.
local begun
local function beginFrame()
    local frame = FrameNumber and FrameNumber() or nil
    if frame ~= nil and frame == begun then return end
    begun = frame
    queue = {}
    depth2D, depth3D2D = 0, 0
    sky3D, composited = false, false
    if screenBound() then screenW, screenH = ScrW(), ScrH() end
    phase = on() and "world" or "none"
end
local function beginViewModels()
    sky3D = false
    if phase == "world" and screenBound() then phase = "view" end
end
local function endViewModels()
    if phase ~= "none" and screenBound() then M.Flush() end
end
-- After the view models and the effects, before the HUD: the reads still waiting, then the image composited.
local function endScene()
    endViewModels()
    compositeScene()
end
local function endFrame()
    sky3D = false
    if phase ~= "none" or #queue > 0 then M.Flush() end
end
local function renderables(_, _, isSky3D) sky3D = isSky3D == true end
hook.Add("PreRender", "nativeloader_view_model_pass", beginFrame)
hook.Add("PreDrawViewModels", "nativeloader_view_model_pass", beginViewModels)
hook.Add("PreDrawEffects", "nativeloader_view_model_pass", endViewModels)
-- Should a frame have no PreDrawEffects with the screen bound, the window still ends before the screen's post-processing
-- and HUD.
hook.Add("RenderScreenspaceEffects", "nativeloader_view_model_pass", endViewModels)
hook.Add("PreDrawHUD", "nativeloader_view_model_pass", endScene)
hook.Add("PostRender", "nativeloader_view_model_pass", endFrame)
for _, event in ipairs({ "PreDrawOpaqueRenderables", "PostDrawOpaqueRenderables", "PreDrawTranslucentRenderables",
    "PostDrawTranslucentRenderables" }) do
    hook.Add(event, "nativeloader_view_model_pass", renderables)
end
-- Where the render guard dispatches these events, before every add-on's callback of them (with the event's
-- arguments), so an add-on's own PreDrawEffects callback finds the window closed and its renderables callback knows the
-- pass, whatever the order of the callbacks.
if istable(NativeLoaderRenderGuard) then
    local before = istable(NativeLoaderRenderGuard.BeforeEvent) and NativeLoaderRenderGuard.BeforeEvent or {}
    NativeLoaderRenderGuard.BeforeEvent = before
    before.PreRender, before.PreDrawViewModels = beginFrame, beginViewModels
    before.PreDrawEffects, before.PostRender = endViewModels, endFrame
    before.RenderScreenspaceEffects, before.PreDrawHUD = endViewModels, endScene
    before.PreDrawOpaqueRenderables, before.PostDrawOpaqueRenderables = renderables, renderables
    before.PreDrawTranslucentRenderables, before.PostDrawTranslucentRenderables = renderables, renderables
end

concommand.Add("nativeloader_view_model_pass_status", function()
    local sites = {}
    for _, site in pairs(M.sites) do sites[#sites + 1] = site end
    print("[nativeloader] RTX view models " .. util.TableToJSON({ enabled = on(), scene = sceneOn(), stats = M.stats,
        sites = sites }))
end)
