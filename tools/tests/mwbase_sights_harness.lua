-- Runs the RTX fixes' MW Base patch (packages/fixes/.../remixbinary/lua/patcher/addons/cl_mwbase.lua, ADR 0439) under
-- LuaJIT with the fixes' own patcher (sh_core.lua, cl_intercepts.lua), GMod stood in, and stand-ins for MW Base's sights
-- that draw in MW Base's order. A frame is the view model pass, then GMod's PreDrawEffects and PostRender; every draw is
-- logged as path traced until the first read of the screen and rasterized after it. Usage: luajit <this>
-- <cl_mwbase.lua> <patcher folder> <scenario>. See the adjacent .md.
local source, patcherDir, scenario = ...

local function eq(a, b, what)
    if a ~= b then error((what or "value") .. ": expected " .. tostring(b) .. ", got " .. tostring(a), 2) end
end
local function near(a, b, what)
    if math.abs(a - b) > 1e-3 then error((what or "value") .. ": expected " .. tostring(b) .. ", got " .. tostring(a), 2) end
end

-- GMod -----------------------------------------------------------------------------------------------------------
CLIENT = true
function istable(v) return type(v) == "table" end
function isfunction(v) return type(v) == "function" end
function isstring(v) return type(v) == "string" end
function isnumber(v) return type(v) == "number" end
function IsValid(object)
    if not object then return false end
    local valid = object.IsValid
    if not valid then return false end
    return valid(object)
end
function RealTime() return os.clock() end
unpack = unpack or table.unpack
math.Clamp = function(v, lo, hi) return math.min(math.max(v, lo), hi) end
function ScrW() return 1920 end
function ScrH() return 1080 end

local Vec = {}
Vec.__index = Vec
function Vector(x, y, z) return setmetatable({ x = x or 0, y = y or 0, z = z or 0 }, Vec) end
Vec.__add = function(a, b) return Vector(a.x + b.x, a.y + b.y, a.z + b.z) end
Vec.__sub = function(a, b) return Vector(a.x - b.x, a.y - b.y, a.z - b.z) end
Vec.__mul = function(a, b)
    if type(a) == "number" then a, b = b, a end
    return Vector(a.x * b, a.y * b, a.z * b)
end
Vec.__unm = function(a) return Vector(-a.x, -a.y, -a.z) end
function Vec:Dot(o) return self.x * o.x + self.y * o.y + self.z * o.z end
function Vec:Set(o) self.x, self.y, self.z = o.x, o.y, o.z end
function Vec:SetUnpacked(x, y, z) self.x, self.y, self.z = x, y, z end
-- Only the zero angle is used: forward +x, right -y, up +z, as Source's.
local Ang = {}
Ang.__index = Ang
function Angle(p, y, r) return setmetatable({ p = p or 0, y = y or 0, r = r or 0 }, Ang) end
function Ang:Forward() return Vector(1, 0, 0) end
function Ang:Right() return Vector(0, -1, 0) end
function Ang:Up() return Vector(0, 0, 1) end
local EYE = Vector(0, 0, 0)
function EyePos() return Vector(EYE.x, EYE.y, EYE.z) end
function EyeAngles() return Angle(0, 0, 0) end

local convars = { rtx_patcher_mwbase = "1", rtx_patcher_mwbase_sights = "1", rtx_patcher_mwbase_customization = "1" }
local function convar(name, default)
    return {
        GetBool = function() return (convars[name] or default) ~= "0" end,
        GetFloat = function() return tonumber(convars[name] or default) or 0 end,
        GetInt = function() return tonumber(convars[name] or default) or 0 end,
        GetString = function() return convars[name] or default end,
    }
end
function CreateClientConVar(name, default) return convar(name, default) end
function CreateConVar(name, default) return convar(name, default) end
function GetConVar(name) return convar(name, "") end

local hooks = {}
hook = {
    Add = function(event, id, fn)
        hooks[event] = hooks[event] or {}
        hooks[event][id] = fn
    end,
}
local function run(event, ...)
    for _, fn in pairs(hooks[event] or {}) do fn(...) end
end
local commands = {}
concommand = { Add = function(name, fn) commands[name] = fn end }
timer = { Create = function() end }
util = { TableToJSON = function() return "{}" end }

local frameNo = 0
function FrameNumber() return frameNo end

STENCIL_NEVER, STENCIL_EQUAL, STENCIL_NOTEQUAL, STENCIL_ALWAYS, STENCIL_LESS = 1, 3, 6, 8, 2
STENCIL_KEEP, STENCIL_REPLACE = 1, 3
MWBASE_STENCIL_REFVALUE = 69
RT_SIZE_LITERAL, MATERIAL_RT_DEPTH_SEPARATE, MATERIAL_RT_DEPTH_NONE, IMAGE_FORMAT_RGBA8888 = 5, 1, 2, 0
MATERIAL_TRIANGLES = 2

