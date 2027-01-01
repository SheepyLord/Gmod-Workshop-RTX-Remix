-- Scenarios inserted at the dispatch point of hotloader_life_harness.lua.
local function dropScene()
 waterWorld()
 local M=dofile(folder..'/active_model.lua')
 local driven={}
 local q={scale=100,calls={},heads=0}
 function M.Setting(k,default) if k=='impact' then return q.scale end return default end
 function M.Driven() return driven end
 function V:Cross(v) return Vector(self.y*v.z-self.z*v.y,self.z*v.x-self.x*v.z,self.x*v.y-self.y*v.x) end
 function util.GetSurfacePropName(i) return ({'concrete','rubber','wood'})[i] end
 local life=serverSide({times=true})
 -- The isolated module can be exercised before the shared entry points
 -- are assembled. In the package use both production hooks instead.
 local wired=mmdhl.Landing~=nil
 local L=mmdhl.Landing or dofile(folder..'/life_landing.lua')
 q.headDecision=life.HeadFaint
 function life.HeadFaint(p,now) q.heads=q.heads+1 end
 q.player=you()
 local world=E.new('worldspawn')
 function world:IsWorld() return true end
 function game.GetWorld() return world end
 function DamageInfo()
  local d={}
  for _,k in ipairs({'Damage','DamageType','Attacker','Inflictor','DamageForce','DamagePosition'}) do
   d['Set'..k]=function(self,x) self[k]=x end
   d['Get'..k]=function(self) return self[k] end
  end
  function d:GetReportedPosition() return Vector() end
  return d
 end
 function q.make(mode)
  local ent=ragdoll({rig=rig})
  for i=0,17 do
   local ph=ent.bodies[i]
   function ph:GetPos() return ent.pos+Vector(0,0,HEIGHT[i+1]) end
   function ph:LocalToWorldVector(v) return v end
  end
  comes(ent,'ragdoll') pass(.15)
  local p=life.cast[ent]
  if mode then life.SetRest(p,mode) end
  function ent:TakeDamageInfo(d)
   q.calls[#q.calls+1]=d
   if q.block then return end
   if q.half then d:SetDamage(d:GetDamage()*.5) end
   if wired then hook.Run('PostEntityTakeDamage',self,d,not q.veto)
   else L.Observed(self,d,not q.veto,nil,p) end
  end
  return ent,p
 end
 function q.platform(mass)
  local e=E.new('prop_physics')
  local ph=body(false)
  e.bodies[0]=ph
  function ph:LocalToWorldVector(v) return v end
  function ph:GetMass() return mass or 55 end
  return e
 end
 function q.row(e,i,v,other,velocity,material)
  return {HitNormal=Vector(0,0,-1),HitPos=Vector(),HitEntity=other or world,PhysObject=e.bodies[i],
    HitObject=other and other:GetPhysicsObject(),OurOldVelocity=Vector(0,0,-v),TheirOldVelocity=velocity,
    Speed=v,TheirSurfaceProps=material or 1}
 end
 function q.touch(e,i,v,other,velocity,material)
  local d=q.row(e,i,v,other,velocity,material)
  if driven[e] then return L.Contact(driven[e],d,i) end
  if wired then life.Collided(e,d) else L.Plain(life.cast[e],d) end
 end
 function q.drive(e)
  local st={ent=e,bodies=e.bodies,id=1,host=true,born=CurTime()-1,phase='react',upright=1,health=100,full=100}
  driven[e]=st
  return st
 end
 return q,M,L,life
end

function S.impact_speed()
 local q,M,L=dropScene()
 local e=q.make()
 local platform=q.platform()
 local data=q.row(e,2,660,platform,Vector(90,0,-660))
 local speed,slide=L.Speed(data)
 check(near(speed,0) and near(slide,90),'the lift and body descend together')
 data.TheirOldVelocity=Vector(90,0,0)
 speed,slide=L.Speed(data)
 check(near(speed,660) and near(slide,90),'a lateral slide stays separate')
 data.TheirOldAngularVelocity=Vector(0,math.deg(20),0)
 data.HitPos=Vector(10,0,0)
 speed,slide=L.Speed(data)
 check(near(speed,460) and near(slide,90),'local support spin contributes at the contact')
 data.OurOldAngularVelocity=Vector(0,math.deg(20),0)
 speed,slide=L.Speed(data)
 check(near(speed,660) and near(slide,1130),'both angular contributions use world radii')
 data=q.row(e,2,660)
 data.HitNormal=Vector(.6,0,-.8)
 speed,slide=L.Speed(data)
 check(near(speed,528) and near(slide,396),'on a slope')
 data.HitNormal=-data.HitNormal
 check(near(L.Speed(data),528),'contact geometry normalizes the convention')
 data.OurOldVelocity=Vector(0,0,660)
 check(L.Speed(data)==0,'leaving is not striking')
 data.OurOldVelocity.x=0/0
 check(L.Speed(data)==0,'nonfinite body')
 data=q.row(e,2,800,platform,nil)
 check(L.Speed(data)==0,'an unknown platform is not stationary')
 data.HitNormal=nil
 check(L.Speed(data)==0,'missing normal')
 local previous=0
 for v=0,1600 do
  local amount=M.FallDamage(v,100,1)
  check(amount>=previous,'monotone curve at '..v)
  previous=amount
 end
 check(M.FallDamage(460,100,1)==0 and M.FallDamage(461,100,1)<.01,'soft start')
 check(near(M.FallDamage(860,100,1),100),'reference impact')
 for _,v in ipairs({0/0,math.huge,-math.huge}) do check(M.FallDamage(v,100,1)==0,'bad input') end
 check(M.FallDamage(860,0,5)==0 and M.FallDamage(860,100,0)==0 and near(M.FallDamage(860,100,5),500),'host settings')
end

function S.impact_episode()
 local q,M,L,life=dropScene()
 local e,p=q.make()
 e.bodies[0].v=Vector(0,0,-660)
 L.Release(nil,p,q.player)
 q.touch(e,14,610) pass(.015)
 q.touch(e,17,615) q.touch(e,2,660)
 check(#q.calls==0 and p.landing.pending.first==14,'nothing in the callback')
 pass(.05)
 local paid=M.FallDamage(660,100,1)
 check(#q.calls==1 and near(p.m.harm,paid) and p.landing.part==2,'one torso verdict')
 check(q.calls[1]:GetAttacker()==q.player and q.calls[1]:GetInflictor()==game.GetWorld(),'thrower and support')
 q.touch(e,2,800) pass(.06)
 check(#q.calls==1,'a late limb cannot top up a landing')
 L.Travel(nil,p,Vector(0,0,230),CurTime(),Vector(0,0,20),false)
 pass(.02)
 L.Travel(nil,p,Vector(0,0,-520),CurTime(),Vector(0,0,15),false)
 q.touch(e,0,520) pass(.07)
 check(#q.calls==2 and p.landing.id==2,'a measured departure rearms a bounce')
 pass(.35)
 q.touch(e,2,600) pass(.07)
 check(#q.calls==3 and p.landing.id==3,'later free drop')
 -- A new handoff to a controller must not dispatch the queued hit twice.
 local nextBody,owner=q.make()
 q.touch(nextBody,0,600)
 local st=q.drive(nextBody)
 local n=#q.calls
 L.Hit=function(ent,d) ent:TakeDamageInfo(d) end
 q.touch(nextBody,1,660)
 pass(.06)
 check(#q.calls==n+1 and st.landing==owner.landing and st.landing.outcome=='active','one new owner')
 local old,v=q.make()
 q.touch(old,0,800) v.generation=v.generation+1
 local reset,z=q.make()
 q.touch(reset,0,800) z.episode=(z.episode or 0)+1
 local gone=q.make()
 q.touch(gone,0,800) goes(gone)
 pass(.07)
 check(#q.calls==n+1,'new generation and removed owner reject old work')
end

function S.impact_harm()
 local q,M,L,life=dropScene()
 local function drop(part,surface,other,mode)
  local e,p=q.make(mode)
  e.bodies[0].v=Vector(0,0,-640)
  q.touch(e,part,640,other,Vector(),surface)
  pass(.06)
  return p.m.harm or 0,p
 end
 local base=drop(2)
 check(near(base,M.FallDamage(640,100,1)))
 check(drop(14)<base and drop(2,2)<base and drop(2,3)<base,'foot and soft surfaces give')
 check(drop(2,1,q.platform(15))<drop(2,1,q.platform(350)),'bounded moving mass')
 check(drop(3)>base and q.heads==1,'head region and one nonfatal roll')
 q.scale=0
 check(drop(2)==0,'impact disabled')
 q.scale=50
 check(near(drop(2),base*.5),'half impact')
 q.scale=100
 local amount,p=drop(2,1,nil,'passive')
 check(near(amount,base) and p.m.state~='dead' and not p.m.plan,'passive is recoverable')
 RunConsoleCommand('mmdhl_life_mortal','0')
 check(drop(2)==0,'immortal')
 RunConsoleCommand('mmdhl_life_mortal','20')
 local value,lethal=drop(2)
 check(near(value,base) and lethal.m.plan and lethal.rest=='dead','confirmed physical fall reaches the ordinary terminal plan')
end

function S.impact_veto()
 local q,M,L,life=dropScene()
 local e,p=q.make()
 e.bodies[0].v=Vector(0,0,-610)
 q.veto=true q.touch(e,3,610) pass(.3)
 check((p.m.harm or 0)==0 and q.heads==0 and p.landing.outcome=='veto','post veto')
 q.veto=nil q.block=true q.touch(e,3,610) pass(.3)
 check((p.m.harm or 0)==0 and q.heads==0,'hook blocked before post')
 q.block=nil q.half=true q.touch(e,3,610) pass(.3)
 check(near(p.m.harm,M.FallDamage(610,100,1)*1.16*.5) and q.heads==1,'only damage actually accepted')
 local ent,actor=q.make()
 local original=damage(12,DMG_FALL,q.player)
 local count=#q.calls
 L.Observed(ent,original,true,nil,actor)
 q.touch(ent,2,690) pass(.06)
 check(#q.calls==count and near(actor.m.harm,12) and actor.landing.outcome=='source','existing Source damage wins')
 local nextBody,nextActor=q.make()
 q.touch(nextBody,2,690)
 L.Observed(nextBody,original,true,nil,nextActor) pass(.06)
 check(#q.calls==count and near(nextActor.m.harm,12),'Source may also arrive after contact')
 local repeated,r=q.make()
 q.touch(repeated,2,594)
 for _,amount in ipairs({50,50,10,10,50,5}) do
  L.Observed(repeated,damage(amount,DMG_CRUSH,NULL),true,nil,r)
 end
 pass(.08)
 check(#q.calls==count and near(r.m.harm,M.FallDamage(594,100,1)) and r.landing.outcome=='contact',
       'joint reports neither stack nor replace the measured injury with the last bump')
 local blocked,b=q.make()
 q.touch(blocked,2,594)
 L.Observed(blocked,damage(50,DMG_CRUSH,NULL),false,nil,b) pass(.08)
 check(#q.calls==count and (b.m.harm or 0)==0,'a refused physics contact cannot be resubmitted')
 local guarded,g=q.make()
 function guarded:CPPICanDamage(attacker) return attacker~=q.player end
 L.Release(nil,g,q.player)
 q.touch(guarded,2,640) pass(.08)
 check(#q.calls==count and (g.m.harm or 0)==0,'prop protection on a thrown body')
 local independent,w=q.make()
 q.half=nil
 q.touch(independent,0,620)
 for i=1,2 do
  local pellet=damage(6,DMG_BULLET,q.player,{pos=Vector(0,0,52)})
  hook.Run('PostEntityTakeDamage',independent,pellet,true)
 end
 pass(.1)
 local expected=M.FallDamage(620,100,1)+12
 check(#q.calls==count+1 and near(w.m.harm,expected,.02),'two pellets and the landing remain distinct')
end

function S.impact_guard()
 local q,M,L,life=dropScene()
 local e,p=q.make()
 local function land() q.touch(e,2,850) pass(.28) end
 p.born=CurTime() land()
 p.heldBy=q.player land() p.heldBy=nil
 p.frozen=true land() p.frozen=nil
 p.still=true land() p.still=nil
 e.MMDHLManual={pose=1} land() e.MMDHLManual=nil
 e.bodies[10].moves=false land() e.bodies[10].moves=true
 L.Travel(nil,p,Vector(0,0,-600),CurTime(),Vector(0,0,800),false)
 pass(.01)
 L.Travel(nil,p,Vector(),CurTime(),Vector(),true)
 land()
 check(#q.calls==0 and (p.m.harm or 0)==0,'spawn, pose, hold, freeze, teleport')
 local lift=q.platform()
 q.touch(e,2,850,lift,Vector(0,0,-850))
 q.touch(e,2,280,lift,Vector())
 pass(.28)
 check(#q.calls==0,'moving together and slow placement')
 local st=q.drive(e)
 st.drag={ply=q.player} land() st.drag=nil
 st.phase='rise' land() st.phase='react'
 local incoming=q.row(e,2,0,lift,Vector(0,0,550))
 local claimed,relative=L.Contact(st,incoming,2)
 check(not claimed and near(relative,550),'a thrown prop remains a prop hit')
 check(#q.calls==0,'an authored pose cannot charge a fall')
 L.Release(st,nil,q.player)
 L.Hit=function(ent,d) ent:TakeDamageInfo(d) end
 q.touch(e,2,620) pass(.07)
 check(#q.calls==1 and q.calls[1]:GetAttacker()==q.player,'free release')
end

function S.impact_batch()
 local q,M,L=dropScene()
 local bodies={}
 for i=1,20 do
  local e,p=q.make()
  bodies[i]={e,p} e.bodies[0].v=Vector(0,0,-600)
 end
 for i=0,17 do
  for _,pair in ipairs(bodies) do q.touch(pair[1],i,600) end
 end
 check(#q.calls==0,'no damage inside physics')
 pass(.07)
 check(#q.calls==20,'all 20 landings are resolved')
 for _,pair in ipairs(bodies) do
  local e,p=unpack(pair)
  check(near(p.m.harm,M.FallDamage(600,100,1)*1.16),'strongest contact for each actor')
  check(p.landing.pending==nil and p.landing.id==1,'completed once')
  goes(e)
 end
 pass(.35)
 check(#q.calls==20,'no replay on cleanup')
end

function S.impact_parked()
 local q,M,L,life=dropScene()
 local e,p=q.make()
 local st=q.drive(e)
 local npc=E.new('npc_citizen',{rig=rig,health=100})
 st.npc,st.parked,st.id,st.host=npc,true,nil,nil
 p.kind,p.npc,p.driven='body',npc,true
 local requests=0
 L.Hit=function(target,d)
  check(target==e,'the linked carrier is the target')
  requests=requests+1
  npc.health=npc.health-d:GetDamage()
  L.Observed(npc,d,true,st)
  L.Observed(e,d,true,st)
 end
 local function drop()
  for i=0,2 do L.Plain(p,q.row(e,i,600)) end
  pass(.3)
 end
 q.scale=0 drop()
 check(requests==0 and npc.health==100,'retained actor respects impact off')
 q.scale=100 drop()
 check(requests==1 and near(npc.health,100-M.FallDamage(600,100,1)) and (p.m.harm or 0)==0,
       'one request reaches the NPC while its active collision callback is off')
 st.corpse=true
 check(not L.Plain(p,q.row(e,2,650)),'the corpse keeps ordinary contact feedback')
end

function S.impact_head()
 local q,M,L,life=dropScene()
 local e,p=q.make()
 if q.headDecision then life.HeadFaint=q.headDecision end
 RunConsoleCommand('mmdhl_life_head_faint','100')
 RunConsoleCommand('mmdhl_life_mortal','250')
 e.bodies[0].v=Vector(0,0,-610)
 local function strike(part,accepted)
  q.touch(e,part,610)
  q.touch(e,part,610)
  for _,amount in ipairs({50,50,10,10,50,5}) do
   L.Observed(e,damage(amount,DMG_CRUSH,NULL),accepted,nil,p)
  end
  pass(.35)
 end
 strike(3,true)
 check(near(p.m.harm,M.FallDamage(610,100,1)*1.16),'contact-authorized harm')
 if q.headDecision then
  check(p.m.state=='out' and p.m.headHits==1 and not p.m.plan,'a single reversible head faint')
  check(life.SetRest(p,'wake'),'wake')
 end
 strike(3,false)
 strike(2,true)
 check((p.m.headHits or q.heads)==1 and p.m.state=='awake','a refused hit and a chest landing get no head roll')
 check(life.SetRest(p,'passive'),'passive')
 strike(3,true)
 check(p.m.state=='going' and (p.m.headHits or q.heads)==1 and not p.m.plan,'nonlethal passive')
 RunConsoleCommand('mmdhl_life_mortal','40')
 strike(3,true)
 check(p.m.plan and p.rest=='dead' and (p.m.headHits or q.heads)==1,'later fatal injury takes priority')
 check(#q.calls==0,'no second request after automatic reports')
end

-- The active controller can outlive a Life layer and even a replacement
-- binding on the same physical entity. It cannot adopt the old injury.
function S.impact_rebind()
 local q,M,L,life=dropScene()
 local ent,p=q.make()
 local st=q.drive(ent)
 L.Hit=function(target,d) target:TakeDamageInfo(d) end
 q.touch(ent,0,620)
 changes(ent,{asset=OTHER,generation=2})
 local fresh=life.cast[ent]
 check(fresh~=p and M.Driven()[ent]==st,'same controller, new Life owner')
 pass(.06)
 check(#q.calls==0 and (fresh.m.harm or 0)==0,'no fall carried into the new asset')
 pass(.3)
 q.touch(ent,2,660)
 changes(ent,{generation=3})
 q.touch(ent,2,570)
 pass(.06)
 check(#q.calls==1 and near(q.calls[1]:GetDamage(),M.FallDamage(570,100,1)),'first fresh contact wins immediately')
 pass(.3)
 q.touch(ent,2,620)
 ent:SetNW2Int('MMDHLGeneration',4)
 pass(.06)
 check(#q.calls==1,'the engine can signal the new binding before the registry settles')
 local loose,prior=q.make()
 L.Observed(loose,damage(12,DMG_FALL,q.player),true,nil,prior)
 changes(loose,{generation=4})
 q.touch(loose,2,620) pass(.07)
 check(#q.calls==2 and near(prior.m.harm,M.FallDamage(620,100,1)),'do not inherit a previous Source verdict')
end

function S.impact_callbacks()
 local q,M,L,life=dropScene()
 local e,p=q.make()
 local prop=q.platform()
 local function proxy(speed)
  local data=q.row(e,2,0,prop,Vector(0,0,-speed))
  data.HitNormal=vector_up data.HitPos=Vector(0,0,56) data.Speed=speed
  check(near(L.Speed(data),speed),'incoming moving prop')
  life.Collided(e,data)
 end
 proxy(800)
 changes(e,{asset=OTHER,generation=3})
 local fresh=life.cast[e]
 check(fresh~=p,'replacement')
 settle()
 check(fresh.m.vigour==1 and not fresh.m.lungs and not fresh.m.last.land,'no zero-timer landing on the replacement')
 proxy(800)
 changes(e,{generation=4})
 settle()
 check(not fresh.m.last.land,'new binding of the same mind')
 proxy(800)
 changes(e,{generation=5})
 proxy(340)
 settle()
 check(fresh.m.last.land and fresh.m.landed<.4,'a weaker new hit must survive the stronger obsolete one')
 local e2,z=q.make()
 life.Impact(e2,e2.bodies[2],760,NULL)
 z.episode=(z.episode or 0)+1
 settle()
 check(not z.m.last.land and z.m.vigour==1,'a new episode cancels old local feedback')
 hook.Run('PostEntityTakeDamage',e2,damage(20,DMG_BULLET,q.player,{pos=Vector(0,0,52)}),true)
 changes(e2,{generation=6})
 settle()
 check(not z.m.last.hit and not z.m.harm,'a pending hurt cannot cross a replacement binding')
 -- A genuine handoff has the original mind. Resolve the index on its
 -- current body even after the old physics handle is gone.
 local original=E.new('npc_citizen',{rig=rig})
 comes(original,'npc') pass(.1)
 local rag=ragdoll({rig=rig})
 comes(rag,'body',{of=original,driven=true,generation=31})
 changes(original,{hidden=true})
 local mind=life.cast[rag].m
 life.Impact(rag,rag.bodies[2],700,NULL)
 changes(original,{hidden=false}) changes(rag,{hidden=true})
 local got,apply=nil,life.Happen
 life.Happen=function(target,kind,s,o)
  if target==original and kind=='land' then got=o.bone end
  return apply(target,kind,s,o)
 end
 settle()
 check(life.cast[original].m==mind and mind.last.land and got==3,'the same mind receives its chest contact')
 life.Happen=apply
end

function S.impact_release()
 local q,M,L,life=dropScene()
 local e,p=q.make()
 e.pos=Vector(0,0,105)
 local function grab() hook.Run('OnPhysgunPickup',q.player,e) end
 local function drop() hook.Run('PhysgunDrop',q.player,e) end
 grab() drop() changes(e,{generation=2}) settle()
 check(not p.m.last.drop and not p.falling,'a stale release cannot turn into a fall')
 grab() drop() grab() settle()
 check(not p.m.last.drop and p.heldBy==q.player,'reacquired grip')
 drop() settle()
 check(p.m.last.drop and not p.heldBy and not p.releasePending,'the current grip releases once')
 local body,passive=q.make('passive')
 body.bodies[2].v=Vector(0,0,-300)
 life.Impact(body,body.bodies[14],220,NULL)
 settle()
 check(hooks.Tick and hooks.Tick['MMDHL.LifeFalls'],'a real trunk descent is tracked')
 changes(body,{generation=3})
 body.bodies[2].v=Vector()
 hook.Run('Tick')
 check(not passive.trunkAt and not (hooks.Tick and hooks.Tick['MMDHL.LifeFalls']),'retire the old trunk follow-through')
 body.bodies[2].v=Vector(0,0,-300)
 life.Impact(body,body.bodies[14],230,NULL)
 settle()
 goes(body)
 check(not (hooks.Tick and hooks.Tick['MMDHL.LifeFalls']),'release the last tracker immediately even with another actor')
end

local function report(e,kind,amount,attacker,took)
 local d=damage(amount,kind,attacker)
 hook.Run('EntityTakeDamage',e,d)
 hook.Run('PostEntityTakeDamage',e,d,took~=false)
end

function S.impact_admission()
 local q,M,L,life=dropScene()
 for _,kind in ipairs({DMG_FALL,DMG_CRUSH}) do
  for _,mode in ipairs({'sleep','passive','manual','grip','release','off','group','copy','reverse','takeover'}) do
   local e,p=q.make()
   local before=#q.calls
   e.bodies[0].v=Vector(0,0,-690)
   if mode~='reverse' then q.touch(e,2,690) end
   if kind==DMG_FALL then report(e,kind,12,q.player)
   else for _,amount in ipairs({50,10,50,5}) do report(e,kind,amount,NULL) end end
   if mode=='reverse' then q.touch(e,2,690) end
   check(p.landing.pending and p.landing.report,'measured and accepted')
   local amount=kind==DMG_FALL and 12 or M.FallDamage(690,100,1)
   local label=mode..' / '..kind
   local saved,active
   if mode=='off' or mode=='group' then
    local name=mode=='off' and 'mmdhl_life' or 'mmdhl_life_ragdolls'
    RunConsoleCommand(name,'0')
    saved=e.EntityMods.MMDHLLife
    RunConsoleCommand(name,'1')
    p=life.cast[e]
   elseif mode=='sleep' or mode=='passive' then
    check(life.Asked(q.player,e,mode,'',life.Selection(e).token),label)
    saved=e.EntityMods.MMDHLLife
   elseif mode=='manual' then check(life.SetRest(p,'asleep'),label)
   elseif mode=='grip' then hook.Run('OnPhysgunPickup',q.player,e)
   elseif mode=='release' then L.Release(nil,p,q.player)
   elseif mode=='takeover' then
    active=q.drive(e)
    e:SetNW2Bool('MMDHLActiveDriven',true)
    changes(e,{driven=true})
   else
    saved=life.rest.Snapshot(p,CurTime())
    check(near(life.rest.Snapshot(p,CurTime()).harm,amount),label..' repeated copy')
   end
   if saved then check(near(saved.harm or 0,amount),label..' snapshot') end
   check(near(p.m.harm or 0,amount) and not p.processed,label..' first decision')
   if active then check(active.health==100 and p.driven,label..' injury belongs to the prior owner') end
   pass(.16)
   check(not p.m.last.land and not p.m.last.hit,label..' stale contact cue')
   check(near(p.m.harm or 0,amount) and #q.calls==before,label..' no second request or charge')
   if mode=='sleep' or mode=='manual' then check(p.m.manualSleep and p.m.state=='asleep',label..' sleep retained') end
   if mode=='passive' then check(p.m.manualPassive and not p.m.plan,label..' remains passive') end
   goes(e)
  end
 end
end

function S.impact_admission_guards()
 local q,M,L,life=dropScene()
 for _,mode in ipairs({'veto','crush_veto','no_report','no_contact','stale_generation','engine_rebind','stale_asset','protected','impact_off','immortal'}) do
  local e,p=q.make()
  local first=#q.calls
  if mode=='protected' then function e:CPPICanDamage() return false end end
  if mode=='impact_off' then q.scale=0 end
  if mode=='immortal' then RunConsoleCommand('mmdhl_life_mortal','0') end
  if mode~='no_contact' then q.touch(e,2,690) end
  if mode~='no_report' then report(e,mode=='crush_veto' and DMG_CRUSH or DMG_FALL,12,q.player,mode~='veto' and mode~='crush_veto') end
  if mode=='stale_generation' then changes(e,{generation=4})
  elseif mode=='engine_rebind' then e:SetNW2Int('MMDHLGeneration',5)
  elseif mode=='stale_asset' then changes(e,{asset=OTHER,generation=2}) p=life.cast[e] end
  local saved=life.rest.Snapshot(p,CurTime())
  check((saved.harm or 0)==0 and (p.m.harm or 0)==0 and #q.calls==first,mode..' cannot authorize an injury')
  L.Release(nil,p,q.player)
  pass(.08)
  check((p.m.harm or 0)==0 and #q.calls==first,mode..' stale on release')
  goes(e)
  q.scale=100 RunConsoleCommand('mmdhl_life_mortal','100')
 end
 -- The natural damage tick must leave the contact window open. New limbs
 -- may still win, and a copy after settlement sees normal decay.
 local ent,p=q.make()
 q.touch(ent,1,550)
 report(ent,DMG_FALL,12,q.player)
 settle()
 check(p.landing.pending and not p.m.harm,'ordinary tick preserved the window')
 q.touch(ent,2,690) pass(.09)
 local saved=life.rest.Snapshot(p,CurTime())
 check(p.landing.part==2 and near(p.m.harm,12) and saved.harm<12 and saved.harm>11.98,'normal settlement and decay')
 goes(ent)
 -- No authorizing report yet. Copying cannot force the game to take a hit.
 ent,p=q.make()
 q.touch(ent,2,690)
 local before=#q.calls
 saved=life.rest.Snapshot(p,CurTime())
 check(not saved.harm and #q.calls==before and p.landing.pending,'speculative copy')
 pass(.08)
 check(#q.calls==before+1 and near(p.m.harm,M.FallDamage(690,100,1)),'the ordinary single delayed request still runs')
 goes(ent)
 -- The original owner can die at the boundary. Do not revive, replay
 -- the request or start a head cue while retaining its saved injury.
 ent,p=q.make()
 RunConsoleCommand('mmdhl_life_mortal','10')
 q.touch(ent,2,690)
 report(ent,DMG_FALL,12,q.player)
 before=#q.calls
 check(not life.Asked(q.player,ent,'sleep','',life.Selection(ent).token),'fatal hit invalidates the prior menu token')
 saved=life.rest.Snapshot(p,CurTime())
 check(saved.rest=='dead' and near(saved.harm,12) and p.m.plan,'fatal injury survives recursive save')
 pass(.1)
 check(#q.calls==before and near(p.m.harm,12),'fatal injury already applied')
end

function S.impact_retired_support()
 local q,M,L,life=dropScene()
 local e,p=q.make()
 e.bodies[0].v=Vector(0,0,-680)
 local plate=q.platform(1000)
 local row=q.row(e,2,680,plate,Vector(0,0,-680))
 plate.valid=false
 check(near(L.Speed(row),0),'a removed moving support still has its old velocity')
 life.Collided(e,row) pass(.1)
 check((p.m.harm or 0)==0 and #q.calls==0,'co-moving removal cannot invent a landing')
 row.TheirOldVelocity=nil
 check(L.Speed(row)==0,'ambiguous retired support')
 row.TheirOldVelocity=Vector(0,0,-490)
 check(near(L.Speed(row),190),'partial closing motion survives removal')
 row.HitEntity=game.GetWorld()
 check(near(L.Speed(row),680),'an explicit world surface still has zero velocity')
 row.HitEntity.valid=false
 row.TheirOldVelocity=nil
 check(near(L.Speed(row),680),'the engine world need not pass IsValid')
 row.HitEntity,row.TheirOldVelocity=NULL,nil
 check(near(L.Speed(row),680),'legacy map contact')
end

function S.impact_retired_body()
 local q,M,L,life=dropScene()
 local e,p=q.make()
 local mt={__eq=function(a,b)
  assert(a.valid and b.valid,'compared a retired physics object')
  return rawequal(a,b)
 end}
 for _,i in ipairs({0,2}) do
  local ph=setmetatable(e.bodies[i],mt)
  ph.valid=i==2
  function ph:IsValid() return self.valid end
 end
 local row=q.row(e,2,640)
 check(L.Plain(p,row) and p.landing.pending.index==2,'skip the retired earlier slot')
 life.Impact(e,row.PhysObject,340,row.HitEntity)
 settle()
 check(p.m.last.land,'the local reaction still reaches the torso')
 pass(.07)
 check(#q.calls==1 and near(p.m.harm,M.FallDamage(640,100,1)),'one real request')
 row.PhysObject.valid=false
 check(not L.Plain(p,row),'reject a retired callback target')
end

function S.impact_admission_heads()
 local q,M,L,life=dropScene()
 life.HeadFaint=q.headDecision
 RunConsoleCommand('mmdhl_life_head_faint','100')
 for _,kind in ipairs({DMG_FALL,DMG_CRUSH}) do
  for _,mode in ipairs({'normal','copy','handoff','off','group','veto'}) do
   local e,p=q.make()
   e.bodies[0].v=Vector(0,0,-660)
   q.touch(e,3,660)
   report(e,kind,12,q.player,mode~='veto')
   local holds=0
   local label=mode..' / '..kind
   if mode=='copy' or mode=='veto' then
    local d=life.rest.Snapshot(p,CurTime())
    if mode=='copy' then
     check(d.faint and d.headHits==1 and d.harm>0,label..' captures the decision')
     check(life.rest.Snapshot(p,CurTime()).headHits==1,label..' cannot reroll')
    else check(not d.harm and not d.faint and not d.headHits,label..' refuses the decision') end
   elseif mode=='handoff' then
    q.drive(e)
    function M.HoldLife(ent)
     check(ent==e and p.driven,'the current carrier owns this reaction')
     holds=holds+1 return true
    end
    e:SetNW2Bool('MMDHLActiveDriven',true)
    changes(e,{driven=true})
   elseif mode=='off' or mode=='group' then
    local name=mode=='off' and 'mmdhl_life' or 'mmdhl_life_ragdolls'
    RunConsoleCommand(name,'0') RunConsoleCommand(name,'1')
    p=life.cast[e]
   end
   pass(.12)
   local quiet=mode=='veto' or mode=='off' or mode=='group'
   check((p.m.headHits or 0)==(quiet and 0 or 1) and p.m.state==(quiet and 'awake' or 'out'),label..' head outcome')
   check(holds==(mode=='handoff' and 1 or 0) and #q.calls==0,label..' no extra owner or request')
   local amount=kind==DMG_FALL and 12 or M.FallDamage(660,100,1)*1.16
   check(near(p.m.harm or 0,mode=='veto' and 0 or amount),label..' exact injury')
   goes(e)
  end
 end
end

-- Reproduce the incoming samples around a 66 Hz loose-to-Active handoff.
-- Life has settled the first four contacts. There is no new impact after
-- the hips reverse direction, even though the feet are still near the floor.
function S.impact_transfer_stop()
 local q,M,L,life=dropScene()
 local e,p=q.make()
 local started=CurTime()
 local function step(i) pass(started+i*.015-CurTime(),.015) end
 e.bodies[0].v=Vector(0,0,-600.09)
 for _,x in ipairs({{14,599.73},{17,598.54},{13,599.32},{16,597.76}}) do
  q.touch(e,x[1],x[2])
  report(e,DMG_CRUSH,50,NULL)
 end
 check(p.landing.pending.count==4,'all four limb reports reached the group')
 step(1)
 local st=q.drive(e)
 st.upright=.55
 L.Hit=function(ent,d)
  st.health=st.health-d:GetDamage()
  ent:TakeDamageInfo(d)
 end
 e:SetNW2Bool('MMDHLActiveDriven',true)
 changes(e,{driven=true})
 local first=M.FallDamage(599.32,100,1)*.94
 check(near(p.m.harm,first) and p.landing.id==1,'the outgoing owner accepted one contact')
 local function travel(i,z,vz,ground)
  step(i)
  local v=Vector(0,0,vz)
  e.bodies[0].v=v
  local fast=L.Travel(st,nil,v,CurTime(),Vector(0,0,z),ground)
  if fast then L.Surface(st,fast,Vector(),vector_up,game.GetWorld(),1,17) end
  return fast
 end
 travel(1,34.32,-600.09,false)
 q.touch(e,17,155.69) q.touch(e,14,174.15)
 travel(2,25.37,-601.63,true)
 local stale=travel(3,26.8,90.92,false)
 travel(4,27.6,59.86,false)
 travel(5,29.02,104.92,false)
 travel(6,30.44,110.28,false)
 travel(7,31.99,116.81,false)
 step(8)
 check(not stale and st.landing==p.landing and p.landing.id==1 and not p.landing.pending and
       near(st.health,100) and near(p.m.harm,first) and #q.calls==0,
       'outgoing speed cannot revive an older approach: '..st.health..' / '..p.landing.id)
 -- A late fast torso callback while the root is still rising is another
 -- observation of the same landing. A second actor has an independent fall.
 q.touch(e,2,650)
 local other,person=q.make()
 q.touch(other,0,620) pass(.065)
 check(st.health==100 and p.landing.id==1 and near(person.m.harm,M.FallDamage(620,100,1)) and #q.calls==1,
       'late joint recoil stays local to the first collision')
end

function S.impact_return_flight()
 local q,M,L,life=dropScene()
 for _,kind in ipairs({'estimate','physical','pelvis','carried','short','platform','expired'}) do
  local e,p=q.make()
  local lift=kind=='platform' and q.platform(500)
  local moving=lift and Vector(0,0,230)
  q.touch(e,2,600,lift,moving) report(e,DMG_FALL,12,q.player)
  life.rest.Snapshot(p,CurTime())
  local st=q.drive(e)
  L.Hit=function(ent,d) st.health=st.health-d:GetDamage() ent:TakeDamageInfo(d) end
  local calls=#q.calls
  local function sample(z,vz)
   pass(.015,.015)
   e.bodies[0].v=Vector(0,0,vz)
   return L.Travel(st,nil,e.bodies[0].v,CurTime(),Vector(0,0,z),false)
  end
  if kind=='expired' then pass(.209,.015) end
  sample(20,-625)
  local stale=sample(22,kind=='short' and 95 or 230)
  check(not stale,kind..' rebound reused the first descent')
  if kind=='estimate' then
   sample(21,-580)
   local fast=sample(14,0)
   check(fast and near(fast.z,-580),'a new approach may be confirmed by a trace')
   L.Surface(st,fast,Vector(),vector_up,game.GetWorld(),1,2)
  elseif kind=='physical' then
   pass(.015,.015)
   e.bodies[0].v=Vector(0,0,-580)
   q.touch(e,14,580)
  elseif kind=='pelvis' then
   pass(.015,.015)
   e.bodies[0].v=Vector()
   q.touch(e,0,580)
  elseif kind=='carried' then
   L.Release(st,nil,q.player)
   q.touch(e,0,580)
  elseif kind=='short' then
   sample(22,-260)
   q.touch(e,2,600)
  elseif kind=='expired' then
   -- The earlier stop sample was still within this landing's interval.
   -- New physical motion after expiry remains eligible.
   pass(.025,.025)
   q.touch(e,2,600)
  else
   -- A support already moving at the same speed has not been left.
   sample(23,230)
   sample(22,-600)
   q.touch(e,14,600,lift,moving)
  end
  pass(.07)
  local newFlight=kind~='short' and kind~='platform'
  check(#q.calls==calls+(newFlight and 1 or 0) and p.landing.id==(newFlight and 2 or 1) and near(p.m.harm,12),
        kind..' wrong decision count '..(#q.calls-calls))
  check((st.health<100)==newFlight,kind..' charge belongs to the later flight only')
  goes(e)
 end
end

-- Mirror the host controller's accepted damage. The ordinary engine crush
-- is suppressed on that body, so only an explicit request gets a post hook.
local function takeOver(q,L,e,full)
 local st=q.drive(e)
 st.full,st.health,st.asked=full or 100,full or 100,0
 L.Hit=function(body,d)
  check(body==e,'only the current rig owns this request')
  st.asked=st.asked+d:GetDamage()
  body:TakeDamageInfo(d)
  if not (q.veto or q.block) then st.health=st.health-d:GetDamage() end
 end
 e:SetNW2Bool('MMDHLActiveDriven',true)
 changes(e,{driven=true})
 return st
end

function S.impact_window_copy()
 local q,M,L,life=dropScene()
 local feedback,impact=0,life.Impact
 life.Impact=function(e,phys,speed,other,data)
  if not data then feedback=feedback+1 end
  return impact(e,phys,speed,other,data)
 end
 for _,speed in ipairs({200,500,600}) do
  for _,mode in ipairs({'ordinary','copy','repeat','onlyfirst'}) do
   local e,p=q.make()
   local label=mode..' / '..speed
   local before,initial=feedback,M.FallDamage(speed,100,1)*.87
   local final=M.FallDamage(690,100,1)
   e.bodies[0].v=Vector(0,0,-690)
   q.touch(e,14,speed)
   report(e,DMG_CRUSH,5,NULL)
   local saved=mode~='ordinary' and life.rest.Snapshot(p,CurTime())
   pass(.015,.015)
   q.touch(e,2,690)
   if mode~='onlyfirst' then report(e,DMG_CRUSH,50,NULL) end
   if mode=='repeat' then
    for _=1,2 do check(near(life.rest.Snapshot(p,CurTime()).harm,final),label..' current copy') end
   end
   check(feedback==before and #q.calls==0,label..' early pulse')
   pass(.032,.016)
   check(not p.landing.pending and p.landing.part==2 and p.landing.id==1,label..' original deadline')
   pass(.09)
   check(not saved or near(saved.harm or 0,initial),label..' first copy changed')
   check(near(p.m.harm,final) and #q.calls==0,label..' strongest measured contact once')
   check(feedback-before==(mode=='repeat' and 0 or 1),label..' duplicate response')
   goes(e)
  end
 end
end

function S.impact_window_guards()
 local q,M,L,life=dropScene()
 local first=M.FallDamage(500,100,1)*.87
 local total=M.FallDamage(690,100,1)
 life.HeadFaint=q.headDecision
 RunConsoleCommand('mmdhl_life_head_faint','100')
 for _,mode in ipairs({'fall','larger','firstveto','veto','protected','disabled','immortal','expired','generation','head','twoheads'}) do
  local e,p=q.make()
  local explicit=mode=='fall' or mode=='larger'
  local kind=explicit and DMG_FALL or DMG_CRUSH
  local head=mode=='head' or mode=='twoheads'
  e.bodies[0].v=Vector(0,0,-690)
  q.touch(e,mode=='twoheads' and 3 or 14,500)
  report(e,kind,12,q.player,mode~='firstveto')
  local d=life.rest.Snapshot(p,CurTime())
  if mode=='protected' then function e:CPPICanDamage() return false end
  elseif mode=='disabled' then q.scale=0
  elseif mode=='immortal' then RunConsoleCommand('mmdhl_life_mortal','0')
  elseif mode=='generation' then changes(e,{generation=3}) end
  pass(mode=='expired' and .06 or .015,.015)
  q.touch(e,head and 3 or 2,690)
  report(e,kind,mode=='fall' and 12 or 50,q.player,mode~='veto')
  pass(.1)
  local expected=explicit and (mode=='fall' and 12 or 50) or head and total*1.16 or mode=='firstveto' and total or first
  check(near(p.m.harm or 0,expected) and #q.calls==0,mode..' wrong credited amount')
  check((p.m.headHits or 0)==(head and 1 or 0) and (not head or p.m.state=='out'),mode..' one real head decision')
  check(not d.headHits or mode=='twoheads',mode..' premature head decision')
  goes(e) q.scale=100
  if mode=='immortal' then RunConsoleCommand('mmdhl_life_mortal','100') end
 end
end

function S.impact_window_owner()
 local q,M,L,life=dropScene()
 local pulses=0
 M.server={ask=function(event,ent,npc,kind)
  if event=='MMDHLActiveFeeling' and kind=='land' then pulses=pulses+1 end
 end}
 local total=M.FallDamage(690,100,1)
 for _,mode in ipairs({'safe','partial','double','half','veto','blocked','protected','disabled','held','weaker',
                        'generation','expired','head','source','reported','refused','switchback','replaced'}) do
  local e,p=q.make()
  local requests,heads,events=#q.calls,q.heads,pulses
  local first=mode=='safe' and 200 or 500
  e.bodies[0].v=Vector(0,0,-690)
  q.touch(e,14,first)
  report(e,mode=='source' and DMG_FALL or DMG_CRUSH,12,q.player,mode~='refused')
  local st=takeOver(q,L,e,mode=='double' and 200 or 100)
  local paid=mode=='source' and 12 or mode=='refused' and 0 or M.FallDamage(first,100,1)*.87
  check(near(p.m.harm or 0,paid) and st.health==st.full,mode..' early liability')
  if mode=='protected' then function e:CPPICanDamage() return false end
  elseif mode=='disabled' then q.scale=0
  elseif mode=='held' then st.held=true
  elseif mode=='generation' then changes(e,{generation=3})
  elseif mode=='switchback' then
   M.Driven()[e]=nil
   e:SetNW2Bool('MMDHLActiveDriven',false)
   changes(e,{driven=false})
  end
  q.half,q.veto,q.block=mode=='half',mode=='veto',mode=='blocked'
  pass(mode=='expired' and .06 or .015,.015)
  q.touch(e,mode=='head' and 3 or 2,mode=='weaker' and 480 or 690)
  if mode=='reported' then
   st.health=st.health-15
   L.Observed(e,damage(15,DMG_FALL,q.player),true,st)
  elseif mode=='switchback' then report(e,DMG_CRUSH,50,NULL)
  elseif mode=='replaced' then q.drive(e) end
  check(#q.calls==requests and pulses==events,mode..' early request or pulse')
  pass(.12)
  local ask=mode=='safe' or mode=='partial' or mode=='double' or mode=='half' or q.veto or q.block or mode=='head'
  local due=ask and ((mode=='head' and total*1.16 or total)-paid)*st.full/100 or 0
  local loss=mode=='reported' and 15 or (q.veto or q.block) and 0 or q.half and due/2 or due
  check(near(st.health,st.full-loss) and near(st.asked,due),mode..' controller health or requested difference')
  check(#q.calls-requests==(ask and 1 or 0) and near(p.m.harm or 0,mode=='switchback' and total or paid),mode..' prior owner')
  -- An initial veto has no early settlement. It retains the ordinary
  -- local touchdown signal, with no accepted injury or head decision.
  check(q.heads-heads==(mode=='head' and 1 or 0) and pulses-events==((loss>0 or mode=='refused') and 1 or 0),mode..' feedback')
  goes(e) q.scale,q.half,q.veto,q.block=100,nil,nil,nil
 end
end

function S.impact_window_foot()
 local q,M,L,life=dropScene()
 for _,mode in ipairs({'ordinary','copy','active','unbraced','nonwinner','null','missing','newfloor'}) do
  local e,p=q.make()
  local count=#q.calls
  e.bodies[0].v=Vector(0,0,-602.5)
  local row=q.row(e,14,602.5)
  if mode=='missing' then row.HitEntity=nil end
  L.Plain(p,row)
  q.touch(e,17,600.64)
  report(e,DMG_CRUSH,50,NULL)
  pass(.02,.02)
  local st
  if mode=='copy' then life.rest.Snapshot(p,CurTime())
  elseif mode~='ordinary' then st=takeOver(q,L,e) end
  if mode=='unbraced' then st.upright=.55 end
  e.bodies[0].v=Vector(0,0,-591.24)
  L.Travel(st,p,e.bodies[0].v,CurTime(),Vector(0,0,33),true)
  if mode=='null' then
   row=q.row(e,14,628.02) row.HitEntity=NULL L.Contact(st,row,14)
  elseif mode=='newfloor' then
   local floor=q.platform() floor.bodies[0].moves=false
   q.touch(e,14,628.02,floor,Vector())
  else q.touch(e,mode=='nonwinner' and 17 or 14,628.02) end
  pass(.1)
  local initial=M.FallDamage(602.5,100,1)*.87
  local expected=st and initial or M.FallDamage(628.02,100,1)*.87
  local due=mode=='newfloor' and M.FallDamage(628.02,100,1)*.76-initial or 0
  check(near(p.m.harm,expected) and #q.calls-count==(due>0 and 1 or 0),mode..' support or limb mixup')
  check(not st or near(st.health,100-due),mode..' repeat foot charged')
  goes(e)
 end
end

function S.impact_window_return()
 local q,M,L,life=dropScene()
 for _,mode in ipairs({'ordinary','copy','plus','both','veto','active','handoff','trace'}) do
  local e,p=q.make()
  local count=#q.calls
  local st=mode=='active' and takeOver(q,L,e) or nil
  e.bodies[0].v=Vector(0,0,-600)
  q.touch(e,2,600)
  if not st then report(e,DMG_CRUSH,50,NULL) end
  if mode=='copy' or mode=='plus' then life.rest.Snapshot(p,CurTime()) end
  if mode=='plus' then q.touch(e,1,605) end
  if mode=='handoff' then st=takeOver(q,L,e) end
  local function sample(v)
   pass(.01,.01)
   e.bodies[0].v=Vector(0,0,v)
   return L.Travel(st,p,e.bodies[0].v,CurTime(),Vector(0,0,20),false)
  end
  sample(-600)
  check(not sample(230),mode..' stop reused an old sample')
  if mode=='trace' then
   sample(-630)
   local fast=sample(0)
   check(fast and fast.z==-630,'return trace lost its fresh approach')
   st=takeOver(q,L,e)
   L.Surface(st,fast,Vector(),vector_up,game.GetWorld(),1,2)
  else
   sample(140)
   if mode=='handoff' then pass(.01,.01) e.bodies[0].v=Vector(0,0,-630) else sample(-630) end
   q.touch(e,2,630)
   if not st then report(e,DMG_CRUSH,50,NULL,mode~='veto') end
  end
  local first=M.FallDamage(mode=='plus' and 605 or 600,100,1)
  local second=mode=='veto' and 0 or M.FallDamage(630,100,1)
  check(#q.calls==count and p.landing.id==2,mode..' missing flight at 40 ms')
  if mode=='both' then check(near(life.rest.Snapshot(p,CurTime()).harm,first+second),'copy both pending groups') end
  pass(.12,.01)
  check(not p.landing.pending and #q.calls-count==(mode=='active' and 2 or st and 1 or 0),mode..' pending request count')
  local harm=mode=='active' and 0 or st and first or first+second
  check(near(p.m.harm or 0,harm,.025),mode..' separate loose injuries with natural decay')
  check(not st or near(st.health,100-second-(mode=='active' and first or 0)),mode..' separate active injuries')
  goes(e)
 end
end

function S.impact_window_verdict()
 local q,M,L,life=dropScene()
 for _,mode in ipairs({'fall','veto','crush','active','refused'}) do
  local e,p=q.make()
  local st=(mode=='active' or mode=='refused') and takeOver(q,L,e) or nil
  q.touch(e,2,610)
  -- The next physics step can run before a due timer. Its first verdict
  -- still counts even though the stronger limb missed the ranking window.
  clock=clock+.06
  q.touch(e,1,740)
  local accepted=mode~='veto' and mode~='refused'
  local d=damage(12,mode=='crush' and DMG_CRUSH or DMG_FALL,q.player)
  if st and accepted then st.health=st.health-12 end
  L.Observed(e,d,accepted,st,not st and p or nil)
  settle() pass(.09)
  local expected=mode=='crush' and M.FallDamage(610,100,1) or mode=='fall' and 12 or 0
  check(near(p.m.harm or 0,expected) and #q.calls==0 and p.landing.part==2,mode..' late verdict')
  check(not st or st.health==(accepted and 88 or 100),mode..' duplicate request')
  goes(e)
 end
end

-- The best contact arrived before the deadline, but the post-damage
-- verdict shares the next simulation step with a late timer.
function S.impact_window_peak()
 local q,M,L,life=dropScene()
 for _,kind in ipairs({DMG_FALL,DMG_CRUSH}) do
  for _,phase in ipairs({'same','later','weak','equal','expired','settled','peakthenweak','recoil','recoilexpired'}) do
   for _,mode in ipairs({'normal','copy','off'}) do
    for _,first in ipairs({true,false}) do
     for _,second in ipairs({true,false}) do
      local e,p=q.make()
      local label=kind..' / '..phase..' / '..mode..' / '..tostring(first)..' to '..tostring(second)
      local start=CurTime()
      e.bodies[0].v=Vector(0,0,-690)
      q.touch(e,phase=='equal' and 17 or 14,500) report(e,kind,12,NULL,first)
      if mode=='copy' then life.rest.Snapshot(p,start) end
      local expired=phase=='expired' or phase=='recoilexpired'
      if phase=='recoilexpired' then
       clock=start+.015
       e.bodies[0].v=Vector(0,0,100)
       L.Travel(nil,p,e.bodies[0].v,clock,Vector(0,0,21),false)
      end
      clock=start+(phase=='same' and 0 or expired and .045001 or .04)
      if phase=='equal' then q.touch(e,14,500) else q.touch(e,2,phase=='weak' and 480 or 690) end
      if phase=='settled' then report(e,kind,23,NULL,first)
      elseif phase=='peakthenweak' then q.touch(e,1,480)
      elseif phase=='recoil' then
       clock=start+.041
       e.bodies[0].v=Vector(0,0,100)
       L.Travel(nil,p,e.bodies[0].v,clock,Vector(0,0,21),false)
      end
      clock=start+(mode=='off' and .045001 or .06)
      report(e,kind,23,NULL,second)
      if mode=='off' then
       RunConsoleCommand('mmdhl_life','0') RunConsoleCommand('mmdhl_life','1')
       p=life.cast[e]
      end
      settle() pass(.09,.015)
      local foot=first and (kind==DMG_FALL and 12 or M.FallDamage(500,100,1)*.87) or 0
      local torso=kind==DMG_FALL and 23 or M.FallDamage(690,100,1)
      local expected=second and torso or mode=='copy' and foot or 0
      if phase=='weak' or phase=='equal' or expired then expected=foot
      elseif phase=='settled' then expected=first and torso or 0 end
      check(near(p.m.harm or 0,expected,.005) and #q.calls==0,label..' got '..tostring(p.m.harm)..' expected '..expected)
      goes(e)
     end
    end
   end
  end
  local e,p=q.make()
  e.bodies[0].v=Vector(0,0,-690)
  q.touch(e,14,500) report(e,kind,12,NULL,false)
  clock=clock+.04
  q.touch(e,2,690)
  clock=clock+.026
  report(e,kind,23,NULL,true)
  settle() pass(.09,.015)
  check((p.m.harm or 0)==0 and #q.calls==0,'a report after 65 ms cannot undo the veto')
  goes(e)
 end
end

function S.impact_window_recoil()
 local q,M,L,life=dropScene()
 for _,kind in ipairs({DMG_FALL,DMG_CRUSH}) do
  for _,mode in ipairs({'ordinary','copy','takeover','off','veto'}) do
   local e,p=q.make()
   e.bodies[0].v=Vector(0,0,-600)
   q.touch(e,2,600)
   pass(.015,.015)
   e.bodies[0].v=Vector(0,0,100)
   L.Travel(nil,p,e.bodies[0].v,CurTime(),Vector(0,0,21),false)
   pass(.015,.015)
   -- The first report arrives while the root is still rising. There
   -- has been no new approach to attach that verdict to.
   report(e,kind,12,q.player,mode~='veto')
   local saved,st
   if mode=='takeover' then st=takeOver(q,L,e)
   elseif mode=='off' then
    RunConsoleCommand('mmdhl_life','0')
    saved=e.EntityMods.MMDHLLife
    RunConsoleCommand('mmdhl_life','1')
    p=life.cast[e]
   elseif mode~='ordinary' then saved=life.rest.Snapshot(p,CurTime()) end
   local amount=mode=='veto' and 0 or kind==DMG_FALL and 12 or M.FallDamage(600,100,1)
   check(not saved or near(saved.harm or 0,amount),mode..' missed the first verdict')
   if st then check(near(p.m.harm or 0,amount),mode..' outgoing injury') end
   pass(.12,.015)
   check(near(p.m.harm or 0,amount) and #q.calls==0 and (not st or st.health==100),mode..' wrong recoil total')
   goes(e)
  end
 end
end

-- A limb can still be coming down while the pelvis rebounds. It belongs
-- to this landing, even if its damage verdict precedes its collision.
function S.impact_window_limb_verdict()
 local q,M,L,life=dropScene()
 for _,kind in ipairs({DMG_CRUSH,DMG_FALL}) do
  for _,order in ipairs({'contact','report'}) do
   for _,reject in ipairs({'neither','first','second','both'}) do
    for _,mode in ipairs({'ordinary','before','between','after','repeat','takeover','off'}) do
     local e,p=q.make()
     local label=kind..' / '..order..' / '..reject..' / '..mode
     local first=reject~='first' and reject~='both'
     local second=reject~='second' and reject~='both'
     local foot=first and (kind==DMG_FALL and 12 or M.FallDamage(500,100,1)*.87) or 0
     local torso=kind==DMG_FALL and 23 or M.FallDamage(690,100,1)
     local function copy(amount)
      local d=life.rest.Snapshot(p,CurTime())
      check(near(d.harm or 0,amount,.005),label..' copy got '..tostring(d.harm)..' expected '..amount)
     end
     e.bodies[0].v=Vector(0,0,-690)
     q.touch(e,14,500) report(e,kind,12,NULL,first)
     if mode=='before' or mode=='repeat' then copy(foot) end
     pass(.015,.015)
     e.bodies[0].v=Vector(0,0,100)
     L.Travel(nil,p,e.bodies[0].v,CurTime(),Vector(0,0,21),false)
     pass(.015,.015)
     if order=='contact' then q.touch(e,2,690) else report(e,kind,23,NULL,second) end
     if mode=='between' or mode=='repeat' then copy(foot) end
     if mode=='repeat' then pass(.005,.005) end
     if order=='contact' then report(e,kind,23,NULL,second) else q.touch(e,2,690) end
     local early=mode=='before' or mode=='between' or mode=='repeat'
     local expected=second and torso or early and foot or 0
     local st
     if mode=='after' or mode=='repeat' then copy(expected)
     elseif mode=='takeover' then st=takeOver(q,L,e)
     elseif mode=='off' then
      RunConsoleCommand('mmdhl_life','0') RunConsoleCommand('mmdhl_life','1')
      p=life.cast[e]
     end
     pass(.12,.015)
     check(near(p.m.harm or 0,expected,.005) and #q.calls==0 and (not st or st.health==100),label..' final amount')
     check(mode=='off' or p.landing.id==1,label..' recoil became a flight')
     goes(e)
    end
   end
  end
 end
 -- Multiple contacts can also share a clock value. Only a matching
 -- report can confirm a stronger measurement for an immediate copy.
 for _,accepted in ipairs({true,false}) do
  local e,p=q.make()
  local foot=M.FallDamage(500,100,1)*.87
  e.bodies[0].v=Vector(0,0,-690)
  q.touch(e,14,500) report(e,DMG_CRUSH,5,NULL)
  q.touch(e,3,690)
  local heads=q.heads
  check(near(life.rest.Snapshot(p,CurTime()).harm,foot) and q.heads==heads,'same-tick unconfirmed head')
  report(e,DMG_CRUSH,50,NULL,accepted)
  local result=accepted and M.FallDamage(690,100,1)*1.16 or foot
  check(near(life.rest.Snapshot(p,CurTime()).harm,result),'same-tick verdict')
  pass(.09)
  check(q.heads-heads==(accepted and 1 or 0) and near(p.m.harm,result) and #q.calls==0,'same-tick head roll')
  goes(e)
 end
end

function S.impact_window_order()
 local q,M,L,life=dropScene()
 for _,mode in ipairs({'contact','report','sample','between','early'}) do
  for _,accepted in ipairs({true,false}) do
   local e,p=q.make()
   q.touch(e,2,600) report(e,DMG_FALL,12,q.player)
   if mode=='early' then life.rest.Snapshot(p,CurTime()) end
   pass(.02,.02)
   L.Travel(nil,p,Vector(0,0,230),CurTime(),Vector(0,0,23),false)
   pass(.02,.02)
   e.bodies[0].v=Vector(0,0,-630)
   if mode=='sample' then L.Travel(nil,p,e.bodies[0].v,CurTime(),Vector(0,0,21),false) end
   if mode~='contact' then report(e,DMG_FALL,23,q.player,accepted) end
   if mode=='between' then
    check(near(life.rest.Snapshot(p,CurTime()).harm or 0,12),'only the first verdict has a matching contact')
   end
   q.touch(e,0,630)
   if mode=='contact' then report(e,DMG_FALL,23,q.player,accepted) end
   pass(.12,.02)
   check(p.landing.id==2 and near(p.m.harm or 0,accepted and 35 or 12,.015) and #q.calls==0,mode..' return verdict')
   if mode=='early' then check((p.m.last.land~=nil)==accepted,'the second touchdown retains its own response') end
   goes(e)
  end
 end
end

function S.impact_window_heads()
 local q,M,L,life=dropScene()
 life.HeadFaint=q.headDecision
 RunConsoleCommand('mmdhl_life_mortal','250')
 for _,chance in ipairs({0,15,100}) do
  RunConsoleCommand('mmdhl_life_head_faint',tostring(chance))
  for _,mode in ipairs({'ordinary','copy','takeover','off'}) do
   local e,p=q.make()
   p.m.seed,p.m.headRng=4,nil -- At 15% the second decision causes a faint.
   e.bodies[0].v=Vector(0,0,-600)
   q.touch(e,3,600) report(e,DMG_CRUSH,50,NULL)
   pass(.02,.02)
   L.Travel(nil,p,Vector(0,0,230),CurTime(),Vector(0,0,23),false)
   pass(.02,.02)
   e.bodies[0].v=Vector(0,0,-630)
   q.touch(e,3,630) report(e,DMG_CRUSH,50,NULL)
   if mode=='copy' then life.rest.Snapshot(p,CurTime())
   elseif mode=='takeover' then
    function M.HoldLife(ent) return ent==e and p.driven end
    takeOver(q,L,e)
   elseif mode=='off' then
    RunConsoleCommand('mmdhl_life','0') RunConsoleCommand('mmdhl_life','1')
    p=life.cast[e]
   end
   pass(.12,.02)
   local rolls=mode=='off' and 0 or chance==100 and 1 or 2
   check((p.m.headHits or 0)==rolls and (p.m.state=='out')==(rolls>0 and chance>0),mode..' head sequence at '..chance)
   check(#q.calls==0 and near(p.m.harm,(M.FallDamage(600,100,1)+M.FallDamage(630,100,1))*1.16,.02),mode..' head harm')
   goes(e)
  end
 end
end

-- A protection provider can inspect the duplicator while deciding whether
-- this particular attacker may hurt the body. Bound the failure explicitly
-- so the test cannot exhaust the stack on an unguarded implementation.
function S.impact_permission_snapshot()
 local q,M,L,life=dropScene()
 for _,mode in ipairs({'allow','deny','error','fall','fall-veto'}) do
  local fall=mode=='fall' or mode=='fall-veto'
  local veto=mode=='deny' or mode=='fall-veto'
  local e,p=q.make()
  local other,r=q.make()
  e.bodies[0].v=Vector(0,0,-620)
  q.touch(e,3,620) report(e,fall and DMG_FALL or DMG_CRUSH,10,q.player)
  q.touch(other,2,640) report(other,DMG_FALL,17,NULL)
  local calls,heads=0,q.heads
  local function copy(owner) return life.rest.Snapshot(owner,CurTime()) end
  function e:CPPICanDamage(attacker)
   calls=calls+1
   check(attacker==q.player and calls==1,'recursive permission call')
   check(not copy(p).harm,'permission still pending')
   check(near(copy(r).harm,17),'another actor can settle in a nested copy')
   if mode=='error' then error('permission fixture',0) end
   return not veto
  end
  if mode=='error' then
   local ok,err=pcall(copy,p)
   check(not ok and err=='permission fixture' and not p.m.harm,'permission error must unwind')
   e.CPPICanDamage=nil
  end
  local expected=veto and 0 or fall and 10 or M.FallDamage(620,100,1)*1.16
  for _=1,2 do check(near(copy(p).harm or 0,expected),mode..' early decision') end
  pass(.12)
  check(calls==1 and #q.calls==0 and near(p.m.harm or 0,expected),mode..' duplicate request')
  check(q.heads-heads==(veto and 0 or 1) and near(r.m.harm,17),mode..' head or nested injury')
  goes(e) goes(other)
 end
end

function S.impact_permission_transfer()
 local q,M,L,life=dropScene()
 for _,mode in ipairs({'release','takeover','binding','remove','queued','stronger'}) do
  local e,p=q.make()
  local n=q.heads
  e.bodies[0].v=Vector(0,0,-620)
  q.touch(e,3,620) report(e,DMG_CRUSH,10,q.player)
  local st
  function e:CPPICanDamage()
   self.CPPICanDamage=nil
   if mode=='release' then
    check(L.Release(nil,p,q.player)==false and not p.landing.released,'nested release replaced the pending decision')
   elseif mode=='takeover' then st=takeOver(q,L,e)
   elseif mode=='binding' then changes(e,{generation=3})
   elseif mode=='queued' then function e:IsMarkedForDeletion() return true end
   elseif mode=='stronger' then q.touch(e,2,690) report(e,DMG_CRUSH,17,q.player)
   else goes(e) end
   return true
  end
  local saved=life.rest.Snapshot(p,CurTime())
  pass(.1)
  local expected=mode=='release' and M.FallDamage(620,100,1)*1.16 or 0
  local final=mode=='stronger' and M.FallDamage(690,100,1) or expected
  check(near(saved.harm or 0,expected) and near(p.m.harm or 0,final),mode..' changed the original injury')
  check((not st or st.health==100) and #q.calls==0 and q.heads-n==(mode=='release' and 1 or 0),
        mode..' stale request or head decision')
  if mode~='remove' then goes(e) end
 end
end

function S.impact_pending_removal()
 local q,M,L,life=dropScene()
 for _,mode in ipairs({'live','queued','carrier','owner','ownerhook'}) do
  local e,p=q.make()
  local st=q.drive(e)
  local npc=E.new('npc_citizen',{rig=rig,health=100})
  st.npc=npc
  p.kind,p.npc,p.driven='body',npc,true
  local requests,checks=0,0
  function e:IsMarkedForDeletion() return self.removing end
  function npc:IsMarkedForDeletion() return self.removing end
  function e:CPPICanDamage()
   if mode=='carrier' then self.removing=true elseif mode=='owner' then npc.removing=true end
   return true
  end
  function npc:CPPICanDamage()
   checks=checks+1
   if mode=='ownerhook' then self.removing=true end
   return true
  end
  L.Hit=function(target,d)
   requests=requests+1
   npc.health=npc.health-d:GetDamage()
   L.Observed(npc,d,true,st)
  end
  L.Release(st,nil,q.player)
  q.touch(e,2,620)
  if mode=='queued' then e.removing=true end
  pass(.1)
  local loss=mode=='live' and M.FallDamage(620,100,1) or 0
  check(IsValid(e) and IsValid(npc),'queued entities are still valid this tick')
  check(near(npc.health,100-loss) and requests==(mode=='live' and 1 or 0),mode..' invalid recipient')
  check(checks==((mode=='ownerhook' or mode=='live') and 1 or 0),mode..' stale owner permission')
  goes(e)
 end
 -- A retired former carrier does not invalidate a genuine handoff of the
 -- same mind to a new body. The original NPC still owns the health.
 local npc=E.new('npc_citizen',{rig=rig,health=100})
 comes(npc,'npc') pass(.1)
 local old=ragdoll({rig=rig})
 comes(old,'body',{of=npc,driven=true,generation=31})
 changes(npc,{hidden=true})
 local prior=q.drive(old) prior.npc=npc
 local p=life.cast[old]
 L.Release(prior,nil,q.player)
 q.touch(old,2,620)
 local current=ragdoll({rig=rig})
 comes(current,'body',{of=npc,driven=true,generation=32})
 local active=q.drive(current) active.npc=npc
 function old:IsMarkedForDeletion() return true end
 check(life.cast[current]==p and p.landing.pending,'physical handoff retained the mind')
 local requests=0
 L.Hit=function(target,d)
  check(target==current and d:GetAttacker()==q.player,'current carrier and original thrower')
  requests=requests+1
  npc.health=npc.health-d:GetDamage()
  L.Observed(npc,d,true,active)
 end
 pass(.1)
 check(requests==1 and near(npc.health,100-M.FallDamage(620,100,1)),'retired former body blocked the real owner')
end

function S.impact_release_owner()
 local q,M,L,life=dropScene()
 life.HeadFaint=q.headDecision
 RunConsoleCommand('mmdhl_life_head_faint','100')
 for _,mode in ipairs({'head','grip','generation','removed','queued','takeover'}) do
  local e,p=q.make()
  local ply=you()
  e.bodies[0].v=Vector(0,0,-620)
  q.touch(e,mode=='head' and 3 or 2,620)
  report(e,DMG_CRUSH,10,q.player)
  local f=p.landing
  function e:CPPICanDamage()
   if mode=='grip' then p.gripSerial=(p.gripSerial or 0)+1
   elseif mode=='generation' then p.generation=p.generation+1
   elseif mode=='takeover' then takeOver(q,L,e)
   elseif mode=='queued' then function e:IsMarkedForDeletion() return true end
   elseif mode=='removed' then ply.valid=false end
   return true
  end
  local ok=L.Release(nil,p,ply)
  if mode=='head' then
   check(ok and f.released and p.m.state=='out' and p.m.headHits==1,'release keeps the head decision')
  else check(ok==false and not f.released,mode..' superseded thrower') end
  pass(.09)
  check(#q.calls==0 and (p.m.headHits or 0)==(mode=='head' and 1 or 0),mode..' release replay')
  goes(e)
 end
end

function S.impact_upgrade_feedback()
 local q,M,L,life=dropScene()
 local lands,care=0,0
 local happen,notice=life.Happen,life.Care
 function life.Happen(ent,kind,...)
  if kind=='land' then lands=lands+1 end
  return happen(ent,kind,...)
 end
 function life.Care(...)
  care=care+1
  return notice(...)
 end
 for _,mode in ipairs({'contact','report','same','weaker','veto','secondcopy'}) do
  local e,p=q.make()
  local before,seen=lands,care
  e.bodies[0].v=Vector(0,0,-690)
  q.touch(e,14,500) report(e,DMG_FALL,12,NULL)
  local first=p.landing.report
  check(near(life.rest.Snapshot(p,CurTime()).harm,12) and first.settled,'first injury recorded')
  pass(.015,.015)
  check(lands==before and care==seen,'first injury stayed quiet')
  if mode~='report' then q.touch(e,2,690) end
  local amount=mode=='same' and 12 or mode=='weaker' and 9 or 23
  report(e,DMG_FALL,amount,NULL,mode~='veto')
  if mode=='report' then q.touch(e,2,690) end
  if mode=='secondcopy' then check(near(life.rest.Snapshot(p,CurTime()).harm,23),'second injury recorded') end
  pass(.12)
  local fresh=mode=='contact' or mode=='report'
  local responses=fresh and 1 or 0
  check(lands-before==responses and care-seen==responses,mode..' landing and witness response')
  check(near(p.m.harm,(fresh or mode=='secondcopy') and 23 or 12) and #q.calls==0,mode..' accepted difference')
  check(first.settled,mode..' earlier receipt changed')
  goes(e)
 end
end

-- Interleaved engine callbacks can include several positive amounts
-- before the timer charges the winning contact. The last joint need not
-- be the one that supplied the strongest accepted fall.
function S.impact_fall_series()
 local q,M,L,life=dropScene()
 for _,mode in ipairs({'weak','equal','increasing','deniedweak','deniedpeak','reportonly','simultaneous'}) do
  for _,copied in ipairs({'never','foot','torso','both'}) do
   for order=0,7 do
    local e,p=q.make()
    local requests,heads=#q.calls,q.heads
    local label=mode..' / '..copied..' / '..order
    local function observe(mask,index,speed,amount,took)
     local first=bit.band(order,mask)~=0
     if first then report(e,DMG_FALL,amount,NULL,took) end
     if index then q.touch(e,index,speed) end
     if not first then report(e,DMG_FALL,amount,NULL,took) end
    end
    local function nextStep()
     if mode~='simultaneous' then pass(.015,.015) end
    end
    e.bodies[0].v=Vector(0,0,-750)
    observe(1,14,500,12,true)
    local foot=copied=='foot' or copied=='both'
    local torso=copied=='torso' or copied=='both'
    if foot then check(near(life.rest.Snapshot(p,CurTime()).harm,12),label..' foot copy') end
    nextStep()
    observe(2,2,690,23,true)
    local approved=p.landing.report
    if torso then check(near(life.rest.Snapshot(p,CurTime()).harm,23),label..' torso copy') end
    nextStep()
    local higher=mode=='increasing' or mode=='deniedpeak'
    local part=higher and 3 or mode~='reportonly' and 17 or nil
    observe(4,part,higher and 750 or 480,higher and 35 or mode=='equal' and 23 or 9,
            mode~='deniedweak' and mode~='deniedpeak')
    pass(.12,.015)
    local expected=mode=='increasing' and 35 or mode=='deniedpeak' and (torso and 23 or foot and 12 or 0) or 23
    check(near(p.m.harm or 0,expected) and near(p.landing.amount,expected),label..' got '..tostring(p.m.harm))
    check(#q.calls==requests and p.landing.id==1 and q.heads-heads==(mode=='increasing' and 1 or 0),label..' duplicate')
    if not higher then check(approved.actual==23 and p.landing.part==2,label..' weaker contact replaced the torso') end
    goes(e)
   end
  end
 end
end

function S.impact_fall_reports()
 local q,M,L,life=dropScene()
 for _,mode in ipairs({'earlier','protected','rising','alternating','recoil','recoilup'}) do
  local e,p=q.make()
  e.bodies[0].v=Vector(0,0,-730)
  if mode=='earlier' then report(e,DMG_FALL,23,q.player) pass(.055,.055) end
  q.touch(e,2,690)
  if mode~='earlier' then report(e,DMG_FALL,23,q.player) end
  local amounts=mode=='rising' and {25,29,35,42} or mode=='alternating' and {5,36,10,11} or {9,12,13,16}
  if mode=='recoilup' then
   check(near(life.rest.Snapshot(p,CurTime()).harm,23),'copied the first landing')
   amounts={35}
  end
  if mode=='recoil' or mode=='recoilup' then
   pass(.008,.008)
   e.bodies[0].v=Vector(0,0,120)
   L.Travel(nil,p,e.bodies[0].v,CurTime(),Vector(0,0,32),false)
  end
  for _,amount in ipairs(amounts) do
   pass(.008,.008)
   if mode~='recoil' and mode~='recoilup' then q.touch(e,14,490) end
   report(e,DMG_FALL,amount,NULL)
   if mode=='recoilup' then q.touch(e,1,480) end
  end
  if mode=='protected' then function e:CPPICanDamage(by) return by~=q.player end end
  pass(.12,.015)
  local expected=mode=='protected' and 0 or mode=='rising' and 42 or mode=='alternating' and 36 or mode=='recoilup' and 35 or 23
  check(near(p.m.harm or 0,expected) and #q.calls==0,mode..' lost the strongest approved report or its attacker')
  goes(e)
 end
end

function S.impact_fall_responses()
 local q,M,L,life=dropScene()
 life.rest.listeners[q.player]=true
 local lands,care,wires=0,0,0
 local happen,notice,write=life.Happen,life.Care,life.WriteEvent
 function life.Happen(ent,kind,...)
  if kind=='land' then lands=lands+1 end
  return happen(ent,kind,...)
 end
 function life.Care(...) care=care+1 return notice(...) end
 function life.WriteEvent(row)
  if row.ev=='land' then wires=wires+1 end
  return write(row)
 end
 for _,mode in ipairs({'contact','report','sample','lower','delayed','aftertimer'}) do
  local e,p=q.make()
  local l,c,w=lands,care,wires
  e.bodies[0].v=Vector(0,0,-600)
  q.touch(e,2,600) report(e,DMG_FALL,mode=='lower' and 23 or 12,NULL)
  pass(.015,.015)
  if mode=='aftertimer' then
   pass(.045,.015)
  else
   L.Travel(nil,p,Vector(0,0,230),CurTime(),Vector(0,0,23),false)
   pass(.015,.015)
   e.bodies[0].v=Vector(0,0,mode=='delayed' and 230 or -630)
   if mode=='sample' then L.Travel(nil,p,e.bodies[0].v,CurTime(),Vector(0,0,21),false) end
  end
  if mode~='contact' then report(e,DMG_FALL,mode=='lower' and 12 or 23,NULL) end
  if mode=='delayed' then
   pass(.005,.005)
   e.bodies[0].v=Vector(0,0,-630)
  end
  q.touch(e,0,630)
  if mode=='contact' then report(e,DMG_FALL,23,NULL) end
  pass(.12,.015)
  local later=mode=='aftertimer'
  check(near(p.m.harm,later and 12 or 35,.02) and p.landing.id==(later and 1 or 2),mode..' crossed flight boundary')
  check(lands-l==2 and care-c==2 and #q.calls==0,mode..' missing second response')
  -- The ordinary Life model filters a softer second reaction for half a
  -- second. A stronger second flight can still send another event.
  check(wires-w==(mode=='lower' and 1 or 2),mode..' wrong number of wire events '..(wires-w))
  goes(e)
 end
end

function S.impact_capped_limb()
 local q,M,L,life=dropScene()
 local lands,care=0,0
 local happen,notice=life.Happen,life.Care
 function life.Happen(ent,kind,...)
  if kind=='land' then lands=lands+1 end
  return happen(ent,kind,...)
 end
 function life.Care(...) care=care+1 return notice(...) end
 for _,mode in ipairs({'same','alias','different','step','wall','prop','expired'}) do
  local e,p=q.make()
  local l,c=lands,care
  e.bodies[0].v=Vector(0,0,-600)
  q.touch(e,2,600) report(e,DMG_FALL,12,NULL)
  pass(.008,.008)
  e.bodies[0].v=Vector(0,0,230)
  L.Travel(nil,p,e.bodies[0].v,CurTime(),Vector(0,0,23),false)
  pass(mode=='expired' and .06 or .016,.008)
  local d=q.row(e,14,470)
  if mode=='alias' then d.HitEntity=NULL
  elseif mode=='different' then d=q.row(e,14,470,q.platform(),Vector())
  elseif mode=='step' then d.HitPos=Vector(0,0,-5)
  elseif mode=='wall' then
   d.HitPos=d.PhysObject:GetPos()+Vector(1,0,0)
   d.HitNormal,d.OurOldVelocity=Vector(1,0,0),Vector(470,0,0)
  elseif mode=='prop' then d=q.row(e,14,0,q.platform(),Vector(0,0,470)) end
  check(near(L.Speed(d),470),mode..' local contact remains measurable')
  life.Impact(e,d.PhysObject,470,d.HitEntity,d)
  pass(.12,.015)
  local expected=(mode=='same' or mode=='alias') and 1 or 2
  check(lands-l==expected and care-c==expected,mode..' local response count '..(lands-l))
  check(near(p.m.harm,12) and #q.calls==0 and p.landing.id==1,mode..' extra injury')
  goes(e)
 end
end

function S.impact_rotating_contact()
 local q,M,L,life=dropScene()
 local body=q.make()
 local spin=q.row(body,14,60)
 spin.HitPos=spin.PhysObject:GetPos()+Vector(12,0,-1)
 for _=1,128 do
  spin.OurOldAngularVelocity=Vector(0,0/0,0)
  check(L.Quiet(spin) and L.Speed(spin)==0,'invalid spin')
  spin.OurOldAngularVelocity=Vector(0,math.deg(50),0)
  check(not L.Quiet(spin) and near(L.Speed(spin),660),'valid spin after a malformed sample')
 end
 goes(body)
 for _,owner in ipairs({'loose','active'}) do
  for _,mode in ipairs({'map','alias','fixed','isolated','outward','invalid','still'}) do
   local e,p=q.make()
   local st=owner=='active' and takeOver(q,L,e) or nil
   local before=#q.calls
   local floor=mode=='fixed' and q.platform() or nil
   if floor then floor.bodies[0].moves=false end
   local d=q.row(e,14,60,floor,floor and Vector())
   if mode=='alias' then d.HitEntity=NULL end
   d.HitPos=d.PhysObject:GetPos()+Vector(12,0,-1)
   local spin=mode=='outward' and -50 or mode=='invalid' and 0/0 or mode=='still' and 0 or 50
   d.OurOldAngularVelocity=Vector(0,math.deg(spin),0)
   e.bodies[0].v=mode=='isolated' and Vector() or Vector(0,0,-640)
   local speed=L.Speed(d)
   local eligible=mode=='map' or mode=='alias' or mode=='fixed'
   if eligible then check(near(speed,660),mode..' closing speed') end
   if st then L.Contact(st,d,14)
   elseif speed>=life.FALLS then life.Impact(e,d.PhysObject,speed,d.HitEntity,d) end
   pass(.1)
   local expected=eligible and M.FallDamage(660,100,1)*(st and .76 or .87) or 0
   local paid=st and 100-st.health or p.m.harm or 0
   check(near(paid,expected) and #q.calls-before==(eligible and 1 or 0),owner..' / '..mode..' angular landing')
   goes(e)
  end
 end
end
