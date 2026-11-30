-- MIT. Cached pane/crack geometry and deterministic replay; debris uses only G1-B's public API.
local previous=NLGlass.Client
if previous and previous.Clear then previous.Clear() end
local V={records={},byIndex={},syncTimes={},DRAW_DISTANCE=8192,
    pending={},pendingFirst=1,pendingLast=0,BUILDS_PER_FRAME=2,BUILD_SECONDS=0.001,
    list={},count=0} -- the records again, as a dense array for the draw loop (r.slot is a record's place in it)
NLGlass.Client=V
local F,G,P=NLGlass.Fracture,NLGlass.Geometry,NLGlass.Protocol
local materials={} -- one IMaterial object per name, so the draw loop can tell "the same material" without a call
local frost=CreateMaterial("nlglass_frost_lit","VertexLitGeneric",{["$basetexture"]="models/debug/debugwhite",
    ["$translucent"]="1",["$alpha"]="0.65",["$color"]="[0.65 0.72 0.76]",["$nocull"]="1"})
local showCracks=GetConVar("rtx_glass_show_cracks")
local function destroy(r)
    r.buildQueued=nil r.collisionPending=nil
    if r.mesh then r.mesh:Destroy() r.mesh=nil end
    if r.cracks then r.cracks:Destroy() r.cracks=nil end
end
function V.Entity(r,candidate)
    local ent=candidate or r.entity
    if not IsValid(ent) then ent=Entity(r.entityIndex) end
    if not IsValid(ent) then return end
    local class=ent:GetClass()
    if r.native then return class=="func_breakable" and ent or nil end
    if class=="nlglass_pane" or scripted_ents.IsBasedOn(class,"nlglass_pane") then return ent end
end
function V.Pose(r)
    local ent=r.entity
    if r.localOrigin and IsValid(ent) then
        local position,angles=ent:GetPos(),ent:GetAngles()
        if position==r.posePosition and angles==r.poseAngles then return end
        r.posePosition,r.poseAngles=position,angles
        local origin
        origin,r.frame.angles=LocalToWorld(r.localOrigin,r.localAngles,position,angles)
        r.frame.origin=origin r.ox,r.oy,r.oz=origin.x,origin.y,origin.z
        r.matrix:SetTranslation(origin) r.matrix:SetAngles(r.frame.angles)
    end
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
    -- The server remains authoritative. An identical frozen client copy lets prediction/traces
    -- meet the remaining cells instead of the placeholder model's box or a vanished whole pane.
    local polys=F.Remaining(r.state)
    if #polys==0 then ent:PhysicsDestroy() ent:SetNotSolid(true) return end
    if r.convexPolys~=polys then
        r.convexes=G.Convexes(polys,r.state.def.thickness) r.convexPolys=polys
    end
    ent:PhysicsInitMultiConvex(r.convexes)
    ent:EnableCustomCollisions(true) ent:SetSolid(SOLID_VPHYSICS)
    local phys=ent:GetPhysicsObject()
    if IsValid(phys) then phys:EnableMotion(false) ent:SetNotSolid(false) else ent:SetNotSolid(true) end
end
function V.Build(r,collisionChanged)
    if r.builtRevision==r.state.visualRevision then V.Attach(r,collisionChanged) return end
    local polys=F.Remaining(r.state)
    if r.meshCells~=r.state.cells then
        if r.mesh then r.mesh:Destroy() r.mesh=nil end
        if #polys>0 and not r.native then
            local triangles
            if collisionChanged then
                triangles,r.convexes=G.PaneGeometry(polys,r.state.def.thickness) r.convexPolys=polys
            else triangles=G.Triangles(polys,r.state.def.thickness) end
            r.mesh=Mesh() r.mesh:BuildFromTriangles(triangles)
        end
        r.meshCells=r.state.cells
    end
    if r.cracks then r.cracks:Destroy() r.cracks=nil end
    local triangles={}
    local front,back=Vector(0,0,1),Vector(0,0,-1)
    local function strip(a,b,nx,ny,z,normal)
        local function vertex(x,y) return {pos=Vector(x,y,z),normal=normal,u=x/64,v=y/64} end
        local p,q,s,t=vertex(a[1]+nx,a[2]+ny),vertex(b[1]+nx,b[2]+ny),
            vertex(b[1]-nx,b[2]-ny),vertex(a[1]-nx,a[2]-ny)
        local i=#triangles
        if normal.z>0 then
            triangles[i+1],triangles[i+2],triangles[i+3]=p,s,q
            triangles[i+4],triangles[i+5],triangles[i+6]=p,t,s
        else
            triangles[i+1],triangles[i+2],triangles[i+3]=p,q,s
            triangles[i+4],triangles[i+5],triangles[i+6]=p,s,t
        end
    end
    for _,line in ipairs(F.Cracks(r.state)) do
        local a,b=line[1],line[2]
        local dx,dy=b[1]-a[1],b[2]-a[2]
        local length=math.sqrt(dx*dx+dy*dy)
        if length>0.001 then
            local width=line.sharp and 0.10 or 0.065
            local nx,ny=-dy/length*width,dx/length*width
            local z=r.state.def.thickness/2+0.015
            strip(a,b,nx,ny,-z,back) strip(a,b,nx,ny,z,front)
        end
    end
    if #triangles>0 then r.cracks=Mesh() r.cracks:BuildFromTriangles(triangles) end
    r.builtRevision=r.state.visualRevision
    V.Attach(r,collisionChanged)
    V.Pose(r)
end
function V.QueueBuild(r,collisionChanged)
    if r.state.all then
        -- A whole break has nothing left to build. Drop stale drawing/collision immediately.
        destroy(r) r.builtRevision=r.state.visualRevision r.meshCells=r.state.cells
        V.Attach(r,true) return
    end
    if r.builtRevision==r.state.visualRevision and not collisionChanged then return end
    r.collisionPending=r.collisionPending or collisionChanged
    if r.buildQueued then return end
    r.buildQueued=true r.buildFrame=FrameNumber()
    V.pendingLast=V.pendingLast+1 V.pending[V.pendingLast]=r
end
hook.Add("Think","NLGlass.Build",function()
    local frame=FrameNumber()
    if V.lastBuildFrame==frame or V.pendingFirst>V.pendingLast then return end
    V.lastBuildFrame=frame
    local start,built=SysTime(),0
    while V.pendingFirst<=V.pendingLast do
        local r=V.pending[V.pendingFirst]
        if r.buildQueued and V.records[r.id]==r then
            if r.buildFrame>=frame then break end -- never build in the receiving frame
            r.buildQueued=nil
            local collision=r.collisionPending r.collisionPending=nil
            V.Build(r,collision) built=built+1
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
    local name=r.frame.material
    local material=materials[name]
    if not material then material=Material(name) materials[name]=material end
    r.material=material
    local origin=r.frame.origin
    r.ox,r.oy,r.oz=origin.x,origin.y,origin.z
    r.matrix=Matrix() r.matrix:SetTranslation(origin) r.matrix:SetAngles(r.frame.angles)
    local radius=0
    for _,p in ipairs(r.state.def.outline) do radius=math.max(radius,p[1]^2+p[2]^2) end
    r.radius=math.sqrt(radius+(r.state.def.thickness/2)^2)
    local color=r.frame.color or color_white
    r.red,r.green,r.blue,r.alpha=color.r/255,color.g/255,color.b/255,color.a/255
    if not deferBuild then V.Build(r,true) else V.Attach(r,false,nil,true) V.Pose(r) end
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
    local r=P.ReadRecord() local old=V.records[r.id]
    if not old or r.state.revision>=old.state.revision then V.Store(r) end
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
    local pieces,_,broke=F.Apply(r.state,impact,forceAll,native)
    -- A visible hole belongs to the receiving frame. Only nonbreaking crack/collision
    -- refreshes retain ADR 0077's coalescing queue; never show the old intact surface over debris.
    if broke then r.buildQueued=nil;r.collisionPending=nil;V.Build(r,true) else V.QueueBuild(r,false) end
    if broke and V.Observe then V.Observe("hole_built",id,FrameNumber(),CurTime(),SysTime()) end
    V.Pose(r)
    if #pieces>0 then
        for _,piece in ipairs(pieces) do
            piece.velocity=G.WorldVector(r.frame,piece.velocity) piece.spin=G.WorldVector(r.frame,piece.spin)
            piece.minimum_size=r.state.def.piece_size
        end
        local point=G.WorldPoint(r.frame,Vector(impact.x,impact.y,0))
        if NLGlassDebris then NLGlassDebris.Spawn(r.frame,pieces,point,id) end
        sound.Play("physics/glass/glass_sheet_break"..(impact.seed%3+1)..".wav",point,75,100)
        local effect=EffectData() effect:SetOrigin(point) effect:SetNormal(G.WorldVector(r.frame,{impact.dx,impact.dy,impact.dz}):GetNormalized())
        util.Effect("GlassImpact",effect)
    end
end)
net.Receive("nlglass_remove",function()
    local id=net.ReadUInt(32) local r=V.records[id]
    if r then
        destroy(r) V.records[id]=nil V.byIndex[r.entityIndex]=nil
        local last=V.list[V.count] -- the last record takes the freed place; the order of panes carries no meaning
        V.list[r.slot]=last last.slot=r.slot V.list[V.count]=nil V.count=V.count-1
    end
end)
net.Receive("nlglass_blast",function()
    local origin,radius,speed=net.ReadVector(),net.ReadFloat(),net.ReadFloat()
    if NLGlassDebris then NLGlassDebris.Impulse(origin,radius,speed) end
end)
function V.Clear()
    for _,r in pairs(V.records) do destroy(r) end
    V.records={} V.byIndex={} V.syncTimes={} V.list={} V.count=0 materials={}
    V.pending={} V.pendingFirst=1 V.pendingLast=0 V.lastBuildFrame=nil
    if NLGlassDebris then NLGlassDebris.Clear() end
end
net.Receive("nlglass_clear",V.Clear)
net.Receive("nlglass_clear_debris",function() if NLGlassDebris then NLGlassDebris.Clear() end end)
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
-- The loop as it was until the performance round of 2026-11-29: every pane posed through V.Pose, tested with
-- vector calls and drawn with eight state calls. Kept to compare frame times in one session: set
-- NLGlass.DrawLegacy = true from the console's Lua. The loop below draws the same panes with the same state.
local function drawLegacy()
    local eye,forward=EyePos(),EyeVector()
    local show=showCracks and showCracks:GetBool()
    for _,r in pairs(V.records) do
        V.Pose(r)
        local delta=r.frame.origin-eye
        if delta:LengthSqr()<=(V.DRAW_DISTANCE+r.radius)^2 and delta:Dot(forward)>=-r.radius then
            if V.Observe then V.Observe("pane_draw",r.id,FrameNumber(),CurTime(),SysTime(),r.builtRevision) end
            cam.PushModelMatrix(r.matrix)
            render.SetColorModulation(r.red,r.green,r.blue) render.SetBlend(r.alpha)
            if r.mesh then render.SetMaterial(r.material) r.mesh:Draw() end
            render.SetColorModulation(1,1,1) render.SetBlend(1)
            if r.cracks and show then render.SetMaterial(frost) r.cracks:Draw() end
            cam.PopModelMatrix()
        end
    end
end
hook.Add("PostDrawTranslucentRenderables","NLGlass.Draw",function(depth,sky)
    if depth or sky then return end
    if NLGlass.DrawLegacy then return drawLegacy() end
    local count=V.count
    if count==0 then return end
    local list,limit,observe=V.list,V.DRAW_DISTANCE,V.Observe
    local eye,forward=EyePos(),EyeVector()
    local ex,ey,ez,fx,fy,fz=eye.x,eye.y,eye.z,forward.x,forward.y,forward.z
    local show=showCracks and showCracks:GetBool()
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
        local reach=limit+radius
        if dx*dx+dy*dy+dz*dz<=reach*reach and dx*fx+dy*fy+dz*fz>=-radius then
            if observe then observe("pane_draw",r.id,FrameNumber(),CurTime(),SysTime(),r.builtRevision) end
            local mesh,cracks=r.mesh,show and r.cracks
            if mesh or cracks then
                push(r.matrix)
                if mesh then
                    local pr,pg,pb,pa,material=r.red,r.green,r.blue,r.alpha,r.material
                    if pr~=red or pg~=green or pb~=blue then modulate(pr,pg,pb) red,green,blue=pr,pg,pb end
                    if pa~=alpha then blend(pa) alpha=pa end
                    if not rawequal(material,bound) then bind(material) bound=material end
                    mesh:Draw()
                end
                if cracks then
                    if red~=1 or green~=1 or blue~=1 then modulate(1,1,1) red,green,blue=1,1,1 end
                    if alpha~=1 then blend(1) alpha=1 end
                    if not rawequal(frost,bound) then bind(frost) bound=frost end
                    cracks:Draw()
                end
                pop()
            end
        end
    end
    -- Leave the state as the loop always has: white and opaque after the last pane drawn.
    if red~=-1 and (red~=1 or green~=1 or blue~=1) then modulate(1,1,1) end
    if alpha~=-1 and alpha~=1 then blend(1) end
end)
return V
