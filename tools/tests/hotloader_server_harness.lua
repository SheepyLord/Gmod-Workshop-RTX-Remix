-- R19: Model Hotloader's server and client Lua under LuaJIT, with the game's API stubbed: removing
-- and replacing another player's character (review L-02), the reach of a prop attachment (L-07),
-- the collision mesh pace (L-08) and the remote collision shapes the module drops (MH-05); and the
-- review of 2026-11-16: replace bursts (3), sizes and player models (4), the legacy dupe factory (12),
-- the reset pace and notice (20), the separator's placement (21), saved rigs and arms previews (4).
-- One scenario per run; prints PASS <scenario>.
-- usage: luajit hotloader_server_harness.lua <scenario> <lua/mmdhl folder> <slices file> [<seed>, for random]
-- The slices file holds production code cut out of files this harness cannot load whole:
-- sharing.lua's mmdhl.CanEdit and mmdhl.OwnsEntity, carrier.lua's collision mesh receiver.
local scenario,folder,slices=arg[1],arg[2],arg[3]
local function noop() end
local function check(ok,why) if not ok then error('FAIL '..scenario..': '..why,2) end end
local clock=1000
function CurTime() return clock end RealTime=CurTime SysTime=CurTime
function isnumber(v) return type(v)=='number' end function istable(v) return type(v)=='table' end
function isstring(v) return type(v)=='string' end function isfunction(v) return type(v)=='function' end
local V={} V.__index=V
function Vector(x,y,z) return setmetatable({x=x or 0,y=y or 0,z=z or 0},V) end
V.__sub=function(a,b) return Vector(a.x-b.x,a.y-b.y,a.z-b.z) end
V.__add=function(a,b) return Vector(a.x+b.x,a.y+b.y,a.z+b.z) end
V.__mul=function(a,s) return Vector(a.x*s,a.y*s,a.z*s) end
function V:Length() return math.sqrt(self.x^2+self.y^2+self.z^2) end
function V:DistToSqr(o) local d=self-o return d.x^2+d.y^2+d.z^2 end
function V:Unpack() return self.x,self.y,self.z end
function Angle(p,y,r) return {p=p or 0,y=y or 0,r=r or 0} end
function table.Copy(t) if type(t)~='table' then return t end local c={} for k,v in pairs(t) do c[k]=table.Copy(v) end return c end
local hooks,receivers,sent={}, {}, {}
hook={Add=function(event,id,fn) hooks[event]=hooks[event] or {} hooks[event][id]=fn end,Remove=noop,
 Run=function(event,...) for _,fn in pairs(hooks[event] or {}) do local r=fn(...) if r~=nil then return r end end end}
