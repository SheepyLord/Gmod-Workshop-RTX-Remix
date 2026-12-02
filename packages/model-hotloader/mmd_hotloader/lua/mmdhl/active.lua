-- Active ragdolls in the game (ADR 0303, ADR 0305): off by default. The arithmetic is active_model.lua, the body
-- shapes are active_body.lua; this drives Model Hotloader ragdolls and living NPCs with them, on the game's own
-- server (single player, or the listen server's host).
--
-- One switch, the server's mmdhl_active_ragdoll (0 by default, replicated). While it is 0 nothing here runs: no hook
-- (but a client's one-off read of the value at its first entity), no timer, no net message, the engine's module
-- (nldelirium, the package's delirium-physics part) is not even loaded, and no ragdoll, NPC or bone is touched. On,
-- for the characters spawned from then on:
--  * a living Model Hotloader NPC (a citizen, a Combine soldier) carries body shapes while it plays its own
--    animation (the nearest few to a player): props meet its limbs instead of its box. A shot, a blast, a blow, a
--    prop that hits or pushes it, a player who runs into it or the physics gun hand it to the engine: a ragdoll of
--    its carrier takes its place in its pose, the NPC itself waits hidden and frozen where the body is, and the
--    engine moves the body: it staggers, steps to keep its balance, is pulled about, falls and catches itself.
--    Steady on its feet again, its picture goes over to the pose its animation has and the NPC is put back; gone
--    down, it lies as the game's own ragdoll until it is helped back up; killed (hits on the body are the NPC's), the
--    body plays out its fall and is the game's ragdoll for good;
--  * a Model Hotloader ragdoll a player picks Bring to life on (its right-click menu) stands up, keeps its balance
--    and reacts the same way until it is put down or killed.
-- The engine moves a body with its own physics, on a patch of ground sampled round the body with traces. The ragdoll
-- that shows the body is placed where the engine has it each tick, with its motion and its collisions off, so
-- Source's joints and the Dynamic Ragdoll Collision Joint leave it alone while it is the engine's (one system at a
-- time per body). What the game's physics has to say comes through the body's shapes: 18 colliders that go where
-- the body goes, and whose every push by a prop, a player or another body is handed on to the engine.
-- Off again: every body is let go as it is, every waiting NPC put back, every shape removed, the hooks go and the
-- engine closes.
include('mmdhl/active_model.lua')
local M=mmdhl.active if not M then return end
local switch=CreateConVar('mmdhl_active_ragdoll','0',FCVAR_ARCHIVE+FCVAR_REPLICATED,'Active ragdolls (Delirium Physics), Model Hotloader characters: living NPCs stagger, keep their balance, fall and get up when hit, and a ragdoll can be brought to life (1 on, 0 off)',0,1)
M.active=false
-- The settings (active_ui.lua shows them): the server's, replicated, which its host changes.
-- {console variable, default, min, max, help}
M.SETTINGS={
 {'mmdhl_active_ragdoll_npcs','2',0,2,'Active ragdolls: which hits hand a living Model Hotloader NPC to the engine (0 none, 1 only the hit that kills it, 2 every hit)'},
 {'mmdhl_active_ragdoll_min_damage','0',0,200,'Active ragdolls: a hit that does less damage than this leaves a living NPC to its animation'},
 {'mmdhl_active_ragdoll_strength','100',10,300,'Active ragdolls: the muscles\' strength, percent'},
 {'mmdhl_active_ragdoll_force','100',0,300,'Active ragdolls: how hard hits push, percent'},
 {'mmdhl_active_ragdoll_knockdown','35',0,95,'Active ragdolls: a living NPC with less than this share of its health left goes down when hit, percent'},
 {'mmdhl_active_ragdoll_getup','2',0.5,30,'Active ragdolls: how long a living character lies still before it gets up, seconds'},
 {'mmdhl_active_ragdoll_max','6',1,16,'Active ragdolls: the most bodies the engine moves at once; a hit past it leaves the NPC to its animation'},
 {'mmdhl_active_ragdoll_corpse_time','30',0,600,'Active ragdolls: how long a killed NPC\'s body stays once it lies still, seconds, when the game keeps no corpses (0 keeps it)'},
 {'mmdhl_active_ragdoll_health','100',0,1000,'Active ragdolls: the health of a ragdoll brought to life (0: it cannot be killed)'},
 {'mmdhl_active_ragdoll_headshots','1',0,1,'Active ragdolls: 1 makes a shot to the head a kill'},
 {'mmdhl_active_ragdoll_step_limit','1',0,1,'Active ragdolls: 1 lets a push it cannot step out of in a few steps take a character down, as the engine\'s own game does; 0 keeps it stepping'},
 {'mmdhl_active_ragdoll_reactions','0',0,511,'Active ragdolls: the engine\'s extra reactions, added up (1 arms windmill, 2 curl up, 4 curl when shot at, 8 look at the hit, 16 ledges, 32 smart fall, 64 dodge, 128 walls, 256 arms out)'},
 {'mmdhl_active_ragdoll_debug','0',0,1,'Active ragdolls: 1 prints what each driven body does to the server\'s console'},
 {'mmdhl_active_ragdoll_shapes','8',0,32,'Active ragdolls: how many living characters, the nearest to a player, carry body shapes while nothing has touched them (0: none; they keep the game\'s box until they react)'},
 {'mmdhl_active_ragdoll_shape_range','1500',100,10000,'Active ragdolls: how far from a player a living character still carries body shapes, units'},
 {'mmdhl_active_ragdoll_touch','15',0,500,'Active ragdolls: how hard a prop must push a living character\'s body shapes to start a reaction, newton seconds (0: never)'},
 {'mmdhl_active_ragdoll_shove','250',0,2000,'Active ragdolls: how fast a player must run into a living character to shove it, units a second (0: never)'},
 {'mmdhl_active_ragdoll_impact','100',0,500,'Active ragdolls: how much things that hit a character\'s body shapes hurt it, percent (0: not at all)'},
 {'mmdhl_active_ragdoll_physgun','1',0,1,'Active ragdolls: 1 has the physics gun pull a living character by the part aimed at; 0 leaves the gun as the game has it'},
 {'mmdhl_active_ragdoll_pull','100',10,500,'Active ragdolls: how hard the physics gun pulls, percent'},
 {'mmdhl_active_ragdoll_blend','0.35',0,2,'Active ragdolls: how long a character\'s picture takes from the engine\'s pose back to its animation, seconds (0: at once)'},
}
local settingVars={}
for _,d in ipairs(M.SETTINGS) do settingVars[d[1]]=CreateConVar(d[1],d[2],FCVAR_ARCHIVE+FCVAR_REPLICATED,d[5],d[3],d[4]) end
local function setting(name,default) local c=settingVars['mmdhl_active_ragdoll_'..name] local v=c and tonumber(c:GetString()) return v or default end
M.Setting=setting

-- Whether a ragdoll may be driven at all: a Model Hotloader carrier's 18-body prop_ragdoll.
function M.Carrier(ent)
 return IsValid(ent) and ent:GetClass()=='prop_ragdoll' and mmdhl.IsMMD(ent)
  and (SERVER and ent:GetPhysicsObjectCount() or ent:GetNW2Int('MMDHLNativeBodyCount',0))==18
  and not ent:GetNW2Bool('MMDHLPhysicsTestCopy',false) and not ent:GetNW2Bool('MMDHLPhysicsModelPreview',false)
end
-- The right-click menu's entries. Their filters read the switch, so nothing shows while it is off.
function M.RegisterProperties()
 if M.propertiesRegistered or not properties then return end
 M.propertiesRegistered=true
 local L=mmdhl.L or function(k) return k end
 -- The server's own word that the engine runs (the switch may be on with no engine installed).
 local function running() if SERVER then return M.active end return GetGlobal2String('MMDHLActiveStatus','')=='on' end
 local function may(ent,ply) return running() and M.Carrier(ent) and gamemode.Call('CanProperty',ply,'mmdhl_active',ent)~=false end
 properties.Add('mmdhl_active_wake',{MenuLabel=CLIENT and L'active.property.wake' or 'Bring to life',Order=1451,MenuIcon='icon16/user_go.png',
  Filter=function(_,ent,ply) return may(ent,ply) and not ent:GetNW2Bool('MMDHLActiveDriven',false) end,
  Action=function(self,ent) self:MsgStart() net.WriteEntity(ent) self:MsgEnd() end,
  Receive=function(_,_,ply) local ent=net.ReadEntity() if may(ent,ply) and M.Wake then M.Wake(ent,ply) end end})
 properties.Add('mmdhl_active_rest',{MenuLabel=CLIENT and L'active.property.rest' or 'Put down',Order=1452,MenuIcon='icon16/user_delete.png',
  Filter=function(_,ent,ply) return may(ent,ply) and ent:GetNW2Bool('MMDHLActiveDriven',false) and ent:GetNW2String('MMDHLActiveKind','')=='dummy' end,
  Action=function(self,ent) self:MsgStart() net.WriteEntity(ent) self:MsgEnd() end,
  Receive=function(_,_,ply) local ent=net.ReadEntity() if may(ent,ply) and M.Rest then M.Rest(ent) end end})
end
if CLIENT then
 -- The client only shows: the right-click entries (registered when the switch first goes on) and the settings. And
 -- while this player pulls a character with the physics gun, the wheel is the pull's length (as it is for a prop the
 -- gun holds), not the next weapon.
 local function bind(ply,name)
  if ply:GetNW2Bool('MMDHLActivePulling',false) and (name:find('invnext',1,true) or name:find('invprev',1,true)) then return true end
 end
 function M.SetActive(on)
  on=on==true
  if on==M.active then return end
  M.active=on
  if on then M.RegisterProperties() hook.Add('PlayerBindPress','MMDHL.Active',bind) else hook.Remove('PlayerBindPress','MMDHL.Active') end
 end
 -- A replicated value runs no change callback on a client: the server says so, and the value is read once the
 -- client has it (the first entity).
 net.Receive('mmdhl_active',function() M.SetActive(net.ReadBool()) end)
 hook.Add('InitPostEntity','MMDHL.Active',function() hook.Remove('InitPostEntity','MMDHL.Active') M.SetActive(switch:GetBool()) end)
 if IsValid(LocalPlayer()) then M.SetActive(switch:GetBool()) end
 return
end

-- The server ------------------------------------------------------------------------------------------------------
util.AddNetworkString('mmdhl_active')
include('mmdhl/active_body.lua')
local B=M.Bodies
local N                      -- the engine's module (nldelirium), once loaded
local actors={}              -- [the ragdoll that shows a character]=its state: the engine's (st.id), or lying as the game's ragdoll (phase 'down')
local byNPC={}               -- [a waiting NPC]=the state of the body that stands in for it
local chars={}               -- [a living NPC spawned while the switch is on]=its record
local bodies,binds={},{}     -- per carrier (rig key): the engine's body, and M.Bind
local driven=0               -- how many bodies the engine moves now
local pulling={}             -- [a player]=the state of the body the player pulls
local COND_FREEZE,COND_UNFREEZE=67,68
M.PATCH_REACH,M.PATCH_WALL,M.PATCH_EVERY=360,48,.15
M.RISE_SPEED,M.RISE_TIME,M.BLEND_TIME,M.LIMP_TIME,M.QUIET_TIME,M.LEAST_TIME,M.SETTLE_TIME=1.2,6,.25,12,.4,.8,.7
M.STEADY_TIME,M.STEADY_REACH,M.DOWN_TIME=.4,1.2,.3
-- The body shapes: the least change of velocity (units a second) and of spin (degrees a second) that counts as a
-- push, the fastest a shape is sent (units a second), and how far off its place it is put there instead (units).
M.FEEL_GATE,M.FEEL_TURN,M.SHAPE_SPEED,M.SHAPE_FAR=3,30,800,10
-- The physics gun's pull, for a body of the engine's own weight: newtons a metre and the most newtons. The engine's
-- playroom drags with 1500 and 1500; a player's gun should lift what the playroom's pointer only tugs at.
M.PULL,M.PULL_MOST,M.PULL_WHEEL=2500,2500,1.5
-- How long after a thing last touched a character's shapes hard enough to hurt a new touch of the same thing is the
-- same meeting, seconds.
M.IMPACT_AGAIN=.4
local function say(st,fmt,...)
 if setting('debug',0)==0 then return end
 print(string.format('[Model Hotloader active] %s %s: '..fmt,st and st.kind or '-',st and IsValid(st.ent) and st.ent:EntIndex() or '-',...))
end
local function fail(what,err) ErrorNoHalt('[Model Hotloader active] '..what..': '..tostring(err)..'\n') end
local function status(text) SetGlobal2String('MMDHLActiveStatus',text) end

local function load()
 if not N then
  if not util.IsBinaryModuleInstalled('nldelirium') then return false,'no_module' end
  local ok,err=pcall(require,'nldelirium')
  if not ok or not nldelirium then return false,'load: '..tostring(err) end
  N=nldelirium
 end
 -- The shapes need what the module has from the second round on.
 if not (N.Feel and N.Drive and N.Drag and N.Masses) then return false,'the engine\'s module is an older one: start the game once more after the update' end
 -- Opened at every switch on: switching off closes the engine and frees what it held.
 local opened,why=N.Open()
 if not opened then return false,'open: '..tostring(why) end
 return true
end
-- The engine's own rule that a shot to the head kills stays off: a living NPC's health is the game's, and a ragdoll
-- brought to life is told so here (react).
local function applySwitches()
 if N then N.Switches(setting('step_limit',1)~=0,false,true) end
end
-- Limp at once. The engine's relax task alone leaves a balancing body on its feet for seconds: its behaviours stop first.
local function limp(st)
 N.Unleash(st.id,-1) N.Undrag(st.id) N.StopTask(st.id) N.Send(st.id,'stopAllBehaviours') N.Relax(st.id,-1,-1)
end

-- A carrier's body in the engine, made once per rig.
local function bodyFor(rig)
 local key=rig.key
 if bodies[key]~=nil then return bodies[key] or nil,binds[key] end
 local bind,why=M.Bind(rig)
 if not bind then fail('carrier '..tostring(key),why) bodies[key]=false return nil end
 -- Fitted with its arms hanging: that is the pose its muscles hold when nothing else asks (M.StandSkeleton).
 local s=M.StandSkeleton(bind)
 -- The fit's ankles are lowered until the engine's soles are the model's (active_model.lua's M.NextDrop says why).
 local drop,id,scale,weight,low,dropBefore,offBefore=0
 for try=1,M.SOLE_TRIES do
  id,scale,weight,low=N.Body(s.parents,s.positions,s.rotations,s.parts,s.joints,s.physics,2,0,1,0,1,drop)
  if not id then fail('carrier '..tostring(key),scale) bodies[key]=false return nil end
  local off=(tonumber(low) or bind.sole)-bind.sole
  local next=try<M.SOLE_TRIES and M.NextDrop(drop,off,dropBefore,offBefore)
  bind.soleOff=off
  if not next then break end
  N.FreeBody(id)
  dropBefore,offBefore,drop=drop,off,next
 end
 bodies[key]=id binds[key]=bind bind.scale=scale bind.weight=weight bind.drop=drop
 -- What each of its 18 shapes weighs: the engine's parts that ride with that body.
 local masses={}
 if N.Masses(id,masses) then bind.masses=masses end
 say(nil,'carrier %s: scale %.2f, %.1f kg; the ankles fitted %.2f units lower, the soles %.2f from the model\'s (%s)',tostring(key):sub(1,8),scale or 1,weight or 0,drop,
  bind.soleOff or 0,bind.soleMeasured and 'its foot hulls' or 'its lowest foot bone')
 return id,bind
