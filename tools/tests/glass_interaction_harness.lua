-- MIT. Runs the actual Source snapshot and pellet forwarding modules with read-only Source doubles.
local root, scenario = assert(arg[1]), assert(arg[2])
local checks, now, queries, cooks, sends, filters, pvsTests = 0, 0, 0, 0, {}, 0, 0
local function check(v, message) checks = checks + 1;assert(v, message) end
local V, A, P = {}, {}, {}
V.__index, A.__index, P.__index = V, A, P
function Vector(x,y,z) return setmetatable({x=x or 0,y=y or 0,z=z or 0},V) end
function Angle(p,y,r) return setmetatable({p=p or 0,y=y or 0,r=r or 0},A) end
function V.__add(a,b) return Vector(a.x+b.x,a.y+b.y,a.z+b.z) end
function V.__sub(a,b) return Vector(a.x-b.x,a.y-b.y,a.z-b.z) end
function V.__mul(a,b) return Vector(a.x*b,a.y*b,a.z*b) end
function V:LengthSqr() return self.x*self.x+self.y*self.y+self.z*self.z end
function V:Length() return math.sqrt(self:LengthSqr()) end
function V:DistToSqr(b) return (self-b):LengthSqr() end
function isvector(v) return getmetatable(v)==V end
function isangle(v) return getmetatable(v)==A end
function isnumber(v) return type(v)=="number" end
-- As lua/includes/util.lua: IsValid indexes its argument, so a function, number or true throws.
function IsValid(v)
    if not v then return false end
    local t=type(v)
    if t=="function" or t=="number" or t=="boolean" then error("attempt to index local 'object' (a "..t.." value)",2) end
    return t=="table" and v.valid==true
end
function isentity(v) return type(v)=="table" and v.IsPlayer~=nil and v.GetClass~=nil end
function CurTime() return now end
-- Harness time is the Source clock the cases advance, never this machine's: capture budgets such as
-- debris_scene.lua's 0.5 ms second-shape cook must not race the CPU (os.clock is wall time on
-- Windows; a loaded CI runner deferred a cook). sceneperf alone measures QueryPerformanceCounter.
function SysTime() return now end
angle_zero,vector_origin,SOLID_NONE=Angle(),Vector(),0
MOVETYPE_WALK,MOVETYPE_NOCLIP,MOVETYPE_OBSERVER=2,8,10
function LocalToWorld(p,_,o,a)
    local c,s=math.cos(math.rad(a.y)),math.sin(math.rad(a.y))
    return o+Vector(c*p.x-s*p.y,s*p.x+c*p.y,p.z),Angle(a.p,a.y,a.r)
