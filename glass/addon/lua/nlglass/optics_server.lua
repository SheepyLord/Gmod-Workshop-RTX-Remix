-- MIT. "Glass & Optics" on the server: which things may be turned into glass or metal, what each of them is now and was before, and telling everybody. A body of ours
-- (entities/nlglass_optic) carries its text itself; a prop's is kept here, sent once when it changes, and all of them to whoever joins.
local X,O=NLGlass.Optics,NLGlass.OpticShapes
local S={props={},count=0,PART=48} -- PART: so many things in one message to somebody who joins
NLGlass.OpticsServer=S
util.AddNetworkString("nlglass_optic") util.AddNetworkString("nlglass_optics")
local function write(index,text) net.WriteUInt(index,13) net.WriteString(text) end
local function tell(index,text) net.Start("nlglass_optic") write(index,text) net.Broadcast() end
-- The material that a prop had, as a save or a duplicate says it. In multiplayer only what the game's own material tool allows, or a duplicate could name anything.
local function allowed(name)
    if type(name)~="string" or name=="" then return "" end
    return (game.SinglePlayer() or list.Contains("OverrideMaterials",name)) and name or ""
end
-- Whoever is gone leaves nothing behind: its number may be somebody else's soon.
local gone=NLGlass.Config.Hook("EntityRemoved","NLGlass.OpticsGone",function(ent)
    if not S.props[ent] then return end
    S.props[ent],S.count=nil,S.count-1
    tell(ent:EntIndex(),"")
end)
-- look: what a prop is from now on, or nothing: what it was before. before: the material it had, for one that comes out of a save. Returns the text it had.
function S.Set(ent,look,before)
    local r=S.props[ent]
    local old=r and r.text
    if not look then
        duplicator.ClearEntityModifier(ent,"nlglass_optic")
        if not r then return old end
        S.props[ent],S.count=nil,S.count-1
        if ent:GetMaterial()==r.stand then ent:SetMaterial(r.before) end -- (another tool's paint stays)
        tell(ent:EntIndex(),"") gone(S.count>0)
        return old
    end
    if not r then
        r={before=before or ent:GetMaterial()} S.props[ent],S.count=r,S.count+1 gone(true)
    elseif ent:GetMaterial()~=r.stand then r.before=ent:GetMaterial() end -- somebody has painted it since
    r.text,r.stand=X.Encode(look),X.StandIn(look)
    ent:SetMaterial(r.stand)
    duplicator.StoreEntityModifier(ent,"nlglass_optic",{look=r.text,before=r.before})
    tell(ent:EntIndex(),r.text)
    return old
end
-- What a thing is now: its text (without a shape), or nothing.
function S.Get(ent)
    if X.IsBody(ent) then local look=X.Decode(ent:GetOptic()) return look and X.Encode(look) end
    return S.props[ent] and S.props[ent].text
end
-- Gives anything that may have one a look, or takes it away: the tool, undo, saves and duplicates all come through here.
function S.Give(ent,text)
    if not X.CanTurn(ent) then return false end
    local look=text and X.Decode(text)
    if X.IsBody(ent) then return ent:SetLook(look or X.Decode(ent.NLGlassMade or "")) end
    S.Set(ent,look)
    return true
end
duplicator.RegisterEntityModifier("nlglass_optic",function(_,ent,data)
    local look=type(data)=="table" and X.Decode(data.look)
    if not look or not X.CanTurn(ent) or X.IsBody(ent) then return end
    -- (a moment later: the paint of the game's material tool, which a duplicate keeps too, may come after this)
    timer.Simple(0,function() if IsValid(ent) then S.Set(ent,look,allowed(data.before)) end end)
end)
-- A body on its own: id its shape. frozen: it stays where it is put until somebody takes it.
function S.Body(ply,look,id,sizes,at,turned,frozen)
    local ent=ents.Create("nlglass_optic_"..id)
    if not IsValid(ent) then return end
    ent:SetOptic(X.Encode(look,id,sizes))
    ent:SetPos(at) ent:SetAngles(turned) ent:SetCreator(ply) ent:Spawn() ent:Activate()
    if not IsValid(ent) then return end
    local phys=ent:GetPhysicsObject()
    if IsValid(phys) then
        if frozen then phys:EnableMotion(false) ply:AddFrozenPhysicsObject(ent,phys) else phys:Wake() end
    end
    return ent
end
-- All of them, for somebody who has just joined (they ask for the panes and for these with one word: server.lua).
function S.Sync(ply)
    local all={} for ent,r in pairs(S.props) do if IsValid(ent) then all[#all+1]={ent:EntIndex(),r.text} end end
    for from=1,#all,S.PART do
        local last=math.min(#all,from+S.PART-1)
        net.Start("nlglass_optics") net.WriteUInt(last-from+1,8)
        for i=from,last do write(all[i][1],all[i][2]) end
        net.Send(ply)
    end
end
-- A saved game of the engine's brings back the entities and what Lua had noted on them, not this list.
hook.Add("PostRestore","NLGlass.Optics",function()
    for _,ent in ipairs(ents.GetAll()) do
        local data=ent.EntityMods and ent.EntityMods.nlglass_optic
        local look=data and not S.props[ent] and X.Decode(data.look)
        if look and X.CanTurn(ent) then S.Set(ent,look,allowed(data.before)) end
    end
end)
return S
