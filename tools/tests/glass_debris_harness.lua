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
function V:LengthSqr() return self.x*self.x+self.y*self.y+self.z*self.z end
function V:Length() return math.sqrt(self:LengthSqr()) end
function V:Cross(b) return Vector(self.y*b.z-self.z*b.y,self.z*b.x-self.x*b.z,self.x*b.y-self.y*b.x) end
function V:GetNormalized() local n=self:Length();return n>0 and self/n or Vector() end
function V:Set(v) self.x,self.y,self.z=v.x,v.y,v.z end
function V:SetUnpacked(x,y,z)
    self.x,self.y,self.z=x,y,z
    if _G.glassVertexCost then _G.glassVertexCost() end
end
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
function Mesh(material)
    local m={material=material,valid=true,BuildFromTriangles=function(self,v)
        if failMesh then failMesh=false;error("injected GPU build refusal") end
        workClock=workClock+costs.upload
        check(#v%3==0 and #v<=60000,"bounded triangle mesh");self.vertexCount=#v
    end,Destroy=function(self)check(self.valid,"no double mesh destruction");self.valid=false;workClock=workClock+(costs.destroy or 0)end,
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
function SysTime() return (arg[3]=="renderperf" or arg[3]=="interactionperf" or arg[3]=="interactionoffperf" or arg[3]=="loadperf") and wallclock() or clock+workClock end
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
local function setup(which)
    if NLGlassDebris then NLGlassDebris.Shutdown() end
    clock,dt,convars,events,meshes,entities,draws,logCount,reads,mode=0,.01,{}, {}, {}, {},0,0,0,which
    lastNotice,closes,NLGlass=nil,0,{}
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
    file={Size=function(path,realm)check(path=="maps/gm_fixture.bsp" and realm=="GAME","map read only from GAME");return 1036 end,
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
    return dofile(base.."/nlglass/debris.lua")
end
local function tick(amount) dt=amount or .01;clock=clock+dt;mockFrame=mockFrame+1;events.Think() end
local function draw() draws=0;events.PostDrawTranslucentRenderables(false,false);return draws end
local function set(name,value)convars["rtx_glass_debris_"..name].value=value end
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
    for _=1,4 do tick();check(D.Stats().created_last<=12,"burst construction caps meshes and bodies per frame")end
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
    check(workClock==before and D.Stats().retired_individual==64,"budget receipt retires old meshes without synchronous GPU release")
    tick();check(D.Stats().released_individual<=16 and D.Stats().retired_individual>=48,"individual GPU releases are count bounded per frame")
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
        check(falling.fragments>1800 and falling.live<600 and api.groups>0,"adaptive groups reduce instances while retaining the original fragment budget")
        check(maxCreated<=12,"real multi-pane burst obeys the construction cap")
        D.Impulse(Vector(),131072,100);tick()
        check(D.Count()==falling.live,"blast wakes adaptive groups without replacing or duplicating polygons")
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
    D.Shutdown();EyePos=nil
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
            local drawn=0
            for i=1,#g.vertices,3 do
                local a,b,c=g.vertices[i],g.vertices[i+1],g.vertices[i+2]
                if a.normal.z>.5 then drawn=drawn+((b.pos.x-a.pos.x)*(c.pos.y-a.pos.y)-(b.pos.y-a.pos.y)*(c.pos.x-a.pos.x))*.5 end
            end
            check(math.abs(drawn-g.area)<.000001,"uploaded front triangles preserve exact polygon area")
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
if arg[3]=="r9_sounds" then
    setup("jolt")
    local S=include("nlglass/debris_draw.lua").Audio
    local emitted=0;sound={Play=function()emitted=emitted+1 end};EyePos=function()return Vector()end
    local queue={};local mock={ReadSounds=function()local q=queue;queue={};return q end}
    local function event(id,x)return {id,{x or 0,0,0},300,.1,1}end
    for i=1,128 do queue[i]=event(i)end
    S.Drain(mock);check(emitted==4 and S.limited==124,"at most four sounds in one frame")
    for i=1,10 do mockFrame=mockFrame+1;queue={event(i+200),event(i+300),event(i+400),event(i+500)};S.Drain(mock)end
    check(emitted==24,"at most token-bucket burst 24 without elapsed time")
    clock=clock+1;mockFrame=mockFrame+1;queue={event(999)};S.Drain(mock)
    mockFrame=mockFrame+1;queue={event(999)};S.Drain(mock);check(emitted==25,"one piece cannot chatter on adjacent frames")
    queue={event(1000,2000)};S.Drain(mock);check(emitted==25 and S.culled==1,"far sounds are culled")
    S.setting.value=0;queue={event(1001)};S.Drain(mock);check(emitted==25,"sound switch silences native events")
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
check(draw()==3,"moving pieces use individual meshes")
check(meshes[1].vertexCount==36,"both faces and four edges of a quad")
settle();check(D.Stats().merged==3 and D.Stats().batches==1 and draw()==1,"settled area draws one merged mesh")
local rebuilds=D.Stats().rebuilds;tick(.2);check(D.Stats().rebuilds==rebuilds,"unchanged area never rebuilt")
D.Impulse(Vector(10,10,20),32,100);check(draw()==3,"impulse invalidates affected static chunk immediately")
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
D.Impulse(Vector(10,10,20),32,100);check(draw()==64,"fallback impulse invalidates batching")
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
check(D.Stats().pose_updates==0 and D.Stats().merged==2 and draw()==1,
    "unchanged pose rows are ignored and fully sleeping worlds do not dispatch workers")
api.poisonUnchanged=false
D.Spawn(frame,fragments(1));tick()
for _,b in pairs(api.bodies)do b.asleep,b.dirty=true,true end
tick();failMesh=true;tick(.21)
check(oldBatch.valid and D.Stats().merged==2,"failed replacement retains old valid pile geometry")
tick(1.1)
check(oldBatch.valid and D.Stats().merged==3 and draw()==1,"replacement swaps only after success and defers old GPU resource release")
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
    check(D.Stats().rebuild_vertices<=1800,"pile transformation work is capped per frame")
until D.Stats().rebuilds>revision or frames>30
check(frames>1 and frames<=30 and D.Stats().merged==503 and draw()==5,
    "a large pile becomes meshes of 111 pieces at most, together, after bounded work across frames")
tick();check(not oldBatch.valid,"publication defers mesh destruction until the next frame")
local batchCount,built=D.Stats().batches,#meshes
for i=1,built do check((meshes[i].vertexCount or 0)<=4000,"no upload copies more than 4000 vertices") end
api.bodies[1].asleep,api.bodies[1].dirty=false,true;tick()
local loose=draw()-(batchCount-1)
check(D.Stats().batches==batchCount-1 and loose+D.Stats().merged==503 and loose>=59 and loose<=111,
    "a wake retires the one mesh it lies in without stale duplicate geometry")
-- It rests again: only that mesh is built anew (with the smallest one, if they fit into one), not the pile.
api.bodies[1].asleep,api.bodies[1].dirty=true,true;tick()
local others={};for i=1,built do if meshes[i].valid then others[#others+1]=meshes[i] end end
for _=1,60 do tick();if D.Stats().merged==503 then break end end
local copied=0;for i=built+1,#meshes do copied=copied+(meshes[i].vertexCount or 0) end
check(D.Stats().merged==503 and draw()==5 and copied<=(111+59)*36,"one piece costs one part again, "..copied.." vertices")
local kept=0;for _,m in ipairs(others)do if m.valid then kept=kept+1 end end
check(kept>=3,"the untouched meshes stay")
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

-- Transformed positions/normals match Source's complete pitch/yaw/roll basis. Scratch survives
-- an upload and is reused at a different pose/color, without per-vertex userdata on the next pass.
local geometry=include("nlglass/debris_mesh.lua")
local g=assert(geometry.Geometry({{-2,-1},{2,-1},{2,1},{-2,1}},.6,color_white))
local p={geometry=g,position=Vector(10,-20,30),angles=Angle(13,27,39),color=color_white}
local out,pool={},{}
geometry.Transformed(p,out,pool)
for i,v in ipairs(g.vertices)do
    local expected=LocalToWorld(v.pos,angle_zero,p.position,p.angles)
    local normal=LocalToWorld(v.normal,angle_zero,vector_origin,p.angles)
    check((out[i].pos-expected):Length()<.00001 and (out[i].normal-normal):Length()<.00001,
        "pooled vertex transform preserves Source winding, normals and rotation")
end
p.position:SetUnpacked(-30,80,4);p.color=Color(20,40,60,80)
local vectorCount=calls.vectors
geometry.Transformed(p,{},pool)
check(calls.vectors==vectorCount and pool[1].color==p.color,"second settled upload reuses every vertex and honors tint/alpha")
p.matrix,p.scale,p.poseDirty=Matrix(),Vector(1,1,1),true
-- Use an owned live mesh for this direct draw check; the previous manager has shut down.
p.mesh=geometry.Build(g.vertices,Material(frame.material))
geometry.Draw(p,.5);p.poseDirty=true;geometry.Draw(p,.5)
check(lastScale==.5,"a moving piece keeps its shrink factor when the next rotation replaces the matrix basis")
p.mesh:Destroy()

D=setup("jolt");set("budget",2000);set("lifetime",0)
for i=0,49 do
    D.Spawn({origin=Vector(-400+(i%10)*80,-160+math.floor(i/10)*80,i%2==0 and -.1 or .1),angles=Angle(),
        material=frame.material,color=Color(100+i,150,200,200+i)},fragments(40))
end
for _=1,700 do tick();if D.Stats().pending==0 then break end end
for _,b in pairs(api.bodies)do b.asleep,b.dirty=true,true end
for _=1,140 do
    tick();check(D.Stats().rebuild_vertices<=1800,"consolidation never transforms over 1800 vertices/frame")
end
local s=D.Stats()
check(s.merged==2000 and s.batches==19 and draw()==19,"2000 differently tinted pieces around grid zero consolidate into nineteen draws")
check(s.rebuild_pool_vertices<=24000,"one bounded scratch pool is shared by all areas and uploads")
revision=s.rebuilds;for _=1,120 do tick() end
check(D.Stats().rebuilds==revision,"stable 2000-piece piles schedule no rebuilds")
vectorCount=calls.vectors
set("budget",1900)
for _=1,140 do tick() end
check(D.Stats().merged==1900 and D.Stats().batches==18 and draw()==18,"removal reconsolidates surviving pieces without stale/duplicate members")
check(calls.vectors==vectorCount,"rebuilding a warmed pile allocates no new vertex vectors")
D.Clear()
for _,m in ipairs(meshes)do check(not m.valid,"Clear releases published, canceled and retired consolidated meshes") end
D.Shutdown()

-- Pieces that come to rest one after another do not leave a mesh each: two that fit into one become one.
D=setup("jolt");set("budget",600);set("lifetime",0)
for i=1,60 do
    D.Spawn(frame,fragments(5));tick();settle()
    check(D.Stats().merged==i*5,"arrival "..i.." is merged")
    check(D.Stats().batches<=2*(i*5*36)/4000+1,"arrival "..i..": "..D.Stats().batches.." meshes for "..i*5 .." pieces")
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
check(draw()==10 and calls.materials==1 and D.Stats().culled_pieces==10,"only visible pieces draw with one material bind per group")
check(calls.matrixWrites-writes==30,"culled pieces never update their drawing matrices")
writes=calls.matrixWrites;calls.materials=0
check(draw()==10 and calls.matrixWrites==writes,"repeat draw of the same pose/scale reuses every cached matrix")
check(calls.vectors==vectors and calls.angles==angles and calls.matrices==matrixCount,"individual drawing allocates no per-piece Vector, Angle or Matrix")
camera.angles:SetUnpacked(0,180,0)
check(draw()==10 and calls.matrixWrites-writes==30,"camera change shows formerly hidden pieces at their cached latest pose")
events.PostDrawTranslucentRenderables(true,false);events.PostDrawTranslucentRenderables(false,true)
check(D.Stats().draw_calls_current==30,"depth/sky callbacks do not draw or count pieces")
camera.angles:SetUnpacked(0,0,0)
D.Spawn({origin=Vector(100,0,0),angles=Angle(),material="glass/second"},fragments(3));tick();calls.materials=0
check(draw()==13 and calls.materials==2,"different visible materials bind once each without mixing groups")
D.Clear()
camera.angles:SetUnpacked(0,0,0)
D.Spawn({origin=Vector(100,0,0),angles=Angle(),material=frame.material},fragments(2))
costs.think,costs.draw=.00125,.0004
tick();check(draw()==2,"timed first pass");check(draw()==2,"timed second pass");tick()
s=D.Stats()
check(math.abs(s.think_ms-1.25)<.00001 and math.abs(s.think_last_ms-1.25)<.00001,"Think instrumentation reports rolling mean and last cost in milliseconds")
check(math.abs(s.draw_ms-1.6)<.00001 and s.draw_calls==4 and s.draw_calls_avg==4,"draw instrumentation sums repeated passes within one frame")
check(s.draw_samples==1 and s.think_samples==2 and math.abs(s.draw_peak_ms-1.6)<.00001,"timing counters expose sample counts and peak frame costs")
costs.think,costs.draw=0,0
for _=1,130 do tick();draw() end
check(D.Stats().draw_samples==120 and D.Stats().think_samples==120 and D.Stats().draw_ms<.00001,"timing average uses a bounded 120-frame rolling window")
D.Clear();s=D.Stats()
check(s.think_ms==0 and s.draw_ms==0 and s.draw_calls==0 and s.draw_calls_current==0,"Clear resets timing and draw counters")
D.Spawn({origin=Vector(-2048,0,0),angles=Angle(),material=frame.material},fragments(10));settle()
check(D.Stats().merged==10 and draw()==0 and D.Stats().culled_pieces==10,"settled areas are culled against the same camera")
camera.origin:SetUnpacked(-3000,0,0)
check(draw()==1,"a camera move redraws a visible settled pile without rebuilding")
D.Shutdown()

-- A slow client must obey the measured preparation allowance too, rather than only its vertex cap.
D=setup("jolt");set("budget",100);set("lifetime",0)
D.Spawn(frame,fragments(100));for _=1,14 do tick() end
for _,b in pairs(api.bodies)do b.asleep,b.dirty=true,true end
tick()
_G.glassVertexCost=function()workClock=workClock+.000001 end
costs.upload=.0025
tick(.21)
check(D.Stats().rebuild_vertices>0 and D.Stats().rebuild_vertices<=360,
    "slow vertex preparation yields by measured time before reaching the hard vertex cap")
for _=1,20 do tick() end
check(D.Stats().merged==100 and math.abs(D.Stats().upload_peak_ms-2.5)<.00001,
    "timed preparation still completes and retains the actual upload peak")
_G.glassVertexCost=nil;costs.upload=0;tick()
check(D.Stats().upload_ms==0 and math.abs(D.Stats().upload_peak_ms-2.5)<.00001,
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
