-- Native loader (ADR 0395): in a start without RTX this tool is left out (the companion drops what is marked) and nothing here runs.
if NativeLoaderRTXStart and not NativeLoaderRTXStart() then TOOL.NativeLoaderStandDown = true return end
-- MIT. "Glass & Optics": things become glass, crystal, ice, water or metal; prisms, lenses and other bodies are put down. What is chosen stands in one text (nlglass/optics.lua),
-- so the server gets it whole and checks it once.
local X,O=NLGlass.Optics,NLGlass.OpticShapes
TOOL.Category="Glass Rewrite"
TOOL.Name="#Tool.nlglass_optics.name"
-- optic: look, shape and sizes; stands: which of its ways to stand; frozen: whether it stays where it was put.
TOOL.ClientConVar={optic=X.Encode(X.Look("crown"),"prism",O.Defaults("prism")),stands="1",frozen="1"}
if CLIENT then
    local I=NLGlass.I18n
    local L=I.L
    I.Phrase("Tool.nlglass_optics.name",L("Glass & Optics"))
    I.Phrase("Tool.nlglass_optics.desc",L("Turn things into glass, crystal, ice or metal, and put down prisms and lenses."))
    I.Phrase("Tool.nlglass_optics.left",L("Turn what you aim at into the chosen material"))
    I.Phrase("Tool.nlglass_optics.right",L("Put the chosen shape there"))
    I.Phrase("Tool.nlglass_optics.reload",L("Make it what it was before"))
    TOOL.Information={{name="left"},{name="right"},{name="reload"}}
end
local function chosen(tool)
    local text=tool:GetClientInfo("optic")
    if tool.NLGlassText~=text then tool.NLGlassText,tool.NLGlassChosen=text,{X.Decode(text)} end
    return unpack(tool.NLGlassChosen,1,3)
end
-- (what the game shows as an effect is a thing that holds another)
local function aimed(trace)
    local ent=trace.Entity
    if IsValid(ent) and IsValid(ent.AttachedEntity) then ent=ent.AttachedEntity end
    return ent
end
local function permitted(ent,owner)
    return not ent.CPPICanTool or ent:CPPICanTool(owner,"nlglass_optics")
end
-- text: a look; nothing: what it was before. Undo gives back the look that it had.
local function give(owner,ent,text)
    local S=NLGlass.OpticsServer
    local old=S.Get(ent)
    if not S.Give(ent,text) then return false end
    if S.Get(ent)==old then return true end
    undo.Create("nlglass_optic_undo")
    undo.AddFunction(function(_,thing,before) if IsValid(thing) then S.Give(thing,before) end end,ent,old)
    undo.SetPlayer(owner) undo.Finish()
    return true
end
function TOOL:LeftClick(trace)
    local ent,owner=aimed(trace),self:GetOwner()
    if not X.CanTurn(ent) or not permitted(ent,owner) then return false end
    if CLIENT then return true end
    local look=chosen(self)
    return look~=nil and give(owner,ent,X.Encode(look))
end
function TOOL:RightClick(trace)
    if not trace.Hit or trace.HitSky then return false end
    if CLIENT then return true end
    local owner=self:GetOwner()
    -- (every computer builds the mesh of a new shape and size, and the server its collision: not many times a second, whatever a client sends)
    if (owner.NLGlassOpticsNext or 0)>CurTime() then return false end
    owner.NLGlassOpticsNext=CurTime()+.2
    local look,shape,sizes=chosen(self)
    if not shape or not owner:CheckLimit("props") then return false end
    local at,turned=X.Put(shape,sizes,self:GetClientNumber("stands",1),trace,owner)
    local ent=NLGlass.OpticsServer.Body(owner,look,shape,sizes,at,turned,self:GetClientNumber("frozen",1)~=0)
    if not IsValid(ent) then return false end
    if ent.CPPISetOwner then ent:CPPISetOwner(owner) end
    undo.Create("nlglass_optic_undo") undo.AddEntity(ent) undo.SetPlayer(owner) undo.Finish()
    cleanup.Add(owner,"props",ent) owner:AddCount("props",ent)
    return true
end
function TOOL:Reload(trace)
    local ent,owner=aimed(trace),self:GetOwner()
    if not X.CanTurn(ent) or not permitted(ent,owner) then return false end
    if CLIENT then return true end
    return NLGlass.OpticsServer.Get(ent)~=nil and give(owner,ent,nil)
end
-- The shape stands where a right click would put it, made of what is chosen: its light can be seen before it is there. (Called in every picture while the tool is in the
-- hand, in single-player too, where the game asks no tool on this side to think.)
function TOOL:DrawHUD()
    local weapon,ply=self:GetWeapon(),LocalPlayer()
    local trace=weapon.DoToolTrace and weapon:DoToolTrace() or ply:GetEyeTrace()
    if not trace or not trace.Hit or trace.HitSky then return end
    local ent=trace.Entity
    if IsValid(ent) and (ent:IsPlayer() or X.IsBody(ent)) then return end
    local look,shape,sizes=chosen(self)
    if shape then NLGlass.OpticsClient.Ghost(look,shape,sizes,X.Put(shape,sizes,self:GetClientNumber("stands",1),trace,ply)) end
end
function TOOL.BuildCPanel(panel) NLGlass.OpticsPanel.Build(panel) end
