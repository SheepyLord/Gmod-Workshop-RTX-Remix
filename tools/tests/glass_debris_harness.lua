-- Executes the MIT G1-B manager and helpers with strict engine doubles, without a game.
local base = assert(arg[1])
local ffi=require("ffi")
ffi.cdef[[int QueryPerformanceCounter(int64_t *); int QueryPerformanceFrequency(int64_t *);]]
local counter,frequency=ffi.new("int64_t[1]"),ffi.new("int64_t[1]")
assert(ffi.C.QueryPerformanceFrequency(frequency)~=0)
local period=1/tonumber(frequency[0])
local function wallclock() ffi.C.QueryPerformanceCounter(counter);return tonumber(counter[0])*period end
local checks = 0
local function check(value, message) checks = checks + 1; assert(value, message) end
local V, A = {}, {}
local calls={vectors=0,angles=0,matrices=0,matrixWrites=0,materials=0,transforms=0}
V.__index, A.__index = V, A
function Vector(x,y,z) calls.vectors=calls.vectors+1;return setmetatable({x=x or 0,y=y or 0,z=z or 0},V) end
function Angle(p,y,r) calls.angles=calls.angles+1;return setmetatable({p=p or 0,y=y or 0,r=r or 0},A) end
function V.__add(a,b) return Vector(a.x+b.x,a.y+b.y,a.z+b.z) end
function V.__sub(a,b) return Vector(a.x-b.x,a.y-b.y,a.z-b.z) end
function V.__mul(a,b) return Vector(a.x*b,a.y*b,a.z*b) end
function V.__div(a,b) return a*(1/b) end
function V:DistToSqr(b) return (self.x-b.x)^2+(self.y-b.y)^2+(self.z-b.z)^2 end
function V:LengthSqr() return self.x*self.x+self.y*self.y+self.z*self.z end
function V:Length() return math.sqrt(self:LengthSqr()) end
function V:Cross(b) return Vector(self.y*b.z-self.z*b.y,self.z*b.x-self.x*b.z,self.x*b.y-self.y*b.x) end
function V:GetNormalized() local n=self:Length();return n>0 and self/n or Vector() end
function V:Dot(b) return self.x*b.x+self.y*b.y+self.z*b.z end
function V:AngleEx(up) return Angle(math.deg(-math.asin(self.z/self:Length())),math.deg(math.atan2(self.y,self.x)),0) end -- upright only
function V:Set(v) self.x,self.y,self.z=v.x,v.y,v.z end
function V:SetUnpacked(x,y,z) self.x,self.y,self.z=x,y,z end
function A:Set(a) self.p,self.y,self.r=a.p,a.y,a.r end
function A:SetUnpacked(p,y,r) self.p,self.y,self.r=p,y,r end
function isnumber(v) return type(v)=="number" end
function isvector(v) return getmetatable(v)==V end
function isangle(v) return getmetatable(v)==A end
function Color(r,g,b,a) return {r=r,g=g,b=b,a=a or 255} end
vector_origin,angle_zero,color_white=Vector(),Angle(),Color(255,255,255)
function LocalToWorld(p,a,o,b) -- Full Source pitch/yaw/roll basis, used to validate transformed meshes.
    calls.transforms=calls.transforms+1
    local pch,yaw,roll=math.rad(b.p),math.rad(b.y),math.rad(b.r)
    local cp,sp,cy,sy,cr,sr=math.cos(pch),math.sin(pch),math.cos(yaw),math.sin(yaw),math.cos(roll),math.sin(roll)
    return o+Vector(cy*cp*p.x+(cy*sp*sr-sy*cr)*p.y+(cy*sp*cr+sy*sr)*p.z,
        sy*cp*p.x+(sy*sp*sr+cy*cr)*p.y+(sy*sp*cr-cy*sr)*p.z,-sp*p.x+cp*sr*p.y+cp*cr*p.z),Angle(a.p+b.p,a.y+b.y,a.r+b.r)