end

local flatNow,flatBefore,poseOut,stateOut,blendOut,seenOut,sendOut={},{},{},{},{},{},{}
local vec,ang=Vector(),Angle()
-- The 18 bodies' places into out[1..108]; false when one is missing.
local function readBodies(st,out)
 for i=0,17 do
  local p=st.bodies[i] if not IsValid(p) then return false end
  local pos,a=p:GetPos(),p:GetAngles() local k=i*6
  out[k+1],out[k+2],out[k+3],out[k+4],out[k+5],out[k+6]=pos.x,pos.y,pos.z,a.p,a.y,a.r
 end
 return true
end

-- Ground ----------------------------------------------------------------------------------------------------------
-- The world as it stands still: the map itself, the brush entities that do not move by physics, and props a player
-- froze (a plate in the air is ground to stand on). Everything that moves meets the body's shapes instead.
local function still(e)
 if e:GetSolid()==SOLID_BSP then return e:GetMoveType()~=MOVETYPE_VPHYSICS end
 if e:GetMoveType()~=MOVETYPE_VPHYSICS or e.MMDHLActivePart or e:IsRagdoll() then return false end
 local p=e:GetPhysicsObject()
 return IsValid(p) and not p:IsMotionEnabled()
end
local traceResult={}
local traceStart,traceEnd=Vector(),Vector()
local traceData={start=traceStart,endpos=traceEnd,mask=MASK_SOLID_BRUSHONLY,filter=still,output=traceResult}
local function sample(st,x,y,z,now)
 local cell,cells=M.CELL,M.CELLS
 local x0,y0=M.PatchOrigin(x,y,cell,cells)
 local top=z+M.PATCH_ABOVE local bottom=top-M.PATCH_REACH
 local heights=st.heights or {} st.heights=heights
 local n=0
 for iy=0,cells-1 do
  local py=y0+iy*cell
  for ix=0,cells-1 do
   traceStart:SetUnpacked(x0+ix*cell,py,top) traceEnd:SetUnpacked(x0+ix*cell,py,bottom)
   util.TraceLine(traceData)
   n=n+1
   -- A sample that starts inside something is a wall; one that meets nothing is a drop.
   heights[n]=traceResult.StartSolid and top+M.PATCH_WALL or traceResult.Hit and traceResult.HitPos.z or bottom
  end
 end
 local ok,why=N.World(st.id,0,0,0,0,x0,y0,cell,cells,cells,heights)
 if not ok then return false,why end
 local patch=st.patch or {} st.patch=patch
 patch.x0,patch.y0,patch.cell,patch.cells,patch.top,patch.at=x0,y0,cell,cells,top,now
 return true
end
-- The ground's height under a point, for placing a character on its feet.
local function groundUnder(x,y,z)
 traceStart:SetUnpacked(x,y,z+24) traceEnd:SetUnpacked(x,y,z-M.PATCH_REACH)
 util.TraceLine(traceData)
 return traceResult.Hit and not traceResult.StartSolid and traceResult.HitPos.z or nil
end

-- Taking and letting go -------------------------------------------------------------------------------------------
local function mark(ent,kind)
 ent:SetNW2Bool('MMDHLActiveDriven',kind~=nil) ent:SetNW2String('MMDHLActiveKind',kind or '')
end
local function unpull(st)
 local d=st.drag
 if d then
  if pulling[d.ply]==st then pulling[d.ply]=nil end
  if IsValid(d.ply) then d.ply:SetNW2Bool('MMDHLActivePulling',false) end
 end
 st.drag=nil st.tie=nil st.held=nil
end
-- The engine's hold on a body ends; its state stays (a body that lies down keeps it).
local function disengage(st)
 unpull(st)
 if st.id then if N then N.Free(st.id) end st.id=nil driven=math.max(driven-1,0) end
 if IsValid(st.ent) then st.ent.MMDHLActive=nil end
end
local function forget(st)
 disengage(st)
 if actors[st.ent]==st then actors[st.ent]=nil end
 if st.npc and byNPC[st.npc]==st then byNPC[st.npc]=nil end
 -- A living character's shapes are its own (they follow its animation again); a ragdoll's go with its state.
 if st.set and not st.char then B.Remove(st.set) end
 st.set=nil
end
-- The picture's bodies placed, not simulated: Source's hold on them ends here, and so does their own colliding (the
-- shapes do that), though traces still find them. Awake: the game sends a ragdoll's pose to the clients only while
-- one of its bodies is (a ragdoll that had gone to sleep where it lay got up on the server and lay on in the picture,
-- the second PoC run of round two).
local function fixed(st)
 for i=0,17 do local p=st.bodies[i] if IsValid(p) then p:EnableMotion(false) p:EnableCollisions(false) p:Wake() end end