local reads={}
local function read(default) if #reads>0 then return table.remove(reads,1) end return default end
net={Receive=function(name,fn) receivers[name]=fn end,Start=function(name) sent[#sent+1]=name end,Send=noop,SendToServer=noop,Broadcast=noop,
 BytesLeft=function() return #reads,#reads*8 end,
 ReadString=function() return read('') end,ReadBool=function() return read(false) end,ReadFloat=function() return read(0) end,
 ReadUInt=function() return read(0) end,ReadInt=function() return read(0) end,ReadEntity=function() return read(NULL) end,
 ReadVector=function() return read(Vector()) end,ReadAngle=function() return read(Angle()) end,ReadData=function() return read('') end}
for _,name in ipairs({'WriteString','WriteBool','WriteFloat','WriteUInt','WriteInt','WriteEntity','WriteData','WriteVector','WriteAngle'}) do net[name]=noop end
net.SendOmit=noop
local function receive(name,ply,...) reads={...} receivers[name](0,ply) reads={} end
local function count(name) local n=0 for _,s in ipairs(sent) do if s==name then n=n+1 end end return n end
util={AddNetworkString=noop,TableToJSON=function() return '[]' end,JSONToTable=function() return {} end,Compress=function(s) return s end,Decompress=function(s) return s end}
duplicator={RegisterEntityClass=noop,RegisterConstraint=noop,DoGeneric=noop}
cleanup={Register=noop} timer={Create=noop,Remove=noop,Simple=noop}
undo={Create=noop,AddEntity=noop,SetPlayer=noop,Finish=noop,SetCustomUndoText=noop}
function include() end function GetConVar() return {GetBool=function() return true end,GetInt=function() return 1 end} end
local properties={}
gamemode={Call=function(name,p,property) if name=='CanProperty' then properties[#properties+1]=property end return nil end}
local E={} E.__index=function(_,k) local v=rawget(E,k) if v~=nil then return v end if type(k)=='string' and k:find('^[A-Z]') and not k:find('^MMD') then return noop end end
function IsValid(e) return type(e)=='table' and e.valid~=false end
NULL=setmetatable({valid=false},E)
local registry={}
local function entity(kind,fields) local e=setmetatable(fields or {},E) e.kind=kind registry[#registry+1]=e e.index=#registry e.pos=e.pos or Vector() return e end
function Entity(i) return registry[i] or NULL end
function E:IsPlayer() return self.kind=='player' end function E:IsWorld() return false end
function E:GetClass() return self.kind end function E:IsAdmin() return self.admin==true end
function E:GetCreator() return self.creator end function E:Remove() self.removed=true end
function E:EyePos() return self.pos end function E:GetPos() return self.pos end function E:NearestPoint() return self.pos end
function E:WorldSpaceCenter() return self.pos end function E:GetBoneCount() return 4 end function E:EntIndex() return self.index end
mmdhl={native={},DecodeRig=function(v,err) return v,err end,L=function(key) return key end,IsMMD=function() return true end,GetInstance=function() return 0 end}
local function cut(name)
 local text=assert(io.open(slices,'rb')):read('*a')
 return text:match('%-%- slice '..name..'\r?\n(.-)%-%- end '..name)
end
assert(loadstring(cut('sharing')))() -- mmdhl.CanEdit and mmdhl.OwnsEntity
local owner,other,admin=entity('player'),entity('player'),entity('player',{admin=true})

if scenario=='remove' then
 dofile(folder..'/server.lua')
 local spawned={}
 mmdhl.Spawn=function(_,id) spawned[#spawned+1]=id end
 local ragdoll=entity('prop_ragdoll',{creator=owner,MMDOptions={}})
 -- Another player: neither removed nor replaced, and the remover property is what is asked.
 receive('mmdhl_action',other,'remove','',ragdoll.index,'')
 check(not ragdoll.removed,'another player removed a character they do not own')
 check(table.concat(properties,','):find('remover',1,true),'remove was not checked as the remover property: '..table.concat(properties,','))
 receive('mmdhl_action',other,'replace',string.rep('a',64),ragdoll.index,'')
 check(#spawned==0,'another player replaced a character they do not own')
 -- Its owner and an admin may.
 receive('mmdhl_action',owner,'replace',string.rep('a',64),ragdoll.index,'') check(#spawned==1,'the owner could not replace their character')
 receive('mmdhl_action',owner,'remove','',ragdoll.index,'') check(ragdoll.removed,'the owner could not remove their character')
 local second=entity('prop_ragdoll',{creator=owner})
 receive('mmdhl_action',admin,'remove','',second.index,'') check(second.removed,'an admin could not remove a character')
 -- Prop protection's owner (CPPI) decides where it is installed.
 local guarded=entity('prop_ragdoll',{creator=other}) function guarded:CPPIGetOwner() return owner end
 receive('mmdhl_action',other,'remove','',guarded.index,'') check(not guarded.removed,'the creator removed what prop protection says another player owns')
 -- Other edits stay with CanProperty, as before: a pose change is still applied (since ADR 0376 by bone_pose.lua,
 -- under Edit Bones' property).
 if io.open(folder..'/bone_pose.lua') then local realm=SERVER SERVER=true dofile(folder..'/bone_pose.lua') SERVER=realm end
 local posed={} mmdhl.SetManualBonePose=function(ent) posed[#posed+1]=ent end
 local third=entity('prop_ragdoll',{creator=owner})
 receive('mmdhl_action',other,'bone','',third.index,'{}') check(#posed==1,'an edit other than remove or replace was refused')
elseif scenario=='attach' then
 local loads,notices={}, {}
 local P={native={},Info={},Pins={},Loading={},LastUse={},Notice=noop,CanonicalScale=function(s) return s end,ValidScale=function() return true end,
  FiniteVector=function() return true end,FiniteAngle=function() return true end,ValidID=function() return true end,CanUse=function() return true end,
  Load=function(id) loads[#loads+1]=id end}
 game={SinglePlayer=function() return false end}
 mmdhl.props=P mmdhl.approved={props={[string.rep('b',64)]={name='Prop'}}} mmdhl.cleanupGeneration=0
 dofile(folder..'/props/server.lua')
 -- The notice's text is the one string the refusal writes.
 local lastNotice net.WriteString=function(text) lastNotice=text end
 owner.pos=Vector(0,0,0)
 local near=entity('npc',{pos=Vector(1000,0,0)}) local far=entity('npc',{pos=Vector(5000,0,0)})
 receive('mmdhl_prop_attach',owner,'attach',far,NULL,string.rep('b',64),-1,Vector(),Angle(),1)
 check(#loads==0 and lastNotice=='props.attach.aim_target','a prop was attached to a target out of reach')
 clock=clock+1
 receive('mmdhl_prop_attach',owner,'attach',near,NULL,string.rep('b',64),-1,Vector(),Angle(),1)
 check(#loads==1,'a prop could not be attached to a target within reach')
elseif scenario=='mesh' then
 assert(loadstring(cut('carrier')))() -- the collision mesh receiver
 local function body() return {GetMeshConvexes=function() return {} end} end
 local function ragdoll() local e=entity('prop_ragdoll') function e:GetPhysicsObjectCount() return 18 end function e:GetPhysicsObjectNum() return body() end
  function e:GetNW2String() return '' end return e end
 local a,b=ragdoll(),ragdoll()
 for _=1,5 do receive('mmdhl_collision_mesh',owner,a) end
 check(count('mmdhl_collision_mesh')==1,'collision meshes were not paced: '..count('mmdhl_collision_mesh'))
 clock=clock+.3 receive('mmdhl_collision_mesh',owner,a) check(count('mmdhl_collision_mesh')==1,'the same entity was answered again within 1.5 s')
 receive('mmdhl_collision_mesh',owner,b) check(count('mmdhl_collision_mesh')==2,'another entity was not answered')
 receive('mmdhl_collision_mesh',owner,a) check(count('mmdhl_collision_mesh')==2,'a player was answered faster than four times a second')
 clock=clock+1.6 receive('mmdhl_collision_mesh',owner,a) check(count('mmdhl_collision_mesh')==3,'the entity was not answered after its pause')
 receive('mmdhl_collision_mesh',other,b) check(count('mmdhl_collision_mesh')==4,'one player\'s pace held up another')
elseif scenario=='scene' then
 -- The client: shapes the module dropped are asked for again when a frame names them.
 SERVER,CLIENT=false,true
 game={SinglePlayer=function() return false end}
 -- Shape requests are the client's command 1 (net.WriteUInt(1,2)).
 local requested={} local publish={true}
 net.WriteUInt=function(value,bits) if bits==2 and value==1 then requested[#requested+1]=true end end
 local accepted={}
 mmdhl.native={AcceptSceneGeometry=function(id) accepted[#accepted+1]=id return publish.accept~=false or nil,publish.accept==false and 'refused' or nil end,
  PublishRemoteScene=function() return publish[1],publish[2] end,ClearRemoteScene=noop}
 local character=entity('mmdhl_ragdoll') character.pos=Vector()
 function character:BoundingRadius() return 10 end
 mmdhl.Entities=function() return {character} end mmdhl.SceneKinds=function() return 1 end mmdhl.GetCollisionFlags=function() return 1 end
 mmdhl.GetInstance=function() return 1 end
 function LocalPlayer() return owner end
 function V:Distance(o) return math.sqrt(self:DistToSqr(o)) end
 dofile(folder..'/scene_sharing.lua')
 local key=string.rep('c',64)
 local frames={}
 util.JSONToTable=function(s) if frames[s] then return frames[s] end local k=s:match('^%["(%x+)"%]$') if k then return {k} end end
 local function deliver(sequence)
  frames['f'..sequence]={timestamp=sequence,sequence=sequence,objects={{id=1,shape=key,bytes=48,position={0,0,0},rotation={0,0,0,1}}}}
  local data='f'..sequence
  reads={0,sequence,1,1,#data,data} receivers.mmdhl_scene() reads={}
 end
 local function chunk() reads={1,key,0,true,48,string.rep('x',48)} receivers.mmdhl_scene() reads={} end
 hooks.Think['MMDHL.SceneSubscription']() -- subscribes: active
 deliver(1) check(#requested==1,'the named shape was not asked for')
 chunk() check(#accepted==1,'the shape did not reach the module')
 -- The module answers that it dropped the shape: the next frame naming it asks again.
 publish={true,'["'..key..'"]'} mmdhl.UpdateRemoteScene() publish={true}
 deliver(2) check(#requested==2,'a shape the module dropped was not asked for again')
 -- A shape the module refuses waits ten seconds before it is asked for again.
 publish.accept=false chunk() publish.accept=nil
 deliver(3) check(#requested==2,'a refused shape was asked for again at once')
 clock=clock+11 deliver(4) check(#requested==3,'a refused shape was never asked for again')
elseif scenario=='scene_at_rest' then
 -- The server (ADR 0584): twenty snapshots a second while something moves, one a second while nothing does; whoever comes has the scene at once.
 SERVER,CLIENT=true,false game={SinglePlayer=function() return false end}
 math.Clamp=function(v,a,b) return math.max(a,math.min(b,v)) end
 local step,moving,exports=0,false,0
 mmdhl.native={ExportSecondaryScene=function() step=step+1 exports=exports+1 return '{"objects":[{"id":1,"position":['..(moving and step or 0)..',0,0],"velocity":[0,0,0]}],"sequence":'..step..',"timestamp":'..step*.05 ..'}' end,ReadSceneChunk=noop}
 util.Compress=function(s) return s end
 function V:Distance(o) return math.sqrt(self:DistToSqr(o)) end
 local character=entity('mmdhl_ragdoll') character.pos=Vector() function character:BoundingRadius() return 10 end
 mmdhl.Entities=function() return {character} end mmdhl.CollideScene=31
 dofile(folder..'/scene_sharing.lua')
 local function second(who) local before=count('mmdhl_scene')
  for _,p in ipairs(who) do receive('mmdhl_scene',p,0,true,4000,31) end
  for _=1,20 do clock=clock+.05001 hooks.Tick['MMDHL.SharedScene']() end return count('mmdhl_scene')-before end
 local first=second({owner}) check(first>=1 and first<=2,'at rest: '..first..' in the first second') local rest=second({owner}) check(rest>=1 and rest<=2,'at rest: '..rest..' messages a second')
 moving=true local busy=second({owner}) check(busy>=19,'moving: '..busy..' messages a second') moving=false second({owner}) rest=second({owner}) check(rest>=1 and rest<=2,'at rest again: '..rest)
 -- A second player comes while nothing moves: he has the scene with the next snapshot, and both one a second after that.
 receive('mmdhl_scene',owner,0,true,4000,31) receive('mmdhl_scene',other,0,true,4000,31) local before=count('mmdhl_scene') clock=clock+.06 hooks.Tick['MMDHL.SharedScene']() check(count('mmdhl_scene')-before>=1,'who comes waits for the next second')
 local two=second({owner,other}) check(two>=2 and two<=4,'two at rest: '..two)
elseif scenario=='replace_burst' then
 -- Review finding 3: one replacement at a time per player and per character, under the gamemode's rules; a replacement
 -- whose original went meanwhile goes too.
 dofile(folder..'/server.lua')
 local spawns={}
 mmdhl.Spawn=function(p,id,options,done) spawns[#spawns+1]={options=options,done=done} end
 mmdhl.ActorClass=function() return 'npc_citizen' end
 local asset=string.rep('a',64)
 local ragdoll=entity('prop_ragdoll',{creator=owner,MMDOptions={role='ragdoll'}})
 receive('mmdhl_action',owner,'replace',asset,ragdoll.index,'')
 receive('mmdhl_action',owner,'replace',asset,ragdoll.index,'')
 check(#spawns==1,'two replaces in one tick made '..#spawns..' spawns')
 local replacement=entity('prop_ragdoll',{creator=owner})
 spawns[1].done(replacement)
 check(ragdoll.removed and not replacement.removed,'the replacement did not take the original\'s place')
 local second=entity('prop_ragdoll',{creator=owner,MMDOptions={}})
 receive('mmdhl_action',owner,'replace',asset,second.index,'')
 check(#spawns==2,'the next replace was refused after the first finished')
 second.valid=false
 local late=entity('prop_ragdoll',{creator=owner})
 spawns[2].done(late)
 check(late.removed,'a replacement outlived the character it replaced')
 gamemode.Call=function(name) if name=='PlayerSpawnRagdoll' then return false end end
 local third=entity('prop_ragdoll',{creator=owner,MMDOptions={}})
 receive('mmdhl_action',owner,'replace',asset,third.index,'')
 check(#spawns==2,'a replace went past the gamemode\'s refusal')
elseif scenario=='reset' then
 -- Review finding 20: one reset a second per player; every client resets but only the requester is told; one
 -- character at most once a second.
 dofile(folder..'/server.lua')
 local resets={}
 mmdhl.ResetPhysics=function(ent,requester) resets[#resets+1]={requester=requester} end
 local ragdoll=entity('prop_ragdoll',{creator=owner})
 for _=1,10 do receive('mmdhl_action',owner,'reset','',ragdoll.index,'') end
 check(#resets==1 and resets[1].requester==owner,'ten resets in a second: '..#resets)
 clock=clock+1.1 receive('mmdhl_action',owner,'reset','',ragdoll.index,'')
 check(#resets==2,'the next second\'s reset was refused')
 SERVER,CLIENT=true,false
 local bools,targets={}, {}
 net.WriteBool=function(v) bools[#bools+1]=v end
 net.Send=function() targets[#targets+1]='send' end net.SendOmit=function() targets[#targets+1]='omit' end
 net.Broadcast=function() targets[#targets+1]='all' end
 rawset(_G,'properties',{Add=noop})
 dofile(folder..'/physics_reset.lua')
 local character=entity('prop_ragdoll')
 check(mmdhl.ResetPhysics(character,owner)==true,'the reset failed')
 check(#bools==2 and bools[1]==true and bools[2]==false and targets[1]=='send' and targets[2]=='omit',
  'the notice went beyond the requester: '..table.concat(targets,','))
 mmdhl.ResetPhysics(character,other)
 check(#bools==2,'one character was reset twice within a second')
 clock=clock+1.1 mmdhl.ResetPhysics(character)
 check(#bools==3 and bools[3]==false and targets[3]=='all','a reset without a requester told someone')
elseif scenario=='dupe_factory' then
 -- Review finding 12: a pasted character takes only its look and place, under the gamemode's rules, through the
 -- asynchronous spawn (no fit on the main thread).
 local factory
 file={Read=function() return nil end}
 duplicator.RegisterEntityClass=function(class,fn) if class=='mmdhl_ragdoll' then factory=fn end end
 dofile(folder..'/server.lua')
 local spawns={}
 mmdhl.Spawn=function(p,id,options,done) spawns[#spawns+1]={id=id,options=options} end
 mmdhl.SpawnNative=function() error('the factory fitted on the main thread') end
 mmdhl.CanUseAsset=function() return true end mmdhl.CleanBodygroups=function(b) return b end
 mmdhl.ValidSecondaryBackend=function() return nil end mmdhl.ValidCollisionFlags=function() return nil end mmdhl.CollideDefault=1
 local asset=string.rep('a',64)
 local data={Pos=Vector(10,0,0),EntityMods={MMDHL={asset=asset,state={center={0,0,0},frozen=true},options={role='citizen',
  excludedMaterials={0},height=500,animationReference={bones={}},physicsOverrides={x=1},scaleMultiplier=1.000001,mass=12.4,
  position={0,0,0},gender='male'}}}}
 local made=factory(owner,data)
 check(made==nil and #spawns==1,'the paste was not handed to the spawn')
 local o=spawns[1].options
 check(o.role=='ragdoll' and o.excludedMaterials==nil and o.height==nil and o.animationReference==nil and o.physicsOverrides==nil,
  'a pasted fitting option reached the spawn')
 check(o.scaleMultiplier==1 and o.mass==12 and o.gender=='male' and o.frozen==true,'the look was not kept: '..tostring(o.scaleMultiplier)..' '..tostring(o.mass))
 check(o.position[1]==10,'the paste\'s place was lost')
 gamemode.Call=function(name) if name=='PlayerSpawnRagdoll' then return false end end
 factory(owner,data)
 check(#spawns==1,'a paste went past the gamemode\'s refusal')
elseif scenario=='spawn_quantize' then
 -- Review finding 4: nearby sizes share one carrier; a player model takes no mass from the client and waits ten
 -- seconds between carriers on a server; the server's rule is asked before any carrier is made.
 dofile(folder..'/server.lua')
 local spawns={}
 mmdhl.Spawn=function(p,id,options,done) spawns[#spawns+1]=options if done then done(nil,'test') end end
 mmdhl.CanUseAsset=function() return true end mmdhl.NPCWeapon=function() return 'none' end mmdhl.CleanBodygroups=function(b) return b end
 mmdhl.FacingPlayerAngles=function() return Vector() end mmdhl.ValidSecondaryBackend=function() end mmdhl.ValidCollisionFlags=function() end
 mmdhl.WithSpawnDefaults=function(_,s) return s end mmdhl.ActorClass=function() return 'npc_citizen' end
 game={SinglePlayer=function() return false end}
 math.Clamp=math.Clamp or function(v,a,b) return math.max(a,math.min(b,v)) end
 local settings={}
 util.JSONToTable=function(text) return settings[text] end
 function owner:GetEyeTrace() return {Hit=true,HitPos=Vector(),HitNormal=Vector(0,0,1)} end
 local serial=0
 local function spawn(s) serial=serial+1 local key='settings'..serial settings[key]=s receive('mmdhl_action',owner,'spawn',string.rep('a',64),0,key) end
 spawn({role='ragdoll',scaleMultiplier=1.000001,mass=12.4})
 spawn({role='ragdoll',scaleMultiplier=1.000002,mass=12.45})
 check(#spawns==2 and spawns[1].scaleMultiplier==1 and spawns[2].scaleMultiplier==1,'nearby sizes did not share a carrier')
 check(spawns[1].mass==12 and spawns[2].mass==12,'masses were not whole kilograms')
 spawn({role='ragdoll',scaleMultiplier=0/0,mass=1/0})
 check(spawns[3].scaleMultiplier==1 and spawns[3].mass==nil,'NaN or infinity reached the fit')
 spawn({role='player',scaleMultiplier=1.2,mass=300})
 check(#spawns==4 and spawns[4].mass==nil and math.abs(spawns[4].scaleMultiplier-1.2)<1e-9,'a player model took the client\'s mass')
 spawn({role='player',scaleMultiplier=1.25})
 check(#spawns==4,'a second player model within ten seconds')
 clock=clock+11 spawn({role='player',scaleMultiplier=1.25})
 check(#spawns==5,'the wait did not end')
 hook.Add('MMDHLCanSetPlayerModel','test',function() return false end)
 clock=clock+11 spawn({role='player'})
 check(#spawns==5,'a refused player model was built')
elseif scenario=='spawn_frames' then
 -- What a spawn does on the game's thread when everything is at hand comes in parts: a slow one ends the frame's share.
 -- After a long frame the game runs several ticks in one; they are one frame. The player can leave or the map be cleaned
 -- between two parts, a part can fail, and a saved physics profile that no longer builds is left out once.
 local timers,frame={},0
 timer.Create=function(key,_,_,fn) timers[key]=fn end timer.Remove=function(key) timers[key]=nil end
 RealTime=function() return frame end
 local function ticks(n) for _=1,n do clock=clock+.0001 local due={} for _,fn in pairs(timers) do due[#due+1]=fn end for _,fn in ipairs(due) do fn() end end end
 local function nextFrame(n) frame=frame+1 clock=clock+.016 ticks(n or 1) end
 dofile(folder..'/server.lua')
 game={SinglePlayer=function() return true end}
 local log,cost,fail={},{manifest=.003,ready=.07,create=.01},{} -- the second one longer than the pause that counts as a frame
 local function work(what) log[#log+1]=what..'@'..frame clock=clock+cost[what] end
 mmdhl.pictures={Ready=function() return true end,Ask=function() return function() return true end end}
 mmdhl.Localize=function(v) return v end mmdhl.Decode=function(v,err) return v,err end
 local n=mmdhl.native n.RequestAsset=function() return true end n.AssetReady=function() return true end n.RequestCarrierFit=function() return true end
 n.AssetInfo=function() log[#log+1]='description' return {name='x'} end
 n.PrepareCarrier=function(_,text,decoded) work'manifest' check(decoded==nil,'the manifest as a table of the natives') if fail.manifest then return nil,fail.manifest end return {key='rig',text=text} end
 mmdhl.CanUseAsset=function() return true end mmdhl.ActorOptions=function(o) return o end mmdhl.SavedBoneMap=noop mmdhl.LoadSavedFit=noop
 mmdhl.cleanupGeneration=0 mmdhl.FeatureAvailable=function() return true end mmdhl.WithSpawnDefaults=function(_,o) return o end mmdhl.FacingPlayerAngles=function() return Vector() end
 mmdhl.ReadyCarrier=function(rig) check(rig.key=='rig','another carrier') work'ready' if fail.ready then error(fail.ready) end end
 mmdhl.SpawnNative=function(_,_,_,cb,_,rig) check(rig.key=='rig','the carrier was not handed on') work'create' if fail.throw then error(fail.throw) end local ent if fail.create==nil then ent=entity('prop_ragdoll') function ent:SetNW2Float(key,v) self[key]=v end end cb(ent,fail.create) end
 local result,count local function done(ent,err) result=ent or err count=count+1 end
 local function spawn(flags) log,result,count={},nil,0 mmdhl.Spawn(owner,string.rep('a',64),{backend='source',role='ragdoll'},done,nil,flags) end
 -- Slow parts: a frame each, however many ticks a frame has.
 spawn() local first=frame+1 nextFrame(6) check(table.concat(log,' ')=='manifest@'..first,'first frame: '..table.concat(log,' '))
 nextFrame(6) nextFrame(6) check(table.concat(log,' ')=='manifest@'..first..' ready@'..(first+1)..' create@'..(first+2) and IsValid(result) and count==1 and next(timers)==nil,'frames: '..table.concat(log,' '))
 -- Quick ones share one.
 cost.manifest,cost.ready=.0005,.0005 spawn() nextFrame() check(#log==3 and IsValid(result) and next(timers)==nil,'quick parts: '..table.concat(log,' '))
 -- A new one is marked, so that its world can come a frame later; one in the place of another is not.
 check(result.MMDHLFresh==clock,'a new character is not marked') spawn({replace=entity('prop_ragdoll')}) nextFrame() check(IsValid(result) and result.MMDHLFresh==nil,'a replacement comes a frame late')
 -- Nothing goes on after the player left, the map was cleaned, or a part failed.
 cost.manifest,cost.ready=.003,.07
 spawn() nextFrame() mmdhl.cleanupGeneration=1 nextFrame() nextFrame() check(#log==1 and result=='server.error.map_cleanup' and count==1 and next(timers)==nil,'cleaned between two parts') mmdhl.cleanupGeneration=0
 spawn() nextFrame() nextFrame() owner.valid=false nextFrame() nextFrame() check(#log==2 and result=='server.error.player_disconnected' and count==1 and next(timers)==nil,'left between two parts') owner.valid=nil
 fail.manifest='no carrier' spawn() nextFrame() nextFrame() check(#log==1 and result=='no carrier' and count==1 and next(timers)==nil,'a carrier that cannot be made: '..tostring(result)) fail.manifest=nil
 fail.ready='broken' local shown=ErrorNoHalt ErrorNoHalt=noop spawn() nextFrame() nextFrame() nextFrame() check(#log==2 and count==1 and not IsValid(result) and next(timers)==nil,'a part with an error') ErrorNoHalt=shown fail.ready=nil
 -- Another add-on's hook on a spawned ragdoll throws: the player hears of it, once, and the spawn is over.
 local said=0 fail.throw='a hook of another add-on' shown=ErrorNoHalt ErrorNoHalt=function(text) said=said+1 check(tostring(text):find(fail.throw,1,true),'another error') end
 spawn() for _=1,6 do nextFrame() end check(#log==3 and said==1 and count==1 and not IsValid(result) and next(timers)==nil,'the last part with an error: said '..said..', ended '..count) ErrorNoHalt=shown fail.throw=nil
 fail.create='no entity' spawn() nextFrame() nextFrame() nextFrame() check(#log==3 and result=='no entity' and count==1 and next(timers)==nil,'no entity') fail.create=nil
 -- A saved profile that no longer builds: once more without it.
 mmdhl.LoadSavedFit=function() return {physics={x=1},editor={}} end
 local texts={} n.PrepareCarrier=function(_,text) texts[#texts+1]=text if #texts==1 then return nil,'bad profile' end return {key='rig'} end
 util.TableToJSON=function(o) return istable(o) and istable(o.physicsOverrides) and next(o.physicsOverrides) and 'saved' or 'plain' end
 spawn() for _=1,5 do nextFrame() end check(#texts==2 and texts[1]=='saved' and texts[2]=='plain' and IsValid(result) and count==1,'the retry without the saved profile: '..#texts)
 -- The description is decoded for who looks at it, and only then.
 log={} local info mmdhl.LoadAsset(string.rep('b',64),function(v) info=v end,true) nextFrame()
 check(info and #log==0,'decoded though nobody asked') check(info.name=='x' and info.name=='x' and #log==1 and rawget(info,'name')=='x','the description')
elseif scenario=='random' then
 -- Spawns with random costs, failures, errors of every part, waits, players that leave, cleaned maps and several ticks a frame.
 local seed=tonumber(arg[4]) math.randomseed(seed) local rnd=math.random
 local timers,frame={},0
 timer.Create=function(key,_,_,fn) assert(type(key)=='string' and type(fn)=='function','timer.Create') timers[key]=fn end
 timer.Remove=function(key) assert(type(key)=='string',"bad argument #1 to 'Remove' (string expected, got "..type(key)..')') timers[key]=nil end
 RealTime=function() return frame end
 local escaped=0 local function ticks(n) for _=1,n do clock=clock+rnd()*.0003 local due={} for k,fn in pairs(timers) do due[#due+1]={k,fn} end table.sort(due,function(x,y) return x[1]<y[1] end)
  for _,d in ipairs(due) do if timers[d[1]]==d[2] then local ok,e=pcall(d[2]) if not ok then escaped=escaped+1 print('escaped: '..tostring(e)) end end end end end
 dofile(folder..'/server.lua')
 game={SinglePlayer=function() return rnd()<.7 end}
 local n=mmdhl.native local shownErrors=0 ErrorNoHalt=function() shownErrors=shownErrors+1 end
 mmdhl.Localize=function(v) return v end mmdhl.Decode=function(v,err) return v,err end
 local saved mmdhl.LoadSavedFit=function() if saved then return {physics={x=1},editor={},bodies=rnd()<.5 and {a={style='box'}} or nil} end end
 mmdhl.CanUseAsset=function() return true end mmdhl.ActorOptions=function(o) return o end mmdhl.SavedBoneMap=noop
 mmdhl.cleanupGeneration=0 mmdhl.FeatureAvailable=function() return true end mmdhl.WithSpawnDefaults=function(_,o) return o end mmdhl.FacingPlayerAngles=function() return Vector() end
 util.TableToJSON=function(o) return istable(o) and tostring(o.tag) or '?' end
 local jobs={} -- by tag: what its parts do
 local function cost() clock=clock+(rnd()<.5 and rnd()*.0008 or rnd()*.03) end
 n.RequestAsset=function() return true end n.AssetReady=function() if rnd()<.6 then return true end return false end
 n.RequestCarrierFit=function(_,tag) local j=jobs[tag] j.waitFit=j.waitFit-1 if j.waitFit>0 then return false end if j.fit=='refused' then return nil,'no bone for a part' end return true end
 mmdhl.pictures={Ready=function() return rnd()<.5 end,Ask=function() local left=rnd(0,6) return function() left=left-1 return left<=0 end end}
 local function act(tag,part) local j=jobs[tag] j.log[#j.log+1]=part cost() local how=j[part] j[part]=nil if how=='throws' then error('planted in '..part) end return how~='refuses' end
 n.PrepareCarrier=function(_,tag) if not act(tag,'manifest') then return nil,'refused' end return {key=tag} end
 mmdhl.ReadyCarrier=function(rig) return act(rig.key,'ready') end
 mmdhl.SpawnNative=function(p,_,opts,cb,_,rig) local j=jobs[rig.key] check(IsValid(p) and mmdhl.cleanupGeneration==j.generation,'made after the player left or the map was cleaned')
  if not act(rig.key,'create') then cb(nil,'refused') return end cb(entity('prop_ragdoll')) if j.late=='throws' then error('planted after the character') end end
 local ends={ent=0,err=0} local total=0
 local people={owner,other,entity('player',{})}
 for round=1,4000 do
  if rnd()<.35 then
   total=total+1 local tag='t'..total local function how() local r=rnd() return r<.06 and 'throws' or r<.12 and 'refuses' or nil end
   local j={manifest=how(),ready=how(),create=how(),late=rnd()<.05 and 'throws' or nil,waitFit=rnd(1,5),fit=rnd()<.06 and 'refused' or nil,log={},done=0,generation=mmdhl.cleanupGeneration,tag=tag,born=round} jobs[tag]=j
   saved=rnd()<.3 local p=people[rnd(#people)]
   mmdhl.Spawn(p,string.rep(('abc'):sub(rnd(3),-1):sub(1,1),64),{backend='source',role='ragdoll',tag=tag},function(ent,err) j.done=j.done+1 j.result=ent or err ends[IsValid(ent) and 'ent' or 'err']=ends[IsValid(ent) and 'ent' or 'err']+1 end)
  end
  if rnd()<.01 then mmdhl.cleanupGeneration=mmdhl.cleanupGeneration+1 end
  if rnd()<.02 then local p=people[rnd(#people)] if p.valid==false then p.valid=nil else p.valid=false end end
  frame=frame+1 clock=clock+.008+rnd()*.02 ticks(rnd(1,5))
 end
 for _=1,4000 do frame=frame+1 clock=clock+.02 ticks(1) if not next(timers) then break end end
 local wrong,open=0,0 for tag,j in pairs(jobs) do if j.done~=1 then wrong=wrong+1 if wrong<=3 then print(tag..' done '..j.done..' log '..table.concat(j.log,' ')..' born '..j.born) end end end
 for _ in pairs(timers) do open=open+1 end
 print(('seed %d: %d spawns, %d characters, %d refused, %d errors shown, %d escaped, %d wrong, %d timers left'):format(seed,total,ends.ent,ends.err,shownErrors,escaped,wrong,open))
 check(wrong==0 and open==0 and escaped==0,'a spawn did not end once')
elseif scenario=='spawn_memory' then
 -- LuaJIT keeps a function whose calls it has compiled until its code is thrown away, with all the function reaches. Ten spawns
 -- that wait for a few hundred ticks each: nothing of their carriers may be left once they stand there.
 local timers={}
 timer.Create=function(key,_,_,fn) timers[key]=fn end timer.Remove=function(key) timers[key]=nil end
 local frame=0 RealTime=function() return frame end
 local function tick() clock=clock+.0001 for _,key in ipairs({'mmdhl_asset_'..string.rep('a',64),'mmdhl_fit_'..tostring(next(timers) and next(timers):match('%d+$'))}) do local fn=timers[key] if fn then fn() end end end
 dofile(folder..'/server.lua')
 game={SinglePlayer=function() return true end}
 local wait=0
 mmdhl.pictures={Ready=function() return false end,Ask=function() return function() wait=wait-1 return wait<=0 end end}
 mmdhl.Localize=function(v) return v end mmdhl.Decode=function(v,err) return v,err end
 local n=mmdhl.native n.RequestAsset=function() return true end n.AssetReady=function() return true end n.RequestCarrierFit=function() return true end
 local made=setmetatable({},{__mode='k'})
 -- Each part is a slow one, and a frame has two hundred ticks.
 local function slow() clock=clock+.003 end
 n.PrepareCarrier=function() slow() local rig={key='rig',bones={}} for i=1,20000 do rig.bones[i]={i} end made[rig]=true return rig end
 mmdhl.CanUseAsset=function() return true end mmdhl.ActorOptions=function(o) return o end mmdhl.SavedBoneMap=noop mmdhl.LoadSavedFit=noop
 mmdhl.cleanupGeneration=0 mmdhl.FeatureAvailable=function() return true end mmdhl.WithSpawnDefaults=function(_,o) return o end mmdhl.FacingPlayerAngles=function() return Vector() end
 mmdhl.ReadyCarrier=slow
 mmdhl.SpawnNative=function(_,_,_,cb) slow() cb(entity('prop_ragdoll')) end
 util.TableToJSON=function() return '{}' end
 local stand=0
 for _=1,10 do
  wait=400 mmdhl.Spawn(owner,string.rep('a',64),{backend='source',role='ragdoll'},function(ent) if IsValid(ent) then stand=stand+1 end end)
  for i=1,1400 do if i%200==0 then frame=frame+.02 end tick() end
 end
 check(stand==10 and next(timers)==nil,stand..' stand')
 collectgarbage() collectgarbage()
 local left,kept=0,collectgarbage('count') for _ in pairs(made) do left=left+1 end
 jit.flush() collectgarbage() collectgarbage()
 check(left==0 and kept-collectgarbage('count')<400,left..' carriers are kept, '..math.floor(kept-collectgarbage('count'))..' KB by compiled code')
elseif scenario=='spawn_waits' then
 -- A character whose pictures the player's game is still loading (pictures.lua) is read and fitted meanwhile, and comes when they are there.
 local timers={}
 timer.Create=function(key,_,_,fn) timers[key]=fn end timer.Remove=function(key) timers[key]=nil end
 local function tick(n) for _=1,n do clock=clock+.05 local due={} for _,fn in pairs(timers) do due[#due+1]=fn end for _,fn in ipairs(due) do fn() end end end
 dofile(folder..'/server.lua')
 local asked,there,fits,spawned={},false,0,{}
 game={SinglePlayer=function() return true end}
 mmdhl.pictures={Ready=function() return there end,Ask=function(p,id) asked[#asked+1]={p,id} return function() return there end end}
 local n=mmdhl.native n.RequestAsset=function() return true end n.AssetInfo=function() return '{}' end n.RequestCarrierFit=function() fits=fits+1 return fits%3==0 end
 mmdhl.Decode=function() return {} end mmdhl.CanUseAsset=function() return true end mmdhl.ActorOptions=function(o) return o end
 mmdhl.SavedBoneMap=noop mmdhl.LoadSavedFit=noop mmdhl.cleanupGeneration=0 mmdhl.FeatureAvailable=function() return true end
 mmdhl.WithSpawnDefaults=function(_,o) return o end mmdhl.FacingPlayerAngles=function() return Vector() end
 mmdhl.SpawnNative=function(_,id,_,cb) spawned[#spawned+1]=id cb(entity('prop_ragdoll')) end
 n.PrepareCarrier=function() return '{}' end mmdhl.ReadyCarrier=noop RealTime=function() return clock end
 local result local function done(ent,err) result=ent or err end
 mmdhl.Spawn(owner,string.rep('a',64),{backend='source',role='ragdoll'},done)
 check(#asked==1 and asked[1][1]==owner and asked[1][2]==string.rep('a',64),'the pictures were not asked for at the beginning')
 tick(40) check(fits==3 and #spawned==0 and result==nil,'it did not wait: '..fits..' fits, '..#spawned..' spawned')
 there=true tick(1) check(#spawned==1 and IsValid(result) and fits==3 and next(timers)==nil,'it did not come when the pictures were there')
 -- The next one has them already.
 result=nil mmdhl.Spawn(owner,string.rep('a',64),{backend='source',role='ragdoll'},done) tick(4) check(#spawned==2 and IsValid(result),'it waited although they are there')
 -- The player leaves, or the map is cleaned, while a character waits.
 there=false result=nil mmdhl.Spawn(other,string.rep('a',64),{backend='source',role='ragdoll'},done) tick(6) other.valid=false tick(1)
 check(#spawned==2 and result=='server.error.player_disconnected' and next(timers)==nil,'a character for somebody who left')
 result=nil mmdhl.Spawn(owner,string.rep('a',64),{backend='source',role='ragdoll'},done) tick(6) mmdhl.cleanupGeneration=1 there=true tick(1)
 check(#spawned==2 and result=='server.error.map_cleanup','a character after the map was cleaned')
elseif scenario=='spawn_cached' then
 -- Time the actual timers at 60 and 120 ticks per second. A timer cannot run again in
 -- the step that created it. This separates warm scheduling latency from native work.
 local timers,interval={},1/120
 timer.Create=function(key,delay,repeats,fn)
  check(repeats==0 and delay>0,'invalid polling timer')
  timers[key]={delay=delay,due=clock+delay,run=fn}
 end
 timer.Remove=function(key) timers[key]=nil end
 local function tick()
  clock=clock+interval
  local due={}
  for _,t in pairs(timers) do if t.due<=clock+1e-9 then due[#due+1]=t end end
  for _,t in ipairs(due) do t.due=clock+t.delay t.run() end
 end
 local known,single,pictures=true,true,true
 local model,fit,assetReady,fitReady={}, {},0,0
 local spawnCount,completed=0,0
 local id=string.rep('a',64)
 game={SinglePlayer=function() return single end}
 dofile(folder..'/server.lua')
 mmdhl.pictures={Ready=function() return known end,Ask=function() return function() return pictures end end}
 mmdhl.native.RequestAsset=function() return true end
 mmdhl.native.AssetInfo=function()
  model[#model+1]=clock
  if clock>=assetReady then return '{}' end
 end
 mmdhl.native.RequestCarrierFit=function()
  fit[#fit+1]=clock
  return clock>=fitReady
 end
 mmdhl.Decode=function(v) if v then return {} end end
 mmdhl.CanUseAsset=function() return true end mmdhl.ActorOptions=function(o) return o end
 mmdhl.SavedBoneMap=noop mmdhl.LoadSavedFit=noop mmdhl.cleanupGeneration=0 mmdhl.FeatureAvailable=function() return true end
 mmdhl.WithSpawnDefaults=function(_,o) return o end
 mmdhl.SpawnNative=function(_,_,_,cb) spawnCount=spawnCount+1 cb(entity('prop_ragdoll')) end
 mmdhl.native.PrepareCarrier=function() return '{}' end mmdhl.ReadyCarrier=noop RealTime=function() return clock end
 local function spawn()
  local prior=completed
  mmdhl.Spawn(owner,id,{backend='source',role='citizen'},function(ent,err)
   check(ent or err=='server.error.map_cleanup','unexpected completion')
   completed=completed+1
  end)
  check(completed==prior,'synchronous callback')
 end
 local function finish()
  for _=1,160 do if not next(timers) then return end tick() end
  error('unfinished spawn')
 end
 for _,rate in ipairs({60,120}) do
  interval=1/rate
  local t=clock local count=spawnCount spawn() finish()
  local elapsed=clock-t
  print(string.format('rate=%d delay=%.3f ms',rate,elapsed*1000))
  check(spawnCount==count+1 and completed==spawnCount,'duplicate or missing spawn')
  check(math.abs(elapsed-interval)<1e-6,'cached spawn did not come with the next tick')
 end
 -- A previously used character can have been evicted. Only the first poll is early.
 assetReady=clock+.18 fitReady=clock+.36
 model,fit={},{}
 spawn() finish()
 local function paced(times)
  check(#times>=3,'expected several polls')
  for i=2,#times do check(times[i]-times[i-1]>=.05-1e-6,'too many native polls') end
 end
 paced(model) paced(fit)
 -- A concurrent client request still shares one asset poll. Cleanup while the fit is awaited cancels the spawn.
 local prior=spawnCount fitReady=clock+.36
 model={} spawn()
 local callback=0 mmdhl.LoadAsset(id,function(info) check(info~=nil,'coalesced caller') callback=callback+1 end)
 tick() mmdhl.cleanupGeneration=1 finish()
 check(callback==1 and #model==1 and spawnCount==prior,'coalescing or map cleanup')
 -- A first appearance still has its full picture wait. Multiplayer keeps its normal cadence.
 known=false pictures=false
 local t=clock spawn()
 for _=1,20 do tick() end
 check(spawnCount==prior,'ignored pictures')
 pictures=true finish()
 check(model[#model]-t>=.05-1e-6 and spawnCount==prior+1,'changed the first use')
 known=true single=false t=clock spawn() finish()
 check(clock-t>=.1-1e-6 and spawnCount==prior+2,'changed multiplayer timing')
elseif scenario=='prop_tool_settings' then
 CLIENT,SERVER=false,true
 local host=true
 game={SinglePlayer=function() return false end}
 function owner:IsListenServerHost() return host end
 math.Clamp=function(value,low,high) return math.max(low,math.min(high,value)) end
 local values={mmdhl_prop_collide='all',mmdhl_prop_gravity='0',mmdhl_prop_physprop='metal'}
 GetConVar=function(name) return values[name] and {GetString=function() return values[name] end} end
 local chosen
 mmdhl.FeatureAvailable=function() return true end
 mmdhl.props={ValidID=function() return true end,CanUse=function() return true end,
  Notice=noop,PlaceAt=function(_,_,_,settings) chosen=settings end}
 TOOL={GetOwner=function() return owner end,
  GetClientInfo=function(_,name) return name=='asset' and string.rep('a',64) or '' end,
  GetClientNumber=function(_,_,default) return default end}
 dofile(folder..'/../weapons/gmod_tool/stools/mmdhl_prop.lua')
 check(TOOL:LeftClick({})==true,'listen host tool click was refused')
 check(chosen and chosen.collide=='all' and chosen.gravity==false and chosen.physprop=='metal',
  'listen host tool lost its local placement choices')
 -- ADR 0371: another player's tool on this server places with the choices their client told it.
 host,chosen=false,nil clock=clock+1
 mmdhl.PlayerSetting=function(ply,name,default)
  if ply~=owner then return default end
  return ({mmdhl_prop_collide='none',mmdhl_prop_gravity='0',mmdhl_prop_physprop='glass'})[name] or default
 end
 check(TOOL:LeftClick({})==true,'a remote player\'s tool click was refused')
 check(chosen and chosen.collide=='none' and chosen.gravity==false and chosen.physprop=='glass',
  'a remote player\'s tool lost the choices their client told the server')
 mmdhl.PlayerSetting=function(_,_,default) return default end
 chosen=nil clock=clock+1
 check(TOOL:LeftClick({})==true and chosen.collide=='' and chosen.gravity==true,
  'a client that told nothing does not fall back to the tool\'s own protocol')
elseif scenario=='spawn_preference' then
 -- Run the actual client request function: the health choice travels with this spawn, not as player userinfo.
 CLIENT,SERVER=true,false
 local source=assert(io.open(folder..'/library.lua','rb')):read('*a'):gsub('\r\n','\n')
 local first=assert(source:find('function mmdhl.RequestSpawn(',1,true))
 local last=assert(source:find('\nend\nlocal function spawnStatus',first))
 local body=source:sub(first,last+3)
 local captured
 mmdhl.spawnRequests={}
 mmdhl.WithSpawnDefaults=function(_,options) return table.Copy(options or {}) end
 mmdhl.Action=function(_,_,_,settings) captured=settings end
 util.NetworkStringToID=function() return 1 end
 GetConVar=function() return {GetInt=function() return 125 end} end
 local chunk='local library={deleting=false}\nlocal validId=function() return true end\n'..
  'local L=function(key) return key end\n'..body
 assert(loadstring(chunk,'=library.RequestSpawn'))()
 check(mmdhl.RequestSpawn(string.rep('a',64),{role='npc'})==true,'spawn request refused')
 check(captured and captured.npcHealth==125,'saved NPC health was not sent with the spawn')
 mmdhl.pendingSpawn=nil
 check(mmdhl.RequestSpawn(string.rep('a',64),{role='npc',npcHealth=75})==true,'explicit spawn refused')
 check(captured.npcHealth==75,'explicit NPC health was overwritten')
elseif scenario=='userinfo' then
 -- An unrelated server receives no Hotloader userinfo. A local host reads the same client's settings in-process;
 -- older clients that still send userinfo keep their explicit choice.
 CLIENT,SERVER=false,true
 mmdhl.CollideDefault=6
 mmdhl.ValidCollisionFlags=function(value) return tonumber(value) end
 mmdhl.CollisionLevel=function(value) return value end
 mmdhl.ValidSecondaryBackend=function(value) return value end
 local dedicated,host=true,false
 game={SinglePlayer=function() return false end,IsDedicated=function() return dedicated end}
 local info={}
 function owner:GetInfo(name) return info[name] or '' end
 function owner:IsListenServerHost() return host end
 local localValues={mmdhl_spawn_frozen='1',mmdhl_collide_with='7',mmdhl_secondary_backend='cpu_mt_v2'}
 GetConVar=function(name) return localValues[name] and {GetString=function() return localValues[name] end} end
 dofile(folder..'/settings.lua')
 local remote=mmdhl.GetGlobalSettings(owner)
 check(remote.frozen==false and remote.collisionFlags==6,'a remote player inherited this machine\'s settings')
 dedicated,host=false,true
 local localGame=mmdhl.GetGlobalSettings(owner)
 check(localGame.frozen==true and localGame.collisionFlags==7,'listen host lost its client settings')
 info.mmdhl_collide_with='3'
 check(mmdhl.GetGlobalSettings(owner).collisionFlags==3,'an old client\'s explicit userinfo was ignored')
 -- ADR 0371: a client tells a server that runs the Hotloader the choices its Lua reads without a request. Only the
 -- four synced names are kept, bounded, at the client's pace; they are that player's alone.
 dedicated,host=true,false
 check(mmdhl.PlayerSetting(owner,'mmdhl_prop_collide','world')=='world','a remote player has the default before it tells')
 receive('mmdhl_player_settings',owner,4,'mmdhl_prop_collide','none','mmdhl_npc_health','500',
  'mmdhl_spawn_frozen','1','mmdhl_prop_physprop',string.rep('x',65))
 check(mmdhl.PlayerSetting(owner,'mmdhl_prop_collide','world')=='none','a told choice was not kept')
 check(mmdhl.PlayerSetting(owner,'mmdhl_npc_health','0')=='500','the told NPC health was not kept')
 check(mmdhl.PlayerSetting(owner,'mmdhl_spawn_frozen','0')=='0','a name outside the synced four was kept')
 check(mmdhl.PlayerSetting(owner,'mmdhl_prop_physprop','default')=='default','an oversized value was kept')
 check(mmdhl.PlayerSetting(other,'mmdhl_prop_collide','world')=='world','one player\'s choice reached another')
 receive('mmdhl_player_settings',owner,1,'mmdhl_prop_collide','all')
 check(mmdhl.PlayerSetting(owner,'mmdhl_prop_collide','world')=='none','a second message within the pace was taken')
 clock=clock+1
 receive('mmdhl_player_settings',owner,1,'mmdhl_prop_collide','all')
 check(mmdhl.PlayerSetting(owner,'mmdhl_prop_collide','world')=='all','a later change was not taken')
 info.mmdhl_prop_collide='noplayers'
 check(mmdhl.PlayerSetting(owner,'mmdhl_prop_collide','world')=='noplayers','an old client\'s userinfo lost to the message')
elseif scenario=='settings_sync' then
 -- ADR 0371, the client's side with the real settings.lua: nothing is sent to a server without the channel (one
 -- that does not run the Hotloader) or in single-player; a server with it gets the four choices after the join and
 -- after a change.
 CLIENT,SERVER=true,false
 mmdhl.CollideDefault,mmdhl.MaxNPCHealth,mmdhl.Collide=6,10000,{character=2,world=1}
 local values={mmdhl_prop_collide='none',mmdhl_prop_gravity='0',mmdhl_prop_physprop='metal'}
 local function convar(name)
  return {GetString=function() return values[name] end,GetInt=function() return tonumber(values[name]) or 0 end,
   SetInt=function(_,v) values[name]=tostring(v) end,SetString=function(_,v) values[name]=v end}
 end
 CreateClientConVar=function(name,default) if values[name]==nil then values[name]=default end return convar(name) end
 GetConVar=function(name) return values[name]~=nil and convar(name) or nil end
 local callbacks,single,pooled,written={},false,false,{}
 cvars={AddChangeCallback=function(name,fn,id) callbacks[name]={fn=fn,id=id} end}
 timer.Create=function(_,_,_,fn) fn() end timer.Simple=function(_,fn) fn() end
 game={SinglePlayer=function() return single end}
 util.NetworkStringToID=function(name) return pooled and name=='mmdhl_player_settings' and 7 or 0 end
 net.WriteUInt=function(value) written[#written+1]=value end
 net.WriteString=function(value) written[#written+1]=value end
 dofile(folder..'/settings.lua')
 local joined=hooks.InitPostEntity and hooks.InitPostEntity['MMDHL.PlayerSettings']
 check(type(joined)=='function','no send after the join')
 joined()
 check(count('mmdhl_player_settings')==0 and #written==0,'a server without the Hotloader was told the choices')
 pooled,single=true,true
 joined()
 check(count('mmdhl_player_settings')==0,'single-player sent the choices')
 single=false
 joined()
 check(count('mmdhl_player_settings')==1,'a server with the Hotloader was not told after the join')
 check(table.concat(written,' ')=='4 mmdhl_npc_health 0 mmdhl_prop_collide none mmdhl_prop_gravity 0 mmdhl_prop_physprop metal',
  'the message is not the four choices: '..table.concat(written,' '))
 for _,name in ipairs({'mmdhl_prop_collide','mmdhl_prop_gravity','mmdhl_prop_physprop','mmdhl_npc_health'}) do
  check(callbacks[name] and callbacks[name].id=='MMDHL.PlayerSettings','no change callback for '..name)
 end
 check(callbacks.mmdhl_spawn_frozen==nil,'a choice that travels with its request is sent too')
 values.mmdhl_npc_health='250' written={}
 callbacks.mmdhl_npc_health.fn()
 check(count('mmdhl_player_settings')==2 and written[3]=='250','a changed choice was not sent')
elseif scenario=='separator_place' then
 -- Review finding 21: a piece placed where it was must be at its model (within 64 units of the model's box).
 local placed,placedSettings={},nil
 mmdhl.separator={Enabled={GetBool=function() return true end},Reach=4096,MayUse=function() return true end}
 mmdhl.props={ValidID=function() return true end,CanUse=function() return true end,FiniteVector=function() return true end,
  Load=function(id) placed[#placed+1]=id end,PlaceAt=function(_,_,_,settings) placedSettings=settings end,
  SurfaceMaterialIds={},CollisionModeIds={},DefaultCollision='normal'}
 mmdhl.cleanupGeneration=0
 game={SinglePlayer=function() return false end}
 function owner:GetInfo() return '' end function owner:GetInfoNum(_,d) return d end
 dofile(folder..'/separator/server.lua')
 owner.pos=Vector()
 local source=entity('prop_ragdoll',{pos=Vector(100,0,0)})
 function source:NearestPoint(p)
  local function clamp(v,c) return math.max(c-20,math.min(c+20,v)) end
  return Vector(clamp(p.x,self.pos.x),clamp(p.y,self.pos.y),clamp(p.z,self.pos.z))
 end
 receive('mmdhl_separator_place',owner,string.rep('a',64),source,true,Vector(1100,0,0),true)
 check(#placed==0,'a piece was placed 1000 units from its model')
 clock=clock+1
 receive('mmdhl_separator_place',owner,string.rep('a',64),source,true,Vector(110,5,0),true)
 check(#placed==1,'a piece at its model was refused')
 clock=clock+1
 receive('mmdhl_separator_place',owner,string.rep('a',64),source,false,Vector(),true,true,'none',false,'metal')
 check(placedSettings and placedSettings.collide=='none' and placedSettings.gravity==false and
  placedSettings.physprop=='metal','explicit placement choices were not used')
elseif scenario=='eyes' then
 -- An eye bone somebody else moves takes the eyes from the eye target (native_tools.lua). Whether a bone is one is asked
 -- for every bone a dance writes, some hundred times a tick: the short answer must be the one IsMMD and GetRig give.
 SERVER,CLIENT=true,false angle_zero=Angle() engine={TickCount=function() return 7 end}
 local asked=0 local function counted(name,fn) E[name]=function(...) asked=asked+1 return fn(...) end end
 counted('GetTable',function(self) return self end) counted('GetNW2String',function(self,key,default) return self.nw and self.nw[key] or default end) counted('GetClass',function(self) return self.kind end)
 local written={} for _,name in ipairs({'SetEyeTarget','ManipulateBoneAngles','ManipulateBonePosition'}) do E[name]=function(_,index) written[#written+1]=index end end
 function FindMetaTable() return E end mmdhl.IsMMD=nil assert(loadstring(cut('identity')))() local loaded=0
 local function rig(key,left,right) local r={key=key,asset='a',bones={}} for i=1,60 do r.bones[i]={name='Bone '..i} end r.bones[left+1].name='Eye_L' r.bones[right+1].name='Eye_R' return r end
 local rigs={one=rig('one',40,41),two=rig('two',12,13)} mmdhl.LoadRig=function(key) loaded=loaded+1 return rigs[key] end mmdhl.rigs={}
 -- (Its eye target, which has a `continue`, is not used here.)
 assert(loadstring((assert(io.open(folder..'/native_tools.lua','rb')):read('*a'):gsub('%f[%w]continue%f[%W]','do break end')),'@native_tools.lua'))()
 local cases,eyes=0,0
 for _,kind in ipairs({'npc_citizen','gmod_hands','viewmodel','mmdhl_ragdoll'}) do for _,asset in ipairs({'','a'}) do for _,key in ipairs({'','one','two','gone'}) do for _,bound in ipairs({false,'one','two'}) do
  for _,over in ipairs({'none','MMDHLLocalRig','MMDHLPreviewRig','MMDHLLocalRigKey','MMDHLHands','MMDHLLocalAsset'}) do for _,index in ipairs({0,12,40,41,59,'40'}) do
   local function make() local e=entity(kind,{nw={MMDHLAsset=asset,MMDHLRig=key},MMDHLBoundRig=bound and rigs[bound] or nil,MMDHLManagedEyes={}})
    if over=='MMDHLLocalRig' or over=='MMDHLPreviewRig' then e[over]=rigs.two elseif over=='MMDHLLocalRigKey' then e[over]='two' elseif over~='none' then e[over]=true end return e end
   local plain=make() local r=mmdhl.IsMMD(plain) and mmdhl.GetRig(plain) local b=r and r.bones[index+1] local want=b and (b.name=='Eye_L' or b.name=='Eye_R') or false
   for _,name in ipairs({'ManipulateBoneAngles','ManipulateBonePosition'}) do
    local e=make() E[name](e,index,Angle()) check((e.MMDHLEyeDriver=='bones')==want,table.concat({name,kind,asset,key,tostring(bound),over,tostring(index),tostring(want)},' ')) check(e.MMDHLManagedEyes==nil or not want,'the target kept the eyes') cases=cases+1 eyes=eyes+(want and 1 or 0)
   end
  end end
 end end end end
 check(cases==6912 and eyes>200,cases..' cases, '..eyes..' of eyes') E.ManipulateBoneAngles(NULL,40,Angle())
 -- A dancer with its carrier bound: two questions to the engine for a bone that is no eye, and no carrier read.
 local dancer=entity('npc_citizen',{nw={MMDHLAsset='a',MMDHLRig='one'},MMDHLBoundRig=rigs.one}) asked,loaded=0,0 for i=0,39 do dancer:ManipulateBoneAngles(i,Angle()) end check(asked==80 and loaded==0,asked..' questions, '..loaded..' carriers read')
elseif scenario=='rigs' then
 -- Review finding 4: of a model's saved rigs the newest 16 per role and voice stay and the newest 4 are registered at
 -- a map's start; arms rigs stay while a kept rig names them; arms previews are never saved (64 kept this session).
 local A=string.rep('a',64)
 local rigs,times={}, {}
 approved={assets={[A]={name='A'}},rigs={}}
 local saved=0
 function save() saved=saved+1 end
 local function hex(i) return string.format('%032x',i) end
 for i=1,20 do
  approved.rigs[hex(i)]={asset=A,role='player',arms=hex(100+i)}
  approved.rigs[hex(100+i)]={asset=A,role='arms'}
  rigs['mmd_hotloader/rigs/'..hex(i)..'/rig.json']={key=hex(i),asset=A,role='player',animation={profile='player_female'}}
  rigs['mmd_hotloader/rigs/'..hex(100+i)..'/rig.json']={key=hex(100+i),asset=A,role='arms'}
  times['mmd_hotloader/rigs/'..hex(i)..'/rig.json']=i
 end
 for i=1,3 do approved.rigs[hex(200+i)]={asset=A,role='arms'} end
 file={Read=function(path) return rigs[path] and path or nil end,Time=function(path) return times[path] end}
 mmdhl.InCache=function() return true end
 util.JSONToTable=function(text) return rigs[text] end
 mmdhl.IsLoadableRig=function(r) return istable(r) end
 mmdhl.RigBrief=function(key) local path='mmd_hotloader/rigs/'..key..'/rig.json' return rigs[path],times[path] end mmdhl.SaveRigIndex=function() end
 local restored
 mmdhl.RestoreActors=function(entries) restored=entries end
 assert(loadstring(cut('rigs')))()
 hooks.InitPostEntity['MMDHL.RestorePublishedActors']()
 local players,arms=0,0
 for _,entry in pairs(approved.rigs) do if entry.role=='player' then players=players+1 elseif entry.role=='arms' then arms=arms+1 end end
 check(players==16 and arms==16 and saved==1,'saved rigs: '..players..' player, '..arms..' arms, saved '..saved)
 check(approved.rigs[hex(20)]~=nil and approved.rigs[hex(4)]==nil,'the oldest rigs were kept instead of the newest')
 check(restored and #restored==4,'registered at the map start: '..tostring(restored and #restored))
 for _,e in ipairs(restored) do check(times['mmd_hotloader/rigs/'..e.rig.key..'/rig.json']>=17,'an older rig was registered') end
 for i=1,70 do clock=clock+.01 mmdhl.PublishPreviewRig({key=hex(1000+i),asset=A}) end
 local n=0 for _ in pairs(mmdhl.previewRigs) do n=n+1 end
 check(n==64 and saved==1 and approved.rigs[hex(1001)]==nil and mmdhl.previewRigs[hex(1001)]==nil and mmdhl.previewRigs[hex(1070)]~=nil,
  'previews were saved or not bounded: '..n)
else
 error('unknown scenario '..tostring(scenario))
end
print('PASS '..scenario)
