-- MIT. "Light through glass" on the Glass settings page: the light that glass, lenses and mirrors bend and gather (rtx.gmod.caustics.*, the renderer's part of the tool
-- "Glass & Optics"). Each player's own, at once. As in shine.lua the companion's renderer_options.lua writes only what somebody changed here.
local C=NLGlass.Config
local L=NLGlass.I18n.L
local function N(text) return text end
local R=file.Exists("nativeloader/renderer_options.lua","LUA") and include("nativeloader/renderer_options.lua") or nil
local K={}
NLGlass.Caustics=K
local function percent(v) return string.format("%.3f",v/100) end
-- name, default, most, help, the option of the renderer and how it takes the number.
K.SETTINGS={
    {"rtx_glass_caustics","2",3,"Light that glass, lenses and mirrors bend, gather and throw on what is near: 0 off, 1 low, 2 medium, 3 high","rtx.gmod.caustics.quality",function(v) return string.format("%d",math.floor(v+.5)) end},
    {"rtx_glass_caustics_strength","100",200,"How bright that light is, percent","rtx.gmod.caustics.strength",percent},
    {"rtx_glass_caustics_colours","150",300,"How far that light fans out into the colours of the rainbow, percent (100: as in nature)","rtx.gmod.caustics.dispersion",percent},
    {"rtx_glass_caustics_lamps","1",1,"Lamps and flashlights do it, too (0: only the sun and the moon)","rtx.gmod.caustics.lamps",function(v) return v>0 and "True" or "False" end},
}
for _,s in ipairs(K.SETTINGS) do
    local name,most,option,said=s[1],s[3],s[5],s[6]
    local cv=CreateClientConVar(name,s[2],true,false,s[4],0,most)
    if R then R.Add(name,{cv},function() return {[option]=said(math.Clamp(cv:GetFloat(),0,most))} end) end
    -- (the page's reset, and the one for everything, go through this list)
    C.Debris[#C.Debris+1]={name,s[2]}
end
K.QUALITY={N("Off"),N("Low"),N("Medium"),N("High")}
-- A row that can do something, or is grey.
local function enable(row,able)
    row:SetEnabled(able)
    for _,part in ipairs(row.GetChildren and row:GetChildren() or {}) do part:SetEnabled(able) end
    if row.SetAlpha then row:SetAlpha(able and 255 or 110) end
end
function K.Rows(panel)
    local form=panel
    if panel.AddItem then -- a group of its own
        form=vgui.Create("DForm",panel) form:SetName(L("Light through glass"))
        if NATIVELOADER_I18N then NATIVELOADER_I18N.PreparePanel(form) end
        panel:AddItem(form)
    end
    form:Help(L("Glass, lenses and mirrors bend light, gather it into bright lines and spots, and fan it out into rainbows: caustics. Make such things with the tool Glass & Optics."))
    form:Help(L("Quality"))
    local cv=GetConVar("rtx_glass_caustics")
    local box=form:ComboBox("")
    local function level() return math.Clamp(math.floor(cv:GetFloat()+.5),0,3) end
    for i,name in ipairs(K.QUALITY) do box:AddChoice(L(name),i-1,level()==i-1) end
    box.OnSelect=function(_,_,_,value) RunConsoleCommand("rtx_glass_caustics",tostring(value)) end
    form:Help(L("Low is for slow graphics cards, High has the finest edges. It costs nothing while no such thing is near."))
    local rows={}
    local function row(control) rows[#rows+1]=control return control end
    row(form:Help(L("How bright this light is (%)"))) row(form:NumSlider("","rtx_glass_caustics_strength",0,200,0))
    row(form:Help(L("Colours of the rainbow in it (%)"))) row(form:NumSlider("","rtx_glass_caustics_colours",0,300,0))
    row(form:Help(L("100: as in nature.")))
    row(form:CheckBox(L("Lamps and flashlights do it, too"),"rtx_glass_caustics_lamps"))
    if GetConVar("rtx_water_caustics") then
        form:Help(L("Net of sunlight under water (%)")) form:NumSlider("","rtx_water_caustics",0,200,0)
        form:Help(L("The same setting as on the page RTX Water."))
    end
    local think,shown,on=box.Think,level(),nil
    box.Think=function(self) -- another page or the console may have changed it
        if think then think(self) end
        local now=level()
        if now~=shown and not (self.IsMenuOpen and self:IsMenuOpen()) then
            shown=now
            local select=self.OnSelect self.OnSelect=function() end self:ChooseOptionID(now+1) self.OnSelect=select
        end
        if on~=(now>0) then on=now>0 for _,r in ipairs(rows) do enable(r,on) end end
    end
end
return K
