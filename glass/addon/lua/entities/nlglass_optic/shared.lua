-- MIT. A body of the tool "Glass & Optics": one class for all shapes. What it is stands in one short text (nlglass/optics.lua): look, shape, sizes. The classes of the
-- spawn menu (autorun/nlglass.lua) only name the shape that they begin with.
ENT.Type="anim"
ENT.Base="base_anim"
ENT.PrintName="#nlglass_optic"
ENT.Category="Glass Rewrite"
ENT.Spawnable=false
ENT.RenderGroup=RENDERGROUP_TRANSLUCENT
function ENT:SetupDataTables() self:NetworkVar("String",0,"Optic") end