end
-- And the game's physics' own again, moving as the engine had them.
local function loose(st)
 local moving=st.id and N and N.Motion(st.id,poseOut)
 for i=0,17 do
  local p=st.bodies[i]
  if IsValid(p) then
   p:EnableCollisions(true) p:EnableMotion(true)
   if moving then
    local k=i*6
    vec:SetUnpacked(poseOut[k+1],poseOut[k+2],poseOut[k+3]) p:SetVelocityInstantaneous(vec)
    vec:SetUnpacked(poseOut[k+4],poseOut[k+5],poseOut[k+6]) p:SetAngleVelocityInstantaneous(p:WorldToLocalVector(vec))
   end
   p:Wake()
  end
 end
end
-- Lets a body go as it is, for good: Source's ragdoll again, moving as the engine had it.
local function release(st,why)
 local ent=st.ent
 if IsValid(ent) then
  if st.id then loose(st) end
  mark(ent,nil)
 end
 say(st,'let go (%s)',tostring(why))
 forget(st)
end
M.Release=function(ent,why) local st=actors[ent] if st then release(st,why or 'asked') end end

-- An agent of the engine for a state's body as it is now, and the body placed from then on. velocity: how the whole
-- body moves (a walking NPC's), else each body's own. Returns true, or false and why.
local function engage(st,velocity)
 if st.id then return true end
 if driven>=setting('max',6) then return false,'too many' end
 local ent=st.ent
 if not readBodies(st,flatNow) then return false,'a body is missing' end
 local dt=engine.TickInterval()
 for i=0,17 do
  local v=velocity or st.bodies[i]:GetVelocity() local k=i*6
  flatBefore[k+1],flatBefore[k+2],flatBefore[k+3]=flatNow[k+1]-v.x*dt,flatNow[k+2]-v.y*dt,flatNow[k+3]-v.z*dt
  flatBefore[k+4],flatBefore[k+5],flatBefore[k+6]=flatNow[k+4],flatNow[k+5],flatNow[k+6]
 end
 local id,why=N.Spawn(st.body,flatNow,flatBefore,dt,math.Rand(0,1))
 if not id then return false,why end
 st.id=id driven=driven+1
 st.hips=st.bodies[0]:GetPos()
 local ok,err=sample(st,st.hips.x,st.hips.y,st.hips.z,CurTime())
 if not ok then N.Free(id) st.id=nil driven=math.max(driven-1,0) return false,err end
 N.Strength(id,setting('strength',100)/100)
 local reactions=setting('reactions',0) if reactions~=0 then N.Reactions(id,reactions) end
 -- Source's hold on the bodies ends here; the Dynamic Ragdoll Collision Joint lets go of a body it had.
 if mmdhl.anatomy and mmdhl.anatomy.Untrack then mmdhl.anatomy.Untrack(ent) end
 ent.MMDHLActive=true
 fixed(st)
 if st.set then st.set.centres=nil B.SetMode(st.set,'plain') B.Park(st.set,false) end
 return true
end
-- The body's shapes: a living character's own if it carries some, else made here.
local function shape(st,owner,existing)
 local set=existing
 if not set then
  local why
  set,why=B.Make(owner,st.rig,st.bind.masses,function(i) local p=st.bodies[i] return p:GetPos(),p:GetAngles() end)
  if not set then say(st,'no shapes: %s',tostring(why)) return nil end
 end
 st.set=set set.centres=nil
 B.SetMode(set,'plain') B.Park(set,false)
 return set
end

-- Hands a ragdoll to the engine as it is now. kind: 'npc', 'dummy' or 'corpse'. Returns its state or nil, reason.
local function take(ent,kind,velocity)
 if actors[ent] then return actors[ent] end
 if not M.Carrier(ent) then return nil,'not a carrier' end
 local rig=mmdhl.GetRig(ent) if not istable(rig) then return nil,'no rig' end
 local body,bind=bodyFor(rig) if not body then return nil,'no body' end
 local st={ent=ent,kind=kind,phase='react',bodies={},bind=bind,body=body,rig=rig,born=CurTime(),phaseAt=CurTime()}
 for i=0,17 do st.bodies[i]=ent:GetPhysicsObjectNum(i) end
 local ok,why=engage(st,velocity)
 if not ok then return nil,why end
 actors[ent]=st
 mark(ent,kind)
 if setting('debug',0)~=0 and N.Pose(st.id,poseOut) then
  -- How far the engine's pose is from the bodies it was taken from.
  local far,turned,which=0,0,0
  for i=0,17 do
   local k=i*6
   far=math.max(far,math.sqrt((poseOut[k+1]-flatNow[k+1])^2+(poseOut[k+2]-flatNow[k+2])^2+(poseOut[k+3]-flatNow[k+3])^2))
   local ax,ay,az,aw=M.AngleQuat(poseOut[k+4],poseOut[k+5],poseOut[k+6]) local bx,by,bz,bw=M.AngleQuat(flatNow[k+4],flatNow[k+5],flatNow[k+6])
   local t=2*math.deg(math.acos(math.min(math.abs(ax*bx+ay*by+az*bz+aw*bw),1)))
   if t>turned then turned,which=t,i end
  end
  say(st,'taken (%s), scale %.2f; the engine\'s pose is at most %.2f units and %.1f degrees (%s) off the bodies',kind,bind.scale or 1,far,turned,M.BODIES[which])
 end
 return st
end
-- A fallen body that lies slow is the game's own ragdoll until it gets up: its own shape on the floor and its own
-- joints (and the Dynamic Ragdoll Collision Joint, where that is on). The engine's agent ends; its place among the
-- driven bodies is free.
local function down(st,now)
 loose(st)
 disengage(st)
 if st.set then B.Park(st.set,true) end
 st.phase='down' st.phaseAt=now st.quietAt=nil st.blendAt=nil st.steadyUntil=nil
 local A=mmdhl.anatomy
 if A and A.active and A.Track then A.Track(st.ent) end
 say(st,'down: the game\'s own ragdoll')
end

-- Hits ------------------------------------------------------------------------------------------------------------
local resume
-- The engine's reaction to a hit. health: what the character has left on the engine's scale (0 a kill). shaped: the
-- hit came through the body's shapes, whose push the engine has already.
local function react(st,kind,pos,force,amount,attacker,health,shaped)
 local id=st.id if not id then return end
 if st.phase=='return' then resume(st) end
 -- A get-up holds every part on its motion: it ends before the engine is told of the hit.
 if st.phase=='rise' and st.clip then N.GetUpStop(id) st.clip=nil end
 local scale=setting('force',100)/100
 local now=CurTime()
 st.hitAt=now
 if kind=='shot' then
  local dir=force:GetNormalized()
  if dir:LengthSqr()<.5 then dir=IsValid(attacker) and (pos-attacker:EyePos()):GetNormalized() or Vector(1,0,0) end
  local from=pos-dir*40
  local set=amount>=30 and 'POWERFUL_WEAPON' or '*'
  local part,why=N.Shot(id,from.x,from.y,from.z,dir.x,dir.y,dir.z,health,M.ShotPush(force:Length(),amount,scale),set,0)
  if not part then say(st,'shot: %s',tostring(why)) end
 elseif kind=='blast' then
  local radius,speed=M.Blast(amount,pos:Distance(st.hips),scale)
  N.Explosion(id,pos.x,pos.y,pos.z,radius,speed)
 elseif kind=='blow' then
  local dir=force:GetNormalized() if dir:LengthSqr()<.5 then dir=(st.hips-pos):GetNormalized() end
  local ns=M.BlowImpulse(force:Length(),amount,scale)
  local head=IsValid(attacker) and attacker:EyePos() or pos-dir*40
  N.Melee(id,pos.x,pos.y,pos.z,dir.x*ns,dir.y*ns,dir.z*ns,head.x,head.y,head.z,false)
 elseif kind=='shock' then
  N.Tase(id,1.5)
 elseif kind=='fire' then
  N.Fire(id,true,health)
 elseif kind=='crush' and not shaped then
  local dir=force:GetNormalized()
  if dir:LengthSqr()>.5 then local ns=M.BlowImpulse(force:Length(),amount,scale) N.Push(id,pos.x,pos.y,pos.z,dir.x*ns,dir.y*ns,dir.z*ns) end
 end
 if health<=0 then
  -- A killing shot has the engine's own dying reaction; anything else drops the body limp.
  if kind~='shot' then limp(st) end
  unpull(st)
  N.Dead(id,true)
  if st.phase~='limp' then st.phase='limp' st.phaseAt=now st.quietAt=nil end
 elseif st.phase=='rise' then
  -- Hit while it was being helped up: it reacts to the hit, and gets up again later.
  N.Unleash(id,-1) st.phase='react' st.phaseAt=now
 end
 say(st,'hit: %s, damage %.0f, force %.0f, health %.0f, %.0f units from the hips',kind,amount,force:Length(),health,pos:Distance(st.hips))
end
M.React=react
local function damagePlace(st,dmg)
 local hips=st.hips or st.bodies[0]:GetPos()
 local pos=dmg:GetDamagePosition()
 if pos:IsZero() or pos:DistToSqr(hips)>250000 then
  local inflictor=dmg:GetInflictor()
  pos=IsValid(inflictor) and inflictor:GetPos():DistToSqr(hips)<4000000 and inflictor:WorldSpaceCenter() or hips
 end
 return pos
end

-- Living NPCs -----------------------------------------------------------------------------------------------------
-- Only the characters spawned while the switch is on are the engine's to take (the user's limit for this round):
-- what stood in the map before stays as the game has it.
local function manage(npc)
 if chars[npc] or not (IsValid(npc) and npc:IsNPC() and mmdhl.IsMMD(npc)) then return chars[npc]~=nil end
 local class=npc:GetClass() if class~='npc_citizen' and class~='npc_combine_s' then return false end
 chars[npc]={npc=npc,felt=0}
 return true
