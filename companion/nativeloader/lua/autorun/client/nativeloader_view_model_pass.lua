-- Path tracing through the view models (the QoL round of 2026-12-10, items 7 and 9; ADR 0385). The RTX runtime path
-- traces a frame up to its first 2D draw into the screen or its first read of the screen, and rasterizes everything
-- drawn after it (docs/RESEARCH.md, R25). A read or 2D draw made before the player's view models, or while they are
-- drawn, therefore leaves them unlit, a magnified scope's lens black, and when it falls between a gun and its
-- attachments the attachments are laid over the gun out of place (a suppressor in front of the front sight). The RTX
-- fixes' ARC9 patch moved ARC9's own reads after the view models (R25); any other add-on could still do it.
--
-- In RTX starts, from the frame's start (PreRender) until its view models are drawn (PreDrawEffects, main view only):
--   * a read of the screen (render.UpdateScreenEffectTexture, UpdateRefractTexture, UpdatePowerOfTwoTexture,
--     UpdateFullScreenDepthTexture, CopyRenderTargetToTexture) while the screen is bound is made after the view models
--     instead, in the order it was asked; the add-on's texture then holds the frame up to there;
--   * while the view models are drawn (from PreDrawViewModels), a 2D draw into the screen or a target of its size
--     (surface's draws, render.DrawScreenQuad, DrawScreenQuadEx, DrawTextureToScreen, DrawTextureToScreenRect) is left
--     out: 2D belongs in a render target there, and on the screen it would end path tracing between the gun's parts.
--     Before the view models such a draw is left as it is (it may be an add-on's effect) and only named.
-- Each call site is named once on the console. nativeloader_guard_view_models 0 turns it off. Documented in
-- nativeloader_view_model_pass.lua.md.
if NativeLoaderRTXStart and not NativeLoaderRTXStart() then return end
if not CLIENT or NativeLoaderViewModelPass then return end

local setting = CreateClientConVar("nativeloader_guard_view_models", "1", true, false,
    "Keep add-ons' screen reads and 2D draws from ending path tracing before or inside the view models (RTX)")
local guard = GetConVar("nativeloader_guard")

local M = { stats = { moved = 0, dropped = 0, named = 0 }, sites = {}, MAX_QUEUE = 64, MAX_SITES = 128 }
NativeLoaderViewModelPass = M

local native = { render = {}, surface = {} }
for name, fn in pairs(render) do native.render[name] = fn end
for name, fn in pairs(surface) do native.surface[name] = fn end

local phase = "none" -- "world": before the view models; "view": while they are drawn
local queue = {}
local busy = false

local function on()
    return setting:GetBool() and (guard == nil or guard:GetBool())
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

-- The first Lua caller outside this file, as "path:line".
local here = debug.getinfo(1, "S").source
local function caller()
    for level = 3, 12 do
        local info = debug.getinfo(level, "Sl")
        if not info then break end
        if info.what ~= "C" and info.source ~= here then
            local src = tostring(info.short_src or info.source or "?"):gsub("\\", "/")
            local at = src:find("/lua/", 1, true)
            if at then src = src:sub(at + 1) end
            return src .. ":" .. tostring(info.currentline or 0)
        end
    end
    return "<unknown>"
end

local SAID = {
    moved = "read of the screen before the view models made after them, so they stay path traced",
    dropped = "2D draw into the screen while the view models are drawn left out (it ended path tracing between a gun and its attachments)",
    named = "2D draw into the screen before the view models: they are not path traced in those frames",
}
local siteCount = 0
local function name(kind, api, source)
    local key = kind .. "|" .. api .. "|" .. source
    if M.sites[key] or siteCount >= M.MAX_SITES then return end
    siteCount = siteCount + 1
    M.sites[key] = { kind = kind, api = api, source = source }
    MsgN("[nativeloader] RTX view models: " .. api .. ": " .. SAID[kind] .. " (" .. source .. ")")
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
-- inside cam.Start2D (in cam.Start3D2D they are perspective draws in the world, which the runtime path traces).
local depth2D = 0
for _, entry in ipairs({ { "Start2D", 1 }, { "End2D", -1 } }) do
    local fn, step = cam[entry[1]], entry[2]
    if isfunction(fn) then
        cam[entry[1]] = function(...)
            depth2D = math.max(depth2D + step, 0)
            return fn(...)
        end
    end
end
local function draw(api, fn, needs2D)
    return function(...)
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

-- Only the main view (the screen bound) opens and closes the window: a render.RenderView into a target runs these
-- hooks too. Each step may run twice in a frame (the render guard's dispatcher first, then the hook) and does its work
-- once.
local begun
local function beginFrame()
    local frame = FrameNumber and FrameNumber() or nil
    if frame ~= nil and frame == begun then return end
    begun = frame
    queue = {}
    depth2D = 0
    if screenBound() then screenW, screenH = ScrW(), ScrH() end
    phase = on() and "world" or "none"
end
local function beginViewModels()
    if phase == "world" and screenBound() then phase = "view" end
end
local function endViewModels()
    if phase ~= "none" and screenBound() then M.Flush() end
end
local function endFrame()
    if phase ~= "none" or #queue > 0 then M.Flush() end
end
hook.Add("PreRender", "nativeloader_view_model_pass", beginFrame)
hook.Add("PreDrawViewModels", "nativeloader_view_model_pass", beginViewModels)
hook.Add("PreDrawEffects", "nativeloader_view_model_pass", endViewModels)
-- Should a frame have no PreDrawEffects with the screen bound, the window still ends before the screen's post-processing
-- and HUD.
hook.Add("RenderScreenspaceEffects", "nativeloader_view_model_pass", endViewModels)
hook.Add("PreDrawHUD", "nativeloader_view_model_pass", endViewModels)
hook.Add("PostRender", "nativeloader_view_model_pass", endFrame)
-- Where the render guard dispatches these events, before every add-on's callback of them, so an add-on's own
-- PreDrawEffects callback finds the window closed whatever the order of the callbacks.
if istable(NativeLoaderRenderGuard) then
    local before = istable(NativeLoaderRenderGuard.BeforeEvent) and NativeLoaderRenderGuard.BeforeEvent or {}
    NativeLoaderRenderGuard.BeforeEvent = before
    before.PreRender, before.PreDrawViewModels = beginFrame, beginViewModels
    before.PreDrawEffects, before.PostRender = endViewModels, endFrame
    before.RenderScreenspaceEffects, before.PreDrawHUD = endViewModels, endViewModels
end

concommand.Add("nativeloader_view_model_pass_status", function()
    local sites = {}
    for _, site in pairs(M.sites) do sites[#sites + 1] = site end
    print("[nativeloader] RTX view models " .. util.TableToJSON({ enabled = on(), stats = M.stats, sites = sites }))
end)
