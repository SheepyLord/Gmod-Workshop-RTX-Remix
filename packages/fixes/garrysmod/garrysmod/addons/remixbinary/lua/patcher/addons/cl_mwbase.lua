if not CLIENT then return end
if not RTXPatcher then return end

-- Modern Warfare Base (MW Base, Workshop 2459720887) under RTX Remix (the native-loader project).
--
-- 1. Sights (GitHub issue 43, ADR 0439). MW Base draws its sights with the stencil buffer. A magnified optic is a hole
--    in the scope: MW Base marks the outline of a "hide" model at the eyepiece, cuts the scope model there (its glass
--    and its inside with it), draws the hide model with the lens's dark rim and parallax shadow (a small render target
--    it draws in 2D) and draws the reticle, a quad 100 units ahead, only inside that outline; the whole view is zoomed,
--    so the hole shows the magnified world. A red dot's or holographic sight's reticle quad is drawn only where the
--    sight's own model is. The path tracer has no stencil: the scope was path traced whole, its glass in front (optics
--    of other Workshop add-ons keep it in the scope's own mesh: an opaque disc of its texture, green for MWB Extend
--    Attachment's), and the reticle quad was path traced as an object 100 units ahead, behind that glass.
--    In RTX sessions a sight is drawn in two parts. While the view models are drawn, the path tracer gets the scope and
--    a reticle sight's model as MW Base draws them, and, in front of an optic's eyepiece, a window it looks through: a
--    copy of the hide model textured with a raytraced render target (the ARC9 patch's, ADR 0136), whose camera is the
--    view's own, moved ahead of the gun; rays that meet the window go on from there, so the hole shows the
--    path-traced, zoomed world past the scope's glass and inside. The hide model's draws and the reticle quads wait:
--    once the view models are drawn (GMod's PreDrawEffects), the screen is read once, so path tracing ends there, and
--    MW Base's own functions draw what waited with the view model's camera and the stencil, over the path-traced image,
--    as they draw it without RTX: the lens's rim and parallax shadow, a thermal scope's picture and the reticles. The
--    scope's bones are built again first (MW Base's reticle point is only as fresh as the scope's last bone build),
--    and MW Base's view model drawn again from inside that (its thermal picture draws the hands) draws nothing.
--    MW Base's view blur (mgbase_fx_blur, off by default), a screen read and 2D draws inside the view model, does
--    nothing in RTX sessions. rtx_patcher_mwbase_sights 0: MW Base's own drawing. rtx_patcher_mwbase_status prints
--    what it did.
-- 2. The customization view: MW Base draws its customization highlights in 2D inside the view model pass, which ends
--    path tracing before the gun; while customizing, the view model is drawn as in play
--    (rtx_patcher_mwbase_customization).
local Patcher = RTXPatcher

local function createClientConVar(name, default, help)
    if CreateClientConVar then
        local convar = CreateClientConVar(name, default, true, false, help)
        if convar then return convar end
    end

    if GetConVar then
        local convar = GetConVar(name)
        if convar then return convar end
    end

    return {
        GetBool = function() return tostring(default) ~= "0" end,
        GetFloat = function() return tonumber(default) or 0 end,
        GetString = function() return tostring(default) end,
        GetInt = function() return tonumber(default) or 0 end
    }
end

local cvEnabled = createClientConVar("rtx_patcher_mwbase", "1", "Enable MWBase RTX Remix compatibility patches")
local cvSights = createClientConVar("rtx_patcher_mwbase_sights", "1",
    "Draw MW Base's reticles and scope lenses over the path-traced image in RTX sessions (0: MW Base's own drawing)")
local cvCustomization = createClientConVar("rtx_patcher_mwbase_customization", "1", "Enable MWBase customization render patch")

Patcher.MWBase = Patcher.MWBase or {}
local MWBase = Patcher.MWBase
MWBase.stats = MWBase.stats or { optics = 0, reticles = 0, windows = 0, drawn = 0, reads = 0, wrapped = 0 }
local stats = MWBase.stats

local function sightsOn()
    return cvEnabled:GetBool() and cvSights:GetBool()
end
MWBase.SightsOn = sightsOn

local function frameNumber()
    return FrameNumber and FrameNumber() or 0
end

local unpackValues = unpack or table.unpack

local function resolveStoredEntity(className)
    if not scripted_ents then return nil end

    local stored = scripted_ents.GetStored and scripted_ents.GetStored(className)
    if type(stored) == "table" and type(stored.t) == "table" then return stored.t end
    if type(stored) == "table" then return stored end

    local direct = scripted_ents.Get and scripted_ents.Get(className)
    if type(direct) == "table" and type(direct.t) == "table" then return direct.t end
    if type(direct) == "table" then return direct end

    return nil
end

function MWBase.ResolveViewModelTable()
    local viewmodel = resolveStoredEntity("mg_viewmodel")
    if type(viewmodel) == "table" and type(viewmodel.Draw) == "function" then
        return viewmodel
    end
    return nil
end

function MWBase.IsReady()
    if type(MW_ATTS) ~= "table" then return false, "MW_ATTS missing" end
    if type(MW_ATTS.att_sight_reticle) ~= "table" then return false, "att_sight_reticle missing" end
    if type(MW_ATTS.att_sight_reticle.DoReticleStencil) ~= "function" then return false, "DoReticleStencil missing" end
    if not weapons or type(weapons.GetStored) ~= "function" or not weapons.GetStored("mg_base") then return false, "mg_base missing" end

    local viewmodel = MWBase.ResolveViewModelTable()
    if not viewmodel then return false, "mg_viewmodel missing" end

    return true, {
        viewmodel = viewmodel
    }
end

-- 1. Sights ----------------------------------------------------------------------------------------------------------

-- MW Base's two drawing functions this patch wraps, as it found them: an optic's Render (att_optic) and a sight's
-- DoReticleStencil (att_sight_reticle). MW Base copies them into every attachment class that inherits them and every
-- attachment it puts on a gun; a developer reload of its attachments compiles them anew, so a function from the same
-- source and line counts as the same.
local originals = {}
local wrappers = setmetatable({}, { __mode = "k" })

local function origin(fn)
    if not isfunction(fn) or not debug or not debug.getinfo then return nil end
    local info = debug.getinfo(fn, "S")
    if not info or info.what == "C" then return nil end
    return tostring(info.source) .. ":" .. tostring(info.linedefined)
end

local function isOriginal(fn, key)
    local ref = originals[key]
    if not ref or not isfunction(fn) or wrappers[fn] then return false end
    if fn == ref.fn then return true end
    return ref.origin ~= nil and origin(fn) == ref.origin
end

function MWBase.CaptureOriginals()
    local optic = istable(MW_ATTS) and MW_ATTS.att_optic
    if not originals.Render and istable(optic) and isfunction(optic.Render) and not wrappers[optic.Render] then
        originals.Render = { fn = optic.Render, origin = origin(optic.Render) }
    end
    local reticle = istable(MW_ATTS) and MW_ATTS.att_sight_reticle
    if not originals.DoReticleStencil and istable(reticle) and isfunction(reticle.DoReticleStencil)
        and not wrappers[reticle.DoReticleStencil] then
        originals.DoReticleStencil = { fn = reticle.DoReticleStencil, origin = origin(reticle.DoReticleStencil) }
    end
end

-- Forwards what is asked of a stand-in to the real entity (methods called on the entity itself).
local function forwarder(real)
    return function(_, key)
        local value = real[key]
        if isfunction(value) then
            return function(_, ...) return value(real, ...) end
        end
        return value
    end
end

-- The window an optic is looked through ------------------------------------------------------------------------------
-- The ARC9 patch's raytraced render target (cl_arc9.lua, ADR 0136): 1016 x 508, Source's BGRX8888, its own depth; the
-- RTX runtime knows it by its D3D9 description's hash, which RemixConfig adds to rtx.raytracedRenderTargetTextures
-- (in the runtime's user layer; the ARC9 patch's rtx_patcher_arc9_scope_hash replaces it). The camera drawn into it is
-- the window's: one empty triangle, its square viewport the target's height. A small black target of this patch's own
-- is the triangle's texture.
local SCOPE_TARGET, SCOPE_W, SCOPE_H = "nativeloader_arc9_scope_v1", 1016, 508
local SCOPE_HASH = "0x9F721457A944740A"
local FORMAT_BGRX8888 = 16
local BLACK_TARGET = "nativeloader_mwbase_scope_black_v1"
-- The runtime draws the view model scaled towards the eye (rtx.viewModel.scale, 0.25 in the package's settings), and
-- rays that go on from the window can still meet it: the window's camera starts past the gun's front, at least 8
-- units ahead of the eye, at most 24.
local VIEWMODEL_SCALE = 0.25
local AHEAD_MIN, AHEAD_MARGIN, AHEAD_MAX = 8, 2, 24
local PART_RANGE = 128
-- The window sits this far in front of the hide model, towards the eye, so the rays meet it first.
local LENS_LIFT = 0.1
local EDGE = 0.001
local MAX_WINDOW_VERTICES = 2048

local view = { stats = {} }
MWBase.View = view

local function scopeHash()
    local custom = GetConVar and GetConVar("rtx_patcher_arc9_scope_hash")
    local text = custom and custom.GetString and custom:GetString() or ""
    if isstring(text) and text:match("^0[xX]%x+$") then return text end
    return SCOPE_HASH
end

-- Made the first time an optic is looked through; false for the session when the runtime does not take the target.
local function viewReady()
    if view.ready ~= nil then return view.ready end
    view.ready = false
    if not istable(RemixConfig) or not isfunction(RemixConfig.SetConfigVariable) then
        view.reason = "no RemixConfig.SetConfigVariable"
        return false
    end
    if not GetRenderTargetEx or not CreateMaterial or not mesh or not render.PushRenderTarget then
        view.reason = "no render target API"
        return false
    end
    local made, target = pcall(GetRenderTargetEx, SCOPE_TARGET, SCOPE_W, SCOPE_H, RT_SIZE_LITERAL,
        MATERIAL_RT_DEPTH_SEPARATE, bit.bor(4, 8, 256, 512), 0, FORMAT_BGRX8888)
    local madeBlack, black = pcall(GetRenderTargetEx, BLACK_TARGET, 16, 16, RT_SIZE_LITERAL, MATERIAL_RT_DEPTH_NONE,
        bit.bor(4, 8, 256, 512), 0, IMAGE_FORMAT_RGBA8888)
    if not made or not target or not madeBlack or not black then
        view.reason = "the targets could not be made"
        return false
    end
    local sized, width, height = pcall(function() return target:Width(), target:Height() end)
    if not sized or width ~= SCOPE_W or height ~= SCOPE_H then
        view.reason = "the target is " .. tostring(width) .. " x " .. tostring(height)
        return false
    end
    local ok, added = pcall(RemixConfig.SetConfigVariable, "rtx.raytracedRenderTargetTextures", scopeHash())
    if not ok or added == false then
        view.reason = "the runtime did not take the target"
        return false
    end
    pcall(function()
        render.PushRenderTarget(black)
        render.Clear(0, 0, 0, 255, true, true)
        render.PopRenderTarget()
    end)
    view.target = target
    view.window = CreateMaterial("nativeloader_mwbase_scope_window", "UnlitGeneric",
        { ["$basetexture"] = target:GetName() })
    view.camera = CreateMaterial("nativeloader_mwbase_scope_camera", "UnlitGeneric",
        { ["$basetexture"] = black:GetName() })
    view.point = Vector(0, 0, 0)
    view.ready = true
    view.reason = nil
    return true
end
MWBase.ViewReady = viewReady

-- The hide model's triangles (one bone, at its origin), once per model.
local windowCache = {}
local function windowMesh(model)
    if not isstring(model) then return nil end
    local cached = windowCache[model]
    if cached ~= nil then return cached or nil end
    local found = false
    local ok, meshes = pcall(util.GetModelMeshes, model, 0, 0)
    if ok and istable(meshes) then
        local data = { n = 0, px = {}, py = {}, pz = {}, x = {}, y = {}, z = {}, u = {}, v = {} }
        for _, part in ipairs(meshes) do
            for _, vertex in ipairs(istable(part) and istable(part.triangles) and part.triangles or {}) do
                local p = istable(vertex) and vertex.pos
                if p then
                    local n = data.n + 1
                    data.n = n
                    data.px[n], data.py[n], data.pz[n] = p.x, p.y, p.z
                end
            end
        end
        if data.n >= 3 and data.n % 3 == 0 and data.n <= MAX_WINDOW_VERTICES then found = data end
    end
    windowCache[model] = found
    return found or nil
end

-- How far ahead of the eye the runtime's view model reaches (its attachment points, the muzzle's among them, and the
-- attachments' own, scaled as the runtime scales the view model): the window's camera starts past it.
local function cameraAhead(weapon, eye, forward)
    local reach = 0
    local function points(ent)
        if not IsValid(ent) or not isfunction(ent.GetAttachments) then return end
        local ok, list = pcall(ent.GetAttachments, ent)
        for _, item in ipairs(ok and istable(list) and list or {}) do
            local point = istable(item) and item.id and ent:GetAttachment(item.id)
            if istable(point) and point.Pos then
                local offset = point.Pos - eye
                if offset:Dot(offset) <= PART_RANGE * PART_RANGE then reach = math.max(reach, offset:Dot(forward)) end
            end
        end
    end
    points(isfunction(weapon.GetViewModel) and weapon:GetViewModel() or nil)
    for _, attachment in pairs(isfunction(weapon.GetAllAttachmentsInUse) and weapon:GetAllAttachmentsInUse() or {}) do
        if istable(attachment) then points(attachment.m_Model) end
    end
    return math.Clamp(reach * VIEWMODEL_SCALE + AHEAD_MARGIN, AHEAD_MIN, AHEAD_MAX)
end

local function clampEdge(value)
    if value < EDGE then return EDGE end
    if value > 1 - EDGE then return 1 - EDGE end
    return value
end

-- The window's camera: one empty triangle drawn into the target, tested against depth (a draw without a depth test
-- into such a target counts as sky). The target is popped whatever fails.
local function drawCamera(origin_, angles, fov)
    render.PushRenderTarget(view.target)
    local ok, err = pcall(function()
        cam.Start3D(origin_, angles, fov, 0, 0, SCOPE_H, SCOPE_H, 4, 30000)
        local drawn, problem = pcall(function()
            render.SetMaterial(view.camera)
            local point = view.point
            point:Set(origin_ + angles:Forward() * 64)
            mesh.Begin(MATERIAL_TRIANGLES, 1)
            for _ = 1, 3 do
                mesh.Position(point)
                mesh.TexCoord(0, 0, 0)
                mesh.Color(255, 255, 255, 255)
                mesh.AdvanceVertex()
            end
            mesh.End()
        end)
        cam.End3D()
        if not drawn then error(problem, 0) end
    end)
    render.PopRenderTarget()
    if not ok then error(err, 0) end
end

-- The window, drawn in the view model pass (the view model's camera in place) where MW Base put the hide model this
-- frame. Its texture coordinates are its place on the screen in the camera's square (the screen's height in the
-- middle), and the camera has the view's angles and the view's height-wide field of view, so a ray that meets it goes
-- on as the view's own ray, from ahead of the gun.
function MWBase.DrawWindow(item)
    if not viewReady() then return false end
    local hide, weapon = item.hide, item.weapon
    if not IsValid(hide) or not IsValid(weapon) then return false end
    local data = windowMesh(hide:GetModel())
    if not data then return false end
    local setup = render.GetViewSetup and render.GetViewSetup() or {}
    local w, h = ScrW(), ScrH()
    local vmfov = tonumber(setup.fovviewmodel) or 75
    local fov = tonumber(setup.fov) or 75
    local eye, angles = EyePos(), EyeAngles()
    local forward, right, up = angles:Forward(), angles:Right(), angles:Up()
    local scale = 1 / math.tan(math.rad(vmfov) * 0.5)
    local aspect, left = w / h, (w - h) * 0.5
    local at, turned = hide:GetPos(), hide:GetAngles()
    local f, l, u = turned:Forward(), -turned:Right(), turned:Up()
    local ex, ey, ez = eye.x, eye.y, eye.z
    for i = 1, data.n do
        local px, py, pz = data.px[i], data.py[i], data.pz[i]
        local x = at.x + f.x * px + l.x * py + u.x * pz
        local y = at.y + f.y * px + l.y * py + u.y * pz
        local z = at.z + f.z * px + l.z * py + u.z * pz
        local dx, dy, dz = x - ex, y - ey, z - ez
        local depth = dx * forward.x + dy * forward.y + dz * forward.z
        if depth <= 0.05 then return false end
        local sx = (1 + (dx * right.x + dy * right.y + dz * right.z) * scale / depth) * w * 0.5
        local sy = (1 - (dx * up.x + dy * up.y + dz * up.z) * scale * aspect / depth) * h * 0.5
        data.u[i], data.v[i] = clampEdge((sx - left) / h), clampEdge(sy / h)
        local length = math.sqrt(dx * dx + dy * dy + dz * dz)
        if length > LENS_LIFT * 2 then
            local k = LENS_LIFT / length
            x, y, z = x - dx * k, y - dy * k, z - dz * k
        end
        data.x[i], data.y[i], data.z[i] = x, y, z
    end
    local ahead = cameraAhead(weapon, eye, forward)
    -- A wall or prop nearer than that along the view: the camera stays in front of it.
    if util.TraceLine then
        local ok, trace = pcall(util.TraceLine, { start = eye, endpos = eye + forward * ahead,
            filter = LocalPlayer and LocalPlayer() or nil, mask = MASK_VISIBLE_AND_NPCS })
        if ok and istable(trace) and trace.Hit and isnumber(trace.Fraction) then
            ahead = math.max(1, ahead * trace.Fraction - 1)
        end
    end
    local tall = math.deg(2 * math.atan(math.tan(math.rad(fov) * 0.5) / aspect))
    drawCamera(eye + forward * ahead, angles, tall)
    render.SetMaterial(view.window)
    local point = view.point
    mesh.Begin(MATERIAL_TRIANGLES, data.n / 3)
    for i = 1, data.n do
        point:SetUnpacked(data.x[i], data.y[i], data.z[i])
        mesh.Position(point)
        mesh.TexCoord(0, data.u[i], data.v[i])
        mesh.Color(255, 255, 255, 255)
        mesh.AdvanceVertex()
    end
    mesh.End()
    view.stats.ahead, view.stats.fov = ahead, tall
    stats.windows = stats.windows + 1
    return true
end

-- What waits for the end of the view models, this frame: one entry an attachment and kind (the engine may draw the
-- view model in two passes; the last one's counts).
local queue, queueFrame = {}, -1
local function defer(item)
    if item.frame ~= queueFrame then
        queue, queueFrame = {}, item.frame
    end
    for i, other in ipairs(queue) do
        if other.att == item.att and other.kind == item.kind then
            queue[i] = item
            return
        end
    end
    queue[#queue + 1] = item
end
MWBase.Pending = function() return queue, queueFrame end

local stubs = setmetatable({}, { __mode = "k" })
-- While what waited is drawn, MW Base's view model may be drawn again from inside it: in the PoC, the thermal
-- picture's draws of the hands and players at blend 0 ran the optic's Render and DoReticleStencil again, which turned
-- the stencil off under the thermal picture (a white veil over the screen). Such a nested draw does nothing here: the
-- view model's draw, an optic's and a sight's. ownStencil lets this patch's own call of DoReticleStencil through.
local drawingDeferred = false
local ownStencil = false

-- An optic. MW Base's own Render runs with a stand-in for the hide model, whose draws wait for after the view models
-- (its position is passed on), and with its thermal picture waiting too; MW Base's call of DoReticleStencil with the
-- stand-in says the optic is looked through.
function MWBase.RenderOptic(fn, self, weapon, ...)
    local hide = self.hideModel
    local item = { kind = "optic", att = self, hide = hide, weapon = weapon, frame = frameNumber() }
    local stub = setmetatable({}, { __index = forwarder(hide) })
    stub.DrawModel = function() end
    stubs[stub] = item

    local ownThermal = rawget(self, "DrawThermal")
    local thermal = self.DrawThermal
    self.hideModel = stub
    if isfunction(thermal) then
        self.DrawThermal = function(_, thermalWeapon)
            item.thermal, item.thermalWeapon = thermal, thermalWeapon
        end
    end

    local results = { pcall(fn, self, weapon, ...) }
    self.hideModel = hide
    self.DrawThermal = ownThermal
    if not results[1] then error(results[2], 0) end

    if item.through then
        stats.optics = stats.optics + 1
        defer(item)
    end
    return unpackValues(results, 2)
end

local function opticRender(fn)
    local function wrapper(self, weapon, ...)
        if drawingDeferred then return end
        if not sightsOn() or not istable(self) or not IsValid(self.hideModel) or not IsValid(self.m_Model) then
            return fn(self, weapon, ...)
        end
        return MWBase.RenderOptic(fn, self, weapon, ...)
    end
    wrappers[wrapper] = true
    return wrapper
end

-- The immediate draws a reticle is made of: left out while the view models are drawn.
local RETICLE_DRAWS = { "DrawQuadEasy", "DrawQuad", "DrawSprite" }
local function skipped() end

local function withoutReticle(fn, ...)
    local saved = {}
    for i, name in ipairs(RETICLE_DRAWS) do
        saved[i] = render[name]
        if saved[i] then render[name] = skipped end
    end
    local results = { pcall(fn, ...) }
    for i, name in ipairs(RETICLE_DRAWS) do
        if saved[i] then render[name] = saved[i] end
    end
    if not results[1] then error(results[2], 0) end
    return unpackValues(results, 2)
end

local function reticleStencil(fn)
    local function wrapper(self, model, ret, weapon, ...)
        if drawingDeferred then
            if not ownStencil then return end
            ownStencil = false
            return fn(self, model, ret, weapon, ...)
        end
        if not sightsOn() then return fn(self, model, ret, weapon, ...) end
        local item = stubs[model]
        if item then
            -- An optic looked through: the window for the path tracer now; the hide model with the lens's rim and
            -- the reticle inside it after the view models.
            item.through, item.ret = true, ret
            local ok, err = pcall(MWBase.DrawWindow, item)
            if not ok then view.stats.error = tostring(err) end
            return
        end
        if not istable(self) or not IsValid(model) then return fn(self, model, ret, weapon, ...) end
        -- A red dot's or holographic sight's own model, drawn as MW Base draws it; its reticle after the view models.
        local results = { withoutReticle(fn, self, model, ret, weapon, ...) }
        stats.reticles = stats.reticles + 1
        defer({ kind = "reticle", att = self, model = model, ret = ret, weapon = weapon, frame = frameNumber() })
        return unpackValues(results)
    end
    wrappers[wrapper] = true
    return wrapper
end

local function wrapTable(tbl)
    if not istable(tbl) then return 0 end
    local count = 0
    if isOriginal(tbl.Render, "Render") then
        tbl.Render = opticRender(tbl.Render)
        count = count + 1
    end
    if isOriginal(tbl.DoReticleStencil, "DoReticleStencil") then
        tbl.DoReticleStencil = reticleStencil(tbl.DoReticleStencil)
        count = count + 1
    end
    return count
end

-- The attachment classes (MW Base copies their functions into each attachment it puts on a gun).
function MWBase.WrapAll()
    MWBase.CaptureOriginals()
    local count = 0
    for _, attachment in pairs(istable(MW_ATTS) and MW_ATTS or {}) do
        count = count + wrapTable(attachment)
    end
    stats.wrapped = stats.wrapped + count
    return count
end

-- The attachments on a gun, made before this patch or from a reloaded class.
function MWBase.WrapWeapon(weapon)
    if not IsValid(weapon) or not isfunction(weapon.GetAllAttachmentsInUse) then return 0 end
    local count = 0
    for _, attachment in pairs(weapon:GetAllAttachmentsInUse() or {}) do
        count = count + wrapTable(attachment)
    end
    stats.wrapped = stats.wrapped + count
    return count
end

-- A model's whole outline into the stencil, where MW Base marks it by drawing the model: here with a plain material,
-- no colour, no depth test and no depth, so the outline depends neither on the model's textures nor on what the depth
-- buffer holds after the path-traced image. With keepLook the model is then drawn as MW Base draws it (the lens's rim
-- and shadow); a reticle sight's look is the path tracer's.
local plain
local function plainMaterial()
    if plain == nil then
        plain = CreateMaterial and CreateMaterial("rtx_patcher_mwbase_outline", "UnlitGeneric",
            { ["$basetexture"] = "color/white", ["$ignorez"] = 1 }) or false
    end
    return plain or nil
end

local function outlined(real, keepLook)
    local proxy = setmetatable({}, { __index = forwarder(real) })
    proxy.DrawModel = function(_, ...)
        local material = plainMaterial()
        render.OverrideColorWriteEnable(true, false)
        if render.OverrideDepthEnable then render.OverrideDepthEnable(true, false) end
        if material then render.MaterialOverride(material) end
        local ok, err = pcall(real.DrawModel, real, ...)
        if material then render.MaterialOverride() end
        if render.OverrideDepthEnable then render.OverrideDepthEnable(false, false) end
        render.OverrideColorWriteEnable(false, false)
        if not ok then error(err, 0) end
        if keepLook then return real:DrawModel(...) end
    end
    return proxy
end

-- A thermal scope's picture goes inside the hide model's outline (MW Base's reference value, as MW Base marks it).
local function markOutline(hide)
    render.SetStencilWriteMask(0xFF)
    render.SetStencilTestMask(0xFF)
    render.SetStencilReferenceValue(0)
    render.SetStencilPassOperation(STENCIL_KEEP)
    render.SetStencilZFailOperation(STENCIL_KEEP)
    render.ClearStencil()
    render.SetStencilEnable(true)
    render.SetStencilReferenceValue((tonumber(MWBASE_STENCIL_REFVALUE) or 0) + 2)
    render.SetStencilCompareFunction(STENCIL_NEVER)
    render.SetStencilFailOperation(STENCIL_REPLACE)
    outlined(hide, false):DrawModel()
    render.SetStencilCompareFunction(STENCIL_EQUAL)
    render.SetStencilFailOperation(STENCIL_KEEP)
end

-- The scope's bones built again where what waited is drawn: MW Base places the reticle at the scope's reticle point,
-- which a bone build updates (mw_utils.GetFastAttachment); the last build before this may not be the view model's.
local function freshBones(model)
    if not IsValid(model) then return end
    model:InvalidateBoneCache()
    model:SetupBones()
end

local function drawItem(item)
    ownStencil = false
    local att = item.att
    if not istable(att) or not isfunction(att.DoReticleStencil) then return end
    if item.kind == "optic" then
        local hide = item.hide
        if not IsValid(hide) then return end
        freshBones(att.m_Model)
        if item.thermal then
            markOutline(hide)
            item.thermal(att, item.thermalWeapon)
            render.SetStencilEnable(false)
            render.ClearStencil()
        end
        ownStencil = true
        att:DoReticleStencil(outlined(hide, true), item.ret or att.Reticle, item.weapon)
        ownStencil = false
    elseif IsValid(item.model) then
        ownStencil = true
        att:DoReticleStencil(outlined(item.model, false), item.ret, item.weapon)
        ownStencil = false
    end
    stats.drawn = stats.drawn + 1
end

-- The view model's camera: the view's origin and angles with the view model's field of view and planes.
function MWBase.ViewModelCamera()
    local setup = render.GetViewSetup and render.GetViewSetup() or {}
    local fov = tonumber(setup.fovviewmodel) or tonumber(setup.fov) or 75
    return setup.origin, setup.angles, fov, tonumber(setup.znearviewmodel) or 1, tonumber(setup.zfarviewmodel) or 1000
end

-- Once the view models are drawn (main view only): the screen read that ends path tracing, then what waited.
function MWBase.AfterViewModels()
    if queueFrame ~= frameNumber() or #queue == 0 then return end
    if render.GetRenderTarget and render.GetRenderTarget() ~= nil then return end
    local items = queue
    queue, queueFrame = {}, -1
    if not sightsOn() then return end

    -- The companion's window for reads made before the view models closes first (a read inside it waits for its end).
    local pass = NativeLoaderViewModelPass
    if istable(pass) and isfunction(pass.Flush) then pcall(pass.Flush) end
    if render.UpdateScreenEffectTexture then
        render.UpdateScreenEffectTexture()
        stats.reads = stats.reads + 1
    end

    local origin_, angles, fov, znear, zfar = MWBase.ViewModelCamera()
    cam.Start3D(origin_, angles, fov, nil, nil, nil, nil, znear, zfar)
    drawingDeferred = true
    for _, item in ipairs(items) do
        local ok, err = pcall(drawItem, item)
        if not ok then stats.error = tostring(err) end
    end
    drawingDeferred, ownStencil = false, false
    render.SetStencilEnable(false)
    cam.End3D()
end

function MWBase.EndFrame()
    queue, queueFrame = {}, -1
end

if hook and hook.Add then
    hook.Add("PreDrawEffects", "rtx_patcher_mwbase_after_view_models", MWBase.AfterViewModels)
    hook.Add("PostRender", "rtx_patcher_mwbase_frame_end", MWBase.EndFrame)
end

-- 2. The view model's draw and its blur ---------------------------------------------------------------------------

function MWBase.ApplyViewModelPatch(context)
    if not context or not context.viewmodel then return false, "missing viewmodel context" end

    local okDraw, drawErr = Patcher.InterceptFunction(context.viewmodel, "Draw", {
        patchId = "mwbase",
        id = "customization_draw",
        around = function(original, self, flags)
            -- Drawn again while this patch draws what waited after the view models: nothing (see drawingDeferred).
            if drawingDeferred then return end
            if not cvCustomization:GetBool() or not IsValid(MW_CUSTOMIZEMENU) then
                return original(self, flags)
            end

            local menu = MW_CUSTOMIZEMENU
            MW_CUSTOMIZEMENU = nil

            local results = { pcall(original, self, flags) }
            MW_CUSTOMIZEMENU = menu

            local ok = table.remove(results, 1)
            if not ok then
                error(results[1], 0)
            end

            return unpackValues(results)
        end
    })

    if not okDraw then return false, drawErr end

    -- MW Base's view blur reads the screen and draws in 2D inside the view model: neither can work in an RTX session.
    if type(context.viewmodel.ViewBlur) == "function" then
        local okBlur, blurErr = Patcher.InterceptFunction(context.viewmodel, "ViewBlur", {
            patchId = "mwbase",
            id = "customization_blur",
            around = function(original, self, ...)
                if sightsOn() then
                    self.LerpBlur = 0
                    return
                end
                local weapon = type(self.GetOwner) == "function" and self:GetOwner() or nil
                if cvCustomization:GetBool() and IsValid(MW_CUSTOMIZEMENU) and IsValid(weapon)
                    and type(weapon.HasFlag) == "function" and weapon:HasFlag("Customizing") then
                    self.LerpBlur = 0
                    return
                end

                return original(self, ...)
            end
        })

        if not okBlur then return false, blurErr end
    end

    return true
end

function MWBase.GetModeSummary()
    return {
        enabled = cvEnabled:GetBool(),
        sights = sightsOn() and "after the path-traced image" or "MW Base's own drawing",
        customization = cvCustomization:GetBool()
    }
end

local function localWeapons()
    local ply = LocalPlayer and LocalPlayer()
    if not IsValid(ply) or not isfunction(ply.GetWeapons) then return {} end
    return ply:GetWeapons() or {}
end

if concommand and concommand.Add then
    concommand.Add("rtx_patcher_mwbase_status", function()
        print("[RTXPatcher] MW Base " .. util.TableToJSON({ mode = MWBase.GetModeSummary(), stats = stats,
            originals = { render = originals.Render ~= nil, reticle = originals.DoReticleStencil ~= nil },
            window = { ready = view.ready, reason = view.reason, ahead = view.stats.ahead, fov = view.stats.fov,
                error = view.stats.error } }))
    end)
end

Patcher.RegisterPatch({
    id = "mwbase",
    label = "Modern Warfare Base",
    side = "client",
    enabled = function() return cvEnabled:GetBool() end,
    depends = MWBase.IsReady,
    apply = function(_, _, context)
        MWBase.WrapAll()
        for _, weapon in ipairs(localWeapons()) do MWBase.WrapWeapon(weapon) end
        Patcher.InterceptHook("OnBuildCustomizedGun", "mwbase_patch_sights", function(weapon)
            MWBase.WrapAll()
            MWBase.WrapWeapon(weapon)
        end, { patchId = "mwbase" })
        MWBase.ApplyViewModelPatch(context)
        Patcher.State.mwbase = MWBase.GetModeSummary()
    end,
    retryInterval = 0.5,
    maxAttempts = 120
})

return MWBase