end
M.Manage=function(npc) return M.active and manage(npc) or false end
local function created(ent)
 if not (IsValid(ent) and ent:IsNPC()) then return end
 -- The Hotloader makes it its own a moment after the game made it.
 for _,wait in ipairs({.3,1.5}) do timer.Simple(wait,function() if M.active and IsValid(ent) then manage(ent) end end) end
end
local function takeable(npc)
 if not (chars[npc] and npc:IsNPC() and mmdhl.IsMMD(npc)) then return false end
 if npc:Health()<=0 or byNPC[npc] or IsValid(npc:GetParent()) then return false end
 -- A dancer keeps dancing (the Advanced MMD Animation Player moves it; its own table says so from the tick the dance
 -- starts, its networked flag a tick later), and a character posed by hand stays posed.
 if npc:GetNW2Bool('MMDVMDNPCDancing',false) or npc.MMDVMDNPCProxy then return false end
 if MMDVMDNPC and istable(MMDVMDNPC.Playbacks) and MMDVMDNPC.Playbacks[npc] then return false end
 if hook.Run('MMDHLActiveCanTake',npc)==false then return false end
 return true
end
-- Body shapes for a character that plays its own animation: shadows on its bones, and its box out of the physics
-- (the box still answers traces, blocks players and moves the NPC).
local function dropShapes(c)
 if c.set then B.Remove(c.set) c.set=nil end
 local npc=c.npc
 if c.hull~=nil and IsValid(npc) then local hull=npc:GetPhysicsObject() if IsValid(hull) then hull:EnableCollisions(c.hull) end end
 c.hull=nil
end
-- The bones of a living character's 18 bodies, looked up once; false when it has not all of them.
local function bonesOf(c)
 if c.bones then return true end
 local bones={}
 for i=0,17 do bones[i]=c.npc:LookupBone('ValveBiped.Bip01_'..M.BODIES[i]) if not bones[i] then return false end end
 c.bones=bones
 return true
end
local function boneOf(c,i)
 local m=c.npc:GetBoneMatrix(c.bones[i])
 if m then return m:GetTranslation(),m:GetAngles() end
 return c.npc:GetBonePosition(c.bones[i])
end
local function giveShapes(c)
 local npc=c.npc
 local rig=mmdhl.GetRig(npc) if not istable(rig) then c.noShapes=true return end
 local body,bind=bodyFor(rig) if not body then c.noShapes=true return end
 if not bonesOf(c) then c.noShapes=true return end
 local set,why=B.Make(npc,rig,bind.masses,function(i) return boneOf(c,i) end)
 if not set then c.noShapes=true say(nil,'no shapes for NPC %d: %s',npc:EntIndex(),tostring(why)) return end
 B.SetMode(set,'shadow')
 c.set=set c.weight=bind.weight
 local hull=npc:GetPhysicsObject()
 if IsValid(hull) then c.hull=hull:IsCollisionEnabled() hull:EnableCollisions(false) end
