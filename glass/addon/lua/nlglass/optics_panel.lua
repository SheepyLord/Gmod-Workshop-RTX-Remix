-- MIT. The page of the tool "Glass & Optics": what things are made of, as a row of swatches with sliders that begin at nature's numbers, and the shape to put down with its sizes
-- and where its light meets. All that is chosen stands in the tool's one text (nlglass_optics_optic, optics.lua); this page reads and writes that and nothing else.
local X,O=NLGlass.Optics,NLGlass.OpticShapes
local I=NLGlass.I18n
local L=I.L
local function N(text) return text end -- (marks words for the translations)
local OPTIC="nlglass_optics_optic"
-- sizes: those of each shape as they were last set in this game; quiet: a control is being told, it does not tell.
local P={sizes={},quiet=false}
NLGlass.OpticsPanel=P
-- What is chosen now, from the tool's text; what that does not say is as usual.
function P.Read()
    local cv=GetConVar(OPTIC)
    local text=cv and cv:GetString() or ""
    if P.text==text or P.sent and RealTime()<P.sent+.3 then return end -- (what was written a moment ago is not there yet)
    local look,shape,sizes=X.Decode(text)
    P.text,P.look=text,look or P.look or X.Look("crown")
    P.shape,P.at=shape or P.shape or "prism",sizes or P.at or O.Defaults("prism")
    P.sizes[P.shape]=P.at
end
function P.Write()
    local look=X.CleanLook(P.look)
    P.text,P.sent=X.Encode(look,P.shape,O.Clean(P.shape,P.at)),RealTime()
    RunConsoleCommand(OPTIC,P.text)
end
-- Where the light meets, in words.
function P.Focus(look,shape,sizes)
    if X.ById[look.id].metal then return L("A mirror lets no light through: it throws the sun's light back.") end
    if look.wall>0 then return L("Hollow: light goes on almost straight, tinted by the walls.") end
    if shape=="prism" then
        local turned=O.Turned(sizes[3],look.index)
        if not turned then return L("At this angle light does not get out on the other side: it is thrown back inside.") end
        return string.format(L("Sunlight turns by %d degrees in it, violet a little more than red."),math.floor(turned+.5))
    end
    local behind,focal=O.Focus(shape,sizes,look.index)
    if not behind then return L("Every edge and face of it sends light another way.") end
    if math.abs(behind)>20000 then return L("Light goes through it almost straight.") end
    local far=math.floor(math.abs(behind)+.5) local metres=string.format("%.1f",math.abs(behind)*X.METRE)
    if focal<0 then return string.format(L("Light spreads, as if it came from a point %d units (%s m) before it."),far,metres) end
    if behind<=0 then return L("Light meets inside it already.") end
    if shape=="cylinder" then return string.format(L("Sunlight meets in a line %d units (%s m) behind it."),far,metres) end
    return string.format(L("Sunlight meets %d units (%s m) behind it."),far,metres)
end

local function enable(row,able)
    row:SetEnabled(able)
    for _,part in ipairs(row.GetChildren and row:GetChildren() or {}) do part:SetEnabled(able) end
    if row.SetAlpha then row:SetAlpha(able and 255 or 110) end
end
local function group(panel,title)
    local form=vgui.Create("DForm",panel)
    form:SetName(title)
    if NATIVELOADER_I18N then NATIVELOADER_I18N.PreparePanel(form) end
    panel:AddItem(form)
    return form
