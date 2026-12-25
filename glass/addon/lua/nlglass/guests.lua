-- MIT. Whoever joins without this package knows no pane of ours: their game draws nothing where one closes the way. While such a guest is
-- there, each whole pane near them gets plates of the game's own glass, for them alone: nobody who has the package is told of these.
local S=NLGlass.Server
local P={PLATE="models/props_phx/construct/glass/glass_plate1x1.mdl",WAIT=20,NEAR=1600,MOST=96,PLATES=4,held={},count=0}
S.Guests=P
-- Who has the glass asks for all of it as soon as they are in the map; whoever has not asked a while later will not.
function P.List()
    local out,all={},player.GetHumans()
    for _,ply in ipairs(all) do if not ply.NLGlassFullSync and ply:TimeConnected()>P.WAIT then out[#out+1]=ply end end
    return out,all
end
local function drop(id)
    local h=P.held[id] if not h then return end
    for _,e in ipairs(h.plates) do if IsValid(e) then e:Remove() end end
    P.count=P.count-#h.plates P.held[id]=nil
end
function P.Clear() for id in pairs(P.held) do drop(id) end end
-- Square plates side by side along the pane's longer way, as large as fit.
function P.Fit(outline)
    local lx,ly,hx,hy=math.huge,math.huge,-math.huge,-math.huge
    for _,p in ipairs(outline) do lx,ly,hx,hy=math.min(lx,p[1]),math.min(ly,p[2]),math.max(hx,p[1]),math.max(hy,p[2]) end
    local w,h=hx-lx,hy-ly local long,short=math.max(w,h),math.min(w,h)
    if not (short>4) then return {} end
    local n,best=1,0
    for i=1,P.PLATES do local s=math.min(short,long/i) if s*s*i>best+1 then n,best=i,s*s*i end end
    local out,size={},math.min(short,long/n)
    for i=1,n do local along=(i-.5)*long/n out[i]={w>=h and lx+along or lx+w*.5,w>=h and ly+h*.5 or ly+along,size} end
    return out
end
local function show(r,all)
    local h={plates={},revision=r.epoch,at=r.entity:GetPos(),turn=r.entity:GetAngles()}
    for _,p in ipairs(P.Fit(r.state.def.outline)) do
        local e=ents.Create("prop_dynamic")
        if IsValid(e) then
            e:SetModel(P.PLATE) e:SetPos(r.frame.origin) e:SetAngles(r.frame.angles) e:Spawn()
            e:SetSolid(SOLID_NONE) e:SetNotSolid(true) e:DrawShadow(false) e.NLGlassGuests=true e.DoNotDuplicate=true
            local a,b=e:OBBMins(),e:OBBMaxs() local k=p[3]/math.max(1,b.x-a.x,b.y-a.y)
            e:SetModelScale(k,0)
            e:SetPos((LocalToWorld(Vector(p[1]-(a.x+b.x)*.5*k,p[2]-(a.y+b.y)*.5*k,-(a.z+b.z)*.5*k),angle_zero,r.frame.origin,r.frame.angles)))
            h.plates[#h.plates+1]=e
        end
    end
    P.count=P.count+#h.plates P.held[r.id]=h
    for _,ply in ipairs(all) do if ply.NLGlassFullSync then for _,e in ipairs(h.plates) do e:SetPreventTransmit(ply,true) end end end
end
-- Once a second while such a guest is there; with the last of them the plates and the look round are gone.
function P.Look()
    local guests,all=P.List()
    if #guests==0 then P.Clear() timer.Remove("NLGlass.Guests") P.looks=false return end
    if not P.looks then P.looks=true timer.Create("NLGlass.Guests",1,0,P.Look) end
    local near={}
    for id,r in pairs(S.records) do
        if not r.native and IsValid(r.entity) and not r.state.all and not r.state.open and r.state.cells[1] then
            S.Refresh(r) -- (one in a door goes with it)
            local at,best=r.frame.origin,math.huge
            for _,ply in ipairs(guests) do best=math.min(best,ply:EyePos():DistToSqr(at)) end
            if best<(P.NEAR+(r.size or 0))^2 then near[#near+1]={best,id,r} end
        end
    end
    table.sort(near,function(a,b) if a[1]~=b[1] then return a[1]<b[1] end return a[2]<b[2] end)
    local wanted={} for _,n in ipairs(near) do wanted[n[2]]=n[3] end
    for id,h in pairs(P.held) do
        local r=wanted[id]
        if not r or h.revision~=S.epoch or not IsValid(h.plates[1]) or (h.at-r.entity:GetPos()):LengthSqr()>1 or h.turn~=r.entity:GetAngles() then drop(id) end
    end
    for _,n in ipairs(near) do
        if P.count>=P.MOST then break end
        if not P.held[n[2]] then show(n[3],all) end
    end
    -- Somebody who has the glass and came later.
    for _,ply in ipairs(all) do if ply.NLGlassFullSync and ply.NLGlassPlates~=S.epoch then
        ply.NLGlassPlates=S.epoch for _,h in pairs(P.held) do for _,e in ipairs(h.plates) do if IsValid(e) then e:SetPreventTransmit(ply,true) end end end
    end end
end
-- The pane is open, or gone: its plates go in the same moment.
function P.Gone(id) if P.held[id] then drop(id) end end
hook.Add("PlayerInitialSpawn","NLGlass.Guests",function() if not game.SinglePlayer() then timer.Simple(P.WAIT+1,P.Look) end end)
hook.Add("PreCleanupMap","NLGlass.Guests",P.Clear)
return P
