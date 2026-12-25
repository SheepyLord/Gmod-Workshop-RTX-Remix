-- Native loader (ADR 0395): in a start without RTX this class is left out and nothing here runs: the companion drops what is marked (the base only lets the game hand the table to it, as the game refuses one with neither type nor base).
if NativeLoaderRTXStart and not NativeLoaderRTXStart() then ENT.Type = "anim" ENT.Base = "base_anim" ENT.NativeLoaderStandDown = true return end
-- MIT. Frozen collision is rebuilt only when a hole changes.
AddCSLuaFile("shared.lua") AddCSLuaFile("cl_init.lua") include("shared.lua")
local S=NLGlass.Server
function ENT:Initialize()
    -- The model only stands in, and a guest without this add-on's client side must not see it. But the engine takes the pane for what the model is
    -- made of, whatever its physics say (MAT_GLASS, glass's sounds): the plate it had before is a tile.
    self:SetModel(S.MODEL) self:SetRenderMode(RENDERMODE_NONE)
    if self.NLGlassLeftover then -- what a window of the engine's left in its frame, never without that window's record (a save has none)
        local r=S.Take(self)
        if r then S.Collision(r) else self:Remove() end
        return
    end
    local preset=self.NLGlassPreset or {}
    local w,h=preset.width or 96,preset.height or 64
    local def=self.NLGlassDefinition or S.Definition({{-w/2,-h/2},{w/2,-h/2},{w/2,h/2},{-w/2,h/2}},1,
        preset.kind or NLGlass.Config.Kind("rtx_glass_spawn_kind"))
    local frame=self.NLGlassFrame or {origin=self:GetPos(),angles=self:GetAngles(),material=NLGlass.Geometry.MATERIAL,color=self:GetColor()}
    self.NLGlassDefinition=NLGlass.Geometry.ValidDefinition(def)
    if not self.NLGlassDefinition then self:Remove() return end
    local r=S.Register(self,frame,self.NLGlassDefinition)
    if r then S.Collision(r) else self:Remove() end
end
function ENT:OnTakeDamage(dmg) S.Damage(self,dmg) end
function ENT:PhysicsCollide(data) S.Contact(self,data) end
function ENT:Touch(other) S.Body(self,other) end
function ENT:OnRestore()
    timer.Simple(0,function()
        if not IsValid(self) then return end
        local old=S.byEntity[self] if old then S.Forget(old) end
        self.NLGlassFrame=nil self:Initialize()
    end)
end
function ENT:PreEntityCopy()
    duplicator.StoreEntityModifier(self,"NLGlassPane",self.NLGlassDefinition)
end
duplicator.RegisterEntityModifier("NLGlassPane",function(ply,ent,data)
    if not IsValid(ent) or not ent.NLGlassDefinition then return end
    local def=NLGlass.Geometry.ValidDefinition(data)
    if not def then return end
    local old=S.byEntity[ent] if old then S.Forget(old) end
    ent.NLGlassDefinition=def ent.NLGlassFrame=nil ent.NLGlassOriginal=nil ent.NLGlassLeftover=nil ent:Initialize()
end)
