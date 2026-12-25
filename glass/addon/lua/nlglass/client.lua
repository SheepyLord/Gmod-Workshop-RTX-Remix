-- MIT. Panes on the client: deterministic replay of hits, cached meshes, the draw loop; debris uses only its public API.
local previous=NLGlass.Client
if previous and previous.Clear then previous.Clear() end
local V={records={},byIndex={},syncTimes={},DRAW_DISTANCE=8192,
    pending={},pendingFirst=1,pendingLast=0,BUILDS_PER_FRAME=2,BUILD_SECONDS=0.001,
    list={},count=0} -- the records again, as a dense array for the draw loop (r.slot is a record's place in it)
NLGlass.Client=V
local F,G,P,S,Look=NLGlass.Fracture,NLGlass.Geometry,NLGlass.Protocol,NLGlass.Shape,NLGlass.Look
local showCracks=GetConVar("rtx_glass_show_cracks")
-- Panes that are gone and still to be seen for a moment: tempered glass, until the web of its cracks has run over it (V.Linger).
local last={}
local function destroy(r)
    r.buildQueued=nil r.collisionPending=nil r.glassKey=nil
    if r.lingers and r.mesh and r.lingers>CurTime() then
        last[#last+1]={mesh=r.mesh,matrix=r.matrix,material=r.material,red=r.red,green=r.green,blue=r.blue,alpha=r.alpha,till=r.lingers}
        r.mesh=nil V.Stir()
    end
    r.lingers=nil
    Look.Release(r)
end
function V.Entity(r,candidate)
    local ent=candidate or r.entity
    if not IsValid(ent) then ent=Entity(r.entityIndex) end
    if not IsValid(ent) then return end
    local class=ent:GetClass()
    if r.native then return class=="func_breakable" and ent or nil end
    if class=="nlglass_pane" or scripted_ents.IsBasedOn(class,"nlglass_pane") then return ent end
end
-- Where a pane is and which way its front looks, as plain numbers for the draw loop.
function V.Face(r)
    local origin,normal=r.frame.origin,r.frame.angles:Up()
    r.ox,r.oy,r.oz,r.nx,r.ny,r.nz=origin.x,origin.y,origin.z,normal.x,normal.y,normal.z
end
function V.Pose(r)
    local ent=r.entity
    if r.localOrigin and IsValid(ent) then
        local position,angles=ent:GetPos(),ent:GetAngles()
        if position==r.posePosition and angles==r.poseAngles then return end
        r.posePosition,r.poseAngles=position,angles
        local origin
        origin,r.frame.angles=LocalToWorld(r.localOrigin,r.localAngles,position,angles)
        r.frame.origin=origin V.Face(r)
        r.matrix:SetTranslation(origin) r.matrix:SetAngles(r.frame.angles)
    end
end
-- What is left of a pane as a frozen copy of the server's, for prediction and traces. The engine takes a tenth of a
-- millisecond for each polygon: more than two are made in a frame of their own, neither the one that shows a break nor one
-- that builds what is drawn. Until then nothing is in the way, as nothing is where something went through. Where nobody else
-- plays no movement is predicted; the copy serves traces alone (tools, other add-ons) and waits for half a second of peace.
local solid={}
local function collide(r)
    solid[r]=nil
    local ent,polys=r.entity,F.Solids(r.state)
    if #polys==0 then ent:PhysicsDestroy() ent:SetNotSolid(true) return end
    if r.convexPolys~=polys then
        r.convexes=G.Convexes(polys,r.state.def.thickness) r.convexPolys=polys
    end
    ent:PhysicsInitMultiConvex(r.convexes)
    ent:EnableCustomCollisions(true) ent:SetSolid(SOLID_VPHYSICS)
    local phys=ent:GetPhysicsObject()
    if IsValid(phys) then phys:EnableMotion(false) phys:SetMaterial("glass") ent:SetNotSolid(false) else ent:SetNotSolid(true) end
end
function V.Attach(r,rebuild,candidate,deferCollision)
    local ent=candidate and V.Entity(r,candidate) or r.entity
    if not IsValid(ent) then ent=V.Entity(r) end
    local changed=ent~=r.entity
    r.entity=ent
    if not IsValid(ent) then return end
    if changed then r.posePosition=nil end
    if r.native then return end
    if deferCollision then r.collisionPending=r.collisionPending or changed return end
    if not changed and not rebuild then return end
    if #F.Solids(r.state)<=2 then collide(r) return end
    ent:SetNotSolid(true) solid[r]=CurTime()+(game.SinglePlayer() and .5 or 0)
end
-- Where others play too, one's own movement is worked out here before the server's word is back. What the server takes out of a
-- frame on the way through must not stand in it for that long.
if not game.SinglePlayer() then hook.Add("SetupMove","NLGlass.Touch",function(ply,mv)
    if V.count==0 then return end
    local velocity=mv:GetVelocity()+ply:GetBaseVelocity()
    local move=ply:GetMoveType()
    if velocity:LengthSqr()<NLGlass.Config.Pace() or move==MOVETYPE_NOCLIP or move==MOVETYPE_OBSERVER then return end
    local at=mv:GetOrigin()
    for i=1,V.count do
        local r=V.list[i]
        if r.state.open and not r.state.all and IsValid(r.entity) and not solid[r] then
            local dx,dy,dz,reach=r.ox-at.x,r.oy-at.y,r.oz-at.z,r.radius+96
            if dx*dx+dy*dy+dz*dz<reach*reach and select(3,NLGlass.Damage.Touching(r,ply,at,velocity)) then
                r.entity:SetNotSolid(true) solid[r]=CurTime()+0.5
            end
        end
    end
end) end
-- The glass itself changes when a piece is gone or a bullet has made its hole; cracks alone leave it as it is.
local function glassKey(r)
    local sharp=0
    for _,h in ipairs(r.state.impacts) do if h.kind=="sharp" then sharp=sharp+1 end end
    local area=0
    for _,c in ipairs(r.state.cells) do area=area+F.Area(c.poly) end
    return math.floor(area*4+0.5)*16+sharp
end
-- glassOnly: the frame that shows a break needs the hole; what is drawn on the rest of the pane may come a frame later.
-- Answers true when it has only prepared a pane full of cracks: the drawing comes a frame later.
function V.Build(r,collisionChanged,glassOnly)
    local revision=r.state.visualRevision
    if r.builtRevision==revision then V.Attach(r,collisionChanged) return end
    if r.glassRevision~=revision then
        local key=glassKey(r)
        if key~=r.glassKey then Look.BuildGlass(r) r.glassKey=key end
        r.glassRevision=revision
    end
    if not glassOnly then
        if #r.state.impacts>0 and not Look.Ready(r) then Look.Prepare(r) V.Attach(r,collisionChanged) return true end
        Look.BuildCracks(r)
        r.builtRevision=revision
    end
    V.Attach(r,collisionChanged)
    V.Pose(r)
end
function V.QueueBuild(r,collisionChanged)
    if r.state.all then
        -- A whole break has nothing left to build. Drop stale drawing/collision immediately.
        destroy(r) r.builtRevision=r.state.visualRevision r.glassRevision=r.builtRevision
        V.Attach(r,true) return
    end
    if r.builtRevision==r.state.visualRevision and not collisionChanged then return end
    r.collisionPending=r.collisionPending or collisionChanged
    if r.buildQueued then return end
    r.buildQueued=true r.buildFrame=FrameNumber()
    V.pendingLast=V.pendingLast+1 V.pending[V.pendingLast]=r
end
local builds=NLGlass.Config.Hook("Think","NLGlass.Build",function()
    local frame=FrameNumber()
    if V.lastBuildFrame==frame then return end
    if V.pendingFirst>V.pendingLast then
        if next(solid)==nil then if V.count==0 then V.Settle() end return end
        local now=CurTime()
        for r,at in pairs(solid) do
            if V.records[r.id]~=r or not IsValid(r.entity) then solid[r]=nil
            elseif at<=now then V.lastBuildFrame=frame collide(r) return end
        end
        return
    end
    V.lastBuildFrame=frame
    local start,built=SysTime(),0
    while V.pendingFirst<=V.pendingLast do
        local r=V.pending[V.pendingFirst]
        if r.buildQueued and V.records[r.id]==r then
            if r.buildFrame>=frame then break end -- never build in the receiving frame
            r.buildQueued=nil
            local collision=r.collisionPending r.collisionPending=nil
            if V.Build(r,collision) then V.QueueBuild(r,false) end
            built=built+1
        end
        V.pending[V.pendingFirst]=nil V.pendingFirst=V.pendingFirst+1
        if built>=V.BUILDS_PER_FRAME or SysTime()-start>=V.BUILD_SECONDS then break end
    end
    if V.pendingFirst>V.pendingLast then V.pending={} V.pendingFirst=1 V.pendingLast=0 end
end)
function V.Store(r,deferBuild)
    local old=V.records[r.id]
    if old then destroy(old) V.byIndex[old.entityIndex]=nil r.slot=old.slot
    else V.count=V.count+1 r.slot=V.count end
    V.list[r.slot]=r
    V.records[r.id]=r V.byIndex[r.entityIndex]=r
    r.material=Look.Material(r.frame.material)
    V.Face(r)
    local eye=EyePos()
    r.sides=(eye.x-r.ox)*r.nx+(eye.y-r.oy)*r.ny+(eye.z-r.oz)*r.nz>=0 and 1 or 2
    r.matrix=Matrix() r.matrix:SetTranslation(r.frame.origin) r.matrix:SetAngles(r.frame.angles)
    local radius=0
    for _,p in ipairs(r.state.def.outline) do radius=math.max(radius,p[1]^2+p[2]^2) end
    r.radius=math.sqrt(radius+(r.state.def.thickness/2)^2)
    local color=r.frame.color or color_white
    r.red,r.green,r.blue,r.alpha=color.r/255,color.g/255,color.b/255,color.a/255
    if not deferBuild then V.Build(r,true) else V.Attach(r,false,nil,true) V.Pose(r) end
    V.Stir()
    -- A map or session with glass: have the broken-glass world ready before the first break.
    if NLGlassDebris and NLGlassDebris.Prepare then NLGlassDebris.Prepare() end
    return r
end
local function sync(id)
    if (V.syncTimes[id] or -10)>CurTime()-2 then return end
    V.syncTimes[id]=CurTime() net.Start("nlglass_sync") net.WriteUInt(id,32) net.SendToServer()
end
local function initialSync()
    if V.initialRequested then return end
    V.initialRequested=true sync(0)
end
net.Receive("nlglass_state",function()
    local r=P.ReadRecord() if not r then return end
    local old=V.records[r.id]
    if not old or r.state.revision>=old.state.revision then V.Store(r) end
end)
-- Glass goes on cracking: a pane that took more than half of what it holds creaks once more, a little later, and its
-- cracks run on by a fifth.
function V.Creep(r)
    local revision=r.state.revision
    if r.state.all or r.creeping or r.state.damage*2<F.Threshold(r.state.def) then return end
    r.creeping=true
    timer.Simple(0.4+r.state.revision*0.7%1*2.4,function()
        r.creeping=nil
        if V.records[r.id]~=r or r.state.all or r.state.revision~=revision then return end
        r.growth=(r.growth or 1)*1.2 r.builtRevision=nil
        V.QueueBuild(r,false)
        NLGlass.Sounds.Strain(G.WorldPoint(r.frame,Vector(0,0,0)),r.state.def)
    end)
end
-- Pieces of a pane begin to fall.
local function release(r,pieces,point,id)
    local field=S.Field(r.id,r.state.def.outline,r.state.impacts)
    for _,piece in ipairs(pieces) do
        piece.velocity=G.WorldVector(r.frame,piece.velocity) piece.spin=G.WorldVector(r.frame,piece.spin)
        piece.minimum_size=r.state.def.piece_size piece.field=field piece.drawn=Look.Half(piece.thickness)*2
    end
    if NLGlassDebris then NLGlassDebris.Spawn(r.frame,pieces,point,id) end
end
-- The frame that shows a hole has it; the cracks round it come with the next one. A place the pane already has in the
-- queue is kept.
local function open(r)
    V.Build(r,true,true) r.collisionPending=nil r.buildFrame=FrameNumber()
    V.QueueBuild(r,false)
end
net.Receive("nlglass_fall",function() -- a shard that hung by a thread
    local id,revision,cell,seed=net.ReadUInt(32),net.ReadUInt(32),net.ReadUInt(32),net.ReadUInt(31)
    local r=V.records[id]
    if r and r.state.revision>revision then return end
    if not r or r.state.revision~=revision then sync(id) return end
    local pieces=F.Release(r.state,cell,seed)
    if #pieces==0 then return end
    if r.state.all then V.QueueBuild(r,true) else open(r) end
    V.Pose(r)
    local center=F.Center(pieces[1].poly)
    local point=G.WorldPoint(r.frame,Vector(center[1],center[2],0))
    release(r,pieces,point,id)
    NLGlass.Sounds.Fall(point,seed,pieces[1].area)
end)
net.Receive("nlglass_take",function() -- what a window of the engine's left in its frame has an entity of its own now
    local id,index=net.ReadUInt(32),net.ReadUInt(16)
    local r=V.records[id]
    if not r or r.native then sync(id) return end
    if V.byIndex[r.entityIndex]==r then V.byIndex[r.entityIndex]=nil end
    r.entityIndex,r.localOrigin,r.localAngles=index,Vector(),Angle()
    V.byIndex[index]=r
    V.Attach(r,true)
end)
net.Receive("nlglass_hit",function()
    local id,revision=net.ReadUInt(32),net.ReadUInt(32)
    if V.Observe then V.Observe("receipt",id,FrameNumber(),CurTime(),SysTime()) end
    local breaking=net.ReadBool()
    local before=breaking and P.ReadRecord() or nil
    local impact,forceAll,native=P.ReadImpact(),net.ReadBool(),net.ReadBool()
    local r=V.records[id]
    if r and r.state.revision>revision then return end -- stale/repeated event
    if before and (not r or r.state.revision~=revision) then r=V.Store(before,true) end
    if not r or r.state.revision~=revision then sync(id) return end
    local shown=r.state.visualRevision
    local web -- seconds until it has run over a sheet of tempered glass, which the native world lets come down
    local pieces,_,broke=F.Apply(r.state,impact,forceAll,native,function()
        web=NLGlassDebris and NLGlassDebris.Sheet and NLGlassDebris.Sheet(r,impact) return web
    end)
    if web then r.lingers=CurTime()+web end
    if native and forceAll then -- the window went with its entity; what stays in the frame is drawn here, and gets one soon
        if V.byIndex[r.entityIndex]==r then V.byIndex[r.entityIndex]=nil end
        r.native,r.entity,r.entityIndex,r.localOrigin,r.builtRevision,r.glassRevision,r.glassKey=false,nil,0,nil,nil,nil,nil
    end
    -- A visible hole belongs to the receiving frame, the cracks round it to the next one. Nonbreaking crack/collision
    -- refreshes retain ADR 0077's coalescing queue; never show the old intact surface over debris.
    if broke and not r.state.all then open(r) else V.QueueBuild(r,broke) end
    if broke and V.Observe then V.Observe("hole_built",id,FrameNumber(),CurTime(),SysTime()) end
    V.Pose(r)
    local point=G.WorldPoint(r.frame,Vector(impact.x,impact.y,0))
    if #pieces>0 then
        if not web then release(r,pieces,point,id) end
        NLGlass.Sounds.Break(pieces,point,impact,r.state.def,r.state.all)
    elseif r.state.visualRevision~=shown then
        NLGlass.Sounds.Crack(point,impact,r.state.def) V.Creep(r)
    end
end)
net.Receive("nlglass_remove",function()
    local id=net.ReadUInt(32) local r=V.records[id]
    if r then
        destroy(r) V.records[id]=nil V.byIndex[r.entityIndex]=nil
        local last=V.list[V.count] -- the last record takes the freed place; the order of panes carries no meaning
        V.list[r.slot]=last last.slot=r.slot V.list[V.count]=nil V.count=V.count-1
        if V.count==0 then V.Settle() end
    end
end)
net.Receive("nlglass_blast",function()
    local origin,radius,speed=net.ReadVector(),net.ReadFloat(),net.ReadFloat()
    if NLGlassDebris then NLGlassDebris.Impulse(origin,radius,speed) end
end)
net.Receive("nlglass_shed",function()
    local at,velocity,radius=net.ReadVector(),net.ReadVector(),net.ReadUInt(8)
    if NLGlassDebris and NLGlassDebris.Shed then NLGlassDebris.Shed(at,velocity,radius) end
end)
function V.Clear()
    for _,r in pairs(V.records) do destroy(r) end
    V.records={} V.byIndex={} V.syncTimes={} V.list={} V.count=0
    V.pending={} V.pendingFirst=1 V.pendingLast=0 V.lastBuildFrame=nil V.Settle()
    if NLGlassDebris then NLGlassDebris.Clear() end
end
net.Receive("nlglass_clear",V.Clear)
net.Receive("nlglass_clear_debris",function() if NLGlassDebris then NLGlassDebris.Clear() end end)
-- Rain in the package's weather: panes under the open sky get drops that run down, two a frame, and lose them again.
local rainy={drizzle=true,rainstorm=true,thunderstorm=true}
local runs=CreateClientConVar("rtx_glass_rain","1",true,false,"Rain runs down windows",0,1)
function V.Weather()
    local c=GetConVar("nativeloader_weather")
    local raining=runs:GetBool() and c~=nil and rainy[c:GetString()]==true
    local turned=raining~=Look.raining
    if not turned and not Look.unanswered then return end
    Look.raining,Look.unanswered=raining,nil
    for _,r in pairs(V.records) do
        if not r.native and not r.state.all and (turned or r.exposed==nil) then r.glassKey=nil r.glassRevision=nil r.builtRevision=nil V.QueueBuild(r,false) end
    end
end
-- Asked once a second, and not at all while it is switched off or there is no pane.
local function watch()
    local wanted=runs:GetBool() and V.count>0
    if wanted==V.watching then return end
    V.watching=wanted
    if wanted then timer.Create("NLGlass.Weather",1,0,V.Weather)
    else timer.Remove("NLGlass.Weather") if V.count>0 then V.Weather() end end
end
if cvars and cvars.AddChangeCallback then cvars.AddChangeCallback("rtx_glass_rain",watch,"NLGlass.Rain") end
hook.Add("PreCleanupMap","NLGlass.ClientClear",V.Clear)
hook.Add("ShutDown","NLGlass.ClientClear",V.Clear)
hook.Add("InitPostEntity","NLGlass.Sync",initialSync)
if previous then timer.Simple(0,initialSync) end -- refresh only; join uses its one readiness request
hook.Add("NetworkEntityCreated","NLGlass.Attach",function(ent)
    local r=V.byIndex[ent:EntIndex()]
    if r then
        r.entity=nil V.Attach(r,true,ent,r.buildQueued) V.Pose(r)
    end
end)
hook.Add("EntityRemoved","NLGlass.Detach",function(ent)
    local r=V.byIndex[ent:EntIndex()]
    if r and r.entity==ent then r.entity=nil r.posePosition=nil end
end)
local draws=NLGlass.Config.Hook("PostDrawTranslucentRenderables","NLGlass.Draw",function(depth,sky)
    if depth or sky then return end
    local count=V.count
    if count==0 and #last==0 then return end
    local raster=Look.Pass()
    if #last>0 then
        local now=CurTime()
        for i=#last,1,-1 do
            local g=last[i]
            if now>=g.till then g.mesh:Destroy() last[i]=last[#last] last[#last]=nil
            else
                cam.PushModelMatrix(g.matrix) render.SetColorModulation(g.red,g.green,g.blue) render.SetBlend(g.alpha)
                render.SetMaterial(raster and Look.Raster or g.material) g.mesh:Draw() cam.PopModelMatrix()
            end
        end
        render.SetColorModulation(1,1,1) render.SetBlend(1)
        if count==0 then if #last==0 then V.Settle() end return end
    end
    local list,limit,observe=V.list,V.DRAW_DISTANCE,V.Observe
    local eye,forward=EyePos(),EyeVector()
    local ex,ey,ez,fx,fy,fz=eye.x,eye.y,eye.z,forward.x,forward.y,forward.z
    local show=showCracks and showCracks:GetBool()
    local near,edge,crack,crush,net=Look.NEAR,Look.Edge,Look.Crack,Look.Crush,Look.Wire
    -- The renderer lets sunlight through a pane and mirrors it in others: one behind the eye is still seen on the floor.
    local behind=Look.Traced and Look.BEHIND^2 or 0
    -- Looked up each frame: the render guard may have put its own functions here since this file loaded.
    local push,pop=cam.PushModelMatrix,cam.PopModelMatrix
    local modulate,blend,bind=render.SetColorModulation,render.SetBlend,render.SetMaterial
    -- What this loop last set: a state call is made only when a pane needs another value. -1 is "not set yet".
    local red,green,blue,alpha,bound=-1,-1,-1,-1,nil
    for i=1,count do
        local r=list[i]
        local ent=r.entity
        if r.localOrigin and IsValid(ent) then
            -- V.Pose's own test, so that a pane that stands still costs no further call
            if ent:GetPos()~=r.posePosition or ent:GetAngles()~=r.poseAngles then V.Pose(r) end
        end
        local dx,dy,dz,radius=r.ox-ex,r.oy-ey,r.oz-ez,r.radius
        local reach,distance=limit+radius,dx*dx+dy*dy+dz*dz
        if distance<=reach*reach and (dx*fx+dy*fy+dz*fz>=-radius or distance<behind) then
            if observe then observe("pane_draw",r.id,FrameNumber(),CurTime(),SysTime(),r.builtRevision) end
            local mesh=r.mesh
            -- What a hit left is no more than a pixel wide from a distance.
            local close=distance<(near+radius)^2 and not raster
            local rim,cracks,heart=close and r.rim
            if close and show and r.marked then
                if dx*r.nx+dy*r.ny+dz*r.nz<=0 then
                    cracks,heart=r.cracks1,r.crush1
                    if r.sides==2 then r.sides=3 r.builtRevision=nil V.QueueBuild(r,false) end
                else
                    cracks,heart=r.cracks2,r.crush2
                    if r.sides==1 then r.sides=3 r.builtRevision=nil V.QueueBuild(r,false) end
                end
            end
            if mesh or cracks or rim then
                push(r.matrix)
                if mesh then
                    local pr,pg,pb,pa,material=r.red,r.green,r.blue,r.alpha,raster and Look.Raster or r.material
                    if pr~=red or pg~=green or pb~=blue then modulate(pr,pg,pb) red,green,blue=pr,pg,pb end
                    if pa~=alpha then blend(pa) alpha=pa end
                    if not rawequal(material,bound) then bind(material) bound=material end
                    mesh:Draw()
                end
                local wire=close and r.wire
                if rim or cracks or heart or wire then
                    if red~=1 or green~=1 or blue~=1 then modulate(1,1,1) red,green,blue=1,1,1 end
                    if alpha~=1 then blend(1) alpha=1 end
                    if wire then if not rawequal(net,bound) then bind(net) bound=net end wire:Draw() end
                    if rim then if not rawequal(edge,bound) then bind(edge) bound=edge end rim:Draw() end
                    if heart then if not rawequal(crush,bound) then bind(crush) bound=crush end heart:Draw() end
                    if cracks then if not rawequal(crack,bound) then bind(crack) bound=crack end cracks:Draw() end
                end
                pop()
            end
        end
    end
    -- Leave the state as the loop always has: white and opaque after the last pane drawn.
    if red~=-1 and (red~=1 or green~=1 or blue~=1) then modulate(1,1,1) end
    if alpha~=-1 and alpha~=1 then blend(1) end
end)
-- What glass asks for in every frame is there only while there is a pane, or something of one: a map without glass costs nothing.
function V.Stir()
    builds(V.count>0 or V.pendingFirst<=V.pendingLast or next(solid)~=nil)
    draws(V.count>0 or #last>0)
    watch()
end
function V.Settle() timer.Simple(0,V.Stir) end -- never out of the middle of a hook
return V
