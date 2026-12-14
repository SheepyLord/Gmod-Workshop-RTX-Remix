-- Native loader (ADR 0395): in a start without RTX this class is left out and nothing here runs: the companion drops what is marked (the base only lets the game hand the table to it, as the game refuses one with neither type nor base).
if NativeLoaderRTXStart and not NativeLoaderRTXStart() then ENT.Type = "anim" ENT.Base = "base_anim" ENT.NativeLoaderStandDown = true return end
-- Records a static prop attached to a bone as a duplicator constraint, so
-- copying the target also copies the prop and re-attaches it on paste.
AddCSLuaFile()
ENT.Type='point'
ENT.PrintName=mmdhl.Localize(mmdhl.L'entity.attach_link')
ENT.Spawnable=false
function ENT:UpdateTransmitState() return TRANSMIT_NEVER end
