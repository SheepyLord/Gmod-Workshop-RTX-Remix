-- Native loader (ADR 0395): in a start without RTX this class is left out and nothing here runs: the companion drops what is marked (the base only lets the game hand the table to it, as the game refuses one with neither type nor base).
if NativeLoaderRTXStart and not NativeLoaderRTXStart() then ENT.Type = "anim" ENT.Base = "base_anim" ENT.NativeLoaderStandDown = true return end
-- MIT. Collision, weight and sound of a body, from its text.
AddCSLuaFile("shared.lua") AddCSLuaFile("cl_init.lua") include("shared.lua")
local X,O=NLGlass.Optics,NLGlass.OpticShapes
-- To the engine a thing is made of what the model that stands in for it is made of: the marks and sounds of bullets.
local MODELS={glass=NLGlass.Server.MODEL,ice=NLGlass.Server.MODEL,metal="models/props_phx/construct/metal_plate1.mdl"}
function ENT:Initialize()
    local look,shape,sizes=X.Decode(self:GetOptic())
    if not shape then -- from the spawn menu, or a text that is none of ours
        shape=O.ById[self.NLGlassShape] and self.NLGlassShape or "prism"
        look,sizes=X.Look(X.USUAL[shape] or "crown"),O.Defaults(shape)
    end
    self:SetOptic(X.Encode(look,shape,sizes)) -- (rounded, and within the limits)
    self.NLGlassMade=self.NLGlassMade or X.Encode(look) -- what the tool's reload brings back
    self.NLGlassOptic=self:GetOptic() -- (kept by a saved game of the engine's)
    self:SetModel(MODELS[X.ById[look.id].feel]) self:SetRenderMode(RENDERMODE_NONE) self:DrawShadow(false)
    local parts={}
    for i,part in ipairs(O.Physics(shape,sizes)) do
        local points={} for k=1,#part,3 do points[#points+1]=Vector(part[k],part[k+1],part[k+2]) end
        parts[i]=points
    end
    if self:PhysicsInitMultiConvex(parts)==false or not IsValid(self:GetPhysicsObject()) then self:Remove() return end
    self:EnableCustomCollisions(true) self:SetMoveType(MOVETYPE_VPHYSICS) self:SetSolid(SOLID_VPHYSICS)
    self.NLGlassHolds={O.Measure(shape,sizes)}
    self:Weigh(look)
end
function ENT:Weigh(look)
    local phys=self:GetPhysicsObject()
    if not IsValid(phys) then return end
    local volume,area,rest=self.NLGlassHolds[1],self.NLGlassHolds[2],self.NLGlassHolds[3]
    phys:SetMass(math.min(5000,X.Weight(look,volume,area)+rest*X.METRE^3*2700)) -- (a rim and a handle of light metal)
    phys:SetMaterial(X.ById[look.id].feel)
end
function ENT:SetLook(look)
    local _,shape,sizes=X.Decode(self:GetOptic())
    if not look or not shape then return false end
    self:SetOptic(X.Encode(look,shape,sizes)) self.NLGlassOptic=self:GetOptic()
    self:Weigh(look)
    return true
end
function ENT:SpawnFunction(ply,trace,class)
    if not trace.Hit then return end
    local shape=(scripted_ents.Get(class) or {}).NLGlassShape or "prism"
    local at,turned=X.Put(shape,O.Defaults(shape),1,trace,ply)
    return NLGlass.OpticsServer.Body(ply,X.Look(X.USUAL[shape] or "crown"),shape,O.Defaults(shape),at,turned,true)
end
function ENT:OnRestore()
    timer.Simple(0,function()
        if not IsValid(self) then return end
        if self.NLGlassOptic then self:SetOptic(self.NLGlassOptic) end
        self:Initialize()
    end)
end
