-- MIT. Execute the actual G1-A server, wire protocol, entity, tool, menu and client with GMod mocks.
local root,scenario=arg[1],arg[2]
local ffi=require("ffi")
local now=os.clock
if ffi.os=="Windows" then
    ffi.cdef("int QueryPerformanceCounter(int64_t*); int QueryPerformanceFrequency(int64_t*);")
    local tick,freq=ffi.new("int64_t[1]"),ffi.new("int64_t[1]")
    ffi.C.QueryPerformanceFrequency(freq) local frequency=tonumber(freq[0])
    now=function() ffi.C.QueryPerformanceCounter(tick) return tonumber(tick[0])/frequency end
end
local function check(v,msg) assert(v,msg) end
local function near(a,b,msg) assert(math.abs(a-b)<0.01,(msg or "near")..": "..a.." / "..b) end
local Vec={} Vec.__index=Vec
local function Vector(x,y,z) return setmetatable({x=x or 0,y=y or 0,z=z or 0},Vec) end
function Vec.__add(a,b) return Vector(a.x+b.x,a.y+b.y,a.z+b.z) end
function Vec.__sub(a,b) return Vector(a.x-b.x,a.y-b.y,a.z-b.z) end
function Vec.__unm(a) return Vector(-a.x,-a.y,-a.z) end
function Vec.__mul(a,b) if type(a)=="number" then a,b=b,a end return Vector(a.x*b,a.y*b,a.z*b) end
function Vec.__div(a,b) return a*(1/b) end
function Vec:Dot(b) return self.x*b.x+self.y*b.y+self.z*b.z end
function Vec:Cross(b) return Vector(self.y*b.z-self.z*b.y,self.z*b.x-self.x*b.z,self.x*b.y-self.y*b.x) end
function Vec:LengthSqr() return self:Dot(self) end
function Vec:Length() return math.sqrt(self:LengthSqr()) end
function Vec:GetNormalized() local l=math.sqrt(self:LengthSqr()) return l>0 and self/l or Vector() end
local function angle(u,v,n) return {u=u or Vector(1,0,0),v=v or Vector(0,1,0),n=n or Vector(0,0,1),Up=function(self) return self.n end} end
local zero=angle()
function Vec:AngleEx(normal) local u=self:GetNormalized() local n=normal:GetNormalized() return angle(u,n:Cross(u),n) end
local function rotate(p,a) return a.u*p.x+a.v*p.y+a.n*p.z end
local function inverse(p,a) return Vector(p:Dot(a.u),p:Dot(a.v),p:Dot(a.n)) end
local function LocalToWorld(p,pa,o,a) return o+rotate(p,a),angle(rotate(pa.u,a),rotate(pa.v,a),rotate(pa.n,a)) end
local function WorldToLocal(p,pa,o,a) return inverse(p-o,a),angle(inverse(pa.u,a),inverse(pa.v,a),inverse(pa.n,a)) end
local function Color(r,g,b,a) return {r=r,g=g,b=b,a=a or 255} end
local function valid(e) return type(e)=="table" and e.valid~=false and e.valid~=nil end
local function clamp(x,a,b) return math.max(a,math.min(b,x)) end
local entities,classes,nextEntity={}, {},0
local function realm(server)
    local e=setmetatable({},{__index=_G}) e._G=e
    e.SERVER,e.CLIENT=server,not server
    e.Vector,e.Color,e.Angle=Vector,Color,function() return zero end
    e.angle_zero,e.color_white=zero,Color(255,255,255)
    e.transforms,e.classLookups,e.matrices=0,0,0
    e.LocalToWorld=function(...) e.transforms=e.transforms+1 return LocalToWorld(...) end
    e.WorldToLocal=WorldToLocal
    e.IsValid=valid e.math=setmetatable({Clamp=clamp,Round=function(x) return math.floor(x+0.5) end},{__index=math})
    e.FCVAR_ARCHIVE,e.FCVAR_REPLICATED,e.FCVAR_NOTIFY=1,2,4
    e.MOVETYPE_NOCLIP,e.MOVETYPE_OBSERVER=8,10 e.MOVETYPE_NONE,e.SOLID_VPHYSICS,e.TRANSMIT_ALWAYS,e.RENDERGROUP_TRANSLUCENT=0,6,2,1
    e.DMG_BULLET,e.DMG_BUCKSHOT,e.DMG_BLAST,e.DMG_CRUSH,e.DMG_CLUB,e.DMG_PHYSGUN=2,4,8,16,32,64
    e.RENDERMODE_NONE=10
    e.changed={} e.cvars_library=true
    e.player={GetAll=function() local list={} for _,ent in pairs(entities) do if valid(ent) and ent.flags.player then list[#list+1]=ent end end return list end}
    e.TOP,e.FILL=1,5
    e.tick,e.time=100,10 e.queue={} e.out={} e.receivers={} e.cvars={}
    e.game={SinglePlayer=function()return true end,IsDedicated=function()return false end}
    function e.CurTime() return e.time end
    e.SysTime=now e.frames=0
    function e.FrameNumber() return e.frames end
    e.engine={TickCount=function() return e.tick end,TickInterval=function() return 1/66 end}
    e.MASK_PLAYERSOLID=123
    e.file={Exists=function(path)
        if path:match("^materials/nlglass/") then return e.traced~=false end -- the package's tag textures
        local f=io.open(root.."/"..path,"r") if f then f:close() return true end return false
    end}
    e.file.Find=function(pattern)
        if pattern=="nlglass/debris*.lua" then return {"debris.lua","debris_render.lua"} end
        if pattern=="nlglass/world*.lua" then return {"world.lua","world_cache.lua"} end
        return {}
    end
    function e.include(path)
        -- G1-B's manager has its own harness (glass_debris_harness.lua); here the public-API stub stands in.
        if (path:match("^nlglass/debris") and path~="nlglass/debris_blast.lua") or path:match("^nlglass/world") then return nil end
        return assert(setfenv(assert(loadfile(root.."/"..path)),e))()
    end
    e.sentFiles={}
    function e.AddCSLuaFile(path) e.sentFiles[#e.sentFiles+1]=path end
    local function convar(name,value)
        local c={value=tostring(value)}
        function c:GetFloat() return tonumber(self.value) or 0 end
        function c:GetString() return self.value end
        function c:GetBool() return self.value~="0" end
        function c:GetInt() return math.floor(self:GetFloat()) end
        function c:SetString(v) self.value=tostring(v) end
        e.cvars[name]=c return c
    end
    e.CreateConVar=function(name,value,flags,help,lo,hi)
        local old=e.cvars[name]
        if old then return old end
        local c=convar(name,value) c.flags,c.lo,c.hi=flags,lo,hi return c
    end
    e.CreateClientConVar=convar
    function e.GetConVar(name) return e.cvars[name] end
    e.commands={}
    function e.RunConsoleCommand(name,value) e.commands[#e.commands+1]={name,value} convar(name,value) end
    local namedTimers={}
    e.late={} -- what waits for half a second or more runs only when the scenario lets the time pass
    e.timer={Simple=function(delay,f)
        if delay>=0.5 then e.late[#e.late+1]={e.time+delay,f} else e.queue[#e.queue+1]=f e.wait=math.max(e.wait or 0,delay) end
    end,Create=function(name,_,_,f)
        namedTimers[name]=f e.queue[#e.queue+1]=function() if namedTimers[name]==f then namedTimers[name]=nil f() end end
    end,Remove=function(name) namedTimers[name]=nil end,Exists=function(name) return namedTimers[name]~=nil end}
    function e.pass(seconds)
        e.time=e.time+seconds
        for i=#e.late,1,-1 do if e.late[i][1]<=e.time then local f=table.remove(e.late,i)[2] f() end end
        e.flush()
    end
    function e.flush()
        for round=1,20 do
            local q=e.queue e.queue={} if #q==0 then return end
            if (e.wait or 0)<1 then e.time=e.time+(e.wait or 0) end e.wait=0 -- the longest wait of a round has passed
            for _,f in ipairs(q) do f() end
        end
        error("timer loop")
    end
    e.hooks={}
    e.hook={Add=function(name,id,f) e.hooks[name]=e.hooks[name] or {} e.hooks[name][id]=f end,Remove=function(name,id) if e.hooks[name] then e.hooks[name][id]=nil end end}
    function e.run(name,...)
        for _,f in pairs(e.hooks[name] or {}) do local r=f(...) if r~=nil then return r end end
    end
    e.hook.Run=e.run
    function e.frame() e.frames=e.frames+1 e.run("Think") end
    e.util={AddNetworkString=function() end,Effect=function() e.effects=(e.effects or 0)+1 end,
        TraceHull=function(t) e.lastTrace=t return e.traceResult or {Hit=false} end}
    e.util.BlastDamage=function(...)e.lastBlast={...};return "original-blast",17 end
    e.util.BlastDamageInfo=function(...)e.lastBlastInfo={...};return "original-info" end
    e.gameevent={Listen=function(name) check(name=="break_breakable","engine break event subscribed") end}
    e.Entity=function(i) return entities[i] end e.Player=function(id) return entities[id] end
    e.LocalPlayer=function() return e.player end
    e.ErrorNoHalt=function(text) e.errorText=text end
    local net={}
    function net.Start(name) e.writing={name=name,tokens={},bits=0} end
    local function write(kind,value,bits)
        if kind=="UInt" or kind=="Int" then
            check(value==math.floor(value),"integer wire field")
            check(kind=="UInt" and value>=0 and value<2^bits or kind=="Int" and value>=-2^(bits-1) and value<2^(bits-1),"wire field bound")
        end
        e.writing.tokens[#e.writing.tokens+1]={kind,value,bits}
        e.writing.bits=e.writing.bits+(bits or (kind=="Vector" and 96 or kind=="Angle" and 48 or kind=="String" and (#value+1)*8 or 32))
    end
    for _,name in ipairs({"UInt","Int","Bool","Vector","Angle","String","Float"}) do
        net["Write"..name]=function(value,bits)
            if name=="Float" then value=tonumber(ffi.new("float",value)) end
            if name=="Vector" then value=Vector(value.x,value.y,value.z) end
            write(name,value,bits or (name=="Bool" and 1 or nil))
        end
        net["Read"..name]=function(bits)
            e.readAt=e.readAt+1 local t=e.reading.tokens[e.readAt]
            check(t and t[1]==name,"wire order: expected "..name)
            if bits then check(t[3]==bits,"wire field width") end
            return t[2]
        end
    end
    local function send(target) e.writing.target=target e.out[#e.out+1]=e.writing e.writing=nil end
    net.Send,net.Broadcast,net.SendToServer,net.SendPVS=send,send,send,function() send() end
    -- As GMod: the size of the message being written (this double's bit counts, rounded up).
    function net.BytesWritten() return math.ceil(e.writing.bits/8),e.writing.bits end
    net.Receive=function(name,f) e.receivers[name]=f end
    e.net=net
    function e.deliver(packet,ply,allowUnread)
        e.reading,e.readAt=packet,0
        check(e.receivers[packet.name],"handler "..packet.name)
        e.receivers[packet.name](packet.bits,ply)
        if not allowUnread then check(e.readAt==#packet.tokens,"all wire fields consumed: "..packet.name) end
    end
    e.ents={FindByClass=function(class)
        local pattern="^"..class:gsub("%*",".*").."$"
        local found={} for _,ent in pairs(entities) do if valid(ent) and ent.class:match(pattern) then found[#found+1]=ent end end return found
    end}
    e.scripted_ents={Register=function(def,name) classes[name]=def end,IsBasedOn=function(name,base)
        while classes[name] do name=classes[name].Base if name==base then return true end end return false
    end}
    e.duplicator={modifiers={},RegisterEntityModifier=function(name,f) e.duplicator.modifiers[name]=f end,
        StoreEntityModifier=function(ent,name,data) ent.modifier={name,data} end}
    e.cleanup={Add=function() end} e.undo={Create=function() end,AddEntity=function() end,SetPlayer=function() end,Finish=function() end}
    e.language={Add=function(key,text) e.phrases=e.phrases or {} e.phrases[key]=text end}
    e.concommand={Add=function(name,f) e.console=e.console or {} e.console[name]=f end}
    e.spawnmenu={AddToolMenuOption=function(...) e.menuArgs={...} end}
    local function panel()
        local p={controls={},texts={}}
        function p:Help(text) self.texts[#self.texts+1]=text end
        local function control(self,label,cvar)
            local c={label=label,cvar=cvar,choices={}}
            function c:SetValue(value) self.value=value end function c:GetChecked() return self.value==1 end function c:SetEnabled(value) self.enabled=value end
            function c:AddChoice(text,value,selected) self.choices[#self.choices+1]={text,value,selected} end
            function c:ChooseOptionID(index) self.selected=index end
            self.controls[#self.controls+1]=c return c
        end
        function p:NumSlider(label,cvar,lo,hi,decimals)
            local c=control(self,label,cvar) c.lo,c.hi,c.decimals=lo,hi,decimals return c
        end
        p.CheckBox,p.ComboBox,p.Button=control,control,control
        return p
    end
    e.panel=panel
    e.sound={Play=function() e.sounds=(e.sounds or 0)+1 end}
    e.EffectData=function() return {SetOrigin=function() end,SetNormal=function() end} end
    e.materials={}
    e.Material=function(name) return name end
    e.CreateMaterial=function(name,shader,parameters) e.materials[name]={shader=shader,parameters=parameters} return name end
    e.meshBuilds=0 e.meshDraws=0 e.meshDestroys=0
    e.Mesh=function()
        return {BuildFromTriangles=function(self,t) self.triangles=t e.meshBuilds=e.meshBuilds+1 end,
            Draw=function() e.meshDraws=e.meshDraws+1 end,Destroy=function() e.meshDestroys=e.meshDestroys+1 end}
    end
    -- The mesh library, with the numbers our uploads give it: every vertex complete, whole triangles, no mesh begun twice.
    e.MATERIAL_TRIANGLES,e.MATERIAL_QUADS=2,7
    local current
    e.mesh={Begin=function(m,kind,count)
            check(not current and (kind==2 or kind==7) and count>=1 and count<=32767/(kind==2 and 3 or 4),"one mesh at a time, whole triangles, within the library's bound")
            current={mesh=m,left=count*(kind==2 and 3 or 4),list={}}
        end,
        Position=function(x,y,z) check(x==x and y==y and z==z and math.abs(x)+math.abs(y)+math.abs(z)<1e6,"finite position") current.pos=Vector(x,y,z) end,
        Normal=function(x,y,z) check(math.abs(x*x+y*y+z*z-1)<0.01,"unit normal") current.normal=Vector(x,y,z) end,
        TexCoord=function(stage,u,v) check(stage==0 and u==u and v==v,"texture coordinates") current.u,current.v=u,v end,
        Color=function(r,g,b,a) current.color={r,g,b,a} end,
        AdvanceVertex=function()
            check(current.pos and current.normal and current.u and current.color,"a whole vertex")
            current.list[#current.list+1]={pos=current.pos,normal=current.normal,u=current.u,v=current.v} current.left=current.left-1
            current.pos,current.normal,current.u,current.color=nil,nil,nil,nil
        end,
        End=function() check(current.left==0,"as many vertices as announced") current.mesh.triangles=current.list e.meshBuilds=e.meshBuilds+1 current=nil end}
    e.Matrix=function() e.matrices=e.matrices+1 return {SetTranslation=function(self,p) self.origin=p end,SetAngles=function() end} end
    e.cam={PushModelMatrix=function(m) e.drawOrigin=m.origin end,PopModelMatrix=function() end}
    e.EyePos=function() return e.eye or Vector(0,0,150) end
    e.EyeVector=function() return e.look or Vector(0,0,-1) end
    e.render={SetMaterial=function() end,SetBlend=function() end,SetColorModulation=function() end}
    e.debris={} e.impulses={} e.events={} e.clears=0
    e.NLGlassDebris=setmetatable({Spawn=function(frame,pieces) e.debris[#e.debris+1]={frame=frame,pieces=pieces} e.events[#e.events+1]="spawn" end,
        Impulse=function(o,r,s) e.impulses[#e.impulses+1]={o,r,s} e.events[#e.events+1]="impulse" end,Clear=function() e.clears=e.clears+1 end,
        Sheet=function(r,impact) e.sheets=(e.sheets or 0)+1 return e.sheet end,
        Count=function() return #e.debris end,Backend=function() return "none" end,
        Prepare=function() e.prepares=(e.prepares or 0)+1 end},
        {__index=function(_,key) error("private debris API accessed: "..key) end})
    return e
end
local sv=realm(true)
local E={}
local function newEntity(class,options)
    options=options or {} nextEntity=nextEntity+1
    local ent={class=class,id=nextEntity,valid=true,pos=options.pos or Vector(),angles=options.angles or zero,
        velocity=options.velocity or Vector(),color=Color(255,255,255),phys=options.phys,surfaces=options.surfaces,
        flags=options.flags or {},admin=options.admin,inputs={}}
    setmetatable(ent,{__index=function(_,key)
        local def=classes[class]
        while def do if def[key]~=nil then return def[key] end def=classes[def.Base] end
        return E[key]
    end})
    entities[ent.id]=ent return ent
end
function E:GetClass() sv.classLookups=sv.classLookups+1 return self.class end function E:EntIndex() return self.id end
function E:GetPhysicsObject() return self.phys end
function E:GetPos() return self.pos end function E:SetPos(v) self.pos=v end
function E:GetAngles() return self.angles end function E:SetAngles(v) self.angles=v end
function E:GetColor() return self.color end function E:SetColor(v) self.color=v end
function E:GetVelocity() return self.velocity end function E:WorldSpaceCenter() return self.pos end
function E:GetBaseVelocity() return self.baseVelocity or Vector() end
function E:GetCollisionBounds() return Vector(-16,-16,-16),Vector(16,16,16) end
function E:LocalToWorld(p) return LocalToWorld(p,zero,self.pos,self.angles) end
function E:GetBrushSurfaces() return self.surfaces end
function E:SetModel(m) self.model=m end function E:GetModel() return self.model end
function E:SetMoveType(v) self.moveType=v end function E:SetSolid(v) self.solid=v end
function E:SetRenderMode(v) self.renderMode=v end function E:GetParent() return self.parent end
function E:SetNotSolid(v) self.notSolid=v end function E:SetNoDraw(v) self.noDraw=v end
function E:SetTrigger(v) self.trigger=v end function E:UseTriggerBounds(v) self.triggerBounds=v end
function E:EnableCustomCollisions(v) self.custom=v end function E:CollisionRulesChanged() self.collisionChanged=true end
function E:PhysicsDestroy() self.phys=nil end
function E:Fire(name,value,delay,activator,caller) self.inputs[#self.inputs+1]={name,value,delay,activator,caller} end
function E:SetKeyValue(key,value) self.keys=self.keys or {} self.keys[#self.keys+1]={key,value} sv.run("EntityKeyValue",self,key,value) end
function E:GetMoveType() return self.movetype or 2 end function E:IsPlayer() return self.flags.player end function E:IsNPC() return self.flags.npc end function E:IsWeapon() return self.flags.weapon or false end function E:IsVehicle() return self.flags.vehicle end
function E:IsAdmin() return self.admin end function E:CheckLimit() return self.limit~=false end
function E:SetCreator(p) self.creator=p end function E:AddCount() end
function E:Activate() end
function E:Health() return 20 end function E:HasSpawnFlags() return false end function E:GetInternalVariable() end
function E:IsPlayerHolding() return self.held or false end function E:IsRagdoll() return self.bones~=nil end
function E:GetPhysicsObjectCount() return self.bones and #self.bones or (self.phys and 1 or 0) end
function E:GetPhysicsObjectNum(i) return self.bones and self.bones[i+1] or self.phys end
function E:Spawn() if self.Initialize then self:Initialize() end end
function E:Remove() if not self.valid then return end self.valid=false sv.run("EntityRemoved",self) end
local function physics(mass,velocity,material,mesh)
    local p={valid=true,mass=mass or 1,velocity=velocity or Vector(),material=material or "glass",mesh=mesh}
    function p:GetMass() return self.mass end function p:GetVelocity() return self.velocity end
    function p:GetMaterial() return self.material end function p:SetMaterial(v) self.material=v end
    function p:GetMeshConvexes() return self.mesh end function p:EnableMotion(v) self.motion=v end
    function p:EnableCollisions(v) self.collisions=v end
    function p:IsMotionEnabled() return self.motion~=false end
    function p:GetAngleVelocity() return self.spin or Vector() end
    function p:SetVelocityInstantaneous(v) self.velocity=v end function p:SetAngleVelocityInstantaneous(v) self.spin=v end
    function p:GetAABB() if self.half then return self.half*-1,self.half end end
    function p:LocalToWorld(v) return (self.pos or Vector())+v end function p:LocalToWorldVector(v) return v end
    -- Intentionally has no GetPhysicsObject: a PhysObj is already the physics object.
    return p
end
function E:PhysicsInitMultiConvex(convexes)
    self.physicsBuilds=(self.physicsBuilds or 0)+1
    self.convexes=convexes
    -- As the engine was seen to (glass_facts, 183,713 cells): a cell under a third of a unit wide is passed over, a list of nothing
    -- else is refused.
    local wide=0
    for _,c in ipairs(convexes) do
        local width=math.huge
        for i=1,#c,2 do
            local a,b=c[i],c[(i+1)%#c+1] local dx,dy=b.x-a.x,b.y-a.y local far=0
            for k=1,#c,2 do far=math.max(far,math.abs(dx*(c[k].y-a.y)-dy*(c[k].x-a.x))/math.max(1e-9,math.sqrt(dx*dx+dy*dy))) end
            width=math.min(width,far)
        end
        if width>.34 then wide=wide+1 end
    end
    if self.failPhysics or wide==0 then self.phys=nil return false end
    self.phys=physics() return true
end
sv.ents.Create=function(class) return newEntity(class) end
if scenario=="settings_migration" then -- what Glass-Rewrite-Remix archived under the shared names
    for name,value in pairs({rtx_glass_player_break_speed="80",rtx_glass_velocity_transfer="2",rtx_glass_player_mass="80"}) do sv.CreateConVar(name,value) end
end
sv.include("autorun/nlglass.lua")
local downloads={} for _,name in ipairs(sv.sentFiles) do downloads[name]=true end
check(downloads["nlglass/debris_render.lua"] and downloads["nlglass/world_cache.lua"],"G1-B supporting files are served to remote clients")
sv.ENT={} sv.include("entities/nlglass_pane/shared.lua")
-- Resolve the entity's relative includes as GMod does.
local originalInclude=sv.include
sv.include=function(path) return originalInclude(path=="shared.lua" and "entities/nlglass_pane/shared.lua" or path) end
sv.include("entities/nlglass_pane/init.lua")
classes.nlglass_pane=sv.ENT sv.include=originalInclude
local S,F,D=sv.NLGlass.Server,sv.NLGlass.Fracture,sv.NLGlass.Damage
local cl=realm(false) cl.cvars=sv.cvars cl.ents=sv.ents
cl.include("autorun/nlglass.lua")
local function network(client,start)
    for i=start or 1,#sv.out do local packet=sv.out[i] if not packet.target or packet.target==client.player then client.deliver(packet) end end
    client.frame()
end
local function pane(kind,pos)
    local ent=newEntity("nlglass_pane",{pos=pos})
    ent.NLGlassDefinition=S.Definition({{-48,-32},{48,-32},{48,32},{-48,32}},1,kind or "annealed",1)
    ent:Spawn() return ent,S.byEntity[ent]
end
local function damage(kind,amount,point,attacker,origin)
    local d={kind=kind,amount=amount or 15,point=point or Vector(),attacker=attacker,origin=origin or Vector(1,2,3)}
    function d:IsDamageType(t) return self.kind==t end function d:GetDamage() return self.amount end
    function d:GetDamagePosition() return self.point end function d:GetReportedPosition() return self.origin end
    function d:GetDamageForce() return Vector(0,0,1000) end
    function d:GetAttacker() return self.attacker end function d:GetInflictor() return self.attacker end
    return d
end
local function brush(class,material)
    local front={Vector(-48,-32,0.5),Vector(48,-32,0.5),Vector(48,32,0.5),Vector(-48,32,0.5)}
    local cloud={}
    for _,z in ipairs({-0.5,0.5}) do
        for _,i in ipairs({1,2,3,1,3,4}) do local p=front[i] cloud[#cloud+1]={pos=Vector(p.x,p.y,z)} end
    end
    local face={GetVertices=function() return front end,GetMaterial=function() return "glass/source_window" end}
    return newEntity(class or "func_breakable",{phys=physics(30,Vector(),material or "glass",{cloud}),surfaces={face}})
end
local function piecesSince(start)
    network(cl,start)
    local total=0 for _,call in ipairs(cl.debris) do total=total+#call.pieces end return total
end
if scenario=="damage" then
    for _,kind in ipairs({sv.DMG_BULLET,sv.DMG_BUCKSHOT,sv.DMG_CLUB,sv.DMG_CRUSH}) do
        local ent,r=pane()
        local start=#sv.out+1
        ent:OnTakeDamage(damage(kind,15))
        check(r.state.revision==1 and #r.state.impacts>0 and #r.state.cells>1,"damage cause cracks")
        check(sv.run("EntityTakeDamage",ent,damage(kind,15))==nil and r.state.revision==1,"hook does not double-apply SENT damage")
        ent:OnTakeDamage(damage(kind,15)) ent:OnTakeDamage(damage(kind,15))
        check(piecesSince(start)>0,"each damage cause spawns client debris")
    end
elseif scenario=="collision" then
    for _,class in ipairs({"prop_physics","prop_ragdoll"}) do
        local ent,r=pane()
        local hitter=newEntity(class,{phys=physics(120,Vector(0,0,200))})
        local impact=D.FromCollision(r,{HitEntity=hitter,HitObject=hitter.phys,TheirOldVelocity=Vector(0,0,200),OurOldVelocity=Vector(0,0,20),HitPos=Vector()})
        near(impact.energy,0.5*120*180*180,"real hitter mass and relative speed")
        local start=#sv.out+1
        ent:PhysicsCollide({HitEntity=hitter,HitObject=hitter.phys,TheirOldVelocity=Vector(0,0,200),HitPos=Vector()})
        check(r.state.revision==0,"physics rebuild deferred outside callback")
        sv.flush() check(r.state.revision==1,"prop/ragdoll uses unified impact")
        network(cl,1) check(#cl.debris>0,"prop/ragdoll has pieces")
    end
elseif scenario=="go_on" then
    -- What breaks a pane goes on (the user: a body through a window); what does not break it bounces as the engine says.
    local told={} sv.hook.Add("NLGlassBreak","test",function(info) told[#told+1]=info end)
    local function throw(hitter,hit,velocity,wake)
        local ent,r=pane()
        ent:PhysicsCollide({HitEntity=hitter,HitObject=hit,TheirOldVelocity=velocity,TheirOldAngularVelocity=Vector(10,0,0),HitPos=Vector()})
        for _,b in ipairs(hitter.bones or {hitter.phys}) do b.velocity=Vector(0,0,-30) end -- the engine has thrown it back
        sv.flush() return ent,r
    end
    local crate=newEntity("prop_physics",{phys=physics(40,Vector(0,0,400))}) crate.phys.half=Vector(18,18,18)
    local ent,r=throw(crate,crate.phys,Vector(0,0,400))
    check(crate.phys.velocity.z>370 and crate.phys.velocity.z<400 and crate.phys.spin.x>9,"a crate that breaks a pane keeps nearly all of its speed and spin: "..crate.phys.velocity.z)
    local area=0 for _,poly in ipairs(F.Remaining(r.state)) do area=area+F.Area(poly) end
    check(area>800,"it leaves a hole of its size and glass in the frame, not an empty one: "..area)
    for _,poly in ipairs(F.Remaining(r.state)) do
        local c=F.Center(poly) check(c[1]^2+c[2]^2>18^2,"nothing is left standing where the crate went through")
    end
    check(#told==1 and told[1].area>300 and told[1].hitter==crate and told[1].normal.z==1 and told[1].kind=="annealed" and not told[1].whole,"whoever listens is told once: what broke, how much, which way, by what")
    check(crate.held==nil) crate.held=true crate.phys.velocity=Vector(0,0,400)
    throw(crate,crate.phys,Vector(0,0,400)) check(crate.phys.velocity.z==-30,"what a hand or the physics gun holds is left to it")
    crate.held=false
    -- A ragdoll of 18 parts that all fly: the forearm that touches first brings the body behind it.
    local body=newEntity("prop_ragdoll",{}) body.bones={}
    for i=1,18 do local b=physics(4,Vector(0,0,300)) b.half=Vector(4,4,6) b.pos=Vector(-36+i*4,(i%3-1)*5,-20) body.bones[i]=b end
    body.phys=body.bones[1]
    ent,r=throw(body,body.bones[14],Vector(0,0,300))
    for i,b in ipairs(body.bones) do check(b.velocity.z>250,"every part of a body goes on, not only the one that touched: part "..i.." "..b.velocity.z) end
    local impact=D.FromCollision(r,{HitEntity=body,HitObject=body.bones[14],TheirOldVelocity=Vector(0,0,300),HitPos=Vector()})
    check(#impact.parts>=4 and #impact.parts<=8,"a body's shape is at most eight discs: "..#impact.parts)
    -- One arm that swings from a body at rest brings an arm, and an arm does not break a window.
    for i,b in ipairs(body.bones) do b.velocity=i==14 and Vector(0,0,300) or Vector() end
    near(D.BodyMass(body,body.bones[14],Vector(0,0,300)),4,"a swung arm weighs an arm")
    ent,r=throw(body,body.bones[14],Vector(0,0,300))
    check(body.bones[14].velocity.z==-30 and #F.Remaining(r.state)>0,"what does not break the pane bounces off it")
    -- The clients cut the same hole: the shape travels with the impact.
    network(cl,1)
    local cr=cl.NLGlass.Client.records[r.id]
    local function shape(state) local n,a=0,0 for _,poly in ipairs(F.Remaining(state)) do n=n+1 a=a+F.Area(poly) end return n,a end
    local n1,a1=shape(r.state) local n2,a2=shape(cr.state) check(n1==n2) near(a1,a2,"the client's hole is the server's")
elseif scenario=="bodies" then
    for _,flag in ipairs({"player","npc","vehicle"}) do
        local ent,r=pane()
        local body=newEntity(flag,{pos=Vector(0,0,-16),velocity=Vector(0,0,400),flags={[flag]=true}})
        if flag=="vehicle" then body.phys=physics(900) end
        local impact=D.FromBody(r,body)
        near(impact.energy,0.5*(flag=="vehicle" and 900 or 85)*400^2,"body mass")
        ent:Touch(body) ent:Touch(body) sv.flush()
        check(r.state.revision==1,"body contact deduplicated")
        network(cl,1) check(#cl.debris>0,"body has pieces")
        local slow=newEntity(flag,{velocity=Vector(0,0,10),flags={[flag]=true}})
        check(D.FromBody(r,slow)==nil,"slow body does not damage")
        body.pos=Vector(0,0,0) check(D.FromBody(r,body)==nil,"a body in the hole meets no ghost glass")
    end
    local ent,r=pane()
    local ghost=newEntity("player",{pos=Vector(0,0,-16),velocity=Vector(0,0,400),flags={player=true}})
    ghost.movetype=sv.MOVETYPE_NOCLIP or 8
    ent:Touch(ghost) sv.flush()
    check(r.state.revision==0,"a player in noclip never fractures glass")
    local spectator=newEntity("player",{pos=Vector(0,0,-16),velocity=Vector(0,0,400),flags={player=true}})
    spectator.movetype=sv.MOVETYPE_OBSERVER or 10
    ent:Touch(spectator) sv.flush()
    check(r.state.revision==0,"a spectating player never fractures glass")
    local runner=newEntity("player",{pos=Vector(0,0,-16),velocity=Vector(0,0,400),flags={player=true}})
    ent:Touch(runner) sv.flush()
    check(r.state.revision>0,"the same pane still breaks for a player who is not in noclip")
elseif scenario=="scripted" then
    local ent,r=pane()
    local start=#sv.out+1 -- deliberately miss the initial snapshot
    local breaker=newEntity("player",{pos=Vector(40,20,-5),velocity=Vector(0,0,250),flags={player=true}})
    check(sv.run("AcceptInput",ent,"Break",breaker,breaker)==true,"scripted pane break handled")
    check(r.state.open and #r.state.cells<=16 and ent.notSolid,"the pane is gone but for some shards in its frame, and nothing is in the way")
    check(piecesSince(start)>0,"the break carries independent pre-state without initial snapshot")
    check(cl.debris[1].pieces[1].velocity:LengthSqr()>0,"scripted breaker transfers velocity")
    sv.flush() check(r.state.all or not ent.notSolid and #ent.convexes==#r.state.cells,"what stands is solid a moment later")
    check(sv.run("AcceptInput",ent,"Break",breaker,breaker)==true and not valid(ent) and not S.records[r.id],"told again, nothing stays")
    sv.cvars.rtx_glass_leftovers:SetString("0")
    local bare,b=pane() sv.run("AcceptInput",bare,"Break",breaker,breaker)
    check(not valid(bare) and not S.records[b.id],"without leftovers the whole pane goes at once")
elseif scenario=="native" then
    local ent=brush() local r=S.TrackNative(ent)
    check(r and r.native,"native glass tracked")
    for i=1,4 do sv.run("EntityTakeDamage",ent,damage(sv.DMG_BULLET,15,Vector(20,0,0))) end
    check(#F.Remaining(r.state)>0 and ent.notSolid==nil,"engine retains native health/collision despite high accumulated damage")
    local breaker=newEntity("player",{pos=Vector(20,0,-5),velocity=Vector(0,0,200),flags={player=true}})
    sv.run("AcceptInput",ent,"Break",breaker,breaker)
    sv.run("break_breakable",{entindex=ent.id,userid=breaker.id}) ent:Remove() sv.flush()
    network(cl,1) check(#cl.debris==1,"native event and removal produce exactly one scatter")
    check(cl.debris[1].pieces[1].poly and #cl.debris[1].pieces>0,"native recorded impact pieces")
    local untouched=brush() local r2=S.TrackNative(untouched)
    sv.run("AcceptInput",untouched,"Break",breaker,breaker)
    untouched:Remove() sv.flush() network(cl,#sv.out-1)
    check(r2.broken and r2.lastImpact.x>0,"native removal uses breaker position without recorded damage")
    local nominal=brush() local r3=S.TrackNative(nominal)
    nominal:Remove() sv.flush()
    check(r3.broken and r3.lastImpact.energy>=F.Threshold(r3.state.def),"native no-breaker removal uses nominal energy")
    check(not S.TrackNative(brush("func_breakable","metal")),"non-glass native untouched")
elseif scenario=="map" then
    local ent=brush("func_breakable_surf")
    sv.run("InitPostEntity") local r=S.surfaces[ent]
    check(r and ent.noDraw and ent.notSolid and ent.phys.collisions==false,"surface retained hidden/non-solid")
    check(r.frame.sourceMaterial=="glass/source_window","brush material recorded")
    local p=r.entity
    for i=1,3 do p:OnTakeDamage(damage(sv.DMG_BULLET,15)) end
    check(#ent.inputs==0,"surface with no captured outputs does not invoke engine fracture")
    check(#F.Remaining(r.state)>0,"partial pane survives logic bridge")
    check(sv.run("AcceptInput",ent,"Break")==true,"map target Break routed to visible pane")
    check(#ent.inputs==0,"no engine shatter on later breaks")
elseif scenario=="collision_mesh" then
    local ent,r=pane()
    check(#ent.convexes==1 and ent.phys.motion==false,"intact frozen VPhysics")
    for i=1,3 do ent:OnTakeDamage(damage(sv.DMG_BULLET,15)) end
    local builds=ent.physicsBuilds sv.flush()
    check(ent.physicsBuilds==builds+1,"a burst of hits rebuilds the collision once")
    local polys=F.Solids(r.state)
    check(#ent.convexes==#polys and #polys>0,"what remains alone supplies collision")
    for _,convex in ipairs(ent.convexes) do
        local x,y=0,0
        for _,p in ipairs(convex) do x=x+p.x y=y+p.y check(math.abs(p.z)==0.5,"extruded thickness") end
        check(x*x+y*y>1,"no convex fills central opening")
    end
    check(ent.custom and ent.solid==sv.SOLID_VPHYSICS and not ent.notSolid,"custom solid collision enabled")
elseif scenario=="network" then
    local ent,r=pane()
    for i=1,2 do ent:OnTakeDamage(damage(sv.DMG_BULLET,15)) end
    network(cl,1)
    check(#cl.debris==0 and #cl.NLGlass.Client.records[r.id].state.impacts>0 and cl.NLGlass.Client.records[r.id].cracks1,"networked cracks without debris")
    local late=realm(false) late.cvars=sv.cvars late.ents=sv.ents late.include("autorun/nlglass.lua")
    late.player=newEntity("player",{flags={player=true}})
    late.net.Start("nlglass_sync") late.net.WriteUInt(0,32) late.net.SendToServer()
    sv.deliver(late.out[#late.out],late.player) sv.flush() late.deliver(sv.out[#sv.out])
    check(sv.out[#sv.out].target==late.player,"actual join hook targets the joining player")
    local lr=late.NLGlass.Client.records[r.id]
    check(lr.state.damage==360000 and #lr.state.impacts==1 and #late.debris==0,"late join receives accumulated history")
    near(lr.state.impacts[1].energy,r.state.impacts[1].energy,"wire energy")
    local start=#sv.out+1 ent:OnTakeDamage(damage(sv.DMG_BULLET,15))
    network(cl,start) network(late,start)
    check(#cl.debris==1 and #late.debris==1 and #cl.debris[1].pieces==#late.debris[1].pieces,"two clients fracture same break")
    for i,piece in ipairs(cl.debris[1].pieces) do
        local other=late.debris[1].pieces[i]
        near(piece.poly[1][1],other.poly[1][1],"two-client polygon") near(piece.velocity.z,other.velocity.z,"two-client velocity")
    end
    sv.time=sv.time+3
    late.net.Start("nlglass_sync") late.net.WriteUInt(r.id,32) late.net.SendToServer()
    sv.deliver(late.out[#late.out],late.player) sv.flush() late.deliver(sv.out[#sv.out])
    local sent=#sv.out sv.deliver(late.out[#late.out],late.player) sv.flush()
    check(#sv.out==sent,"read-only resync is rate limited")
    check(#late.debris==1 and #F.Remaining(late.NLGlass.Client.records[r.id].state)==#F.Remaining(r.state),"partial late-join snapshot does not replay old debris")
    local builds=late.meshBuilds
    late.run("PostDrawTranslucentRenderables",false,false) late.run("PostDrawTranslucentRenderables",false,false)
    check(late.meshBuilds==builds and late.meshDraws>0,"geometry cached across draws")
elseif scenario=="guests" then -- whoever joins without this package is shown where a pane closes the way; whoever has it is told of nothing
    local P,made=S.Guests,{}
    function E:TimeConnected() return self.since end function E:EyePos() return self.pos end function E:SetModelScale(v) self.scale=v end function E:DrawShadow() end
    function E:OBBMins() return Vector(-23.7,-23.7,-1.9) end function E:OBBMaxs() return Vector(23.7,23.7,1.5) end
    function E:SetPreventTransmit(who,v) self.hidden=self.hidden or {} self.hidden[who]=v end
    function Vec:DistToSqr(b) return (self-b):LengthSqr() end sv.SOLID_NONE=0
    sv.player.GetHumans=sv.player.GetAll local runs={} sv.timer.Create=function(name,every,times,f) check(every==1 and times==0,"once a second") runs[name]=f end sv.timer.Remove=function(name) runs[name]=nil end
    local create=sv.ents.Create sv.ents.Create=function(class) local e=create(class) if class=="prop_dynamic" then made[#made+1]=e end return e end
    local host=newEntity("player",{flags={player=true}}) host.since,host.NLGlassFullSync=100,true
    local ent,r=pane() P.Look() check(#made==0 and next(runs)==nil,"everybody has the glass: nothing is made, and nothing runs")
    local guest=newEntity("player",{flags={player=true},pos=Vector(300,0,0)}) guest.since=5 P.Look() check(#made==0,"who has only just come may still ask for it")
    guest.since=30 P.Look() check(#made>=1 and P.count==#made and runs["NLGlass.Guests"]==P.Look,"a guest without it is shown a plate, and looked after") local size=0
    for _,e in ipairs(made) do check(e.model==P.PLATE and e.notSolid and e.solid==0 and e.hidden[host] and not e.hidden[guest],"of the game's own glass, for them alone, and it stops nobody") size=size+(e.scale*47.4)^2 end
    local w,h=0,0 for _,p in ipairs(r.state.def.outline) do w,h=math.max(w,p[1]*2),math.max(h,p[2]*2) end check(size>w*h*.6 and size<=w*h*1.01,"most of the pane: "..size.." of "..w*h)
    local count=#made P.Look() check(#made==count,"once") local late=newEntity("player",{flags={player=true}}) late.since,late.NLGlassFullSync=1,true P.Look() check(made[1].hidden[late],"one who has it and comes later is not told of them")
    local hitter=newEntity("prop_physics",{phys=physics(120,Vector(0,0,400))}) ent:PhysicsCollide({HitEntity=hitter,HitObject=hitter.phys,TheirOldVelocity=Vector(0,0,400),HitPos=Vector()}) sv.flush()
    check(r.state.revision>0 and not made[1].valid and P.count==0,"broken: the plate is gone with it") P.Look() for _,e in ipairs(made) do check(not e.valid,"and does not come back") end
    local far=pane() far.pos=Vector(9000,0,0) P.Look() check(P.count==0,"far away nobody misses it") far.pos=Vector(100,0,0) P.Look() check(P.count>=1,"near it is there")
    local first=made[#made] far.pos=Vector(140,0,0) P.Look() check(not first.valid and made[#made].valid and math.abs(made[#made].pos.x-first.pos.x-40)<.01,"a door takes its pane along, and the plate") guest:Remove() P.Look() check(P.count==0 and next(P.held)==nil and next(runs)==nil,"and gone with the guest")
    P.Clear() sv.game.SinglePlayer=function() return false end local queued=#sv.late sv.run("PlayerInitialSpawn",host) check(#sv.late==queued+1,"somebody joins: looked at once, a while later")
    for _,size in ipairs({{717,128},{40,90},{3,200}}) do local w,h=size[1]/2,size[2]/2 local fit=P.Fit({{-w,-h},{w,-h},{w,h},{-w,h}}) check(#fit<=P.PLATES,"few") for _,p in ipairs(fit) do check(math.abs(p[1])+p[3]/2<=w+.01 and math.abs(p[2])+p[3]/2<=h+.01,"within the pane") end check((#fit==0)==(size[1]==3),"slivers get none") end
elseif scenario=="blast_cleanup" then
    local ent,r=pane()
    local grenade=newEntity("grenade",{pos=Vector(1,2,3)})
    local d=damage(sv.DMG_BLAST,100,Vector(),grenade)
    sv.run("EntityTakeDamage",grenade,d) ent:OnTakeDamage(d) S.Blast(d) sv.flush()
    network(cl,1)
    check(#cl.impulses==1 and #cl.debris>0,"one blast event per explosion/tick plus pieces")
    sv.tick=sv.tick+1 S.Blast(d)
    local native=brush() local nr=S.TrackNative(native)
    sv.run("PreCleanupMap") native:Remove() sv.flush()
    check(not nr.broken and next(S.records)==nil,"cleanup suppresses pending native fragments")
    network(cl,1) check(cl.clears>=1 and next(cl.NLGlass.Client.records)==nil,"cleanup clears meshes and debris through API")
    local replacement=brush("func_breakable_surf")
    local survivor=pane() S.Forget(S.byEntity[survivor])
    sv.run("PostCleanupMap") check(S.surfaces[replacement],"cleanup re-registers map windows")
    check(S.byEntity[survivor] and S.byEntity[survivor].state.damage==0,"a surviving scripted pane is reattached after cleanup")
elseif scenario=="save_dupe" then
    local ent,r=pane("tempered") ent:OnTakeDamage(damage(sv.DMG_BULLET,15))
    ent:PreEntityCopy() local copy=newEntity("nlglass_pane") copy:Spawn()
    sv.duplicator.modifiers.NLGlassPane(nil,copy,ent.modifier[2])
    local cr=S.byEntity[copy]
    check(cr.state.def.kind=="tempered" and cr.state.def.thickness==1 and #cr.state.impacts==0,"dupe keeps properties, resets broken state")
    ent:OnRestore() sv.flush() check(S.byEntity[ent].state.damage==0,"save restore starts intact")
    local bad={outline={{0,0},{1,0},{0,1}},thickness=0/0,strength=1,piece_size=8,velocity_transfer=1}
    check(not sv.NLGlass.Geometry.ValidDefinition(bad),"malformed dupe data refused")
    local def=S.Definition({{-48,-32},{48,-32},{48,32},{-48,32}},1,"annealed",0.1)
    local once=sv.NLGlass.Geometry.ValidDefinition(def)
    check(once and sv.NLGlass.Geometry.ValidDefinition(once),"minimum strength remains valid after wire-grid quantization")
    local preset=newEntity("nlglass_tempered_48x48") preset:Spawn()
    check(S.byEntity[preset].state.def.kind=="tempered","spawn-menu preset inheritance")
    sv.run("EntityTakeDamage",preset,damage(sv.DMG_CLUB)) preset:OnTakeDamage(damage(sv.DMG_CLUB))
    check(S.byEntity[preset].state.revision==1,"preset damage not doubled by hook")
elseif scenario=="geometry" then
    local points={Vector(0,0,0.5),Vector(80,0,0.5),Vector(10,50,0.5)}
    local cloud={}
    for _,z in ipairs({-0.5,0.5}) do for _,p in ipairs(points) do cloud[#cloud+1]={pos=Vector(p.x,p.y,z)} end end
    local material={GetName=function() return "glass/triangular" end}
    local ent=newEntity("func_breakable_surf",{pos=Vector(70,-120,300),angles=angle(Vector(0,1,0),Vector(0,0,1),Vector(1,0,0)),
        phys=physics(30,Vector(),"glass",{cloud}),surfaces={{GetVertices=function() return points end,GetMaterial=function() return material end}}})
    S.ReplaceSurface(ent) local r=S.surfaces[ent]
    check(r and #r.state.def.outline==3 and r.frame.sourceMaterial=="glass/triangular","rotated triangle keeps convex outline and IMaterial name")
    near(F.Area(r.state.def.outline),2000,"triangular area") near(r.state.def.thickness,1,"native thickness")
    for _,p in ipairs(points) do near(sv.NLGlass.Geometry.LocalPoint(r.frame,ent:LocalToWorld(p)).z,0.5,"pane +z normal and local frame") end
    local restored=r.entity
    restored:OnRestore() sv.flush()
    check(S.surfaces[ent]==S.byEntity[restored] and ent.noDraw,"save restore retains map output bridge")
    restored:PreEntityCopy() local dupe=newEntity("nlglass_pane") dupe.NLGlassOriginal=ent dupe:Spawn()
    sv.duplicator.modifiers.NLGlassPane(nil,dupe,restored.modifier[2])
    check(S.surfaces[ent].entity==restored and not S.byEntity[dupe].original,"duplicate cannot steal original output bridge")
elseif scenario=="late_entity" then
    local ent,r=pane() ent:SetPos(Vector(100,20,30))
    S.Snapshot(r) local packet=sv.out[#sv.out]
    near(r.frame.origin.x,100,"snapshot refreshes pose without idle polling")
    local builds=ent.physicsBuilds
    entities[ent.id]=nil ent.pos=Vector(50,20,30) -- client entity interpolation is behind the server
    cl.deliver(packet) local cr=cl.NLGlass.Client.records[r.id]
    check(ent.physicsBuilds==builds,"packet can precede networked entity")
    near(cr.localOrigin.x,0,"wire carries actual entity-local frame instead of deriving it from delayed pose")
    entities[ent.id]=ent cl.run("NetworkEntityCreated",ent)
    check(ent.physicsBuilds==builds+1,"late entity receives prediction collision")
    cl.run("PostDrawTranslucentRenderables",false,false) near(cl.drawOrigin.x,50,"pane follows current client entity pose")
    local prop=newEntity("prop_physics") prop.id=ent.id entities[ent.id]=prop
    cl.run("NetworkEntityCreated",prop) check(not prop.physicsBuilds,"reused unrelated entity index cannot acquire glass collision")
elseif scenario=="collision_failure" then
    local ent=newEntity("nlglass_pane") ent.failPhysics=true ent:Spawn()
    check(not valid(ent) and ent.notSolid,"failed collision never leaves a placeholder blocker")
    network(cl,1) check(#cl.debris==1 and #cl.debris[1].pieces>0,"collision failure becomes a full break with pieces")
    check(sv.errorText==nil,"what is dealt with is no error for the player to read")
    -- The thinnest pane the tool makes stands: the engine would refuse a shape as thin as that.
    local thin=newEntity("nlglass_pane") thin.NLGlassDefinition=S.Definition({{-48,-32},{48,-32},{48,32},{-48,32}},.25,"annealed",1) thin:Spawn() local deep=0
    for _,p in ipairs(thin.convexes[1]) do deep=math.max(deep,math.abs(p.z)*2) end
    check(valid(thin) and S.byEntity[thin].state.def.thickness==.25 and deep>=.4,"a thin pane has a shape the engine takes: "..deep)
    -- When slivers are all that is left the engine takes no collision: they come down with the rest.
    local e,r=pane() r.state.cells={{id=2,poly={{0,-32},{.2,-32},{.2,32},{0,32}},tags={},bounds={0,-32,.2,32},center={.1,0}}} r.state.polys=nil
    S.Collision(r) check(not valid(e) and sv.errorText==nil,"and nobody reads of an error")
elseif scenario=="debris_interest" then
    local marked={}
    sv.NLGlass.Bullets={Mark=function(origin,radius)marked[#marked+1]={origin,radius}end}
    local ent,r=pane()
    S.Impact(r,D.FromDamage(r,damage(sv.DMG_BULLET,1)))
    check(#marked==0,"weak pane impacts do not register bullet interest")
    S.Impact(r,D.Fallback(r),true)
    check(#marked==1 and marked[1][2]>=768 and marked[1][2]<=2048,"a real pane breakout registers bounded debris bullet interest")
    cl.GetConVar("rtx_glass_shard_size").value="64" network(cl)
    check(#cl.debris>0 and cl.debris[#cl.debris].pieces[1].minimum_size==r.state.def.piece_size,
        "follow-up size floor comes from the pane, even after the global setting changes")
elseif scenario=="tool_menu" then
    sv.TOOL={} sv.include("weapons/gmod_tool/stools/procedural_glass_tool.lua") local tool=sv.TOOL
    local owner=newEntity("player",{flags={player=true},admin=true})
    tool.GetOwner=function() return owner end
    tool.GetClientInfo=function(_,name) return name=="kind" and "tempered" or "" end
    tool.GetClientNumber=function(_,name,default) return name=="strength" and 2 or default end
    check(tool:RightClick({Hit=true,HitPos=Vector(),HitNormal=Vector(0,0,1)}),"tool creates a pane")
    local ent=entities[nextEntity] local r=S.byEntity[ent]
    check(r.state.def.kind=="tempered" and r.state.def.strength==2 and ent.creator==owner,"tool kind/strength/ownership")
    check(tool:LeftClick({Entity=ent}),"tool updates existing pane")
    local prop=brush("prop_physics") prop.CPPICanTool=function() return false end
    check(not tool:LeftClick({Entity=prop}) and valid(prop),"prop protection respected")
    prop.CPPICanTool=function() return true end
    check(tool:LeftClick({Entity=prop}) and not valid(prop),"tool converts convex prop after collision succeeds")
    cl.player=owner
    cl.run("PopulateToolMenu") check(cl.menuArgs[2]=="Glass Rewrite Remixed" and cl.menuArgs[3]=="GlassSettings","companion settings relocation remains compatible")
    for _,lang in ipairs({"zh-CN","zh-TW","ja","ko","fr","ru"}) do
        cl.CreateConVar("gmod_language",lang)
        check(cl.NLGlass.I18n.L("Glass strength")~="Glass strength","translated menu "..lang)
        local panel=cl.panel() cl.NLGlass.BuildSettings(panel) check(#panel.controls>=28,"complete settings page: "..#panel.controls) -- (that no setting lacks its row: test_effect_settings.py)
        check(panel.controls[15].cvar=="rtx_glass_debris_interact" and panel.controls[15].label~="Bodies and damage affect broken pieces","translated local interaction checkbox "..lang)
    end
    local function settingPacket(index,value)
        cl.net.Start("nlglass_setting") cl.net.WriteUInt(index,4) cl.net.WriteString(value) cl.net.SendToServer()
        return cl.out[#cl.out]
    end
    local outsider=newEntity("player",{admin=false})
    sv.deliver(settingPacket(3,"5"),outsider,true) check(sv.GetConVar("rtx_glass_strength"):GetFloat()==1,"non-admin refused")
    -- The denied handler deliberately consumes no fields; test valid requests directly afterward.
    sv.deliver(settingPacket(3,"5"),owner) check(sv.GetConVar("rtx_glass_strength"):GetFloat()==5,"admin change applied")
    sv.deliver(settingPacket(1,"tempered; quit"),owner) check(sv.GetConVar("rtx_glass_windows"):GetString()=="auto","no command injection")
    sv.deliver(settingPacket(1,"wired"),owner) check(sv.GetConVar("rtx_glass_windows"):GetString()=="wired","a known kind is taken")
    sv.deliver(settingPacket(2,"auto"),owner) check(sv.GetConVar("rtx_glass_spawn_kind"):GetString()=="annealed","spawned glass has no automatic kind")
    sv.deliver(settingPacket(0,""),owner) check(sv.GetConVar("rtx_glass_strength"):GetFloat()==1,"reset restores gameplay defaults")
    cl.out={}
    local panel=cl.panel() cl.NLGlass.BuildSettings(panel)
    panel.controls[3].OnValueChanged(panel.controls[3],7)
    panel.controls[#panel.controls].DoClick() cl.flush()
    check(cl.GetConVar("rtx_glass_debris_interact"):GetInt()==1,"reset restores local interaction default")
    local changes=0
    for _,packet in ipairs(cl.out) do if packet.name=="nlglass_setting" then changes=changes+1 sv.deliver(packet,owner) end end
    check(changes==1 and panel.controls[3].value==1 and panel.controls[1].selected==1,"reset cancels queued edits and refreshes controls")
    cl.player=outsider
    local localPanel=cl.panel() cl.NLGlass.BuildSettings(localPanel)
    cl.RunConsoleCommand("rtx_glass_debris_interact","0") local before=#cl.out
    localPanel.controls[#localPanel.controls].DoClick() cl.flush()
    check(cl.GetConVar("rtx_glass_debris_interact"):GetInt()==1 and #cl.out==before,
        "non-admin resets only their local interaction setting without a server request")
elseif scenario=="body_contact" then
    local ent,r=pane()
    local body=newEntity("player",{pos=Vector(0,0,16),velocity=Vector(0,0,400),flags={player=true}})
    check(not D.FromBody(r,body),"jumping away from a horizontal pane must not break it")
    body.velocity=Vector(0,0,-400) check(D.FromBody(r,body),"approaching body within its half width contacts glass")
    body.pos=Vector(0,0,17) check(not D.FromBody(r,body),"outside half thickness plus body half width")
    r.frame.angles=angle(Vector(0,1,0),Vector(0,0,1),Vector(1,0,0))
    body.pos=Vector(60,0,0) body.velocity=Vector(-500,0,0)
    check(not D.FromBody(r,body),"rotated trigger AABB is not a plane contact")
    body.pos=Vector(16,0,0) check(D.FromBody(r,body),"rotated actual contact")
    body.pos=Vector(16,100,0) check(not D.FromBody(r,body),"outside pane outline")
    body.angles=angle(Vector(0.707,0.707,0),Vector(-0.707,0.707,0),Vector(0,0,1))
    body.pos=Vector(20,0,0) check(not D.FromBody(r,body),"player yaw does not enlarge its axis-aligned movement hull")
elseif scenario=="player_move" then
    local ent,r=pane() ent.angles=angle(Vector(0,1,0),Vector(0,0,1),Vector(1,0,0))
    local ply=newEntity("player",{pos=Vector(21,0,0),flags={player=true}})
    local mv={GetOrigin=function() return ply.pos end,GetVelocity=function() return Vector(-500,0,0) end}
    sv.traceResult={Hit=true,Entity=ent,Fraction=0.6,HitPos=Vector(16.5,0,0)}
    sv.run("SetupMove",ply,mv) sv.flush()
    local area=0 for _,poly in ipairs(F.Remaining(r.state)) do area=area+F.Area(poly) end
    check(r.state.revision==1 and area<6144,"pre-movement 500 units/s contact breaks upright pane despite stopped body velocity")
    check(sv.lastTrace.filter==ply and sv.lastTrace.mask==sv.MASK_PLAYERSOLID,"player sweep respects intervening solids")
    local ent2,r2=pane() ent2.angles=ent.angles
    ply.baseVelocity=Vector(-500,0,0) mv.GetVelocity=function() return Vector() end
    sv.traceResult.Entity=ent2 sv.run("SetupMove",ply,mv) sv.flush()
    area=0 for _,poly in ipairs(F.Remaining(r2.state)) do area=area+F.Area(poly) end
    check(r2.state.revision==1 and area<6144,"SetVelocity base impulse is included before engine movement")
elseif scenario=="client_settings" then
    local remote=realm(false) remote.include("autorun/nlglass.lua")
    for _,s in ipairs(remote.NLGlass.Config.Settings) do
        local cv=remote.GetConVar(s[1]) check(cv and cv.flags==7,"replicated setting exists in independent client realm: "..s[1])
    end
    remote.cvars.rtx_glass_show_cracks.value="0"
    local ent,r=pane() ent:OnTakeDamage(damage(sv.DMG_BULLET,15)) network(remote,1)
    local cr=remote.NLGlass.Client.records[r.id]
    local draws=remote.meshDraws remote.run("PostDrawTranslucentRenderables",false,false)
    check(remote.meshDraws-draws==2 and cr.mesh and cr.rim and cr.cracks1 and cr.crush1,"without cracks the glass and the wall of the bullet's hole are left")
    remote.cvars.rtx_glass_show_cracks.value="1"
    draws=remote.meshDraws remote.run("PostDrawTranslucentRenderables",false,false)
    check(remote.meshDraws-draws==4,"client crack setting controls rendering")
    remote.cvars.rtx_glass_strength.value="2.5" remote.cvars.rtx_glass_windows.value="tempered"
    local panel=remote.panel() remote.NLGlass.BuildSettings(panel)
    check(panel.controls[3].value==2.5 and panel.controls[1].choices[4][3],"menu reads actual replicated values")
    -- Another page, the console or another admin changes a setting while the page is there: its row follows, and sends nothing.
    local clock,sent=0,#remote.out remote.RealTime=function() return clock end
    remote.cvars.rtx_glass_strength.value="3" remote.cvars.rtx_glass_windows.value="game" clock=1 panel:Think()
    check(panel.controls[3].value==3 and panel.controls[1].selected==2 and #remote.out==sent,"an open page shows what another one has set: "..tostring(panel.controls[3].value))
elseif scenario=="map_outputs" then
    local ent=brush("func_breakable_surf")
    local output="door,Open,,0.25,1"
    sv.RunConsoleCommand("rtx_glass_windows","annealed") -- this double's windows lie flat, as a roof light does
    sv.run("EntityKeyValue",ent,"OnBreak",output)
    sv.run("EntityKeyValue",ent,"OnUser4","light,TurnOn,,0,-1")
    S.ReplaceSurface(ent) local r=S.surfaces[ent]
    for i=1,3 do r.entity:OnTakeDamage(damage(sv.DMG_BULLET,15)) end
    check(#ent.inputs==1 and ent.inputs[1][1]:match("^FireUser[123]$"),"map outputs fire via an unused native user channel, without Shatter/Break sound or effects")
    check(ent.keys and ent.keys[#ent.keys][2]==output,"raw map output and native delay/count syntax preserved")
    S.Impact(r,D.Fallback(r),true) check(#ent.inputs==1,"map output dispatch is once only")
elseif scenario=="last_impact" then
    local ent=brush() local r=S.TrackNative(ent)
    sv.run("EntityTakeDamage",ent,damage(sv.DMG_BULLET,0.001,Vector(20,0,0)))
    check(r.lastImpact and r.lastImpact.x==20 and r.lastImpact.energy==12,"native records the last hit even below crack floor")
elseif scenario=="window_strength" then
    -- Windows of real maps, area in square units and depth of the brush: every twentieth of 243 on one computer, by area.
    local windows={{328,.5},{328,.5},{1152,2},{2500,2},{2880,1},{3136,4},{3774,1.3},{4160,4},{5376,1},{5824,4},{6240,4},{6600,2},{6656,4},{7040,1},
        {7280,2},{7440,2},{8742,4},{11564,2},{12544,1},{23000,3},{93248,4}}
    local function hits(window,kind,amount)
        local w=math.min(280,math.sqrt(window[1]*1.3)) local h=window[1]/w
        local z=window[2]/2
        local front={Vector(-w/2,-h/2,z),Vector(w/2,-h/2,z),Vector(w/2,h/2,z),Vector(-w/2,h/2,z)}
        local cloud={}
        for _,side in ipairs({-z,z}) do for _,i in ipairs({1,2,3,1,3,4}) do local p=front[i] cloud[#cloud+1]={pos=Vector(p.x,p.y,side)} end end
        local ent=newEntity("func_breakable_surf",{phys=physics(30,Vector(),"glass",{cloud}),angles=angle(Vector(0,1,0),Vector(0,0,1),Vector(1,0,0)),
            surfaces={{GetVertices=function() return front end,GetMaterial=function() return "glass/source_window" end}}})
        S.ReplaceSurface(ent) local r=S.surfaces[ent]
        check(r and r.state.def.thickness<=1 and math.abs(r.frame.depth-window[2])<0.01,"a window is a pane of at most one unit; its brush's depth is kept beside it")
        for i=1,40 do
            local _,pieces=S.Impact(r,D.FromDamage(r,damage(kind,amount,ent.pos)))
            if pieces and #pieces>0 then return i end
        end
        return 41
    end
    local function survey(kind,amount)
        local all={} for i,window in ipairs(windows) do all[i]=hits(window,kind,amount) end
        table.sort(all) return all[1],all[11],all[19],all[21]
    end
    local least,half,most,worst=survey(sv.DMG_BULLET,5)
    check(half<=4 and most<=6 and worst<=7,"GMod's pistol opens half of the windows in four rounds, nine tenths in six: "..half.." "..most.." "..worst)
    least,half,most,worst=survey(sv.DMG_CLUB,10)
    check(half<=3 and worst<=6,"a crowbar opens them in a few blows: "..half.." "..worst)
    least,half,most,worst=survey(sv.DMG_BULLET,56)
    check(worst<=2,"a shotgun's blast in one or two: "..worst)
    local ent,r=pane() S.Impact(r,D.FromDamage(r,damage(sv.DMG_BULLET,0.5)))
    check(#r.state.impacts==0,"a round that hurts nobody does not crack glass at once")
elseif scenario=="blast_order" then
    local ent,r=pane() local grenade=newEntity("grenade",{pos=Vector(1,2,3)})
    local d=damage(sv.DMG_BLAST,100,Vector(),grenade)
    sv.run("EntityTakeDamage",grenade,d) ent:OnTakeDamage(d) S.Blast(d)
    sv.flush() network(cl,1)
    check(cl.events[1]=="spawn" and cl.events[#cl.events]=="impulse" and #cl.impulses==1,"deduplicated blast push follows newly spawned pane pieces")
    local native=brush() local nr=S.TrackNative(native)
    local start=#sv.out+1 sv.tick=sv.tick+1 sv.time=sv.time+.2
    sv.run("EntityTakeDamage",native,d) native:Remove() sv.flush() network(cl,start)
    check(nr.broken and cl.events[#cl.events-1]=="spawn" and cl.events[#cl.events]=="impulse","blast push also follows a native removal's deferred break")
elseif scenario=="r9_blasts" then
    local B=sv.NLGlass.Blasts
    local before=#sv.out
    local a,b=sv.util.BlastDamage(nil,nil,Vector(20,30,40),175,120)
    check(a=="original-blast" and b==17 and sv.lastBlast[4]==175,"blast wrapper preserves arguments and returns")
    sv.flush()
    check(#sv.out==before+1 and sv.out[#sv.out].name=="nlglass_blast","empty-space API explosion reaches pieces with zero Source victims")
    local packet=sv.out[#sv.out] cl.deliver(packet)
    check(cl.impulses[#cl.impulses][2]==175,"exact blast radius preserved")
    local grenade=newEntity("grenade",{pos=Vector(200,0,0)})
    local dmg=damage(sv.DMG_BLAST,100,Vector(),grenade)
    dmg.GetReportedPosition=function()return Vector(20000,0,0)end
    sv.time=sv.time+.2 S.Blast(dmg)sv.flush()cl.deliver(sv.out[#sv.out])
    check(cl.impulses[#cl.impulses][1].x==200,"grenade uses the explosion, not the distant thrower")
    sv.time=sv.time+.2 before=#sv.out
    for i=1,100 do B.Emit(Vector(i*40,500,0),100,100,"stress")end
    sv.flush();check(#sv.out-before<=16 and B.limited>0,"pending and burst rates bound an explosion storm")
    before=#sv.out;sv.time=sv.time+.2
    B.Emit(Vector(0,800,0),100,100,"cancel");S.epoch=S.epoch+1;sv.flush()
    check(#sv.out==before,"cleanup epoch cancels queued blasts")
    local old=sv.util.BlastDamage
    local external=function(...)return old(...)end;sv.util.BlastDamage=external
    S.InstallBlastObserver();sv.time=sv.time+1;before=#sv.out
    check(sv.util.BlastDamage(nil,nil,Vector(5000,0,0),100,100)=="original-blast","refresh preserves an external wrapper and the API return")
    sv.flush();check(#sv.out==before+1,"refresh disables an older observer even under another add-on wrapper")
    sv.NLGlass.Blasts.Restore();check(sv.util.BlastDamage==external,"restore removes only its owned wrapper")
elseif scenario=="r9_native_signals" then
    local ent=newEntity("env_explosion",{pos=Vector(100,200,30)})
    ent.GetKeyValues=function()return {iMagnitude="120",iRadiusOverride="180"}end
    local before=#sv.out
    check(sv.run("AcceptInput",ent,"Explode")==nil,"native explosion observation preserves input returns")
    sv.flush();check(#sv.out==before+1,"native env_explosion forwards without a damage victim")
    cl.deliver(sv.out[#sv.out]);check(cl.impulses[#cl.impulses][2]==180 and #ent.inputs==0,"native input uses exact radius and never fires a Source input")
    ent.class="env_physexplosion";ent.pos=Vector(1000,0,0);sv.time=sv.time+.2
    sv.run("AcceptInput",ent,"Explode");sv.flush();check(#sv.out==before+2,"physical explosions use the same bounded route")
    local grenade=newEntity("npc_grenade_frag",{pos=Vector(2000,0,0)})
    sv.flush();check(not (sv.hooks.EntityEmitSound and sv.hooks.EntityEmitSound["NLGlass.BlastSound"]) and not (sv.hooks.SetupMove and sv.hooks.SetupMove["NLGlass.PlayerContact"]),"nothing is asked on a map without glass")
    local one=pane();check(sv.hooks.EntityEmitSound["NLGlass.BlastSound"] and sv.hooks.SetupMove["NLGlass.PlayerContact"],"and everything with the first pane") sv.flush() before=#sv.out-2
    grenade.GetInternalVariable=function(_,name)return name=="m_flDamage" and 75 or 250 end
    local data={OriginalSoundName="BaseGrenade.Explode",Entity=grenade}
    check(sv.run("EntityEmitSound",data)==nil and data.OriginalSoundName=="BaseGrenade.Explode","native grenade sound is observed without modification")
    sv.flush();check(#sv.out==before+3,"grenade explosion forwards with no Source damage callback")
elseif scenario=="r9_clear" then
    local admin=newEntity("player",{admin=true});cl.player=admin
    local panel=cl.panel();cl.NLGlass.BuildSettings(panel)
    -- (By their words: the page above them grows.)
    local function button(words) for _,c in ipairs(panel.controls) do if c.DoClick and c.label==words then return c end end end
    local everyone="Clear broken glass for everyone"
    button("Clear broken glass").DoClick();check(cl.clears==1,"local Clear button clears only local debris")
    button(everyone).DoClick();check(cl.out[#cl.out].name=="nlglass_clear_debris","everyone button sends the bounded admin route")
    local outsider=newEntity("player",{admin=false});local before=#sv.out
    sv.deliver(cl.out[#cl.out],outsider);check(#sv.out==before,"non-admin cannot clear everyone")
    sv.deliver(cl.out[#cl.out],admin);check(#sv.out==before+1,"listen-server admin clears everyone")
    local records=cl.NLGlass.Client.records;cl.deliver(sv.out[#sv.out])
    check(cl.clears==2 and cl.NLGlass.Client.records==records,"debris-only clear retains authoritative pane records")
    sv.deliver(cl.out[#cl.out],admin);check(#sv.out==before+1,"global clear has a one-second cooldown")
    cl.game.SinglePlayer=function()return false end
    cl.GetGlobalBool=function(name)return name=="NLGlass.ListenServer"end
    panel=cl.panel();cl.NLGlass.BuildSettings(panel);check(button(everyone)~=nil,"remote listen-server admin also gets the everyone button")
    cl.GetGlobalBool=function()return false end
    panel=cl.panel();cl.NLGlass.BuildSettings(panel);check(button("Clear broken glass") and not button(everyone),"dedicated-server admin retains local-only clearing")
    cl.game.SinglePlayer=function()return true end
    cl.player=outsider;panel=cl.panel();cl.NLGlass.BuildSettings(panel)
    check(button("Clear broken glass") and not button(everyone),"non-admin has local clear and no everyone button")
    cl.RunConsoleCommand("rtx_glass_sounds","0");cl.RunConsoleCommand("rtx_glass_rain","0");cl.RunConsoleCommand("rtx_glass_give","0");panel.controls[#panel.controls].DoClick()
    check(cl.GetConVar("rtx_glass_sounds"):GetInt()==100 and cl.GetConVar("rtx_glass_rain"):GetInt()==1 and cl.GetConVar("rtx_glass_give"):GetInt()==100,"non-admin Reset restores the local settings")
    -- Percent: half as loud, silent at nothing; the switch of before is kept as silence, once.
    local volumes={} cl.sound.Play=function(_,_,_,_,volume) volumes[#volumes+1]=volume end
    cl.EyePos=function() return Vector() end
    check(cl.NLGlass.Sounds.Play("break_medium",Vector(),1,100,1,3),"heard")
    cl.RunConsoleCommand("rtx_glass_sounds","50") cl.NLGlass.Sounds.setting=cl.GetConVar("rtx_glass_sounds") cl.NLGlass.Sounds.Play("break_medium",Vector(),1,100,1,3)
    near(volumes[2],volumes[1]/2,"half as loud")
    cl.RunConsoleCommand("rtx_glass_sounds","0") cl.NLGlass.Sounds.setting=cl.GetConVar("rtx_glass_sounds")
    check(not cl.NLGlass.Sounds.Play("break_medium",Vector(),1,100,1,3) and #volumes==2,"silent at nothing")
    local before=realm(false) before.CreateClientConVar=function(name,value) local c=before.CreateConVar(name,name=="rtx_glass_debris_sounds" and "0" or value) return c end
    before.include("autorun/nlglass.lua")
    check(before.GetConVar("rtx_glass_sounds"):GetInt()==0 and before.GetConVar("rtx_glass_debris_sounds"):GetInt()==1,"who had it off keeps their silence")
elseif scenario=="budget" then
    local panel=cl.panel() cl.NLGlass.BuildSettings(panel)
    check(panel.controls[13].hi==8192,"budget slider respects the debris convar's 8192 cap")
elseif scenario=="topology" then
    local ent,r=pane()
    r.state=F.New(S.Definition({{-128,-64},{128,-64},{128,64},{-128,64}},1,"annealed",1))
    for i=1,100 do F.Apply(r.state,{x=(i*37)%240-120,y=(i*19)%112-56,energy=80000,seed=900+i,kind="sharp",dx=0,dy=0,dz=1},false,true) end
    local start=#sv.out+1 S.Snapshot(r) network(cl,start)
    local cr=cl.NLGlass.Client.records[r.id]
    check(#cr.state.cells==#r.state.cells and #cr.state.groups==#r.state.groups,"bounded coarsening tree survives the actual wire")
    check(sv.out[#sv.out].bits<65533*8,"near-cap snapshot fits one GMod message")
    print(string.format("snapshot_cells=%d groups=%d bytes=%.0f",#r.state.cells,#r.state.groups,math.ceil(sv.out[#sv.out].bits/8)))
    start=#sv.out+1
    local _,pieces=S.Impact(r,{x=0,y=0,energy=600000,seed=712,kind="sharp",dx=0,dy=0,dz=1})
    network(cl,start)
    check(#pieces==#cl.debris[1].pieces,"snapshot's next break releases the same pieces")
    for i,p in ipairs(pieces) do
        near(p.poly[1][1],cl.debris[1].pieces[i].poly[1][1],"snapshot piece x")
        near(p.poly[1][2],cl.debris[1].pieces[i].poly[1][2],"snapshot piece y")
    end
elseif scenario=="client_build" then
    cl.game.SinglePlayer=function() return false end
    local ent,r=pane() network(cl,1)
    for i=1,2 do local start=#sv.out+1 ent:OnTakeDamage(damage(sv.DMG_BULLET,15)) network(cl,start) end
    local start=#sv.out+1 ent:OnTakeDamage(damage(sv.DMG_BULLET,15))
    local physicsBuilds,meshBuilds=ent.physicsBuilds,cl.meshBuilds
    for i=start,#sv.out do cl.deliver(sv.out[i]) end
    check(cl.meshBuilds>meshBuilds,"break builds the visible hole in the receiving frame")
    check(ent.physicsBuilds==physicsBuilds and ent.notSolid,"the engine's slow collision not, and nothing is in the way until it is there")
    local built=cl.meshBuilds
    check(built-meshBuilds==2,"the frame of the break builds the glass that is left and the edge of the hole, no pre-state")
    cl.run("Think") check(cl.meshBuilds==built,"receiving frame does not repeat the immediate hole build")
    cl.frame()
    check(cl.meshBuilds-built==1,"the cracks follow one frame later (the hearts fell with the glass they were on)")
    check(ent.physicsBuilds==physicsBuilds,"nor beside them")
    built=cl.meshBuilds cl.frame() check(ent.physicsBuilds==physicsBuilds+1 and not ent.notSolid,"it has a frame of its own, for prediction")
    cl.frame() cl.frame() check(cl.meshBuilds==built and ent.physicsBuilds==physicsBuilds+1,"and then nothing is built again")
    -- Where nobody else plays nothing is predicted: the copy waits until the pane has had its peace.
    cl.game.SinglePlayer=function() return true end
    sv.flush() start=#sv.out+1
    for x=-39,39,26 do ent:OnTakeDamage(damage(sv.DMG_BULLET,15,Vector(x,29,0))) end
    check(#sv.out>=start+3 and not r.state.all,"shots beside the hole count") sv.flush() physicsBuilds=ent.physicsBuilds network(cl,start)
    for _=1,20 do cl.frame() end check(ent.physicsBuilds==physicsBuilds and ent.notSolid,"alone: not while it is being shot at")
    cl.time=cl.time+.6 cl.frame() cl.frame() check(ent.physicsBuilds==physicsBuilds+1 and not ent.notSolid,"but half a second later, once")
    local spawned=#cl.debris cl.deliver(sv.out[start])
    check(#cl.debris==spawned,"repeated break packet never scatters the same pieces twice")
    local ent2,r2=pane() start=#sv.out+1 S.Snapshot(r2) network(cl,start)
    physicsBuilds,meshBuilds=ent2.physicsBuilds,cl.meshBuilds
    start=#sv.out+1 ent2:OnTakeDamage(damage(sv.DMG_BULLET,0.001)) network(cl,start)
    check(ent2.physicsBuilds==physicsBuilds and cl.meshBuilds==meshBuilds,"pending weak energy does not rebuild geometry or collision")
elseif scenario=="draw_cull" then
    local ent,r=pane() ent:OnTakeDamage(damage(sv.DMG_BULLET,15))
    pane("annealed",Vector(20000,0,0)) pane("annealed",Vector(0,0,2500)) pane("annealed",Vector(300,0,500))
    network(cl,1) cl.run("PostDrawTranslucentRenderables",false,false)
    local transforms,matrices,lookups,draws=cl.transforms,cl.matrices,sv.classLookups,cl.meshDraws
    for i=1,20 do cl.run("PostDrawTranslucentRenderables",false,false) end
    check(cl.transforms==transforms and cl.matrices==matrices and sv.classLookups==lookups,"stationary draw has no LocalToWorld, new Matrix or class lookup")
    check(cl.meshDraws-draws==100,"what is far or far behind the eye is skipped; the near pane is glass, hole, heart and cracks, one close behind the eye is glass")
    cl.eye=Vector(0,0,4500) draws=cl.meshDraws cl.run("PostDrawTranslucentRenderables",false,false)
    check(cl.meshDraws-draws==3,"from afar only the three panes in view: glass without what is thinner than a pixel") cl.eye=nil
    ent:SetPos(Vector(10,0,0)) cl.run("PostDrawTranslucentRenderables",false,false)
    check(cl.transforms==transforms+1,"moving pane refreshes its transform once")
elseif scenario=="draw_state" then
    -- Each mesh is drawn with its own pane's matrix, colour, alpha and material; the state is left clean, and set only
    -- where it changes.
    cl.cvars.rtx_glass_show_cracks.value="1"
    local first,r1=pane() first:OnTakeDamage(damage(sv.DMG_BULLET,15)) -- cracked: its crack mesh is drawn too
    local _,r2=pane("annealed",Vector(40,0,0)) local _,r3=pane("annealed",Vector(80,0,0))
    local _,r4=pane("annealed",Vector(120,0,0)) local gone,r5=pane("annealed",Vector(160,0,0))
    pane("annealed",Vector(20000,0,0)) -- out of range: never drawn
    network(cl,1)
    local V=cl.NLGlass.Client
    V.records[r2.id].red=0.5 V.records[r3.id].alpha=0.4 V.records[r4.id].material="other_glass"
    local state,log,calls
    cl.cam.PushModelMatrix=function(m) state.matrix=m end
    cl.cam.PopModelMatrix=function() state.matrix=nil end
    cl.render.SetColorModulation=function(r,g,b) calls=calls+1 state.red,state.green,state.blue=r,g,b end
    cl.render.SetBlend=function(a) calls=calls+1 state.alpha=a end
    cl.render.SetMaterial=function(m) calls=calls+1 state.material=m end
    local function watch(mesh,name)
        if not mesh then return end
        mesh.Draw=function()
            log[#log+1]=table.concat({name,tostring(state.matrix),tostring(state.red),tostring(state.green),
                tostring(state.blue),tostring(state.alpha),tostring(state.material)}," ")
        end
    end
    local function frame()
        state={red="?",green="?",blue="?",alpha="?",material="?"} log={} calls=0
        for id,rec in pairs(V.records) do for _,part in ipairs({"mesh","rim","cracks1","crush1","cracks2","crush2"}) do watch(rec[part],part..id) end end
        cl.run("PostDrawTranslucentRenderables",false,false)
        table.sort(log)
        return table.concat(log,"\n"),calls,#log
    end
    local look=cl.NLGlass.Look
    local function wanted()
        local out={}
        for id,rec in pairs(V.records) do if rec.ox<8000 then
            local function row(part,red,green,blue,alpha,material)
                if rec[part] then out[#out+1]=table.concat({part..id,tostring(rec.matrix),tostring(red),tostring(green),tostring(blue),tostring(alpha),tostring(material)}," ") end
            end
            row("mesh",rec.red,rec.green,rec.blue,rec.alpha,rec.material)
            row("rim",1,1,1,1,look.Edge) row("cracks1",1,1,1,1,look.Crack) row("crush1",1,1,1,1,look.Crush)
        end end
        table.sort(out) return table.concat(out,"\n"),#out
    end
    local drawn,newCalls,count=frame()
    local expected,number=wanted()
    check(count==8 and number==8,"five panes, and the hole, heart and cracks of the hit one; the distant pane is not drawn: "..count)
    check(drawn==expected,"each mesh is drawn with its pane's matrix, colour, alpha and material")
    check(state.red==1 and state.green==1 and state.blue==1 and state.alpha==1 and state.matrix==nil,"the loop leaves white, opaque and no matrix")
    check(newCalls<=2*2+2*2+1+7,"a state call only where a value changes: "..newCalls)
    local start=#sv.out+1 gone:Remove() sv.flush() network(cl,start)
    check(V.records[r5.id]==nil,"the removed pane's record is gone")
    local records=0 for _ in pairs(V.records) do records=records+1 end
    check(V.count==records and V.list[V.count+1]==nil,"the draw list holds exactly the records")
    for i=1,V.count do
        check(V.list[i].slot==i and V.records[V.list[i].id]==V.list[i],"every record sits at its slot")
    end
    local after,_,afterCount=frame()
    check(after==wanted() and afterCount==7,"after a removal the other four panes are drawn as before")
    V.Clear() check(V.count==0 and next(V.list)==nil,"clearing empties the draw list")
    check(select(3,frame())==0,"an empty list draws nothing")
elseif scenario=="initial_sync" then
    local a=pane() local b=pane()
    local remote=realm(false) remote.ents=sv.ents remote.include("autorun/nlglass.lua")
    remote.player=newEntity("player",{flags={player=true}})
    local before=#sv.out sv.run("PlayerInitialSpawn",remote.player) sv.flush()
    check(#sv.out==before,"joining player is sent no premature duplicate push")
    remote.run("InitPostEntity") remote.run("InitPostEntity") remote.flush()
    check(#remote.out==1,"client readiness requests initial state once")
    sv.deliver(remote.out[1],remote.player)
    check(#sv.out==before,"the initial push is paced, never written inside the request handler")
    sv.flush()
    check(#sv.out-before==2,"one initial push contains both panes once")
    -- R19 (glass F-02): one full initial sync per connection, however late the repeat.
    sv.time=sv.time+60 sv.deliver(remote.out[1],remote.player) sv.flush()
    check(#sv.out-before==2,"a repeated full sync is ignored for the rest of the connection")
elseif scenario=="target_sync" then
    local a,r=pane() local b,r2=pane() network(cl,1)
    cl.player=newEntity("player",{flags={player=true}})
    local function mismatch(record)
        sv.net.Start("nlglass_hit") sv.net.WriteUInt(record.id,32) sv.net.WriteUInt(100,32) sv.net.WriteBool(false)
        sv.NLGlass.Protocol.WriteImpact({x=0,y=0,energy=180000,seed=81,kind="sharp",dx=0,dy=0,dz=1})
        sv.net.WriteBool(false) sv.net.WriteBool(false) sv.net.Broadcast() cl.deliver(sv.out[#sv.out])
    end
    mismatch(r) local request=cl.out[#cl.out]
    check(request.tokens[1] and request.tokens[1][2]==r.id,"revision mismatch names just the affected pane")
    local before=#sv.out sv.deliver(request,cl.player) sv.flush()
    check(#sv.out==before+1 and sv.out[#sv.out].tokens[1][2]==r.id,"server resync sends only that pane")
    mismatch(r2) request=cl.out[#cl.out] before=#sv.out sv.deliver(request,cl.player) sv.flush()
    check(#sv.out==before+1 and sv.out[#sv.out].tokens[1][2]==r2.id,"different panes can resync in the same frame")
elseif scenario=="sync_pacing" then
    -- R19 (glass F-02): a late join on a map with many near-cap cracked panes is paced per player.
    local records={}
    for i=1,12 do
        local _,r=pane()
        r.state=F.New(S.Definition({{-128,-64},{128,-64},{128,64},{-128,64}},1,"annealed",1))
        for k=1,100 do F.Apply(r.state,{x=(k*37+i)%240-120,y=(k*19)%112-56,energy=80000,seed=900+k+i*131,kind="sharp",dx=0,dy=0,dz=1},false,true) end
        records[i]=r
    end
    sv.flush()
    local function player() return newEntity("player",{flags={player=true}}) end
    local function request(ply,id)
        cl.net.Start("nlglass_sync") cl.net.WriteUInt(id,32) cl.net.SendToServer()
        sv.deliver(cl.out[#cl.out],ply)
    end
    -- One server tick: run the timers queued so far (sv.flush would run every later round too).
    local function tick()
        local start=#sv.out+1
        local queue=sv.queue sv.queue={} for _,f in ipairs(queue) do f() end
        local sent={} for i=start,#sv.out do sent[#sent+1]=sv.out[i] end
        return sent
    end
    local function bytes(packet) return math.ceil(packet.bits/8) end
    local joiner=player()
    local before=#sv.out request(joiner,0)
    check(#sv.out==before,"the full sync writes nothing inside the request handler")
    local seen,ticks,largest={},0,0
    repeat
        local sent=tick() ticks=ticks+1
        local spent=0
        for k,packet in ipairs(sent) do
            check(packet.target==joiner and packet.name=="nlglass_state","paced snapshots go to the joiner alone")
            if k>1 then check(spent<S.SYNC_BYTES,"a tick sends another pane only while under the per-player budget") end
            spent=spent+bytes(packet) largest=math.max(largest,bytes(packet))
            local id=packet.tokens[1][2] seen[id]=(seen[id] or 0)+1
        end
        check(spent<S.SYNC_BYTES+largest,"a tick ends within the budget plus the one pane that crossed it")
        if ticks==1 then
            check(#sent>=1 and spent>=S.SYNC_BYTES,"the first tick fills the budget")
            -- A targeted resync is served before the rest of the full sync.
            local first=sent[1].tokens[1][2] request(joiner,first)
            local following=tick() ticks=ticks+1
            check(#following>=1 and following[1].tokens[1][2]==first,"a targeted resync goes first")
            for _,packet in ipairs(following) do local id=packet.tokens[1][2] seen[id]=(seen[id] or 0)+1 end
            seen[first]=seen[first]-1
        end
    until #sent==0 or ticks>100
    check(ticks>3 and largest>4096,"twelve near-cap panes take several ticks: "..ticks.." ticks, largest "..largest.." bytes")
    for _,r in ipairs(records) do check(seen[r.id]==1,"every pane arrives exactly once") end
    sv.time=sv.time+60 request(joiner,0)
    check(#tick()==0 and next(S.syncQueues)==nil,"one full initial sync per connection")
    -- Two joiners at once: each has its own budget in every tick.
    local a,b=player(),player()
    request(a,0) request(b,0)
    local sent=tick() local perPlayer={}
    for _,packet in ipairs(sent) do perPlayer[packet.target]=(perPlayer[packet.target] or 0)+bytes(packet) end
    check(perPlayer[a] and perPlayer[b] and perPlayer[a]>=S.SYNC_BYTES and perPlayer[b]>=S.SYNC_BYTES,"both joiners progress in the same tick")
    -- A pane removed before its turn goes out as a removal, never as a stale snapshot.
    local gone=records[12] S.Forget(gone)
    local states,removals=0,0
    repeat
        sent=tick()
        for _,packet in ipairs(sent) do
            if packet.target==a and packet.name=="nlglass_state" and packet.tokens[1][2]==gone.id then states=states+1 end
            if packet.target==a and packet.name=="nlglass_remove" then removals=removals+1 end
        end
    until #sent==0
    check(states==0 and removals==1,"a pane removed while queued is sent as a removal")
    -- A player who leaves mid-sync is dropped; cleanup clears every queue.
    local leaver,stayer=player(),player()
    request(leaver,0) request(stayer,0) leaver.valid=false
    sent=tick()
    for _,packet in ipairs(sent) do check(packet.target~=leaver,"nothing goes to a player who left") end
    check(S.syncQueues[leaver]==nil,"the leaver's queue is dropped")
    sv.run("PreCleanupMap")
    check(next(S.syncQueues)==nil and #tick()==0,"cleanup clears the queues")
elseif scenario=="lit_cracks" then
    local ent,r=pane() ent:OnTakeDamage(damage(sv.DMG_BULLET,15)) network(cl,1)
    local cr=cl.NLGlass.Client.records[r.id]
    -- With the package: textures whose hash its Remix mod knows. A decal is lit where the ray meets its front: Source's
    -- front is the side its corners run round clockwise.
    for _,name in ipairs({"edge","crack","crush"}) do
        local material=cl.materials["nlglass_"..name]
        check(material and material.shader=="UnlitGeneric" and material.parameters["$basetexture"]=="nlglass/"..name,"the package's own "..name)
    end
    local function face(list,side,what)
        check(#list>0 and #list%4==0,what..": whole quads")
        for i=1,#list,4 do
            local a,b,c,d=list[i],list[i+1],list[i+2],list[i+3]
            check((b.pos-a.pos):Cross(c.pos-a.pos):Dot(a.normal)<=1e-9 and (c.pos-a.pos):Cross(d.pos-a.pos):Dot(a.normal)<=1e-9,what..": corners run clockwise seen from outside")
            for _,v in ipairs({a,b,c,d}) do
                check(v.normal.z==side and v.pos.z*side>0.14 and v.pos.z*side<0.19,what..": just outside its face, at "..v.pos.z)
                check(math.abs(v.pos.x)<48.8 and math.abs(v.pos.y)<32.8,"on the pane")
            end
        end
    end
    face(cr.cracks1.triangles,1,"cracks") face(cr.crush1.triangles,1,"heart")
    -- The other face is built when somebody looks at it, once, and both stay from then on.
    check(not cr.cracks2,"nobody has seen the back")
    cl.eye,cl.look=Vector(0,0,-150),Vector(0,0,1) local builds=cl.meshBuilds
    cl.run("PostDrawTranslucentRenderables",false,false) cl.frame() cl.frame()
    face(cr.cracks2.triangles,-1,"cracks behind") face(cr.crush2.triangles,-1,"heart behind") check(cr.cracks1,"the front stays")
    builds=cl.meshBuilds
    for i=1,10 do cl.eye.z,cl.look.z=-cl.eye.z,-cl.look.z cl.run("PostDrawTranslucentRenderables",false,false) cl.frame() end
    check(cl.meshBuilds==builds,"looking from both sides by turns builds nothing") cl.eye,cl.look=nil,nil
    local half=cl.NLGlass.Look.Half(1)
    check(half==0.14,"a pane of one unit looks like window glass, 7 mm")
    for _,part in ipairs({"mesh","rim"}) do
        local list,corners=cr[part].triangles,part=="rim" and 4 or 3 -- the walls are quads
        check(#list%corners==0,"whole faces")
        for i=1,#list,corners do
            local a,b,c=list[i],list[i+1],list[i+2]
            local cross=(b.pos-a.pos):Cross(c.pos-a.pos)
            check(cross:LengthSqr()<1e-9 or cross:Dot(a.normal+b.normal+c.normal)<0,part..": corners run clockwise seen from outside")
            check(math.abs(a.pos.z)<=half+.0061,"nothing sticks out of the glass but the flakes along a rim, by the breadth of a hair")
        end
    end
    -- Without the package's files the game's own white and glass do.
    local plain=realm(false) plain.traced=false plain.cvars=sv.cvars plain.ents=sv.ents plain.include("autorun/nlglass.lua")
    network(plain,1)
    local material=plain.materials.nlglass_frost_lit
    check(material and material.shader=="VertexLitGeneric" and material.parameters["$basetexture"]=="models/debug/debugwhite","cracks of the game's own white")
    local pr=plain.NLGlass.Client.records[r.id]
    check(pr.material=="models/props_combine/health_charger_glass" and pr.cracks1 and not pr.rim and not pr.crush1,"one material for the glass, thin lines for the cracks")
elseif scenario=="walk_run" then
    check(sv.GetConVar("rtx_glass_player_break_speed"):GetFloat()==250,"default contact threshold separates walking and running")
    local ply=newEntity("player",{pos=Vector(16,0,0),flags={player=true},admin=true})
    for _,speed in ipairs({200,249,250,400}) do
        local ent,r=pane() ent.angles=angle(Vector(0,1,0),Vector(0,0,1),Vector(1,0,0))
        S.Refresh(r) ply.velocity=Vector(-speed,0,0)
        check((D.FromBody(r,ply)~=nil)==(speed>=250),"normal contact threshold at speed "..speed)
        local mv={GetOrigin=function() return ply.pos end,GetVelocity=function() return ply.velocity end}
        sv.traceResult={Hit=true,Entity=ent,Fraction=0,HitPos=ply.pos}
        sv.run("SetupMove",ply,mv) sv.flush()
        check((r.state.revision>0)==(speed>=250),"movement sweep keeps walking glass intact and breaks for running")
        -- the player's physics shadow reports a collision too; it must follow the same rule
        local ent2,r2=pane() ent2.angles=ent.angles S.Refresh(r2)
        ply.phys=physics(85,ply.velocity)
        ent2:PhysicsCollide({HitEntity=ply,HitObject=ply.phys,TheirOldVelocity=ply.velocity,HitPos=Vector(0.5,0,0)}) sv.flush()
        check((r2.state.revision>0)==(speed>=250),"a player's shadow collision keeps walking glass intact at speed "..speed)
    end
    cl.player=ply local panel=cl.panel() cl.NLGlass.BuildSettings(panel)
    check(panel.controls[10].value==250,"menu displays the shared default")
    sv.cvars.rtx_glass_player_break_speed.value="180" panel.controls[#panel.controls].DoClick()
    sv.deliver(cl.out[#cl.out],ply)
    check(sv.GetConVar("rtx_glass_player_break_speed"):GetFloat()==250 and panel.controls[10].value==250,"Reset to Defaults restores 250 in server and menu")
elseif scenario=="settings_migration" then
    local function value(name) return sv.GetConVar(name):GetFloat() end
    check(value("rtx_glass_player_break_speed")==250 and value("rtx_glass_velocity_transfer")==1,"the old add-on's contact speed and velocity transfer are reset once, before the first map makes its windows")
    check(value("rtx_glass_player_mass")==85,"the old add-on's three numbers together are nobody's choice: the mass goes back too")
    check(value("rtx_glass_settings_version")==3,"the migration is recorded")
    sv.RunConsoleCommand("rtx_glass_player_break_speed","300") S.MigrateSettings()
    check(value("rtx_glass_player_break_speed")==300,"a later choice survives the next start")
    -- Until 2026-12-24 the companion's first-run defaults wrote the same three after the first migration.
    local function saved(version,speed,mass,transfer)
        for name,v in pairs({rtx_glass_settings_version=version,rtx_glass_player_break_speed=speed,rtx_glass_player_mass=mass,rtx_glass_velocity_transfer=transfer}) do
            sv.RunConsoleCommand(name,tostring(v))
        end
        S.MigrateSettings()
        return value("rtx_glass_player_break_speed"),value("rtx_glass_player_mass"),value("rtx_glass_velocity_transfer")
    end
    local speed,mass,transfer=saved(1,80,80,2)
    check(speed==250 and mass==85 and transfer==1,"what the first start wrote goes back once")
    speed,mass,transfer=saved(1,80,85,2)
    check(speed==80 and mass==85 and transfer==2,"a player's own choice of two of them stays")
    speed,mass,transfer=saved(2,80,80,2)
    check(speed==80 and mass==80 and transfer==2,"chosen after the migration, the three stay")
    -- The kind of map windows has a new name, because it has a new default: only who chose tempered glass finds it again.
    local function windows(version,old,new)
        for name,v in pairs({rtx_glass_settings_version=version,rtx_glass_map_kind=old,rtx_glass_windows=new}) do sv.RunConsoleCommand(name,tostring(v)) end
        S.MigrateSettings() return sv.GetConVar("rtx_glass_windows"):GetString()
    end
    check(windows(2,"annealed","auto")=="auto","what everybody had becomes automatic")
    check(windows(2,"tempered","auto")=="tempered","a chosen kind is taken over")
    check(windows(3,"tempered","auto")=="auto","once")
elseif scenario=="window_kinds" then
    -- What a map's window is made of: name, place and size say it, unless the setting does.
    local function window(width,height,upright,material,windows)
        sv.RunConsoleCommand("rtx_glass_windows",windows or "auto")
        local w,h=width/2,height/2
        local front={Vector(-w,-h,0.5),Vector(w,-h,0.5),Vector(w,h,0.5),Vector(-w,h,0.5)}
        local cloud={} for _,z in ipairs({-0.5,0.5}) do for _,i in ipairs({1,2,3,1,3,4}) do cloud[#cloud+1]={pos=Vector(front[i].x,front[i].y,z)} end end
        local ent=newEntity("func_breakable_surf",{phys=physics(30,Vector(),"glass",{cloud}),
            angles=upright and angle(Vector(0,1,0),Vector(0,0,1),Vector(1,0,0)) or zero,
            surfaces={{GetVertices=function() return front end,GetMaterial=function() return material or "glass/window01" end}}})
        S.ReplaceSurface(ent) local r=S.surfaces[ent] return r.state.def.kind,r.frame.material,r
    end
    check(window(60,48,true)=="annealed","a window in a wall is window glass")
    check(window(120,132,true)=="tempered","a shop front is tempered")
    check(window(44,96,true)=="tempered","a glass door too")
    check(window(12,96,true)=="annealed","a slit is no door")
    -- The engine takes a pane for what its stand-in is made of: glass, not the tile whose dust every bullet raised.
    local _,_,up=window(60,48,true)
    check(up.entity.model==S.MODEL and S.MODEL:find("/glass/glass_",1,true) and up.entity:GetPhysicsObject():GetMaterial()=="glass","glass to the engine too")
    check(up.entity:ImpactTrace({},DMG_BULLET)==true,"the engine leaves its own cloud out at a pane")
    check(window(120,132,false)=="wired","a roof light is wired")
    check(window(60,48,true,"glass/wire_window")=="wired","so is what is called so")
    check(window(120,132,true,nil,"annealed")=="annealed","the setting comes first")
    check(select(2,window(60,48,true,"glass/greenhouse/window"))=="nlglass/clear","the folder's name says nothing about the colour")
    for name,wanted in pairs({["glass/office_green_break"]="green",["de/tint01"]="grey",["glass/frostedglass"]="frost",["x/bluepane"]="blue",["x/bronze"]="bronze"}) do
        check(select(2,window(60,48,true,name))=="nlglass/"..wanted,name.." looks like "..wanted)
    end
    -- Wired glass cracks and stays: the net holds what a bullet only cracked, and nothing falls for want of support.
    local _,_,r=window(96,64,true,"glass/wired")
    local whole=F.Area(r.state.def.outline)
    for i=1,8 do S.Impact(r,D.FromDamage(r,damage(sv.DMG_BULLET,15,Vector(0,i*5-20,0)))) end
    local area=0 for _,p in ipairs(F.Remaining(r.state)) do area=area+F.Area(p) end
    check(not r.state.all and #r.state.impacts==8 and area>whole*0.85,"eight rounds leave it standing: "..area.." of "..whole)
    -- A bullet goes through the skin of tempered glass, and all of it lets go.
    _,_,r=window(120,132,true) local rounds=0
    repeat rounds=rounds+1 S.Impact(r,D.FromDamage(r,damage(sv.DMG_BULLET,5))) until r.state.all or rounds>9
    check(rounds>=2 and rounds<=4,"a shop front bursts after a few pistol rounds: "..rounds)
    network(cl,1)
elseif scenario=="rain" then
    -- Rain in the package's weather: drops run down the panes under the open sky, whichever way a pane's axes point.
    local function upright(u,v,n) return angle(u,v,n) end
    local a=pane() a.angles=upright(Vector(0,1,0),Vector(0,0,1),Vector(1,0,0)) local ra=S.byEntity[a]
    local b=pane("annealed",Vector(50,0,0)) b.angles=upright(Vector(0,0,-1),Vector(0,1,0),Vector(1,0,0)) local rb=S.byEntity[b] -- lies on its side
    local inside=pane("annealed",Vector(500,0,0)) inside.angles=a.angles local ri=S.byEntity[inside]
    local roof=pane("annealed",Vector(0,60,0)) local rf=S.byEntity[roof]
    for _,r in ipairs({ra,rb,ri,rf}) do S.Snapshot(r) cl.deliver(sv.out[#sv.out]) end
    local records=cl.NLGlass.Client.records local Look=cl.NLGlass.Look
    cl.MASK_SOLID_BRUSHONLY=1 local traces=0
    local answers=false -- for a while after a map starts the engine's newer builds answer no trace at all
    cl.util.TraceLine=function(t) if answers then traces=traces+1 return {Hit=true,HitSky=t.start.x<400} end end
    cl.CreateConVar("nativeloader_weather","partlyCloudy") cl.NLGlass.Client.Weather()
    for _=1,6 do cl.frame() end
    check(records[ra.id].material=="nlglass/clear" and traces==0,"no rain, no question asked")
    cl.RunConsoleCommand("nativeloader_weather","rainstorm") cl.NLGlass.Client.Weather() for _=1,6 do cl.frame() end
    check(records[ra.id].material=="nlglass/clear","no answer yet") answers=true cl.NLGlass.Client.Weather() for _=1,6 do cl.frame() end
    check(records[ra.id].material==Look.Rain and records[rb.id].material==Look.Rain,"rain runs down what has the sky before it")
    check(records[ri.id].material=="nlglass/clear" and records[rf.id].material=="nlglass/clear","not indoors, nor on a roof light")
    for _,r in ipairs({ra,rb}) do
        local ent=r==ra and a or b
        for _,v in ipairs(records[r.id].mesh.triangles) do if math.abs(v.normal.z)>0.9 then
            local world=ent.angles.u*v.pos.x+ent.angles.v*v.pos.y
            near(v.v,-world.z/16,"down in the picture is down in the world") near(math.abs(v.u),math.abs(world.y)/16,"and across is across")
        end end
    end
    local asked=traces
    cl.RunConsoleCommand("nativeloader_weather","clear") cl.NLGlass.Client.Weather() for _=1,6 do cl.frame() end
    check(records[ra.id].material=="nlglass/clear","it dries")
    records[rb.id].frame.material="nlglass/green"
    cl.RunConsoleCommand("nativeloader_weather","drizzle") cl.NLGlass.Client.Weather() for _=1,6 do cl.frame() end
    check(records[ra.id].material==Look.Rain and traces==asked,"the sky is asked for once a pane")
    check(records[rb.id].material=="nlglass/green","a green window stays green: the drops are clear glass")
    local builds=cl.meshBuilds for _=1,5 do cl.NLGlass.Client.Weather() cl.frame() end check(cl.meshBuilds==builds,"steady rain builds nothing")
elseif scenario=="late_falls" then
    -- After a break a shard or two that hang by a thread come down later, the same ones for everybody; never more than three.
    local fallen,panes=0,0
    for i=1,24 do
        local ent,r=pane() panes=panes+1
        network(cl,#sv.out)
        local impact=D.Normalize(r,Vector(i%7*3-9,i%5*3-6,0),Vector(0,0,1),3000000,"blunt")
        impact.speed,impact.parts=300,{{x=impact.x,y=impact.y,r=11}}
        local start=#sv.out+1 S.Impact(r,impact) network(cl,start)
        local cr=cl.NLGlass.Client.records[r.id]
        check(#sv.late<=3 and r.falling>=1,"at most three wait: "..#sv.late)
        local function standing(state) local area=0 for _,p in ipairs(F.Remaining(state)) do area=area+F.Area(p) end return area,#F.Remaining(state) end
        for _=1,12 do
            start=#sv.out+1 local before=standing(r.state) local spawned=#cl.debris
            sv.pass(1) network(cl,start) cl.frame()
            local falls=0 for k=start,#sv.out do if sv.out[k].name=="nlglass_fall" then falls=falls+1 end end
            if falls>0 then
                fallen=fallen+falls
                check(standing(r.state)<before and #cl.debris==spawned+falls,"what falls is gone from the pane and lies with the pieces")
                for _,piece in ipairs(cl.debris[#cl.debris].pieces) do check(piece.near==0 and math.abs(piece.velocity.z)<30,"it lets go, nobody struck it") end
            end
            local a,n=standing(r.state) local b,m=standing(cr.state)
            check(n==m and math.abs(a-b)<0.01 and cr.state.revision==r.state.revision,"server and client keep the same pane")
            check(r.state.all or ent.physicsBuilds>=1,"its collision follows")
        end
        check(#sv.late==0 and r.falling==0,"then it is over")
        if not r.state.all then ent:Remove() sv.flush() end
    end
    check(fallen>=panes/2 and fallen<=panes*3,"some shards come down later: "..fallen.." of "..panes.." panes")
    -- A client that missed something asks for the pane; a repeated or stale message changes nothing.
    local ent,r=pane() network(cl,#sv.out)
    local start=#sv.out+1 for _=1,3 do ent:OnTakeDamage(damage(sv.DMG_BULLET,15)) end network(cl,start)
    local fall for _=1,12 do start=#sv.out+1 sv.pass(1) for k=start,#sv.out do if sv.out[k].name=="nlglass_fall" then fall=fall or sv.out[k] end end network(cl,start) end
    if fall then
        local cr=cl.NLGlass.Client.records[r.id] local revision,spawned=cr.state.revision,#cl.debris
        cl.deliver(fall) check(cr.state.revision==revision and #cl.debris==spawned,"a stale fall is ignored")
    end
elseif scenario=="leftovers" then
    -- What stays in a frame (ADR 0567) answers to everything that meets it, the same on the server and on every client, whether the
    -- pane was ours or the engine's; what is hit goes, and nothing of it holds up what took it out.
    cl.Entity=function() end network(cl,1) -- the client's own copy of the collision is another test's matter
    local V=cl.NLGlass.Client
    sv.cvars.rtx_glass_leftovers:SetString("200") sv.cvars.rtx_glass_windows:SetString("annealed")
    local function frame(native) -- a window that broke whole, with what stayed in its frame
        for _=1,20 do
            local ent,r
            if native then ent=brush() r=S.TrackNative(ent) sv.run("break_breakable",{entindex=ent.id,userid=0}) ent:Remove()
            else ent,r=pane() S.Impact(r,D.Fallback(r),true) end
            sv.flush()
            if r.state.open and not r.state.all and #r.state.cells>=4 then return r end
            if valid(r.entity) then r.entity:Remove() end sv.flush()
        end
        error("no window left anything")
    end
    local at=#sv.out+1
    local function same(r,what)
        for i=at,#sv.out do cl.deliver(sv.out[i]) end at=#sv.out+1 cl.frame()
        local c=V.records[r.id]
        if r.state.all then check(not c or c.state.all,what..": gone for everybody") return end
        check(c and not c.native and #c.state.cells==#r.state.cells and c.state.revision==r.state.revision,what..": the client has the same shards")
        for i,s in ipairs(r.state.cells) do check(s.id==c.state.cells[i].id and F.Area(s.poly)==F.Area(c.state.cells[i].poly),what..": to the last corner") end
        check(#r.entity.convexes==#F.Solids(r.state) and not r.entity.notSolid,what..": what stands is solid, and no more")
    end
    -- A blow somewhere on each shard, one after the other, until the frame is bare.
    local function clean(what,strike,leans,native) -- leans: a slow push may need a second to give way, a blow may not
        local r=frame(native) same(r,what.." before") local blows,first,idle=0,#r.state.cells,0
        local spawned=#cl.debris
        while not r.state.all and blows<60 do
            local c=r.state.cells[1] local p=Vector(c.center[1],c.center[2],0)
            local area=0 for _,s in ipairs(r.state.cells) do area=area+F.Area(s.poly) end
            strike(r,r.entity,p) sv.flush() blows=blows+1 same(r,what)
            local left=0 for _,s in ipairs(r.state.cells) do left=left+F.Area(s.poly) end
            idle=left<area-0.5 and 0 or idle+1
            check(idle<=(leans or 0),what..": what is struck goes, blow "..blows)
        end
        check(r.state.all and not S.records[r.id] and blows<=first*2+1,what.." cleans the frame: "..first.." shards, "..blows.." blows")
        check(#cl.debris>spawned,what..": what goes falls as pieces")
        return blows,first
    end
    local shooter=newEntity("player",{pos=Vector(0,0,-100),flags={player=true}})
    for _,native in ipairs({false,true}) do
        local tag=native and "engine's window: " or "pane: "
        clean(tag.."a pistol",function(r,ent,p) ent:OnTakeDamage(damage(sv.DMG_BULLET,5,p,shooter)) end,nil,native)
        clean(tag.."a crowbar",function(r,ent,p) ent:OnTakeDamage(damage(sv.DMG_CLUB,10,p+Vector(9,0,0),shooter)) end,nil,native)
        clean(tag.."the gravity gun",function(r,ent,p) ent:OnTakeDamage(damage(sv.DMG_PHYSGUN,1,p,shooter)) end,nil,native)
        clean(tag.."a carried crate",function(r,ent,p)
            local crate=newEntity("prop_physics",{phys=physics(25,Vector(0,0,45))}) crate.phys.half,crate.phys.pos=Vector(8,8,8),p-Vector(0,0,8)
            ent:PhysicsCollide({HitEntity=crate,HitObject=crate.phys,TheirOldVelocity=Vector(0,0,45),HitPos=p}) sv.flush()
            check(r.state.revision==0 or crate.phys.velocity.z>=26,"and it goes on: "..crate.phys.velocity.z)
        end,1,native)
        clean(tag.."a ragdoll's arm",function(r,ent,p)
            local doll=newEntity("prop_ragdoll") doll.bones={}
            for i=1,6 do doll.bones[i]=physics(4,Vector(0,0,110)) doll.bones[i].half,doll.bones[i].pos=Vector(5,2,2),p+Vector(i*3-3,0,-3) end
            ent:PhysicsCollide({HitEntity=doll,HitObject=doll.bones[1],TheirOldVelocity=Vector(0,0,110),HitPos=p})
        end,nil,native)
        clean(tag.."somebody who climbs through",function(r,ent,p)
            local climber=newEntity("player",{pos=p-Vector(0,0,17),flags={player=true}}) local slowed
            sv.tick=sv.tick+3
            sv.run("SetupMove",climber,{GetVelocity=function() return Vector(0,0,90) end,GetOrigin=function() return climber.pos end,SetVelocity=function(_,v) slowed=v end})
            check(not slowed or slowed.z<90 and slowed.z>80,"it costs them a little")
        end,20,native)
        clean(tag.."a character that brushes by",function(r,ent,p)
            local npc=newEntity("npc_citizen",{pos=p-Vector(0,0,17),velocity=Vector(0,0,80),flags={npc=true}})
            sv.tick=sv.tick+7 ent:Touch(npc)
        end,20,native)
    end
    -- Buckshot: every grain counts, not the last alone, though the engine tells of one damage.
    local r=frame() same(r,"buckshot before")
    local hits=math.min(4,#r.state.cells) local ids={}
    for i=1,hits do local c=r.state.cells[i] ids[c.id]=true
        S.Grain(r.entity,Vector(c.center[1],c.center[2],0)) end
    r.entity:OnTakeDamage(damage(sv.DMG_BUCKSHOT,hits*8,Vector(r.state.cells[1].center[1],r.state.cells[1].center[2],0),shooter)) sv.flush() same(r,"buckshot")
    local there=0 for _,c in ipairs(r.state.cells) do if ids[c.id] then there=there+1 end end
    check(there==0,"each grain takes the shard it meets: "..there.." of "..hits.." still stand")
    -- A blast shakes the frame out, near by all of it.
    r=frame() same(r,"a blast before") r.entity:OnTakeDamage(damage(sv.DMG_BLAST,60,Vector(0,0,-60))) sv.flush() same(r,"a blast")
    check(r.state.all or #r.state.cells<=2,"hardly anything stands after a blast")
    -- Through the gap between the shards everything passes unhindered and unheard.
    r=frame() same(r,"a gap before") local revision,sent=r.state.revision,#sv.out
    r.entity:OnTakeDamage(damage(sv.DMG_BULLET,15,Vector(0,0,0),shooter)) sv.flush()
    check(r.state.revision==revision and #sv.out==sent,"a shot through the gap changes nothing and tells nobody")
    -- Slow, or switched off, nobody takes anything along.
    local slow=newEntity("player",{pos=Vector(r.state.cells[1].center[1],r.state.cells[1].center[2],-17),flags={player=true}})
    local function move(speed) sv.tick=sv.tick+3 sv.run("SetupMove",slow,{GetVelocity=function() return Vector(0,0,speed) end,GetOrigin=function() return slow.pos end,SetVelocity=function() end}) end
    move(10) check(r.state.revision==revision,"who stands still touches nothing")
    sv.cvars.rtx_glass_touch:SetString("0") move(90) check(r.state.revision==revision,"nor who may not") sv.cvars.rtx_glass_touch:SetString("1")
    slow.movetype=8 move(90) check(r.state.revision==revision,"nor a ghost") slow.movetype=nil
    move(90) check(r.state.revision>revision,"and else they do")
    -- Some come down by themselves, not all; who joins later sees what stands.
    sv.cvars.rtx_glass_leftovers:SetString("100")
    local stood,fell,windows=0,0,0
    for i=1,20 do
        local ent,w=pane() S.Impact(w,D.Normalize(w,Vector(i-10,i%5*4,0),Vector(0,0,1),2000000,"blunt"),true) sv.flush()
        local before=w.state.all and 0 or #w.state.cells
        for _=1,27 do sv.pass(1) end same(w,"later")
        stood,fell,windows=stood+(w.state.all and 0 or #w.state.cells),fell+before-(w.state.all and 0 or #w.state.cells),windows+1
        if not w.state.all then
            local late=realm(false) late.cvars=sv.cvars late.include("autorun/nlglass.lua")
            local n=#sv.out+1 S.Snapshot(w) late.deliver(sv.out[n]) late.frame() at=#sv.out+1
            local c=late.NLGlass.Client.records[w.id]
            check(c.state.open and #c.state.cells==#w.state.cells and c.mesh,"who joins later sees the shards that stand")
            w.entity:Remove() sv.flush() at=#sv.out+1
        end
    end
    check(fell>=windows and stood>=windows/2,"some fall within half a minute, some stay: "..fell.." and "..stood.." of "..windows.." windows")
    -- After a clean-up, or in a save, no shards without their window.
    local w=frame(true) local ent=w.entity
    check(ent.NLGlassLeftover,"an entity of its own holds what is left") sv.run("PreCleanupMap") sv.run("PostCleanupMap")
    check(not valid(ent),"the window is back whole: what was left of it goes") check(#S.open==0,"and nothing is kept of it")
    -- Switched off, a touch takes nothing, but who runs gets through all the same: a frame may not hold anybody up for good.
    sv.cvars.rtx_glass_leftovers:SetString("200") r=frame(true) revision=r.state.revision
    slow.pos=Vector(r.state.cells[1].center[1],r.state.cells[1].center[2],-17) sv.cvars.rtx_glass_touch:SetString("0")
    move(200) check(r.state.revision==revision,"switched off: who walks takes nothing") move(300) check(r.state.revision>revision,"who runs does") sv.cvars.rtx_glass_touch:SetString("1")
    check(r.lastImpact.x==nil and r.lastImpact.energy,"nobody's body is held on to for a pane of ours")
    -- A window that a tool, a map's logic or an add-on takes away was not broken: nothing of it stays.
    for _=1,20 do local e=brush() local gone=S.TrackNative(e) e:Remove() sv.flush() check(gone.state.all and not S.records[gone.id],"a window that is only removed leaves nothing") end
    -- None left in the frame: then nothing comes down later either, not after a hole.
    sv.cvars.rtx_glass_leftovers:SetString("0")
    for i=1,20 do
        local _,holed=pane() S.Impact(holed,D.Normalize(holed,Vector(i-10,i%5*4,0),Vector(0,0,1),30000,"sharp")) sv.flush()
        local stands=#holed.state.cells for _=1,12 do sv.pass(1) end
        check(holed.state.all or #holed.state.cells==stands,"what stands round a hole stays") holed.entity:Remove() sv.flush()
    end
    -- A blast breaks a dozen of the engine's windows in one tick; what stays of them is made over several.
    sv.cvars.rtx_glass_leftovers:SetString("200") local street={}
    for i=1,12 do local e=brush() street[i]=S.TrackNative(e) sv.run("break_breakable",{entindex=e.id,userid=0}) e:Remove() end
    local shards,most,rounds=0,0,0 for _=1,3 do local q=sv.queue sv.queue={} for _,f in ipairs(q) do f() end end sv.time=sv.time+S.TAKE_DELAY
    while #sv.queue>0 and rounds<40 do
        rounds=rounds+1 local q=sv.queue sv.queue={} sv.time=sv.time+1/66 local now=0
        local before={} for _,x in ipairs(street) do before[x]=valid(x.entity) end
        for _,f in ipairs(q) do f() end
        for _,x in ipairs(street) do if valid(x.entity) and not before[x] then now=now+#x.state.cells end end
        most,shards=math.max(most,now),shards+now
    end
    check(shards>30 and most<=32 and #S.leaving==0,"a few windows a tick: "..shards.." shards, at most "..most)
elseif scenario=="windows_choice" then
    -- What a map's windows are is chosen while the game runs; "game" gives them back to the engine.
    sv.cvars.rtx_glass_windows:SetString("annealed")
    local surface,native=brush("func_breakable_surf"),brush() sv.run("InitPostEntity")
    local held,watched=S.surfaces[surface],S.byEntity[native]
    check(held and watched and surface.noDraw,"both are taken")
    local broken=brush("func_breakable_surf") S.ReplaceSurface(broken) local half=S.surfaces[broken]
    for _=1,3 do half.entity:OnTakeDamage(damage(sv.DMG_BULLET,15)) end sv.flush()
    check(half.state.open,"one has a hole")
    sv.cvars.rtx_glass_windows:SetString("wired") S.Retake() sv.flush()
    check(held.state.def.kind=="wired" and watched.state.def.kind=="wired" and half.state.def.kind=="annealed","a new kind at once for what nobody has hit")
    sv.cvars.rtx_glass_windows:SetString("game") S.Retake() sv.flush()
    check(not S.surfaces[surface] and surface.noDraw==false and surface.notSolid==false and surface.phys.collisions==true,"the engine's window is back")
    check(not S.byEntity[native] and S.records[half.id]==half and broken.noDraw,"it watches nothing more; what is broken stays broken")
    local another=brush("func_breakable_surf") sv.run("OnEntityCreated",another) sv.flush() check(not S.surfaces[another],"and new ones are left alone")
    for _=1,4 do sv.run("EntityTakeDamage",native,damage(sv.DMG_BULLET,15)) end check(not S.byEntity[native],"hits on them too")
    sv.cvars.rtx_glass_windows:SetString("auto") S.Retake() sv.flush()
    check(S.surfaces[surface] and surface.noDraw and S.byEntity[native] and S.surfaces[another],"chosen again they are ours again")
elseif scenario=="sheet" then
    -- All of a pane of tempered glass comes down: the native world has it, and the clear pane is seen until the web of its cracks has run over it.
    for turn,seconds in ipairs({.06,false}) do
        local ent,r=pane("tempered",Vector(0,turn*300,0)) S.Snapshot(r) network(cl,#sv.out)
        cl.sheet=seconds or nil cl.sheets=0 cl.debris={}
        local first=#sv.out+1 for _=1,12 do if not r.state.all then S.Impact(r,D.FromDamage(r,damage(sv.DMG_BULLET,30))) end end
        check(r.state.all,"it lets go") network(cl,first)
        cl.drawOrigin=nil cl.run("PostDrawTranslucentRenderables",false,false)
        if seconds then
            check(cl.sheets==1 and #cl.debris==0,"the native world is asked once, and works all of it out")
            check(cl.drawOrigin and cl.drawOrigin.y==300,"the clear pane is still seen")
            cl.time=cl.time+.07 cl.drawOrigin=nil cl.run("PostDrawTranslucentRenderables",false,false) check(cl.drawOrigin==nil,"and gone when the web has run over it")
        else check(#cl.debris>0 and #cl.debris[1].pieces>20 and cl.drawOrigin==nil,"without a native world it is done here, in this frame") end
    end
elseif scenario=="bottles" then
    -- A bottle that breaks leaves the crumbs a window leaves, bounded; wood does not.
    local shed={} rawset(cl.NLGlassDebris,"Shed",function(at,velocity,radius) shed[#shed+1]={at,velocity,radius} end)
    local function thing(material) local e=newEntity("prop_physics",{pos=Vector(10,20,30),phys=physics(1,Vector(100,0,0),material)}) e.BoundingRadius=function() return 6.4 end return e end
    local start=#sv.out+1
    sv.run("PropBreak",nil,thing("glassbottle")) network(cl,start)
    check(#shed==1 and shed[1][1].x==10 and shed[1][2].x==100 and shed[1][3]==6,"where, how fast and how large")
    start=#sv.out+1 sv.run("PropBreak",nil,thing("wood_crate")) sv.run("PropBreak",nil,newEntity("prop_physics")) check(#sv.out==start-1,"wood is no glass")
    for i=1,50 do sv.run("PropBreak",nil,thing("glass")) end
    check(#sv.out-start+1<=16,"at most sixteen at once: "..#sv.out-start+1)
elseif scenario=="blast_windows" then
    -- A blast in a street: the nearest windows break, one a tick and later the farther they are; those beyond crack, the rest stay.
    sv.RunConsoleCommand("rtx_glass_windows","annealed")
    local upright=angle(Vector(0,1,0),Vector(0,0,1),Vector(1,0,0))
    local street={}
    for i=1,60 do
        local ent=newEntity("nlglass_pane",{pos=Vector(0,i*40,0),angles=upright})
        ent.NLGlassDefinition=S.Definition({{-18,-32},{18,-32},{18,32},{-18,32}},1,"annealed",1) ent:Spawn() street[i]=S.byEntity[ent]
    end
    local named=brush("func_breakable_surf") named.pos=Vector(0,30,60) named.GetName=function() return "vault_window" end
    S.ReplaceSurface(named)
    local wired=brush("func_breakable_surf") wired.pos=Vector(0,30,90) sv.run("EntityKeyValue",wired,"OnBreak","door,Open,,0,-1") S.ReplaceSurface(wired)
    sv.flush()
    local first=#sv.out+1
    check(S.BlastWindows(Vector(60,0,0),250)<=S.WAVE_WINDOWS,"bounded")
    local ticks,most=0,0
    while #sv.queue>0 and ticks<400 do
        ticks=ticks+1 local before=#sv.out
        local queue=sv.queue sv.queue={} sv.time=sv.time+1/66 sv.tick=sv.tick+1 for _,f in ipairs(queue) do f() end
        local hits=0 for i=before+1,#sv.out do if sv.out[i].name=="nlglass_hit" then hits=hits+1 end end
        most=math.max(most,hits)
    end
    check(most==1,"one window a tick: "..most)
    local broken,cracked,far=0,0,0
    for i,r in ipairs(street) do
        local standing=0 for _,p in ipairs(F.Remaining(r.state)) do standing=standing+F.Area(p) end
        if r.state.all or standing<F.Area(r.state.def.outline)-1 then broken=broken+1 check(far==0 and i<25,"the near ones break")
        elseif #r.state.impacts>0 then cracked=cracked+1 end
        if r.state.revision==0 then far=far+1 end
    end
    check(broken>=4 and cracked>=1 and far>=30,"a street: "..broken.." broken, "..cracked.." cracked, "..far.." untouched")
    check(S.surfaces[named].state.revision==0 and S.surfaces[wired].state.revision==0,"windows that a map's logic knows are left alone")
    sv.RunConsoleCommand("rtx_glass_blast_windows","0") check(S.BlastWindows(Vector(60,0,0),250)==0,"it can be switched off")
elseif scenario=="blast_engine_windows" then
    -- Windows the engine owns are in the same street: it breaks them itself, when the map leaves them to anybody.
    local start=#sv.out+1
    local function window(y,o)
        local e=brush("func_breakable") e.pos=Vector(0,y,0) o=o or {}
        e.Health=function() return o.health or 20 end e.HasSpawnFlags=function(_,f) return f==1 and o.trigger or false end
        e.GetInternalVariable=function(_,name) return name=="m_takedamage" and (o.solid and 0 or 2) or nil end
        e.GetName=function() return o.name or "" end
        if o.output then sv.run("EntityKeyValue",e,"OnBreak","door,Open,,0,-1") end
        e.Fire=function(self,input) check(input=="Break","nothing else is asked of it") self.broken=(self.broken or 0)+1
            sv.run("AcceptInput",self,"Break") sv.run("break_breakable",{entindex=self:EntIndex(),userid=0}) end
        return e,S.TrackNative(e)
    end
    local near,nr=window(60) local far=window(1400) local strong,sr=window(70,{health=900}) local weak,wr=window(480,{health=1})
    local left={named=window(60,{name="vault"}),output=window(60,{output=true}),trigger=window(60,{trigger=true}),solid=window(60,{solid=true})}
    S.BlastWindows(Vector(0,0,60),250)
    for _=1,200 do local queue=sv.queue sv.queue={} sv.time=sv.time+1/66 sv.tick=sv.tick+1 for _,f in ipairs(queue) do f() end end
    check(near.broken==1 and nr.broken,"the engine breaks it, once") check(piecesSince(start)>20,"and what falls is our glass")
    check(not weak.broken and #wr.state.impacts>0,"what would only crack a pane of ours only cracks the weakest of these")
    check(not far.broken,"beyond the wave") check(not strong.broken and #sr.state.impacts>0 and not sr.broken,"a strong one cracks and holds")
    for why,e in pairs(left) do check(not e.broken and S.byEntity[e].state.revision==0,"left alone: "..why) end
elseif scenario=="blast_first_word" then
    -- One grenade, told of first by whoever it hurts or by its sound: the same windows break in each case.
    sv.RunConsoleCommand("rtx_glass_windows","annealed")
    local upright=angle(Vector(0,1,0),Vector(0,0,1),Vector(1,0,0))
    local grenade=newEntity("npc_grenade_frag",{pos=Vector(0,0,40)})
    grenade.GetInternalVariable=function(_,n) return n=="m_flDamage" and 150 or 250 end
    local function hurt(distance)
        sv.run("EntityTakeDamage",newEntity("npc_citizen",{pos=Vector(distance,50,40)}),damage(sv.DMG_BLAST,150*(1-distance/250),Vector(distance,0,40),grenade))
    end
    -- One tick after another: what waits for its moment waits, instead of being asked again and again in one.
    local function pass(ticks) for _=1,ticks do local queue=sv.queue sv.queue={} sv.time=sv.time+0.015 sv.tick=sv.tick+1 for _,f in ipairs(queue) do f() end end end
    local function touched(first,after)
        sv.time=sv.time+10 S.records,S.byEntity={},{}
        for d=100,1500,50 do -- to the end of the farthest wave, or one that reaches too far is not seen
            local ent=newEntity("nlglass_pane",{pos=Vector(d,0,40),angles=upright})
            ent.NLGlassDefinition=S.Definition({{-24,-24},{24,-24},{24,24},{-24,24}},1,"annealed",1) ent:Spawn()
        end
        if first and not after then hurt(first) end
        sv.run("EntityEmitSound",{OriginalSoundName="BaseGrenade.Explode",Entity=grenade})
        if first and after then hurt(first) end
        pass(200)
        local still,broken=0,0 for _,r in pairs(S.records) do if r.state.revision==0 then still=still+1 elseif r.state.all or #F.Remaining(r.state)<#r.state.cells or r.lastImpact.energy>=F.Threshold(r.state.def) then broken=broken+1 end end
        return 29-still,broken
    end
    local alone,gone=touched()
    check(alone>=8,"a grenade breaks and cracks windows down the street: "..alone)
    -- What it does to anybody only lets one guess how large it was, beside it far too large: what is told exactly counts.
    for _,after in ipairs({false,true}) do for _,d in ipairs({240,200,40,10}) do
        local n,b=touched(d,after) check(n==alone and b==gone,"somebody hurt "..d.." units off, told of "..(after and "after" or "before")..": "..n.." and "..b..", not "..alone.." and "..gone)
    end end
    -- Many add-ons name the gun or the player for a round that explodes far away: the damage knows where, or nobody does.
    for name,flags in pairs({player={player=true},npc={npc=true},weapon={weapon=true}}) do
        S.records,S.byEntity={},{} sv.time=sv.time+10 local here,there={},{}
        for d=100,400,50 do for _,far in ipairs({0,6000}) do
            local ent=newEntity("nlglass_pane",{pos=Vector(far+d,0,40),angles=upright})
            ent.NLGlassDefinition=S.Definition({{-24,-24},{24,-24},{24,24},{-24,24}},1,"annealed",1) ent:Spawn()
            local list=far==0 and here or there list[#list+1]=S.byEntity[ent]
        end end
        local shooter=newEntity("shooter",{pos=Vector(0,0,40),flags=flags})
        sv.run("EntityTakeDamage",newEntity("npc_citizen",{pos=Vector(6000,40,40)}),damage(sv.DMG_BLAST,80,Vector(6000,0,40),shooter)) pass(200)
        local a,b=0,0 for _,r in ipairs(here) do a=a+r.state.revision end for _,r in ipairs(there) do b=b+math.min(1,r.state.revision) end
        check(a==0,"none round the "..name.." who fired: "..a) check(b>=3,"but where it exploded: "..b)
        sv.time=sv.time+10 local out=#sv.out
        sv.run("EntityTakeDamage",newEntity("npc_citizen",{pos=Vector(6000,40,40)}),damage(sv.DMG_BLAST,80,Vector(),shooter)) pass(20)
        for i=out+1,#sv.out do check(sv.out[i].name~="nlglass_blast","a blast nobody placed is none") end
    end
    -- On a map full of windows a blast asks the engine about each once or twice, not about every corner.
    S.records,S.byEntity={},{} local calls=0
    for i=0,268 do
        local ent=newEntity("nlglass_pane",{pos=Vector((i%17)*150-1200,math.floor(i/17)*150-1200,60),angles=upright})
        ent.NLGlassDefinition=S.Definition({{-24,-24},{24,-24},{24,24},{-24,24}},1,"annealed",1) ent:Spawn()
    end
    local real=sv.LocalToWorld sv.LocalToWorld=function(...) calls=calls+1 return real(...) end
    S.BlastWindows(Vector(0,0,60),250) check(calls==0,"no corner of any window is worked out for a distance: "..calls)
elseif scenario=="no_trace" then
    -- While the engine answers no trace a player still runs, and no hook fails.
    pane() local ply=newEntity("player",{pos=Vector(),velocity=Vector(400,0,0),flags={player=true}})
    ply.GetCollisionBounds=function() return Vector(-16,-16,0),Vector(16,16,72) end
    sv.util.TraceHull=function() end
    sv.run("SetupMove",ply,{GetOrigin=function() return ply.pos end,GetVelocity=function() return Vector(400,0,0) end})
elseif scenario=="player_through" then
    -- Whoever runs through a window fits through the hole they make: nothing of the pane is left in the way of their hull,
    -- straight or slanted, through a wall on the map's axes or at an angle to them, and dropping onto a roof light.
    local function run(turn,yaw,speed,w,h)
        local n=Vector(math.cos(math.rad(turn)),math.sin(math.rad(turn)),0) local u=Vector(-n.y,n.x,0)
        for seed=1,40 do
            local ent=newEntity("nlglass_pane",{pos=Vector(0,0,h/2),angles=angle(u,Vector(0,0,1),n)})
            ent.NLGlassDefinition=S.Definition({{-w/2,-h/2},{w/2,-h/2},{w/2,h/2},{-w/2,h/2}},1,"annealed",1)
            ent:Spawn() local r=S.byEntity[ent] r.nextSeed=seed*7919%2147483646+1
            local way=math.rad(turn+yaw) local vel=Vector(speed*math.cos(way),speed*math.sin(way),0)
            -- The hull, 32 x 32 x 72 on the map's axes, just before the pane.
            local reach=16*(math.abs(n.x)+math.abs(n.y))+0.6
            local start=u*((seed*37)%21-10)-vel*(reach/vel:Dot(n))
            local ply=newEntity("player",{pos=start,velocity=vel,flags={player=true}})
            ply.GetCollisionBounds=function() return Vector(-16,-16,0),Vector(16,16,72) end
            ply.WorldSpaceCenter=function(self) return self.pos+Vector(0,0,36) end
            sv.traceResult={Hit=true,Entity=ent,Fraction=0.05,HitPos=Vector()}
            sv.tick=sv.tick+100 sv.run("SetupMove",ply,{GetOrigin=function() return ply.pos end,GetVelocity=function() return vel end})
            if S.records[r.id] and not r.state.all then
                -- What the hull sweeps of the pane's plane: from the first to the last touch.
                local lo,hi=1e9,-1e9
                for i=0,3 do for _,z in ipairs({-0.5,0.5}) do
                    local c=start+Vector(i%2<1 and -16 or 16,i<2 and -16 or 16,0)
                    local at=c+vel*((z-c:Dot(n))/vel:Dot(n)) lo,hi=math.min(lo,at:Dot(u)),math.max(hi,at:Dot(u))
                end end
                local rect={{lo+0.03,-h/2+0.03},{hi-0.03,-h/2+0.03},{hi-0.03,72-h/2-0.03},{lo+0.03,72-h/2-0.03}}
                local left=0
                for _,p in ipairs(F.Remaining(r.state)) do local q=F.Clip(p,rect) if q then left=left+F.Area(q) end end
                check(r.state.revision>0 and left<0.05,"wall at "..turn..", run at "..yaw..", "..speed.." units/s, seed "..seed..": "..left.." square units in the way")
            end
            S.records,S.byEntity={},{}
        end
    end
    for _,turn in ipairs({0,15,45,90}) do run(turn,0,300,96,96) end
    run(0,30,400,128,96) run(45,20,400,128,96)
elseif scenario=="ball_hole" then
    -- A ball has no box (PhysObj:GetAABB answers nothing for a sphere): the AR2's energy ball, a bouncy ball. The hole is the
    -- same on the server and for whoever sees it.
    local V=cl.NLGlass.Client
    for seed=1,60 do
        local ent,r=pane() r.nextSeed=seed*7919 network(cl,1)
        local ball=newEntity("prop_combine_ball",{phys=physics(100,Vector(0,0,-20))}) ball.phys.GetAABB=function() end
        ball.GetCollisionBounds=function() return Vector(-10,-10,-10),Vector(10,10,10) end
        local start=#sv.out+1 sv.tick=sv.tick+10
        ent:PhysicsCollide({HitEntity=ball,HitObject=ball.phys,TheirOldVelocity=Vector(0,0,300+seed*3),HitPos=Vector(seed%30-15,seed%20-10,0)})
        sv.flush() network(cl,start) cl.frame()
        check(D.Parts(r,ball,Vector(0,0,300),ball.phys)~=nil and #D.Parts(r,ball,Vector(0,0,300),ball.phys)==1,"a ball is one disc")
        local c=V.records[r.id]
        if S.records[r.id] and c then
            local a,b=0,0 for _,p in ipairs(F.Remaining(r.state)) do a=a+F.Area(p) end for _,p in ipairs(F.Remaining(c.state)) do b=b+F.Area(p) end
            near(a,b,"what stands, server and client, seed "..seed)
        end
    end
    local _,r=pane()
    check(D.Parts(r,newEntity("prop_physics",{}),Vector(0,0,100))==nil,"no shape is nil, never an empty list")
elseif scenario=="two_leaves" then
    -- A body meets both leaves of a window in one tick: all of it goes on. The engine throws a part back before we hear of it.
    local left,rl=pane("annealed",Vector(-49,0,0)) local right,rr=pane("annealed",Vector(49,0,0))
    local body=newEntity("prop_ragdoll",{}) body.bones={}
    for i=1,18 do local b=physics(4,Vector(0,0,300)) b.half=Vector(4,4,6) b.pos=Vector(i<=9 and -20 or 20,(i%3-1)*5,-6) body.bones[i]=b end
    body.phys=body.bones[1]
    for i=1,18 do
        local b=body.bones[i] local old,leaf=b.velocity,i<=9 and left or right b.velocity=Vector(0,0,-30)
        leaf:PhysicsCollide({HitEntity=body,HitObject=b,TheirOldVelocity=old,TheirOldAngularVelocity=Vector(),HitPos=Vector(b.pos.x,0,0)})
    end
    sv.flush()
    check(rl.state.revision>0 and rr.state.revision>0,"both gave way")
    for i,b in ipairs(body.bones) do check(b.velocity.z>200,"part "..i.." goes on: "..b.velocity.z) end
    -- What went through is remembered for that tick, not for the rest of the map.
    for i=1,50 do
        local ent=pane("annealed",Vector(i*200,0,0)) local crate=newEntity("prop_physics",{}) crate.phys=physics(20,Vector(0,0,400)) crate.phys.half=Vector(8,8,8)
        sv.tick=sv.tick+1 ent:PhysicsCollide({HitEntity=crate,HitObject=crate.phys,TheirOldVelocity=Vector(0,0,400),TheirOldAngularVelocity=Vector(),HitPos=Vector(i*200,0,0)}) sv.flush() crate:Remove()
    end
    collectgarbage() collectgarbage() local kept=0 for _ in pairs(S.moved) do kept=kept+1 end check(kept<=1,"nobody who went through a pane is kept: "..kept)
elseif scenario=="light_touch" then
    -- Something that leans against a pane: nobody works out its shape, nothing is sent, and a thousand touches break nothing.
    local ent,r=pane() local asked,start=0,#sv.out+1
    local body=newEntity("prop_ragdoll",{}) body.bones={}
    for i=1,18 do local b=physics(4,Vector(0,0,3)) b.half=Vector(4,4,6) b.pos=Vector(i,0,-20) b.GetAABB=function(self) asked=asked+1 return -self.half,self.half end body.bones[i]=b end
    body.phys=body.bones[1]
    for i=1,2000 do sv.tick=sv.tick+1 ent:PhysicsCollide({HitEntity=body,HitObject=body.bones[i%18+1],TheirOldVelocity=Vector(0,0,3),HitPos=Vector()}) sv.flush() end
    check(asked==0 and #sv.out==start-1 and r.state.revision==0 and (r.state.damage or 0)==0,"two thousand touches: "..asked.." questions, "..#sv.out-start+1 .." messages")
    -- A finger that touches first does not speak for the body behind it.
    sv.tick=sv.tick+1
    ent:PhysicsCollide({HitEntity=body,HitObject=body.bones[1],TheirOldVelocity=Vector(0,0,2),HitPos=Vector()})
    ent:PhysicsCollide({HitEntity=body,HitObject=body.bones[9],TheirOldVelocity=Vector(0,0,500),HitPos=Vector()}) sv.flush()
    check(r.state.revision>0,"the blow in the same tick counts")
elseif scenario=="wired_gives_way" then
    -- Wired glass holds together, but whoever goes on gets through: a roof light of 64 x 64, shot at anyhow.
    local most=0
    for seed=1,12 do
        local ent=newEntity("nlglass_pane",{pos=Vector()}) ent.NLGlassDefinition=S.Definition({{-32,-32},{32,-32},{32,32},{-32,32}},1,"wired",1) ent:Spawn()
        local r,rounds=S.byEntity[ent],0 r.nextSeed=seed*7919%2147483646+1
        local random=F.Generator(seed*31)
        while S.records[r.id] and not r.state.all and rounds<200 do
            rounds=rounds+1 sv.tick=sv.tick+1
            ent:OnTakeDamage(damage(sv.DMG_BULLET,5,Vector(random(48)-24,random(48)-24,0))) sv.flush()
        end
        most=math.max(most,rounds) check(rounds>=12,"not at once: "..rounds)
    end
    check(most<=40,"a pistol opens it in "..most.." rounds at most")
elseif scenario=="raster_view" then
    -- A camera, a monitor or a scope draws into a picture of its own, by the game's renderer: no tag texture is to be seen there.
    local ent,r=pane() network(cl,1) local start=#sv.out+1
    ent:OnTakeDamage(damage(sv.DMG_BULLET,5)) network(cl,start) for _=1,4 do cl.frame() end
    local bound={} local set=cl.render.SetMaterial cl.render.SetMaterial=function(m) bound[#bound+1]=m return set and set(m) end
    cl.run("PostDrawTranslucentRenderables",false,false) local usual=#bound
    check(usual>=3 and bound[1]=="nlglass/clear","glass, cracks and heart")
    bound={} cl.render.GetRenderTarget=function() return {} end cl.run("PostDrawTranslucentRenderables",false,false)
    check(#bound==1 and bound[1]=="models/props_combine/health_charger_glass","there it is the game's own glass and nothing else: "..tostring(bound[1]))
    bound={} cl.render.GetRenderTarget=function() end cl.run("PostDrawTranslucentRenderables",false,false)
    check(#bound==usual and bound[1]=="nlglass/clear","and back")
elseif scenario=="build_queue" then
    cl.game.SinglePlayer=function() return false end
    local V=cl.NLGlass.Client
    local ent,r=pane() network(cl,1)
    local start=#sv.out+1
    ent:OnTakeDamage(damage(sv.DMG_BULLET,15)) ent:OnTakeDamage(damage(sv.DMG_BULLET,15)) ent:OnTakeDamage(damage(sv.DMG_BULLET,15))
    local meshes,physicsBuilds=cl.meshBuilds,ent.physicsBuilds
    for i=start,#sv.out do cl.deliver(sv.out[i]) end
    check(cl.meshBuilds>meshes and ent.physicsBuilds==physicsBuilds and ent.notSolid and #cl.debris==1,"burst spawns debris and builds hole immediately")
    check(V.pendingLast-V.pendingFirst+1==1 and V.records[r.id].buildQueued,"a pane has one place in the queue, whatever hits it in one frame")
    local cr=V.records[r.id]
    local immediate=cl.meshBuilds
    cl.run("Think") check(cl.meshBuilds==immediate,"the place it had before the break does not build in the receiving frame")
    cl.frame()
    check(cl.meshBuilds==immediate+1 and ent.physicsBuilds==physicsBuilds,"the next frame adds its cracks, not the hole again")
    cl.frame() check(cl.meshBuilds==immediate+1 and ent.physicsBuilds==physicsBuilds+1,"the one after its collision")
    check(cr.glassRevision==cr.state.visualRevision and cr.builtRevision==cr.state.visualRevision,"queue builds only the latest revision")
    -- What is drawn stays with what is solid: bent by a third of a unit at most, never past the frame.
    local half=cl.NLGlass.Look.Half(1)
    for _,vertex in ipairs(cr.mesh.triangles) do
        check(math.abs(vertex.pos.x)<=48.001 and math.abs(vertex.pos.y)<=32.001 and math.abs(vertex.pos.z)<=half+0.001,"the drawn glass stays in its frame")
    end
    -- Count and time budgets are independent; control time for deterministic assertions.
    V.BUILD_SECONDS=math.huge
    local records={}
    for i=1,5 do
        local e,rec=pane() S.Snapshot(rec) cl.deliver(sv.out[#sv.out])
        local at=#sv.out+1 e:OnTakeDamage(damage(sv.DMG_BULLET,15))
        for j=at,#sv.out do cl.deliver(sv.out[j]) end
        records[#records+1]=V.records[rec.id]
    end
    cl.frame()
    local built=0 for _,rec in ipairs(records) do if not rec.buildQueued then built=built+1 end end
    check(built==2,"at most two panes build in one frame")
    cl.run("Think")
    local twice=0 for _,rec in ipairs(records) do if not rec.buildQueued then twice=twice+1 end end
    check(twice==2,"repeated Think in one frame cannot bypass the bound")
    local clock=0 cl.SysTime=function() clock=clock+0.002 return clock end V.BUILD_SECONDS=0.001
    cl.frame()
    built=0 for _,rec in ipairs(records) do if not rec.buildQueued then built=built+1 end end
    check(built==3,"time budget stops after one expensive pane")
    cl.SysTime=now V.BUILD_SECONDS=math.huge cl.frame()
    for _,rec in ipairs(records) do check(not rec.buildQueued,"queue eventually drains without starving a pane") end
    -- New snapshots/removals/cleanup invalidate old work.
    local a,ra=pane() S.Snapshot(ra) cl.deliver(sv.out[#sv.out])
    local at=#sv.out+1 a:OnTakeDamage(damage(sv.DMG_BULLET,15)) cl.deliver(sv.out[at])
    local stale=V.records[ra.id] S.Snapshot(ra) cl.deliver(sv.out[#sv.out])
    meshes=cl.meshBuilds cl.frame() check(cl.meshBuilds==meshes and not stale.buildQueued,"snapshot replacement cancels obsolete queued work")
    at=#sv.out+1 a:OnTakeDamage(damage(sv.DMG_BULLET,15)) cl.deliver(sv.out[at])
    S.Forget(ra) cl.deliver(sv.out[#sv.out]) meshes=cl.meshBuilds cl.frame()
    check(cl.meshBuilds==meshes and not V.records[ra.id],"removal cancels queued work")
    at=#sv.out+1 ent:OnTakeDamage(damage(sv.DMG_BULLET,15))
    for i=at,#sv.out do cl.deliver(sv.out[i]) end
    V.Clear() meshes=cl.meshBuilds cl.frame()
    check(cl.meshBuilds==meshes and V.pendingLast==0,"cleanup cancels the queue")
    -- A late network entity attaches once; its collision must still wait for the queued build.
    local b,rb=pane() entities[b.id]=nil S.Snapshot(rb) cl.deliver(sv.out[#sv.out])
    at=#sv.out+1 b:OnTakeDamage(damage(sv.DMG_BULLET,15)) cl.deliver(sv.out[at])
    entities[b.id]=b physicsBuilds=b.physicsBuilds
    cl.run("NetworkEntityCreated",b)
    check(b.physicsBuilds==physicsBuilds,"late attachment cannot bypass deferred collision")
    cl.frame() cl.frame() cl.frame() check(b.physicsBuilds==physicsBuilds+1,"late entity gets one final prediction collision")
    at=#sv.out+1 b:OnTakeDamage(damage(sv.DMG_BULLET,15)) cl.deliver(sv.out[at])
    check(V.records[rb.id].buildQueued,"probe has pending partial work")
    at=#sv.out+1 sv.cvars.rtx_glass_leftovers:SetString("0") sv.run("AcceptInput",b,"Break")
    cl.deliver(sv.out[at])
    local empty=V.records[rb.id]
    check(empty.state.all and not empty.mesh and not empty.cracks1 and not empty.buildQueued,"whole break removes stale visuals and cancels partial work immediately")
    for i=at+1,#sv.out do cl.deliver(sv.out[i]) end
    meshes=cl.meshBuilds cl.frame() check(cl.meshBuilds==meshes,"whole break cannot rebuild obsolete remaining glass")
elseif scenario=="client_timings" then
    local ent,r=pane()
    r.state=F.New(S.Definition({{-128,-64},{128,-64},{128,64},{-128,64}},1,"annealed",1))
    for i=1,100 do F.Apply(r.state,{x=(i*37)%240-120,y=(i*19)%112-56,energy=180000,seed=900+i,kind="sharp",dx=0,dy=0,dz=1},false,true) end
    local base=r.state base.damage=0
    print("prepared_cells="..#base.cells)
    local times={server_hit={},server_break={},client_hit={},client_break={},deferred_hit={},deferred_break={},total_hit={},total_break={}}
    local function clientPackets(start)
        for i=start,#sv.out do cl.deliver(sv.out[i]) end
    end
    for sample=1,40 do
        cl.NLGlass.Client.Clear() cl.debris={} sv.out={}
        ent,r=pane() -- a prior full release removes its record; every sample needs a real live pane
        r.state=F.Restore(base.def,base.impacts,base.damage,base.revision,base.all,base.cells,base.pending,base.retiredEnergy,base.groups,base.nextCellID)
        S.Snapshot(r) cl.deliver(sv.out[#sv.out])
        for _,which in ipairs({"hit","break"}) do
            local start=#sv.out+1 local t=now()
            local accepted=S.Impact(r,{x=0,y=0,energy=which=="hit" and 180000 or 1200000,seed=81,kind="sharp",dx=0,dy=0,dz=1},which=="break")
            check(accepted,"timing sample must actually process the pane impact")
            local values=times["server_"..which] values[#values+1]=(now()-t)*1000
            t=now() clientPackets(start)
            local handler=(now()-t)*1000
            values=times["client_"..which] values[#values+1]=handler
            t=now() cl.frame()
            local deferred=(now()-t)*1000
            values=times["deferred_"..which] values[#values+1]=deferred
            values=times["total_"..which] values[#values+1]=handler+deferred
        end
    end
    for _,name in ipairs({"server_hit","server_break","client_hit","client_break","deferred_hit","deferred_break","total_hit","total_break"}) do
        local values=times[name] table.sort(values) local sum=0 for _,v in ipairs(values) do sum=sum+v end
        print(string.format("%s n=%d mean_ms=%.4f p99_ms=%.4f",name,#values,sum/#values,values[math.ceil(#values*.99)]))
    end
else error("unknown scenario "..tostring(scenario)) end
check(not sv.hooks.Think and not sv.hooks.Tick,"no server per-tick pane polling")
print("engine "..scenario.." OK")
