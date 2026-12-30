-- MIT. Spawn-menu settings; gameplay changes travel through a validated, admin-only server route.
local L=NLGlass.I18n.L
local function N(text) return text end
local C=NLGlass.Config
local function default(name)
    for _,s in ipairs(C.Settings) do if s[1]==name then return s[2] end end
end
local function setting(name,value)
    for index,s in ipairs(C.Settings) do
        if s[1]==name then
            timer.Create("NLGlass.Setting."..name,0.15,1,function()
                net.Start("nlglass_setting") net.WriteUInt(index,4) net.WriteString(tostring(value)) net.SendToServer()
            end)
            return
        end
    end
end
local function admin() local p=LocalPlayer() return IsValid(p) and p:IsAdmin() end
-- The game's check box with a label hands SetEnabled on to nothing that is drawn or clicked: its parts are told one by one.
local function enable(row,able)
    row:SetEnabled(able)
    for _,part in ipairs(row.GetChildren and row:GetChildren() or {}) do part:SetEnabled(able) end
    if row.SetAlpha then row:SetAlpha(able and 255 or 110) end
end
-- Another page, the console or another admin may change a setting: the row shows it a quarter of a second later, and sends nothing.
local function follow(panel,name,control,show)
    local last=GetConVar(name):GetString()
    panel.NLGlassFollow[#panel.NLGlassFollow+1]=function()
        local now=GetConVar(name):GetString()
        if now==last or timer.Exists("NLGlass.Setting."..name) or control.IsEditing and control:IsEditing() then return end
        last=now show(now)
    end
end
local function gameplaySlider(panel,text,name,lo,hi,decimals)
    panel:Help(L(text))
    local control=panel:NumSlider("","",lo,hi,decimals)
    control:SetValue(C.Number(name,lo)) enable(control,admin())
    control.OnValueChanged=function(_,value) setting(name,value) end
    panel.NLGlassResetters[#panel.NLGlassResetters+1]=function()
        local callback=control.OnValueChanged control.OnValueChanged=function() end
        control:SetValue(tonumber(default(name))) control.OnValueChanged=callback
    end
    follow(panel,name,control,function(now) local callback=control.OnValueChanged control.OnValueChanged=function() end control:SetValue(tonumber(now)) control.OnValueChanged=callback end)
end
local kinds={{"auto",N("Automatic")},{"game",N("The game's own windows")},{"annealed",N("Annealed glass")},{"tempered",N("Tempered glass")},{"wired",N("Wired glass")}}
local function kind(panel,text,name)
    panel:Help(L(text))
    local box=panel:ComboBox("")
    local first,count,place=1,0,{}
    for _,k in ipairs(kinds) do if C.Choices[name][k[1]] then
        count=count+1 place[k[1]]=count if k[1]==default(name) then first=count end
        box:AddChoice(L(k[2]),k[1],C.Kind(name)==k[1])
    end end
    enable(box,admin())
    box.OnSelect=function(_,_,_,value) setting(name,value) end
    panel.NLGlassResetters[#panel.NLGlassResetters+1]=function()
        local callback=box.OnSelect box.OnSelect=function() end
        box:ChooseOptionID(first) box.OnSelect=callback
    end
    follow(panel,name,box,function() local callback=box.OnSelect box.OnSelect=function() end box:ChooseOptionID(place[C.Kind(name)] or first) box.OnSelect=callback end)
end
local function switch(panel,text,name)
    local box=panel:CheckBox(L(text)) box:SetValue(C.Number(name,1)) enable(box,admin())
    box.OnChange=function(_,checked) setting(name,checked and "1" or "0") end
    panel.NLGlassResetters[#panel.NLGlassResetters+1]=function()
        local callback=box.OnChange box.OnChange=function() end box:SetValue(tonumber(default(name))) box.OnChange=callback
    end
    follow(panel,name,box,function(now) local callback=box.OnChange box.OnChange=function() end box:SetValue(tonumber(now)) box.OnChange=callback end)
end
local function collision(panel, text, flag)
    local box = panel:CheckBox(L(text))
    local cv = GetConVar("rtx_glass_debris_collide_with")
    local function checked() return math.floor(cv:GetInt() / flag) % 2 == 1 end
    box:SetValue(checked() and 1 or 0)
    box.OnChange = function(_, on)
        local was = checked()
        if on ~= was then RunConsoleCommand("rtx_glass_debris_collide_with", tostring(cv:GetInt() + (on and flag or -flag))) end
    end
    local think = box.Think
    box.Think = function(self)
        if think then think(self) end
        if self:GetChecked() ~= checked() then self:SetValue(checked() and 1 or 0) end
    end
end
function NLGlass.BuildSettings(panel)
    panel.NLGlassResetters,panel.NLGlassFollow={},{}
    local think,at=panel.Think,0
    panel.Think=function(self,...)
        if think then think(self,...) end
        if RealTime()<at then return end
        at=RealTime()+0.25
        for _,look in ipairs(self.NLGlassFollow) do look() end
    end
    panel:Help(L("Server settings require an administrator."))
    kind(panel,N("Map windows"),"rtx_glass_windows")
    panel:Help(L("Automatic: shop fronts and doors are tempered glass, roof lights are wired, other windows are window glass."))
    panel:Help(L("A change takes every window that nothing has hit yet at once. Broken windows stay as they are until the map is cleaned up."))
    kind(panel,N("Spawned glass"),"rtx_glass_spawn_kind")
    gameplaySlider(panel,N("Glass strength"),"rtx_glass_strength",0.1,10,2)
    switch(panel,N("Show cracks"),"rtx_glass_show_cracks")
    switch(panel,N("Blasts break windows farther away"),"rtx_glass_blast_windows")
    gameplaySlider(panel,N("Glass left in the frame (%)"),"rtx_glass_leftovers",0,200,0)
    panel:Help(L("Shards that stay when a window breaks whole, and come out by a blow, a shot or a touch. 0: nothing stays, nothing comes down later."))
    switch(panel,N("A touch knocks loose glass out"),"rtx_glass_touch")
    gameplaySlider(panel,N("Shard size"),"rtx_glass_shard_size",4,32,0)
    gameplaySlider(panel,N("Velocity transfer"),"rtx_glass_velocity_transfer",0,3,2)
    gameplaySlider(panel,N("Player break speed"),"rtx_glass_player_break_speed",0,1000,0)
    panel:Help(L("Default: 250 units/s; walking stays below this threshold."))
    gameplaySlider(panel,N("Player / NPC mass (kg)"),"rtx_glass_player_mass",1,500,0)
    panel:Help(L("Broken pieces are local to you and collide with the map and other pieces."))
    panel:Help(L("Debris lifetime (s; 0 = until cleanup)")) panel:NumSlider("","rtx_glass_debris_lifetime",0,600,0)
    panel:Help(L("Debris budget")) panel:NumSlider("","rtx_glass_debris_budget",100,8192,0)
    panel:Help(L("Glass crumbs and glitter")) panel:NumSlider("","rtx_glass_crumbs",0,2,1)
    panel:CheckBox(L("Bodies and damage affect broken pieces"),"rtx_glass_debris_interact")
    panel:Help(L("Bullets, melee, blasts and falls move or break your pieces. Glass never pushes back."))
    panel:Help(L("Collide with (map and other pieces always enabled)"))
    collision(panel,N("Objects (props and physics objects)"),1)
    collision(panel,N("Ragdolls"),2)
    collision(panel,N("Living players"),4)
    collision(panel,N("Living NPCs and NextBots"),8)
    panel:Help(L("Default: objects and ragdolls; living entities pass through your pieces."))
    panel:Help(L("Sounds of glass (%)")) panel:NumSlider("","rtx_glass_sounds",0,100,0)
    panel:Help(L("How readily broken glass on the floor gives way (%)")) panel:NumSlider("","rtx_glass_give",0,200,0)
    panel:Help(L("Feet, crates, bodies, doors, bullets and blasts push dice and splinters aside. 0: they lie still."))
    panel:CheckBox(L("Rain runs down windows"),"rtx_glass_rain")
    if NLGlass.Shine then NLGlass.Shine.Rows(panel) end
    if NLGlass.Caustics then NLGlass.Caustics.Rows(panel) end
    local clear=panel:Button(L("Clear broken glass"))
    clear.DoClick=function() if NLGlassDebris then NLGlassDebris.Clear() end end
    if admin() and (game.SinglePlayer() or (GetGlobalBool and GetGlobalBool("NLGlass.ListenServer",false))) then
        local all=panel:Button(L("Clear broken glass for everyone"))
        all.DoClick=function() net.Start("nlglass_clear_debris") net.SendToServer() end
    end
    local reset=panel:Button(L("Reset to Defaults"))
    reset.DoClick=function()
        for _,s in ipairs(C.Debris) do RunConsoleCommand(s[1],s[2]) end
        if admin() then
            for _,s in ipairs(C.Settings) do timer.Remove("NLGlass.Setting."..s[1]) end
            net.Start("nlglass_setting") net.WriteUInt(0,4) net.WriteString("") net.SendToServer()
            for _,resetControl in ipairs(panel.NLGlassResetters) do resetControl() end
        end
    end
end
hook.Add("PopulateToolMenu","NLGlass.Settings",function()
    spawnmenu.AddToolMenuOption("Utilities","Glass Rewrite Remixed","GlassSettings",L("Glass settings"),"","",NLGlass.BuildSettings)
end)
concommand.Add("glass_open_panel",function()
    local frame=vgui.Create("DFrame") frame:SetTitle(L("Glass settings")) frame:SetSize(460,760) frame:Center() frame:MakePopup()
    local scroll=vgui.Create("DScrollPanel",frame) scroll:Dock(FILL)
    local panel=vgui.Create("DForm",scroll) panel:Dock(TOP) panel:SetName(L("Glass settings"))
    if NATIVELOADER_I18N then NATIVELOADER_I18N.PreparePanel(panel) end
    NLGlass.BuildSettings(panel)
end)
NLGlass.I18n.Phrase("nlglass_pane",L("Glass pane"))
for _,k in ipairs({{"annealed",L("Annealed glass")},{"tempered",L("Tempered glass")},{"wired",L("Wired glass")}}) do
    for _,s in ipairs({"48x48","96x64","128x128"}) do
        language.Add("nlglass_"..k[1].."_"..s,k[2].." "..s)
    end
end