end
function A:Forward() return (LocalToWorld(Vector(1,0,0),self,Vector(),self)) end
function A:Right() return (LocalToWorld(Vector(0,-1,0),self,Vector(),self)) end
function A:Up() return (LocalToWorld(Vector(0,0,1),self,Vector(),self)) end
function WorldToLocal(p,a,o,b) return p-o,Angle(a.p-b.p,a.y-b.y,a.r-b.r) end
SERVER,CLIENT=false,true
SOLID_VPHYSICS,MOVETYPE_VPHYSICS,COLLISION_GROUP_WORLD,RENDERGROUP_OTHER=6,6,20,10
local clock,dt,convars,events,meshes,entities,draws,logCount,reads,api,mode
local lastNotice,closes
local camera,workClock,costs=nil,0,{think=0,draw=0,upload=0}
local mockFrame=0
local failMesh = false
local function phys()
    return {valid=true,asleep=false,impulses=0,SetMaterial=function() end,SetMass=function() end,
        SetVelocity=function() end,AddAngleVelocity=function() end,Wake=function(self) self.asleep=false end,
        IsAsleep=function(self) return self.asleep end,AddVelocity=function(self) self.impulses=self.impulses+1 end,
        GetMeshConvexes=function()
            local out={};for _,x in ipairs({-1,1})do for _,y in ipairs({-1,1})do for _,z in ipairs({-1,1})do
                out[#out+1]={pos=Vector(x,y,z)}
            end end end;return {out}
        end}
end
function IsValid(v) return type(v)=="table" and v.valid==true end
local function entity(model,temporary)
    local e={valid=true,model=model,temporary=temporary,position=Vector(),angles=Angle(),physics=phys(),
        SetNoDraw=function() end,PhysicsInit=function() end,PhysicsInitConvex=function() end,PhysicsInitMultiConvex=function(self,hulls)self.compound=hulls end,SetMoveType=function() end,SetSolid=function() end,
        SetCollisionGroup=function(self,v) self.group=v end,SetPos=function(self,v) self.position=v end,SetAngles=function(self,v) self.angles=v end,
        GetPos=function(self) return self.position end,GetAngles=function(self) return self.angles end,
        GetPhysicsObject=function(self) return self.physics end,Remove=function(self) self.valid=false end}
    if model=="models/missing.mdl" then e.physics.valid=false end
    entities[#entities+1]=e;return e
end
function CurTime() return clock end
function RealTime() return clock end
function FrameTime() return dt end
function FrameNumber()return mockFrame end
function Material(name) return {name=name} end
function CreateMaterial(name,shader,parameters) return {name=name,shader=shader,parameters=parameters} end
-- The mesh library: every vertex complete, whole triangles, within its bound; without a mesh it draws at once.
MATERIAL_TRIANGLES,MATERIAL_QUADS=2,7
do
    local current
    mesh={Begin=function(m,kind,count)
            if type(m)=="number" then m,kind,count={vertexCount=0,now=true},m,kind end
            check(not current and (kind==2 or kind==7) and count>=1 and count<=32767/(kind==2 and 3 or 4),"one mesh at a time, whole triangles, within the library's bound")
            if failMesh then failMesh=false;error("injected GPU build refusal") end
            current={mesh=m,left=count*(kind==2 and 3 or 4),got=0,vertices=_G.keepVertices and {} or nil}
        end,
        Position=function(x,y,z) check(x==x and y==y and z==z and math.abs(x)+math.abs(y)+math.abs(z)<1e6,"finite position");current.x,current.y,current.z=x,y,z end,
        Normal=function(x,y,z) check(math.abs(x*x+y*y+z*z-1)<.05,"unit normal "..x.." "..y.." "..z);current.nx,current.ny,current.nz=x,y,z end,
        TexCoord=function(stage,u,v) check(stage==0 and u==u and v==v,"texture coordinates");current.u=u end,
        Color=function(r,g,b,a) current.color=r*16777216+g*65536+b*256+a end,
        AdvanceVertex=function()
            check(current.x and current.nx and current.u and current.color,"a whole vertex")
            if current.vertices then current.vertices[#current.vertices+1]={current.x,current.y,current.z,current.nx,current.ny,current.nz} end
            current.got,current.left=current.got+1,current.left-1
            current.mesh.color=current.color
            current.x,current.nx,current.u,current.color=nil,nil,nil,nil
        end,
        End=function()
            check(current.left==0,"as many vertices as announced");current.mesh.vertexCount=current.got;current.mesh.vertices=current.vertices
            if current.mesh.now then draws=draws+1;workClock=workClock+costs.draw else workClock=workClock+costs.upload end
            current=nil
        end}
end
function Mesh(material)
    local m={material=material,valid=true,Destroy=function(self)check(self.valid,"no double mesh destruction");self.valid=false;workClock=workClock+(costs.destroy or 0)end,
    Draw=function(self)check(self.valid,"never draw destroyed mesh");draws=draws+1;workClock=workClock+costs.draw end}
    meshes[#meshes+1]=m;return m
end
function Matrix()
    calls.matrices=calls.matrices+1
    return {SetTranslation=function(self,v)calls.matrixWrites=calls.matrixWrites+1;self.position=v end,
        SetAngles=function(self,v)calls.matrixWrites=calls.matrixWrites+1;self.angles=v;self.scale=1 end,
        SetScale=function(self,v)calls.matrixWrites=calls.matrixWrites+1;self.scale=v.x end}
end
cam={PushModelMatrix=function(matrix) _G.lastScale=matrix.scale end,PopModelMatrix=function()end}
render={SetMaterial=function()calls.materials=calls.materials+1 end}
render.GetViewSetup=function()return camera end
function ScrW()return 1920 end
function ScrH()return 1080 end
function ErrorNoHalt(message) error("unexpected error-channel message: "..message) end
function MsgN(message)
    check(not message:find("[\r\n]") and message:find("Broken glass uses simpler physics on this map",1,true),
        "one plain line explains the fallback")
    lastNotice,logCount=message,logCount+1
end
function include(path) return dofile(base.."/"..path) end
function CreateClientConVar(name,default)
    convars[name]=convars[name] or {value=tonumber(default),GetInt=function(self)return math.floor(self.value)end,
        GetFloat=function(self)return self.value end,GetBool=function(self)return self.value~=0 end}
    return convars[name]
end
function GetConVar(name) return convars[name] end
function RunConsoleCommand(name,value) convars[name].value=tonumber(value) end
function math.Clamp(value,low,high) return math.max(low,math.min(high,value)) end
function SysTime()
    if _G.glassPieceCost then workClock=workClock+_G.glassPieceCost end -- the pile's builder asks for the time once a piece
    return (arg[3]=="renderperf" or arg[3]=="interactionperf" or arg[3]=="interactionoffperf" or arg[3]=="loadperf") and wallclock() or clock+workClock
end
MASK_SOLID=1
util={TraceLine=function(t) -- a floor at zero
    calls.traces=(calls.traces or 0)+1
    if t.start.z<=0 or t.endpos.z>0 then return {Hit=false} end
    return {Hit=true,StartSolid=false,HitNormal=Vector(0,0,1),HitPos=Vector(t.start.x,t.start.y,0)}
end}
player={GetAll=function()return _G.walkers or {} end}
timer={Simple=function()end}
sound={Play=function()end}
function EyePos()return Vector()end
function LocalPlayer() return {valid=true,GetEyeTrace=function()return {HitPos=Vector()}end} end
local function makeapi()
    local n={bodies={},next=0,imports=0,clears=0,models=0,props=0}
    function n.Init(budget,gravity) check(budget==8192 and gravity==600,"one bounded reserve at map start");return true end
    function n.BeginLoadMap(bytes)
        check(#bytes==1036,"BSP bytes passed from GAME");n.imports=n.imports+1
        n.importWaits=1;return true
    end
    if mode~="legacy" and mode~="legacy_large" then
        function n.BeginLoadMapFile(size,read)
            check(read(0,1036)==string.rep("h",1036),"map header read through the open handle")
            if size>1036 then
                local bytes=read(size-4,4)
                if bytes~="prop" then return nil,"short BSP collision read from GAME" end
            end
            n.imports=n.imports+1;n.importWaits=1;return true
        end
    end
    function n.PollLoadMap()
        if n.importWaits>0 then n.importWaits=n.importWaits-1;return false end
        if mode=="badmap" then return nil,"unsupported BSP" end
        return {{model="models/solid.mdl",position={0,0,0},angles={0,0,0},scale=1},
            {model="models/solid.mdl",position={1,0,0},angles={0,0,0},scale=1},
            {model="models/missing.mdl",position={0,0,0},angles={0,0,0},scale=1}}
    end
    function n.LoadMap(bytes) -- also permits a before/after run against the original manager
        n.BeginLoadMap(bytes)
        local props,err
        repeat props,err=n.PollLoadMap() until props~=false
        return props,err
    end
    function n.AddModel(_,convexes)
        check(#convexes==1 and #convexes[1]==8,"deduplicated prop collision")
        if mode=="refusedmodel" then return false end
        n.models=n.models+1;return true
    end
    function n.AddProp() n.props=n.props+1;return true end
    function n.BeginFinishWorld() return true end
    function n.PollFinishWorld() return true end
    function n.FinishWorld() return true end
    function n.Spawn(_,pos,angles,velocity,spin,minimum)
        check(not n.running,"spawn never touches in-flight world")
        n.next=n.next+1;n.bodies[n.next]={position=pos,angles=angles,asleep=false,dirty=true,minimum=minimum,velocity=velocity};return n.next
    end
    function n.Remove(id) check(not n.running,"remove never touches in-flight world");n.bodies[id]=nil;return true end
    function n.SpawnGroup(hulls,pos,angles,velocity,spin)
        check(#hulls>=2 and #hulls<=8,"adaptive groups have two to eight exact hulls")
        local id=n.Spawn(hulls[1],pos,angles,velocity,spin,8)
        n.bodies[id].groupCount,n.bodies[id].leaf=#hulls,true
        n.groups=(n.groups or 0)+1;return id
    end
    function n.Clear() n.running=false;n.bodies={};n.clears=n.clears+1;return true end
    function n.Shutdown() n.running=false;n.bodies={};return true end
    function n.SetGravity() check(not n.running,"gravity only between steps");return true end
    function n.SetCollide(value) check(not n.running,"collide only between steps");n.collide=value;return true end
    function n.BeginStep()
        check(not n.running,"one worker step at a time");n.running=true;n.waits=n.delayStep or 0;return true
    end
    function n.PollStep()
        check(n.running,"poll a started step")
        if n.waits>0 then n.waits=n.waits-1;return false end
        n.running=false
        if n.failStep then return nil,"internal update failure" end
        return true
    end
    function n.Step() return true end
    function n.ReadPoses(rows,changed)
        check(not n.running,"poses only after worker completes")
        workClock=workClock+costs.think
        local count=0
        for id,b in pairs(n.bodies)do
            if not b.asleep or b.dirty then
                local r=assert(rows[id],"preallocated pose record")
                r[1],r[2],r[3],r[4],r[5],r[6],r[7]=b.position.x,b.position.y,b.position.z,b.angles.p,b.angles.y,b.angles.r,b.asleep
                b.dirty=false;count=count+1;changed[count]=id
            elseif n.poisonUnchanged then
                -- Deliberately stale/poisoned rows outside the returned changed list must be ignored.
                rows[id][1],rows[id][7]=99999,false
            end
        end
        return count
    end
    function n.Impulse()
        check(not n.running,"impulse only between steps")
        for _,b in pairs(n.bodies)do b.asleep,b.dirty=false,true end;n.impulses=(n.impulses or 0)+1;return true
    end
    function n.Stats(out) out.live=0;for _ in pairs(n.bodies)do out.live=out.live+1 end;return true end
    if mode=="interaction" or mode=="interactionperf" then
        function n.SetInteraction(value)
            check(not n.running,"interaction changes only between worker steps");n.interaction=value
            if not value then n.damage=nil;n.scene={} end
            return true
        end
        function n.ReadRegions() check(not n.running,"interest reads only between steps");return {} end
        function n.SyncBodies(rows)
            check(not n.running,"scene snapshots never touch a busy world");n.scene=rows;n.captures=(n.captures or 0)+1;return 0
        end
        function n.ReadDamage()
            check(not n.running,"damage drained after workers join");local out=n.damage;n.damage=nil;return out or false
        end
        function n.Ray()
            check(not n.running,"ray only between steps");n.rays=(n.rays or 0)+1
            local id=next(n.bodies)
            if id then n.bodies[id].asleep,n.bodies[id].dirty=false,true end
            return id or 0
        end
        function n.Melee(...)
            n.melees=(n.melees or 0)+1;return n.Ray(...)
        end
        function n.CanSplit(id) return not n.refuseSplit and n.bodies[id] and not n.bodies[id].leaf end
        function n.Split(id,minimum)
            check(not n.running and minimum>=4,"split only between steps with a minimum-size floor")
            if not n.CanSplit(id) then return false end
            local parent=n.bodies[id];n.bodies[id]=nil;n.splits=(n.splits or 0)+1
            local out={}
            for _,dx in ipairs({-8,8})do
                n.next=n.next+1;local pos=parent.position+Vector(dx,0,0)
                n.bodies[n.next]={position=pos,angles=parent.angles,asleep=false,dirty=true,leaf=true}
                out[#out+1]={id=n.next,poly={{-8,-16},{8,-16},{8,16},{-8,16}},thickness=.3,
                    position={pos.x,pos.y,pos.z},angles={parent.angles.p,parent.angles.y,parent.angles.r},velocity={400,0,0},spin={0,0,30}}
            end
            return out
        end
    end
    return n
end
local function set(name,value)
    if name=="crumbs_" then convars.rtx_glass_crumbs.value=value else convars["rtx_glass_debris_"..name].value=value end
end
local function setup(which)
    if NLGlassDebris then NLGlassDebris.Shutdown() end
    clock,dt,convars,events,meshes,entities,draws,logCount,reads,mode=0,.01,{}, {}, {}, {},0,0,0,which
    lastNotice,closes,NLGlass,NLSounds=nil,0,{},nil
    camera,workClock,costs=nil,0,{think=0,draw=0,upload=0}
    mockFrame=0
    local callbacks={}
    hook={Add=function(event,id,fn)
        callbacks[event]=callbacks[event] or {};callbacks[event][id]=fn
        events[event]=function(...)for _,f in pairs(callbacks[event])do f(...)end end
    end,Remove=function(event,id)if callbacks[event]then callbacks[event][id]=nil end end}
    ents={CreateClientProp=function(model) return entity(model,false) end}
    ClientsideModel=function(model) return entity(model,true) end
    if which=="none" then ents.CreateClientProp=nil end
    file={Exists=function(path,realm)check(path:match("^materials/nlglass/%a+%.vtf$") and realm=="GAME","the package's tag textures");return not _G.untraced end,
        Size=function(path,realm)check(path=="maps/gm_fixture.bsp" and realm=="GAME","map read only from GAME");return 1036 end,
        Read=function()reads=reads+1;return string.rep("x",1036)end}
    function file.Open(path,access,realm)
        check(path=="maps/gm_fixture.bsp" and access=="rb" and realm=="GAME","open mounted BSP in binary mode")
        reads=reads+1
        local large=which=="large" or which=="short" or which=="legacy_large"
        local size=large and 300*1024*1024 or 1036
        local pos,closed=0,false
        return {Size=function()return size end,Tell=function()return pos end,Seek=function(_,offset)pos=offset end,
            Read=function(_,length)
                check(not closed,"handle is live inside the synchronous range callback")
                if pos==0 and length==1036 then return string.rep("h",1036) end
                check(pos==size-4 and length==4,"only the requested collision data after the hole is read")
                return which=="short" and "p" or "prop"
            end,Close=function()check(not closed,"close the BSP once");closed=true;closes=closes+1 end}
    end
    game={GetMap=function()return "gm_fixture"end}
    api=makeapi()
    _G.require=function(name)check(name=="nlglass","only own client module required");if which=="missing" or which=="none" then error("missing module") end;return api end
    CreateClientConVar("sv_gravity","600")
    NLGlassDebris=nil
    NLGlass.Fracture=include("nlglass/fracture.lua") NLGlass.Shape=include("nlglass/shape.lua")
    include("nlglass/look.lua") include("nlglass/sounds.lua")
    local D=dofile(base.."/nlglass/debris.lua")
    set("crumbs_",0) -- most cases here count pieces and draws
    return D
end
local function tick(amount) dt=amount or .01;clock=clock+dt;mockFrame=mockFrame+1;events.Think() end
local function draw() draws=0;events.PostDrawTranslucentRenderables(false,false);return draws end
local frame={origin=Vector(10,10,20),angles=Angle(),material="glass/fixture"}
local function fragments(n)
    local t={};for i=1,n do t[i]={poly={{-1,-1},{1,-1},{1,1},{-1,1}},thickness=.3,velocity=Vector(),spin=Vector(),seed=i}end;return t
end
local function settle()
    for _=1,700 do if NLGlassDebris.Stats().pending==0 then break end;tick() end
    for _,b in pairs(api.bodies)do b.asleep,b.dirty=true,true end
    for _,e in ipairs(entities)do e.physics.asleep=true end
    tick(.01);tick(.21);for _=1,4 do tick() end
end
if arg[3]=="perf" then
    local D=setup("jolt");set("budget",4000);set("lifetime",0)
    local begin=os.clock();D.Spawn(frame,fragments(4000))
    local spawned=(os.clock()-begin)*1000
    for _=1,100 do tick() end
    begin=os.clock();for _=1,200 do tick() end
    local active=(os.clock()-begin)*5
    for _,b in pairs(api.bodies)do b.asleep,b.dirty=true,true end
    for _=1,200 do tick() end
    begin=os.clock();for _=1,1000 do tick() end
    local settled=(os.clock()-begin)
    local s=D.Stats()
    print(string.format("G1-B Lua benchmark pieces=%d spawn_cpu_ms=%.3f active_mean_ms=%.4f settled_mean_ms=%.4f merged=%d batches=%d",
        D.Count(),spawned,active,settled,s.merged,s.batches))
    D.Shutdown();return
end
if arg[3]=="renderperf" or arg[3]=="interactionperf" or arg[3]=="interactionoffperf" then
    -- Same manager, mock physics and camera for before/after comparisons. No engine/GPU timings.
    local D=setup(arg[3]~="renderperf" and "interactionperf" or "jolt");set("budget",2000);set("lifetime",0)
    if arg[3]=="interactionoffperf" then set("interact",0) end
    for i=0,49 do
        D.Spawn({origin=Vector(128+(i%10)*72,128+math.floor(i/10)*72,32),angles=Angle(),material=frame.material},fragments(40))
    end
    for _=1,700 do tick();if D.Stats().pending==0 then break end end
    camera={origin=Vector(-500,300,32),angles=Angle(),fov=90,aspect=16/9}
    local function bench(label,n)
        collectgarbage("collect")
        for k in pairs(calls)do calls[k]=0 end
        local before=collectgarbage("count")
        collectgarbage("stop")
        local times,total,worst={},0,0
        for i=1,n do
            local t=wallclock();tick();draw();t=(wallclock()-t)*1000
            times[i],total,worst=t,total+t,math.max(worst,t)
        end
        local kb=collectgarbage("count")-before
        collectgarbage("restart")
        table.sort(times)
        local s=D.Stats()
        print(string.format("G1-B renderperf %s frames=%d live=%d merged=%d batches=%d draws=%d mean_ms=%.4f p99_ms=%.4f max_ms=%.4f alloc_KiB=%.1f vectors=%d angles=%d matrix_writes=%d materials=%d transforms=%d",
            label,n,D.Count(),s.merged,s.batches,draws,total/n,times[math.ceil(n*.99)],worst,kb,calls.vectors,calls.angles,calls.matrixWrites,calls.materials,calls.transforms))
    end
    bench("moving",240)
    for _,b in pairs(api.bodies)do b.asleep,b.dirty=true,true end
    bench("settling",240)
    bench("settled",240)
    D.Impulse(Vector(),131072,0);tick()
    camera.origin:SetUnpacked(0,0,0)
    for id,b in pairs(api.bodies)do
        local kind=id%4
        b.position:SetUnpacked(kind==0 and 100 or kind==1 and -1000 or kind==2 and 10000 or 6000,0,0)
    end
    bench("moving_culled",240)
    D.Shutdown();return
end
if arg[3]=="load_queue" then
    local D=setup("jolt");set("budget",64);set("lifetime",0);D.Prepare();tick();tick();tick()
    local before=#meshes
    D.Spawn(frame,fragments(40))
    check(#meshes==before and not next(api.bodies) and D.Stats().creation_pending==40,"break receipt creates neither meshes nor bodies")
    for _=1,4 do tick();check(D.Stats().created_last<=24,"burst construction caps meshes and bodies per frame")end
    check(D.Stats().creation_pending==0 and D.Stats().fragments==40,"bounded construction eventually retains every fragment")
    api.delayStep=2;tick();before=#meshes;D.Spawn(frame,fragments(8));tick()
    check(#meshes==before and D.Stats().creation_pending==8,"queued creation never enters a busy worker")
    for _=1,8 do tick()end
    D.Clear();costs.upload=.001
    D.Spawn(frame,fragments(5));tick()
    check(D.Stats().created_last==1 and D.Stats().creation_pending==4,"measured creation allowance yields after an indivisible slow upload")
    costs.upload=0;D.Clear();set("lifetime",1);D.Spawn(frame,fragments(20));tick(2);tick()
    check(D.Count()==0 and not next(api.bodies),"expired queue entries allocate no bodies or meshes")
    set("lifetime",0);D.Spawn(frame,fragments(2));D.Impulse(frame.origin-Vector(10,0,0),100,100);tick()
    for _,b in pairs(api.bodies)do check(b.velocity.x>80,"queued debris inherits a blast exactly once on creation")end
    D.Clear()
    set("lifetime",0);D.Spawn(frame,fragments(100));set("budget",10);for _=1,8 do tick()end
    check(D.Stats().fragments==10 and D.Stats().creation_pending==0,"queued fragments participate in oldest-first budget reduction")
    D.Clear();D.Spawn(frame,fragments(40));D.Clear()
    check(D.Count()==0 and D.Stats().creation_pending==0,"cleanup cancels all deferred creation")
    api.delayStep=0;set("budget",64);D.Spawn(frame,fragments(64));for _=1,6 do tick()end
    costs.destroy=.001;local before=workClock;D.Spawn(frame,fragments(64))
    check(workClock==before and D.Stats().retired_individual==128,"budget receipt retires old meshes without synchronous GPU release")
    tick();check(D.Stats().released_individual<=24 and D.Stats().retired_individual>=104,"individual GPU releases are count bounded per frame")
    D.Clear();check(D.Stats().retired_individual==0,"cleanup releases the deferred GPU resources too")
    costs.destroy=0
    D.Shutdown();print("interaction manager load_queue OK");return
end
if arg[3]=="load_manager" or arg[3]=="loadperf" then
    local D=setup("jolt");set("budget",2000);set("lifetime",0)
    EyePos=function()return Vector(0,0,64)end
    local F=include("nlglass/fracture.lua")
    local function pane(i)
        local state=F.New{outline={{-48,-32},{48,-32},{48,32},{-48,32}},thickness=1,strength=1,kind="annealed",piece_size=8,velocity_transfer=1}
        local list=F.Apply(state,{x=0,y=0,energy=4000000,seed=i+171,kind="blast",dx=1,dy=0,dz=0},true)
        for _,f in ipairs(list)do f.velocity=Vector(unpack(f.velocity));f.spin=Vector(unpack(f.spin))end
        return {origin=Vector(400+(i%5)*70,-360+math.floor(i/5)*80,64),angles=Angle(),material=frame.material},list
    end
    D.Prepare();tick();tick();tick()
    local receipts,totalReceipt,maxReceipt,creationPeak,maxCreated,peakPending={},0,0,0,0,0
    local function submit(i)
        local f,list=pane(i);local start=wallclock();D.Spawn(f,list);local elapsed=(wallclock()-start)*1000
        receipts[#receipts+1]=elapsed;totalReceipt=totalReceipt+elapsed;maxReceipt=math.max(maxReceipt,elapsed)
    end
    -- The same 50 real fractures arrive over 1.5 simulated seconds, never into the engine.
    local times,total,worst={},0,0
    for frameIndex=1,240 do
        local start=wallclock()
        if frameIndex<=90 and frameIndex%9<5 then submit(math.floor(frameIndex/9)*5+frameIndex%9)end
        tick(1/60);draw()
        local elapsed=(wallclock()-start)*1000;times[#times+1]=elapsed;total=total+elapsed;worst=math.max(worst,elapsed)
        local s=D.Stats();maxCreated=math.max(maxCreated,s.created_last or 0)
        creationPeak=math.max(creationPeak,s.creation_ms or 0);peakPending=math.max(peakPending,s.creation_pending or 0)
    end
    table.sort(times);local falling=D.Stats();local movingDraws=draw()
    check(falling.pending==0 and (falling.fragments or falling.live)<=2000,"real-fracture load drains within fragment budget")
    if arg[3]=="load_manager" then
        check(falling.fragments+falling.creation_fragments>1800 and falling.live<600 and api.groups>0,"adaptive groups reduce instances while retaining the original fragment budget")
        check(maxCreated<=24,"real multi-pane burst obeys the construction cap")
        local all=falling.live+falling.creation_pending
        D.Impulse(Vector(),131072,100);tick()
        check(D.Count()==all,"blast wakes adaptive groups without replacing or duplicating polygons")
    end
    for _,b in pairs(api.bodies)do b.asleep,b.dirty=true,true end
    for _=1,240 do tick()end
    local settledStart=wallclock();for _=1,240 do tick();draw()end
    local settledMean=(wallclock()-settledStart)*1000/240;local settled=D.Stats()
    print(string.format("R8-G loadperf receipts=%d receipt_mean_ms=%.4f receipt_max_ms=%.4f frame_mean_ms=%.4f frame_p99_ms=%.4f frame_max_ms=%.4f live=%d fragments=%d moving_draws=%d created_max=%d creation_peak_ms=%.4f pending_peak=%d settled_mean_ms=%.4f settled_draws=%d",
        #receipts,totalReceipt/#receipts,maxReceipt,total/240,times[math.ceil(#times*.99)],worst,falling.live,falling.fragments or falling.live,
        movingDraws,maxCreated,creationPeak,peakPending,settledMean,draw()))
    if arg[3]=="load_manager" then
        D.Impulse(Vector(),131072,100);api.failStep=true;tick();tick()
        local compounds=0;for _,e in ipairs(entities)do if e.valid and e.compound then compounds=compounds+1 end end
        check(D.Backend()=="vphysics" and D.Stats().fragments<=64 and compounds>0,"a failed native step migrates exact groups within the conservative fallback budget")
        D=setup("jolt");set("budget",2000);set("lifetime",0);D.Prepare();tick();tick();tick()
        camera={origin=Vector(400,0,64),angles=Angle(),fov=90,aspect=16/9};draw()
        D.Spawn({origin=Vector(400,0,64),angles=Angle(),material=frame.material},fragments(256))
        check(D.Stats().creation_pending==256,"adaptive near-detail protection uses the actual render camera, not a distant player eye")
    end
    D.Shutdown();EyePos=function()return Vector()end
    if arg[3]=="load_manager" then print("interaction manager load_manager OK")end
    return
end
if arg[3]=="load_area" then
    setup("jolt")
    local F=include("nlglass/fracture.lua")
    local plan=include("nlglass/debris_detail.lua");local geo=include("nlglass/debris_mesh.lua")
    for _,kind in ipairs({"annealed","tempered"})do for seed=1,80 do
        local state=F.New{outline={{-48,-32},{48,-32},{48,32},{-48,32}},thickness=1,strength=1,kind=kind,piece_size=8,velocity_transfer=1}
        local fragments=F.Apply(state,{x=seed%40-20,y=seed%28-14,energy=4000000,seed=seed,kind="blast",dx=1,dy=0,dz=0},seed%2==0)
        local packed=plan.Pack(fragments,1,#fragments,true,{1000,0,0})
        local beforeArea,afterArea,seen=0,0,{}
        for _,f in ipairs(fragments)do beforeArea=beforeArea+F.Area(f.poly)end
        for _,group in ipairs(packed)do
            check(#group.parts<=8 and group.points<=512,"adaptive group geometry bounds")
            local g= #group.parts>1 and geo.Group(group.parts,color_white) or geo.Geometry(group.parts[1].poly,1,color_white)
            check(g~=nil,"all planned geometry is valid")
            if not g.chip then
                -- The upper faces cover the polygons' area; chips in a group are drawn with their own shapes of the same size.
                local drawn=0
                local function up(o,count,corners) for i=0,count-corners*8,corners*8 do if o[i+6]>.95 then for k=8,corners*8-16,8 do
                    drawn=drawn-((o[i+k+1]-o[i+1])*(o[i+k+10]-o[i+2])-(o[i+k+2]-o[i+2])*(o[i+k+9]-o[i+1]))*.5
                end end end end
                up(g.glass,g.glassCount,4);up(g.rim,g.rimCount,4)
                check(math.abs(drawn-g.area)<=.36*g.area,"what is drawn is as large as what was released")
                if g.rimCount==0 or #group.parts==1 then check(math.abs(drawn-g.area)<.0001,"a single piece exactly") end
            end
            afterArea=afterArea+g.area
            for _,f in ipairs(group.parts)do check(not seen[f],"no fragment duplicated");seen[f]=true end
        end
        check(math.abs(afterArea-beforeArea)<.000001,"adaptive detail preserves exact released area")
        for _,f in ipairs(fragments)do check(seen[f],"no fragment dropped")end
        check(#packed<#fragments*.55,"crowded distant breaks cut rigid instances at least 45 percent")
        local near=plan.Pack(fragments,1,#fragments,true,{0,0,0})
        check(#near==#fragments,"nearby glass retains full detail")
    end end
    NLGlassDebris.Shutdown();print("interaction manager load_area OK");return
end
if arg[3]=="r9_multi" then
    local D=setup("interaction");set("budget",8);set("lifetime",10)
    api.ReadSounds=function()return {}end;api.SetSounds=function()return true end
    api.Split=function(id,minimum,maximum)
        check(minimum==1 and maximum==6,"new module gets one-unit floor and at most six children")
        local parent=api.bodies[id];api.bodies[id]=nil;local out={}
        for i=1,6 do
            api.next=api.next+1;local pos=parent.position+Vector(i*5,0,0)
            api.bodies[api.next]={position=pos,angles=parent.angles,asleep=false,dirty=true,leaf=true}
            out[#out+1]={id=api.next,poly={{-2,-2},{2,-2},{2,2},{-2,2}},thickness=.3,
                position={pos.x,pos.y,pos.z},angles={0,0,0},velocity={400,0,0},spin={0,0,30}}
        end
        return out
    end
    local list=fragments(4);for _,f in ipairs(list)do f.poly={{-16,-16},{16,-16},{16,16},{-16,16}}end
    D.Spawn(frame,list);for _=1,6 do tick()end
    api.ReadMotion=function(ids)check(not api.running and #ids<=256,"motion diagnostics only after a nonblocking worker poll");return ids end
    check(#D.Diagnostics(1000)==4,"PostRender diagnostics can observe a completed moving world")
    api.delayStep=1;tick();check(D.Diagnostics()==nil,"unfinished diagnostics never wait")
    check(#D.Diagnostics()==4,"a later poll publishes moving diagnostics");api.delayStep=0
    api.damage={{3,900000,1}};tick()
    check(D.Stats().splits==1 and D.Stats().fragments==8,"six-child replacement stays within original fragment budget")
    check(not api.bodies[1] and not api.bodies[3],"oldest other piece is evicted, struck parent is replaced")
    tick(10.1);tick();check(D.Count()==0,"all six descendants keep the original pane deadline")
    D.Shutdown();print("R9 multi OK");return
end
if arg[3]=="r9_preview" then
    local D=setup("interaction");set("budget",2000);set("lifetime",0)
    for _=1,5 do tick()end
    local f=fragments(120)
    for i,part in ipairs(f)do
        local x=(i%20)*5;local y=math.floor(i/20)*5
        part.poly={{x-2,y-2},{x+2,y-2},{x+2,y+2},{x-2,y+2}}
    end
    D.Spawn(frame,f,Vector(10,10,20),99)
    check(D.Stats().creation_pending==120,"all fragments initially queued")
    check(draw()>0 and D.Stats().preview_draws==5,"all pending fragments visible in the receiving frame, in five shared meshes")
    local initial=meshes[#meshes].vertexCount
    tick();draw()
    check(D.Stats().created_last<=12 and D.Stats().creation_pending>0,"preview does not bypass body construction cap")
    for _=1,40 do tick();draw()end
    check(D.Stats().creation_pending==0 and D.Stats().preview_draws==0 and D.Stats().fragments==120,"handoff retains every original fragment")
    D.Spawn(frame,f);draw();D.Clear();check(draw()==0 and D.Count()==0,"cleanup cancels preview, queued and built pieces together")
    D.Shutdown();print("R9 preview OK");return
end
if arg[3]=="crumbs" then
    local D=setup("jolt");set("budget",2000);set("lifetime",30);D.Prepare();for _=1,4 do tick(1/60) end
    set("crumbs_",1)
    local F=NLGlass.Fracture
    local function kept(m) for _,s in pairs(D.Crumbs.shapes)do if s.hill==m or s.strewn==m then return true end end return not m.valid or m.shared or m.vertexCount<=120 end
    local pane={origin=Vector(300,0,40),angles=Angle(0,90,90),material="nlglass/clear"}
    local function hit(i)
        local state=F.New{outline={{-48,-32},{48,-32},{48,32},{-48,32}},thickness=1,strength=1,kind="annealed",piece_size=8,velocity_transfer=1}
        local list=F.Apply(state,{x=i%7*3-9,y=i%5*3-6,energy=5e6,seed=i+171,kind="blunt",speed=400,dx=0,dy=0,dz=1})
        for _,f in ipairs(list)do f.velocity=Vector(unpack(f.velocity));f.spin=Vector(unpack(f.spin))end
        return list
    end
    local list=hit(1);local small=0
    for _,f in ipairs(list)do if f.area<2 then small=small+1 end end
    check(small>3,"a real break has pieces smaller than two square units: "..small)
    D.Spawn(pane,list,Vector(300,0,40),1)
    local s=D.Stats()
    check(s.creation_fragments==#list-small,"the smallest pieces are crumbs, not bodies")
    check(s.crumbs>small and s.crumbs<=small+920,"and as many crumbs as the glass that broke sheds: "..s.crumbs)
    check(draw()>0,"drawn from the first frame on")
    local traces=calls.traces;local peak=0
    for _=1,300 do tick(1/60);draw();peak=math.max(peak,D.Stats().crumbs) end
    check(D.Stats().crumbs==0 and D.Stats().carpets==1,"within seconds they all lie, as one mesh that never changes")
    check(calls.traces-traces<=24,"no trace for a crumb: "..calls.traces-traces.." for the whole carpet, four for each drift")
    local built=#meshes;for _=1,60 do tick(1/60);draw() end
    check(#meshes==built,"a carpet is built once")
    local crumbs=0;for _,m in ipairs(meshes)do if m.valid and m.vertices then crumbs=crumbs+1 end end
    -- Powder (the user, 2026-12-24: green clouds of a metre): of a shard a burst no wider than two hands that is gone in a third of a
    -- second, of a window a thin veil besides.
    local puffs={} ParticleEmitter=function() return {SetPos=function() end,Finish=function() end,Add=function() local p=setmetatable({},{__index=function(_,name) return function(self,...) rawset(self,name:sub(4),select("#",...)>1 and {...} or (...)) end end}) puffs[#puffs+1]=p return p end} end
    D.Spawn(pane,{{poly={{-6,-6},{6,-6},{6,6},{-6,6}},area=144,near=1,thickness=1,velocity=Vector(200,0,0),spin=Vector()}},Vector(300,0,40),90)
    check(#puffs>0 and #puffs<=8,"a shard's powder: "..#puffs) local most,long=0,0
    for _,p in ipairs(puffs) do most,long=math.max(most,p.EndSize),math.max(long,p.DieTime) check(p.StartAlpha<=90 and p.Color[1]==p.Color[2] and p.Color[2]==p.Color[3],"white") end
    check(most<=8 and long<=.37,"small and soon gone: "..most.." units, "..long.." s")
    puffs={} D.Spawn(pane,hit(5),Vector(300,0,40),91) local veil=0
    for _,p in ipairs(puffs) do if p.DieTime>.37 then veil=veil+1 check(p.EndSize<=33 and p.StartAlpha<=15,"thin") end end
    check(veil>=1 and veil<=7,"and a veil of a whole window: "..veil) ParticleEmitter=nil
    for _=1,400 do tick(1/60) end D.Clear()
    -- Forty panes in a second: the crumbs in the air and the carpets stay bounded.
    for i=1,60 do D.Spawn(pane,hit(i),Vector(300,0,40),i+1);tick(1/60);draw();check(D.Stats().crumbs<=1100,"at most 1,100 fly")end
    for _=1,300 do tick(1/60) end
    check(D.Stats().carpets<=40 and D.Stats().crumbs==0,"at most forty carpets: "..D.Stats().carpets)
    -- They go with the glass: after the lifetime, one a tick.
    clock=clock+40;for _=1,60 do tick(1/60) end
    check(D.Stats().carpets==0,"the lifetime of broken glass is theirs too")
    -- Thirty shards that break again where they fall leave one carpet, with that of the break they came from.
    local C=D.Crumbs
    D.Spawn(pane,hit(9),Vector(300,0,40),77)
    for i=1,30 do C.Split({position=Vector(300+i%6*9,i%5*9-20,3),geometry={area=30,radius=5}},CurTime());tick(1/60);draw() end
    for _=1,360 do tick(1/60);draw() end
    check(D.Stats().crumbs==0 and D.Stats().carpets==1,"one break and what broke again: one carpet, not "..D.Stats().carpets)
    D.Clear()
    -- A carpet may go while its break still sheds: nothing is freed twice, nothing stays behind.
    D.Spawn(pane,hit(4),Vector(300,0,40),78)
    for _=1,400 do tick(1/60);draw();if D.Stats().carpets>0 and D.Stats().crumbs>0 then break end end
    check(D.Stats().carpets==1 and D.Stats().crumbs>0,"some lie, some fly");C.Retire(1)
    for _=1,360 do tick(1/60);draw() end
    check(D.Stats().crumbs==0 and D.Stats().carpets==0,"what still flew is gone with its carpet")
    D.Clear();for _,m in ipairs(meshes)do check(kept(m),"no mesh stays behind") end
    D.Spawn(pane,hit(3),Vector(300,0,40),99);tick(1/60);D.Clear()
    check(D.Stats().crumbs==0 and D.Stats().carpets==0,"cleanup takes them all")
    D.Shed(Vector(200,0,30),Vector(50,0,0),7);check(D.Stats().crumbs==28,"a bottle: "..D.Stats().crumbs)
    for _=1,200 do tick(1/60) end;check(D.Stats().crumbs==0 and D.Stats().carpets==1,"its crumbs lie");D.Clear()
    D.Shed(Vector(0/0,0,0),Vector(),7);D.Shed(Vector(),Vector(),0);check(D.Stats().crumbs==0,"malformed: nothing")
    -- Tempered glass: white at once, stands a moment, lets go from the hit outwards; each clump is a heap of dice when it lands.
    local state=F.New{outline={{-48,-32},{48,-32},{48,32},{-48,32}},thickness=1,strength=1,kind="tempered",piece_size=8,velocity_transfer=1}
    local clumps=F.Apply(state,{x=0,y=0,energy=8e6,seed=77,kind="blunt",speed=400,parts={{x=0,y=0,r=10}},dx=0,dy=0,dz=1})
    for _,f in ipairs(clumps)do f.velocity=Vector(unpack(f.velocity));f.spin=Vector(unpack(f.spin));f.field=NLGlass.Shape.Field(1,state.def.outline,state.impacts);f.drawn=.28 end
    D.Spawn(pane,clumps,Vector(300,0,40),200)
    check(D.Stats().creation_fragments==#clumps and D.Stats().waiting>#clumps/2,"most of it still stands: "..D.Stats().waiting.." of "..#clumps)
    check(draw()>0,"white from the first frame on")
    local bodies,fallen,most=0,0,0
    for i=1,150 do
        for _,b in pairs(api.bodies) do
            b.speed=math.min(400,(b.speed or 0)+600/60);b.dirty=true
            local z=b.position.z-b.speed/60 if z<=.3 then z=.3 b.speed=0 end
            b.position=Vector(b.position.x,b.position.y,z)
        end
        tick(1/60);draw();local s=D.Stats();bodies=math.max(bodies,s.live) most=math.max(most,s.crumbs)
        if i==4 then check(s.waiting>0 and s.live>0,"the middle has gone with the body, the rest stands") end
    end
    s=D.Stats()
    check(bodies>10 and s.live==0 and s.waiting==0,"no clump is left, each became dice: "..s.live.." of "..bodies)
    check(most>150 and most<=1100 and s.carpets>=1,"hundreds of dice: "..most)
    for _=1,360 do tick(1/60) end
    check(D.Stats().crumbs==0 and D.Stats().carpets==1,"one carpet")
    -- It leaves drifts: shapes that every break shares, so the next one builds none, and each a single draw.
    local drifts=0
    for k=1,7 do local s=D.Crumbs.shapes[k];check(s and s.hill.valid and (k==6 or s.strewn.valid and s.strewn.vertexCount<=4400),"three heaps of dice, two beds of splinters, a ring and a run, made once")end
    local list={} for _,c in ipairs(C.Carpets())do drifts=drifts+#c.drifts;for _,d in ipairs(c.drifts)do list[#list+1]=d end end
    check(drifts>=4 and drifts<=C.DRIFTS,"a pane leaves some heaps, not a hundred: "..drifts)
    for i,d in ipairs(list)do
        check(d.shown==d.full and d.full>0 and d.full<=1,"each has risen as far as glass came down there")
        for k=1,i-1 do check((d.x-list[k].x)^2+(d.y-list[k].y)^2>=17*17,"never two in one place")end
    end
    local writes=calls.matrixWrites;for _=1,5 do tick(1/60);draw()end;check(calls.matrixWrites==writes,"a heap that has risen is never touched again")
    D.Clear();check(draw()==0,"cleanup takes them, their shapes stay for the next break")
    -- A clump that comes down away from the wall runs out the way it flew, wherever that is; below the opening it is a heap.
    for _,q in ipairs({{70,Vector(200,60,0)},{-70,Vector(-200,-40,0)},{70,Vector()},{5,Vector(200,0,0)}}) do
        local b={hold=1,left=0,fresh=0,made=0,flushed=0,at=Vector(300,0,40),along=math.pi/2,parts={},rest={},area=900} -- a wall along y
        C.Dice({burst=b,geometry={area=300,radius=12},position=Vector(300+q[1],10,1),velocity=q[2],angles=Angle(0,0,0)},200)
        local d=b.carpet.drifts[1] local want=math.deg(math.atan2(q[2].y,q[2].x)) if q[2].x==0 then want=q[1]>0 and 0 or 180 end
        if math.abs(q[1])<26 then check(d.shape<=3 and d.ring~=nil,"a heap below the opening")
        else check(d.shape==7 and math.abs((d.angles.y-want+180)%360-180)<=18,"a run the way it flew: "..d.angles.y..", not "..want) end
    end
    D.Clear()
    -- A whole house in one blast: its windows share the drifts one would have, and dice are drawn one by one only near to.
    set("lifetime",0);set("budget",6000)
    for w=0,29 do
        local at=Vector(700+(w%6)*130,math.floor(w/6)*220,40)
        local s=F.New{outline={{-60,-40},{60,-40},{60,40},{-60,40}},thickness=1,strength=1,kind="tempered",piece_size=8,velocity_transfer=1}
        local list=F.Apply(s,{x=0,y=0,energy=8e6,seed=77+w,kind="blast",speed=300,dx=0,dy=0,dz=1})
        for _,f in ipairs(list)do f.velocity=Vector(unpack(f.velocity));f.spin=Vector(unpack(f.spin));f.field=NLGlass.Shape.Field(1,s.def.outline,s.impacts);f.drawn=.28 end
        D.Spawn({origin=at,angles=Angle(0,90,90),material="nlglass/clear"},list,at,300+w)
        for _=1,2 do tick(1/60) end
    end
    for _=1,420 do
        for _,b in pairs(api.bodies) do
            b.speed=math.min(400,(b.speed or 0)+600/60);b.dirty=true
            local z=b.position.z-b.speed/60 if z<=.3 then z=.3 b.speed=0 end
            b.position=Vector(b.position.x,b.position.y,z)
        end
        tick(1/60)
    end
    drifts=0 for _,c in ipairs(C.Carpets())do drifts=drifts+#c.drifts;check(#c.drifts>=4,"each window has some: "..#c.drifts)end
    check(#C.Carpets()>=25 and drifts<=150,"thirty windows do not lay thirty times what one does: "..drifts.." in "..#C.Carpets())
    local lines=draw() local parts=0 for _,c in ipairs(C.Carpets())do parts=parts+#c.parts end
    check(lines<=parts+drifts+D.Stats().live,"from afar a drift is one draw: "..lines.." for "..drifts.." and "..parts.." of crumbs")
    set("lifetime",30);set("budget",2000);D.Clear()
    -- Nothing below to lie on, or none wanted, or far away: every piece is a body, as before.
    local function all(why) local l=hit(5);D.Spawn(pane,l,pane.origin,5);check(D.Stats().creation_fragments==#l and D.Stats().crumbs==0,why);D.Clear() end
    pane.origin=Vector(300,0,-900);all("over a drop");pane.origin=Vector(300,0,40)
    set("crumbs_",0);all("switched off");set("crumbs_",1)
    pane.origin=Vector(3000,0,40);all("far away");pane.origin=Vector(300,0,40)
    -- For a while after a map starts the engine answers no trace at all (its newer builds).
    local answer=util.TraceLine;util.TraceLine=function()end;all("while the engine answers no trace");util.TraceLine=answer
    for _,m in ipairs(meshes)do check(kept(m),"no mesh is left but the shapes that all chips and all drifts share") end
    D.Shutdown();print("crumbs OK");return
end
if arg[3]=="falls" then
    -- What falls breaks once, into four at most, and not all of a window in one second; what is struck breaks as often as one likes.
    local D=setup("interaction");set("budget",2000);set("lifetime",0)
    api.ReadSounds=function()return {}end;api.SetSounds=function()return true end;api.CanSplit=function()return true end
    local most=0
    api.Split=function(id,_,maximum)
        most=math.max(most,maximum)
        local parent=api.bodies[id];api.bodies[id]=nil;local out={}
        for i=1,maximum do
            api.next=api.next+1;local pos=parent.position+Vector(i*9,0,0)
            api.bodies[api.next]={position=pos,angles=parent.angles,asleep=false,dirty=true}
            out[#out+1]={id=api.next,poly={{-3,-3},{3,-3},{3,3},{-3,3}},thickness=.3,position={pos.x,pos.y,pos.z},angles={0,0,0},velocity={0,0,0},spin={0,0,0}}
        end
        return out
    end
    local function shards(n,half) local list=fragments(n);for _,f in ipairs(list)do f.poly={{-half,-half},{half,-half},{half,half},{-half,half}}end;return list end
    local function hit(cause) local ids={};for id in pairs(api.bodies)do ids[#ids+1]=id end;table.sort(ids)
        api.damage={};for i,id in ipairs(ids)do if i<=60 then api.damage[i]={id,900000,cause}end end;for _=1,70 do tick(.001)end end
    D.Spawn(frame,shards(60,8));for _=1,12 do tick()end;check(D.Count()==60,"a window's worth")
    hit(8);local after=D.Count()
    check(D.Stats().splits_fall==D.FALL_SPLITS and most==4 and after==60+D.FALL_SPLITS*3,"two dozen break where they land, into four: "..after)
    clock=clock+2;hit(8);check(D.Count()>after and D.Count()<=after+D.FALL_SPLITS*3,"what has not broken yet may, a second later: "..D.Count())
    for _=1,3 do clock=clock+2;hit(8)end;local settled=D.Count()
    clock=clock+2;hit(8);clock=clock+2;hit(8);check(D.Count()==settled and settled<=60*4,"and then nothing breaks by falling any more: "..settled)
    most=0;hit(1);check(D.Count()>settled and most==6,"a bullet breaks them still")
    D.Clear();D.Spawn(frame,shards(6,1.6));for _=1,6 do tick()end;clock=clock+2;hit(8);check(D.Count()==6,"a splinter does not break by falling")
    D.Shutdown();print("falls OK");return
end
if arg[3]=="grains" then
    local function sum(t) local n=0 for _,v in pairs(t) do n=n+v end return n end
    -- Where the native world has grains, the finest glass is theirs: handed over once, never worked out or drawn here.
    local function with()
        local D=setup("interaction")
        api.grains,api.shed,api.sheets={},{},{}
        function api.GrainOpen() api.opened=(api.opened or 0)+1 return true end
        function api.GrainAdd(t,n) check(not api.running and n>0 and n<=2048,"handed over between steps")
            for k=1,n*11 do check(t[k]==t[k] and math.abs(t[k])<1e5,"numbers") end api.grains[#api.grains+1]=n return true end
        function api.GrainView(eye,life,most,give) check(not api.running,"between steps") api.view={eye,life,most,give} return true end
        function api.ReadGrains() check(not api.running,"between steps") local e=api.events api.events=nil return api.busy or false,e or false,api.lying or sum(api.grains),api.carried end
        function api.Shed(id,n,apart) check(api.bodies[id] and n>=1 and n<=256 and apart<400,"a body sheds") api.shed[id]=n return true end
        function api.SetCollisionFlags(f) api.flags=f return true end
        set("budget",2000);set("lifetime",30);set("crumbs_",1);D.Prepare();for _=1,4 do tick(1/60) end
        check(D.Grains.on and api.opened==1 and D.Stats().grains,"opened once, when the world is there")
        return D
    end
    local F
    local pane={origin=Vector(300,0,40),angles=Angle(0,90,90),material="nlglass/clear"}
    local function broken(kind,D)
        F=NLGlass.Fracture
        local state=F.New{outline={{-48,-32},{48,-32},{48,32},{-48,32}},thickness=1,strength=1,kind=kind,piece_size=8,velocity_transfer=1}
        local list=F.Apply(state,{x=3,y=-6,energy=9e6,seed=177,kind="blunt",speed=400,dx=0,dy=0,dz=1,parts={{x=3,y=-6,r=8}}})
        local sheet=kind=="tempered" and {outline=state.def.outline,polys=list} or nil
        for i,f in ipairs(list) do f.velocity=Vector(unpack(f.velocity));f.spin=Vector(unpack(f.spin));f.sheet,f.place=sheet,i end
        D.Spawn(pane,list,Vector(300,0,40),1)
        return list
    end
    -- Window glass: what is smaller than two square units, and the spray where it was struck, are grains; each shard sheds its own.
    local D=with();local list=broken("annealed",D);local small=0 for _,f in ipairs(list) do if f.area<2 then small=small+1 end end
    for _=1,12 do tick(1/60);draw() end
    check(small>3 and D.Count()==#list-small and D.Stats().crumbs==0 and D.Stats().carpets==0,"the smallest pieces are grains, and nothing of them is kept here")
    check(sum(api.grains)>small+40 and sum(api.shed)>100,"a spray where it was struck, and splinters from the edges: "..sum(api.grains).." and "..sum(api.shed))
    check(api.view[2]==30 and api.view[3]==22000 and api.view[4]==1,"how long they lie, how many, how readily they give way")
    check(#api.sheets==0,"window glass is no sheet")
    -- When all of it lies nothing asks any more.
    for _,b in pairs(api.bodies) do b.asleep,b.dirty=true,true end
    for _=1,200 do tick(1/60);draw() end
    local steps,views,told=0,api.view,0 local begin=api.BeginStep api.BeginStep=function(dt,...) steps,told=steps+1,told+dt return begin(dt,...) end
    for _=1,150 do tick(1/60);draw() end check(steps<=1,"a floor of glass that lies costs no step: "..steps)
    told=0 for _=1,600 do tick(1/60) end check(steps>=3 and steps<=6,"but for one every few seconds, by which it grows old: "..steps)
    check(told>=6 and told<=13,"and that step is told how long they lay, not one frame: "..told.." of ten seconds")
    -- Something stirs them: another step is wanted, for as long as they say so.
    api.busy=true;D.Ray(Vector(0,0,10),Vector(300,0,0),10,0);for _=1,6 do tick(1/60) end check(steps>=2,"and wakes with them")
    api.busy=false api.lying=0 D.Clear() for _=1,10 do tick(1/60) end steps=0 for _=1,600 do tick(1/60) end check(steps==0 and not D.Grains.Lies(),"nothing lies there, nothing is asked: "..steps);D.Shutdown()
    -- Tempered glass: all of it is the native world's, told once and between two steps; here is not one piece of it.
    D=with();local heard={} for _,n in ipairs({"Kick","Plough","Spray"}) do NLGlass.Sounds[n]=function(...) heard[n]=heard[n] or {} table.insert(heard[n],{...}) end end
    function api.Sheet(outline,o,a,blow,more) check(not api.running,"between steps") api.sheets[#api.sheets+1]={outline,o,a,blow,more} api.busy=true return true end
    api.sheets={} F=NLGlass.Fracture
    local def={outline={{-60,-66},{60,-66},{60,66},{-60,66}},thickness=1,strength=1,kind="tempered",piece_size=8,velocity_transfer=1}
    local r={frame={origin=Vector(300,0,66),angles=Angle(0,90,90),material="nlglass/bronze"},state=F.New(def)}
    local impact={x=3,y=-6,energy=9e6,seed=177,kind="blunt",speed=400,dx=0,dy=0,dz=1,parts={{x=3,y=-6,r=8},{x=3,y=20,r=5}}}
    local web local all,_,broke=F.Apply(r.state,impact,false,false,function() web=D.Sheet(r,impact) return web end)
    check(web and web>.02 and web<.05 and broke and r.state.all and #r.state.cells==0,"the clear pane is seen for two pictures more: "..tostring(web))
    check(#all==1 and all[1].area==120*132 and #api.sheets==0,"one piece for whoever asks how much came down")
    for _=1,3 do tick(1/60);draw() end check(#api.sheets==1 and D.Count()==0 and sum(api.shed)==0,"told once, and nothing of it is kept here")
    check(rawget(_G,"rested")==nil,"no name of ours among everybody's")
    local taken=0 for _=1,60 do if D.Sheet(r,impact) then taken=taken+1 end end
    check(taken<=47 and taken>=40,"two rockets into a street: no more than the native world hangs at a time, the others are worked out here: "..taken)
    for _=1,3 do tick(1/60) end check(#api.sheets==taken+1,"none is told that would be refused") for _=1,330 do tick(1/60) end check(D.Sheet(r,impact),"a few seconds later there is room again")
    for _=1,3 do tick(1/60) end api.sheets={api.sheets[1]}
    local h=api.sheets[1] check(#h[1]==8 and h[1][1]==-60 and h[2]==r.frame.origin and h[3]==r.frame.angles,"where it stands")
    check(#h[4]==13 and h[4][1]==3 and h[4][5]==1 and h[4][6]==400 and h[4][7]==0 and h[4][10]==8 and h[4][13]==5,"what struck it")
    check(h[5][1]==1 and h[5][2]>.1 and h[5][3]==2 and h[5][4]==9900 and h[5][5]==177,"how thick, which tint, how many dice: "..h[5][4])
    check(sum(api.grains)>60,"a spray where it was struck: "..sum(api.grains))
    convars.rtx_glass_crumbs.value=0 check(D.Sheet(r,impact)==nil,"without crumbs it is worked out here") convars.rtx_glass_crumbs.value=1
    api.busy=false
    -- What is heard: a foot at most four times a second, a crate by its dice a second.
    api.events={{1,{0,0,0},40,85,7},{1,{0,0,0},40,85,7},{3,{0,0,0},60,0,0},{3,{0,0,0},3,0,0}} api.busy=true
    for _=1,3 do tick(1/60) end check(#heard.Kick==1 and #heard.Spray==1,"one kick for one foot, a spray that one can hear")
    api.busy=false api.lying=0 D.Clear();for _=1,3 do tick(1/60) end check(D.Count()==0 and not D.Grains.Lies(),"cleared") api.lying=nil
    -- Whoever walks near is told of by the soles, and not at all when nothing is to give way.
    api.busy=false;list=broken("annealed",D)
    local walker=setmetatable({valid=true},{__index={IsPlayer=function() return true end,IsNPC=function() return false end,Alive=function() return true end,GetMoveType=function() return 2 end,OnGround=function() return true end,EntIndex=function() return 1 end,
        IsWorld=function() return false end,GetClass=function() return "player" end,WorldSpaceAABB=function() return Vector(280,-16,0),Vector(312,16,72) end,GetVelocity=function() return setmetatable({x=100,y=0,z=0,
        Length2D=function() return 100 end,Length2DSqr=function() return 1e4 end,Angle=function() return Angle() end},{__index=getmetatable(Vector())}) end,GetPos=function() return Vector(296,0,0) end,
        GetAngles=function() return Angle() end,GetModel=function() return "m" end,LookupBone=function() end,GetPhysicsObjectCount=function() return 0 end,GetPhysicsObject=function() end}})
    player={GetAll=function() return {walker} end} ents.FindInBox=function() return {} end
    api.ReadRegions=function() return {{{200,-100,-50},{400,100,100}}} end MOVETYPE_NOCLIP,MOVETYPE_OBSERVER=8,10
    for _=1,20 do tick(1/60) end
    local soles=0 for _,row in ipairs(api.scene or {}) do if row[8]==16 then soles=soles+1 check(row[4].x<8 and math.abs(row[2].z)<12,"a sole on the floor") end end
    check(soles==2 and api.flags==19,"two soles, and no hull: "..soles.." flags "..tostring(api.flags))
    -- Only grains lie there, all asleep, for half a minute: whoever comes then is noticed at once.
    D.Clear() player={GetAll=function() return {} end} api.lying=500 api.busy=true D.Shed(Vector(300,0,10),Vector(),6) for _=1,3 do tick(1/60) end api.busy=false
    local polls,read=0,api.ReadPoses api.ReadPoses=function(...) polls=polls+1 return read(...) end
    for _=1,1800 do tick(1/60) end check(polls>150 and polls<=400,"dice at rest are looked at ten times a second, not in every frame: "..polls.." in half a minute")
    -- Some of them lie on a lift (ADR 0579): it is seen to move in the same frame. A module of before this knows of none.
    check(not D.Scene.carries,"a module that tells nothing of things") api.carried=40 for _=1,20 do tick(1/60) end check(D.Scene.carries and D.Grains.carried==40,"this one does")
    local at,trace,find=Vector(300,0,0),util.TraceLine,ents.FindInBox math.NormalizeAngle=math.NormalizeAngle or function(a) return a end
    util.TraceLine=function(t) return {Hit=true,HitNormal=Vector(0,0,1),HitPos=Vector(t.start.x,t.start.y,at.z+4)} end
    local lift=setmetatable({valid=true},{__index={IsPlayer=function() return false end,IsNPC=function() return false end,IsWorld=function() return false end,EntIndex=function() return 77 end,GetClass=function() return "func_movelinear" end,
        GetModel=function() return "*7" end,GetSolid=function() return 1 end,GetPhysicsObjectCount=function() return 0 end,GetPhysicsObject=function() end,GetPos=function() return at end,GetAngles=function() return angle_zero end,GetVelocity=function() return Vector() end,
        WorldSpaceAABB=function() return at-Vector(40,40,4),at+Vector(40,40,4) end,OBBMins=function() return Vector(-40,-40,-4) end,OBBMaxs=function() return Vector(40,40,4) end}})
    ents.FindInBox=function() return {lift} end for _=1,40 do tick(1/60) end check(api.scene and #api.scene==1 and api.scene[1][9],"the lift is told, and bears")
    polls=0 for _=1,12 do tick(1/60) end check(polls<=4,"it stands: "..polls) polls=0 for i=1,12 do at=Vector(300,0,i) tick(1/60) end check(polls>=11 and api.scene[1][2].z==12,"it moves: "..polls.." at "..api.scene[1][2].z)
    at=Vector(300,0,9000) for _=1,20 do tick(1/60) end polls=0 for i=1,12 do at=Vector(300,0,9000+i) tick(1/60) end check(polls<=4 and next(D.Scene.places)==nil,"out of sight nobody waits for it: "..polls)
    lift.valid=false ents.FindInBox,util.TraceLine,api.carried=find,trace,nil for _=1,20 do tick(1/60) end check(next(D.Scene.things)==nil,"and when it is gone that is told")
    api.scene=nil player={GetAll=function() return {walker} end}
    for _=1,12 do tick(1/60) end soles=0 for _,row in ipairs(api.scene or {}) do if row[8]==16 then soles=soles+1 end end
    check(D.Count()==0 and D.Grains.Lies() and soles==2,"feet that come later find them within a fifth of a second: "..soles) api.lying=nil
    convars.rtx_glass_give.value=0 for _=1,20 do tick(1/60) end soles=0 for _,row in ipairs(api.scene or {}) do if row[8]==16 then soles=soles+1 end end
    check(soles==0 and api.flags==3 and api.view[4]==0,"switched off, nothing gives way") D.Shutdown()
    -- The native world gives up in the middle of a game: from then on the crumbs of before stand in.
    D=with() for _=1,3 do tick(1/60) end api.busy=true local poll=api.PollStep api.PollStep=function() return nil,"a stop for the test" end
    D.Shed(Vector(300,0,10),Vector(),6) for _=1,4 do tick(1/60) end api.PollStep=poll
    check(D.Backend()~="jolt" and not D.Grains.on and D.Sheet(r,impact)==nil,"given up: "..D.Backend())
    D.Shed(Vector(300,0,10),Vector(),6) for _=1,2 do tick(1/60) end check(D.Stats().crumbs>5,"crumbs fall here again: "..D.Stats().crumbs) D.Shutdown()
    -- An older module or renderer: the crumbs of before stand in.
    D=setup("jolt");D.Prepare();for _=1,4 do tick(1/60) end check(not D.Grains.on and D.Stats().grains==false,"without grains")
    D.Shutdown();print("grains OK");return
end
if arg[3]=="hanging" then
    -- What lay beside a shard that went lets go a little later: until then it hangs where it was, nothing is worked out behind
    -- the eye, and a blast brings all of it down at once.
    local D=setup("jolt");set("budget",8000);set("lifetime",0);D.Prepare();for _=1,4 do tick(1/60) end
    camera={origin=Vector(0,0,40),angles=Angle(),fov=90,aspect=16/9};draw()
    local function shower() -- ten windows, a third of the pieces a while later
        for i=1,10 do
            local list=fragments(30) for k,f in ipairs(list) do f.delay=k%3==0 and .3+k*.01 or nil end
            D.Spawn({origin=Vector(300,(i-5)*110,40),angles=Angle(90,0,0),material="nlglass/clear"},list,Vector(300,(i-5)*110,40),i)
        end
    end
    shower();for _=1,6 do tick(1/60);draw() end
    local held=D.Stats().waiting check(held>=60 and held<=100,"a third of them waits: "..held)
    camera.angles:SetUnpacked(0,180,0);draw();check(D.Stats().preview_draws==0,"nothing drawn behind one's back");camera.angles:SetUnpacked(0,0,0)
    for _=1,60 do tick(1/60);draw() end
    check(D.Stats().waiting==0 and D.Stats().preview_draws==0 and D.Stats().creation_pending==0 and D.Stats().fragments>=290,"within a second all of them are bodies: "..D.Stats().fragments)
    shower();for _=1,3 do tick(1/60);draw() end;local waiting=D.Stats().waiting
    D.Impulse(Vector(290,0,40),2000,300);for _=1,30 do tick(1/60);draw() end
    check(waiting>=60 and D.Stats().waiting==0,"a blast brings the rest down: "..waiting.." to "..D.Stats().waiting)
    D.Shutdown();print("hanging OK");return
end
if arg[3]=="r9_sounds" then
    setup("jolt")
    local S=NLGlass.Sounds
    local emitted=0;sound={Play=function()emitted=emitted+1 end};EyePos=function()return Vector()end
    local queue={};local mock={ReadSounds=function()local q=queue;queue={};return q end}
    local function event(id,x)return {id,{x or 0,0,0},300,.1,1}end
    for i=1,128 do queue[i]=event(i)end
    S.Drain(mock);check(emitted==2 and S.limited==126,"at most two sounds in one frame")
    for i=1,10 do mockFrame=mockFrame+1;queue={event(i+200),event(i+300),event(i+400),event(i+500)};S.Drain(mock)end
    check(emitted==10,"at most token-bucket burst 10 without elapsed time")
    clock=clock+1;mockFrame=mockFrame+1;queue={event(999)};S.Drain(mock)
    mockFrame=mockFrame+1;queue={event(999)};S.Drain(mock);check(emitted==11,"one piece cannot chatter on adjacent frames")
    queue={event(1000,2000)};S.Drain(mock);check(emitted==11 and S.culled==1,"far sounds are culled")
    S.setting.value=0;queue={event(1001)};S.Drain(mock);check(emitted==11,"sound switch silences native events")
    -- The package's clips first; what it does not have yet is the game's; what it keeps silent stays silent.
    S.setting.value=1;local asked,answer={},nil
    NLSounds={Has=function(name)return name=="glass.settle"end,Play=function(name,at,strength,pitch,volume,dice)
        asked[#asked+1]=name;check(strength>=0 and strength<=1 and pitch>20 and pitch<250 and volume<=1,"in the clips' own terms");return answer,answer and "" or S.why end}
    answer=1.5;check(S.Play("crack",Vector(),.5) and emitted==11 and asked[1]=="glass.crack","ours, once")
    answer=nil;S.why="busy";check(not S.Play("crack",Vector(),.5) and emitted==11,"over the limit is silence")
    S.why="none";check(S.Play("crack",Vector(),.5) and emitted==12,"no clip yet: the game's")
    check(not S.Play("body",Vector(),.5) and emitted==12,"and where the game has none either, nothing")
    -- Feet: a stride on glass crunches, one beside it does not; standing still never does.
    NLSounds=nil;local walker={valid=true,at=Vector(),v=Vector(200,0,0),Alive=function()return true end,OnGround=function()return true end,EntIndex=function()return 3 end}
    walker.GetPos=function()return Vector(walker.at.x,walker.at.y,walker.at.z)end;walker.GetVelocity=function()return walker.v end
    walkers={walker};local onGlass=true;emitted=0
    for _=1,60 do clock=clock+.05;walker.at.x=walker.at.x+10;S.Walk(function()return onGlass end)end
    check(emitted>=7 and emitted<=10,"a step about every 62 units: "..emitted)
    onGlass=false;emitted=0;for _=1,60 do clock=clock+.05;walker.at.x=walker.at.x+10;S.Walk(function()return onGlass end)end
    check(emitted==0,"no glass, no crunch");onGlass=true;walker.v=Vector();for _=1,60 do clock=clock+.05;S.Walk(function()return onGlass end)end
    check(emitted==0,"nobody crunches standing still");walkers=nil
    -- Many panes in one moment do not all sound.
    emitted=0;local def={kind="annealed",outline={{-50,-50},{50,-50},{50,50},{-50,50}}}
    for i=1,20 do S.Break({{poly=def.outline}},Vector(),{seed=i,kind="blunt",energy=1e6},def,false)end
    check(emitted==4,"four breaks in a tenth of a second: "..emitted)
    S.Clear();check(S.played==0 and next(S.last)==nil,"cleanup resets rate state and counters")
    NLGlassDebris.Shutdown();print("R9 sounds OK");return
end
if arg[3]=="collision_settings" then
    local D=setup("interaction")
    check(GetConVar("rtx_glass_debris_collide_with"):GetInt()==3,"objects and ragdolls default on; living off")
    set("interact",0);set("collide",0);set("collide_with",9);set("collision_version",0)
    include("nlglass/debris_settings.lua")
    check(GetConVar("rtx_glass_debris_collide"):GetInt()==1 and GetConVar("rtx_glass_debris_collision_version"):GetInt()==1,"old piece switch retires once")
    check(GetConVar("rtx_glass_debris_interact"):GetInt()==0 and GetConVar("rtx_glass_debris_collide_with"):GetInt()==9,"migration preserves explicit new mask and master off")
    set("collide_with",12);include("nlglass/debris_settings.lua")
    check(GetConVar("rtx_glass_debris_collide_with"):GetInt()==12,"reload preserves later choices")
    D.Spawn(frame,fragments(1));for _=1,5 do tick()end
    check(api.collide==true,"map and piece collisions always enabled")
    D.Shutdown();print("interaction manager collision_settings OK");return
end
if arg[3] and arg[3]:match("^interaction_") then
    local function big(n)
        local t=fragments(n)
        for _,f in ipairs(t)do f.poly={{-16,-16},{16,-16},{16,16},{-16,16}} end
        return t
    end
    local D=setup("interaction");set("budget",8);set("lifetime",0);D.Spawn(frame,big(4))
    for _=1,6 do tick()end
    check(D.Stats().interaction and D.Stats().interaction_available,"new module enables the local default")
    if arg[3]=="interaction_manager" then
        api.damage={{1,180000,1},{2,180000,2},{3,180000,4},{4,180000,8}}
        tick();check(api.splits==1 and D.Count()==5 and D.Stats().damage_pending==3,"one replacement per frame under burst damage")
        for _=1,5 do tick()end
        local s=D.Stats()
        check(api.splits==4 and D.Count()==8 and s.damage_pending==0,"bounded queue eventually services all original parents")
        check(s.splits_bullet==1 and s.splits_blast==1 and s.splits_body==1 and s.splits_fall==1,"all damage causes reach render replacements")
        check(not api.bodies[1] and not api.bodies[4],"removed parent ids never alias descendants")
        draw();D.Clear();check(D.Count()==0 and not next(api.bodies),"cleanup removes adopted native children and their render meshes")
    elseif arg[3]=="interaction_budget" then
        D.Clear();set("budget",3);D.Spawn(frame,big(3));for _=1,3 do tick()end
        local oldestID=api.next-2;local retained=api.next-1;local target=api.next
        api.damage={{target,180000,1}};tick()
        check(D.Count()==3 and not api.bodies[oldestID] and api.bodies[retained],"follow-up split keeps the budget and evicts the oldest first")
        local before=D.Count();api.refuseSplit=true;api.damage={{retained,180000,1}};tick()
        check(D.Count()==before and api.bodies[retained],"a minimum-size refusal cannot evict other glass")
        D.Clear();D.Spawn(frame,big(3));for _=1,3 do tick()end
        oldestID=api.next-2;retained=api.next;local nextOldest=api.next-1
        api.refuseSplit=false;api.damage={{oldestID,180000,1}};local splitBefore=api.splits;tick()
        check(D.Count()==3 and api.splits==splitBefore+1 and not api.bodies[nextOldest] and api.bodies[retained],
            "the oldest damaged parent is replaced, evicting the oldest remaining piece")
        set("budget",1);tick();local id=next(api.bodies);api.refuseSplit=false;api.damage={{id,180000,1}};tick()
        check(D.Count()==1 and api.bodies[id],"a one-piece budget still permits motion without deleting a struck piece")
    elseif arg[3]=="interaction_lifetime" then
        D.Clear();set("budget",8);set("lifetime",5);D.Spawn(frame,big(1));for _=1,3 do tick()end
        local parent=api.next
        tick(2);D.Spawn(frame,big(1));tick();local newer=api.next
        api.damage={{parent,180000,1}};tick();check(D.Count()==3,"split produces two descendants beside newer ordinary glass")
        tick(3.05);check(D.Count()==1 and api.bodies[newer],"descendants expire at their original parent's deadline despite newer insertion order")
        D.Clear();set("lifetime",5);D.Spawn(frame,big(1));for _=1,3 do tick()end
        parent=api.next;tick(2);api.damage={{parent,180000,1}};tick()
        set("lifetime",8);tick(3.1);check(D.Count()==2,"lengthening lifetime rebuilds descendant deadlines")
        tick(3.1);check(D.Count()==0,"extended original deadline eventually expires both descendants")
    elseif arg[3]=="interaction_off" then
        api.delayStep=1;tick();D.Ray(Vector(-10,0,20),Vector(100,0,20),15)
        local before=api.rays or 0
        set("interact",0);tick();tick();tick()
        check(not api.interaction and (api.rays or 0)==before and D.Stats().ray_pending==0,"off waits for a worker boundary and discards queued interaction")
        local captures=api.captures or 0
        D.Impulse(Vector(10,10,20),64,400);for _=1,4 do tick()end
        check(api.impulses==1 and (api.captures or 0)==captures,"off preserves G1 blast pushes without Source capture")
        set("interact",1);for _=1,4 do tick()end;check(api.interaction,"per-player setting can re-enable interaction")
    elseif arg[3]=="interaction_rays" then
        for _=1,40 do D.Ray(Vector(-10,0,20),Vector(100,0,20),15)end
        check(D.Stats().ray_pending==32 and D.Stats().rays_dropped==8,"client ray queue bound retains newest messages")
        tick();check(api.rays==8 and D.Stats().ray_pending==24,"at most eight raycasts per frame")
        tick(1);check(api.rays==8,"expired cosmetic rays are discarded")
        D.Ray(Vector(0/0,0,0),Vector(),15);D.Ray(Vector(),Vector(),-1)
        check(D.Stats().ray_pending<=16,"malformed input never grows the ray queue")
        for _=1,4 do tick()end
        D.Ray(Vector(-10,0,20),Vector(100,0,20),25,6);tick()
        check(api.melees==1,"server melee volume uses the native bounded cast")
        local before=D.Stats().ray_pending
        D.Ray(Vector(),Vector(300,0,0),25,6);D.Ray(Vector(),Vector(50,0,0),25,17)
        check(D.Stats().ray_pending==before,"malformed melee distance/radius refused before queuing")
    elseif arg[3]=="interaction_qa" then
        local receivers, commands, timers = {}, {}, {}
        local text, at = "slab", Vector(50,50,10)
        net={Receive=function(name,fn)receivers[name]=fn end,ReadString=function()return text end,
            ReadVector=function()return at end,ReadAngle=function()return Angle()end,ReadFloat=function()return .1 end}
        timer={Simple=function(_,fn)timers[#timers+1]=fn end}
        concommand={Add=function(name,fn)commands[name]=fn end}
        dofile("tools/qa/nlglass_qa/lua/autorun/nlglass_qa.lua")
        set("collide_with",10);set("interact",0);set("lifetime",12)
        text="r8_defaults";receivers.nlglass_qa_fixture()
        check(GetConVar("rtx_glass_debris_collide_with"):GetInt()==3 and GetConVar("rtx_glass_debris_interact"):GetInt()==1,"R8 QA stages the default collision mask")
        text="r8_players";receivers.nlglass_qa_fixture()
        check(GetConVar("rtx_glass_debris_collide_with"):GetInt()==7,"R8 QA enables only players in addition to the defaults")
        text="r8_restore";receivers.nlglass_qa_fixture()
        check(GetConVar("rtx_glass_debris_collide_with"):GetInt()==10 and GetConVar("rtx_glass_debris_interact"):GetInt()==0 and
            GetConVar("rtx_glass_debris_lifetime"):GetInt()==12,"R8 QA restores all original client values")
        set("interact",1);text="slab"
        receivers.nlglass_qa_fixture();check(D.Count()==1,"QA fixture goes through the real public Spawn/Clear path")
        for _=1,3 do tick()end
        text="qa_probe";receivers.nlglass_qa_view()
        for _,fn in ipairs(timers)do fn()end
        check(commands.nl_shot_taken~=nil,"QA screenshot reply remains registered")
        D.Clear();local f=big(1);f[1].minimum_size=16;D.Spawn(frame,f)
        tick();check(api.bodies[api.next].minimum==16,"API minimum-size metadata reaches the native Spawn boundary")
    else error("unknown manager interaction case") end
    D.Shutdown();print("interaction manager "..arg[3].." OK ("..checks.." assertions)");return
end
local D=setup("jolt")
set("budget",3);D.Spawn(frame,fragments(3));check(D.Count()==3 and D.Stats().pending==3,"pending import queues bounded pieces")
tick();tick();tick()
check(D.Backend()=="jolt" and api.models==1 and api.props==2 and D.Stats().skipped_models==1,"unique solid prop collision and missing-model skip")
check(draw()==6,"moving pieces use individual meshes: the glass and its broken edge")
check(meshes[1].vertexCount==8 and meshes[2].vertexCount==16+16,"one face of a quad; its four walls and the flakes along them; all as quads: "..meshes[1].vertexCount)
settle();check(D.Stats().merged==3 and D.Stats().batches==1 and draw()==2,"settled area draws one merged mesh of glass and one of edges")
local rebuilds=D.Stats().rebuilds;tick(.2);check(D.Stats().rebuilds==rebuilds,"unchanged area never rebuilt")
D.Impulse(Vector(10,10,20),32,100);check(draw()==6,"impulse invalidates affected static chunk immediately")
tick();check(api.impulses==1 and D.Stats().sleeping==0,"queued native wake reaches manager")
set("budget",2);tick();check(D.Count()==2 and api.bodies[1]==nil,"budget drops oldest first")
settle();D.Spawn(frame,fragments(1));tick();check(D.Count()==2 and api.bodies[2]==nil,"spawning evicts oldest and invalidates batch")
set("budget",8);D.Spawn(frame,fragments(6));tick();check(D.Count()==8 and reads==1 and api.imports==1,"increasing budget never reimports map")
set("lifetime",0);tick(500);check(D.Count()==8,"zero lifetime lasts until cleanup")
D.Clear();check(D.Count()==0 and api.clears==1,"Clear removes native bodies and merged geometry")
for _,m in ipairs(meshes)do check(not m.valid,"Clear frees every owned mesh") end
set("lifetime",2);D.Spawn(frame,fragments(1));settle();tick(.9)
check(D.Count()==1 and D.Stats().merged==0,"last second unmerges for transform shrink")
draw();check(lastScale>0 and lastScale<1,"expiry shrinks transform with opaque material")
tick(1);check(D.Count()==0,"expiry removes piece")
set("lifetime",0);D.Spawn(frame,fragments(4));tick();api.failStep=true;tick()
check(D.Backend()=="vphysics" and D.Count()==4 and logCount==1,"runtime failure migrates live pieces to fallback")
events.PreCleanupMap();check(D.Count()==0,"cleanup clears manager")

D=setup("missing");set("budget",200);D.Spawn(frame,fragments(100))
check(D.Backend()=="vphysics" and D.Count()==64 and logCount==1,"missing module selects 64-piece Source fallback")
for _,e in ipairs(entities)do if e.valid then check(e.group==COLLISION_GROUP_WORLD,"fallback never collides with gameplay bodies") end end
settle();check(D.Stats().merged==64,"fallback sleeping pieces also batch")
D.Impulse(Vector(10,10,20),32,100);check(draw()==128,"fallback impulse invalidates batching")
for _,e in ipairs(entities)do if e.valid then check(e.physics.impulses==1,"fallback explosion wakes and pushes") end end
set("budget",2);tick();check(D.Count()==2,"fallback respects smaller player budget")
D.Spawn(frame,fragments(10));check(D.Count()==2 and logCount==1,"failure logs once per map")
events.PreCleanupMap();check(D.Count()==0,"fallback Clear removes client props")
for _,e in ipairs(entities)do check(not e.valid,"no fallback entity leaked") end

D=setup("badmap");D.Spawn(frame,fragments(3));tick();tick();D.Spawn(frame,fragments(1))
check(D.Backend()=="vphysics" and reads==1 and logCount==1,"failed map imports once and falls back")
for _,which in ipairs({"large","legacy","short","legacy_large"}) do
    D=setup(which);D.Prepare();tick();tick();tick()
    check(reads==1 and closes==1,"BSP closes after success or refusal")
    if which=="large" or which=="legacy" then
        check(D.Backend()=="jolt" and api.imports==1 and logCount==0,"large map and small mixed-version imports use Jolt")
    else
        local reason=which=="short" and "short BSP collision read" or "restart the game"
        check(D.Backend()=="vphysics" and logCount==1 and lastNotice:find(reason,1,true),"fallback retains its reason")
        include("nlglass/world.lua").Fail("second failure\nstack detail")
        check(logCount==1,"a Lua refresh on this map shares its fallback notice")
        game.GetMap=function()return "gm_next_fixture" end
        include("nlglass/world.lua").Fail("new reason\nstack detail")
        check(logCount==2 and lastNotice:find("new reason",1,true),"a new map gets its own single-line reason")
    end
end
D=setup("none");D.Spawn(frame,fragments(3));tick();check(D.Backend()=="none" and D.Count()==0,"no physics backend creates no pieces")
D=setup("jolt");set("budget",0);D.Spawn(frame,fragments(3));check(D.Count()==0 and reads==0,"budget zero avoids native startup")
set("budget",3)
D.Spawn(frame,{{poly={{0,0},{1,0},{2,0}},thickness=1},{poly={{0,0},{1,0},{1,1}},thickness=0/0}})
check(D.Count()==0,"degenerate and nonfinite polygons refused")
D.Spawn({origin=Vector(0/0,0,0),angles=Angle()},fragments(1));check(D.Count()==0,"nonfinite frame refused")
D.Shutdown()

D=setup("refusedmodel");D.Prepare();tick();tick();tick()
check(D.Backend()=="jolt" and D.Stats().skipped_models==2 and api.props==0 and logCount==0,
    "refused prop model is counted without failing the imported world")
D.Shutdown()

D=setup("jolt");set("budget",600);set("lifetime",0)
D.Spawn(frame,fragments(2));tick();tick();tick();settle()
local oldBatch=meshes[#meshes]
local revision=D.Stats().rebuilds
api.poisonUnchanged=true;tick()
check(D.Stats().pose_updates==0 and D.Stats().merged==2 and draw()==2,
    "unchanged pose rows are ignored and fully sleeping worlds do not dispatch workers")
api.poisonUnchanged=false
D.Spawn(frame,fragments(1));tick()
for _,b in pairs(api.bodies)do b.asleep,b.dirty=true,true end
tick();failMesh=true;tick(.21)
check(oldBatch.valid and D.Stats().merged==2,"failed replacement retains old valid pile geometry")
tick(1.1)
check(oldBatch.valid and D.Stats().merged==3 and draw()==2,"replacement swaps only after success and defers old GPU resource release")
tick();check(not oldBatch.valid,"retired mesh is released on a later frame")
oldBatch,revision=meshes[#meshes],D.Stats().rebuilds
D.Spawn(frame,fragments(500))
for _=1,60 do tick();if D.Stats().pending==0 then break end end
check(D.Stats().pending==0,"large arrivals are bounded and drained across frames")
for _,b in pairs(api.bodies)do b.asleep,b.dirty=true,true end
tick();tick(.21)
check(oldBatch.valid and D.Stats().rebuilds==revision,"old valid pile remains during incremental replacement")
local frames=0
repeat
    tick();frames=frames+1
    check(D.Stats().rebuild_vertices<=4000,"pile transformation work is capped per frame")
until D.Stats().rebuilds>revision or frames>30
check(frames>1 and frames<=30 and D.Stats().merged==503 and draw()==2*6,
    "a large pile becomes parts of 100 pieces at most (4000 vertices), together, after bounded work across frames: "..draw())
tick();check(not oldBatch.valid,"publication defers mesh destruction until the next frame")
local batchCount,built=D.Stats().batches,#meshes
for i=1,built do check((meshes[i].vertexCount or 0)<=4000,"no upload copies more than 4000 vertices") end
api.bodies[1].asleep,api.bodies[1].dirty=false,true;tick()
local loose=draw()/2-(batchCount-1)
check(D.Stats().batches==batchCount-1 and loose+D.Stats().merged==503 and loose>=5 and loose<=100,
    "a wake retires the one mesh it lies in without stale duplicate geometry")
-- It rests again: only that mesh is built anew (with the smallest one, if they fit into one), not the pile.
api.bodies[1].asleep,api.bodies[1].dirty=true,true;tick()
local others={};for i=1,built do if meshes[i].valid then others[#others+1]=meshes[i] end end
for _=1,60 do tick();if D.Stats().merged==503 then break end end
local copied=0;for i=built+1,#meshes do copied=copied+(meshes[i].vertexCount or 0) end
check(D.Stats().merged==503 and draw()==2*6 and copied<=(100+5)*48,"one piece costs one part again, "..copied.." vertices")
local kept=0;for _,m in ipairs(others)do if m.valid then kept=kept+1 end end
check(kept>=2*5,"the untouched meshes stay")
api.bodies[1].asleep,api.bodies[1].dirty=false,true;tick()
api.delayStep=3;tick()
local oldCount=D.Count()
D.Spawn(frame,fragments(3));D.Impulse(Vector(10,10,20),32,10);set("budget",400)
tick();tick()
check(D.Count()==400 and D.Backend()=="jolt" and D.Stats().pending==3,
    "spawn removal and impulse queue while worker polls pending without touching Jolt")
for _=1,10 do tick() end
check(D.Count()==400 and D.Stats().pending==0 and api.impulses==1,"deferred mutations drain after completion")
events.PreCleanupMap();check(D.Count()==0,"cleanup joins in-flight work and releases all stages")
for _,m in ipairs(meshes)do check(not m.valid,"no old or staging mesh leaks after cleanup") end
D.Shutdown()

-- A piece in the world: positions and normals follow Source's complete pitch/yaw/roll basis, in plain numbers.
local geometry=include("nlglass/debris_mesh.lua")
local p={position=Vector(10,-20,30),angles=Angle(13,27,39),color=color_white}
local function placed(poly,field)
    local g=assert(geometry.Geometry(poly,.3,color_white,field))
    p.geometry=g
    local glass,rim={},{}
    local vectors=calls.vectors
    local n,m=geometry.Transformed(p,glass,0,rim,0)
    check(calls.vectors==vectors,"no userdata for a vertex")
    -- What lies is one thin sheet, the face that looks up, and its walls are part of its edge.
    local sheet,edge={},{} for i=1,#(g.chip and geometry.Chips()[g.chip] or g.rim) do edge[i]=(g.chip and geometry.Chips()[g.chip] or g.rim)[i] end
    if not g.chip then
        local up=LocalToWorld(Vector(0,0,1),angle_zero,vector_origin,p.angles).z>=0 and 1 or -1
        for i=0,g.glassCount-8,8 do
            local to=i>=g.faces and edge or g.glass[i+6]==up and sheet or nil
            if to then for k=1,8 do to[#to+1]=g.glass[i+k] end end
        end
        check(n==g.faces/2 and n==#sheet and m==#edge and m==g.rimCount+g.glassCount-g.faces,"one face, and every wall, once")
    end
    for _,part in ipairs({{glass,n,sheet,1,4},{rim,m,edge,g.scale or 1,4}}) do
        local out,count,from,scale,corners=unpack(part)
        check(count%(corners*8)==0,"all of a piece is quads")
        for i=0,count-8,8 do
            local expected=LocalToWorld(Vector(from[i+1]*scale,from[i+2]*scale,from[i+3]*scale),angle_zero,p.position,p.angles)
            local normal=LocalToWorld(Vector(from[i+4],from[i+5],from[i+6]),angle_zero,vector_origin,p.angles)
            check((Vector(out[i+1],out[i+2],out[i+3])-expected):Length()<.00001 and (Vector(out[i+4],out[i+5],out[i+6])-normal):Length()<.00001,
                "a settled vertex lies where the moving piece had it")
        end
        for i=0,count-corners*8,corners*8 do
            local at={} for k=0,2 do at[k]=Vector(out[i+k*8+1],out[i+k*8+2],out[i+k*8+3]) end
            local c=(at[1]-at[0]):Cross(at[2]-at[0])
            local nx,ny,nz=out[i+4]+out[i+12]+out[i+20],out[i+5]+out[i+13]+out[i+21],out[i+6]+out[i+14]+out[i+22]
            check(c:LengthSqr()<1e-12 or c.x*nx+c.y*ny+c.z*nz<0,"corners run clockwise seen from outside")
        end
    end
    return g
end
local g=placed({{-3,-1},{3,-1},{3,1},{-3,1}})
check(not g.chip and g.glassCount==(16+16)*8 and g.rimCount==16*8,"a straight quad: two faces and four walls of glass, flakes along them")
check(geometry.Geometry({{-1,-1},{1,-1},{1,.2},{-1,.2}},.3,color_white).rimCount==0,"what is as small as a flake has none")
local five=placed({{-3,-2},{3,-2},{4,1},{0,3},{-3,1}})
check(five.glassCount==(3*4*2+5*4)*8,"five corners: three quads a face, the last one half as wide, and five walls")
check(placed({{-.5,-.5},{.5,-.5},{.5,.5},{-.5,.5}}).chip,"a thumbnail of glass is one of a dozen chips")
local bent=placed({{-9,-4},{9,-4},{7,5},{-8,4}},NLGlass.Shape.Field(3,{},nil))
check(bent.size>g.size and math.abs(bent.area-140.5)<.01,"a shard's outline is bent")
for i=0,bent.glassCount-8,8 do check(math.abs(bent.glass[i+3])<=.151 and math.abs(bent.glass[i+1])<10.5 and math.abs(bent.glass[i+2])<6.5,"and stays with its shape") end
-- What a chip shows is what it weighs: each shape has an area of one, drawn to its size.
for k,o in ipairs(geometry.Chips()) do
    local area=0
    for i=0,#o-32,32 do if o[i+6]>.9 then for _,k in ipairs({8,16}) do -- the quad's two halves
        area=area+math.abs((o[i+k+1]-o[i+1])*(o[i+k+10]-o[i+2])-(o[i+k+9]-o[i+1])*(o[i+k+2]-o[i+2]))/2
    end end end
    check(math.abs(area-1)<.35,"chip "..k.." has the area of one square unit: "..area)
end
p.geometry=g;p.color=Color(20,40,60,80);p.matrix,p.scale,p.poseDirty=Matrix(),Vector(1,1,1),true
g.color=p.color
local glass=geometry.Build(g)
check(glass.color==20*16777216+40*65536+60*256+80,"the pane's tint and alpha lie in the vertices")
geometry.Place(p,.5);p.poseDirty=true;geometry.Place(p,.5)
check(lastScale==.5,"a moving piece keeps its shrink factor when the next rotation replaces the matrix basis")

D=setup("jolt");set("budget",2000);set("lifetime",0)
for i=0,49 do
    D.Spawn({origin=Vector(-400+(i%10)*80,-160+math.floor(i/10)*80,i%2==0 and -.1 or .1),angles=Angle(),
        material=frame.material,color=Color(100+i,150,200,200+i)},fragments(40))
end
for _=1,700 do tick();if D.Stats().pending==0 then break end end
for _,b in pairs(api.bodies)do b.asleep,b.dirty=true,true end
for _=1,140 do
    tick();check(D.Stats().rebuild_vertices<=4000,"consolidation never transforms over 4000 vertices/frame")
end
local s=D.Stats()
check(s.fragments==2000 and s.merged==s.live and s.batches==50 and draw()>50 and draw()<=100,"2000 pieces in fifty tints around grid zero consolidate into a pair of draws at most for each tint: "..draw())
revision=s.rebuilds;for _=1,120 do tick() end
check(D.Stats().rebuilds==revision,"stable 2000-piece piles schedule no rebuilds")
vectorCount=calls.vectors
set("budget",1900)
for _=1,140 do tick() end
s=D.Stats();vectorCount=calls.vectors-vectorCount
check(s.fragments<=1900 and s.fragments>1890 and s.merged==s.live and s.batches==48 and draw()>48 and draw()<=96,"removal reconsolidates surviving pieces without stale/duplicate members")
check(vectorCount==0,"rebuilding a pile allocates no vectors")
D.Clear()
for _,m in ipairs(meshes)do check(not m.valid,"Clear releases published, canceled and retired consolidated meshes") end
D.Shutdown()

-- Pieces that come to rest one after another do not leave a mesh each: two that fit into one become one.
D=setup("jolt");set("budget",600);set("lifetime",0)
for i=1,60 do
    D.Spawn(frame,fragments(5));tick();settle()
    check(D.Stats().merged==i*5,"arrival "..i.." is merged")
    check(D.Stats().batches<=2*(i*5*48)/4000+1,"arrival "..i..": "..D.Stats().batches.." meshes for "..i*5 .." pieces")
end
D.Clear();for _,m in ipairs(meshes)do check(not m.valid,"no part leaks") end
D.Shutdown()

-- The actual current render camera supplies the frustum (including scripted/third-person views).
local view=include("nlglass/debris_view.lua")
camera={origin=Vector(),angles=Angle(),fov=90,aspect=16/9};view.Capture()
check(view.Visible(Vector(100,0,0),2,true),"visible near glass is retained")
check(not view.Visible(Vector(-100,0,0),2,true),"behind-camera piece is culled")
check(not view.Visible(Vector(100,400,0),2,true) and not view.Visible(Vector(100,0,200),2,true),"side and vertical frustum planes cull pieces")
check(view.Visible(Vector(100,135,0),2,true),"sphere crossing the view edge is retained conservatively")
check(view.Visible(Vector(1000,1300,0),1.2,true),"pixel size uses camera depth so a visible shard near the view edge is retained")
check(not view.Visible(Vector(10000,0,0),20,false),"beyond-distance pieces/areas are culled")
check(not view.Visible(Vector(1024,0,0),.1,true) and view.Visible(Vector(64,0,0),.1,true),"subpixel pieces skip only beyond the near zone")
camera.angles=Angle(20,70,45);camera.fov=150;view.Capture()
check(view.Visible(LocalToWorld(Vector(100,0,0),angle_zero,camera.origin,camera.angles),2,true),"rotated, rolled and wide-FOV camera keeps forward glass")

D=setup("jolt");set("budget",100);set("lifetime",0);D.Prepare();tick();tick();tick();D.Clear()
camera={origin=Vector(),angles=Angle(),fov=90,aspect=16/9}
D.Spawn({origin=Vector(100,0,0),angles=Angle(),material=frame.material},fragments(10))
D.Spawn({origin=Vector(-100,0,0),angles=Angle(),material=frame.material},fragments(10))
tick();tick()
local writes=calls.matrixWrites
local vectors,angles,matrixCount=calls.vectors,calls.angles,calls.matrices
calls.materials=0
check(draw()==20 and calls.materials==2 and D.Stats().culled_pieces==10,"only visible pieces draw, glass and edges each with one material bind")
check(calls.matrixWrites-writes==30,"culled pieces never update their drawing matrices")
writes=calls.matrixWrites;calls.materials=0
check(draw()==20 and calls.matrixWrites==writes,"repeat draw of the same pose/scale reuses every cached matrix")
check(calls.vectors==vectors and calls.angles==angles and calls.matrices==matrixCount,"individual drawing allocates no per-piece Vector, Angle or Matrix")
camera.angles:SetUnpacked(0,180,0)
check(draw()==20 and calls.matrixWrites-writes==30,"camera change shows formerly hidden pieces at their cached latest pose")
events.PostDrawTranslucentRenderables(true,false);events.PostDrawTranslucentRenderables(false,true)
check(D.Stats().draw_calls_current==60,"depth/sky callbacks do not draw or count pieces")
camera.angles:SetUnpacked(0,0,0)
D.Spawn({origin=Vector(100,0,0),angles=Angle(),material="glass/second"},fragments(3));tick();calls.materials=0
check(draw()==26 and calls.materials==3,"different visible materials bind once each without mixing groups")
camera.origin:SetUnpacked(-1100,0,0)
check(draw()==23 and calls.materials==5,"from afar a piece is one draw: nobody sees its edge")
camera.origin:SetUnpacked(0,0,0)
draw();D.Clear() -- the camera is back: what breaks now is near again and gets its flakes
camera.angles:SetUnpacked(0,0,0)
D.Spawn({origin=Vector(100,0,0),angles=Angle(),material=frame.material},fragments(2))
costs.think,costs.draw=.00125,.0004
tick();local first=draw();check(first==4,"timed first pass: "..first);check(draw()==4,"timed second pass");tick()
s=D.Stats()
check(math.abs(s.think_ms-1.25)<.00001 and math.abs(s.think_last_ms-1.25)<.00001,"Think instrumentation reports rolling mean and last cost in milliseconds")
check(math.abs(s.draw_ms-3.2)<.00001 and s.draw_calls==8 and s.draw_calls_avg==8,"draw instrumentation sums repeated passes within one frame")
check(s.draw_samples==1 and s.think_samples==2 and math.abs(s.draw_peak_ms-3.2)<.00001,"timing counters expose sample counts and peak frame costs")
costs.think,costs.draw=0,0
for _=1,130 do tick();draw() end
check(D.Stats().draw_samples==120 and D.Stats().think_samples==120 and D.Stats().draw_ms<.00001,"timing average uses a bounded 120-frame rolling window")
D.Clear();s=D.Stats()
check(s.think_ms==0 and s.draw_ms==0 and s.draw_calls==0 and s.draw_calls_current==0,"Clear resets timing and draw counters")
D.Spawn({origin=Vector(-2048,0,0),angles=Angle(),material=frame.material},fragments(10));settle()
check(D.Stats().merged==10 and draw()==0 and D.Stats().culled_pieces==10,"settled areas are culled against the same camera")
camera.origin:SetUnpacked(-3000,0,0)
check(draw()==2,"a camera move redraws a visible settled pile without rebuilding")
camera.origin:SetUnpacked(-6000,0,0) check(draw()==1,"far off it has no edge")
D.Shutdown()

-- A slow client must obey the measured preparation allowance too, rather than only its vertex cap.
D=setup("jolt");set("budget",100);set("lifetime",0)
D.Spawn(frame,fragments(100));for _=1,14 do tick() end
for _,b in pairs(api.bodies)do b.asleep,b.dirty=true,true end
tick()
_G.glassPieceCost=.0001
costs.upload=.0025
tick(.21)
check(D.Stats().rebuild_vertices>0 and D.Stats().rebuild_vertices<=9*48,
    "slow vertex preparation yields by measured time before reaching the hard vertex cap")
for _=1,20 do tick() end
check(D.Stats().merged==100 and math.abs(D.Stats().upload_peak_ms-5.1)<.00001,
    "timed preparation still completes and retains the actual upload peak")
_G.glassPieceCost=nil;costs.upload=0;tick()
check(D.Stats().upload_ms==0 and math.abs(D.Stats().upload_peak_ms-5.1)<.00001,
    "upload peaks remain attributable after the pile is quiet")
D.Shutdown()

-- With nothing broken the hooks ask the native world for nothing; a break, a setting and a blast each wake them.
D=setup("interaction");set("lifetime",0);D.Prepare()
for _=1,8 do tick() end
check(D.Backend()=="jolt","the world is ready before anything breaks")
local asked=0
for name,f in pairs(api) do if type(f)=="function" then api[name]=function(...)asked=asked+1;return f(...)end end end
local function resting(why)
    for _=1,4 do tick() end
    asked=0;for _=1,50 do tick();check(draw()==0,"nothing to draw")end
    check(asked==0,why..": "..asked.." native calls in 50 ticks at rest")
end
resting("before the first break")
convars.sv_gravity.value=600
D.Spawn(frame,fragments(6));tick()
check(asked>0 and D.Count()==6 and next(api.bodies),"a break wakes the tick at once")
for _=1,20 do tick() end
check(D.Stats().live==6 and draw()>0,"its pieces live and are drawn")
set("lifetime",.5);clock=clock+2;for _=1,10 do tick() end
check(D.Count()==0 and next(api.bodies)==nil,"the pieces are gone")
resting("after the last piece")
set("interact",0);tick()
check(asked>0 and api.interaction==false,"a setting reaches the native world while nothing is broken")
resting("after a setting")
asked=0;D.Impulse(Vector(),100,100);tick()
check(asked>0,"a blast is handed on as before")
resting("after a blast")
camera={origin=Vector(5,6,7),angles=Angle(),fov=90,aspect=16/9};draw()
set("lifetime",0);set("budget",2000)
D.Spawn(frame,fragments(3));tick()
check(D.Count()==3,"the last view is known although nothing was drawn")
D.Shutdown()

if arg[2] then
    -- Execute the real performance probe too: settings restore, lifecycle and cancellation.
    D=setup("jolt");set("budget",7);set("lifetime",12)
    for _,cv in pairs(convars)do cv.GetString=function(self)return tostring(self.value)end end
    NL_GLASS_PROBE_COUNT,NL_GLASS_PROBE_SECONDS,NL_GLASS_PROBE_ORIGIN=4,5,Vector()
    dofile(arg[2]);tick(.1);tick(.1);tick(.1);tick(.1);tick(2.1);tick(5.1);tick(5.1);tick(10.1);tick(10.1)
    check(NLGlassDebrisProbe==nil and D.Count()==0,"probe completes and clears cosmetic pieces")
    check(convars.rtx_glass_debris_budget.value==7 and convars.rtx_glass_debris_lifetime.value==12,"probe restores temporary convars")
    dofile(arg[2]);set("lifetime",23);NLGlassDebrisProbe.Cancel()
    check(convars.rtx_glass_debris_lifetime.value==23,"probe preserves an intervening player edit")
    D.Shutdown()
end
print("all glass debris assertions passed: "..checks)