-- The frame's log. "traced": the RTX runtime still collects the frame for the path tracer; "raster": after a read of
-- the screen, drawn over the path-traced image.
local log, phase, reads = {}, "traced", 0
local state = { stencil = false, compare = 0, ref = 0, colour = true, depthWrite = true, target = nil, depth2D = 0 }
local camera, cameras = nil, {}
local function record(entry)
    entry.phase = phase
    entry.stencil = state.stencil
    entry.compare = state.compare
    entry.ref = state.ref
    entry.colour = state.colour
    entry.depthWrite = state.depthWrite
    entry.override = state.override and state.override.name
    entry.target = state.target
    log[#log + 1] = entry
end

local targetStack = {}
render = {
    SetStencilWriteMask = function() end,
    SetStencilTestMask = function() end,
    SetStencilReferenceValue = function(v) state.ref = v end,
    SetStencilCompareFunction = function(v) state.compare = v end,
    SetStencilPassOperation = function() end,
    SetStencilFailOperation = function() end,
    SetStencilZFailOperation = function() end,
    SetStencilEnable = function(v) state.stencil = v end,
    ClearStencil = function() end,
    SetMaterial = function(m) state.material = m end,
    DrawQuadEasy = function() record({ what = "quad", material = state.material }) end,
    DrawQuad = function() record({ what = "quad", material = state.material }) end,
    DrawSprite = function() record({ what = "sprite", material = state.material }) end,
    OverrideColorWriteEnable = function(enable, write) state.colour = (not enable) or write end,
    OverrideDepthEnable = function(enable, write) state.depthWrite = (not enable) or write end,
    MaterialOverride = function(material) state.override = material end,
    UpdateScreenEffectTexture = function()
        reads = reads + 1
        phase = "raster"
        record({ what = "read" })
    end,
    GetRenderTarget = function() return state.target end,
    PushRenderTarget = function(t)
        targetStack[#targetStack + 1] = state.target
        state.target = t
    end,
    PopRenderTarget = function()
        state.target = targetStack[#targetStack]
        targetStack[#targetStack] = nil
    end,
    Clear = function() end,
    GetViewSetup = function()
        return { origin = "eye", angles = "view", fov = 39.32, fovviewmodel = 39.83, znearviewmodel = 1,
                 zfarviewmodel = 1000 }
    end,
}
cam = {
    Start3D = function(origin, angles, fov, x, y, w, h, znear, zfar)
        camera = { origin = origin, angles = angles, fov = fov, x = x, y = y, w = w, h = h, znear = znear, zfar = zfar,
            target = state.target }
        cameras[#cameras + 1] = camera
        record({ what = "start3d", fov = fov })
    end,
    End3D = function() record({ what = "end3d" }) end,
    Start2D = function() state.depth2D = state.depth2D + 1 end,
    End2D = function() state.depth2D = state.depth2D - 1 end,
}
surface = {
    SetMaterial = function() end,
    SetDrawColor = function() end,
    DrawTexturedRect = function() record({ what = "2d" }) end,
    DrawRect = function() record({ what = "2d" }) end,
}
local building
mesh = {
    Begin = function(_, count) building = { what = "mesh", material = state.material, count = count, vertices = {} } end,
    Position = function(v) building.cur = { x = v.x, y = v.y, z = v.z } end,
    TexCoord = function(_, u, v) building.cur.u, building.cur.v = u, v end,
    Color = function() end,
    AdvanceVertex = function() building.vertices[#building.vertices + 1] = building.cur end,
    End = function()
        record(building)
        building = nil
    end,
}
local created = {}
function CreateMaterial(name, shader, values)
    local m = { name = name, shader = shader, values = values }
    created[name] = m
    return m
end
local targets = {}
function GetRenderTargetEx(name, w, h)
    local t = targets[name]
    if not t then
        t = { name = name, w = w, h = h, Width = function(s) return s.w end, Height = function(s) return s.h end,
            GetName = function(s) return s.name end }
        targets[name] = t
    end
    return t
end
local configured = {}
RemixConfig = {
    SetConfigVariable = function(key, value)
        configured[#configured + 1] = { key = key, value = value }
        return true
    end,
}

-- Models for util.GetModelMeshes: the hide model, a disc at the eyepiece seen along x (as MW Base's and MWB Extend
-- Attachment's hide models are), as triangles.
local meshes = {}
local meshCalls = 0
util.GetModelMeshes = function(model)
    meshCalls = meshCalls + 1
    return meshes[model]
end
local function v(x, y, z) return { pos = Vector(x, y, z) } end
local function discTriangles(x, count, radius, cy, cz)
    local out = {}
    for i = 1, count do
        local a0, a1 = ((i - 1) / count) * 2 * math.pi, (i / count) * 2 * math.pi
        out[#out + 1] = v(x, cy, cz)
        out[#out + 1] = v(x, cy + radius * math.cos(a0), cz + radius * math.sin(a0))
        out[#out + 1] = v(x, cy + radius * math.cos(a1), cz + radius * math.sin(a1))
    end
    return out
end
meshes["models/extend/fourx_lh.mdl"] = { { material = "viper/mw/attachments/attachment_vm_scope_vz_lens",
    triangles = discTriangles(-1.65, 16, 0.7, 0, 1.4) } }
meshes["models/extend/hybrid_lh.mdl"] = { { material = "viper/mw/attachments/attachment_vm_scope_vz_lens",
    triangles = discTriangles(-1.0, 16, 0.5, 0, 1.0) } }

local Entity = {}
Entity.__index = Entity
local entities = {}
-- The scope's root bone 12 units ahead of the eye and 1.4 below it: its eyepiece's centre on the view's axis.
local BONE_AT = Vector(12, 0, -1.4)
local function entity(name, model, materials)
    local e = setmetatable({ name = name, model = model, materials = materials or {}, bodygroups = {}, valid = true,
        pos = Vector(0, 0, 0), ang = Angle(0, 0, 0) }, Entity)
    entities[name] = e
    return e
end
function Entity:IsValid() return self.valid end
function Entity:GetModel() return self.model end
function Entity:GetMaterials() return self.materials end
function Entity:SetupBones() record({ what = "bones", ent = self.name, op = "setup" }) end
function Entity:InvalidateBoneCache() record({ what = "bones", ent = self.name, op = "invalidate" }) end
function Entity:GetBoneMatrix()
    return { GetTranslation = function() return Vector(BONE_AT.x, BONE_AT.y, BONE_AT.z) end,
             GetAngles = function() return Angle(0, 0, 0) end }
end
function Entity:SetPos(p) self.pos = p end
function Entity:SetAngles(a) self.ang = a end
function Entity:GetPos() return self.pos end
function Entity:GetAngles() return self.ang end
function Entity:FindBodygroupByName() return -1 end
function Entity:SetBodygroup(index, value) self.bodygroups[index] = value end
function Entity:ManipulateBoneScale(_, scale) self.scale = scale end
function Entity:DrawModel() record({ what = "draw", ent = self.name }) end

-- MW Base's sights, stood in by their draws in MW Base's order (not MW Base's code): an optic's Render marks the hide
-- model's outline in the stencil, draws the scope cut there, a thermal picture inside it, then the hide model with the
-- reticle (DoReticleStencil) and its lens picture into a small target; a sight's DoReticleStencil draws its model into
-- the stencil, then the reticle quad where the model is.
local RT = { name = "mw19_rt" }
local function reticleStencil(self, model, ret, weapon)
    render.SetStencilEnable(true)
    render.SetStencilCompareFunction(STENCIL_ALWAYS)
    render.SetStencilReferenceValue(MWBASE_STENCIL_REFVALUE + 1)
    if ret and ret.Squash then model:ManipulateBoneScale(0, ret.Squash) end
    model:DrawModel()
    render.SetStencilCompareFunction(STENCIL_EQUAL)
    render.SetMaterial(ret and ret.Material)
    render.DrawQuadEasy()
    render.SetStencilEnable(false)
end
local function opticRender(self, weapon)
    local through = weapon.aimed
    self.m_Model:SetBodygroup(self.m_Model:FindBodygroupByName(self.Optic.LensBodygroup), through and 0 or 1)
    if not through then
        self.m_Model:DrawModel()
        return
    end
    render.SetStencilEnable(true)
    render.SetStencilReferenceValue(MWBASE_STENCIL_REFVALUE + 2)
    render.SetStencilCompareFunction(STENCIL_NEVER)
    self.m_Model:SetupBones()
    local matrix = self.m_Model:GetBoneMatrix(0)
    self.hideModel:SetPos(matrix:GetTranslation())
    self.hideModel:SetAngles(matrix:GetAngles())
    self.hideModel:DrawModel()
    render.SetStencilCompareFunction(STENCIL_NOTEQUAL)
    self.m_Model:DrawModel()
    render.SetStencilCompareFunction(STENCIL_EQUAL)
    if self.Optic.Thermal then self:DrawThermal(weapon) end
    render.SetStencilEnable(false)
    self:DoReticleStencil(self.hideModel, self.Reticle, weapon)
    render.PushRenderTarget(RT)
    cam.Start2D()
    surface.DrawTexturedRect()
    cam.End2D()
    render.PopRenderTarget()
end
local function drawThermal(self, weapon)
    weapon.thermalDrawn = (weapon.thermalDrawn or 0) + 1
    cam.Start2D()
    surface.DrawRect()
    cam.End2D()
    if weapon.hands then weapon.hands() end
    render.SetStencilCompareFunction(STENCIL_LESS)
    cam.Start2D()
    record({ what = "bodies" })
    cam.End2D()
    render.SetStencilEnable(false)
end
local function sightReticleRender(self, weapon)
    self:DoReticleStencil(self.m_Model, self.Reticle, weapon)
end
local function hybridRender(self, weapon)
    if weapon.reflex then
        self:DoReticleStencil(self.m_Model, self.ReticleHybrid, weapon)
    else
        MW_ATTS.att_optic.Render(self, weapon)
    end
end

-- MW_ATTS as MW Base's loader leaves it: each class has its own copies of what it inherits.
local function copy(t)
    local out = {}
    for k, value in pairs(t) do out[k] = istable(value) and copy(value) or value end
    return out
end
local function setupMWBase()
    MW_ATTS = {}
    MW_ATTS.att_base = { Render = function() end }
    MW_ATTS.att_sight = { Base = "att_base", Render = MW_ATTS.att_base.Render }
    MW_ATTS.att_sight_reticle = { Base = "att_sight", Render = sightReticleRender, DoReticleStencil = reticleStencil }
    MW_ATTS.att_optic = { Base = "att_sight_reticle", Render = opticRender, DoReticleStencil = reticleStencil,
        DrawThermal = drawThermal }
    MW_ATTS.att_optic_4x = copy(MW_ATTS.att_optic)
    MW_ATTS.att_optic_4x.Base = "att_optic"
    MW_ATTS.att_hybrid = copy(MW_ATTS.att_optic)
    MW_ATTS.att_hybrid.Base, MW_ATTS.att_hybrid.Render = "att_optic", hybridRender
    MW_ATTS.mw2_fourx_05 = copy(MW_ATTS.att_optic_4x)
    MW_ATTS.mw2_fourx_05.Base = "att_optic_4x"
    MW_ATTS.mw2_fourx_05.Optic = { LensBodygroup = "lens", Thermal = false }
    MW_ATTS.mw2_fourx_05.Reticle = { Material = "reticles/marks_18" }
    MW_ATTS.mw2_scope_ft02 = copy(MW_ATTS.mw2_fourx_05)
    MW_ATTS.mw2_scope_ft02.Optic.Thermal = true
    MW_ATTS.mw2_hybrid_06_pro = copy(MW_ATTS.att_hybrid)
    MW_ATTS.mw2_hybrid_06_pro.Optic = { LensBodygroup = "lens", Thermal = false }
    MW_ATTS.mw2_hybrid_06_pro.Reticle = { Material = "reticles/marks_39" }
    MW_ATTS.mw2_hybrid_06_pro.ReticleHybrid = { Material = "viper/shared/reticles/aimpoint_reticle" }
    MW_ATTS.mw2_holo_01 = copy(MW_ATTS.att_sight_reticle)
    MW_ATTS.mw2_holo_01.Base = "att_sight_reticle"
    MW_ATTS.mw2_holo_01.Reticle = { Material = "reticles/holo", Squash = 0.5 }
    -- An add-on's own DoReticleStencil that calls its base class's (as MWB Extend Attachment's APEX PIP does).
    MW_ATTS.apex_pip = copy(MW_ATTS.mw2_holo_01)
    MW_ATTS.apex_pip.DoReticleStencil = function(self, model, ret, weapon)
        self.pipInit = true
        return MW_ATTS.att_sight_reticle.DoReticleStencil(self, model, ret, weapon)
    end
end

-- An attachment put on a gun: MW Base copies its class.
local function attachment(class, model, hide)
    local att = copy(MW_ATTS[class])
    att.ClassName = class
    att.m_Model = model
    att.hideModel = hide
    return att
end

local viewModel = {
    Draw = function(self)
        self.seenMenu = MW_CUSTOMIZEMENU
        self.draws = (self.draws or 0) + 1
    end,
    ViewBlur = function(self) self.blurred = (self.blurred or 0) + 1 end,
}
weapons = { GetStored = function(class) if class == "mg_base" then return { ClassName = "mg_base" } end end }
scripted_ents = { GetStored = function(class) if class == "mg_viewmodel" then return { t = viewModel } end end }
local localWeapons = {}
LocalPlayer = function()
    return { IsValid = function() return true end, GetWeapons = function() return localWeapons end }
end

local function weapon(atts, fields)
    local w = fields or {}
    w.IsValid = function() return true end
    w.GetAllAttachmentsInUse = function() return atts end
    return w
end

dofile(patcherDir .. "/sh_core.lua")
dofile(patcherDir .. "/cl_intercepts.lua")

local function load()
    if MW_ATTS == nil then setupMWBase() end
    local mwb = dofile(source)
    assert(istable(mwb) and isfunction(mwb.DrawWindow), "the patch module")
    return mwb
end

-- One frame: the view model pass (fn), GMod's PreDrawEffects with the screen bound, PostRender.
local function frame(fn)
    frameNo = frameNo + 1
    log, phase, reads, camera, cameras = {}, "traced", 0, nil, {}
    fn()
    run("PreDrawEffects")
    run("PostRender")
    return log
end
local function find(entries, test)
    local out = {}
    for _, e in ipairs(entries) do if test(e) then out[#out + 1] = e end end
    return out
end
local function draws(entries, name, ph)
    return find(entries, function(e) return e.what == "draw" and e.ent == name and (ph == nil or e.phase == ph) end)
end
local function quads(entries, ph)
    return find(entries, function(e) return e.what == "quad" and (ph == nil or e.phase == ph) end)
end
local SCOPE = "nativeloader_arc9_scope_v1"
local function windows(entries, ph)
    return find(entries, function(e)
        return e.what == "mesh" and e.target == nil and e.material and e.material.name == "nativeloader_mwbase_scope_window"
            and (ph == nil or e.phase == ph)
    end)
end
local function cameraTriangles(entries)
    return find(entries, function(e) return e.what == "mesh" and e.target and e.target.name == SCOPE end)
end

local function fourx(class)
    local scope = entity("scope", "models/extend/fourx.mdl", { "mw2/scopes/fourx05/att_fourx05_v0", "lens/4x_lens" })
    local hide = entity("hide", "models/extend/fourx_lh.mdl", { "viper/mw/attachments/attachment_vm_scope_vz_lens" })
    return attachment(class or "mw2_fourx_05", scope, hide), scope, hide
end

if scenario == "bug" then
    -- MW Base's own drawing (the switch off): the scope, the hide model and the reticle quad all go to the path tracer,
    -- which has no stencil: no window, nothing drawn after the image.
    convars.rtx_patcher_mwbase_sights = "0"
    local mwb = load()
    local att = fourx()
    local w = weapon({ att }, { aimed = true })
    local entries = frame(function() att:Render(w) end)
    eq(#draws(entries, "scope", "traced"), 1, "the scope traced, its glass with it")
    eq(#draws(entries, "hide", "traced"), 2, "the hide model traced twice")
    eq(#quads(entries, "traced"), 1, "the reticle quad traced, behind the glass")
    eq(#windows(entries), 0, "no window")
    eq(reads, 0, "no read")
    eq(mwb.SightsOn(), false)
elseif scenario == "optic" then
    local mwb = load()
    local att, scope, hide = fourx()
    local w = weapon({ att }, { aimed = true })
    local entries = frame(function() att:Render(w) end)
    eq(#draws(entries, "scope", "traced"), 1, "the scope traced once")
    eq(#draws(entries, "hide", "traced"), 0, "no hide model for the path tracer")
    eq(#quads(entries, "traced"), 0, "no reticle quad for the path tracer")
    -- The window: the hide model's triangles, traced, just in front of it, with its place on the screen.
    local win = windows(entries, "traced")
    eq(#win, 1, "one window")
    eq(#win[1].vertices, 48, "the hide model's triangles")
    eq(win[1].stencil, false, "drawn after MW Base's stencil section")
    for _, p in ipairs(win[1].vertices) do
        if not (p.x < BONE_AT.x - 1.65 and p.x > BONE_AT.x - 1.65 - 0.11) then error("not lifted towards the eye: " .. p.x) end
        if not (p.u > 0.3 and p.u < 0.7 and p.v > 0.3 and p.v < 0.7) then error("not where the eyepiece is on screen") end
    end
    -- The centre of the eyepiece, on the view's axis, is the middle of the camera's square.
    near(win[1].vertices[1].u, 0.5, "centre u")
    near(win[1].vertices[1].v, 0.5, "centre v")
    -- Its camera: one empty triangle into the raytraced target, before the window, a square of the target's height,
    -- the view's angles and height-wide field of view, 8 units ahead (no gun front measured here).
    local tri = cameraTriangles(entries)
    eq(#tri, 1, "one camera triangle")
    eq(#tri[1].vertices, 3)
    local cam1 = cameras[1]
    eq(cam1.target.name, SCOPE)
    eq(cam1.w, 508)
    eq(cam1.h, 508)
    near(cam1.fov, math.deg(2 * math.atan(math.tan(math.rad(39.32) * 0.5) * 1080 / 1920)), "the view's height-wide fov")
    near(cam1.origin.x, 8, "8 units ahead")
    eq(#configured, 1, "the target's hash given to the runtime once")
    eq(configured[1].key, "rtx.raytracedRenderTargetTextures")
    eq(configured[1].value, "0x9F721457A944740A")
    -- After the view models: one read, then the hide model with its lens picture and the reticle inside it.
    eq(reads, 1, "one read after the view models")
    local raster = draws(entries, "hide", "raster")
    eq(#raster, 2, "the hide model's outline, then its look, over the image")
    eq(raster[1].override, "rtx_patcher_mwbase_outline", "the outline with a plain material")
    eq(raster[1].colour, false, "into the stencil only")
    eq(raster[1].depthWrite, false, "no depth")
    eq(raster[1].stencil, true, "marking the outline")
    eq(raster[2].override, nil, "then its own material")
    eq(raster[2].colour, true, "with its lens picture")
    eq(raster[2].depthWrite, true)
    eq(state.override, nil, "the material override put back")
    local q = quads(entries, "raster")
    eq(#q, 1, "the reticle over the image")
    eq(q[1].stencil and q[1].compare, STENCIL_EQUAL, "inside the outline")
    eq(q[1].material, "reticles/marks_18")
    -- MW Base's reticle point follows the scope's last bone build: built again after the read, before the reticle.
    local order = {}
    for _, e in ipairs(entries) do
        if e.phase == "raster" and (e.what == "bones" and e.ent == "scope" or e.what == "quad") then
            order[#order + 1] = e.what == "quad" and "quad" or e.op
        end
    end
    eq(table.concat(order, ","), "invalidate,setup,quad", "the scope's bones built again before the reticle")
    eq(camera.fov, 39.83, "the view model's field of view")
    eq(camera.znear, 1)
    eq(#draws(entries, "scope", "raster"), 0, "the scope is the path tracer's")
    eq(att.hideModel == hide, true, "the hide model put back")
    eq(hide.pos.x, BONE_AT.x, "MW Base's position passed on")
    -- The 2D lens picture into MW Base's small target stays in the view model pass.
    eq(#find(entries, function(e) return e.what == "2d" and e.target == RT end), 1, "the lens picture drawn")
    eq(mwb.stats.optics, 1)
    eq(mwb.stats.windows, 1)
    eq(mwb.stats.drawn, 1)
    eq(scope.valid, true)
    -- A second frame: the target and its hash are not made again.
    frame(function() att:Render(w) end)
    eq(#configured, 1)
    eq(meshCalls, 1, "the hide model's triangles read once")
elseif scenario == "ahead" then
    -- The window's camera starts past the gun's front: its furthest attachment point, scaled as the runtime scales the
    -- view model, plus 2; at least 8, at most 24; points beyond 128 units are not where the gun is.
    load()
    local att = fourx()
    local muzzle = Vector(60, 0, 0)
    local vm = { IsValid = function() return true end,
        GetAttachments = function() return { { id = 1 }, { id = 2 } } end,
        GetAttachment = function(_, id) return { Pos = id == 1 and muzzle or Vector(500, 0, 0) } end }
    local w = weapon({ att }, { aimed = true, GetViewModel = function() return vm end })
    frame(function() att:Render(w) end)
    near(cameras[1].origin.x, 60 * 0.25 + 2, "past the muzzle")
    muzzle = Vector(100, 0, 0)
    frame(function() att:Render(w) end)
    near(cameras[1].origin.x, 24, "at most 24")
    muzzle = Vector(10, 0, 0)
    frame(function() att:Render(w) end)
    near(cameras[1].origin.x, 8, "at least 8")
    -- A wall nearer than that along the view: the camera stays 1 unit in front of it.
    muzzle = Vector(60, 0, 0)
    local traced
    util.TraceLine = function(t)
        traced = t
        return { Hit = true, Fraction = 0.5 }
    end
    frame(function() att:Render(w) end)
    near(cameras[1].origin.x, 17 * 0.5 - 1, "in front of the wall")
    near(traced.endpos.x, 17, "traced as far as the camera would be")
elseif scenario == "hip" then
    -- Not looked through: MW Base's drawing as it is, no window, no read.
    load()
    local att = fourx()
    local w = weapon({ att }, { aimed = false })
    local entries = frame(function() att:Render(w) end)
    eq(#draws(entries, "scope", "traced"), 1)
    eq(#windows(entries), 0)
    eq(reads, 0)
    eq(#find(entries, function(e) return e.phase == "raster" end), 0)
elseif scenario == "reticle" then
    -- A holographic sight: its model for the path tracer, its reticle over the image inside the model's outline.
    local mwb = load()
    local holo = entity("holo", "models/extend/holo.mdl", { "holo_body", "lens/att_lens_holo" })
    local att = attachment("mw2_holo_01", holo)
    local w = weapon({ att })
    local entries = frame(function() att:Render(w) end)
    local traced = draws(entries, "holo", "traced")
    eq(#traced, 1, "the sight traced")
    eq(traced[1].colour, true)
    eq(#quads(entries, "traced"), 0, "no reticle for the path tracer")
    eq(#windows(entries), 0, "no window for a sight without magnification")
    eq(reads, 1)
    local raster = draws(entries, "holo", "raster")
    eq(#raster, 1, "the sight's outline over the image")
    eq(raster[1].colour, false, "into the stencil only")
    eq(raster[1].override, "rtx_patcher_mwbase_outline", "with a plain material")
    eq(raster[1].depthWrite, false, "no depth")
    local q = quads(entries, "raster")
    eq(#q, 1)
    eq(q[1].compare, STENCIL_EQUAL)
    eq(holo.scale, 0.5, "MW Base's squash applied")
    eq(mwb.stats.reticles, 1)
    -- The add-on's own DoReticleStencil reaches MW Base's through its base class: the same.
    local pipModel = entity("pip", "models/extend/pip.mdl", { "pip_body" })
    local pip = attachment("apex_pip", pipModel)
    local pipEntries = frame(function() pip:Render(w) end)
    eq(pip.pipInit, true)
    eq(#draws(pipEntries, "pip", "traced"), 1)
    eq(#quads(pipEntries, "traced"), 0)
    eq(#quads(pipEntries, "raster"), 1)
elseif scenario == "thermal" then
    -- A thermal scope: its picture inside the hide model's outline, after the image (2D in the view models is left out).
    load()
    local att = fourx("mw2_scope_ft02")
    local w = weapon({ att }, { aimed = true })
    local entries = frame(function() att:Render(w) end)
    eq(#find(entries, function(e) return e.what == "2d" and e.target == nil and e.phase == "traced" end), 0,
        "no 2D into the screen in the view model pass")
    local pic = find(entries, function(e) return e.what == "2d" and e.target == nil and e.phase == "raster" end)
    eq(#pic, 1, "the thermal picture after the image")
    eq(pic[1].stencil and pic[1].compare, STENCIL_EQUAL, "inside the outline")
    eq(pic[1].ref, MWBASE_STENCIL_REFVALUE + 2, "MW Base's reference value")
    eq(w.thermalDrawn, 1)
    local mark = draws(entries, "hide", "raster")[1]
    eq(mark.override, "rtx_patcher_mwbase_outline", "the thermal outline with a plain material")
    eq(mark.compare, STENCIL_NEVER)
    eq(#windows(entries), 1)
    eq(#quads(entries, "raster"), 1)
elseif scenario == "nested" then
    -- The thermal picture draws the hands, which may draw MW Base's view model again with its optic and sights: that
    -- nested draw does nothing, so the stencil stays on for the bodies' colour (a white veil over the screen otherwise).
    load()
    local att = fourx("mw2_scope_ft02")
    local holo = attachment("mw2_holo_01", entity("holo", "models/extend/holo.mdl", { "holo_body" }))
    local vm = {}
    local w = weapon({ att, holo }, { aimed = true })
    w.hands = function()
        viewModel.Draw(vm, 0)
        att:Render(w)
        holo:Render(w)
        att:DoReticleStencil(entities.hide, att.Reticle, w)
    end
    local entries = frame(function() att:Render(w) end)
    local bodies = find(entries, function(e) return e.what == "bodies" end)
    eq(#bodies, 1, "the thermal picture once")
    eq(bodies[1].phase, "raster")
    eq(bodies[1].stencil, true, "the stencil still on for the bodies' colour")
    eq(bodies[1].compare, STENCIL_LESS)
    eq(vm.draws, nil, "the view model not drawn again")
    eq(#draws(entries, "scope", "raster"), 0, "no nested optic")
    eq(#draws(entries, "holo", "raster"), 0, "no nested sight")
    eq(#quads(entries, "raster"), 1, "only this patch's reticle")
    -- Outside that pass, the view model's draw and a sight run as before.
    viewModel.Draw(vm, 0)
    eq(vm.draws, 1)
elseif scenario == "hybrid" then
    -- A hybrid through its scope: an optic with its window; through its red dot: a reticle sight.
    local mwb = load()
    local model = entity("hybrid", "models/extend/hybrid.mdl", { "mw2/scopes/hybrid_06", "lens/4x_lens" })
    local hide = entity("hide", "models/extend/hybrid_lh.mdl", { "viper/mw/attachments/attachment_vm_scope_vz_lens" })
    local att = attachment("mw2_hybrid_06_pro", model, hide)
    local w = weapon({ att }, { aimed = true })
    local entries = frame(function() att:Render(w) end)
    eq(#draws(entries, "hybrid", "traced"), 1)
    eq(#windows(entries, "traced"), 1, "the scope's window")
    eq(#quads(entries, "raster"), 1)
    eq(quads(entries, "raster")[1].material, "reticles/marks_39")
    w.reflex = true
    local reflex = frame(function() att:Render(w) end)
    eq(#windows(reflex), 0, "no window through the red dot")
    eq(#draws(reflex, "hybrid", "traced"), 1)
    eq(#draws(reflex, "hybrid", "raster"), 1)
    eq(draws(reflex, "hybrid", "raster")[1].colour, false)
    eq(draws(reflex, "hybrid", "raster")[1].override, "rtx_patcher_mwbase_outline")
    local q = quads(reflex, "raster")
    eq(#q, 1)
    eq(q[1].material, "viper/shared/reticles/aimpoint_reticle")
    eq(mwb.stats.optics, 1)
elseif scenario == "no-runtime" then
    -- A runtime without RemixConfig: no window (the glass shows, as before), the reticle and the rim still drawn.
    RemixConfig = nil
    local mwb = load()
    local att = fourx()
    local w = weapon({ att }, { aimed = true })
    local entries = frame(function() att:Render(w) end)
    eq(#windows(entries), 0)
    eq(#cameraTriangles(entries), 0)
    eq(mwb.View.ready, false)
    eq(mwb.View.reason, "no RemixConfig.SetConfigVariable")
    eq(#quads(entries, "raster"), 1)
    eq(#draws(entries, "hide", "raster"), 2)
elseif scenario == "instances" then
    -- Attachments made before the patch are wrapped when MW Base builds the gun again; copies of wrapped classes are not
    -- wrapped twice; a developer reload's new functions (same source and line) are wrapped too.
    setupMWBase()
    -- MW Base compiles its attachment files under their path: the optic's Render as such a chunk.
    OPTIC_RENDER = opticRender
    local code = "return function(self, weapon) return OPTIC_RENDER(self, weapon) end"
    local chunk = "@weapons/mg_base/modules/attachmentss/base/att_optic.lua"
    local compiled = loadstring(code, chunk)()
    for _, class in pairs(MW_ATTS) do
        if class.Render == opticRender then class.Render = compiled end
    end
    local early = attachment("mw2_fourx_05", entity("scope", "models/extend/fourx.mdl", {}),
        entity("hide", "models/extend/fourx_lh.mdl", { "x" }))
    local w = weapon({ early }, { aimed = true })
    localWeapons = {}
    local mwb = load()
    eq(RTXPatcher.State.applied.mwbase ~= nil, true, "applied")
    local before = frame(function() early:Render(w) end)
    eq(#quads(before, "traced"), 1, "not yet wrapped: MW Base's own drawing")
    run("OnBuildCustomizedGun", w)
    local after = frame(function() early:Render(w) end)
    eq(#quads(after, "traced"), 0)
    eq(#quads(after, "raster"), 1, "wrapped at the rebuild")
    local late = attachment("mw2_fourx_05", entity("scope", "models/extend/fourx.mdl", {}),
        entity("hide", "models/extend/fourx_lh.mdl", { "x" }))
    local renderBefore = late.Render
    mwb.WrapWeapon(weapon({ late }))
    eq(late.Render, renderBefore, "a copy of a wrapped class is not wrapped again")
    local once = frame(function() late:Render(w) end)
    eq(#draws(once, "hide", "raster"), 2, "drawn once (its outline and its look)")
    eq(#windows(once), 1, "one window")
    -- A developer reload: MW Base compiles its attachments anew (new functions from the same source and lines).
    local reloadedRender = loadstring(code, chunk)()
    eq(reloadedRender ~= compiled, true, "a new function")
    local reloaded = attachment("mw2_fourx_05", entity("scope", "models/extend/fourx.mdl", {}),
        entity("hide", "models/extend/fourx_lh.mdl", { "x" }))
    reloaded.Render = reloadedRender
    run("OnBuildCustomizedGun", weapon({ reloaded }))
    local r = frame(function() reloaded:Render(w) end)
    eq(#quads(r, "raster"), 1, "the reload's function wrapped")
    eq(#quads(r, "traced"), 0)
elseif scenario == "switch" then
    load()
    local att = fourx()
    local w = weapon({ att }, { aimed = true })
    eq(#quads(frame(function() att:Render(w) end), "raster"), 1, "on")
    convars.rtx_patcher_mwbase_sights = "0"
    local off = frame(function() att:Render(w) end)
    eq(#quads(off, "traced"), 1, "off: MW Base's own")
    eq(#windows(off), 0)
    eq(reads, 0)
    convars.rtx_patcher_mwbase_sights = "1"
    convars.rtx_patcher_mwbase = "0"
    eq(#quads(frame(function() att:Render(w) end), "traced"), 1, "rtx_patcher_mwbase 0 turns it off too")
    convars.rtx_patcher_mwbase = "1"
    eq(#quads(frame(function() att:Render(w) end), "raster"), 1, "on again")
elseif scenario == "frames" then
    -- Two view model passes in one frame: one draw after the image. A view into a render target draws nothing there;
    -- what waited is gone at the frame's end.
    load()
    local att = fourx()
    local w = weapon({ att }, { aimed = true })
    local twice = frame(function() att:Render(w) att:Render(w) end)
    eq(#draws(twice, "hide", "raster"), 2, "drawn once (its outline and its look)")
    eq(reads, 1)
    frameNo = frameNo + 1
    log, phase, reads = {}, "traced", 0
    att:Render(w)
    state.target = { name = "rt" }
    run("PreDrawEffects")
    eq(reads, 0, "nothing inside a render target's view")
    state.target = nil
    run("PostRender")
    run("PreDrawEffects")
    eq(reads, 0, "gone at the frame's end")
    local nothing = frame(function() end)
    eq(#nothing, 0, "a frame without MW Base's sights: no read")
elseif scenario == "companion" then
    -- The companion's window closes before the read (a read inside it would wait for its end).
    local flushed = 0
    NativeLoaderViewModelPass = { Flush = function() flushed = flushed + 1 end }
    load()
    local att = fourx()
    local w = weapon({ att }, { aimed = true })
    frame(function() att:Render(w) end)
    eq(flushed, 1)
    NativeLoaderViewModelPass = nil
elseif scenario == "blur" then
    -- MW Base's view blur (a screen read and 2D inside the view model) does nothing in RTX sessions.
    load()
    local vm = { LerpBlur = 3, GetOwner = function() return nil end }
    viewModel.ViewBlur(vm)
    eq(vm.blurred, nil)
    eq(vm.LerpBlur, 0)
    convars.rtx_patcher_mwbase_sights = "0"
    viewModel.ViewBlur(vm)
    eq(vm.blurred, 1, "MW Base's own with the sights off")
elseif scenario == "error" then
    -- MW Base's error goes on with its own message; the hide model and the thermal picture are put back, nothing waits.
    load()
    local att = fourx()
    local w = weapon({ att }, { aimed = true })
    local thermal = att.DrawThermal
    att.DoReticleStencil = function() error("MW Base failed", 0) end
    frameNo = frameNo + 1
    local ok, err = pcall(att.Render, att, w)
    eq(ok, false)
    eq(err, "MW Base failed")
    eq(att.hideModel == entities.hide, true, "the hide model put back")
    eq(att.DrawThermal, thermal, "the thermal picture put back")
    run("PreDrawEffects")
    eq(reads, 0, "nothing waits")
elseif scenario == "customization" then
    -- While customizing, MW Base's view model is drawn as in play.
    load()
    local menu = { IsValid = function() return true end }
    MW_CUSTOMIZEMENU = menu
    local vm = {}
    viewModel.Draw(vm, 0)
    eq(vm.seenMenu, nil, "drawn without the menu")
    eq(MW_CUSTOMIZEMENU, menu, "the menu put back")
    convars.rtx_patcher_mwbase_customization = "0"
    viewModel.Draw(vm, 0)
    eq(vm.seenMenu, menu, "MW Base's own with the setting off")
    MW_CUSTOMIZEMENU = nil
elseif scenario == "not-ready" then
    MW_ATTS = nil
    dofile(source)
    local ready, reason = RTXPatcher.Patches.mwbase.depends()
    eq(ready, false)
    eq(reason, "MW_ATTS missing")
    assert(isfunction(commands.rtx_patcher_mwbase_status), "the status command")
else
    error("unknown scenario " .. tostring(scenario))
end
print("PASS " .. scenario)