end
local function forbid() error("Source writes are forbidden") end
function P.__eq(a,b) check(a.valid and b.valid,"never compare destroyed PhysObjs");return rawequal(a,b) end
local function phys(position)
    return setmetatable({valid=true,position=position or Vector(),angles=Angle(),mass=30,velocity=Vector(),
        GetPos=function(self) return self.position end,GetAngles=function(self) return self.angles end,
        GetMass=function(self) return self.mass end,GetVelocity=function(self) return self.velocity end,
        -- As in game: PhysObj:GetAABB is in the object's own frame, LocalToWorld places it.
        GetAABB=function() return Vector(-4,-4,-4),Vector(4,4,4) end,GetVolume=function(self) return self.volume or 512 end,
        LocalToWorld=function(self,v) return (LocalToWorld(v,angle_zero,self.position,self.angles)) end,
        GetMeshConvexes=function()
            cooks=cooks+1;local t={}
            for _,x in ipairs({-4,4})do for _,y in ipairs({-4,4})do for _,z in ipairs({-4,4})do t[#t+1]={pos=Vector(x,y,z)}end end end
            return {t}
        end,SetPos=forbid,SetVelocity=forbid,AddVelocity=forbid,ApplyForceCenter=forbid,Wake=forbid},P)
end
local function entity(kind,position,bodies)
    local e={valid=true,kind=kind,position=position or Vector(),angles=Angle(),bodies=bodies or {},alive=true,
        IsWorld=function(self)return self.kind=="worldspawn"end,GetClass=function(self)return self.kind end,
        IsPlayer=function(self)return self.kind=="player"end,IsNPC=function(self)return self.kind=="npc_citizen"end,
        IsNextBot=function(self)return self.kind=="nextbot"end,Alive=function(self)return self.alive end,Health=function(self)return self.alive and 100 or 0 end,
        GetMoveType=function(self)return self.movetype or MOVETYPE_WALK end,
        WorldSpaceAABB=function(self)return self.position-Vector(16,16,32),self.position+Vector(16,16,32)end,
        GetCollisionBounds=function()return Vector(-16,-16,0),Vector(16,16,72)end,
        OBBMins=function()return Vector(-8,-4,-4)end,OBBMaxs=function()return Vector(8,4,4)end,
        GetPos=function(self)return self.position end,GetAngles=function(self)return self.angles end,
        GetVelocity=function(self)return self.velocity or Vector(100,0,0)end,GetSolid=function()return 6 end,
        GetPhysicsObjectCount=function(self)return #self.bodies end,
        GetPhysicsObjectNum=function(self,i)return self.bodies[i+1]end,
        -- Server PVS doubles (R19): `sees(point)` decides; without it everything is potentially visible.
        EyePos=function(self)return self.position+Vector(0,0,64)end,
        TestPVS=function(self,p)pvsTests=pvsTests+1;check(isvector(p),"PVS tests take positions");return self.sees==nil or self.sees(p)==true end,
        GetViewEntity=function(self)return self.view or self end,
        SetPos=forbid,SetVelocity=forbid,TakeDamage=forbid,SetAngles=forbid}
    return e
end
local nearby={}
ents={FindInBox=function()queries=queries+1;return nearby end,GetAll=forbid}
local function api()
    return {ReadRegions=function()return {{{-100,-100,-100},{100,100,100}},{{-50,-50,-50},{150,150,150}}}end,
        SyncBodies=function(rows,dt)check(dt>=.001 and dt<=.25,"bounded sample time");return #rows end}
end
local function capture(S,n,dt,flags)
    local out
    local previous=n.SyncBodies
    n.SyncBodies=function(rows,dt,gone)out=rows;return previous(rows,dt,gone)end
    S.Capture(n,dt or .016,flags or 15);n.SyncBodies=previous;return out
end
if scenario=="sceneperf" then
    local ffi=require("ffi")
    ffi.cdef[[int QueryPerformanceCounter(int64_t *); int QueryPerformanceFrequency(int64_t *);]]
    local counter,frequency=ffi.new("int64_t[1]"),ffi.new("int64_t[1]")
    assert(ffi.C.QueryPerformanceFrequency(frequency)~=0)
    local period=1/tonumber(frequency[0])
    function SysTime()ffi.C.QueryPerformanceCounter(counter);return tonumber(counter[0])*period end
    local function bench(label,count,fast)
        local S=dofile(root.."/nlglass/debris_scene.lua");local n=api();nearby={};now=0
        n.ReadRegions=function()return count==0 and {} or {{{-100,-100,-100},{100,100,100}}}end
        for i=1,count do
            local p=phys(Vector(0,80,64));local e=entity("prop_physics",p.position,{p});e.velocity=vector_origin
            nearby[#nearby+1]=e
        end
        if fast then
            local p=nearby[#nearby].bodies[1];p.position,p.velocity=Vector(-210,0,4),Vector(650,0,0)
            nearby[#nearby].position,nearby[#nearby].velocity=p.position,p.velocity
        end
        for i=1,80 do now=i/60;S.Capture(n,1/60)end
        collectgarbage("collect")
        local total,times=0,{}
        for i=1,1200 do
            now=now+1/60;local start=SysTime();S.Capture(n,1/60)
            local elapsed=(SysTime()-start)*1000;total=total+elapsed;times[#times+1]=elapsed
        end
        table.sort(times)
        print(string.format("R7-C capture %s n=1200 mean_ms=%.6f p99_ms=%.6f max_ms=%.6f bodies=%d candidates=%d examined=%s",
            label,total/1200,times[1188],times[1200],S.bodies,S.candidates,tostring(S.examined)))
    end
    bench("empty",0);bench("warm96",96);bench("priority512",512,true)
elseif scenario=="scene_fast_replay" or scenario=="scene_fast_crowded_replay" then
    -- Real spatial query semantics: unlike the classification doubles, distant entities are absent.
    -- Feed these exact capture rows to Jolt in test_glass_interaction.py, including empty frames.
    local S=dofile(root.."/nlglass/debris_scene.lua")
    local n=api();n.ReadRegions=function()return {{{-146,-146,-96},{146,146,100}}}end
    ents.FindInBox=function(lo,hi)
        queries=queries+1;local found={}
        for _,e in ipairs(nearby)do
            local a,b=e:WorldSpaceAABB()
            if a.x<=hi.x and b.x>=lo.x and a.y<=hi.y and b.y>=lo.y and a.z<=hi.z and b.z>=lo.z then found[#found+1]=e end
        end
        return found
    end
    local speed=scenario=="scene_fast_replay" and 3600 or 650
    local dt=tonumber(arg[3]) or 1/60
    local p=phys(Vector(-210,0,4));p.velocity=Vector(speed,0,0)
    -- Fast bodies must not wait for or spend time in expensive engine mesh extraction.
    p.GetMeshConvexes=function()cooks=cooks+1;error("fast mirror must use its box before convex extraction")end
    local e=entity("prop_physics",p.position,{p});e.velocity=p.velocity
    if scenario=="scene_fast_crowded_replay" then
        for _=1,120 do
            local slow=entity("prop_dynamic",Vector(0,120,64));slow.velocity=vector_origin
            nearby[#nearby+1]=slow
        end
    end
    nearby[#nearby+1]=e
    print("REPLAY_BEGIN")
    for tick=0,35 do
        now=tick*dt;p.position=Vector(-210+speed*now,0,4);e.position=p.position
        local rows=capture(S,n,dt) or {}
        check(cooks==0,"fast capture never calls slow mesh extraction")
        print(string.format("frame %.9f %d",dt,#rows))
        for _,r in ipairs(rows)do
            check(r[6]==nil,"replay contains immediate boxes, no slow convex extraction")
            print(string.format("%d %.9f %.9f %.9f %.9f %.9f %.9f %.9f %.9f %.9f %.9f %.9f %.9f %.9f",
                r[1],r[2].x,r[2].y,r[2].z,r[3].p,r[3].y,r[3].r,r[4].x,r[4].y,r[4].z,r[5],r[7].x,r[7].y,r[7].z))
        end
    end
    print("REPLAY_END")
elseif scenario:match("^scene") then
    local S=dofile(root.."/nlglass/debris_scene.lua") local n=api()
    if scenario=="scene_flags" then
        local actor, npc, bot = entity("player"), entity("npc_citizen"), entity("nextbot")
        local rag, prop = entity("prop_ragdoll",nil,{phys()}), entity("prop_physics",nil,{phys()})
        local clientRag = entity("class C_ClientRagdoll",nil,{phys()})
        local held,pickup,follower=entity("weapon_crowbar",nil,{phys()}),entity("weapon_crowbar",nil,{phys()}),entity("phys_bone_follower",nil,{phys()})
        held.IsWeapon=function()return true end;pickup.IsWeapon=held.IsWeapon;held.GetOwner=function()return actor end
        follower.GetOwner=function()return npc end
        nearby={actor,npc,bot,rag,prop,clientRag,held,pickup,follower};player={GetAll=function()return {actor}end}
        for flags=0,15 do
            local rows=capture(S,n,.016,flags) or {}
            local expected=0
            for _, k in ipairs({4,8,8,2,1,2,1}) do if math.floor(flags/k)%2==1 then expected=expected+1 end end
            check(#rows==expected,"independent collision category filtering mask "..flags)
            for _,row in ipairs(rows)do check(math.floor(flags/row[8])%2==1,"snapshot tags match the filter")end
        end
        S.Reset();local rows=capture(S,n,.016,3)
        check(#rows==4,"default excludes living hulls, their equipped weapons and bone followers, but keeps pickups")
        rows=capture(S,n,.016,7)
        check(rows[3][8]==1 and rows[3][6]~=nil,"flag changes resend cold native shapes rather than retaining stale custom-shape cache")
        actor.alive=false;npc.alive=false;bot.alive=false
        now=now+.11;rows=capture(S,n,.016,15)
        for _,row in ipairs(rows)do check(row[8]~=4 and row[8]~=8,"dead actors cannot keep living mirrors")end
    elseif scenario=="scene_ghost_carries" then
        -- The user's report of 2026-11-14: a player in noclip moved broken glass. R14 let the player through,
        -- but its weapons then counted as props of their own (their owner no longer counted as living) and
        -- pushed the pieces under it. What a flying or spectating player carries goes through with it.
        local walker,flying,spectator=entity("player"),entity("player"),entity("player")
        flying.movetype,spectator.movetype=MOVETYPE_NOCLIP,MOVETYPE_OBSERVER
        local function weapon(owner,parent,bodies)
            local w=entity("weapon_physgun",nil,bodies)
            w.IsWeapon=function()return true end
            w.GetOwner=function()return owner end
            w.GetParent=function()return parent end
            return w
        end
        local flyingGun=weapon(flying,flying,{phys()})  -- with a physics object on this client
        local flyingTool=weapon(flying,nil)             -- owner only: the box fallback
        local spectatorGun=weapon(nil,spectator)        -- parent only
        local walkerGun=weapon(walker,walker,{phys()})
        local dropped=weapon(nil,nil,{phys()})          -- on the floor: an object like any prop
        local rider=entity("prop_physics",nil,{phys()});rider.GetParent=function()return flying end
        local walkerRider=entity("prop_physics",nil,{phys()});walkerRider.GetParent=function()return walker end
        nearby={walker,flying,spectator,flyingGun,flyingTool,spectatorGun,walkerGun,dropped,rider,walkerRider}
        player={GetAll=function()return {walker,flying,spectator}end}
        local function counts(flags)
            S.Reset();now=now+.11
            local rows,byKind=capture(S,n,.016,flags) or {},{}
            for _,row in ipairs(rows)do byKind[row[8]]=(byKind[row[8]] or 0)+1 end
            return #rows,byKind[1] or 0,byKind[4] or 0
        end
        for _,flags in ipairs({3,15})do
            local total,objects,hulls=counts(flags)
            check(objects==2,"flags "..flags..": the dropped weapon and the prop on a walking player are objects; "..
                "nothing a flying or spectating player carries ("..objects..")")
            check(hulls==(flags==15 and 1 or 0),"flags "..flags..": only the walking player's hull, and only with living bodies on")
            check(total==objects+hulls,"flags "..flags..": no other mirror")
        end
        -- Back on foot: the player's hull is the contact again, its weapon still none of its own.
        flying.movetype=MOVETYPE_WALK
        local total,objects,hulls=counts(15)
        check(hulls==2 and objects==3 and total==5,"landed: two hulls, and the prop on the landed player is an object again")
    elseif scenario=="scene_kinds" then
        local player=entity("player",nil,{phys()})
        local npc=entity("npc_citizen",nil,{phys()})
        local rag=entity("prop_ragdoll",nil,{phys(Vector(0,0,8)),phys(Vector(0,0,16)),phys(Vector(0,0,24))})
        local prop=entity("prop_physics",nil,{phys()})
        local dead=entity("player");dead.alive=false
        -- R14 (item 41): players in noclip or spectating pass through the world, so broken glass
        -- neither meets nor moves for them.
        local flying=entity("player");flying.movetype=MOVETYPE_NOCLIP
        local spectator=entity("player");spectator.movetype=MOVETYPE_OBSERVER
        nearby={player,npc,rag,prop,entity("prop_dynamic"),dead,flying,spectator,entity("worldspawn"),entity("nlglass_pane"),entity("prop_physics",Vector(9000,0,0))}
        local rows=capture(S,n)
        check(#rows==7,"living hulls, per-physics-bone ragdoll, physics prop and box fallback; no hull for players in noclip or spectating")
        check(cooks>=1 and cooks<=2 and queries==2,"bounded new shapes and duplicate region candidates deduplicated")
        check(rows[1][5]==85 and rows[1][6]==nil and rows[1][2].z==32 and rows[1][4].z==40,
            "player uses its hull plus the floor-piece sole skirt, not shadow mass/shape")
        check(rows[3][5]==30 and rows[3][6]~=nil,"ragdoll uses physics-bone shape and real mass")
        local key=rows[3][1]
        now=.02;rag.bodies[1].position=Vector(5,0,8);rows=capture(S,n)
        check(rows[3][1]==key and rows[3][2].x==5 and rows[3][6]==nil,"same mirror updates every step without recooking")
        check(queries==2,"discovery remains at ten Hz")
        rag.bodies[1].valid=false;rag.bodies[1]=phys(Vector(7,0,8));now=.04
        rows=capture(S,n);check(rows[3][1]~=key,"rebuilt physics object gets a new mirror identity")
        prop.valid=false;rows=capture(S,n);check(#rows==6,"removed Source entities disappear from the next snapshot")
    elseif scenario=="scene_still" then
        -- A room full of furniture round a heap of dice: what stands still is looked at properly twice a second, and in between only asked where it is.
        nearby={} local asked=0
        for i=1,40 do
            local p=phys(Vector(i,0,0)) p.velocity=vector_origin local e=entity("prop_physics",p.position,{p}) e.velocity=vector_origin
            e.GetPhysicsObjectNum=function(self,k) asked=asked+1 return self.bodies[k+1] end nearby[i]=e
        end
        S.shards=false for i=1,6 do now=i/60 capture(S,n) end check(cooks==0,"dice are pushed by boxes: no shape is asked for")
        asked=0 local rows for i=7,16 do now=i/60 rows=capture(S,n) end
        check(asked==0 and #rows==40,"nothing is asked again: "..asked) local key=rows[5][1]
        local e=nearby[5] local p=e.bodies[1] p.position,e.position=Vector(5,3,0),Vector(5,3,0) now=17/60 rows=capture(S,n)
        check(asked==1 and rows[5][1]==key and rows[5][2].y==3,"what moves is seen in the same frame, as the same thing")
        nearby[7].valid=false rows=capture(S,n) check(#rows==39,"what is gone is gone")
        local before=asked for i=18,80 do now=i/60 rows=capture(S,n) end check(asked-before>=39 and asked-before<=39*3,"and each is looked at again twice a second: "..asked-before)
        S.shards=true for i=81,240 do now=i/60 capture(S,n) end check(cooks==39,"shards meet their shapes, each asked for once: "..cooks)
        S.shards=false nearby={entity("env_sprite",Vector())} nearby[1].GetSolid=function() return 0 end now=300 check(#capture(S,n)==0 and S.candidates==0,"a light is nothing to run into")
        -- A dead body among the dice: between two proper looks one of its bones answers for all of them.
        local bones={} for k=1,17 do bones[k]=phys(Vector(k,0,0)) bones[k].velocity=vector_origin local f=bones[k].GetMass bones[k].GetMass=function(self) asked=asked+1 return f(self) end end
        local doll=entity("prop_ragdoll",Vector(),bones) doll.velocity=vector_origin nearby={doll}
        now=400 capture(S,n) now=400.05 capture(S,n) asked=0
        for i=1,6 do now=400.05+i*.05 rows=capture(S,n) end check(#rows==17 and asked==0,"what lies still is not asked for each bone again: "..asked)
        check(S.quiet and S.again>now-1e-9 and S.again<=now+.1,"nothing moves there: that will do until the next look round")
        bones[17].position,bones[17].velocity=Vector(17,0,3),Vector(0,0,60) now=400.4 rows=capture(S,n) check(asked==17 and rows[17][2].z==3 and not S.quiet,"an arm that is lifted is seen in the same frame")
        -- From far away nobody sees what pushes a die.
        local eye=EyePos EyePos=function() return Vector(20000,0,0) end now=410 rows=capture(S,n) check(#rows==0 and S.quiet,"and nobody is asked who is out of sight") EyePos=eye
    elseif scenario=="scene_air" then
        -- What the game lets everything through is not there for broken glass either (issue 90).
        SOLID_BBOX,SOLID_VPHYSICS=2,6 local asked=0
        local files={["models/grass.mdl"]=true,["models/sofa.mdl"]=true,["models/sofa.phy"]=true,["models/made.mdl"]=true}
        file={Exists=function(path,where) asked=asked+1 check(where=="GAME","asked in the game's own files") return files[path]==true end}
        local function thing(class,model,solid,flags,scripted) local e=entity(class,Vector()) e.velocity=vector_origin
            e.GetModel=function() return model end e.GetSolid=function() return solid end e.IsSolid=function() return solid~=0 and not flags end e.IsScripted=function() return scripted==true end return e end
        local grass=thing("prop_dynamic","models/grass.mdl",6)
        nearby={grass} check(#(capture(S,n) or {})==0 and S.candidates==0,"grass that has no shape is air") local first=asked
        now=.2 capture(S,n) check(asked==first,"a model is asked for once")
        local sofa=thing("prop_dynamic","models/sofa.mdl",6) nearby={grass,sofa} now=.4 check(#capture(S,n)==1,"a sofa beside it is not")
        nearby={thing("prop_dynamic","models/grass.mdl",2)} now=.6 check(#capture(S,n)==1,"what the game stops at its box stays a box")
        nearby={thing("sent_shape","models/made.mdl",6,false,true)} now=.8 check(#capture(S,n)==1,"a script's entity may have a shape of its own")
        nearby={thing("prop_dynamic","models/nowhere.mdl",6)} now=1 check(#capture(S,n)==1,"a model whose files are not seen is not judged")
        nearby={thing("func_brush","*7",1,true)} now=1.2 check(#(capture(S,n) or {})==0,"a wall that is switched off is air")
        nearby={thing("func_brush","*7",1)} now=1.4 check(#capture(S,n)==1,"one that is on is a wall")
        local body=thing("prop_physics","models/grass.mdl",6) body.bodies={phys()} nearby={body} now=1.6 check(#capture(S,n)==1,"with a physics object of its own nothing is asked")
        -- Switched off between two looks round: it is told to be gone and is not there any more, in that picture and the next ones.
        local gone local sync=n.SyncBodies n.SyncBodies=function(rows,dt,list) gone=list return sync(rows,dt) end
        S.Reset() S.carries,S.shards=true,false S.Collision=function() local all={} for _,x in ipairs({-8,8}) do for _,y in ipairs({-8,8}) do for _,z in ipairs({-4,4}) do all[#all+1]=Vector(x,y,z) end end end return {all} end
        local couch=thing("prop_dynamic","models/sofa.mdl",6) nearby={couch}
        local rows for i=0,4 do now=3+i*.2 rows=capture(S,n) end
        local number=rows[1][9] check(#rows==1 and number and S.things[number]==couch and gone==nil,"a couch bears")
        now=3.81 rows=capture(S,n) check(#rows==1 and rows[1][9]==number,"it stands")
        couch.IsSolid=function() return false end now=3.82 rows=capture(S,n) or {}
        check(gone and #gone==1 and gone[1]==number and #rows==0,"told to be gone, and there all the same: "..#rows)
        for i=1,3 do gone=nil now=3.82+i*.01 rows=capture(S,n) or {} check(#rows==0 and gone==nil,"and there again before the next look round") end
        -- Switched on again it is there as before, and is missed when it goes.
        couch.IsSolid=function() return true end now=4 rows=capture(S,n) check(#rows==1 and rows[1][9] and S.things[rows[1][9]]==couch,"on again")
        gone=nil couch.valid=false nearby={} now=4.2 capture(S,n) check(gone and #gone==1,"and gone for good")
    elseif scenario=="scene_bears" then
        -- What loose glass may come to rest on: a crate as its box, a table by its own shape, a lift by what one sees of it from above.
        math.NormalizeAngle=function(a) return (a+180)%360-180 end
        local gone local sync=n.SyncBodies n.SyncBodies=function(rows,dt,list) gone=list return sync(rows,dt) end
        local rays=0
        util={TraceLine=function(t) rays=rays+1 local e=nearby[4] check(t.ignoreworld and t.filter(e) and not t.filter(nearby[1]),"only the lift itself is asked for")
            local i=(rays-1)%25 local at=t.start return {Hit=true,Entity=e,HitNormal=Vector(0,0,1),HitPos=Vector(at.x,at.y,(i<3 and 4 or i==3 and -3 or 1)+e.position.z)} end}
        local function thing(at,volume) local p=phys(at) p.velocity=vector_origin p.volume=volume local e=entity("prop_physics",at,{p}) e.velocity=vector_origin return e end
        local crate,table1,wreck=thing(Vector(0,0,0)),thing(Vector(20,0,0),90),thing(Vector(40,0,0),90)
        wreck.bodies[1].GetMeshConvexes=function() cooks=cooks+1 local all={} for i=1,17 do all[i]={} end return all end -- of too many parts to know it by
        local lift=entity("func_movelinear",Vector(60,0,0)) lift.velocity=vector_origin nearby={crate,table1,wreck,lift}
        S.shards=false local rows=capture(S,n) check(#rows==4 and not rows[1][9] and rays==0 and cooks==0,"a module that knows of none is told as before") S.Reset() nearby={crate,table1,wreck,lift}
        S.carries=true rows=capture(S,n)
        check(#rows==4 and rows[1][9] and rows[1][6]==nil,"a crate bears as its box, and no shape is asked for")
        check(rows[2][6] and #rows[2][6]==1 and rows[2][9] and rows[2][9]~=rows[1][9] and cooks==1,"a table is asked for its shape, and bears")
        check(rows[3][9]==nil and rows[4][9] and rays==25,"a wreck waits its turn; a lift is seen from above")
        check(math.abs(rows[4][2].z+rows[4][4].z-1)<.001 and math.abs(rows[4][2].z-rows[4][4].z+4)<.001,"its floor bears, not the rail round it: "..rows[4][2].z+rows[4][4].z)
        check(not S.quiet,"not all of it is known yet") local number=rows[1][9]
        now=.02 rows=capture(S,n) check(rows[3][6]==nil and rows[3][9]==nil and cooks==2,"what is of too many parts only pushes")
        now=.04 rows=capture(S,n) check(S.quiet and rows[1][9]==number and rows[2][9] and rows[2][6]==nil and rays==25 and cooks==2 and gone==nil,"and that will do: nobody is asked again")
        -- A script moves the lift: it tells no speed, and is seen to move all the same.
        check(not S.Stirs(),"nothing stirs") lift.position=Vector(60,0,2) check(S.Stirs(),"the lift does") now=.06 rows=capture(S,n) check(not S.quiet and math.abs(rows[4][2].z+rows[4][4].z-3)<.001,"a lift without a speed moves")
        now=.08 rows=capture(S,n) check(S.quiet and rays==25,"and stands again")
        -- Where it is drawn, not where its physics object is told to be by then.
        crate.position=Vector(0,1,0) crate.bodies[1].position=Vector(0,3,0) now=.1 rows=capture(S,n) check(rows[1][2].y==1,"what lies on a crate is drawn where the crate is")
        -- Blown up, or taken away: what lay on it is told to fall, at the next look round, also when nothing else is left.
        check(not S.Stirs(),"all of them are where they were told to be") crate.valid=false check(S.Stirs(),"one is gone") nearby={} now=.3 rows=capture(S,n) check(#rows==0 and gone and #gone==1 and gone[1]==number and not S.quiet,"what is gone is told")
        gone=nil now=.5 capture(S,n) check(gone==nil,"once") lift.GetSolid=function() return 0 end now=.7 capture(S,n) check(gone and #gone==1,"and so is what one goes through from now on")
        nearby={thing(Vector(0,0,0))} now=.9 rows=capture(S,n) check(rows[1][9]>number,"another thing has another number")
        S.Reset() check(next(S.things)==nil,"a map's end forgets them")
        -- With shards about shapes are asked for as ever, and what was a box is told by its own shape.
        S.shards=true now=1.1 rows=capture(S,n) check(rows[1][6] and rows[1][9],"a crate by its own shape bears too")
        local doll=entity("prop_ragdoll",Vector(),{phys(),phys()}) nearby={doll} now=1.3 rows=capture(S,n) check(#rows==2 and rows[1][9]==nil,"nobody's body is a floor")
        -- What the server moves has no physics object here: its model's own shape, asked of a copy, once a model; the sixteen largest parts of it.
        local asked={} S.Collision=function(model) asked[#asked+1]=model if model=="models/hollow.mdl" then return nil end
            local all={} for i=1,20 do local w=i==20 and 9 or 1 all[i]={Vector(-w,-w,0),Vector(w,-w,0),Vector(0,w,0),Vector(0,0,w)} end return all end
        local function served(model,x) local e=entity("prop_physics",Vector(x,0,0)) e.velocity=vector_origin e.GetModel=function() return model end return e end
        local desk,twin,hollow=served("models/desk.mdl",0),served("models/desk.mdl",20),served("models/hollow.mdl",40)
        S.shards=false nearby={desk,twin,wreck,hollow} util.TraceLine=function(t) return {Hit=true,HitNormal=Vector(0,0,1),HitPos=Vector(t.start.x,t.start.y,3)} end
        now=1.5 rows=capture(S,n) check(#rows[1][6]==16 and #asked==1 and rows[1][9] and rows[1][6][1][1].x==-9 and rows[1][2]==desk.position,"a desk of the server's bears by its model's shape")
        now=1.52 rows=capture(S,n) check(#rows[2][6]==16 and rows[1][6]==nil and rows[1][9] and #asked==1,"another of the same model costs nothing")
        now=1.54 capture(S,n) now=1.56 capture(S,n) now=1.58 rows=capture(S,n) check(#asked==2 and rows[4][9] and math.abs(rows[4][2].z+rows[4][4].z-3)<.001,"and what has none is taken for what one sees from above")
        now=1.6 rows=capture(S,n) check(S.quiet and #asked==2 and #rows==4,"and then nobody is asked")
        -- What one sees of a model is another matter than its shape: asked for once a model, a snapshot later, as plain numbers. Models too large, or a module of before, go without.
        local seen,sizes={},{["models/desk.vvd"]=9000,["models/ship.vvd"]=900000} file={Size=function(path,realm) check(realm=="GAME","where the game looks") return sizes[path] or -1 end}
        util.GetModelMeshes=function(model) seen[#seen+1]=model return {{triangles={{pos=Vector(0,0,3)},{pos=Vector(1,0,3)},{pos=Vector(0,1,3)}}},{triangles={{pos=Vector(4,0,2)},{pos=Vector(5,0,2)},{pos=Vector(4,1,2)},{pos=Vector(9,9,9)}}}} end
        local flats={} n.AddLooks=function(id,flat) flats[id]=flat return true end
        S.Reset() nearby={served("models/desk.mdl",0),served("models/desk.mdl",20),served("models/ship.mdl",40)} now=2
        rows=capture(S,n) check(rows[1][9] and rows[1][10]==nil and #seen==0 and not S.quiet,"first its shape")
        for i=1,12 do now=2+i*.02 rows=capture(S,n) end check(#seen==1 and seen[1]=="models/desk.mdl" and #flats[1]==18 and flats[1][3]==3 and flats[1][10]==4,"then its looks, once a model: "..#seen)
        check(rows[1][10]==1 and rows[2][10]==1 and rows[3][9] and rows[3][10]==nil and S.quiet,"a ship keeps to its shape, and then nobody is asked")
        -- A large one is read over many snapshots, and never more than a few hundred corners in one.
        local reads,large=0,{} for i=1,4500 do large[i]=setmetatable({},{__index=function(_,k) if k=="pos" then reads=reads+1 return Vector(i%7,i%5,1) end end}) end
        sizes["models/car.vvd"]=100000 util.GetModelMeshes=function() return {{triangles=large}} end nearby={served("models/car.mdl",0)} local most,took=0,0
        for i=1,60 do now=2.5+i*.02 local before=reads rows=capture(S,n) most=math.max(most,reads-before) if rows[1][10] then break end took=i end
        check(rows[1][10]==2 and #flats[2]==13500 and most<=700 and took>=7,"a car in "..took.." snapshots, at most "..most.." corners in one")
        util.GetModelMeshes=function(model) seen[#seen+1]=model return {{triangles={{pos=Vector(0,0,3)},{pos=Vector(1,0,3)},{pos=Vector(0,1,3)}}}} end nearby={served("models/desk.mdl",0),served("models/desk.mdl",20),served("models/ship.mdl",40)}
        S.told,S.looks=1.8e6,{} S.bearing=setmetatable({},{__mode="k"}) for i=1,40 do now=4+i*.02 rows=capture(S,n) end check(#seen==2 and rows[1][9] and rows[1][10]==nil and S.looked==2,"and so do all when there are too many triangles")
    elseif scenario=="scene_caps" then
        local actor=entity("player")
        player={GetAll=function()return {actor}end}
        for i=1,300 do
            local bodies={};for b=1,30 do bodies[b]=phys() end
            nearby[i]=entity("prop_ragdoll",nil,bodies)
        end
        local rows=capture(S,n)
        check(S.candidates==128 and #rows==96 and cooks>=1 and cooks<=2,"candidate/body/new-shape caps")
        check(rows[1][5]==85,"nearby players take priority over a saturated generic entity prefix")
        check(rows[24][1] and rows[25][1],"per-ragdoll bone cap permits other entities")
        check(queries==2 and S.examined==512,"bounded priority prefix prevents additional candidate inspection")
        n.ReadRegions=function()return {}end;now=.2;rows=capture(S,n)
        check(#rows==0 and S.bodies==0,"no live regions means no Source capture")
        S.Reset();check(S.bodies==0 and S.candidates==0,"cleanup clears cached owners")
    elseif scenario=="scene_fallback" then
        local rag=entity("prop_ragdoll",nil,{{valid=false}})
        rag.GetHitBoxCount=function()return 2 end;rag.GetHitBoxBone=function(_,i)return i+10 end
        rag.GetHitBoxBounds=function()return Vector(-2,-2,-6),Vector(2,2,6)end
        rag.GetBoneMatrix=function(_,bone)return {GetTranslation=function()return Vector(0,0,bone)end,GetAngles=function()return Angle(0,45,0)end}end
        local prop=entity("prop_dynamic");prop.angles=Angle(0,90,0)
        local bad=phys(Vector(20,0,0));bad.angles=Angle(0,30,0);bad.GetMeshConvexes=function()return {{ {pos=Vector(0/0,0,0)} }}end
        nearby={rag,prop,entity("prop_physics",nil,{bad})}
        local rows=capture(S,n)
        check(#rows==4 and rows[1][3].y==45 and rows[2][2].z==11,"remote ragdoll follows bone hitboxes")
        check(rows[3][3].y==90,"nonphysics object uses an oriented box")
        check(rows[4][6]==nil and rows[4][4].x==4,"malformed physics convexes retain a coarse box")
        check(rows[4][2].x==20 and rows[4][3].y==30,"a coarse box takes its physics object's world pose")
    elseif scenario=="scene_sweep_bounds" then
        local function moving(x,v)
            local p=phys(Vector(x,0,4));p.velocity=Vector(v,0,0)
            local e=entity("prop_physics",p.position,{p});e.velocity=p.velocity
            return e,p
        end
        local incoming,p=moving(-260,650)
        local away=moving(-260,-650)
        local distant=moving(-450,100000)
        nearby={away,distant,incoming}
        local rows=capture(S,n)
        check(#rows==1 and rows[1][2].x==-260 and rows[1][6]==nil and cooks==0,"sweep sees incoming body but rejects away/distant bodies; no early kick or cooking")
        check(S.fast_candidates==1 and S.fast_bodies==1 and S.fast_boxes==1 and S.peak_bodies==1,"fast capture telemetry")
        local key=rows[1][1]
        incoming.position,p.position=Vector(),Vector();incoming.velocity,p.velocity=Vector(),Vector();now=.02
        rows=capture(S,n)
        check(rows[1][1]==key and rows[1][6]~=nil and cooks==1,"slow mirror upgrades its original box within the ordinary cooking budget")
        check(S.fast_boxes==1 and S.fast_bodies==0,"upgrade keeps identity and does not count another fast box")
        S.Reset();check(S.fast_boxes==0 and S.peak_bodies==0 and S.examined==0,"reset clears fast capture counters")
    else error("unknown scene case") end
else
    SERVER,CLIENT=true,false
    local hooks,receivers={},{}
    hook={Add=function(name,_,fn)hooks[name]=fn end,Remove=function(name)hooks[name]=nil end}
    local message
    net={Receive=function(name,fn)receivers[name]=fn end,
        Start=function(name,unreliable)message={name=name,unreliable=unreliable,fields={}}end,
        WriteVector=function(v)message.fields[#message.fields+1]=v end,
        WriteFloat=function(v)message.fields[#message.fields+1]=v end,
        WriteUInt=function(v)message.fields[#message.fields+1]=v end,
        Send=function(r)message.recipients=r;sends[#sends+1]=message end,SendToServer=forbid,Broadcast=forbid}
    util={AddNetworkString=function()end}
    function RecipientFilter()
        filters=filters+1
        return {pvs={},players={},AddPVS=function(self,p)self.pvs[#self.pvs+1]=p end,AddPlayer=function(self,p)self.players[#self.players+1]=p end}
    end
    game={GetAmmoID=function()return 1 end,GetAmmoPlayerDamage=function()return 12 end,GetAmmoNPCDamage=function()return 9 end}
    local B=dofile(root.."/nlglass/debris_bullets.lua")
    local shooter=entity("player")
    local data={Damage=15,Trace={StartPos=Vector(-100,0,0),HitPos=Vector(100,0,0)},Callback=function()end}
    local original=data.Callback
    local function fire(e)check(hooks.PostEntityFireBullets(e or shooter,data)==nil,"bullet hook never changes the bullet")end
    if scenario=="bullets_filter" then
        fire();check(#sends==0 and filters==0,"no recent breaks means no messages or recipient filters")
        B.Mark(Vector(0,5000,0));fire();check(#sends==0,"rays outside recent glass regions stay local to Source")
        B.Mark(Vector());fire();check(#sends==1,"nearby bullet reaches glass clients")
        local m=sends[1]
        check(m.unreliable and m.name=="nlglass_debris_hit" and #m.fields==4,"bounded unreliable trace payload")
        check(m.fields[2].x==100 and m.fields[3]==15,"ray ends at Source's actual hit, with pellet damage")
        check(#m.recipients.pvs==1 and m.recipients.players[1]==shooter,"PVS plus shooter, never broadcast")
        check(data.Callback==original,"weapon callback remains unchanged")
        data.Damage=0;fire();check(sends[2].fields[3]==12,"zero damage uses ammo metadata")
        data.Attacker=shooter;fire(entity("weapon_pistol"))
        check(sends[3].recipients.players[1]==shooter,"a weapon-fired trace still includes its actual player attacker")
        now=121;fire();check(#sends==3,"expired interest regions forward nothing")
        B.Clear();check(#B.regions==0 and B.sent==0,"cleanup clears recent break interest")
    elseif scenario=="bullets_go_on" then
        -- Behind a window one is hit: the way beyond a pane is a second bullet, a tick later.
        local timers,tick={},5;timer={Simple=function(_,fn)timers[#timers+1]=fn end}
        engine={TickCount=function()return tick end};vector_origin=Vector()
        local function flush() tick=tick+1;local list=timers;timers={};for _,fn in ipairs(list)do fn()end end
        local shots={}
        local state={all=false,def={kind="annealed",thickness=1}}
        local pane=entity("nlglass_pane");pane.NLGlassID=7
        NLGlass.Server={byEntity={[pane]={state=state}}}
        -- What the engine gives each hook (server.dll of both engine lines): the way it is fired with to the first, what became
        -- of it to the second. Callback, Distance and HullSize are never in the second.
        data={AmmoType="Pistol",Tracer=1,Damage=10,Force=2,Attacker=shooter,Inflictor=shooter,TracerName="",
            Trace={StartPos=Vector(-100,0,0),HitPos=Vector(0,0,0),Entity=pane}}
        local info={Distance=1000}
        local function shoot() if hooks.EntityFireBullets then check(hooks.EntityFireBullets(shooter,info)==nil,"it only listens") end;hooks.PostEntityFireBullets(shooter,data) end
        shooter.FireBullets=function(self,bullet)
            shots[#shots+1]=bullet
            check(self==shooter and bullet.Num==1 and bullet.Tracer==0 and bullet.IgnoreEntity==pane,"one bullet from the same hand, never at the same pane")
        end
        local grains=0;NLGlass.Server.Grain=function(at,position)check(at==pane and position==data.Trace.HitPos,"the pane, and where on it");grains=grains+1 end
        shoot();check(grains==1,"the pane hears of each grain of a shot before its damage");NLGlass.Server.Grain=nil;shots={}
        check(#shots==0,"not inside the shot itself: the hole and its damage come first");flush()
        check(#shots==1 and math.abs(shots[1].Damage-8.5)<1e-9 and shots[1].AmmoType=="Pistol" and math.abs(shots[1].Force-1.7)<1e-9,"a little weaker")
        check(math.abs(shots[1].Src.x-1.5)<1e-9 and math.abs(shots[1].Dir.x-1)<1e-9 and shots[1].Distance==900,"from the far side, the same way, no farther than it would have flown")
        info.Distance=60;shoot();flush();check(#shots==1,"a knife made of a bullet ends where its reach does")
        info.Distance=1000;info.Callback=function()end;shoot();flush();check(#shots==1,"a weapon with a callback reckons with walls itself")
        info.Callback=function()end;hooks.EntityFireBullets(shooter,info);info.Callback=nil;shoot();flush()
        check(#shots==1,"and so does the plain bullet it fires from inside that callback")
        shoot();flush();check(#shots==2,"a tick later that is forgotten")
        -- Another add-on answered the first hook, so that ours never heard of the shot: only the engine's weapons go on.
        local weapon=entity("weapon_pistol");weapon.IsScripted=function()return false end;shooter.GetActiveWeapon=function()return weapon end
        tick=tick+1;hooks.PostEntityFireBullets(shooter,data);flush();check(#shots==3,"a weapon of the engine has no callback")
        weapon.IsScripted=function()return true end;hooks.PostEntityFireBullets(shooter,data);flush();check(#shots==3,"of a scripted one nobody knows");shooter.GetActiveWeapon=nil
        state.def.kind="tempered";shoot();flush();check(#shots==3,"tempered glass that stands has stopped it")
        state.all=true;shoot();flush();check(#shots==4,"the round that bursts it goes on");state.def.kind="annealed"
        NLGlass.Server.byEntity[pane]=nil;shoot();flush();check(#shots==5,"also when the last of the pane went with it")
        data.Trace.Entity=entity("prop_physics");shoot();flush();check(#shots==5,"other things stop a bullet as ever");data.Trace.Entity=pane
        pane.kind="func_breakable";shoot();flush();check(#shots==5,"the engine lets bullets through its own glass");pane.kind="nlglass_pane"
        data.Damage=.5;shoot();flush();check(#shots==5,"a harmless round stays outside");data.Damage=10
        -- Pane behind pane behind pane: bounded in depth and in number.
        local depth=0;info.Distance=nil
        shooter.FireBullets=function(self,bullet) depth=depth+1;check(depth<20,"no endless flight");data.Damage=bullet.Damage;shoot() end
        shoot();for _=1,30 do flush()end;check(depth==3,"three panes at most: "..depth)
        shooter.FireBullets=function()shots[#shots+1]=1 end;data.Damage=10;shots={}
        for _=1,60 do shoot()end;flush();check(#shots==16,"sixteen in one tick: "..#shots)
        shoot();shooter.valid=false;flush();check(#shots==16,"nobody left to have fired it")
    elseif scenario=="bullets_rate" then
        B.Mark(Vector())
        for _=1,100 do fire()end
        check(#sends==8 and B.limited==92,"per-firing-entity burst cap")
        now=1;for _=1,30 do fire()end;check(#sends==16,"per-entity token bucket refills only to its burst")
        B.Clear();B.Mark(Vector());sends={}
        for _=1,5 do local other=entity("player");for _=1,8 do fire(other)end end
        check(#sends==32,"global burst cap across shooters")
        for i=1,100 do B.Mark(Vector(i*256,0,0))end
        check(#B.regions==32,"recent-break region ring stays bounded")
        B.Clear();B.Mark(Vector(5000,0,0))
        local inspected=0
        B.regions[1].origin=setmetatable({}, {__index=function(_,key)inspected=inspected+1;return key=="x" and 5000 or 0 end})
        local beforeFilters=filters
        for _=1,300 do fire()end
        check(inspected==0 and filters-beforeFilters==64,"bounded region inspection uses numbers, never Source components")
    elseif scenario=="bullets_interest" then
        local a,b=entity("player"),entity("player")
        local function interest(ply,center,count,radius,bits)
            net.ReadUInt=function()return count or 1 end
            net.ReadVector=function()return center end
            net.ReadFloat=function()return radius or 600 end
            -- As in game: a compressed vector (3-66 bits) and a 32-bit float per region.
            receivers.nlglass_debris_interest(bits or (6+(count or 1)*(54+32)),ply)
        end
        interest(a,Vector());interest(b,Vector(10000,0,0))
        check(B.HasInterest() and B.clients[a] and B.clients[b],"each client owns a separate bounded interest lease")
        for i=1,65 do
            now=i*2;interest(a,Vector());interest(b,Vector(10000,0,0))
            if i==30 or i==65 then
                local before=#sends;fire()
                check(#sends==before+1,"renewed live-piece interest survives 60 and 130 seconds")
                local seenA,seenB=false,false
                for _,p in ipairs(sends[#sends].recipients.players)do seenA=seenA or p==a;seenB=seenB or p==b end
                check(seenA and not seenB and #sends[#sends].recipients.pvs==0,"only the client whose local pieces overlap receives a long-lived hit")
            end
        end
        now=132;interest(a,Vector(10000,0,0));local before=#sends;fire();check(#sends==before,"displaced local piles replace their old regions")
        now=140;fire();check(#sends==before and not B.HasInterest(),"lost leases expire and stop forwarding")
        interest(a,Vector(),33,600,4200);check(not B.clients[a],"too many regions refused")
        interest(a,Vector(),1,600,6+35);check(B.clients[a] and #B.clients[a].regions==1,"the smallest real update (a zero vector) is accepted")
        B.clients[a]=nil;interest(a,Vector(),1,600,6+34);check(not B.clients[a],"an update shorter than one region is refused")
        interest(a,Vector(0/0,0,0));check(not B.clients[a],"nonfinite regions refused")
        interest(a,Vector());local saved=B.clients[a];interest(a,Vector(10000,0,0))
        check(B.clients[a]==saved,"rapid interest updates cannot replace an accepted lease")
        now=142;interest(a,Vector(),0);check(#B.clients[a].regions==0,"explicit empty interest clears local demand")
    elseif scenario=="bullets_visibility" then
        -- R19 (glass F-01): a claimed region alone never reveals a shot the player could not see.
        net.ReadUInt=function()return 1 end
        net.ReadVector=function()return Vector() end
        net.ReadFloat=function()return 600 end
        -- A modified client far from the fight claims interest around it.
        local far=entity("player",Vector(20000,0,0));far.sees=function(p)return p.x>10000 end
        receivers.nlglass_debris_interest(6+54+32,far)
        check(B.clients[far] and B.HasInterest(),"the claim itself is accepted as before")
        local function recipient()
            local before=#sends;now=now+.5;fire()
            if #sends==before then return false end
            for _,p in ipairs(sends[#sends].recipients.players)do if p==far then return true end end
            return false
        end
        check(not recipient() and B.sent==0,"outside the player's PVS and far away: nothing is sent at all")
        far.sees=function(p)return p.x>=100 end
        check(recipient(),"a hit in the player's PVS is forwarded")
        far.sees=function(p)return p.x<=-100 end
        check(recipient(),"a shot starting in the player's PVS is forwarded")
        far.sees=function(p)return math.abs(p.x)<1 end
        check(recipient(),"a path passing the claimed region in the player's PVS is forwarded, with both ends hidden")
        far.sees=function()return false end
        far.position=Vector(500,500,0)
        check(recipient(),"a path within 1,024 units of the player's eyes is forwarded")
        far.position=Vector(900,900,0)
        check(not recipient(),"beyond 1,024 units and outside the PVS it is not")
        far.position=Vector(20000,0,0);far.view=entity("gmod_cameraprop",Vector(0,300,0))
        far.view.sees=function()return true end
        check(recipient(),"the PVS of the player's view entity (a camera) counts")
        far.view=nil
        check(not recipient() and pvsTests>0,"without the camera the shot stays hidden")
        -- The recent-break bridge is server-placed and keeps using the engine's PVS filter.
        B.Mark(Vector());local before=#sends;now=now+.5;fire()
        check(#sends==before+1 and #sends[#sends].recipients.pvs==1,"the recent-break PVS bridge is unchanged")
    elseif scenario:match("^melee_") then
        local timers={};timer={Simple=function(_,fn)timers[#timers+1]=fn end}
        local function flush() local list=timers;timers={};for _,fn in ipairs(list)do fn()end end
        local w={valid=true,Primary={Damage=31},nextFire=0,class="weapon_crowbar",GetClass=function(self)return self.class end,
            GetHoldType=function()return "melee2"end,GetNextPrimaryFire=function(self)return self.nextFire end}
        shooter.GetActiveWeapon=function()return w end;shooter.GetShootPos=function()return Vector()end
        shooter.GetAimVector=function()return Vector(1,0,0)end
        IN_ATTACK,IN_ATTACK2,PLAYERANIMEVENT_ATTACK_PRIMARY,PLAYERANIMEVENT_ATTACK_SECONDARY=1,2,0,1
        local command={KeyDown=function(_,key)return key==IN_ATTACK end}
        local lastData,lastResult,clipBlocked,clipQueries
        clipQueries=0
        util.TraceLine=function(data)
            clipQueries=clipQueries+1
            lastData=data;lastResult={HitPos=data.endpos,StartPos=data.start,Hit=false}
            if clipBlocked then lastResult.StartSolid=true end
            if scenario=="melee_swep" then lastResult.HitPos=Vector(data.endpos.x==30 and 22 or 30,0,0);lastResult.Hit=true end
            return lastResult
        end
        util.TraceHull=util.TraceLine
        NLGlass.Config={Hook=function(name,_,fn) return function(on) hooks[name]=on and fn or nil end end}
        B.Mark(Vector());local M=dofile(root.."/nlglass/debris_melee.lua");M.Listen(true)
        if scenario=="melee_stock" then
            hooks.StartCommand(shooter,command);check(#sends==0,"ready command alone is not a swing")
            now=.02;w.nextFire=.5;hooks.StartCommand(shooter,command)
            check(#sends==1 and sends[1].fields[4]==6,"successful stock crowbar swing forwards a bounded volume")
            hooks.DoAnimationEvent(shooter,PLAYERANIMEVENT_ATTACK_PRIMARY)
            check(#sends==1,"animation and cooldown observations do not duplicate a stock swing")
            now=.6;w.class="weapon_stunstick";w.nextFire=0;hooks.StartCommand(shooter,command)
            now=.62;w.nextFire=1;hooks.StartCommand(shooter,command)
            check(#sends==2 and sends[2].fields[3]==40,"stunstick uses its own melee damage")
            local other=entity("player");other.GetActiveWeapon=shooter.GetActiveWeapon
            other.GetShootPos,other.GetAimVector=shooter.GetShootPos,shooter.GetAimVector
            now=.8;hooks.DoAnimationEvent(other,PLAYERANIMEVENT_ATTACK_PRIMARY);hooks.StartCommand(other,command)
            check(#sends==3,"an animation before the first command initializes a complete stock swing state")
            now=1.1;clipBlocked=true;hooks.DoAnimationEvent(other,PLAYERANIMEVENT_ATTACK_PRIMARY)
            check(#sends==3,"stock melee cannot cross a solid start in the Source clipping volume")
            clipBlocked=false;B.Clear();B.Mark(Vector(5000,0,0));local before=clipQueries
            for _=1,100 do
                local p=entity("player");p.GetActiveWeapon=shooter.GetActiveWeapon;p.GetShootPos=shooter.GetShootPos;p.GetAimVector=shooter.GetAimVector
                hooks.DoAnimationEvent(p,PLAYERANIMEVENT_ATTACK_PRIMARY)
            end
            check(clipQueries-before<=32 and M.limited>0,"Source melee clipping queries obey their own global burst cap even outside recipient regions")
        else
            w.class="weapon_trace_melee";hooks.StartCommand(shooter,command)
            local input={start=Vector(),endpos=Vector(90,0,0),filter=shooter,mins=Vector(-8,-8,-8),maxs=Vector(8,8,8)}
            local result=util.TraceHull(input)
            check(result==lastResult and lastData==input and result.HitPos.x==30,"SWEP receives the same real trace object and input")
            input.start.x,result.HitPos.x=900,1000
            flush()
            check(#sends==1 and sends[1].fields[2].x==22 and sends[1].fields[4]==8,"the native volume is conservatively re-clipped by Source while the SWEP's own hit stays unchanged")
            check(result.HitPos.x==1000,"deferred observation owns copies and never overwrites a weapon's reused vectors")
            input.start.x=0
            util.TraceLine(input);flush();check(#sends==1,"duplicate melee traces in the same swing are coalesced")
            now=.8;util.TraceLine(input);flush();check(#sends==1,"traces outside an attack window do not become melee")
            now=.9;hooks.StartCommand(shooter,command);input.endpos=Vector(10000,0,0);util.TraceLine(input)
            check(#sends==1,"unrelated long traces are ignored")
            now=1.1;w.class="weapon_fists";w.Primary={};w.HitDamage={8,12};hooks.StartCommand(shooter,command)
            input.endpos=Vector(48,0,0);input.mins,input.maxs=nil,nil;util.TraceLine(input)
            input.mins,input.maxs=Vector(-10,-10,-8),Vector(10,10,8);util.TraceHull(input);flush()
            check(#sends==2 and sends[2].fields[4]==10 and sends[2].fields[3]==10,"fists' line-then-hull pattern keeps the final wider trace and configured damage")
            -- Another add-on's bullet callback traces with a function filter (R9: universal bullet
            -- penetration); IsValid would index it. Filter tables may hold class names or numbers.
            now=1.3;hooks.StartCommand(shooter,command)
            local before=#sends
            for _,filter in ipairs({function()return true end,{function()end,"prop_physics",7,true},7,"player"}) do
                local data={start=Vector(),endpos=Vector(40,0,0),filter=filter}
                local ok,traced=pcall(util.TraceLine,data)
                check(ok and traced==lastResult,"any trace filter passes through and returns the caller's own result")
            end
            flush();check(#sends==before and (M.errors or 0)==0,"filters that name no player are skipped without errors")
            input.filter={function()end,shooter};input.endpos=Vector(44,0,0);util.TraceLine(input);flush()
            check(#sends==before+1,"a player after a function in a filter table is still found")
        end
        M.Stop();local observed=M.observed
        util.TraceLine({start=Vector(),endpos=Vector(50,0,0),filter=shooter})
        check(M.observed==observed,"stop restores trace adapters without gameplay writes")
    elseif scenario=="bullets_client_interest" then
        CLIENT,SERVER=true,false;local updates=0
        net.SendToServer=function()updates=updates+1 end
        local C=dofile(root.."/nlglass/debris_bullets.lua")
        local reads=0;local n={ReadRegions=function()reads=reads+1;return {{{0,0,0},{512,512,512}}}end}
        C.Update(n,false);check(updates==0 and reads==0,"empty clients send no demand")
        C.Update(n,true);check(updates==1 and reads==1,"first live pieces register immediately")
        for i=1,60 do now=i*.01;C.Update(n,true)end
        check(updates==1,"interest polling is cheap between two-second refreshes")
        now=61;C.Update(n,true);check(updates==2,"settled long-lived pieces renew their lease")
        C.Update(n,false);check(updates==3 and reads==2,"cleanup/master off sends an empty update without querying pieces")
        C.Update(n,false);check(updates==3,"empty update is not repeated")
    elseif scenario=="bullets_client" then
        CLIENT,SERVER=true,false;NLGlassDebris={Ray=function(...)_G.got={...}end}
        dofile(root.."/nlglass/debris_bullets.lua")
        local read=0;net.ReadVector=function()read=read+1;return read==1 and data.Trace.StartPos or data.Trace.HitPos end
        net.ReadFloat=function()return 15 end
        net.ReadUInt=function()return 0 end
        receivers.nlglass_debris_hit()
        check(got[1].x==-100 and got[2].x==100 and got[3]==15,"client routes one authoritative trace without predicted duplication")
        check(#sends==0,"client sends no interaction network requests")
    else error("unknown bullet case") end
end
print(string.format("interaction %s OK (%d assertions)",scenario,checks))
