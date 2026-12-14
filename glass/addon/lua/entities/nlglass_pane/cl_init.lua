-- Native loader (ADR 0395): in a start without RTX this class is left out and nothing here runs: the companion drops what is marked (the base only lets the game hand the table to it, as the game refuses one with neither type nor base).
if NativeLoaderRTXStart and not NativeLoaderRTXStart() then ENT.Type = "anim" ENT.Base = "base_anim" ENT.NativeLoaderStandDown = true return end
-- MIT. The global client renderer owns cached pane/crack meshes, not the placeholder model.
include("shared.lua")
function ENT:Draw() end
function ENT:DrawTranslucent() end