end
local function pickShapes()
 local most,range=setting('shapes',8),setting('shape_range',1500)
 local players=player.GetAll()
 local list={}
 for npc,c in pairs(chars) do
  if not IsValid(npc) then chars[npc]=nil if c.set then B.Remove(c.set) end
  elseif not byNPC[npc] then
   if most>0 and not c.noShapes and takeable(npc) then
    local pos,near=npc:GetPos(),math.huge
    for _,p in ipairs(players) do local d=p:GetPos():DistToSqr(pos) if d<near then near=d end end
    list[#list+1]={c,math.sqrt(near),c.set~=nil}
   elseif c.set then dropShapes(c) end
  end
 end
 local keep=M.PickShapes(list,most,range)
 for _,e in ipairs(list) do
  local c=e[1]
  if keep[c] and not c.set then giveShapes(c) elseif not keep[c] and c.set then dropShapes(c) end
 end
end

local function hideNPC(st)
 local npc=st.npc if not IsValid(npc) then return end
 npc:SetNoDraw(true) npc:DrawShadow(false)
 local w=npc:GetActiveWeapon() if IsValid(w) then st.weapon=w st.weaponHidden=w:GetNoDraw() w:SetNoDraw(true) end
end
local function takeNPC(c)
 local npc=c.npc
 local rig=mmdhl.GetRig(npc) if not istable(rig) then return nil,'no rig' end
 if driven>=setting('max',6) then return nil,'too many' end
 local rag=ents.Create('prop_ragdoll') if not IsValid(rag) then return nil,'no entity' end
 rag:SetModel(npc:GetModel()) rag:SetPos(npc:GetPos()) rag:SetAngles(npc:GetAngles()) rag:SetSkin(npc:GetSkin())
 for _,g in ipairs(npc:GetBodyGroups() or {}) do rag:SetBodygroup(g.id,npc:GetBodygroup(g.id)) end
 rag.DoNotDuplicate=true
 rag:Spawn() rag:Activate()
 if rag:GetPhysicsObjectCount()~=18 then rag:Remove() return nil,'not 18 bodies' end
 local velocity=npc:GetVelocity()
 for i=0,17 do
  local p=rag:GetPhysicsObjectNum(i)
  local bone=rag:TranslatePhysBoneToBone(i)
  local matrix=npc:GetBoneMatrix(bone)
  if matrix then p:SetPos(matrix:GetTranslation(),true) p:SetAngles(matrix:GetAngles())
  else local pos,a=npc:GetBonePosition(bone) if pos then p:SetPos(pos,true) p:SetAngles(a) end end
  p:EnableMotion(false)
 end
 -- The character's look and its drawn model go to the body as they go to a corpse (actors.lua).
 if mmdhl.InheritCorpse then mmdhl.InheritCorpse(npc,rag) end
 local st,why=take(rag,'npc',velocity)
 if not st then rag:Remove() return nil,why end
 if setting('debug',0)~=0 then
  local head,hips,foot=rag:GetPhysicsObjectNum(3):GetPos(),rag:GetPhysicsObjectNum(0):GetPos(),rag:GetPhysicsObjectNum(14):GetPos()
  say(st,'an NPC moving at %.0f: head %.0f over the hips, the hips %.0f over a foot (the bind pose: %.0f, %.0f)',velocity:Length(),head.z-hips.z,hips.z-foot.z,
   st.bind.frames[3][3]-st.bind.frames[0][3],st.bind.hips)
 end
 st.npc=npc st.char=c byNPC[npc]=st
 -- Its shapes go where the engine has the body now; one without any gets them here. What props had pushed into
 -- them just before goes on to the engine's body.
 c.set=shape(st,npc,c.set) c.weight=st.bind.weight
 if c.push and c.pushAt and CurTime()-(c.feltAt or 0)<.3 then
  local j=c.push*.0254
  N.Push(st.id,c.pushAt.x,c.pushAt.y,c.pushAt.z,j.x,j.y,j.z)
 end
 c.push=nil c.pushAt=nil c.felt=0
 st.was={solid=npc:IsSolid(),move=npc:GetMoveType(),nodraw=npc:GetNoDraw()}
 npc:SetNotSolid(true) npc:SetMoveType(MOVETYPE_NONE) npc:SetCondition(COND_FREEZE)
 npc:SetNW2Bool('MMDHLActiveTaken',true)
 -- Hidden a moment later: the drawn model is handed to the body when the body reaches the client, and an NPC
 -- hidden before that would have it torn down first (instances.lua).
 timer.Simple(.1,function() if byNPC[npc]==st then hideNPC(st) end end)
 N.Balance(st.id)
 hook.Run('MMDHLActiveTaken',npc,rag)
 return st
end
-- Where a waiting NPC is put for its body as it is: under the hips, on the ground, facing as the hips face.
local function stance(st)
 local npc=st.npc
 local at=st.bodies[0]:GetPos()
 local a=st.bodies[0]:GetAngles()
 local yaw=M.Facing(st.bind,a.p,a.y,a.r) or npc:GetAngles().y
 local z=groundUnder(at.x,at.y,at.z) or at.z-st.bind.hips-st.bind.ankle
 return at.x,at.y,z+1,yaw
end
-- Puts the NPC back where the body stands and ends the body. placed: the NPC stands there already (its picture has
-- just gone over to its pose).
local function handBack(st,why,placed)
 local npc,rag=st.npc,st.ent
 if st.npc and byNPC[st.npc]==st then byNPC[st.npc]=nil end
 local c=st.char
 if IsValid(npc) then
  if not placed and IsValid(rag) then
   local x,y,z,yaw=stance(st)
   npc:SetPos(Vector(x,y,z)) npc:SetAngles(Angle(0,yaw,0))
  elseif not placed then
   -- Its body is gone (a tool removed it): it stands on the ground under where it waited, which under a body that
   -- lay was below the floor.
   local p=npc:GetPos()
   local z=groundUnder(p.x,p.y,p.z+st.bind.hips+st.bind.ankle)
   if z and z+1>p.z then npc:SetPos(Vector(p.x,p.y,z+1)) end
  end
  npc:SetNotSolid(not st.was.solid) npc:SetMoveType(st.was.move)
  npc:SetNoDraw(st.was.nodraw) npc:DrawShadow(true)
  if IsValid(st.weapon) then st.weapon:SetNoDraw(st.weaponHidden==true) end
  npc:SetNW2Bool('MMDHLActiveTaken',false)
  -- The drawn model goes back the way it came (instances.lua hands it from a former actor). The body stops naming
  -- the NPC as its own former actor and is hidden, or the two would hand the model to and fro until the body goes,
  -- and whichever had it last would decide: after a short takeover the NPC stayed unseen (the fifth PoC run).
  if IsValid(rag) then
   rag:SetNW2Entity('MMDHLFormerActor',NULL) rag:SetNoDraw(true) rag:DrawShadow(false)
   npc:SetNW2Entity('MMDHLFormerActor',rag) npc:SetNW2Int('MMDHLFormerGeneration',rag:GetNW2Int('MMDHLGeneration',0))
  end
  npc:SetCondition(COND_UNFREEZE)
  -- Its shapes follow its animation again (the next choice of who carries shapes may take them away). One taken
  -- before it carried any has the body's.
  if c and c.set then
   if bonesOf(c) then
    B.SetMode(c.set,'shadow') B.Park(c.set,false)
    local hull=npc:GetPhysicsObject() if IsValid(hull) then if c.hull==nil then c.hull=hull:IsCollisionEnabled() end hull:EnableCollisions(false) end
   else B.Remove(c.set) c.set=nil end
  end
  hook.Run('MMDHLActiveReturned',npc,why)
 elseif c and c.set then B.Remove(c.set) c.set=nil end
 st.npc=nil
 say(st,'handed back (%s)',tostring(why))
 forget(st)
 if IsValid(rag) then
  mark(rag,nil)
  rag:SetNotSolid(true)
  -- Removed a moment later: the client takes the drawn model over from it first.
  timer.Simple(.3,function() if IsValid(rag) then rag:Remove() end end)
 end
end
-- Steady on its feet: before the NPC is put back, its picture goes from the pose the engine has to the pose the
-- NPC's own animation has where it will stand, so that nothing jumps when the two change places (the user's report
-- of 2026-12-02: "teleports back to the original source engine pose when it ends"). The NPC waits frozen, so the
-- pose it has there now is the pose it will be seen in.
local function goBack(st,now)
 local npc=st.npc
 local seconds=setting('blend',.35)
 if not IsValid(npc) or seconds<=0 then handBack(st,'steady') return end
 local x,y,z,yaw=stance(st)
 npc:SetPos(Vector(x,y,z)) npc:SetAngles(Angle(0,yaw,0))
 local to=st.returnTo or {} st.returnTo=to
 local function read()
  -- (The server makes a bone's matrix when it is asked for; its cache is told that the NPC has moved.)
  if npc.InvalidateBoneCache then npc:InvalidateBoneCache() end
  for i=0,17 do
   local m=npc:GetBoneMatrix(st.ent:TranslatePhysBoneToBone(i))
   if not m then return false end
   local p,a=m:GetTranslation(),m:GetAngles() local k=i*6
   to[k+1],to[k+2],to[k+3],to[k+4],to[k+5],to[k+6]=p.x,p.y,p.z,a.p,a.y,a.r
  end
  return true
 end
 if not read() then handBack(st,'steady',true) return end
 -- Its animation's hips are not over its own middle: moved so that they are where the body's hips are.
 local dx,dy=x-to[1],y-to[2]
 if dx*dx+dy*dy>.01 and dx*dx+dy*dy<900 then
  npc:SetPos(Vector(x+dx,y+dy,z))
  if not read() then handBack(st,'steady',true) return end
 end
 local from=st.returnFrom or {} st.returnFrom=from
 for k=1,108 do from[k]=poseOut[k] end
 st.phase='return' st.phaseAt=now st.returnFor=seconds
 say(st,'its picture goes back to its animation')
end
-- A body on its way back that is hit, pulled or pushed again: the engine has it from where its picture is.
function resume(st)
 if st.phase~='return' or not st.id then return end
 local ok=st.shown and N.Renew(st.id,st.shown,math.Rand(0,1))
 if ok then N.Strength(st.id,setting('strength',100)/100) end
 N.Balance(st.id)
 st.phase='react' st.phaseAt=CurTime() st.hitAt=CurTime() st.quietAt=nil
 if st.set then st.set.centres=nil end
end
-- The NPC of a driven body died: the body is its corpse now.
local function died(st)
 local npc,rag=st.npc,st.ent
 if st.npc and byNPC[st.npc]==st then byNPC[st.npc]=nil end
 st.npc=nil st.kind='corpse'
 -- Its shapes go on with the body until that is let go: the NPC goes in a moment, and what it owns with it.
 local c=st.char st.char=nil
 if c then if IsValid(npc) then chars[npc]=nil end if c.set and c.set~=st.set then B.Remove(c.set) end c.set=nil end
 if st.set and IsValid(rag) then B.Rehome(st.set,rag,npc) end
 -- The game says an NPC died before it says the hit landed: the hit that killed it is reacted to here.
 local pending=st.pending st.pending=nil
 if pending and st.id then react(st,pending.kind,pending.pos,pending.force,pending.amount,pending.attacker,0,pending.shaped) end
 if IsValid(rag) then
  rag:SetNW2String('MMDHLActiveKind','corpse')
  -- What the game tells add-ons when an NPC leaves a body (the bodygroup destruction marks it, the Hotloader binds it).
  if IsValid(npc) then hook.Run('CreateEntityRagdoll',npc,rag) end
  rag:SetCollisionGroup(COLLISION_GROUP_DEBRIS)
  st.corpse=true
 end
 -- It leaves no body of its own (its damage was marked so) and would wait hidden: it goes, once the game's own
 -- death code has run.
 if IsValid(npc) then SafeRemoveEntityDelayed(npc,.1) end
 if st.id then
  -- Killed by something the body did not react to (poison, a script): limp.
  if st.phase~='limp' then limp(st) st.phase='limp' st.phaseAt=CurTime() st.quietAt=nil end
  N.Dead(st.id,true)
  say(st,'its NPC died')
 else
  -- It lay as the game's ragdoll already: that is its corpse.
  say(st,'its NPC died as it lay')
  local keep=setting('corpse_time',30)
  if keep>0 and IsValid(rag) and not GetConVar('ai_serverragdolls'):GetBool() then
   timer.Simple(keep,function() if IsValid(rag) and not actors[rag] then rag:Remove() end end)
  end
  if IsValid(rag) then mark(rag,nil) end
  forget(st)
 end
end

-- Getting up ------------------------------------------------------------------------------------------------------
-- A character that lies and lives gets up by a motion: Half-Life 2's characters have none for it, so it is the
-- engine's playroom's own, from its front or from its back as it lies, made for the body it is played on with its
-- hands and feet planted (the module's GetUp; its learned get-up, getup.net, brought none of 48 lying bodies of ours
-- to its feet, and being drawn up by the chest, the first round's way, looked like a puppet lifted: it is only what
-- is left when a body has no such motion). The engine takes the body again as it lies and holds every part on the
-- motion (rise); when it is over the body gets a fresh agent standing where it stands, and the picture is faded from
-- the motion's last pose to that one (risen). The fresh agent is what makes it stay up: the engine's balance does
-- not hold a body it has already lost (the module's Renew: 3 of 24 helped-up bodies stayed up without, 23 with). For
-- its first moment the fresh agent is held by the chest where it stands (45 of 48 stayed up without the hold, 48
-- with).
local function rise(st,now)
 if not st.id then
  local ok,why=engage(st)
  if not ok then
   -- No place among the driven bodies now: it lies on and tries again.
   st.quietAt=now-math.max(setting('getup',2)-1,0)
   say(st,'cannot get up yet: %s',tostring(why))
   return
  end
 end
 local id=st.id local bind=st.bind
 local hips=st.bodies[0]:GetPos()
 local ground=groundUnder(hips.x,hips.y,hips.z) or hips.z
 N.StopTask(id) N.Send(id,'stopAllBehaviours')
 st.phase='rise' st.phaseAt=now st.riseGround=ground st.quietAt=nil
 -- By the engine's own get-up motion for how it lies, where the module has one: from the pose the body lies in as
 -- the game has it (a fresh agent's first steps pull a lying pose into the engine's own joints).
 local seconds,clip=N.GetUp(id,readBodies(st,flatNow) and flatNow or nil)
 if seconds then
  st.clip=true st.riseFor=seconds
  say(st,'getting up from its %s (%.1f s)',clip==1 and 'back' or 'front',seconds)
  return
 end
 say(st,'no get-up motion (%s): helped up by its chest',tostring(clip))
 local chest=bind.frames[2][3]-bind.sole
 local anchor=Vector(hips.x,hips.y,ground+chest+2)
 local at=st.bodies[2]:GetPos()
 N.Leash(id,10,at.x,at.y,at.z,anchor.x,anchor.y,anchor.z,at:Distance(anchor))
 st.clip=nil st.riseFrom=at:Distance(anchor) st.riseAnchor=anchor
end
local function risen(st)
 local id,bind,now=st.id,st.bind,CurTime()
 -- On the ground under where it hangs now, not where it lay: drawn up beside a kerb, a body stood at the height of
 -- the lower side had its feet in the higher one, and the engine threw it 9 inches up (the packaged PoC run). The
 -- highest of the ground under its hips and under each foot, so that no foot starts inside a step.
 local ground=groundUnder(poseOut[1],poseOut[2],poseOut[3]) or st.riseGround or poseOut[3]-bind.hips-bind.ankle
 local yaw=M.Facing(bind,poseOut[4],poseOut[5],poseOut[6]) or st.ent:GetAngles().y
 M.Place(bind,bind.stand,poseOut[1],poseOut[2],ground,yaw,flatNow)
 local highest=ground
 for _,foot in ipairs({14,17}) do
  local under=groundUnder(flatNow[foot*6+1],flatNow[foot*6+2],poseOut[3])
  if under and under>highest then highest=under end
 end
 if highest>ground then ground=highest M.Place(bind,bind.stand,poseOut[1],poseOut[2],ground,yaw,flatNow) end
 local ok,why=N.Renew(id,flatNow,math.Rand(0,1))
 if not ok then
  -- No fresh agent: the balance is tried on the body as it hangs.
  say(st,'renew: %s',tostring(why)) N.Unleash(id,-1)
 else
  -- The picture goes from the hanging pose to the standing one over a moment.
  local from=st.blendFrom or {} st.blendFrom=from
  for k=1,108 do from[k]=poseOut[k] end
  st.blendAt=now
  N.Strength(id,setting('strength',100)/100)
  local reactions=setting('reactions',0) if reactions~=0 then N.Reactions(id,reactions) end
  unpull(st)
 end
 N.Balance(id)
 if ok then
  -- Held by the chest where it stands while the balance finds its feet (before: the tick lets go).
  local k=2*6
  N.Leash(id,10,flatNow[k+1],flatNow[k+2],flatNow[k+3],flatNow[k+1],flatNow[k+2],flatNow[k+3],M.STEADY_REACH)
  st.steadyUntil=now+M.STEADY_TIME
 end
 st.phase='react' st.phaseAt=now st.hitAt=now st.quietAt=nil st.clip=nil
 say(st,'on its feet')
end
function M.Wake(ent,ply)
 if not (M.active and N and M.Carrier(ent)) then return false end
 if actors[ent] then return true end
 local st,why=take(ent,'dummy')
 if not st then
  if IsValid(ply) then ply:ChatPrint('[Model Hotloader] '..tostring(why)) end
  return false
 end
 shape(st,ent)
 st.health=setting('health',100) st.full=st.health
 -- One that lies on the ground gets up by the get-up motion at once; one that stands or hangs (posed, held up,
 -- dropped) is the balance's.
 local hips=st.bodies[0]:GetPos()
 local ground=groundUnder(hips.x,hips.y,hips.z)
 if ground and (hips.z-ground)/math.max(st.bind.hips+st.bind.ankle,1)<M.DOWN_UPRIGHT then rise(st,CurTime()) else N.Balance(st.id) end
 hook.Run('MMDHLActiveWoken',ent,ply)
 return true
end
function M.Rest(ent)
 local st=actors[ent] if not (st and st.kind=='dummy') then return false end
 if not st.id then
  -- It lies as the game's ragdoll already: it only stops getting up.
  mark(ent,nil) forget(st)
  return true
 end
 limp(st) unpull(st)
 st.phase='limp' st.phaseAt=CurTime() st.quietAt=nil st.rested=true
 return true
end

-- The physics gun -------------------------------------------------------------------------------------------------
-- The gun does not hold an engine-driven body (its bodies are placed, not simulated): it pulls the part it is aimed
-- at toward the beam's end with a spring, as the engine's own playroom drags a character, for as long as the player
-- keeps firing. The wheel is the beam's length; the gun's other button ties the part to where it is, until the body
-- is pulled again or the player reloads the gun at it. A body that lies as the game's ragdoll is the gun's as any
-- ragdoll is.
local function startPull(st,ply,at)
 if not st.id then return false end
 if st.drag and st.drag.ply==ply then return true end
 if st.phase=='return' then resume(st) end
 unpull(st)
 local pos=at or st.hips
 local k=setting('pull',100)/100
 local part=N.Drag(st.id,pos.x,pos.y,pos.z,nil,pos.x,pos.y,pos.z,M.PULL*k,M.PULL_MOST*k)
 if not part then return false end
 st.drag={ply=ply,reach=math.Clamp(ply:EyePos():Distance(pos),30,4000),part=part} st.held=true
 pulling[ply]=st ply:SetNW2Bool('MMDHLActivePulling',true)
 -- The hold that steadies a character just helped up ends here.
 if st.steadyUntil then st.steadyUntil=nil N.Unleash(st.id,-1) end
 if st.phase=='rise' then
  if st.clip then N.GetUpStop(st.id) st.clip=nil end
  N.Unleash(st.id,-1) st.phase='react' st.phaseAt=CurTime()
 end
 say(st,'pulled by its part %d',part)
 return true
end
local function pulled(st,now)
 local d=st.drag
 if d then
  local ply=d.ply
  local gun=IsValid(ply) and ply:Alive() and ply:GetActiveWeapon()
  if gun and IsValid(gun) and gun:GetClass()=='weapon_physgun' and ply:KeyDown(IN_ATTACK) then
   local to=ply:EyePos()+ply:GetAimVector()*d.reach
   local k=setting('pull',100)/100
   N.Drag(st.id,to.x,to.y,to.z,nil,nil,nil,nil,M.PULL*k,M.PULL_MOST*k)
   st.hitAt=now
   -- The gun's other button: tied there.
   local right=ply:KeyDown(IN_ATTACK2)
   if right and not d.right then
    if pulling[ply]==st then pulling[ply]=nil end
    ply:SetNW2Bool('MMDHLActivePulling',false)
    st.drag=nil st.tie=to
    say(st,'tied')
   end
   d.right=right
  else
   N.Undrag(st.id) unpull(st) st.hitAt=now
  end
 elseif st.tie then st.hitAt=now end
end
local function physgun(ply,ent)
 if setting('physgun',1)==0 then return end
 if ent.MMDHLActivePart then return false end
 local st=actors[ent]
 if st then
  if not st.id then return end
  local tr=ply:GetEyeTrace()
  startPull(st,ply,tr.Entity==ent and tr.HitPos or nil)
  return false
 end
 if byNPC[ent] then return false end
 local c=chars[ent]
 if c and takeable(ent) then
  local tr=ply:GetEyeTrace()
  local taken=takeNPC(c)
  if taken then startPull(taken,ply,tr.Entity==ent and tr.HitPos or nil) return false end
 end
end
local wheelSpeed=GetConVar('physgun_wheelspeed')
local function command(ply,cmd)
 local st=pulling[ply] if not st then return end
 local d=st.drag if not d or d.ply~=ply then pulling[ply]=nil return end
 local wheel=cmd:GetMouseWheel()
 if wheel~=0 then d.reach=math.Clamp(d.reach+wheel*(wheelSpeed and wheelSpeed:GetFloat() or 10)*M.PULL_WHEEL,30,4000) end
end
local function reload(_,ply)
 local tr=ply:GetEyeTrace()
 local st=actors[tr.Entity]
 if st and st.tie and st.id then N.Undrag(st.id) unpull(st) st.hitAt=CurTime() say(st,'untied') end
end
local function punt(ply,ent)
 local st=actors[ent] if not (st and st.id) then return end
 if st.phase=='return' then resume(st) end
 local tr=ply:GetEyeTrace() local at=tr.Entity==ent and tr.HitPos or st.hips
 local dir=ply:GetAimVector() local ns=90*setting('force',100)/100
 N.Push(st.id,at.x,at.y,at.z,dir.x*ns,dir.y*ns,dir.z*ns) st.hitAt=CurTime()
end
-- Not picked up by hand or by the gravity gun while the engine has it (the use key; VR's hands ask the same
-- question): its bodies are placed, not simulated.
local function pickup(_,ent) local st=actors[ent] if st and st.id then return false end end

-- What touches the shapes -----------------------------------------------------------------------------------------
-- A player who runs into a living character that plays its own animation shoves it (the user's choice of
-- 2026-12-02): the engine takes it with the push of the run. A player's velocity is the one of the tick before: in
-- the tick they meet, the NPC's box has stopped the player already.
local function shove(c,ply,speed,was,now)
 c.shovedAt=now
 local push=M.Shove(speed,setting('shove',250),setting('force',100)/100)
 if not push then return end
 local st=takeNPC(c)
 if not st then return end
 local dir=Vector(was.x,was.y,0) dir:Normalize()
 local at=st.bodies[2]:GetPos()
 N.Push(st.id,at.x,at.y,at.z,dir.x*push,dir.y*push,dir.z*push)
 st.hitAt=now
 say(st,'shoved by a player at %.0f: %.0f N s',speed,push)
end
local function shoves(now)
 local least=setting('shove',250)
 if least<=0 then return end
 for _,ply in ipairs(player.GetAll()) do
  local v=ply:GetVelocity() local was=ply.MMDHLActiveVelocity or v
  ply.MMDHLActiveVelocity=v
  if was.x*was.x+was.y*was.y>=least*least and ply:Alive() and ply:GetMoveType()==MOVETYPE_WALK then
   local p=ply:GetPos()
   for npc,c in pairs(chars) do
    if IsValid(npc) and not byNPC[npc] and (c.shovedAt or 0)+1<now then
     local q=npc:GetPos()
     local closing=M.Meets(p.x,p.y,p.z,was.x,was.y,q.x,q.y,q.z,16,16,3,60)
     if closing and closing>=least and takeable(npc) then shove(c,ply,closing,was,now) end
    end
   end
  end
 end
end
-- What the shapes' collisions said since the last tick. A character that plays its own animation adds up what
-- props push into it and is handed to the engine at a hard enough touch; and whatever hits a character's shapes
-- hard enough hurts it (its box is out of the physics, so the game no longer says so itself).
local shaped=false
local weak={__mode='k'}
local function hurt(owner,c,st,t,scale,now)
 if t.other:IsPlayer() or t.other:IsNPC() or t.other.MMDHLActivePart then return end
 local target=st and st.ent or owner
 if not IsValid(target) or (st and not st.id) then return end
 local weight=(st and st.bind.weight) or (c and c.weight) or 50
 -- By the speed the thing itself came at, and no more than the two closed at: a character that walks into a thing
 -- that stands, or is thrown against one, is not hurt here.
 local amount=M.ImpactDamage(math.min(t.speed,t.was:Length()),t.mass,weight,scale)
 if amount<1 then return end
 -- Once per meeting, by its hardest touch: a thing touches several shapes at once and for several ticks, a hand a
 -- tick before the chest, and the character it hurts may change faces meanwhile (the NPC, then the body that stands
 -- in for it). The shapes are the same ones throughout.
 local met=t.set.hurt if not met then met=setmetatable({},weak) t.set.hurt=met end
 local m=met[t.other]
 if m and m.at+M.IMPACT_AGAIN>now then
  m.at=now
  if amount<m.amount+1 then return end
  amount,m.amount=amount-m.amount,amount
 else met[t.other]={at=now,amount=amount} end
 local d=DamageInfo()
 local attacker=t.other.GetPhysicsAttacker and t.other:GetPhysicsAttacker(5)
 if not IsValid(attacker) and t.other:IsVehicle() then attacker=t.other:GetDriver() end
 d:SetDamage(amount) d:SetDamageType(t.other:IsVehicle() and bit.bor(DMG_CRUSH,DMG_VEHICLE) or DMG_CRUSH)
 d:SetAttacker(IsValid(attacker) and attacker or t.other) d:SetInflictor(t.other)
 d:SetDamagePosition(t.pos) d:SetDamageForce(t.was*t.mass)
 shaped=true
 local ok,err=pcall(target.TakeDamageInfo,target,d)
 shaped=false
 if not ok then fail('an impact',err) end
end
local function touches(now)
 local list=B.touches
 local n=#list if n==0 then return end
 local touch,scale=setting('touch',15),setting('impact',100)/100
 local debugTouches=setting('debug',0)~=0
 for k=1,n do
  local t=list[k] list[k]=nil
  local set,other=t.set,t.other
  local owner=set.owner
  if not set.gone and IsValid(owner) and IsValid(other) and t.mass>0 then
   local c=chars[owner]
   local st=byNPC[owner] or actors[owner]
   if debugTouches then
    say(st,'touch: shape %d (%s) by %s of %.0f kg at %.0f, its velocity %.0f %.0f %.0f -> %.0f %.0f %.0f',t.index,tostring(set.want),other:GetClass(),t.mass,t.speed,
     t.was.x,t.was.y,t.was.z,t.now.x,t.now.y,t.now.z)
   end
   if c and not st and touch>0 then
    local lost=M.TouchImpulse(t.mass,t.was.x,t.was.y,t.was.z,t.now.x,t.now.y,t.now.z)
    if lost>0 then
     c.felt=M.Touch(c.felt,now-(c.feltAt or now),lost)
     -- What the prop lost is what the body is owed, should the engine take it.
     if c.push and now-(c.feltAt or 0)<.3 then c.push:Add((t.was-t.now)*t.mass) else c.push=(t.was-t.now)*t.mass end
     c.feltAt=now c.pushAt=t.pos
     if c.felt>=touch then c.take=true end
    end
   end
   if scale>0 then hurt(owner,c,st,t,scale,now) end
  end
 end
 for npc,c in pairs(chars) do
  if c.take then
   c.take=nil
   if IsValid(npc) and not byNPC[npc] and takeable(npc) then
    local felt=c.felt
    local st=takeNPC(c)
    if st then st.hitAt=now say(st,'touched hard enough: %.1f N s',felt) end
   end
  end
 end
end
-- The characters that play their own animation: who carries shapes (chosen twice a second), the shapes on their
-- bones, what touched them, and who ran into them.
local function idle(now)
 if now>=(M.nextPick or 0) then M.nextPick=now+.5 pickShapes() end
 local dt=engine.TickInterval()
 for npc,c in pairs(chars) do
  if c.set and IsValid(npc) and not byNPC[npc] then B.Work(c.set) B.Follow(c.set,npc,c.bones,dt) end
 end
 touches(now)
 shoves(now)
end

-- The tick --------------------------------------------------------------------------------------------------------
local decide={}
-- For tests: M.Profile(true) starts adding up the seconds each part of the tick takes, M.Profile() returns them.
local prof
function M.Profile(on) if on==true then prof={before=0,step=0,pose=0,place=0,state=0,idle=0,ticks=0} elseif on==false then prof=nil end return prof end
local function options()
 decide.settle,decide.least,decide.rise,decide.limp,decide.quiet,decide.down=M.SETTLE_TIME,M.LEAST_TIME,M.RISE_TIME,M.LIMP_TIME,M.QUIET_TIME,M.DOWN_TIME
 return decide
end
local function before(st,now)
 local hips=st.hips
 if (M.PatchStale(st.patch,hips.x,hips.y,hips.z,now) and now-(st.patch and st.patch.at or 0)>=M.PATCH_EVERY) then
  local ok,why=sample(st,hips.x,hips.y,hips.z,now)
  if not ok then say(st,'ground: %s',tostring(why)) end
 end
 if st.steadyUntil and now>=st.steadyUntil then st.steadyUntil=nil N.Unleash(st.id,-1) end
 pulled(st,now)
 if st.phase=='rise' and not st.clip then
  -- Helped up by its chest: the leash shortens until the chest is at standing height (the engine takes no leash of
  -- no length).
  local left=math.max(st.riseFrom-(now-st.phaseAt)*M.RISE_SPEED/.0254,1)
  N.Leash(st.id,10,nil,nil,nil,nil,nil,nil,left)
 end
 -- What the game's physics did to the body's shapes since the last tick is the engine's body's now.
 local set=st.set
 if set and not B.Whole(set) then st.set=nil set=nil end
 if set then
  B.Work(set)
  local centres=B.Centres(set) if centres then N.Centres(st.id,centres) end
  local total=N.Feel(st.id,B.Read(set,seenOut),M.FEEL_GATE,M.FEEL_TURN)
  if total and total>2 then st.hitAt=now st.felt=total if st.phase=='return' then resume(st) end end
 end
end
local function after(st,now,o)
 local ent=st.ent
 local t0=prof and SysTime()
 if not N.Pose(st.id,poseOut) then release(st,'no pose') return end
 local shown=poseOut
 if st.phase=='return' then
  local k=(now-st.phaseAt)/math.max(st.returnFor or .35,.01)
  if k>=1 then handBack(st,'steady',true) return end
  shown=M.Blend(st.returnFrom,st.returnTo,k*k*(3-2*k),blendOut)
  local kept=st.shown or {} st.shown=kept
  for n=1,108 do kept[n]=shown[n] end
 elseif st.blendAt then
  -- Just helped up: the picture is between the pose it hung in and the pose the engine has.
  local k=(now-st.blendAt)/M.BLEND_TIME
  if k>=1 then st.blendAt=nil else shown=M.Blend(st.blendFrom,poseOut,k*k*(3-2*k),blendOut) end
 end
 for i=0,17 do
  local p=st.bodies[i]
  if not IsValid(p) then release(st,'a body went') return end
  local k=i*6
  vec:SetUnpacked(shown[k+1],shown[k+2],shown[k+3]) ang:SetUnpacked(shown[k+4],shown[k+5],shown[k+6])
  -- Placed with its motion off: Source passes the new place on to the bones and the clients as it is. Something may
  -- have set a body moving since (a tool that unfreezes what it touches): it is placed, not simulated.
  if p:IsMotionEnabled() then p:EnableMotion(false) end
  p:SetPos(vec,true) p:SetAngles(ang)
  if p:IsAsleep() then p:Wake() end
 end
 -- The shapes go where the picture is.
 local set=st.set
 if set and not set.gone and N.Drive(st.id,sendOut,engine.TickInterval(),shown~=poseOut and shown or nil,M.SHAPE_SPEED,M.SHAPE_FAR) then
  B.Send(set,sendOut,shown)
 end
 local t1=prof and SysTime()
 st.hips:SetUnpacked(poseOut[1],poseOut[2],poseOut[3])
 local npc=st.npc
 if npc then
  -- The waiting NPC keeps its middle where the body's hips are (what aims at the NPC aims at the body), so one whose
  -- body lies has its feet under the floor: it is frozen, not solid and not seen.
  if not IsValid(npc) then st.npc=nil
  elseif st.phase~='return' then vec:SetUnpacked(poseOut[1],poseOut[2],poseOut[3]-st.bind.hips-st.bind.ankle) npc:SetPos(vec) end
 end
 if not N.State(st.id,stateOut,setting('getup',2)) then release(st,'no state') return end
 local ground=st.riseGround
 if st.phase=='rise' or st.kind=='npc' or st.kind=='dummy' then
  ground=st.patch and groundUnder(poseOut[1],poseOut[2],poseOut[3]) or ground
 end
 st.upright=ground and (poseOut[3]-ground)/math.max(st.bind.hips+st.bind.ankle,1) or 0
 local what=M.Decide(st,stateOut,now,o)
 if prof then local t2=SysTime() prof.place=prof.place+(t1-t0) prof.state=prof.state+(t2-t1) end
 if what=='fault' then fail('a body',N.Broken(st.id)) if st.npc then handBack(st,'fault') else release(st,'fault') end
 elseif what=='release' then
  local corpse=st.corpse
  release(st,'at rest')
  local keep=setting('corpse_time',30)
  if corpse and keep>0 and IsValid(ent) and not GetConVar('ai_serverragdolls'):GetBool() then
   timer.Simple(keep,function() if IsValid(ent) and not actors[ent] then ent:Remove() end end)
  end
 elseif what=='down' then down(st,now)
 elseif what=='handback' then goBack(st,now)
 elseif what=='risen' then risen(st)
 elseif what=='rise_failed' then
  -- It did not come up: a living NPC is stood where it lies, a ragdoll brought to life lies on.
  if st.clip then N.GetUpStop(st.id) st.clip=nil end
  if st.npc then handBack(st,'helped up') else N.Unleash(st.id,-1) down(st,now) say(st,'stayed down') end
 end
 -- For reports: a body's first ticks, and whenever it is fast.
 if setting('debug',0)~=0 and actors[ent]==st and st.id then
  st.ticks=(st.ticks or 0)+1
  local S=M.S local speed=math.sqrt(stateOut[S.velX]^2+stateOut[S.velY]^2+stateOut[S.velZ]^2)
  if st.ticks<=10 or (speed>300 and st.ticks%10==0) then
   say(st,'tick %d: speed %.0f, hips %.0f %.0f %.0f, up %.2f, felt %.1f, phase %s',st.ticks,speed,poseOut[1],poseOut[2],poseOut[3],st.upright or 0,st.felt or 0,st.phase)
  end
 end
end
-- A body that lies as the game's own ragdoll: its NPC stays with it, and a living one gets up when it has lain slow.
local function lying(st,now)
 local hips=st.bodies[0]
 if not IsValid(hips) then forget(st) return end
 local at=hips:GetPos()
 local npc=st.npc
 if npc then
  if not IsValid(npc) then st.npc=nil
  else vec:SetUnpacked(at.x,at.y,at.z-st.bind.hips-st.bind.ankle) npc:SetPos(vec) end
 end
 if st.rested or st.dead then return end
 local ent=st.ent
 if M.DecideDown(st,hips:GetVelocity():Length(),now,setting('getup',2),ent:IsPlayerHolding()) then rise(st,now) end
end
-- A body whose tick failed: its NPC is put back, or it is let go as it is.
local function bail(st)
 if st.npc and IsValid(st.npc) then handBack(st,'error') else release(st,'error') end
end
local function tick()
 if not N then return end
 local now=CurTime() local o=options()
 local t0=prof and SysTime()
 idle(now)
 local ta=prof and SysTime()
 for ent,st in pairs(actors) do
  if not IsValid(ent) then forget(st)
  elseif st.id then local ok,err=pcall(before,st,now) if not ok then fail('a body',err) bail(st) end end
 end
 local t1=prof and SysTime()
 local stepped,why=N.Step(engine.TickInterval())
 if stepped==false then fail('the step',why) end
 if prof then local t2=SysTime() prof.idle=prof.idle+(ta-t0) prof.before=prof.before+(t1-ta) prof.step=prof.step+(t2-t1) prof.ticks=prof.ticks+1 end
 for ent,st in pairs(actors) do
  if IsValid(ent) then
   local ok,err
   if st.id then ok,err=pcall(after,st,now,o) else ok,err=pcall(lying,st,now) end
   if not ok then fail('a body',err) if actors[ent]==st then bail(st) end end
  end
 end
end

-- Hooks -----------------------------------------------------------------------------------------------------------
local function hitgroup(part)
 if part==12 or part==11 then return HITGROUP_HEAD elseif part>=7 and part<=10 then return HITGROUP_CHEST elseif part==0 then return HITGROUP_STOMACH
 elseif part>=13 and part<=16 then return HITGROUP_LEFTARM elseif part>=17 then return HITGROUP_RIGHTARM
 elseif part>=1 and part<=3 then return HITGROUP_LEFTLEG end
 return HITGROUP_RIGHTLEG
end
-- The engine's part a point on a body is nearest to: from the bodies' own places, so a body that lies as the game's
-- ragdoll answers too.
local function partAt(st,pos)
 if not readBodies(st,flatNow) then return 10 end
 return M.PART_OF_BODY[M.NearestBody(flatNow,pos.x,pos.y,pos.z)]
end
local function takeDamage(target,dmg)
 if target.MMDHLActivePart then return true end
 local st=actors[target]
 if st then
  -- A hit on a body. A living NPC's body passes it on to the NPC, whose health it is.
  local kind=M.Kind(dmg:GetDamageType()) if not kind then return end
  -- A body that lies as the game's own ragdoll takes the game's word for every bump against the map as a crushing
  -- hit: nothing that a character is hurt by (in the PoC one brought to life died of lying down).
  if not st.id and (kind=='crush' or kind=='fall') then
   local by=dmg:GetInflictor()
   if not IsValid(by) or by:IsWorld() or by==target then return end
  end
  local pos=damagePlace(st,dmg)
  local npc=st.npc
  if npc and IsValid(npc) then
   if kind=='shot' then hook.Run('ScaleNPCDamage',npc,hitgroup(partAt(st,pos)),dmg) end
   st.pending={kind=kind,pos=pos,force=dmg:GetDamageForce(),amount=dmg:GetDamage(),attacker=dmg:GetAttacker(),shaped=shaped}
   st.passing=true npc:TakeDamageInfo(dmg) st.passing=nil
   -- The NPC took it (PostEntityTakeDamage reacted) or refused it (god mode, a scripted NPC): then no reaction.
   st.pending=nil
  elseif st.kind=='dummy' and st.phase~='limp' and not st.dead then
   local amount=dmg:GetDamage()
   local health=200
   if st.full>0 then
    st.health=st.health-amount
    if kind=='shot' and setting('headshots',1)~=0 then
     local part=partAt(st,pos)
     if part==12 or part==11 then st.health=0 end
    end
    health=M.EngineHealth(st.health,st.full,setting('knockdown',35)/100)
   end
   if st.id then react(st,kind,pos,dmg:GetDamageForce(),amount,dmg:GetAttacker(),health,shaped)
   elseif health<=0 then
    -- Killed as it lay: it is the game's ragdoll already, and stays one.
    st.dead=true mark(target,nil) forget(st)
   else st.quietAt=nil end
  elseif st.phase=='limp' and st.id then
   react(st,kind,pos,dmg:GetDamageForce(),dmg:GetDamage(),dmg:GetAttacker(),0,shaped)
  end
  return
 end
 local waiting=byNPC[target]
 if waiting then
  -- A waiting NPC never leaves a body of its own: the driven one is its body.
  dmg:SetDamageType(bit.bor(dmg:GetDamageType(),DMG_REMOVENORAGDOLL))
  if not waiting.pending then
   -- Hurt directly (fire on it, a trigger): the body reacts at its middle.
   local kind=M.Kind(dmg:GetDamageType())
   if kind then waiting.pending={kind=kind,pos=damagePlace(waiting,dmg),force=dmg:GetDamageForce(),amount=dmg:GetDamage(),attacker=dmg:GetAttacker()} end
  end
  return
 end
 local mode=setting('npcs',2)
 if mode==0 or not target:IsNPC() or not takeable(target) then return end
 local kind=M.Kind(dmg:GetDamageType()) if not kind then return end
 local amount=dmg:GetDamage()
 if amount<setting('min_damage',0) or amount<=0 then return end
 if mode==1 and amount<target:Health() then return end
 local taken,why=takeNPC(chars[target])
 if not taken then say(nil,'an NPC stays on its animation: %s',tostring(why)) return end
 taken.pending={kind=kind,pos=dmg:GetDamagePosition(),force=dmg:GetDamageForce(),amount=amount,attacker=dmg:GetAttacker(),shaped=shaped}
 if taken.pending.pos:IsZero() then taken.pending.pos=taken.hips end
 dmg:SetDamageType(bit.bor(dmg:GetDamageType(),DMG_REMOVENORAGDOLL))
end
local function tookDamage(target,dmg,took)
 local st=byNPC[target] if not st then return end
 local pending=st.pending st.pending=nil
 if not pending then return end
 if not took and target:Health()>0 then return end
 if not st.id then st.quietAt=nil return end
 local health=M.EngineHealth(target:Health(),target:GetMaxHealth(),setting('knockdown',35)/100)
 react(st,pending.kind,pending.pos,pending.force,pending.amount,pending.attacker,health,pending.shaped)
end
local function killed(npc)
 local st=byNPC[npc]
 if st then died(st) return end
 local c=chars[npc]
 if c then dropShapes(c) chars[npc]=nil end
end
local function removed(ent)
 local st=byNPC[ent]
 if st then
  -- The NPC went without dying (undone, cleaned up): its body goes with it.
  byNPC[ent]=nil st.npc=nil
  local c=st.char st.char=nil
  if c then chars[ent]=nil c.set=nil end
  local rag=st.ent forget(st)
  if IsValid(rag) then rag:Remove() end
  return
 end
 local c=chars[ent]
 if c then chars[ent]=nil c.set=nil return end
 st=actors[ent]
 if st then
  -- Its place among the driven bodies goes with it (the state no longer names the entity below).
  local npc=st.npc
  actors[ent]=nil
  if st.id then if N then N.Free(st.id) end st.id=nil driven=math.max(driven-1,0) end
  unpull(st)
  st.ent=NULL
  if npc and IsValid(npc) then handBack(st,'its body was removed') else forget(st) end
 end
end

local function releaseAll(why)
 for _,st in pairs(actors) do
  if st.npc and IsValid(st.npc) then handBack(st,why) elseif IsValid(st.ent) then release(st,why) else forget(st) end
 end
 for k in pairs(actors) do actors[k]=nil end
 for k in pairs(byNPC) do byNPC[k]=nil end
 for npc,c in pairs(chars) do dropShapes(c) chars[npc]=nil end
 for ply in pairs(pulling) do if IsValid(ply) then ply:SetNW2Bool('MMDHLActivePulling',false) end pulling[ply]=nil end
 driven=0
end
M.ReleaseAll=releaseAll
function M.Driven() return actors end
function M.Characters() return chars end
function M.Waiting(npc) return byNPC[npc]~=nil end
-- Puts a waiting NPC back where its body is, now, and takes its shapes off: for an add-on that needs the NPC itself
-- (the Advanced MMD Animation Player before a dance starts, which gives a dancer shapes of its own). True when it
-- was waiting.
function M.HandBack(npc,why)
 local st=byNPC[npc]
 if st then handBack(st,why or 'asked') end
 local c=chars[npc]
 if c and c.set then dropShapes(c) end
 return st~=nil
end
-- Hands a living Model Hotloader NPC to the engine with no hit (for add-ons, and for tests). True when it was taken.
function M.TakeNPC(npc)
 if not (M.active and N and IsValid(npc) and npc:IsNPC()) then return false end
 manage(npc)
 if not takeable(npc) then return false end
 return takeNPC(chars[npc])~=nil
end

-- The switch ------------------------------------------------------------------------------------------------------
local HOOKS={
 {'Tick',tick},{'EntityTakeDamage',takeDamage},{'PostEntityTakeDamage',tookDamage},{'OnNPCKilled',killed},
 {'EntityRemoved',removed},{'OnEntityCreated',created},{'ShouldCollide',B.ShouldCollide},
 {'PhysgunPickup',physgun},{'OnPhysgunReload',reload},{'StartCommand',command},{'GravGunPunt',punt},
 {'GravGunPickupAllowed',pickup},{'AllowPlayerPickup',pickup},
 {'PreCleanupMap',function() releaseAll('cleanup') end},{'ShutDown',function() releaseAll('shutdown') end},
}
function M.SetActive(on)
 on=on==true
 if on==M.active then return end
 if on then
  local ok,why=load()
  if not ok then
   status(why)
   if why~='no_module' then fail('the engine',why) end
   return
  end
  M.active=true
  applySwitches()
  B.Register()
  for _,h in ipairs(HOOKS) do hook.Add(h[1],'MMDHL.Active',h[2]) end
  M.RegisterProperties()
  status('on')
 else
  M.active=false
  releaseAll('switched off')
  for _,h in ipairs(HOOKS) do hook.Remove(h[1],'MMDHL.Active') end
  for key,id in pairs(bodies) do if id and N then N.FreeBody(id) end bodies[key]=nil binds[key]=nil end
  B.Forget()
  if N then N.Close() end
  status('off')
 end
 net.Start('mmdhl_active') net.WriteBool(M.active) net.Broadcast()
end
cvars.AddChangeCallback('mmdhl_active_ragdoll',function(_,_,value) M.SetActive((tonumber(value) or 0)~=0) end,'MMDHL.Active')
for _,name in ipairs({'mmdhl_active_ragdoll_step_limit','mmdhl_active_ragdoll_headshots'}) do
 cvars.AddChangeCallback(name,function() if M.active then applySwitches() end end,'MMDHL.Active')
end
if switch:GetBool() then M.SetActive(true) end
