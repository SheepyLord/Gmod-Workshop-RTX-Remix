-- MIT. How glass shines: the renderer's part of it (rtx.gmod.*), for the Glass settings page: bright edges and cracks, the light that falls through broken glass,
-- and lamps in the mirror of glass and water. Each player's own, at once, in percent of what it was made with. The companion's renderer_options.lua writes only what
-- somebody changed here, so what was saved in Remix's own menu (Alt+X) stays.
local C=NLGlass.Config
local L=NLGlass.I18n.L
local R=file.Exists("nativeloader/renderer_options.lua","LUA") and include("nativeloader/renderer_options.lua") or nil
local Shine={}
NLGlass.Shine=Shine
-- name, default, most, help; the option of the renderer and what stands for 100 percent there (none: a switch).
-- (Edges: at 137 percent they were as thick and white as chalk, so they end at 125.)
Shine.SETTINGS={
    {"rtx_glass_edges","100",125,"How bright the edges and cracks of broken glass are, percent","rtx.gmod.glassEdgeGlints",2},
    {"rtx_glass_light","1",1,"Light falls through broken glass, with the shadows and bands of light it throws (0: it throws no shadow)","rtx.gmod.glassLight"},
    {"rtx_glass_light_bands","100",200,"How strong the bands of light are that the sun draws through glass, percent","rtx.gmod.glassLightPattern",1},
    {"rtx_glass_lamps","100",200,"How bright lamps and flashlights are in the mirror of glass and water, and as glints on broken glass, percent","rtx.gmod.lampGlints",1},
}
for _,s in ipairs(Shine.SETTINGS) do
    local name,option,whole=s[1],s[5],s[6]
    local cv=CreateClientConVar(name,s[2],true,false,s[4],0,s[3])
    if R then
        R.Add(name,{cv},function()
            if not whole then return {[option]=cv:GetBool() and "True" or "False"} end
            return {[option]=string.format("%.3f",math.Clamp(cv:GetFloat(),0,s[3])/100*whole)}
        end)
    end
    -- (the page's reset, and the one for everything, go through this list)
    C.Debris[#C.Debris+1]={name,s[2]}
end
function Shine.Rows(panel)
    panel:Help(L("Bright edges and cracks (%)")) panel:NumSlider("","rtx_glass_edges",0,125,0)
    panel:CheckBox(L("Light falls through broken glass"),"rtx_glass_light")
    panel:Help(L("It throws shadows with dark outlines, and the sun draws soft bands of light on the floor. Off: broken glass throws no shadow."))
    local words=panel:Help(L("Bands of light on the floor (%)"))
    local bands=panel:NumSlider("","rtx_glass_light_bands",0,200,0)
    local think=bands.Think
    bands.Think=function(self)
        if think then think(self) end
        local on=GetConVar("rtx_glass_light"):GetBool()
        if self.NLGlassOn~=on then self.NLGlassOn=on self:SetEnabled(on) self:SetAlpha(on and 255 or 110) words:SetAlpha(on and 255 or 110) end
    end
    panel:Help(L("Lamps mirrored in glass and water (%)")) panel:NumSlider("","rtx_glass_lamps",0,200,0)
    panel:Help(L("Your flashlight, too, and the glints of lamps on broken glass."))
end
