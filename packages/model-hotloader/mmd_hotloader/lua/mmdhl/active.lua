-- Active ragdolls in the game (ADR 0303): off by default. The arithmetic is active_model.lua; this drives Model
-- Hotloader ragdolls and living NPCs with it, on the game's own server (single player, or the listen server's host).
--
-- One switch, the server's mmdhl_active_ragdoll (0 by default, replicated). While it is 0 nothing here runs: no hook
-- (but a client's one-off read of the value at its first entity), no timer, no net message, the engine's module
-- (nldelirium, the package's delirium-physics part) is not even loaded, and no ragdoll, NPC or bone is touched. On:
--  * a living Model Hotloader NPC (a citizen, a Combine soldier) that is hit is handed to the engine: a ragdoll of its
--    carrier takes its place in its pose, the NPC itself waits hidden and frozen where the body is, and the engine
--    moves the body: it staggers, steps to keep its balance, falls and catches itself. Steady on its feet again, the
--    NPC is put back where the body stands and its AI carries on; fallen, it is helped back up after a while; killed
--    (hits on the body are the NPC's), the body plays out its fall, goes limp and is Source's ragdoll again;
--  * a Model Hotloader ragdoll a player picks Bring to life on (its right-click menu) stands up, keeps its balance
--    and reacts to shots, blows, blasts and props until it is put down or killed.
-- The engine moves a body with its own physics, in a world of its own: a patch of ground sampled round the body with
-- traces, and the props near it as moving boxes. The ragdoll's 18 bodies are placed where the engine has them each
-- tick, with their motion off, so Source's joints and the Dynamic Ragdoll Collision Joint leave the body alone while
-- it is driven (one system at a time per body) and take it again when it is let go.
-- Off again: every body is let go as it is, every waiting NPC put back, the hooks go and the engine closes.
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
 {'mmdhl_active_ragdoll_max','6',1,16,'Active ragdolls: the most bodies driven at once; a hit past it leaves the NPC to its animation'},
 {'mmdhl_active_ragdoll_corpse_time','30',0,600,'Active ragdolls: how long a killed NPC\'s body stays once it lies still, seconds, when the game keeps no corpses (0 keeps it)'},
 {'mmdhl_active_ragdoll_health','100',0,1000,'Active ragdolls: the health of a ragdoll brought to life (0: it cannot be killed)'},
 {'mmdhl_active_ragdoll_headshots','1',0,1,'Active ragdolls: 1 makes a shot to the head a kill'},
 {'mmdhl_active_ragdoll_step_limit','1',0,1,'Active ragdolls: 1 lets a push it cannot step out of in a few steps take a character down, as the engine\'s own game does; 0 keeps it stepping'},
 {'mmdhl_active_ragdoll_reactions','0',0,511,'Active ragdolls: the engine\'s extra reactions, added up (1 arms windmill, 2 curl up, 4 curl when shot at, 8 look at the hit, 16 ledges, 32 smart fall, 64 dodge, 128 walls, 256 arms out)'},
 {'mmdhl_active_ragdoll_debug','0',0,1,'Active ragdolls: 1 prints what each driven body does to the server\'s console'},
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
 -- The client only shows: the right-click entries (registered when the switch first goes on) and the settings.
 function M.SetActive(on)
  on=on==true
  if on==M.active then return end
  M.active=on
  if on then M.RegisterProperties() end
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
local N                      -- the engine's module (nldelirium), once loaded
local actors={}              -- [the driven ragdoll]=its state
local byNPC={}               -- [a waiting NPC]=the state of the body that stands in for it
local bodies,binds={},{}     -- per carrier (rig key): the engine's body, and M.Bind
local driven=0
local COND_FREEZE,COND_UNFREEZE=67,68
M.MOVER_RANGE,M.MOVERS,M.PATCH_REACH,M.PATCH_WALL,M.PATCH_EVERY=150,16,360,48,.15
M.RISE_SPEED,M.RISE_TIME,M.BLEND_TIME,M.LIMP_TIME,M.QUIET_TIME,M.LEAST_TIME,M.SETTLE_TIME=1.2,6,.25,12,1.5,.8,.7
M.STEADY_TIME,M.STEADY_REACH=.4,1.2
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
 N.Unleash(st.id,-1) N.StopTask(st.id) N.Send(st.id,'stopAllBehaviours') N.Relax(st.id,-1,-1)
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
 say(nil,'carrier %s: scale %.2f, %.1f kg; the ankles fitted %.2f units lower, the soles %.2f from the model\'s (%s)',tostring(key):sub(1,8),scale or 1,weight or 0,drop,
  bind.soleOff or 0,bind.soleMeasured and 'its foot hulls' or 'its lowest foot bone')
 return id,bind
end

local flatNow,flatBefore,poseOut,stateOut,blendOut={},{},{},{},{}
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
-- The world as it stands still: the map itself and the brush entities that do not move by physics. Props, NPCs and
-- players are the engine's moving boxes instead.
local function still(e) return e:GetSolid()==SOLID_BSP and e:GetMoveType()~=MOVETYPE_VPHYSICS end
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

-- Moving boxes ----------------------------------------------------------------------------------------------------
local function mover(st,e)
 if e==st.ent or e==st.npc or actors[e] or byNPC[e] or e.MMDVMDNPCCollider or e.MMDHLSceneExcluded then return false end
 -- What is not solid is no obstacle: a waiting or dying NPC's hull lies inside its own body, and a box inside a body
 -- throws it across the map (the first PoC run).
 if e:IsWorld() or not e:IsSolid() or e:GetSolid()==SOLID_NONE or e:IsWeapon() or IsValid(e:GetParent()) then return false end
 if e:IsNPC() and e:Health()<=0 then return false end
 if e:IsPlayer() then return e:Alive() and e:GetMoveType()~=MOVETYPE_NOCLIP and e:GetObserverMode()==OBS_MODE_NONE end
 if e:IsNPC() or e:IsVehicle() then return true end
 return e:GetMoveType()==MOVETYPE_VPHYSICS and e:GetClass()~='prop_ragdoll'
end
local function boxes(st,now)
 local hips=st.hips
 if now>=(st.scanAt or 0) then
  st.scanAt=now+.25
  local near=st.near or {} st.near=near
  for k in pairs(near) do near[k]=nil end
  local found=ents.FindInSphere(hips,M.MOVER_RANGE)
  if #found>M.MOVERS then table.sort(found,function(a,b) return a:GetPos():DistToSqr(hips)<b:GetPos():DistToSqr(hips) end) end
  for _,e in ipairs(found) do if #near<M.MOVERS and mover(st,e) then near[#near+1]=e end end
  if setting('debug',0)~=0 and #near~=(st.nearCount or 0) then
   st.nearCount=#near
   local names={} for k,e in ipairs(near) do names[k]=e:GetClass() end
   say(st,'%d moving boxes: %s',#near,table.concat(names,' '))
  end
 end
 local flat=st.flat or {} st.flat=flat
 local n=0
 for _,e in ipairs(st.near or {}) do
  if IsValid(e) then
   local mins,maxs=e:OBBMins(),e:OBBMaxs()
   local centre=e:LocalToWorld((mins+maxs)*.5) local a=e:GetAngles() local v=e:GetVelocity()
   local phys=e:GetPhysicsObject() local wx,wy,wz=0,0,0
   if IsValid(phys) and e:GetMoveType()==MOVETYPE_VPHYSICS then
    v=phys:GetVelocity() local w=phys:LocalToWorldVector(phys:GetAngleVelocity()) wx,wy,wz=w.x,w.y,w.z
   elseif e:IsPlayer() or e:IsNPC() then a=angle_zero end
   local k=n*16
   flat[k+1],flat[k+2],flat[k+3],flat[k+4],flat[k+5],flat[k+6]=centre.x,centre.y,centre.z,a.p,a.y,a.r
   flat[k+7],flat[k+8],flat[k+9]=(maxs.x-mins.x)*.5,(maxs.y-mins.y)*.5,(maxs.z-mins.z)*.5
   flat[k+10],flat[k+11],flat[k+12],flat[k+13],flat[k+14],flat[k+15]=v.x,v.y,v.z,wx,wy,wz
   flat[k+16]=e:IsVehicle() and 0 or (e:IsPlayerHolding() and 17 or 1)
   n=n+1
  end
 end
 for k=#flat,n*16+1,-1 do flat[k]=nil end
 if n>0 or st.boxed then local ok,why=N.Boxes(st.id,flat) if not ok then say(st,'boxes: %s',tostring(why)) end end
 st.boxed=n>0
end

-- Taking and letting go -------------------------------------------------------------------------------------------
local function mark(ent,kind)
 ent:SetNW2Bool('MMDHLActiveDriven',kind~=nil) ent:SetNW2String('MMDHLActiveKind',kind or '')
 ent.MMDHLActive=kind~=nil or nil
end
local function forget(st)
 if st.id and N then N.Free(st.id) end
 st.id=nil
 if actors[st.ent]==st then actors[st.ent]=nil driven=math.max(driven-1,0) end
 if st.npc and byNPC[st.npc]==st then byNPC[st.npc]=nil end
end
-- Lets a body go as it is: Source's ragdoll again, moving as the engine had it.
local function release(st,why)
 local ent=st.ent
 if IsValid(ent) then
  local moving=st.id and N and N.Motion(st.id,poseOut)
  for i=0,17 do
   local p=st.bodies[i]
   if IsValid(p) then
    p:EnableMotion(true)
    if moving then
     local k=i*6
     vec:SetUnpacked(poseOut[k+1],poseOut[k+2],poseOut[k+3]) p:SetVelocityInstantaneous(vec)
     vec:SetUnpacked(poseOut[k+4],poseOut[k+5],poseOut[k+6]) p:SetAngleVelocityInstantaneous(p:WorldToLocalVector(vec))
    end
    p:Wake()
   end
  end
  mark(ent,nil)
 end
 say(st,'let go (%s)',tostring(why))
 forget(st)
end
M.Release=function(ent,why) local st=actors[ent] if st then release(st,why or 'asked') end end

-- Hands a ragdoll to the engine as it is now. kind: 'npc', 'dummy' or 'corpse'; velocity: how the whole body moves
-- (a walking NPC's), else each body's own. Returns its state or nil, reason.
local function take(ent,kind,velocity)
 if actors[ent] then return actors[ent] end
 if not M.Carrier(ent) then return nil,'not a carrier' end
 if driven>=setting('max',6) then return nil,'too many' end
 local rig=mmdhl.GetRig(ent) if not istable(rig) then return nil,'no rig' end
 local body,bind=bodyFor(rig) if not body then return nil,'no body' end
 local st={ent=ent,kind=kind,phase='react',bodies={},bind=bind,born=CurTime(),phaseAt=CurTime()}
 for i=0,17 do st.bodies[i]=ent:GetPhysicsObjectNum(i) end
 if not readBodies(st,flatNow) then return nil,'a body is missing' end
 local dt=engine.TickInterval()
 for i=0,17 do
  local v=velocity or st.bodies[i]:GetVelocity() local k=i*6
  flatBefore[k+1],flatBefore[k+2],flatBefore[k+3]=flatNow[k+1]-v.x*dt,flatNow[k+2]-v.y*dt,flatNow[k+3]-v.z*dt
  flatBefore[k+4],flatBefore[k+5],flatBefore[k+6]=flatNow[k+4],flatNow[k+5],flatNow[k+6]
 end
 local id,why=N.Spawn(body,flatNow,flatBefore,dt,math.Rand(0,1))
 if not id then return nil,why end
 st.id=id
 st.hips=st.bodies[0]:GetPos()
 local ok,err=sample(st,st.hips.x,st.hips.y,st.hips.z,CurTime())
 if not ok then N.Free(id) return nil,err end
 N.Strength(id,setting('strength',100)/100)
 local reactions=setting('reactions',0) if reactions~=0 then N.Reactions(id,reactions) end
 -- Source's hold on the bodies ends here; the Dynamic Ragdoll Collision Joint lets go of a body it had.
 if mmdhl.anatomy and mmdhl.anatomy.Untrack then mmdhl.anatomy.Untrack(ent) end
 for i=0,17 do st.bodies[i]:EnableMotion(false) end
 actors[ent]=st driven=driven+1
 mark(ent,kind)
 if setting('debug',0)~=0 and N.Pose(id,poseOut) then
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

-- Hits ------------------------------------------------------------------------------------------------------------
-- The engine's reaction to a hit. health: what the character has left on the engine's scale (0 a kill).
local function react(st,kind,pos,force,amount,attacker,health)
 local id=st.id if not id then return end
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
 elseif kind=='crush' then
  local dir=force:GetNormalized()
  if dir:LengthSqr()>.5 then local ns=M.BlowImpulse(force:Length(),amount,scale) N.Push(id,pos.x,pos.y,pos.z,dir.x*ns,dir.y*ns,dir.z*ns) end
 end
 if health<=0 then
  -- A killing shot has the engine's own dying reaction; anything else drops the body limp.
  if kind~='shot' then limp(st) end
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
 local pos=dmg:GetDamagePosition()
 if pos:IsZero() or pos:DistToSqr(st.hips)>250000 then
  local inflictor=dmg:GetInflictor()
  pos=IsValid(inflictor) and inflictor:GetPos():DistToSqr(st.hips)<4000000 and inflictor:WorldSpaceCenter() or st.hips
 end
 return pos
end

-- Living NPCs -----------------------------------------------------------------------------------------------------
local function takeable(npc)
 if not (npc:IsNPC() and mmdhl.IsMMD(npc)) then return false end
 local class=npc:GetClass() if class~='npc_citizen' and class~='npc_combine_s' then return false end
 if npc:Health()<=0 or byNPC[npc] or IsValid(npc:GetParent()) then return false end
 -- A dancer keeps dancing (the Advanced MMD Animation Player moves it; its own table says so from the tick the dance
 -- starts, its networked flag a tick later), and a character posed by hand stays posed.
 if npc:GetNW2Bool('MMDVMDNPCDancing',false) or npc.MMDVMDNPCProxy then return false end
 if MMDVMDNPC and istable(MMDVMDNPC.Playbacks) and MMDVMDNPC.Playbacks[npc] then return false end
 if hook.Run('MMDHLActiveCanTake',npc)==false then return false end
 return true
end
local function hideNPC(st)
 local npc=st.npc if not IsValid(npc) then return end
 npc:SetNoDraw(true) npc:DrawShadow(false)
 local w=npc:GetActiveWeapon() if IsValid(w) then st.weapon=w st.weaponHidden=w:GetNoDraw() w:SetNoDraw(true) end
end
local function takeNPC(npc)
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
 st.npc=npc byNPC[npc]=st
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
-- Puts the NPC back where the body stands and ends the body.
local function handBack(st,why)
 local npc,rag=st.npc,st.ent
 if st.npc and byNPC[st.npc]==st then byNPC[st.npc]=nil end
 if IsValid(npc) then
  local at=IsValid(rag) and st.bodies[0]:GetPos() or npc:GetPos()
  local yaw=npc:GetAngles().y
  if IsValid(rag) and st.id and N.Pose(st.id,poseOut) then
   -- The character's forward now, from its hips.
   yaw=M.Facing(st.bind,poseOut[4],poseOut[5],poseOut[6]) or yaw
  end
  local z=groundUnder(at.x,at.y,at.z) or at.z-st.bind.hips-st.bind.ankle
  npc:SetPos(Vector(at.x,at.y,z+1)) npc:SetAngles(Angle(0,yaw,0))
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
  hook.Run('MMDHLActiveReturned',npc,why)
 end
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
-- The NPC of a driven body died: the body is its corpse now.
local function died(st)
 local npc,rag=st.npc,st.ent
 if st.npc and byNPC[st.npc]==st then byNPC[st.npc]=nil end
 st.npc=nil st.kind='corpse'
 -- The game says an NPC died before it says the hit landed: the hit that killed it is reacted to here.
 local pending=st.pending st.pending=nil
 if pending and st.id then M.React(st,pending.kind,pending.pos,pending.force,pending.amount,pending.attacker,0) end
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
 end
 say(st,'its NPC died')
end

-- Getting up ------------------------------------------------------------------------------------------------------
-- A character that lies and lives is helped up: Half-Life 2's characters have no animation for it, and the engine's
-- own get-ups are animations too. A leash on its chest is reeled in to where its chest is when it stands (rise); up,
-- the body gets a fresh agent standing where it hangs, facing as its hips face, and the picture is faded from the
-- hanging pose to the standing one (risen). The fresh agent is what makes it stay up: the engine's balance does not
-- hold a body it has already lost (the module's Renew: 3 of 24 helped-up bodies stayed up without, 23 with). For its
-- first moment the fresh agent is held by the chest where it stands (45 of 48 stayed up without the hold, 48 with).
local function rise(st)
 local id=st.id local bind=st.bind
 local hips=st.bodies[0]:GetPos()
 local ground=groundUnder(hips.x,hips.y,hips.z) or hips.z
 local chest=bind.frames[2][3]-bind.sole
 local anchor=Vector(hips.x,hips.y,ground+chest+2)
 local at=st.bodies[2]:GetPos()
 N.StopTask(id) N.Send(id,'stopAllBehaviours')
 N.Leash(id,10,at.x,at.y,at.z,anchor.x,anchor.y,anchor.z,at:Distance(anchor))
 st.phase='rise' st.phaseAt=CurTime() st.riseFrom=at:Distance(anchor) st.riseAnchor=anchor st.riseGround=ground
 say(st,'getting up')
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
  st.held=nil
 end
 N.Balance(id)
 if ok then
  -- Held by the chest where it stands while the balance finds its feet (before: the tick lets go).
  local k=2*6
  N.Leash(id,10,flatNow[k+1],flatNow[k+2],flatNow[k+3],flatNow[k+1],flatNow[k+2],flatNow[k+3],M.STEADY_REACH)
  st.steadyUntil=now+M.STEADY_TIME
 end
 st.phase='react' st.phaseAt=now st.hitAt=now st.quietAt=nil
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
 st.health=setting('health',100) st.full=st.health
 N.Balance(st.id)
 hook.Run('MMDHLActiveWoken',ent,ply)
 return true
end
function M.Rest(ent)
 local st=actors[ent] if not (st and st.kind=='dummy' and st.id) then return false end
 limp(st)
 st.phase='limp' st.phaseAt=CurTime() st.quietAt=nil st.rested=true
 return true
end

-- The tick --------------------------------------------------------------------------------------------------------
local decide={}
local held
-- For tests: M.Profile(true) starts adding up the seconds each part of the tick takes, M.Profile() returns them.
local prof
function M.Profile(on) if on==true then prof={before=0,step=0,pose=0,place=0,state=0,ticks=0} elseif on==false then prof=nil end return prof end
-- How a body is placed (for tests; 3 is what ships): 1 motion on, place, motion off, wake; 2 place and wake;
-- 3 place only. The second PoC run: the client follows all three, and 1 costs twelve times the others (0.99 ms a
-- body a tick against 0.08).
M.PLACE=3
local function options()
 decide.settle,decide.least,decide.rise,decide.limp,decide.quiet=M.SETTLE_TIME,M.LEAST_TIME,M.RISE_TIME,M.LIMP_TIME,M.QUIET_TIME
 return decide
end
local function before(st,now)
 local hips=st.hips
 if (M.PatchStale(st.patch,hips.x,hips.y,hips.z,now) and now-(st.patch and st.patch.at or 0)>=M.PATCH_EVERY) then
  local ok,why=sample(st,hips.x,hips.y,hips.z,now)
  if not ok then say(st,'ground: %s',tostring(why)) end
 end
 boxes(st,now)
 if st.steadyUntil and now>=st.steadyUntil then st.steadyUntil=nil if not st.held then N.Unleash(st.id,-1) end end
 if st.held then held(st,now) end
 if st.phase=='rise' then
  -- The leash shortens: the chest is drawn up to standing height (the engine takes no leash of no length).
  local left=math.max(st.riseFrom-(now-st.phaseAt)*M.RISE_SPEED/.0254,1)
  N.Leash(st.id,10,nil,nil,nil,nil,nil,nil,left)
 end
end
local function after(st,now,o)
 local ent=st.ent
 local t0=prof and SysTime()
 if not N.Pose(st.id,poseOut) then release(st,'no pose') return end
 local shown=poseOut
 if st.blendAt then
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
  -- have set a body moving since (the physics gun unfreezes what it grabs): it is placed, not simulated.
  if M.PLACE==1 then p:EnableMotion(true) p:SetPos(vec,true) p:SetAngles(ang) p:EnableMotion(false) p:Wake()
  elseif M.PLACE==2 then p:SetPos(vec,true) p:SetAngles(ang) p:Wake()
  else if p:IsMotionEnabled() then p:EnableMotion(false) end p:SetPos(vec,true) p:SetAngles(ang) end
 end
 local t1=prof and SysTime()
 st.hips:SetUnpacked(poseOut[1],poseOut[2],poseOut[3])
 local npc=st.npc
 if npc then
  if not IsValid(npc) then st.npc=nil
  else vec:SetUnpacked(poseOut[1],poseOut[2],poseOut[3]-st.bind.hips-st.bind.ankle) npc:SetPos(vec) end
 end
 if not N.State(st.id,stateOut,setting('getup',2)) then release(st,'no state') return end
 local ground=st.riseGround
 if st.phase=='rise' or st.kind=='npc' then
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
 elseif what=='handback' then handBack(st,'steady')
 elseif what=='rise' then rise(st)
 elseif what=='risen' then risen(st)
 elseif what=='rise_failed' then
  -- It did not come up: a living NPC is stood where it lies, a ragdoll brought to life lies on.
  if st.npc then handBack(st,'helped up') else N.Unleash(st.id,-1) st.phase='react' st.phaseAt=now say(st,'stayed down') end
 end
 -- For reports: a body's first ticks, and whenever it is fast.
 if setting('debug',0)~=0 and actors[ent]==st then
  st.ticks=(st.ticks or 0)+1
  local S=M.S local speed=math.sqrt(stateOut[S.velX]^2+stateOut[S.velY]^2+stateOut[S.velZ]^2)
  if st.ticks<=10 or (speed>300 and st.ticks%10==0) then
   say(st,'tick %d: speed %.0f, hips %.0f %.0f %.0f, up %.2f, boxes %d, phase %s',st.ticks,speed,poseOut[1],poseOut[2],poseOut[3],st.upright or 0,st.near and #st.near or 0,st.phase)
  end
 end
end
local function tick()
 if not N then return end
 local now=CurTime() local o=options()
 local t0=prof and SysTime()
 for ent,st in pairs(actors) do
  if not IsValid(ent) then forget(st)
  else local ok,err=pcall(before,st,now) if not ok then fail('a body',err) release(st,'error') end end
 end
 local t1=prof and SysTime()
 local stepped,why=N.Step(engine.TickInterval())
 if stepped==false then fail('the step',why) end
 if prof then local t2=SysTime() prof.before=prof.before+(t1-t0) prof.step=prof.step+(t2-t1) prof.ticks=prof.ticks+1 end
 for ent,st in pairs(actors) do
  if IsValid(ent) and st.id then
   local ok,err=pcall(after,st,now,o)
   if not ok then fail('a body',err) if actors[ent]==st then release(st,'error') end end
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
local function takeDamage(target,dmg)
 local st=actors[target]
 if st then
  -- A hit on a driven body. A living NPC's body passes it on to the NPC, whose health it is.
  local kind=M.Kind(dmg:GetDamageType()) if not kind then return end
  local pos=damagePlace(st,dmg)
  local npc=st.npc
  if npc and IsValid(npc) then
   if kind=='shot' then
    local part=N.NearestPart(st.id,pos.x,pos.y,pos.z)
    if part then hook.Run('ScaleNPCDamage',npc,hitgroup(part),dmg) end
   end
   st.pending={kind=kind,pos=pos,force=dmg:GetDamageForce(),amount=dmg:GetDamage(),attacker=dmg:GetAttacker()}
   st.passing=true npc:TakeDamageInfo(dmg) st.passing=nil
   -- The NPC took it (PostEntityTakeDamage reacted) or refused it (god mode, a scripted NPC): then no reaction.
   st.pending=nil
  elseif st.kind=='dummy' and st.phase~='limp' then
   local amount=dmg:GetDamage()
   local health=200
   if st.full>0 then
    st.health=st.health-amount
    if kind=='shot' and setting('headshots',1)~=0 then
     local part=N.NearestPart(st.id,pos.x,pos.y,pos.z)
     if part==12 or part==11 then st.health=0 end
    end
    health=M.EngineHealth(st.health,st.full,setting('knockdown',35)/100)
   end
   react(st,kind,pos,dmg:GetDamageForce(),amount,dmg:GetAttacker(),health)
  elseif st.phase=='limp' then
   react(st,kind,pos,dmg:GetDamageForce(),dmg:GetDamage(),dmg:GetAttacker(),0)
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
 local taken,why=takeNPC(target)
 if not taken then say(nil,'an NPC stays on its animation: %s',tostring(why)) return end
 taken.pending={kind=kind,pos=dmg:GetDamagePosition(),force=dmg:GetDamageForce(),amount=amount,attacker=dmg:GetAttacker()}
 if taken.pending.pos:IsZero() then taken.pending.pos=taken.hips end
 dmg:SetDamageType(bit.bor(dmg:GetDamageType(),DMG_REMOVENORAGDOLL))
end
local function tookDamage(target,dmg,took)
 local st=byNPC[target] if not st then return end
 local pending=st.pending st.pending=nil
 if not (pending and st.id) then return end
 if not took and target:Health()>0 then return end
 local health=M.EngineHealth(target:Health(),target:GetMaxHealth(),setting('knockdown',35)/100)
 react(st,pending.kind,pending.pos,pending.force,pending.amount,pending.attacker,health)
end
local function killed(npc) local st=byNPC[npc] if st then died(st) end end
local function removed(ent)
 local st=byNPC[ent]
 if st then
  -- The NPC went without dying (undone, cleaned up): its body goes with it.
  byNPC[ent]=nil st.npc=nil
  local rag=st.ent forget(st)
  if IsValid(rag) then rag:Remove() end
  return
 end
 st=actors[ent]
 if st then
  -- Its place among the driven bodies goes with it (counted here: the state no longer names the entity below).
  local npc=st.npc
  actors[ent]=nil driven=math.max(driven-1,0)
  st.ent=NULL
  if npc and IsValid(npc) then handBack(st,'its body was removed') else forget(st) end
 end
end
-- The physics gun holds a driven body by a leash, since its bodies do not move by Source's physics.
local function pickedUp(ply,ent)
 local st=actors[ent] if not (st and st.id) then return end
 local tr=ply:GetEyeTrace()
 local at=tr.Entity==ent and tr.HitPos or st.hips
 local part=N.NearestPart(st.id,at.x,at.y,at.z) or 10
 -- The hold that steadies a character just helped up ends here: the gun's leash is the only one.
 if st.steadyUntil then st.steadyUntil=nil N.Unleash(st.id,-1) end
 st.held={ply=ply,part=part,reach=ply:EyePos():Distance(at)}
 N.Leash(st.id,part,at.x,at.y,at.z,at.x,at.y,at.z,2)
 if st.phase=='rise' then st.phase='react' st.phaseAt=CurTime() end
end
local function dropped(_,ent)
 local st=actors[ent] if not (st and st.held and st.id) then return end
 N.Unleash(st.id,st.held.part) st.held=nil st.hitAt=CurTime()
end
function held(st,now)
 local h=st.held
 if not IsValid(h.ply) then N.Unleash(st.id,h.part) st.held=nil return end
 local to=h.ply:EyePos()+h.ply:GetAimVector()*h.reach
 N.Leash(st.id,h.part,nil,nil,nil,to.x,to.y,to.z,2) st.hitAt=now
end
local function freeze(_,_,ent) if actors[ent] then return false end end
-- Not picked up by hand (the use key; VR's hands ask the same question): the hold would pull at bodies that are
-- placed, not simulated. The physics gun holds a driven body by a leash instead (pickedUp).
local function pickup(_,ent) if actors[ent] then return false end end
local function punt(ply,ent)
 local st=actors[ent] if not (st and st.id) then return end
 local tr=ply:GetEyeTrace() local at=tr.Entity==ent and tr.HitPos or st.hips
 local dir=ply:GetAimVector() local ns=90*setting('force',100)/100
 N.Push(st.id,at.x,at.y,at.z,dir.x*ns,dir.y*ns,dir.z*ns) st.hitAt=CurTime()
end

local function releaseAll(why)
 for _,st in pairs(actors) do
  if st.npc and IsValid(st.npc) then handBack(st,why) elseif IsValid(st.ent) then release(st,why) else forget(st) end
 end
 for k in pairs(actors) do actors[k]=nil end
 for k in pairs(byNPC) do byNPC[k]=nil end
 driven=0
end
M.ReleaseAll=releaseAll
function M.Driven() return actors end
function M.Waiting(npc) return byNPC[npc]~=nil end
-- Puts a waiting NPC back where its body is, now: for an add-on that needs the NPC itself (the Advanced MMD Animation
-- Player before a dance starts). True when it was waiting.
function M.HandBack(npc,why) local st=byNPC[npc] if not st then return false end handBack(st,why or 'asked') return true end
-- Hands a living Model Hotloader NPC to the engine with no hit (for add-ons, and for tests). True when it was taken.
function M.TakeNPC(npc) if not (M.active and N and IsValid(npc) and npc:IsNPC() and takeable(npc)) then return false end return takeNPC(npc)~=nil end

-- The switch ------------------------------------------------------------------------------------------------------
local HOOKS={
 {'Tick',tick},{'EntityTakeDamage',takeDamage},{'PostEntityTakeDamage',tookDamage},{'OnNPCKilled',killed},
 {'EntityRemoved',removed},{'OnPhysgunPickup',pickedUp},{'PhysgunDrop',dropped},
 {'OnPhysgunFreeze',freeze},{'GravGunPunt',punt},{'AllowPlayerPickup',pickup},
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
  for _,h in ipairs(HOOKS) do hook.Add(h[1],'MMDHL.Active',h[2]) end
  M.RegisterProperties()
  status('on')
 else
  M.active=false
  releaseAll('switched off')
  for _,h in ipairs(HOOKS) do hook.Remove(h[1],'MMDHL.Active') end
  for key,id in pairs(bodies) do if id and N then N.FreeBody(id) end bodies[key]=nil binds[key]=nil end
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