end
-- A slider with its name above and what one sees below. get and put: the number it stands for. able: whether it can do something now.
local function slider(page,form,name,help,least,most,decimals,get,put,able)
    local words=form:Help(L(name))
    local control=form:NumSlider("","",least,most,decimals)
    control:SetValue(get())
    control.OnValueChanged=function(_,value)
        if P.quiet or value==get() then return end
        put(value) P.Write()
    end
    local below=help and form:ControlHelp(L(help))
    page[#page+1]=function()
        if able then local on=able() enable(control,on) for _,w in ipairs({words,below or nil}) do w:SetAlpha(on and 255 or 110) end end
        if not (control.IsEditing and control:IsEditing()) and math.abs(control:GetValue()-get())>10^-decimals/2 then control:SetValue(get()) end
    end
end
-- A swatch: the look's colour, a light on it, and along its foot how far it fans out the rainbow. A metal shines across.
local RAINBOW={{220,40,40},{235,140,30},{235,220,50},{60,190,80},{50,110,230},{140,60,210}}
local function swatch(self,w,h,p)
    local r,g,b=p.tint[1],p.tint[2],p.tint[3]
    if P.look and P.look.id==p.id then draw.RoundedBox(6,0,0,w,h,self:IsHovered() and Color(90,170,255) or Color(40,130,235))
    elseif self:IsHovered() then draw.RoundedBox(6,0,0,w,h,Color(150,150,150)) end
    local x,y,s,t=3,3,w-6,h-6
    if p.metal then
        for i=0,3 do
            local k=({.45,.95,.7,.35})[i+1] surface.SetDrawColor(r*k,g*k,b*k) surface.DrawRect(x,y+math.floor(t*i/4),s,math.ceil(t/4))
        end
        return
    end
    local depth=(40/p.distance)^.5 -- (a clear one shows a breath of its tint)
    surface.SetDrawColor(255-(255-r)*math.min(1,depth*1.6),255-(255-g)*math.min(1,depth*1.6),255-(255-b)*math.min(1,depth*1.6)) surface.DrawRect(x,y,s,t)
    surface.SetDrawColor(255,255,255,p.rough>=20 and 60 or 170) surface.DrawRect(x+math.floor(s*.12),y+math.floor(t*.12),math.floor(s*(p.rough>=20 and .76 or .3)),math.floor(t*(p.rough>=20 and .5 or .14)))
    local wide=math.min(1,p.dispersion/.0274)*s/#RAINBOW local high=math.max(2,math.floor(t*.14))
    for i,c in ipairs(RAINBOW) do surface.SetDrawColor(c[1],c[2],c[3]) surface.DrawRect(x+math.floor((i-1)*wide),y+t-high,math.ceil(wide),high) end
end
local function swatches(page,form)
    local row=vgui.Create("DPanel",form)
    row.Paint=function() end
    local buttons={}
    for _,p in ipairs(X.Looks) do if not p.quiet then
        local b=vgui.Create("DButton",row)
        b:SetText("") b:SetTooltip(L(p.name))
        b.Paint=function(self,w,h) swatch(self,w,h,p) return true end
        b.DoClick=function() P.look=X.Look(p.id) P.Write() page.Refresh() end
        buttons[#buttons+1]=b
    end end
    row.PerformLayout=function(self,w)
        surface.SetFont("DermaDefault")
        local _,line=surface.GetTextSize("Ag")
        local size=math.floor(line*2.6) local each=math.max(1,math.floor(w/size))
        for i,b in ipairs(buttons) do b:SetSize(size,size) b:SetPos((i-1)%each*size,math.floor((i-1)/each)*size) end
        local tall=math.ceil(#buttons/each)*size
        if self:GetTall()~=tall then self:SetTall(tall) self:InvalidateParent() end
    end
    form:AddItem(row)
end
local function made(page,form)
    swatches(page,form)
    local name,about=form:Help(""),form:ControlHelp("")
    page[#page+1]=function()
        if page.named==P.look.id then return end
        page.named=P.look.id
        local p=X.ById[P.look.id] name:SetText(L(p.name)) about:SetText(L(p.about))
    end
    local function clear() return not X.ById[P.look.id].metal end
    local function of(key) return function() return P.look[key] end,function(value) P.look[key]=value end end
    local get,put=of("index")
    slider(page,form,N("Refraction"),N("How strongly light bends in it. Water 1.33, window glass 1.52, diamond 2.42."),1,3,2,get,put,clear)
    get,put=of("rainbow")
    slider(page,form,N("Colours of the rainbow (%)"),N("How far white light fans out into colours. 100: as in nature. 0: no colours."),0,500,0,get,put,function() return clear() and P.look.wall==0 end)
    form:Help(L("Tint"))
    local mixer=vgui.Create("DColorMixer",form)
    mixer:SetAlphaBar(false) mixer:SetPalette(true) mixer:SetWangs(true) mixer:SetTall(180)
    mixer:SetColor(Color(P.look.r,P.look.g,P.look.b))
    mixer.ValueChanged=function(_,c)
        if P.quiet or P.look.r==c.r and P.look.g==c.g and P.look.b==c.b then return end
        P.look.r,P.look.g,P.look.b=c.r,c.g,c.b P.Write()
    end
    form:AddItem(mixer)
    form:ControlHelp(L("The colour that light takes on in it, or that a metal mirrors."))
    page[#page+1]=function()
        local c=mixer:GetColor()
        if math.abs(c.r-P.look.r)+math.abs(c.g-P.look.g)+math.abs(c.b-P.look.b)>3 then mixer:SetColor(Color(P.look.r,P.look.g,P.look.b)) end
    end
    get,put=of("density")
    slider(page,form,N("Depth of the colour (%)"),N("How soon the tint shows. Thin things need more of it."),10,1000,0,get,put,clear)
    get,put=of("rough")
    slider(page,form,N("Roughness (%)"),N("0: polished. More: frosted, what is behind it blurs, and its light on the wall grows soft."),0,100,0,get,put)
    local hollow=form:CheckBox(L("Hollow, as a bulb or a bottle"))
    hollow.OnChange=function(_,on)
        if P.quiet or on==(P.look.wall>0) then return end
        P.look.wall=on and 1 or 0 P.Write()
    end
    page[#page+1]=function() enable(hollow,clear()) if hollow:GetChecked()~=(P.look.wall>0) then hollow:SetValue(P.look.wall>0) end end
    form:ControlHelp(L("Light goes on almost straight through thin walls. Off: glass all the way through, and light bends."))
    slider(page,form,N("Thickness of the walls"),nil,.25,16,2,function() return P.look.wall>0 and P.look.wall or 1 end,function(value) P.look.wall=value end,function() return clear() and P.look.wall>0 end)
    form:Button(L("As in nature")).DoClick=function() P.look=X.Look(P.look.id) P.Write() page.Refresh() end
end
local function shaped(page,form)
    local shape=O.ById[P.shape]
    local box=form:ComboBox("")
    for _,s in ipairs(O.Shapes) do box:AddChoice(L(s.name),s.id,s.id==P.shape) end
    box.OnSelect=function(_,_,_,id)
        if id==P.shape then return end
        P.shape,P.at=id,P.sizes[id] or O.Defaults(id) P.sizes[id]=P.at
        P.Write() P.stands=1 RunConsoleCommand("nlglass_optics_stands","1")
        page.Shape()
    end
    for i,d in ipairs(shape.sizes) do
        slider(page,form,d[6],d[7],d[3],d[4],d[5] and 0 or 2,function() return P.at[i] or d[2] end,function(value) P.at[i]=value end)
    end
    local meets=form:Help("")
    page[#page+1]=function()
        local text=P.Focus(P.look,P.shape,P.at)
        if meets:GetText()~=text then meets:SetText(text) end
    end
    local poses=O.Poses(P.shape)
    if poses[2] then
        form:Help(L("How it stands"))
        local stands=form:ComboBox("")
        local cv=GetConVar("nlglass_optics_stands")
        local now=P.stands or cv and cv:GetInt() or 1
        for i,p in ipairs(poses) do stands:AddChoice(L(p[3]),i,i==now) end
        stands.OnSelect=function(_,_,_,i) P.stands=i RunConsoleCommand("nlglass_optics_stands",tostring(i)) end
    end
    form:CheckBox(L("It stays where it is put"),"nlglass_optics_frozen")
    form:ControlHelp(L("Take it with the physics gun to move it. Off: it falls and rolls as a thing of its weight does."))
    form:Button(L("Usual size")).DoClick=function() P.at=O.Defaults(P.shape) P.sizes[P.shape]=P.at P.Write() page.Refresh() end
end
function P.Build(panel)
    P.Read()
    if NATIVELOADER_I18N then NATIVELOADER_I18N.PreparePanel(panel) end
    panel:Help(L("Left: turn a thing into the chosen material. Right: put the chosen shape there. Reload: make it what it was before."))
    panel:Help(L("Stand a prism or a lens in the sun and look at the wall or the floor behind it."))
    local look,body={},{} -- what each half of the page looks at
    local function refresh() P.quiet=true for _,part in ipairs({look,body}) do for _,f in ipairs(part) do f() end end P.quiet=false end
    look.Refresh,body.Refresh=refresh,refresh
    made(look,group(panel,L("What it is made of")))
    local form=group(panel,L("What shape")) -- (its sliders are those of the shape: this half is made anew with each other one, and never out of its own list)
    body.Shape=function() timer.Simple(0,function()
        if not IsValid(form) then return end
        for i=#body,1,-1 do body[i]=nil end
        form:Clear() shaped(body,form) refresh()
    end) end
    shaped(body,form) refresh()
    panel:Help(L("How such light is drawn, and how strongly: Glass settings, Light through glass."))
    -- Another page, a preset or the console may change the text.
    local think,at=panel.Think,0
    panel.Think=function(self,...)
        if think then think(self,...) end
        if RealTime()<at then return end
        at=RealTime()+.1
        local shape=P.shape
        P.Read()
        if P.shape~=shape then body.Shape() else refresh() end
    end
end
I.Phrase("nlglass_optic",L("Glass & Optics")) I.Phrase("nlglass_optic_undo",L("Glass & Optics"))
for _,s in ipairs(O.Shapes) do I.Phrase("nlglass_optic_"..s.id,s.name) end
return P
