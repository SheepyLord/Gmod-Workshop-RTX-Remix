-- R19: the Character Motion Importer's server Lua (sv_commands.lua) under LuaJIT with the game's
-- API stubbed: who may select, pose and dance whom (review H4/L-01), Force Reset and death, stop
-- all, a leaver's dances, the debug frame pace, the other add-ons' cvars across map changes (M9,
-- L-04) and the build budgets (M8, L-09); a dance started at a frame, its music's messages and a preview frame on a
-- dancer (ADRs 0433-0435). One scenario per run; prints PASS <scenario>.
-- usage: luajit motion_server_harness.lua <scenario> <the add-on's lua/mmd_vmd_npc folder>
local scenario,folder=arg[1],arg[2]
local source=folder..'/sv_commands.lua'
SERVER,CLIENT=true,false
local function noop() end
local function check(ok,why) if not ok then error('FAIL '..scenario..': '..why,2) end end

-- ---- JSON (util.TableToJSON / JSONToTable) ----
local json={}
function json.encode(v)
 local t=type(v)
 if t=='string' then return '"'..v:gsub('[%c"\\]',function(c) return string.format('\\u%04x',c:byte()) end)..'"' end
 if t=='number' then return v==math.floor(v) and string.format('%d',v) or string.format('%.17g',v) end
 if t=='boolean' then return tostring(v) end
 if t~='table' then return 'null' end
 if #v>0 or next(v)==nil then local out={} for i=1,#v do out[i]=json.encode(v[i]) end return '['..table.concat(out,',')..']' end
 local keys={} for k in pairs(v) do keys[#keys+1]=tostring(k) end table.sort(keys)
 local out={} for _,k in ipairs(keys) do out[#out+1]=json.encode(k)..':'..json.encode(v[k] ~= nil and v[k] or v[tonumber(k)]) end
 return '{'..table.concat(out,',')..'}'
end
function json.decode(s)
 local i=1
 local function ws() i=s:find('[^%s]',i) or #s+1 end
 local value
 local function str()
  local out={} i=i+1
  while true do
   local c=s:sub(i,i)
   if c=='' then error('unterminated string') end
   if c=='"' then i=i+1 return table.concat(out) end
   if c=='\\' then
    local e=s:sub(i+1,i+1)
    if e=='u' then out[#out+1]=string.char(tonumber(s:sub(i+2,i+5),16)%256) i=i+6
    else out[#out+1]=({n='\n',t='\t',r='\r',b='\b',f='\f'})[e] or e i=i+2 end
   else out[#out+1]=c i=i+1 end
  end
 end
 value=function()
  ws() local c=s:sub(i,i)
  if c=='{' then i=i+1 local t={} ws() if s:sub(i,i)=='}' then i=i+1 return t end
   while true do ws() local k=str() ws() i=i+1 t[k]=value() ws() local d=s:sub(i,i) i=i+1 if d=='}' then return t end end end
  if c=='[' then i=i+1 local t={} ws() if s:sub(i,i)==']' then i=i+1 return t end
   while true do t[#t+1]=value() ws() local d=s:sub(i,i) i=i+1 if d==']' then return t end end end
  if c=='"' then return str() end
  if s:sub(i,i+3)=='true' then i=i+4 return true end
  if s:sub(i,i+4)=='false' then i=i+5 return false end
  if s:sub(i,i+3)=='null' then i=i+4 return nil end
  local n=s:match('^-?[%d%.eE+-]+',i) i=i+#n return tonumber(n)
 end
 local ok,result=pcall(value) if ok then return result end
 return nil
end

-- ---- the game ----
local clock=1000
function CurTime() return clock end RealTime=CurTime SysTime=CurTime
function isnumber(v) return type(v)=='number' end function istable(v) return type(v)=='table' end
function isstring(v) return type(v)=='string' end function isfunction(v) return type(v)=='function' end
function isvector(v) return type(v)=='table' and v.isVector==true end function isangle() return false end
local V={} V.__index=V
function V:DistToSqr(o) return (self.x-o.x)^2+(self.y-o.y)^2+(self.z-o.z)^2 end
function Vector(x,y,z) return setmetatable({x=x or 0,y=y or 0,z=z or 0,isVector=true},V) end
V.__add=function(a,b) return Vector(a.x+b.x,a.y+b.y,a.z+b.z) end
V.__sub=function(a,b) return Vector(a.x-b.x,a.y-b.y,a.z-b.z) end
V.__mul=function(a,b) if type(a)=='number' then a,b=b,a end return Vector(a.x*b,a.y*b,a.z*b) end
COLLISION_GROUP_NONE,COLLISION_GROUP_DEBRIS=0,1
MOVETYPE_VPHYSICS=6
MASK_SOLID=1
function Matrix() return setmetatable({},{__index=function() return noop end}) end
function Angle(p,y,r) return {p=p or 0,y=y or 0,r=r or 0} end
function FindMetaTable() return nil end
function math.Clamp(v,a,b) return math.max(a,math.min(b,v)) end
function math.NormalizeAngle(a) return (a+180)%360-180 end
function string.Trim(s) return (tostring(s):gsub('^%s*(.-)%s*$','%1')) end
function string.Replace(s,a,b) return (s:gsub(a:gsub('%p','%%%0'),b)) end
IN_ATTACK,IN_ATTACK2,IN_USE,IN_RELOAD,IN_JUMP,IN_DUCK,IN_ZOOM=1,2048,32,8192,2,4,524288
FCVAR_NONE,FCVAR_ARCHIVE,FCVAR_NOTIFY,FCVAR_REPLICATED,FCVAR_USERINFO=0,128,256,8192,512
local hooks,receivers,timers,named={}, {}, {}, {}
hook={Add=function(event,id,fn) hooks[event]=hooks[event] or {} hooks[event][id]=fn end,Remove=noop,
 Run=function(event,...) for _,fn in pairs(hooks[event] or {}) do fn(...) end end}
concommand={Add=noop}
engine={TickInterval=function() return 1/66 end,TickCount=function() return math.floor(clock*66) end}
function AddOriginToPVS() end
-- A dance's music start goes to the players who may hear it (every dance sends one since ADR 0434).
function RecipientFilter() return {AddPAS=noop,AddPlayer=noop} end
-- RunConsoleCommand and timers apply at the end of a frame (tick).
local cvars,commands={}, {}
local function cvar(name,value,fromLua)
 local c={name=name,value=tostring(value)}
 function c:GetString() return self.value end function c:GetBool() return tonumber(self.value)~=0 end
 function c:SetString(v) if not fromLua then error('attempted to modify ConVar not created by Lua') end self.value=tostring(v) end
 cvars[name]=c return c
end
function GetConVar(name) return cvars[name] end
function CreateConVar(name,value) return cvar(name,value,true) end
local issued={}
function RunConsoleCommand(name,value) commands[#commands+1]={name,tostring(value)} issued[#issued+1]=name..' '..tostring(value) end
timer={Simple=function(delay,fn) timers[#timers+1]={at=clock+(delay or 0),fn=fn} end,
 Create=function(name,delay,_,fn) named[name]={at=clock+delay,fn=fn} end,Remove=function(name) named[name]=nil end,
 Exists=function(name) return named[name]~=nil end}
local function tick(seconds)
 for _,c in ipairs(commands) do if cvars[c[1]] then cvars[c[1]].value=c[2] end end commands={}
 clock=clock+(seconds or 0)
 local due=timers timers={} for _,t in ipairs(due) do if t.at<=clock then t.fn() else timers[#timers+1]=t end end
 for name,t in pairs(named) do if t.at<=clock then named[name]=nil t.fn() end end
end
local disk={}
file={Read=function(p) return disk[p] end,Write=function(p,v) disk[p]=v end,Exists=function(p) return disk[p]~=nil end,
 Delete=function(p) disk[p]=nil end,CreateDir=noop,Size=function(p) return disk[p] and #disk[p] or -1 end,Time=function() return 0 end,
 Find=function() return {},{} end}
util={TraceLine=function() return {} end,TableToJSON=function(t) return json.encode(t) end,JSONToTable=function(s) local v=type(s)=='string' and json.decode(s) or nil return type(v)=='table' and v or nil end,
 AddNetworkString=noop,IsValidRagdoll=function(...) return util_IsValidRagdoll(...) end}
local singleplayer=false
game={SinglePlayer=function() return singleplayer end}
-- net: what a client sends is queued in `reads`; what the server sends is counted.
local reads,sent={}, {}
local function read(default) if #reads>0 then return table.remove(reads,1) end return default end
net={Receive=function(name,fn) receivers[name]=fn end,Start=function(name) sent[#sent+1]=name end,Send=noop,Broadcast=noop,
 ReadString=function() return read('') end,ReadBool=function() return read(false) end,ReadFloat=function() return read(0) end,
 ReadUInt=function() return read(0) end,ReadInt=function() return read(0) end,ReadEntity=function() return read(NULL) end,
 ReadAngle=function() return read(Angle()) end,ReadVector=function() return read(Vector()) end,BytesLeft=function() return 0 end}
for _,name in ipairs({'WriteString','WriteBool','WriteFloat','WriteUInt','WriteInt','WriteEntity','WriteDouble','WriteAngle','WriteVector','WriteData'}) do net[name]=noop end
local function receive(name,ply,...) reads={...} receivers[name](0,ply) reads={} end
local function sentCount(name) local n=0 for _,s in ipairs(sent) do if s==name then n=n+1 end end return n end
-- Entities: unknown methods do nothing; fields (lowercase, or the add-on's MMDVMDNPC...) start empty.
local Entity={}
Entity.__index=function(_,k) local v=rawget(Entity,k) if v~=nil then return v end
 if type(k)~='string' or k:find('^[a-z]') or k:find('^MMDVMDNPC') then return nil end return noop end
function IsValid(e) return type(e)=='table' and e.valid~=false end
NULL=setmetatable({valid=false},Entity)
local nextIndex=1
local function entity(kind,fields)
 local e=setmetatable(fields or {},Entity) e.kind=kind e.index=nextIndex nextIndex=nextIndex+1 e.model=e.model or ('models/'..kind..e.index..'.mdl') return e
end
function Entity:IsPlayer() return self.kind=='player' end function Entity:IsNPC() return self.kind=='npc' end
function Entity:GetBoneCount() return 4 end function Entity:GetModel() return self.model end
function Entity:EntIndex() return self.index end function Entity:GetClass() return self.kind end function Entity:Nick() return 'p'..self.index end
function Entity:IsAdmin() return self.admin==true end function Entity:SteamID64() return self.kind=='player' and ('7656'..self.index) or nil end
function Entity:Freeze(on) self.frozen=on==true end function Entity:IsFrozen() return self.frozen==true end
function Entity:SetNoDraw(on) self.noDraw=on==true end function Entity:GetNoDraw() return self.noDraw==true end
function Entity:GetWeapons() return {} end function Entity:GetPos() return rawget(self,'pos') or Vector() end function Entity:GetAngles() return Angle() end
function Entity:EyeAngles() return Angle() end
-- The player's tool settings (USERINFO cvars).
function Entity:GetInfoNum(name,default) local info=rawget(self,'info') or {} if info[name]~=nil then return info[name] end return default end
-- Flexes: weights by controller id.
function Entity:GetFlexNum() return 8 end
-- Networked integers (the pose-cut counter).
function Entity:GetNW2Int(name,default) local nw=rawget(self,'nw') or {} if nw[name]~=nil then return nw[name] end return default end
function Entity:SetNW2Int(name,value) self.nw=rawget(self,'nw') or {} self.nw[name]=value end
-- Collision: the box (group, hull physics object), a model's ragdoll bodies and the colliders made of them.
function Entity:GetCollisionGroup() return rawget(self,'group') or COLLISION_GROUP_NONE end
function Entity:SetCollisionGroup(g) self.group=g end
function Entity:GetPhysicsObject()
 local phys=rawget(self,'phys')
 if not phys then
  phys={collides=true,updates=0}
  function phys:IsCollisionEnabled() return self.collides end function phys:EnableCollisions(on) self.collides=on==true end
  function phys:UpdateShadow(pos) self.updates=self.updates+1 self.target=pos end function phys:Wake() end
  -- A body's weight and gravity (the push strength, 2026-11-16).
  function phys:SetMass(mass) self.mass=mass end function phys:GetMass() return self.mass or 1e6 end
  function phys:EnableGravity(on) self.gravity=on==true end
  self.phys=phys
 end
 return phys
end
-- The main bones by index; a model whose name has "caped" has three of them and hair after.
local BONES={'ValveBiped.Bip01_Pelvis','ValveBiped.Bip01_Spine','ValveBiped.Bip01_Spine1','ValveBiped.Bip01_Spine2',
 'ValveBiped.Bip01_Spine4','ValveBiped.Bip01_Neck1','ValveBiped.Bip01_Head1','ValveBiped.Bip01_L_Clavicle','ValveBiped.Bip01_R_Clavicle',
 'ValveBiped.Bip01_L_UpperArm','ValveBiped.Bip01_R_UpperArm','ValveBiped.Bip01_L_Forearm','ValveBiped.Bip01_R_Forearm','ValveBiped.Bip01_L_Hand',
 'ValveBiped.Bip01_R_Hand','ValveBiped.Bip01_L_Thigh','ValveBiped.Bip01_R_Thigh','ValveBiped.Bip01_L_Calf'}
local BONE_INDEX={} for i,name in ipairs(BONES) do BONE_INDEX[name]=i end
local function caped(ent) return tostring(rawget(ent,'model') or ''):find('caped',1,true)~=nil end
function Entity:LookupBone(name) if caped(self) and (BONE_INDEX[name] or 99)>3 then return nil end return BONE_INDEX[name] end
function Entity:GetBonePosition(bone) return Vector(bone,0,0),Angle() end
function Entity:SetModel(model) self.model=model end
function Entity:GetPhysicsObjectCount() if self.kind=='prop_ragdoll' then return caped(self) and 22 or 18 end return 1 end
-- Ragdoll body i weighs 2 + i kg.
function Entity:GetPhysicsObjectNum(i)
 return {GetMeshConvexes=function() return {{{pos=Vector(0,0,0)},{pos=Vector(1,0,0)},{pos=Vector(0,1,0)},{pos=Vector(0,0,1)}}} end,
  GetMass=function() return 2+(i or 0) end}
end
-- The bodies' own collision rule (2026-11-16).
function Entity:SetCustomCollisionCheck(on) self.customCheck=on==true end
function Entity:IsWorld() return self.kind=='worldspawn' end
function Entity:TranslatePhysBoneToBone(i) return i+1 end
function Entity:GetBoneName(bone) if caped(self) and bone>3 then return 'hair'..bone end return BONES[bone] or ('bone'..bone) end
function Entity:PhysicsInitMultiConvex(hulls) self.hulls=hulls return true end
function Entity:MakePhysicsObjectAShadow(movement,rotation) self.shadow=true self.shadowMove=movement self.shadowRotate=rotation end
function Entity:SetOwner(owner) self.owner=owner end function Entity:GetOwner() return rawget(self,'owner') end
function Entity:DeleteOnRemove(other) self.deletes=rawget(self,'deletes') or {} self.deletes[#self.deletes+1]=other end
function Entity:Remove() self.valid=false end
local registered,spawned={}, {}
scripted_ents={Register=function(class,name) registered[name]=class end}
util_IsValidRagdoll=function() return true end
ents={Create=function(class) local e=entity(class or 'prop') spawned[#spawned+1]=e
  if registered[class] then setmetatable(e,{__index=function(t,k) local v=registered[class][k] if v~=nil then return v end return Entity.__index(t,k) end}) end
  return e end,
 FindByClass=function() return {} end}
local function colliders_of(ent)
 local out={} for _,e in ipairs(spawned) do if e.kind=='mmd_vmd_npc_collider' and rawget(e,'owner')==ent and e.valid~=false then out[#out+1]=e end end return out
end

-- ---- the add-on's shared code, as far as these paths use it ----
local loads,chats={}, {}
local listings=0
local function fresh()
 hooks,receivers,timers,named={}, {}, {}, {}
 MMDVMDNPC={DataRoot='mmd_vmd_npc',SettingsRoot='mmd_vmd_npc/settings',BuiltRoot='mmd_vmd_npc/built',BuiltFormat='built-test',
  PoseCutNW2='MMDVMDNPCPoseCut',
  AudioOffsetPath='mmd_vmd_npc/settings/audio_offsets.json',CacheExtension='.json',
  Chat=function(_,text) chats[#chats+1]=tostring(text) end,
  LookupRequiredReferenceSequenceInfo=function() return {seq=0} end,LookupReferenceSequenceInfo=function() return {seq=0} end,
  LookupReferenceSequence=function() return 0 end,NormalizeMotionID=function(id) id=tostring(id or '') return id~='' and id or nil end,
  BuiltPath=function(id,model) id=tostring(id or '') if id=='' then return nil end return 'mmd_vmd_npc/built/'..id..'_'..model:gsub('%W','_')..'.json',id end,
  LoadMotion=function(id) loads[#loads+1]=id return {frameStart=0,frameEnd=10,fps=30,boneTracks={},flexTracks={}} end,
  LoadMotionForPlayback=function(id) loads[#loads+1]=id return {frameStart=0,frameEnd=10,fps=30,boneTracks={},flexTracks={}} end,
  MotionForBuild=function(id) loads[#loads+1]=id return {frameStart=0,frameEnd=10,fps=30,boneTracks={},flexTracks={}} end,
  ModelFlexList=function(ent) local list={} for id=0,3 do list[#list+1]={id=id} end return list end,
  SetModelFlexWeight=function(ent,id,v) ent.flexes=rawget(ent,'flexes') or {} ent.flexes[id]=v return true end,
  SetModelFlexWeights=function(ent,list,n) for at=1,n,2 do MMDVMDNPC.SetModelFlexWeight(ent,list[at],list[at+1]) end end,
  GetModelFlexWeight=function(ent,id) return (rawget(ent,'flexes') or {})[id] or 0 end,
  -- As sh_core's: the motions built for a model, from one listing of the built folder.
  BuiltMotionIDs=function(model) listings=listings+1 local ids={} local tail='_'..model:gsub('%W','_')..'.json'
   for path in pairs(disk) do local name=path:match('^mmd_vmd_npc/built/(.+)$') if name and name:sub(-#tail)==tail then ids[name:sub(1,#name-#tail)]=true end end
   return ids end,
  NormalizeTravelSettings=function() return 100,100,0 end,BuiltTravel=function() return false end,BuiltPoseCuts=function() return {} end,
  NoteBuiltHeader=noop,ForgetBuiltHeader=noop,BuiltLoaders={},ReadBuilt=noop,LoadBuiltFrames=function() return true end,MotionPath=function() return nil end,ListMotions=function() return {} end}
 do -- how long a piece of spread work may go on, as sh_core.lua has it
  local text=assert(io.open(folder..'/sh_core.lua','rb')):read('*a'):gsub('\r\n','\n') local from=assert(text:find('do\n    local tick, rest, ended = ',1,true)) local to=select(2,assert(text:find('function MMDVMDNPC.WorkDone() ended = SysTime() end\nend\n',from,true)))
  assert(loadstring(text:sub(from,to),'sh_core work'))()
 end
 do -- a built frame in memory, as sh_core.lua has it
  local text=assert(io.open(folder..'/sh_core.lua','rb')):read('*a') local from=assert(text:find('MMDVMDNPC.FrameBone = 7',1,true)) local to=assert(text:find('local pelvisCache',from,true))
  assert(loadstring(text:sub(from,to-1),'sh_core frames'))()
 end
 -- The feet on the ground (ADR 0463): these entities have no bone matrices, so their dances keep the constant height
 -- (mmd_ground_harness.lua poses a whole body).
 dofile(folder..'/sh_ground.lua')
 dofile(source)
end
fresh()
local M=function() return MMDVMDNPC end

local victim=entity('player') local attacker=entity('player') local admin=entity('player',{admin=true})
local npc=entity('npc') local npc2=entity('npc')
local RPE='sv_rpe_living_body_enable'

if scenario=='select' then
 -- Another player is refused, yourself and (for an admin) another player are accepted.
 local ok,why=M().SelectTargetForPlayer(attacker,victim)
 check(not ok and tostring(why):find('only admins',1,true) and M().DebugTargets[attacker]==nil,'a player selected another player')
 check(M().SelectTargetForPlayer(attacker,attacker) and M().DebugTargets[attacker]==attacker,'a player could not select themself')
 check(M().SelectTargetForPlayer(admin,victim) and M().DebugTargets[admin]==victim,'an admin could not select another player')
 check(M().SelectTargetForPlayer(attacker,npc) and M().DebugTargets[attacker]==npc,'an NPC could not be selected')
 -- The menu's "select myself" message names the sender only.
 M().DebugTargets[attacker]=nil receive('mmdvmd_select_target',attacker,victim)
 check(M().DebugTargets[attacker]==nil,'the select message picked another player')
 receive('mmdvmd_select_target',attacker,attacker) check(M().DebugTargets[attacker]==attacker,'the select message did not pick the sender')
 -- The debug window: not on another player.
 local opened=sentCount('mmdvmd_debug_open')
 check(not M().OpenDebugForPlayer(attacker,victim,'m',-1) and sentCount('mmdvmd_debug_open')==opened,'the debug window opened on another player')
 check(M().OpenDebugForPlayer(attacker,attacker,'m',-1) and sentCount('mmdvmd_debug_open')==opened+1,'the debug window did not open on the player themself')
elseif scenario=='play' then
 -- A selection made while an admin (or forged) is checked again where the dance starts, with
 -- the victim's dance built (otherwise the request would only ask for a build).
 disk[M().BuiltPath('m',victim:GetModel())]=util.TableToJSON({format='built-test',model=victim:GetModel(),frame_start=0,frame_end=1,fps=30,frames={{frame=0,bones={},flexes={}}}})
 M().DebugTargets[attacker]=victim
 receive('mmdvmd_play_request',attacker,'m')
 check(not victim:GetNoDraw() and M().SelfPlaybackMovementLocks[victim]==nil and next(M().Playbacks)==nil,'a dance hid or locked another player')
 -- Debug poses and builds: refused as well.
 receive('mmdvmd_debug_apply',attacker,victim,0,0)
 local ok=M().BeginBuildForPlayer(attacker,'unbuilt',{},nil)
 check(not ok and M().BuildJobs[attacker]==nil,'a build started on another player')
elseif scenario=='reset' then
 -- An admin tool froze and hid the player: Force Reset and death leave that alone.
 victim:Freeze(true) victim:SetNoDraw(true)
 M().ForceResetSelfPlaybackForPlayer(victim)
 check(victim:IsFrozen() and victim:GetNoDraw(),'Force Reset unfroze or showed a player the add-on never froze or hid')
 hooks.PlayerDeath.MMDVMDNPCSelfProxyDeathCleanup(victim)
 check(victim:IsFrozen() and victim:GetNoDraw(),'a death unfroze or showed a player the add-on never froze or hid')
 -- What the add-on hid it shows again.
 local other=entity('player') M().SelfPlaybackVisuals[other]={playerNoDraw=false,weapons={}} other:SetNoDraw(true)
 M().ForceResetSelfPlaybackForPlayer(other) check(not other:GetNoDraw(),'Force Reset kept the add-on own hiding')
elseif scenario=='stop_all' or scenario=='disconnect' then
 local stopped={}
 M().StopPlayback=function(ent) stopped[#stopped+1]=ent M().Playbacks[ent]=nil end
 M().Playbacks[npc]={ply=attacker,initiator=attacker} M().Playbacks[npc2]={ply=victim,initiator=victim}
 if scenario=='stop_all' then
  M().StopAllPlaybacksForPlayer(attacker)
  check(#stopped==1 and stopped[1]==npc and M().Playbacks[npc2]~=nil,'stop all stopped another player\'s dance')
  M().StopAllPlaybacksForPlayer(admin)
  check(#stopped==2 and stopped[2]==npc2,'an admin\'s stop all left a dance')
 else
  hooks.PlayerDisconnected.MMDVMDNPCDebugTargetCleanup(attacker)
  check(#stopped==1 and stopped[1]==npc and M().Playbacks[npc2]~=nil,'a leaver\'s dance kept playing, or another one stopped')
 end
elseif scenario=='debug_rate' then
 -- Three requests at once: one frame now, the latest one when the interval ends.
 for _,id in ipairs({'m1','m2','m3'}) do receive('mmdvmd_debug_request',attacker,id,-1) end
 check(#loads==1 and loads[1]=='m1','debug requests were not paced: '..table.concat(loads,','))
 tick(0.05) check(#loads==1,'the paced request came early')
 tick(0.06) check(#loads==2 and loads[2]=='m3','the latest debug request was not answered: '..table.concat(loads,','))
 receive('mmdvmd_debug_request',attacker,'m4',-1) check(#loads==2,'a request inside the interval was answered at once')
 tick(0.2) check(#loads==3 and loads[3]=='m4','the next request was lost')
elseif scenario=='cvar_shutdown' or scenario=='cvar_crash' or scenario=='cvar_lua' then
 cvar(RPE,'1',scenario=='cvar_lua')
 local record=M().CVarRestorePath
 -- A dance turns the RPE body off and keeps the original in data/.
 M().Playbacks[npc]={ply=attacker} M().UpdateRPEBodySuppression() tick()
 check(cvars[RPE].value=='0','the dance did not turn the RPE body off')
 check(type(disk[record])=='string' and util.JSONToTable(disk[record])[RPE]=='1','the original was not recorded: '..tostring(disk[record]))
 if scenario~='cvar_crash' then
  -- The map changes mid-dance: ShutDown puts the original back (a Lua cvar at once).
  issued={} hooks.ShutDown.MMDVMDNPCRestoreCVars()
  if scenario=='cvar_lua' then check(cvars[RPE].value=='1' and #issued==0,'ShutDown did not set a Lua cvar at once') end
  tick() check(cvars[RPE].value=='1','ShutDown did not restore the cvar')
 end
 -- The next map: a new Lua state; the record is still there.
 fresh() check(disk[record]~=nil,'the record went before the next start checked it')
 if scenario=='cvar_crash' then
  check(cvars[RPE].value=='0','the crash test lost its 0')
  -- A dance before InitPostEntity takes the recorded original, not the 0 left behind.
  M().Playbacks[npc]={ply=attacker} M().UpdateRPEBodySuppression() tick()
  M().Playbacks[npc]=nil M().UpdateRPEBodySuppression() tick() tick()
  check(cvars[RPE].value=='1','the 0 an earlier session left was taken for the original')
  check(disk[record]==nil,'the record outlived the restore')
  -- And with nothing playing, InitPostEntity restores what an earlier session left.
  cvar(RPE,'0') disk[record]=util.TableToJSON({[RPE]='1'})
  fresh() hooks.InitPostEntity.MMDVMDNPCRestoreCVars() tick() tick()
  check(cvars[RPE].value=='1' and disk[record]==nil,'the next start did not restore the cvar an earlier session left off')
  -- The record names only the add-ons' cvars: anything else in it is never run.
  disk[record]=util.TableToJSON({['sv_cheats']='1',[RPE]='0; quit'}) issued={}
  fresh() hooks.InitPostEntity.MMDVMDNPCRestoreCVars() tick() tick()
  check(#issued==0,'the record ran something: '..table.concat(issued,' | '))
 else
  hooks.InitPostEntity.MMDVMDNPCRestoreCVars() tick() tick()
  check(cvars[RPE].value=='1' and disk[record]==nil,'the next start did not finish the restore')
 end
elseif scenario=='cvar_admin' then
 cvar(RPE,'1')
 -- An admin turns the RPE body on during the dance: its end keeps that.
 M().Playbacks[npc]={ply=attacker} M().UpdateRPEBodySuppression() tick()
 cvars[RPE].value='2' issued={}
 M().Playbacks[npc]=nil M().UpdateRPEBodySuppression() tick() tick()
 check(cvars[RPE].value=='2' and #issued==0,'the dance\'s end overwrote an admin\'s change: '..table.concat(issued,' | '))
 -- A dance that ends in the frame it began (our 0 not applied yet) still puts the original back.
 M().Playbacks[npc]={ply=attacker} M().UpdateRPEBodySuppression()
 M().Playbacks[npc]=nil M().UpdateRPEBodySuppression() tick() tick()
 check(cvars[RPE].value=='2','a dance that ended in its first frame left the cvar off: '..cvars[RPE].value)
elseif scenario=='cvar_owned' then
 -- A dancer whose life is the Model Hotloader's own (mmdhl.life, ADR 0531) needs nothing switched off for the others.
 cvar(RPE,'1') cvar('sv_rpe_eye_track_enable','1') cvar('skirt_vrd_auto_apply_all','1')
 local ours,both=true,entity('npc') local before=mmdhl mmdhl={life={Owns=function(e) return ours and e==npc end}}
 M().Playbacks[npc]={ply=attacker} M().UpdateRPEBodySuppression() tick()
 check(cvars[RPE].value=='1','the RPE body went off for a character it leaves alone')
 M().Playbacks[both]={ply=attacker} M().UpdateRPEBodySuppression() tick()
 check(cvars[RPE].value=='0','another dancer beside it did not turn the RPE body off')
 M().Playbacks[both]=nil M().UpdateRPEBodySuppression() tick() tick()
 check(cvars[RPE].value=='1','it did not come back')
 -- The layer is switched off in the middle of the dance.
 ours=false for _,f in pairs(hooks.MMDHLLifeOwns or {}) do f(npc,false) end tick() tick()
 check(cvars[RPE].value=='0','a dancer the layer let go of kept the RPE body on')
 M().Playbacks[npc]=nil M().UpdateRPEBodySuppression() tick() tick() check(cvars[RPE].value=='1')
 -- Its build still turns the skirts' add-on off, and nothing of the RPE's.
 ours=true local names=M().Guard.suppressed_cvars(npc,{'sv_rpe_living_body_enable','skirt_vrd_auto_apply_all'}) check(#names==1 and names[1]=='skirt_vrd_auto_apply_all','a build switches off '..table.concat(names,' '))
 check(#M().Guard.suppressed_cvars(both,{'sv_rpe_living_body_enable','skirt_vrd_auto_apply_all'})==2)
 mmdhl=before
elseif scenario=='built_budget' then
 -- Decoded built animations stay within the byte budget; ones playing are never dropped.
 local function built(ent) local path=M().BuiltPath('m',ent:GetModel())
  disk[path]=util.TableToJSON({format='built-test',model=ent:GetModel(),frame_start=0,frame_end=1,fps=30,frames={{frame=0,bones={},flexes={}}}}) return path end
 local a,b,c=entity('npc'),entity('npc'),entity('npc') local pa,pb,pc=built(a),built(b),built(c)
 M().StopPlayback=function(ent) M().Playbacks[ent]=nil end
 M().Guard.BuiltCacheMaxBytes=#disk[pa]*2+10
 local function play(ent) M().DebugTargets[attacker]=ent receive('mmdvmd_play_request',attacker,'m') check(M().Playbacks[ent]~=nil,'the dance did not start') end
 play(a) M().Playbacks[a]=nil play(b) M().Playbacks[b]=nil play(c) M().Playbacks[c]=nil
 check(M().BuiltCache[pa]==nil and M().BuiltCache[pb]~=nil and M().BuiltCache[pc]~=nil,'the oldest idle built animation was kept past the budget')
 M().BuiltCache={} M().BuiltCacheOrder={} M().BuiltCacheBytes={}
 M().Guard.BuiltCacheMaxBytes=#disk[pa]+10
 play(a) play(b) M().Playbacks[b]=nil play(c)
 check(M().BuiltCache[pa]~=nil and M().BuiltCache[pb]==nil and M().BuiltCache[pc]~=nil,'a playing built animation was dropped, or an idle one kept')
elseif scenario=='build_limits' then
 M().DebugTargets[attacker]=npc
 -- The built files one player may add while the map runs.
 M().Guard.MaxBuiltFilesPerPlayer=1 M().BuiltFilesBy['7656'..attacker.index]=1
 local ok,why=M().BeginBuildForPlayer(attacker,'m',{},nil)
 check(not ok and tostring(why):find('build limit',1,true) and M().BuildJobs[attacker]==nil,'a player built past the file limit: '..tostring(why))
 -- Builds waiting behind a running one.
 M().BuiltFilesBy={} M().Guard.MaxQueuedBuilds=1
 M().BuildJobs[attacker]={id=99,path='running'} M().BuildQueues[attacker]={{path='waiting'}}
 ok,why=M().BeginBuildForPlayer(attacker,'m',{},nil)
 check(not ok and #M().BuildQueues[attacker]==1,'a player queued past the queue limit: '..tostring(why))
 -- A build whose JSON would pass the byte budget stops.
 M().BuildQueues[attacker]=nil
 M().BuildJobs[attacker]={id=7,ply=attacker,ent=npc,sentPlan=true,currentFrame=0,nextRequestFrame=4,startFrame=0,endFrame=100,
  motion={boneTracks={},flexTracks={}},frames={},bones={},flexes={},jsonBytes=M().Guard.MaxBuildJsonBytes-10,inflight={}}
 receive('mmdvmd_build_frame_result',attacker,7,0,1,0,0,true)
 check(M().BuildJobs[attacker]==nil,'a build went past its byte budget')
 -- Admins are not limited.
 M().Guard.MaxBuiltFilesPerPlayer=0 M().BuildJobs[admin]={id=98,path='running'} M().BuildQueues[admin]={{path='waiting'}}
 M().DebugTargets[admin]=npc ok=M().BeginBuildForPlayer(admin,'m',{},nil)
 check(ok and #M().BuildQueues[admin]==2,'an admin was limited')
elseif scenario=='keep_flexes' then
 -- The user's request of 2026-11-14: flexes the motion does not drive keep their weights.
 local face=entity('npc')
 local function set_face() face.flexes={[0]=0.5,[1]=0.7,[2]=0.3,[3]=0} end
 -- A two-second dance driving flex 1 only: 0 at its first frame, 1 from its second.
 local frames={} for f=0,60 do frames[#frames+1]={frame=f,bones={},flexes={{1,f==0 and 0 or 1}}} end
 disk[M().BuiltPath('m',face:GetModel())]=util.TableToJSON({format='built-test',model=face:GetModel(),frame_start=0,frame_end=60,fps=30,
  flexes={{id=1,name='blink'}},frames=frames})
 local function dance(ply) M().DebugTargets[ply]=face receive('mmdvmd_play_request',ply,'m') check(M().Playbacks[face]~=nil,'the dance did not start') end
 local function think(seconds) tick(seconds) hooks.Think.MMDVMDNPCBuiltPlaybackThink() end
 -- Off (the default): a selection, and a dance's start, zero every flex, as before.
 set_face() check(M().SelectTargetForPlayer(attacker,face),'the NPC was not selected')
 check(face.flexes[0]==0 and face.flexes[1]==0 and face.flexes[2]==0,'a selection kept flexes with the option off')
 set_face() dance(attacker)
 check(face.flexes[0]==0 and face.flexes[2]==0,'a dance kept flexes with the option off')
 M().StopPlayback(face,true) check(face.flexes[1]==0,'the stop left a flex with the option off')
 -- On: the selection leaves the face; the dance drives flex 1 only and gives it back at the stop.
 attacker.info={mmd_vmd_npc_keep_flexes=1}
 set_face() M().SelectTargetForPlayer(attacker,face)
 check(face.flexes[0]==0.5 and face.flexes[1]==0.7 and face.flexes[2]==0.3,'a selection changed the face with keep on')
 dance(attacker)
 check(face.flexes[0]==0.5 and face.flexes[2]==0.3 and face.flexes[1]==0.7,'the dance start changed flexes with keep on')
 think(2.2) think(0.1)
 check(face.flexes[1]==1,'the dance did not drive its flex: '..tostring(face.flexes[1]))
 check(face.flexes[0]==0.5 and face.flexes[2]==0.3,'the dance touched flexes it does not drive')
 M().StopPlayback(face,true)
 check(face.flexes[1]==0.7 and face.flexes[0]==0.5 and face.flexes[2]==0.3,'the stop did not give the driven flex back, or zeroed the others')
 -- The debug window: what it previews goes back when it closes; the rest of the face stays.
 M().DebugTargets[attacker]=face
 receive('mmdvmd_debug_apply',attacker,face,0,1,2,0.9)
 check(face.flexes[2]==0.9 and face.flexes[0]==0.5,'the debug preview did not apply, or zeroed the face')
 receive('mmdvmd_debug_close',attacker)
 check(face.flexes[2]==0.3 and face.flexes[0]==0.5,'the debug window did not put the face back: '..tostring(face.flexes[2]))
elseif scenario=='ragdoll_collision' then
 -- The user's request of 2026-11-14: a dancing NPC collides through its ragdoll's bodies, on by default.
 local dancer=entity('npc')
 disk[M().BuiltPath('m',dancer:GetModel())]=util.TableToJSON({format='built-test',model=dancer:GetModel(),frame_start=0,frame_end=1,fps=30,
  frames={{frame=0,bones={},flexes={}},{frame=1,bones={},flexes={}}}})
 local function dance(ply,ent) M().DebugTargets[ply]=ent receive('mmdvmd_play_request',ply,'m') check(M().Playbacks[ent]~=nil,'the dance did not start') end
 dance(attacker,dancer)
 local state=M().Playbacks[dancer]
 check(state.collision~=nil,'no ragdoll collision by default')
 local bodies=colliders_of(dancer)
 check(#bodies==18,'not the ragdoll\'s 18 bodies: '..#bodies)
 for _,c in ipairs(bodies) do
  check(c.shadow==true and #c.hulls==1,'a collider is not a shadow of its body\'s shape')
  check(c.MMDHLSceneExcluded==true and c.PhysgunDisabled==true,'a collider is left in the hair and clothing physics, or grabbable')
 end
 check(#(rawget(dancer,'deletes') or {})==18,'the colliders would outlive their NPC')
 check(dancer.group==COLLISION_GROUP_DEBRIS and dancer.phys.collides==false,'the box still collides')
 hooks.Think.MMDVMDNPCBuiltPlaybackThink()
 for _,c in ipairs(bodies) do check(c.phys.updates==1,'a collider did not follow its bone this tick') end
 -- The user's request of 2026-11-16: each body is a shadow the physics may push back, without gravity, weighing its
 -- ragdoll body (2 + its index here) times the player's push strength (100 percent by default); a change reaches a
 -- running dance within half a second; 0 is the lightest body VPhysics has and the strength stops at 500 percent.
 -- Bodies collide with neither each other nor the map; every other pair is the engine's.
 for i,c in ipairs(bodies) do
  check(c.shadowMove==true and c.shadowRotate==true and c.phys.gravity==false and c.customCheck==true,
   'a body is not a shadow the physics may push, without gravity, with its own collision rule')
  check(c.phys.mass==2+(i-1),'a body does not weigh its ragdoll body: '..tostring(c.phys.mass))
 end
 local function push(percent,expect,what)
  attacker.info={mmd_vmd_npc_ragdoll_push=percent}
  tick(0.6) hooks.Think.MMDVMDNPCBuiltPlaybackThink()
  for i,c in ipairs(bodies) do check(math.abs(c.phys.mass-expect(2+(i-1)))<1e-9,what..': '..tostring(c.phys.mass)) end
 end
 push(50,function(m) return m*0.5 end,'the push strength did not reach a running dance')
 push(0,function() return 0.1 end,'push strength 0 is not the lightest body')
 push(9000,function(m) return m*5 end,'the push strength is not capped at 500 percent')
 attacker.info={}
 local world=entity('worldspawn')
 local rule=hooks.ShouldCollide.MMDVMDNPCBodies
 check(rule(bodies[1],bodies[2])==false,'two bodies collide')
 check(rule(bodies[1],world)==false and rule(world,bodies[1])==false,'a body collides with the map')
 check(rule(bodies[1],attacker)==nil and rule(attacker,world)==nil and rule(dancer,attacker)==nil,
  'a pair without two bodies or a body and the map is not left to the engine')
 M().StopPlayback(dancer,true)
 check(#colliders_of(dancer)==0 and dancer.group==COLLISION_GROUP_NONE and dancer.phys.collides==true,'the stop did not give the box back')
 -- Turned off in the tool: the box, as before.
 attacker.info={mmd_vmd_npc_ragdoll_collision=0}
 dance(attacker,dancer)
 check(M().Playbacks[dancer].collision==nil and #colliders_of(dancer)==0 and dancer.group==COLLISION_GROUP_NONE,'collision bodies with the option off')
 M().StopPlayback(dancer,true)
 attacker.info={}
 -- More ragdoll bodies than 18 (hair): only the ones on main bones.
 local capedModel='models/caped.mdl'
 disk[M().BuiltPath('m',capedModel)]=util.TableToJSON({format='built-test',model=capedModel,frame_start=0,frame_end=1,fps=30,
  frames={{frame=0,bones={},flexes={}},{frame=1,bones={},flexes={}}}})
 local cape=entity('npc',{model=capedModel})
 dance(attacker,cape)
 check(#colliders_of(cape)==3,'the main bodies were not picked: '..#colliders_of(cape))
 -- The dancer removed mid-dance: its state and colliders go with it.
 cape.valid=false hooks.Think.MMDVMDNPCBuiltPlaybackThink()
 check(M().Playbacks[cape]==nil,'a removed dancer kept its state')
 -- A model without a ragdoll: the box, as before.
 util_IsValidRagdoll=function() return false end
 local plain=entity('npc',{model='models/plain.mdl'})
 disk[M().BuiltPath('m','models/plain.mdl')]=disk[M().BuiltPath('m',capedModel)]:gsub('caped','plain')
 dance(attacker,plain)
 check(M().Playbacks[plain].collision==nil and plain.group==nil,'a model without a ragdoll lost its box')
elseif scenario=='dancer_gone_music' then
 -- The user's report of 2026-11-16: a dancing NPC that dies or is removed takes its music with it (the song played on
 -- muted, and an NPC spawned later at the same index brought it back).
 local dancer=entity('npc')
 disk[M().BuiltPath('m',dancer:GetModel())]=util.TableToJSON({format='built-test',model=dancer:GetModel(),frame_start=0,frame_end=1,fps=30,
  frames={{frame=0,bones={},flexes={}},{frame=1,bones={},flexes={}}}})
 M().DebugTargets[attacker]=dancer receive('mmdvmd_play_request',attacker,'m')
 local state=M().Playbacks[dancer]
 check(state~=nil,'the dance did not start')
 hooks.Think.MMDVMDNPCBuiltPlaybackThink()
 -- Its music is playing (the test motion has none, so the state is set as a started song leaves it).
 state.audioStarted,state.audioToken=true,4242
 local stops=sentCount('mmdvmd_audio_stop')
 dancer.valid=false hooks.Think.MMDVMDNPCBuiltPlaybackThink()
 check(M().Playbacks[dancer]==nil,'a removed dancer kept its state')
 check(sentCount('mmdvmd_audio_stop')==stops+1,'a removed dancer\'s music was not stopped')
elseif scenario=='end_hold' then
 -- The user's request of 2026-11-16: a dance that ends keeps its last pose for EndHoldSeconds (3), then the NPC
 -- returns to the reference pose; a pause during the hold lengthens it by the pause; a looping dance never ends.
 check(M().EndHoldSeconds==3,'the hold is not three seconds')
 local dancer=entity('npc')
 disk[M().BuiltPath('m',dancer:GetModel())]=util.TableToJSON({format='built-test',model=dancer:GetModel(),frame_start=0,frame_end=1,fps=30,
  frames={{frame=0,bones={},flexes={}},{frame=1,bones={},flexes={}}}})
 local function dance(loop)
  M().DebugTargets[attacker]=dancer
  M().StartPlaybackForPlayer(attacker,'m',{},{startDelay=2,loopPlayback=loop==true})
  local state=M().Playbacks[dancer]
  check(state~=nil,'the dance did not start')
  return state,state.started+1/30
 end
 local function at(t) tick(t-clock) hooks.Think.MMDVMDNPCBuiltPlaybackThink() end
 local state,ends=dance()
 at(ends+0.05)
 check(M().Playbacks[dancer]==state and state.endHoldUntil~=nil,'the dance stopped at its last frame')
 at(ends+2.9)
 check(M().Playbacks[dancer]==state,'the hold ended before three seconds')
 at(ends+3.1)
 check(M().Playbacks[dancer]==nil,'the dancer did not return to the reference pose after the hold')
 state,ends=dance()
 at(ends+0.05)
 at(ends+1) M().TogglePlaybackPauseForPlayer(attacker,dancer)
 check(state.paused==true,'the hold did not pause')
 at(ends+6)
 check(M().Playbacks[dancer]==state,'a paused hold ended')
 M().TogglePlaybackPauseForPlayer(attacker,dancer)
 at(ends+8)
 check(M().Playbacks[dancer]==state,'the hold did not take the five-second pause into account')
 at(ends+8.1)
 check(M().Playbacks[dancer]==nil,'the hold did not end after the pause')
 state,ends=dance(true)
 at(ends+5)
 check(M().Playbacks[dancer]==state and state.endHoldUntil==nil,'a looping dance held or stopped')
 M().StopPlayback(dancer,true)
elseif scenario=='built_flags' then
 -- A selection asks for the built flags alone: one listing of the built folder, the target's motions.
 local npcModel=npc:GetModel()
 disk[M().BuiltPath('a',npcModel)]='{}' disk[M().BuiltPath('c',npcModel)]='{}' disk[M().BuiltPath('b','models/other.mdl')]='{}'
 M().DebugTargets[attacker]=npc
 local strings={}
 net.WriteString=function(s) strings[#strings+1]=s end
 local before=sentCount('mmdvmd_built_flags')
 receive('mmdvmd_built_flags_request',attacker,false,false,false,false)
 check(sentCount('mmdvmd_built_flags')==before+1,'no built flags sent')
 check(strings[1]==npcModel and strings[2]=='a' and strings[3]=='c' and strings[4]==nil,'wrong flags: '..table.concat(strings,','))
 -- A burst is answered once now and once with the latest options a quarter second later.
 receive('mmdvmd_built_flags_request',attacker,false,false,false,false)
 receive('mmdvmd_built_flags_request',attacker,false,false,false,false)
 check(sentCount('mmdvmd_built_flags')==before+1,'a burst was not paced')
 tick(0.3)
 check(sentCount('mmdvmd_built_flags')==before+2,'the paced request was lost')
 -- No selected actor: no motion is built for it.
 M().DebugTargets[attacker]=nil strings={} tick(0.3)
 receive('mmdvmd_built_flags_request',attacker,false,false,false,false)
 check(strings[1]=='' and strings[2]==nil,'flags without a selected actor')
elseif scenario=='build_model' then
 -- ADR 0259: an imported character's carriers share their builds under a build model (sv_skeletons.lua, its own
 -- harness); here what sv_commands does with it. Carriers b and c resize carrier a.
 local a,b,c='models/mmd/aaaaaaaaaaaaaaaa/lycia.mdl','models/mmd/bbbbbbbbbbbbbbbb/lycia.mdl','models/mmd/cccccccccccccccc/lycia.mdl'
 local share={[a]=a,[b]=a,[c]=a}
 local noted={}
 M().BuildModelKey=function(m) return share[m] or m end
 M().SameBuildModel=function(x,y) return M().BuildModelKey(x)==M().BuildModelKey(y) end
 M().BuildModelMembers=function(key) if key==a then return {a,b,c} end return {key} end
 M().NoteBuildModel=function(m) noted[#noted+1]=m end
 M().SafeModelName=function(m) return (m:gsub('%W','_')) end
 local namedPath=M().BuiltPath
 M().BuiltPath=function(id,model) return namedPath(id,M().BuildModelKey(model)) end
 -- A build solved on carrier b is written under a's name, names a and the carrier it was made on, and keeps a.
 local dancer=entity('npc',{model=b})
 M().BuildJobs[attacker]={id=21,ply=attacker,ent=dancer,motionID='m',model=b,options={},sentPlan=true,currentFrame=0,nextRequestFrame=1,
  startFrame=0,endFrame=0,motion={boneTracks={},flexTracks={}},frames={},bones={},flexes={},inflight={{first=0,count=1}}}
 receive('mmdvmd_build_frame_result',attacker,21,0,1,0,0,true)
 local path=M().BuiltPath('m',a)
 check(M().BuildJobs[attacker]==nil and disk[path]~=nil,'the build was not written under the build model\'s name')
 local saved=util.JSONToTable(disk[path])
 check(saved.model==a and saved.built_on==b,'the built file does not name its build model and carrier: '..tostring(saved.model)..' '..tostring(saved.built_on))
 check(noted[1]==b,'the build did not keep its build model')
 -- Carrier c dances it; a model outside the group does not take a file that names a.
 local other=entity('npc',{model=c})
 M().DebugTargets[attacker]=other receive('mmdvmd_play_request',attacker,'m')
 check(M().Playbacks[other]~=nil,'another carrier of the skeleton did not dance the build')
 M().StopPlayback(other,true)
 local stranger=entity('npc',{model='models/mmd/dddddddddddddddd/topaz.mdl'})
 disk[M().BuiltPath('m',stranger:GetModel())]=disk[path]
 M().DebugTargets[attacker]=stranger receive('mmdvmd_play_request',attacker,'m')
 check(M().Playbacks[stranger]==nil,'a model outside the group danced a build naming a')
 -- An expression mapping changed through carrier c removes the shared builds, and every carrier's client replica.
 local builtName=path:match('[^/]+$')
 file.Find=function(pattern) if pattern:find(M().SafeModelName(a),1,true) then return {builtName},{} end return {},{} end
 M().BuiltHeader=function(p) local t=disk[p] and util.JSONToTable(disk[p]) return t and {motion_id=t.motion_id,model=t.model} end
 M().ClearFlexOverrideForModel=function() return true end
 local invalidations=sentCount('mmdvmd_client_built_invalidate')
 local strings={} net.WriteString=function(s) strings[#strings+1]=s end
 M().DebugTargets[admin]=other
 receive('mmdvmd_flex_override_clear',admin,other,'m','まばたき','blink')
 check(disk[path]==nil,'the shared build stayed after its mapping changed')
 check(sentCount('mmdvmd_client_built_invalidate')==invalidations+3,'not one replica message per carrier: '..(sentCount('mmdvmd_client_built_invalidate')-invalidations))
 check(table.concat(strings,','):find(a..','..b..','..c,1,true)~=nil,'the replica messages do not name the three carriers: '..table.concat(strings,','))
 -- Clearing a motion for carrier b removes the build a holds.
 disk[path]=util.TableToJSON({format='built-test',model=a,motion_id='m',frame_start=0,frame_end=0,fps=30,frames={}})
 M().DebugTargets[admin]=dancer
 check(M().ClearBuiltForPlayer(admin,'m','model') and disk[path]==nil,'clearing through another carrier left the shared build')
elseif scenario=='details_walk' then
 -- The details walk reads each motion's metadata once from the index and lists the built folder once
 -- (it tested every motion's files several times and every built file once: the user's report).
 local ids={} for i=1,50 do ids[i]='motion'..i end
 local cached,derived,existsCalls=0,0,0
 M().ListMotions=function() return ids end
 M().CachedMotionMetadata=function(id) cached=cached+1 return {id=id,displayName=id,fps=30,frameStart=0,frameEnd=10,frameCount=11,duration=0.3} end
 M().MotionMetadata=function() derived=derived+1 return nil end
 M().HasMotionMetadataCached=function() error('HasMotionMetadataCached is not needed') end
 local exists=file.Exists file.Exists=function(...) existsCalls=existsCalls+1 return exists(...) end
 M().DebugTargets[attacker]=npc
 listings=0
 receive('mmdvmd_motion_details_request',attacker,false,false,false,false)
 file.Exists=exists
 check(cached==50 and derived==0,'the walk did not use the cached metadata: '..cached..'/'..derived)
 check(listings==1 and existsCalls==0,'the walk tested files: '..listings..' listings, '..existsCalls..' tests')
 check(sentCount('mmdvmd_motion_details_response')>=1,'no details sent')
elseif scenario=='play_from_frame' then
 -- ADR 0435: the debug window's Play from frame. The epoch moves back by the frames skipped, so the countdown ends on
 -- that frame; the music and the camera take the same epoch; a request without the frame starts at the first frame.
 local dancer=entity('npc')
 local frames={} for f=0,300 do frames[#frames+1]={frame=f,bones={},flexes={}} end
 disk[M().BuiltPath('m',dancer:GetModel())]=util.TableToJSON({format='built-test',model=dancer:GetModel(),frame_start=0,frame_end=300,fps=30,frames=frames})
 M().DebugTargets[attacker]=dancer
 -- As the window sends it: the motion, the options, the settings, the travel settings, then the frame.
 local function request(frame)
  local values={'m',false,false,false,false, 2,'off',20,0.1,0.5,0.5,true,1,16,120,false, 100,100,0}
  if frame then values[#values+1]=frame end
  net.BytesLeft=function() return #reads*4 end
  receive('mmdvmd_play_request',attacker,unpack(values))
  net.BytesLeft=function() return 0 end
  return M().Playbacks[dancer]
 end
 local state=request(150)
 check(state~=nil,'the dance did not start')
 check(math.abs(state.delayUntil-(clock+2))<1e-9,'the countdown is not the start delay: '..tostring(state.delayUntil-clock))
 check(math.abs((state.delayUntil-state.started)-5)<1e-9,'the epoch did not move back by frame 150 at 30 fps: '..tostring(state.delayUntil-state.started))
 -- A frame past the last is the last.
 M().StopPlayback(dancer,true)
 state=request(9999)
 check(math.abs((state.delayUntil-state.started)-10)<1e-9,'a frame past the end was not the last frame')
 -- Without the frame: the first frame, as before.
 M().StopPlayback(dancer,true)
 state=request(nil)
 check(math.abs(state.delayUntil-state.started)<1e-9,'a request without a frame did not start at the first frame')
elseif scenario=='audio_messages' then
 -- ADR 0433 and 0434: a dance's music start names its motion and carries its epoch at full precision, also for a dance
 -- without music of its own (a player may have chosen theirs); a pause carries the epoch, a resume the epoch moved on.
 local dancer=entity('npc')
 local frames={} for f=0,60 do frames[#frames+1]={frame=f,bones={},flexes={}} end
 disk[M().BuiltPath('m',dancer:GetModel())]=util.TableToJSON({format='built-test',model=dancer:GetModel(),frame_start=0,frame_end=60,fps=30,frames=frames})
 local log,current={},nil
 net.Start=function(name) sent[#sent+1]=name current={name=name} log[#log+1]=current end
 for _,w in ipairs({'WriteString','WriteFloat','WriteDouble','WriteUInt','WriteBool'}) do net[w]=function(v) current[#current+1]=v end end
 local function last(name) local found for _,m in ipairs(log) do if m.name==name then found=m end end return found end
 M().DebugTargets[attacker]=dancer
 M().StartPlaybackForPlayer(attacker,'m',{},{startDelay=2})
 local state=M().Playbacks[dancer]
 tick(2.05) hooks.Think.MMDVMDNPCBuiltPlaybackThink()
 local start=last('mmdvmd_audio_start')
 check(start~=nil,'no music start for a dance without music of its own')
 check(start[2]=='','a sound path for a dance without music')
 check(start[7]=='m','the start does not name its motion: '..tostring(start[7]))
 check(start[8]==state.started,'the start does not carry the epoch at full precision')
 M().TogglePlaybackPauseForPlayer(attacker,dancer)
 local pause=last('mmdvmd_audio_pause')
 check(pause and pause[2]==true and pause[3]==state.started,'the pause does not carry the epoch')
 local before=state.started
 tick(5)
 M().TogglePlaybackPauseForPlayer(attacker,dancer)
 pause=last('mmdvmd_audio_pause')
 check(pause[2]==false and math.abs(pause[3]-(before+5))<1e-9,'the resume does not carry the epoch moved on by the pause')
 -- Music turned off for the dance: no start.
 M().StopPlayback(dancer,true)
 local starts=sentCount('mmdvmd_audio_start')
 M().StartPlaybackForPlayer(attacker,'m',{},{startDelay=2,musicEnabled=false})
 tick(2.05) hooks.Think.MMDVMDNPCBuiltPlaybackThink()
 check(sentCount('mmdvmd_audio_start')==starts,'a dance with its music off started music')
elseif scenario=='debug_apply_dancing' then
 -- ADR 0435: a preview frame still on its way does not reset a dancing actor's pose.
 local dancer=entity('npc')
 disk[M().BuiltPath('m',dancer:GetModel())]=util.TableToJSON({format='built-test',model=dancer:GetModel(),frame_start=0,frame_end=1,fps=30,
  frames={{frame=0,bones={},flexes={}},{frame=1,bones={},flexes={}}}})
 M().DebugTargets[attacker]=dancer
 M().StartPlaybackForPlayer(attacker,'m',{},{startDelay=2})
 check(M().Playbacks[dancer]~=nil,'the dance did not start')
 local poses=0
 dancer.ManipulateBoneAngles=function() poses=poses+1 end
 receive('mmdvmd_debug_apply',attacker,dancer,1,0,Angle(1,2,3),0,0,0,0)
 check(poses==0,'a preview frame posed a dancing actor')
 M().StopPlayback(dancer,true)
 poses=0
 receive('mmdvmd_debug_apply',attacker,dancer,1,0,Angle(1,2,3),0,0,0,0)
 check(poses>0,'a preview frame did not pose the actor once its dance stopped')
elseif scenario=='built_in_slices' then
 -- The first dance of a session reads its built file while it counts down: the same frames as read in one piece, the
 -- same start, and all of them there when they are needed.
 local LoadMotionForPlayback=M().LoadMotionForPlayback M().MotionRoot='mmd_vmd_npc/motions' M().MotionRealms={} dofile(folder..'/sv_cache.lua') M().LoadMotionForPlayback=LoadMotionForPlayback M().NoteBuiltHeader=noop
 function table.Count(t) local n=0 for _ in pairs(t) do n=n+1 end return n end
 local function same(a,b,where) if type(a)~=type(b) then error(where..': '..tostring(a)..' ~= '..tostring(b)) end if type(a)~='table' then if a~=b then error(where..': '..tostring(a)..' ~= '..tostring(b)) end return end
  for k,v in pairs(a) do same(v,b[k],where..'.'..tostring(k)) end for k in pairs(b) do if a[k]==nil then error(where..'.'..tostring(k)..' is only in the second') end end end
 -- Real time passes between the ticks and with the text that is read: 20 MB a second.
 local parsed,decode,speed,spent=0,util.JSONToTable,20e6,0 util.JSONToTable=function(s) parsed=parsed+#s spent=spent+#s/speed return decode(s) end
 local real=clock SysTime=function() return real+spent end
 local function text(ent,count)
  local frames={} for i=1,count do local bones={} for b=1,40 do bones[b]=string.format('[%d,%.5f,%.17g,-3.5,0,0,%d]',b+100,i*.03125,b/7,i) end frames[i]=string.format('{"frame":%d,"bones":[%s],"flexes":%s}',i-1,table.concat(bones,','),i%3==0 and '[]' or '[[1,0.25],[2,'..i/count..']]') end
  return '{"format":"built-test","model":"'..ent:GetModel()..'","frame_start":0,"frame_end":'..(count-1)..',"frame_count":'..count..',"fps":30,"flexes":[{"id":1,"name":"\\"frames\\":["}],"frames":['..table.concat(frames,',')..']}'
 end
 local function start(count,delay,change)
  local ent=entity('npc') local path=M().BuiltPath('m',ent:GetModel()) disk[path]=text(ent,count) if change then disk[path]=change(disk[path]) end parsed=0
  M().DebugTargets[attacker]=ent local ok=M().StartPlaybackForPlayer(attacker,'m',{},{startDelay=delay}) return ent,path,ok,parsed
 end
 local function think(seconds) real=real+seconds tick(seconds) hooks.Think.MMDVMDNPCBuiltPlaybackThink() end
 local ent,path,ok,first=start(600,2) local whole=decode(disk[path])
 for i,frame in ipairs(whole.frames) do
  -- One list of numbers for the bones and one for the flexes, the numbers of the file in their order.
  local bones,flexes={}, {} for _,b in ipairs(frame.bones) do for k=1,7 do bones[#bones+1]=b[k] end end for _,f in ipairs(frame.flexes) do flexes[#flexes+1]=f[1] flexes[#flexes+1]=f[2] end frame.bones,frame.flexes=bones,flexes
 end
 local state=M().Playbacks[ent]
 check(ok and state and first<80000 and #disk[path]>900000,'the start read '..first..' of '..#disk[path]..' bytes') check(M().BuiltLoaders[state.built] and #state.built.frames>5 and #state.built.frames<100,'no first frames, or all')
 local most=0 for _=1,60 do local before=parsed think(1/66) most=math.max(most,parsed-before) end
 check(most<220000,'one tick read '..most..' bytes') check(M().BuiltLoaders[state.built]==nil and M().Playbacks[ent]==state,'not read during the countdown') same(state.built,whole,'built')
 check(M().BuiltCache[path]==state.built,'not kept') think(2) check(state.sentPlaying and state.nextTick>clock-1,'the dance did not start') M().StopPlayback(ent,true)
 -- A computer that reads forty times more slowly: a frame of the game runs all the ticks the last one took, one after the other.
 -- What is read in them must not make each frame longer than the one before.
 do
  speed=.5e6 ent,path=start(600,3) state=M().Playbacks[ent] local longest,frame,frames=0,.016,0
  while M().BuiltLoaders[state.built] and frames<400 do
   local began=spent real=real+.014 for _=1,math.min(66,math.max(1,math.floor(frame*66+.5))) do think(0) tick(1/66) end frame=.014+spent-began longest=math.max(longest,frame) frames=frames+1
  end
  check(longest<.11,'a frame of '..math.floor(longest*1000)..' ms on a slow computer') check(frames<400 and #state.built.frames==600,'not read') M().StopPlayback(ent,true) speed=20e6
 end
 -- No countdown to speak of: the dance's first tick has every frame. So has whoever asks for the pelvis track.
 ent,path=start(600,0) state=M().Playbacks[ent] check(M().BuiltLoaders[state.built],'nothing to wait for') think(3) check(M().BuiltLoaders[state.built]==nil and #state.built.frames==600,'a dance began without its frames') M().StopPlayback(ent,true)
 -- A file broken further in ends its dance with the words it always had; laid out otherwise it is read in one piece.
 ent,path=start(600,2,function(s) return (s:gsub('"frame":300,','"frame":300,,',1)) end) check(M().Playbacks[ent],'refused at once') local broken=0 local tell=net.WriteString net.WriteString=function(s) if s=='built animation JSON is invalid' then broken=broken+1 end end
 util.JSONToTable=function(s) if s:find(',,',1,true) then return nil end return decode(s) end for _=1,30 do think(1/66) end check(M().Playbacks[ent]==nil and M().BuiltCache[path]==nil and broken>0,'a broken file went on') net.WriteString=tell
 local _,_,refused=start(600,2,function(s) return (s:sub(1,-3):gsub('"frame":3,','"frame":3,,',1)) end) check(refused==false,'a cut file was danced')
 ent,path=start(5,2,function(s) return (s:gsub('}$',',"extra":1}')) end) check(M().Playbacks[ent] and #M().Playbacks[ent].built.frames==5 and next(M().BuiltLoaders)==nil,'another layout')
elseif scenario=='build_in_slices' then
 -- A build waits for its motion's tracks while it counts down, and sends its plan once they are there; a motion that
 -- cannot be read ends the build with the reason, and the next one in the queue starts.
 local a,b=entity('npc',{model='models/caped1.mdl'}),entity('npc',{model='models/caped2.mdl'}) local steps,result,reason=0,nil,nil
 local load={} M().MotionForBuild=function() return {id='m',frameStart=0,frameEnd=10,fps=30,boneTracks={},flexTracks={}},nil,load end
 M().LoadMotionSlice=function(which,seconds) check(which==load and seconds>0 and seconds<=.012,'too long a slice') steps=steps+1 return result~=nil,result or nil,reason end
 M().DebugTargets[attacker]=a check(M().BeginBuildForPlayer(attacker,'m',{},{startDelay=1}),'the build did not start')
 local job=M().BuildJobs[attacker] check(job and job.motionLoad==load and job.startFrame==0 and job.endFrame==10,'the job lacks its range')
 for _=1,5 do tick(.1) hooks.Think.MMDVMDNPCBuiltPlaybackThink() end check(steps==5 and not job.sentPlan,'not loading during the countdown')
 for _=1,20 do tick(.1) hooks.Think.MMDVMDNPCBuiltPlaybackThink() end check(steps==25 and not job.sentPlan,'the plan went out without the tracks')
 M().BuildFlexIndex=function() return {} end
 local whole={id='m',frameStart=0,frameEnd=10,fps=30,boneTracks={{keys={{frame=0,x=0,y=0,z=0,px=0,py=0,pz=0}},source='ValveBiped.Bip01_Spine',mmd='x'}},flexTracks={}} result=whole
 tick(.1) hooks.Think.MMDVMDNPCBuiltPlaybackThink() check(job.sentPlan and job.motion==whole and not job.motionLoad,'no plan with the tracks') check(M().BuildJobs[attacker]==job,'the job ended')
 M().CancelBuildTasksForPlayer(attacker) check(M().BuildJobs[attacker]==nil,'not cancelled')
 result,reason,steps=false,'flex track has no keyframes: x',0 M().BeginBuildForPlayer(attacker,'m',{},{startDelay=1}) M().DebugTargets[attacker]=b M().BeginBuildForPlayer(attacker,'m2',{},{startDelay=1})
 local failed=M().BuildJobs[attacker] check(failed and #(M().BuildQueues[attacker] or {})==1,'no queue') tick(.1) result=false
 hooks.Think.MMDVMDNPCBuiltPlaybackThink() check(M().BuildJobs[attacker]~=failed,'a failed load kept its build') check(sentCount('mmdvmd_build_done')>0,'nobody was told')
elseif scenario=='playback_motion' then
 -- A dance needs a motion's music, camera and range, not its tracks: read from the file's head and tail (arg 3: the
 -- bundled motion, 13 MB), equal to the whole motion in everything else. Whole motions leave the memory.
 local text=assert(io.open(arg[3],'rb')):read('*a')
 local function same(a,b,where)
  if type(a)~=type(b) then error(where..': '..tostring(a)..' ~= '..tostring(b)) end
  if type(a)~='table' then if a~=b then error(where..': '..tostring(a)..' ~= '..tostring(b)) end return end
  for k,v in pairs(a) do same(v,b[k],where..'.'..tostring(k)) end for k in pairs(b) do if a[k]==nil then error(where..'.'..tostring(k)..' is only in the second') end end
 end
 function math.Round(v) return math.floor(v+.5) end function table.Count(t) local n=0 for _ in pairs(t) do n=n+1 end return n end
 function string.GetPathFromFilename(p) return p:match('^(.*[/\\])') or '' end
 local parsed,modified=0,5 local decode=util.JSONToTable
 util.JSONToTable=function(s) parsed=parsed+#s return decode(s) end
 file.Time=function() return modified end
 file.Open=function(p) local at=1 local s=disk[p] return s and {Size=function() return #s end,Seek=function(_,n) at=n+1 end,Read=function(_,n) local part=s:sub(at,at+n-1) at=at+n return part end,Close=noop} end
 M().MotionRoot='mmd_vmd_npc/motions' M().NormalizeMotionID=function(id) return id end M().MotionPath=function(id) return 'mmd_vmd_npc/motions/'..id..'.json',id end
 M().VMDFPS,M().MotionRealms=30,{}
 dofile(folder..'/sv_cache.lua')
 for _,id in ipairs({'one','two','three'}) do disk[M().MotionPath(id)]=text end
 local light=assert(M().LoadMotionForPlayback('one'))
 check(parsed<200000,'a playback decoded '..parsed..' bytes of a motion of '..#text) check(next(M().Cache)==nil,'a whole motion was kept')
 check(#light.boneTracks==0 and light.music and light.camera and #light.camera.keys>900,'the header lacks music or camera')
 local before=parsed check(M().LoadMotionForPlayback('one')==light and parsed==before,'read twice')
 local whole=assert(M().LoadMotion('one')) check(#whole.boneTracks==58 and #whole.flexTracks==28,'the whole motion lacks tracks')
 local bare={} for k,v in pairs(whole) do bare[k]=v end bare.boneTracks,bare.flexTracks={},{} same(light,bare,'motion')
 -- Beside a whole motion a playback still gets its own light one, and its music never lands in the other.
 M().PlaybackMotions={} before=parsed local beside=M().LoadMotionForPlayback('one') check(parsed==before and beside~=whole and #beside.boneTracks==0,'the whole motion went to a playback') same(beside,light,'beside')
 -- A file written again is read again; one laid out differently is read whole.
 modified=6 before=parsed check(M().LoadMotionForPlayback('one')~=light and parsed>before,'an old motion was kept')
 disk[M().MotionPath('two')]='{"flex_count":28,'..text:sub(2) M().Cache={} local odd=M().LoadMotionForPlayback('two') check(odd and #odd.boneTracks==0 and odd.camera,'another layout')
 -- Two whole motions at most, and none long after its last use. (arg 4: the same motion with a few of its tracks.)
 local some=assert(io.open(arg[4],'rb')):read('*a') M().Cache={} for _,id in ipairs({'one','two','three'}) do disk[M().MotionPath(id)]=some end M().LoadMotion('one') clock=clock+1 M().LoadMotion('two') clock=clock+1 M().LoadMotion('one') clock=clock+1 M().LoadMotion('three')
 check(M().Cache.one and M().Cache.three and not M().Cache.two,'not the one used last was dropped')
 local function later(seconds) for _=1,math.ceil(seconds/10) do clock=clock+10 local t=named.MMDVMDNPCMotionCache if t then t.fn() end end end
 clock=clock+9 local t=named.MMDVMDNPCMotionCache check(t,'no timer') t.fn() later(10) check(table.Count(M().Cache)==2,'dropped while still fresh')
 later(20) check(next(M().Cache)==nil and named.MMDVMDNPCMotionCache==nil,'whole motions stay')
 -- While a build runs or waits, or a debug window shows it, it stays however long that takes; the other one goes.
 local player=attacker or {valid=true}
 for name,use in pairs({['a build']=function(on) M().BuildJobs=on and {[player]={motionID='one'}} or {} end,['a build that waits']=function(on) M().BuildQueues=on and {[player]={{motionID='three'},{motionID='one'}}} or {} end,
  ['a debug window']=function(on) M().LastDebugFrame=on and {[player]={motionID='one',frame=5}} or {} end}) do
  M().BuildJobs,M().BuildQueues,M().LastDebugFrame={}, {}, {} M().LoadMotion('one') M().LoadMotion('two') use(true) later(600)
  check(M().Cache.one and not M().Cache.two,name..': '..tostring(M().Cache.one)..' '..tostring(M().Cache.two)) local read=parsed M().LoadMotion('one') check(parsed==read,name..': read again')
  use(false) later(20) check(M().Cache.one,name..': gone at once') later(20) check(next(M().Cache)==nil and named.MMDVMDNPCMotionCache==nil,name..': stays afterwards')
 end
 check(M().LoadMotionForPlayback('gone')==nil,'a motion that is not there')
 -- For a build the whole motion comes in slices: never more than a track's text at a time, equal to the one read whole.
 M().ClearMotionCache() disk[M().MotionPath('one')]=text local first,why,loader=M().MotionForBuild('one') check(first and #first.boneTracks==0 and istable(loader),'no loader') light.modified=first.modified same(first,light,'the motion a build starts with')
 local steps,most,done,got=0,0,false
 repeat before=parsed done,got,why=M().LoadMotionSlice(loader,0) steps=steps+1 most=math.max(most,parsed-before) until done
 check(got and steps>200 and most<90000,'steps '..steps..', the largest '..most..' bytes, '..tostring(why)) check(M().Cache.one and M().Cache.one.motion==got,'not kept')
 got.modified=whole.modified same(got,whole,'in slices') local again,_,none=M().MotionForBuild('one') check(again==got and none==nil,'a whole motion in memory was read again')
 -- Once it is let go nothing of it stays, although compiled code has called what read it (LuaJIT keeps the functions it
 -- compiled calls of, with all they can reach: 110 MB for each build when that was a function made for the load).
 got,again,whole,first,loader=nil local function kilobytes() M().ClearMotionCache() collectgarbage() collectgarbage() return collectgarbage('count') end
 local empty=kilobytes() for _=1,2 do M().ClearMotionCache() local _,_,load=M().MotionForBuild('one') local over repeat over=M().LoadMotionSlice(load,0) until over end
 local more=kilobytes()-empty check(more<8000,'a motion read for a build leaves '..math.floor(more)..' KB behind')
 text=some
 -- Names that look like the layout, a track without keys, a list that is not closed as the writer closes it and another
 -- order of keys: the same result, in slices or in one piece.
 local function sliced(id) local m,e,l=M().MotionForBuild(id) if not l then return m,e end local d,g,w repeat d,g,w=M().LoadMotionSlice(l,0) until d return g,w end
 for name,change in pairs({name=function(s) return (s:gsub('"m":"','"m":"]]},{[',1)) end,brace=function(s) return (s:gsub('"role":"','"role":"}',1)) end,order=function(s) return (s:gsub('],"flexes":%[','],"extra":1,"flexes":[',1)) end,
  spaced=function(s) return (s:gsub('"k":%[%[','"k": [ [',2)) end,count=function(s) return (s:gsub('"bone_count":4','"bone_count":3',1)) end}) do
  M().ClearMotionCache() disk[M().MotionPath(name)]=change(text) local m=sliced(name) check(m and #m.boneTracks==4 and #m.flexTracks==2,name) local w=(function() M().ClearMotionCache() return M().LoadMotion(name) end)() same(m,w,name)
 end
 -- A track that is refused is refused in slices too, with the same words; so is a file that ends early.
 for name,change in pairs({empty=function(s) return (s:gsub('"k":%[%[.-%]%]}','"k":[]}',1)) end,target=function(s) return (s:gsub('"g":"ValveBiped.Bip01_Head1"','"g":""',1)) end}) do
  M().ClearMotionCache() disk[M().MotionPath(name)]=change(text) local m,e=sliced(name) M().ClearMotionCache() local w,we=M().LoadMotion(name) check(m==nil and w==nil and e==we and e,name..': '..tostring(e)..' | '..tostring(we))
 end
else
 error('unknown scenario '..tostring(scenario))
end
print('PASS '..scenario)
