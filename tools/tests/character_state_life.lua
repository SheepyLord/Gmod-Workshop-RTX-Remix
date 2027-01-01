-- Extend the Life fixtures inside their ordinary simulated GMod environment.
local function stateActors()
 MASK_SOLID,MOVETYPE_VPHYSICS=33570827,6
 function E:GetMoveType() return 0 end
 local life=serverSide()
 local owner=you()
 local ent=ragdoll({rig=rig})
 comes(ent,'ragdoll') pass(.2)
 local function request(verb,target,by,token)
  target=target or ent
  local s=life.Selection(target)
  return life.Asked(by or owner,target,verb,'',token or s and s.token)
 end
 return life,owner,ent,life.cast[ent],request
end

function S.bound_actions()
 local life,host,ent,p,request=stateActors()
 local guest=you({host=false})
 check(#K.STATES==7 and life.BOUND==15 and life.ASK_AT.voice==11 and life.ASK_AT.faint==12 and life.ASK_AT.kill==14)
 local function send(verb,who,token,target)
  net.Start(life.NET_ASK)
  net.WriteUInt(token and life.BOUND or life.ASK_AT[verb],4)
  net.WriteEntity(target or ent) net.WriteString('')
  if token then net.WriteUInt(life.ASK_AT[verb] or 0,4) net.WriteUInt(token,31) end
  net.SendToServer()
  deliver(sent[#sent],who)
 end
 local token=life.Selection(ent).token
 check(token>0 and token<2^31 and life.Selection(ent).state=='awake')
 net.BytesLeft=function() return 4,34 end
 send('kill',host,token)
 net.BytesLeft=nil
 send('kill',host) send('sleep',host) send('passive',host,0) send('unknown',host,token)
 check(not p.episode and p.m.state=='awake','legacy or malformed requests cannot impose a state')
 mmdhl.OwnsEntity=function(who,e) return who==host end
 send('sleep',guest,token)
 check(not p.episode,'a guest cannot select an owned body')
 ent:SetNW2Bool('MMDHLPhysicsTestCopy',true)
 check(not request('kill') and p.m.state=='awake','no test copy')
 ent:SetNW2Bool('MMDHLPhysicsTestCopy',false)
 ent.CPPICanTool=function() return false end
 check(not request('kill') and p.m.state=='awake','a CPPI veto is final')
 ent.CPPICanTool=nil
 gamemode.Call=function() return false end
 check(not request('passive') and p.m.state=='awake','a property veto is final')
 gamemode.Call=function() return true end
 send('sleep',host,token)
 check(p.m.manualSleep and life.Selection(ent).sleep and p.episode==1,'accepted server selection')
 send('wake',host,token)
 check(p.m.manualSleep and p.episode==1,'the old actor token has expired')
 token=life.Selection(ent).token
 changes(ent,{generation=2})
 check(token~=life.Selection(ent).token and not request('wake',ent,host,token),'new binding')
 local other=ragdoll({rig=rig,index=ent.index})
 goes(ent) ent.valid=false comes(other,'ragdoll') pass(.2)
 check(not request('kill',other,host,token) and life.cast[other].m.state=='awake','index reuse')
 local player=you({host=false}) comes(player,'player')
 check(not request('sleep',player) and not request('kill',player),'players excluded')
 goes(player) goes(other)
end

-- Source queues removal until the end of the frame. During the callbacks
-- below the entity is still valid, registered and using the same generation.
local function delayedRemoval(e)
 function e:Remove() self.removing=true end
 function e:IsMarkedForDeletion() return self.removing==true end
end

function S.settlement_authority()
 local life,host,first=stateActors()
 goes(first)
 local guest,other=you({host=false}),you({host=false})
 local home=guest.pos
 for _,verb in ipairs({'sleep','kill','lifeless'}) do
  for _,mode in ipairs({'allowed','pre','owner','tool','distance','queued','permission'}) do
   local e=ragdoll({rig=rig})
   delayedRemoval(e)
   comes(e,'ragdoll') pass(.2)
   local p,token=life.cast[e],life.Selection(e).token
   local owner,tool,notified=guest,mode~='pre',0
   mmdhl.OwnsEntity=function(who,body) return body~=e or who==owner end
   function e:CPPICanTool()
    if mode=='permission' and notified>0 then self:Remove() end
    return tool
   end
   hook.Add('MMDHLLifeFeeling','StateAuthority',function(body,feeling)
    if body~=e or feeling~='pain' then return end
    notified=notified+1
    if mode=='owner' then owner=other
    elseif mode=='tool' then tool=false
    elseif mode=='queued' then e:Remove()
    elseif mode=='distance' then guest.pos=Vector(4000,0,0) end
   end)
   local d=damage(20,DMG_BULLET,host,{pos=Vector(0,0,44)})
   hook.Run('EntityTakeDamage',e,d)
   hook.Run('PostEntityTakeDamage',e,d,true)
   local ok=life.Asked(guest,e,verb,'',token)
   local label=verb..' '..mode
   check(notified==(mode=='pre' and 0 or 1),label..' callback order')
   if mode=='queued' or mode=='permission' then
    check(IsValid(e) and e:IsMarkedForDeletion(),label)
    check(not life.SetRest(p,'lifeless'),label..' direct rest after removal')
    guest.trace={Entity=e,PhysicsBone=6}
    hook.Run('OnPhysgunPickup',guest,e)
    check(not p.heldBy,label..' pickup after removal')
   end
   check(ok==(mode=='allowed'),label..' permission')
   if ok and verb=='lifeless' then check(p.rest=='lifeless',label)
   elseif ok then check(p.m.state==(verb=='kill' and 'dead' or 'asleep'),label)
   else check(p.m.state=='awake' and life.Selection(e).token==token,label..' stale change') end
   hook.Remove('MMDHLLifeFeeling','StateAuthority')
   guest.pos=home
   settle()
   check(near(p.m.harm,20),label..' the accepted injury must count exactly once')
   goes(e)
  end
 end
end

local function nestedInjury(life,host)
 for _,mode in ipairs({'timer','request','denied','veto','fatal','head'}) do
  local fatal,head=mode=='fatal',mode=='head'
  RunConsoleCommand('mmdhl_life_mortal',fatal and '5' or '100')
  if head then
   RunConsoleCommand('mmdhl_life_headshot','0')
   RunConsoleCommand('mmdhl_life_head_faint','100')
  end
  local ent=ragdoll({rig=rig})
  comes(ent,'ragdoll') pass(.2)
  local p=life.cast[ent]
  local token=p.selection
  local nested,outer,calls,deciding=nil,nil,0,false
  hook.Add('MMDHLLifeFeeling','NestedInjury',function(body,kind)
   if body~=ent or kind~='pain' then return end
   calls=calls+1
   deciding=life.rest.Deciding(p)
   if mode=='denied' then ent.CPPICanTool=function() return false end end
   nested=life.Asked(host,ent,fatal and 'lifeless' or 'sleep','',p.selection)
   ent.CPPICanTool=nil
  end)
  sent={}
  local d=damage(20,DMG_BULLET,host,{pos=Vector(0,0,44)})
  if head then hook.Run('ScaleNPCDamage',ent,1,d) end
  hook.Run('EntityTakeDamage',ent,d)
  hook.Run('PostEntityTakeDamage',ent,d,mode~='veto')
  if mode~='timer' then outer=life.Asked(host,ent,'passive','',token) end
  settle() pass((fatal or head) and .15 or 1.5)
  hook.Remove('MMDHLLifeFeeling','NestedInjury')
  local hits=0
  for _,message in ipairs(messages(life.NET_EPISODE)) do
   sent.reading=message.data at=1
   for _=1,net.ReadUInt(5) do
    local event=life.ReadEvent()
    local episode=net.ReadUInt(23)
    if event.index==ent:EntIndex() then
     if event.ev=='hit' then
      hits=hits+1
      check(episode==math.floor(((fatal or head) and p.selection or token)/256),mode..' stale episode')
     end
     check(fatal or not (event.v and event.v:find('^hurt')),mode..' late cry')
    end
   end
  end
  local accepted=mode~='veto'
  local sleep=accepted and mode~='denied'
  check(hits==(accepted and 1 or 0) and calls==hits,mode..' hit count '..hits)
  local harm=head and 60 or accepted and 20 or 0
  check(near(p.m.harm or 0,harm) and near(ent.EntityMods.MMDHLLife.harm or 0,harm),mode..' saved injury')
  check(deciding==(fatal or head) and not life.rest.Deciding(p),mode..' decision lifetime')
  if head then
   check(not nested and not outer and p.m.headHits==1 and p.m.faint,'a listener bypassed the head decision')
   check(life.Asked(host,ent,'wake','',p.selection) and p.m.harm==60,'authorized recovery')
  elseif fatal then
   check(not nested and not outer and p.rest=='dead' and p.m.plan,'a listener evaded mortality')
   check(life.Asked(host,ent,'awake','',p.selection) and p.m.harm==0 and not p.m.plan,'deliberate revival')
  else
   check((not not nested)==sleep and (not outer)==sleep,mode..' request ownership')
   check(p.episode==1 and p.m.state==(sleep and 'asleep' or 'going'),mode..' choice')
  end
  goes(ent)
 end
end

function S.settlement_cue()
 local life,host,first=stateActors()
 goes(first)
 life.rest.listeners[host]=true
 for _,verb in ipairs({'sleep','faint','passive','kill','lifeless','revoked','veto'}) do
  local ent=ragdoll({rig=rig})
  comes(ent,'ragdoll') pass(.2)
  local p,token=life.cast[ent],life.Selection(ent).token
  local tool=true
  function ent:CPPICanTool() return tool end
  hook.Add('MMDHLLifeFeeling','CuePermission',function(body,kind)
   if body==ent and kind=='pain' and verb=='revoked' then tool=false end
  end)
  sent={}
  -- This unsent gesture belongs to the outgoing plan, unlike the injury.
  life.Show(p,{ev='wink',s=.4},CurTime())
  local d=damage(20,DMG_BULLET,host,{pos=Vector(0,0,44)})
  hook.Run('EntityTakeDamage',ent,d)
  hook.Run('PostEntityTakeDamage',ent,d,verb~='veto')
  local action=(verb=='revoked' or verb=='veto') and 'sleep' or verb
  local changed=life.Asked(host,ent,action,'',token)
  check(changed==(verb~='revoked'),verb..' permission')
  hook.Remove('MMDHLLifeFeeling','CuePermission')
  local function events()
   local hits=0
   for _,message in ipairs(messages(life.NET_EPISODE)) do
    sent.reading=message.data at=1
    for _=1,net.ReadUInt(5) do
     local e=life.ReadEvent()
     local episode=net.ReadUInt(23)
     if e.index==ent:EntIndex() then
      if e.ev=='hit' then
       hits=hits+1
       check(episode==math.floor(token/256),verb..' wrong episode')
      end
      check(not changed or e.ev~='wink',verb..' obsolete intent')
     end
    end
   end
   check(hits==(verb=='veto' and 0 or 1),verb..' hits '..hits)
  end
  events() settle() pass(.18) events()
  check(near(p.m.harm or 0,verb=='veto' and 0 or 20),verb..' damage')
  goes(ent)
 end
 nestedInjury(life,host)
end

function S.settlement_head()
 local q,M,L,life=dropScene()
 life.HeadFaint=q.headDecision
 for _,chance in ipairs({100,0}) do
  RunConsoleCommand('mmdhl_life_head_faint',tostring(chance))
  for _,kind in ipairs({DMG_FALL,DMG_CRUSH}) do
   for _,mode in ipairs({'pickup','release','change','manual','lifeless','menu','veto','fatal'}) do
    local ent,p=q.make()
    local label=mode..' / '..chance..' / '..kind
    RunConsoleCommand('mmdhl_life_mortal',mode=='fatal' and '5' or '250')
    ent.bodies[0].v=Vector(0,0,-610)
    q.touch(ent,3,610)
    report(ent,kind,12,q.player,mode~='veto')
    check(p.landing.pending,label..' no pending contact')
    local eligible=mode~='veto' and mode~='fatal'
    local faint=eligible and chance==100
    if mode=='release' then L.Release(nil,p,q.player)
    elseif mode=='change' then check(life.rest.Change(p,'sleep',clock)==(not faint),label..' stale direct change')
    elseif mode=='manual' then check(life.SetRest(p,'passive')==(not faint),label..' stale rest')
    elseif mode=='lifeless' then check(life.SetRest(p,'lifeless')==(not faint),label..' stale removal')
    elseif mode=='menu' then check(life.Asked(q.player,ent,'sleep','',p.selection)==(not faint),label..' stale request')
    else
     q.player.trace={Entity=ent,PhysicsBone=6}
     hook.Run('OnPhysgunPickup',q.player,ent)
     check(p.heldBy==q.player and p.heldBody==6,label..' physical grip')
     hook.Run('PhysgunDrop',q.player,ent)
    end
    local expected=mode=='veto' and 0 or kind==DMG_FALL and 12 or M.FallDamage(610,100,1)*1.16
    for _,wait in ipairs({0,.13}) do
     if wait>0 then pass(wait,.015) end
     check((p.m.headHits or 0)==(eligible and 1 or 0),label..' head decisions')
     check(near(p.m.harm or 0,expected) and #q.calls==0,label..' charge')
     if mode=='fatal' then check(p.m.plan and not p.m.faint,label..' death')
     elseif faint then check(p.m.state=='out' and p.cause=='head',label..' head faint') end
    end
    goes(ent)
   end
  end
 end
end

function S.settlement_grip()
 local q,_,_,life=dropScene()
 life.HeadFaint=q.headDecision
 RunConsoleCommand('mmdhl_life_head_faint','100')
 for _,mode in ipairs({'generation','removed','queued','newer','drop'}) do
  local ent,p=q.make()
  delayedRemoval(ent)
  ent.bodies[0].v=Vector(0,0,-610)
  q.touch(ent,3,610)
  report(ent,DMG_FALL,12,q.player)
  local function pickup(i)
   q.player.trace={Entity=ent,PhysicsBone=i}
   hook.Run('OnPhysgunPickup',q.player,ent)
  end
  hook.Add('MMDHLLifeFeeling','ReplaceGrip',function(body,kind)
   if body~=ent or kind~='faint' then return end
   if mode=='generation' then changes(ent,{generation=2})
   elseif mode=='removed' then goes(ent)
   elseif mode=='queued' then ent:Remove()
   else pickup(10) end
  end)
  if mode=='drop' then
   -- The outgoing mover's drop must not end a grip taken by the callback.
   p.movedBy=q.player
   hook.Run('PhysgunDrop',q.player,ent)
  else pickup(6) end
  hook.Remove('MMDHLLifeFeeling','ReplaceGrip')
  if mode=='queued' then check(IsValid(ent) and ent:IsMarkedForDeletion(),mode) end
  check(p.m.headHits==1 and near(p.m.harm,12),mode..' one accepted decision')
  check(p.heldBody==((mode=='newer' or mode=='drop') and 10 or nil),mode..' stale pickup')
  if mode~='removed' then goes(ent) end
 end
end

function S.settlement_snapshot()
 local q,_,_,life=dropScene()
 for _,allow in ipairs({false,true}) do
  local ent,p=q.make()
  ent.bodies[0].v=Vector(0,0,-610)
  q.touch(ent,2,610)
  report(ent,DMG_FALL,12,q.player)
  local requests=0
  function ent:CPPICanDamage()
   requests=requests+1
   check(requests==1,'recursive request')
   local nested=life.rest.Snapshot(p,clock)
   check(not nested.harm and not p.m.last.land,'a nested copy consumed the pending response')
   return allow
  end
  local saved=life.rest.Snapshot(p,clock)
  pass(.12)
  check(requests==1 and near(saved.harm or 0,allow and 12 or 0),'outer decision')
  check(not p.m.last.land and #q.calls==0,'a delayed response escaped the verdict')
  goes(ent)
 end
end

function S.settlement_reports()
 local q,_,L,life=dropScene()
 local happen,care=life.Happen,life.Care
 local land,witness=0,0
 function life.Happen(ent,kind,...)
  if kind=='land' then land=land+1 end
  return happen(ent,kind,...)
 end
 function life.Care(...) witness=witness+1 return care(...) end
 for _,mode in ipairs({'ordinary','early','late','small','veto','lower'}) do
  local ent,p=q.make()
  local function touch(part,speed,amount,took)
   ent.bodies[0].v=Vector(0,0,-730)
   q.touch(ent,part,speed)
   report(ent,DMG_FALL,amount,NULL,took)
  end
  sent={} land,witness=0,0
  touch(14,500,mode=='small' and 3 or 12,mode~='veto')
  if mode=='early' then life.rest.Snapshot(p,clock) end
  pass(.015,.015)
  if mode=='late' then life.rest.Snapshot(p,clock) end
  touch(2,690,23)
  pass(.015,.015)
  if mode=='lower' then touch(15,480,9) else touch(15,730,35) end
  pass(.15,.015)
  local wire=0
  told(life,function(e) if e.index==ent:EntIndex() and e.ev=='land' then wire=wire+1 end end)
  check(land==1 and witness==1 and wire==1,mode..' responses '..land..' / '..witness..' / '..wire)
  check(near(p.m.harm,mode=='lower' and 23 or 35,.025) and #q.calls==0,mode..' amount')
  pass(.6)
  L.Release(nil,p,q.player)
  touch(2,690,23) pass(.12)
  check(land==2 and witness==2,mode..' next landing suppressed')
  goes(ent)
 end
 -- The second approval's zero timer beats the physics sample proving
 -- whether a rising pelvis has actually returned to the support.
 for _,mode in ipairs({'recoil','return','stronger','veto','sleep','rebind'}) do
  local ent,p=q.make()
  sent={} land,witness=0,0
  ent.bodies[0].v=Vector(0,0,-600)
  q.touch(ent,2,600) report(ent,DMG_FALL,12,NULL)
  pass(.008,.008)
  ent.bodies[0].v=Vector(0,0,230)
  L.Travel(nil,p,ent.bodies[0].v,clock,Vector(0,0,23),false)
  pass(.008,.008)
  report(ent,DMG_FALL,23,NULL,mode~='veto')
  pass(.008,.008)
  if mode=='stronger' then report(ent,DMG_FALL,35,NULL) pass(.006,.006) end
  check(land==1 and witness==1,mode..' premature second response')
  if mode~='recoil' then
   ent.bodies[0].v=Vector(0,0,-630)
   q.touch(ent,0,630)
  end
  if mode=='sleep' then check(life.SetRest(p,'asleep'))
  elseif mode=='rebind' then changes(ent,{generation=2}) end
  pass(.12,.015)
  local expected=(mode=='return' or mode=='stronger') and 2 or 1
  local wire=0
  told(life,function(e) if e.index==ent:EntIndex() and e.ev=='land' then wire=wire+1 end end)
  check(land==expected and witness==expected and wire==expected,mode..' deferred response')
  local harm=({recoil=23,['return']=35,stronger=47,veto=12,sleep=35,rebind=0})[mode]
  check(near(p.m.harm or 0,harm,.025) and #q.calls==0,mode..' deferred charge')
  goes(ent)
 end
end

function S.settlement_spin()
 local q,M,L,life=dropScene()
 local ent,p=q.make()
 check(not mmdhl.bodySound)
 ent.bodies[0].v=Vector(0,0,-610)
 local row=q.row(ent,3,0)
 row.HitPos=Vector(10,0,0)
 life.Collided(ent,row)
 for _,w in ipairs({{},'invalid',Vector(0,0/0,0),Vector(0,.05,0)}) do
  row.OurOldAngularVelocity=w
  life.Collided(ent,row)
 end
 check(not (p.landing and p.landing.pending),'missing or invalid spin')
 row.OurOldAngularVelocity=Vector(0,math.deg(61),0)
 check(near(L.Speed(row),610),'point speed')
 life.Collided(ent,row)
 check(p.landing and p.landing.pending,'angular world contact')
 pass(.13)
 check(#q.calls==1 and near(p.m.harm,M.FallDamage(610,100,1)*1.16),'one angular injury')
end

function S.loose_grip()
 waterWorld()
 local life,owner,ent,p,request=stateActors()
 jointed({[ent]={bodies=ent.bodies,plan={}}})
 local function pick(index)
  owner.trace={Entity=ent,PhysicsBone=index}
  hook.Run('OnPhysgunPickup',owner,ent)
  check(p.heldBody==index and life.Held(ent),'wrong grip')
 end
 local function free(index)
  local b=life.Muscles(ent)
  local other=false
  for i,ch in ipairs(B.CHANNELS) do
   local s=b and b.share[i] or 0
   if B.Chain(ch[2])==B.Chain(index) then check(s==0,'fighting the selected chain at '..ch[1])
   elseif s>.03 then other=true end
  end
  return other
 end
 pick(6)
 local movement=false
 for i=1,10 do
  pass(.2)
  if free(6) then movement=true end
 end
 check(movement,'reserving the forearm disabled the other limbs')
 local drop,release=p.m.last.drop,p.m.last.release
 hook.Run('PhysgunDrop',owner,ent)
 pick(10) settle()
 check(p.m.last.drop==drop and p.m.last.release==release,'late release crossed a new grip')
 B.Play(p.b,clock,'guard')
 pass(.2) check(free(10),'the newly free arm stayed blocked')
 B.Play(p.b,clock,'pull')
 hook.Run('PhysgunDrop',owner,ent)
 settle() pass(.1) free(10)
 check(not life.Held(ent) and not p.heldBody and not p.b.gripped,'drop left a hold behind')
 pick(16)
 check(request('passive'),'manual passive while held')
 B.Play(p.b,clock,'jerk',{angles={kneeR=48,elbowL=36},rise=.05,hold=.34})
 pass(.1) check(free(16),'passive impact should reach a free limb')
 hook.Run('PhysgunDrop',owner,ent)
 settle() pass(.1) free(16)
 check(not p.b.gripped and p.m.manualPassive,'drop changed the passive choice')
 check(request('wake'))
 pick(7)
 changes(ent,{generation=2})
 check(not p.b.gripped and not p.movedBy,'a stale grip crossed a new binding')
 goes(ent)
end

function S.release_without_driver()
 waterWorld()
 local life,owner,ent,p,request=stateActors()
 mmdhl.anatomy={active=false,Tracked=function() return {} end}
 local function quiet(seconds)
  pass(seconds)
  check(not p.b.on and not p.b.deferred and not p.b.releasing,'unused motor retained a handoff')
  check(not p.place and not p.over and (life.movers.moving or 0)==0,'retained a movement slot')
 end
 check(request('passive') and not p.b.on,'anatomy is disabled')
 quiet(120)
 check(request('wake')) quiet(12)
 check(request('sleep')) quiet(120)
 check(request('wake'))
 mmdhl.anatomy.active=true
 check(request('passive') and p.b.deferred,'waiting for the tracker')
 quiet(.65)
 check(request('wake'))
 check(request('sleep') and p.b.deferred,'another short wait')
 check(request('wake') and not p.b.deferred and not p.b.on,'Wake must cancel immediately')
 quiet(.65)
 goes(ent)
end

function S.explicit_rest()
 local life,owner,ent,p,request=stateActors()
 local m=p.m
 m.harm,m.harmAt,m.vigour,m.tired=31,clock,.19,.82
 m.air=.42 m.lungs={at=clock,v=.34,full=1}
 p.processed=8
 check(request('sleep') and m.manualSleep and m.state=='asleep' and life.Stage(ent)==1,'sleep')
 check(not request('sleep') and not request('calm') and not request('awake'),'no implicit restore')
 for _,event in ipairs({'greet','touch','startle','lift','release','drop','wake','friend','photo','sigh','effort'}) do
  check(not life.Happen(ent,event,.9,{by=owner}) and m.state=='asleep',event)
 end
 check(request('wake') and not m.manualSleep and m.state=='awake','authorized wake')
 check(m.harm==31 and p.processed==8 and m.vigour==.19 and m.tired==.82 and m.air==.42 and m.lungs.v==.34,'no refill')
 check(request('sleep') and request('faint') and m.state=='out' and m.manualSleep)
 local untilAt=m.outTill
 check(not request('faint') and m.outTill==untilAt,'repeated faint cannot move a deadline')
 life.Blocked=function() return true end
 pass(55) check(m.state=='out','a supported wake must wait')
 life.Blocked=nil pass(4)
 check(m.state=='asleep' and m.manualSleep and not m.faint,'return to prior Sleep')
 pass(40) check(m.state=='asleep' and not K.MaySpeak(m,clock,'hum'),'no timed wake')
 m.water={gone=clock} m.air=.21 m.swim={reserve=.31} m.lungs={at=clock,full=1,v=.28}
 local previous=m.swim
 check(request('passive') and m.state=='going' and m.manualPassive and not m.plan and life.Stage(ent)==3)
 check(not m.water and m.air==.21 and m.swim.reserve==.31 and m.lungs.v==.28,'cancel rescue without a refill')
 check(not request('faint') and not request('calm') and not request('awake'),'no passive shortcut')
 pass(181)
 check(m.state=='going' and not m.plan and life.Selection(ent).state=='passive','no passive deadline')
 check(request('wake') and p.processed==8 and m.harm==31,'passive wake keeps damage')
 check(m.swim==previous and not previous.retired,'wake retains the current swim reserve')
 check(life.Kill(p) and m.plan)
 pass(.2)
 local fatal,ends=m.plan,m.plan.t4
 check(request('passive'),'manual passive lets go of a fatal injury')
 check(m.plan==fatal and fatal.t4==ends and m.dieAt==ends and fatal.stage=='lets','the injury keeps its clock')
 check(m.passive and not m.manualPassive and m.state=='going' and p.rest=='dead' and life.Selection(ent).declining)
 check(not request('wake') and not request('passive') and not life.rest.Change(p,'wake',clock) and m.plan==fatal,'no way back by Wake')
 check(life.rest.Snapshot(p,clock).rest=='dead','a copy is of a dying character')
 pass(ends-clock+.3) check(m.state=='dead' and not request('wake'),'the death completes')
 check(request('awake') and not m.plan and not m.passive and request('passive') and m.manualPassive,'revived on purpose')
 pass(180) check(m.state=='going' and not m.plan and not m.dieAt,'no stale scheduled death')
 check(request('kill') and m.terminal and life.Stage(ent)==4 and not m.plan,'terminal state')
 check(not request('wake') and not request('lifeless') and not request('sleep') and not request('passive'),'no unintentional revival')
 check(not K.MaySpeak(m,clock,'tired') and not K.MaySpeak(m,clock,'last'),'no new driving breath')
 check(request('awake') and m.state=='awake' and not m.terminal and m.harm==0 and not p.processed and not m.lungs,'full revival')
 check(not m.swim and previous.retired and not previous.empty,'a controller cannot restore an obsolete reserve')
 check(request('lifeless') and not life.Stage(ent) and request('awake'),'lifeless remains separate')
 goes(ent)
end

local function linkedPermissions(life,host)
 for _,by in ipairs({host,you({host=false})}) do
  for _,action in ipairs({'sleep','temper','voice'}) do
   for _,mode in ipairs({'clean','queued','npc','carrier','replaced','detached','generation','rebound'}) do
    local npc=E.new('npc_citizen',{rig=rig,health=70})
    local rag=ragdoll({rig=rig})
    delayedRemoval(npc) delayedRemoval(rag)
    local linked,holds=npc,0
    mmdhl.active={HoldLife=function() holds=holds+1 return true end,
     LinkedNPC=function(ent) if ent==rag then return linked end end}
    comes(npc,'npc')
    npc:SetNW2Int('MMDHLGeneration',1)
    rag:SetNW2Int('MMDHLFormerGeneration',1)
    comes(rag,'body',{of=npc,driven=true}) changes(npc,{hidden=true}) pass(.2)
    local p=life.cast[rag]
    local function current()
     if action=='sleep' then return p.m.state end
     if by==host then return life.ChoiceOf(ASSET)[action] end
     return p.want[action]
    end
    local before=current()
    if mode=='queued' then npc:Remove() end
    function rag:CPPICanTool()
     if mode=='rebound' and linked==npc then
      linked=E.new('npc_citizen',{rig=rig,health=70})
      linked:SetNW2Int('MMDHLGeneration',1)
      changes(rag,{of=linked})
     end
     return true
    end
    function npc:CPPICanTool(_,property)
     if property=='mmdhl_active' then
      if mode=='npc' then self:Remove()
      elseif mode=='carrier' then rag:Remove()
      elseif mode=='replaced' then linked=E.new('npc_citizen',{rig=rig,health=70})
      elseif mode=='detached' then linked=nil
      elseif mode=='generation' then self:SetNW2Int('MMDHLGeneration',2) end
     end
     return true
    end
    local value=action=='temper' and (before=='brave' and 'shy' or 'brave') or action=='voice' and (before=='none' and '' or 'none') or ''
    local original=p.selection
    local ok=life.Asked(by,rag,action,value,original)
    local label=(by==host and 'host ' or 'guest ')..action..' '..mode
    check(ok==(mode=='clean') and (before~=current())==ok,label..' choice')
    check(holds==(ok and action=='sleep' and 1 or 0),label..' hold count')
    if mode=='rebound' then
     check(p.selection~=original and life.Asked(by,rag,action,value,p.selection),label..' new selection')
    elseif mode~='clean' then check(not life.rest.Change(p,'sleep',clock),label..' direct hold') end
    goes(rag) goes(npc)
   end
  end
 end
end

local function linkedGrip(life,host,rag,npc,who)
 local linked=npc
 local active=mmdhl.active
 function active.LooseLife(body) return body==rag end
 function active.LinkedNPC(body) if body==rag then return linked end end
 delayedRemoval(host) delayedRemoval(rag) delayedRemoval(npc)
 host.trace={Entity=rag,PhysicsBone=6}
 local function pickup() hook.Run('OnPhysgunPickup',host,rag) end
 local function drop()
  hook.Run('PhysgunDrop',host,rag)
  check(not who.heldBy and not who.movedBy and not who.b.gripped,'stale grip survived drop')
 end
 for _,mode in ipairs({'queued','missing','other','player','carrier'}) do
  if mode=='queued' then npc:Remove()
  elseif mode=='missing' then linked=nil
  elseif mode=='other' then linked=E.new('npc_citizen',{rig=rig})
  elseif mode=='player' then host:Remove()
  else rag:Remove() end
  pickup()
  check(not who.heldBy,mode..' stale pickup')
  drop()
  linked=npc
  host.removing,rag.removing,npc.removing=nil,nil,nil
 end
 for _,target in ipairs({npc,host}) do
  pickup()
  check(who.heldBy==host and who.heldBody==6,'live carrier pickup')
  target:Remove() drop() target.removing=nil
  check(not (who.landing and who.landing.released),'stale thrower')
 end
 pickup() drop()
 check(who.landing and who.landing.released and who.m.manualSleep,'ordinary carrier release')
end

function S.linked_actor()
 local life,host,rag,unused=stateActors()
 goes(rag)
 local npc=E.new('npc_citizen',{rig=rig,health=70})
 comes(npc,'npc') pass(.2)
 local who=life.cast[npc]
 local accepted=0
 mmdhl.active={HoldLife=function(ent,request) accepted=accepted+1 return request~='kill' end,
  LinkedNPC=function(ent) if ent==rag then return npc end end}
 local function command(ent,action)
  return life.Asked(host,ent,action,'',life.Selection(ent).token)
 end
 check(not command(npc,'kill') and not life.Kill(who) and not life.SetRest(who,'dead'),'NPC ceiling')
 check(command(npc,'sleep') and accepted==1 and who.m.manualSleep)
 local old=life.Selection(npc).token
 comes(rag,'body',{of=npc,driven=true}) changes(npc,{hidden=true}) pass(.2)
 check(life.Person(npc)==life.Person(rag) and life.Person(rag)==who and life.Selection(rag).npc)
 linkedGrip(life,host,rag,npc,who)
 check(not life.Asked(host,rag,'wake','',old) and not command(rag,'kill') and not life.Happen(rag,'death',1),'proxy bypass')
 npc.CPPICanTool=function() return false end
 check(not command(rag,'wake'),'the linked NPC has its own veto')
 npc.CPPICanTool=nil
 check(command(rag,'passive') and who.m.state=='going' and npc.health==70,'passive keeps NPC health')
 check(not life.Kill(who) and not life.SetRest(who,'dead') and not command(rag,'lifeless'))
 check(npc.EntityMods.MMDHLLife.manualPassive,'the hidden actor owns the copy')
 npc.health=0
 hook.Run('OnNPCKilled',npc) changes(rag,{kind='corpse',driven=false})
 check(who.m.plan and not who.m.terminal and not who.m.manualPassive,'real game death')
 goes(npc) goes(rag)
 linkedPermissions(life,host)
end

function S.rest_copy()
 local life,host,ent,p,request=stateActors()
 -- GMod merges entity modifiers. A completed episode must leave no obsolete
 -- boolean or duration behind, including on another add-on's subsequent copy.
 function duplicator.ClearEntityModifier(e,key)
  if e.EntityMods then e.EntityMods[key]=nil end
 end
 function duplicator.StoreEntityModifier(e,key,data)
  e.EntityMods=e.EntityMods or {}
  local before=e.EntityMods[key] or {}
  for k,v in pairs(data) do before[k]=v end
  e.EntityMods[key]=before
 end
 ent.EntityMods.other={keep=91}
 check(request('sleep') and request('faint'))
 local m=p.m
 m.ache,m.vigour,m.tired=.38,.6,.72
 K.HeadRoll(m,25)
 local snap=life.rest.Snapshot(p,clock+1)
 local function copy(data)
  local twin=ragdoll({rig=rig,EntityMods={MMDHLLife=data}})
  comes(twin,'ragdoll') return twin,life.cast[twin]
 end
 local twin,q=copy(snap)
 check(q.m~=m and q.m.seed==m.seed and q.m.headRng==m.headRng and q.m.manualSleep and q.m.faint)
 check(q.m.ache==.38 and q.m.vigour==.6 and q.m.tired==.72 and near(q.m.outTill,m.outTill-1),'snapshot reserves')
 check(#q.m.queue==0 and not q.m.faint.helper and q.selection~=p.selection,'no stale work or owner')
 check(request('wake',twin) and m.manualSleep,'separate actor')
 local saved=twin.EntityMods.MMDHLLife
 check(not saved.faint and not saved.manualSleep and not saved.manualPassive,'copied old fields removed on wake')
 goes(twin)
 local late=ragdoll({rig=rig})
 comes(late,'ragdoll') pass(.1)
 local row=life.cast[late]
 local prior,priorToken=row.m,row.selection
 K.Do(prior,clock+2,{ev='nod'})
 duplicator.f(host,late,snap)
 check(row.m~=prior and row.m.seed==snap.seed and row.m.headRng==snap.headRng and #row.m.queue==0,
  'a late modifier must replace the provisional identity')
 check(row.selection~=priorToken and life.rest.Snapshot(row,clock).seed==snap.seed and
  K.UnpackWho(row.who)==snap.seed,'server and late viewer share the restored identity')
 goes(late)
 check(request('passive'))
 check(ent.EntityMods.other.keep==91 and not ent.EntityMods.MMDHLLife.faint,'only Life updated')
 RunConsoleCommand('mmdhl_life','0')
 check(not life.cast[ent] and not timer.Exists('MMDHL.Life'),'off releases hooks')
 RunConsoleCommand('mmdhl_life','1') pass(.1)
 p=life.cast[ent] check(p and p.m.manualPassive and life.Selection(ent).state=='passive','restore on enable')
 local bad,other=copy({version=2,asset=ASSET,faint=1/0,manualSleep=1,tired=0/0,vigour=-1,discomfort=1/0,headRng=1/0})
 check(other.m.state=='awake' and other.m.vigour==1 and other.m.tired==0 and not other.m.headRng,'untrusted modifier')
 changes(ent,{asset=OTHER,generation=3})
 check(life.cast[ent].m~=p.m and not life.cast[ent].m.manualPassive and life.cast[ent].m.ache==0,'another actor')
 goes(ent) goes(bad)
end

-- Somebody who drowned lies there unconscious after a load as well: nothing she was up to goes on,
-- and an NPC gets the loose body she had.
function S.drowned_copy()
 local life,host,ent,p=stateActors()
 local held={}
 mmdhl.active={HoldLife=function(e,reason) held[#held+1]=reason return true end,ResumeLife=function() return true end,LinkedNPC=function() end}
 p.m.state,p.m.air='out',0
 p.m.water={since=clock-20,at=clock,hold=15,gone=clock-5,next=clock+9}
 p.m.lungs={at=clock,v=0,full=1,water=.3,compression=0}
 local data=life.rest.Snapshot(p,clock)
 check(data.water.gone and not data.faint and not data.manualSleep and not data.manualPassive,'only the drowning is saved')
 goes(ent)
 for _,kind in ipairs({'npc','ragdoll'}) do
  local e=kind=='npc' and E.new('npc_citizen',{rig=rig,health=70}) or ragdoll({rig=rig})
  e.EntityMods={MMDHLLife=data}
  held={}
  local come=life.water.Rebind
  local seen
  function life.water.Rebind(q,...) seen={carrier=q.restoreCarrier,acts=#q.m.queue,look=q.m.look} return come(q,...) end
  comes(e,kind)
  life.water.Rebind=come
  local q=life.cast[e]
  check(q.m.state=='out' and q.m.water and q.m.water.gone,kind..' is unconscious')
  check(seen.carrier==(kind=='npc' or nil) and seen.acts==0 and q.m.awake==0,kind..' carrier '..tostring(seen.carrier)..', acts '..seen.acts)
  pass(.6)
  check(#held==(kind=='npc' and 1 or 0) and (held[1]=='restore' or kind~='npc'),kind..' body')
  goes(e)
 end
end

function S.head_decision()
 local life,owner,ent,p,request=stateActors()
 check(life.Number('head_faint')==15)
 RunConsoleCommand('mmdhl_life_headshot','0')
 RunConsoleCommand('mmdhl_life_mortal','280')
 local trace=util.TraceLine
 local at=3
 function util.TraceLine(t)
  if t.ignoreworld then return {Hit=at~=nil,Entity=ent,PhysicsBone=at} end
  return trace(t)
 end
 local function hit(amount,part,took)
  at=part
  local d=damage(amount,DMG_BULLET,owner,{pos=Vector(0,0,62)})
  hook.Run('PostEntityTakeDamage',ent,d,took~=false)
  hook.Run('PostEntityTakeDamage',ent,d,took~=false)
  return d
 end
 RunConsoleCommand('mmdhl_life_head_faint','100')
 hit(1,3,false) hit(0,3) hit(1,nil) hit(1,5) settle()
 check(not p.m.headHits and p.m.state=='awake','reject veto, empty, ambiguous and arm hits')
 RunConsoleCommand('mmdhl_life_head_faint','0')
 hit(2,3) hit(2,3) settle()
 check(p.m.headHits==2 and p.m.state=='awake','two genuine events and no duplicate')
 local harm=p.m.harm
 RunConsoleCommand('mmdhl_life_head_faint','100')
 sent={}
 local head=hit(4,3) settle()
 check(p.m.state=='out' and p.m.headHits==3 and not p.m.plan and life.Stage(ent)==1)
 local impact=told(life,function(e) return e.ev=='hit' end)
 check(impact and impact.bone==4 and impact.phase=='out','the impact survives its own faint')
 check(near(p.m.harm,harm+12),'weighted injury once')
 check(request('wake') and near(p.m.harm,harm+12),'wake preserves injury')
 pass(.1)
 hook.Run('PostEntityTakeDamage',ent,head,true) settle()
 check(p.m.headHits==3 and p.m.state=='awake','a late replay does not roll again')
 hook.Run('EntityTakeDamage',ent,head) hook.Run('PostEntityTakeDamage',ent,head,true) settle()
 check(p.m.headHits==4 and p.m.state=='out','a new offer may reuse a damage object')
 check(request('wake'))
 ent.CPPICanDamage=function() return false end
 hit(1,3) settle()
 check(p.m.headHits==4 and p.m.state=='awake','prop protection')
 ent.CPPICanDamage=nil
 RunConsoleCommand('mmdhl_life_headshot','1')
 hit(8,3)
 check(not request('sleep'),'queued injury must resolve before a stale choice')
 settle()
 check(p.m.plan and p.m.headHits==4 and not p.m.faint,'fatal route precedes faint')
 goes(ent)
 local n=E.new('npc_citizen',{rig=rig,health=94})
 comes(n,'npc') pass(.2)
 mmdhl.active={HoldLife=function() return true end}
 local group=damage(6,DMG_BULLET,owner)
 hook.Run('ScaleNPCDamage',n,1,group) hook.Run('PostEntityTakeDamage',n,group,true) settle()
 local npc=life.cast[n]
 check(npc.m.state=='out' and npc.m.headHits==1 and n.health==94,'accepted NPC group')
 goes(n)
 local a,b=K.New(7189,1,clock),K.New(7189,1,clock)
 local yes=0
 for i=1,10000 do
  local chosen=K.HeadRoll(a,15)
  if chosen then yes=yes+1 end
  for j=1,i%5 do K.Rand(b) end
  check(chosen==K.HeadRoll(b,15),'cosmetic calls changed gameplay')
 end
 check(yes>1350 and yes<1650 and a.headHits==10000,'intermediate frequency')
 print('seed=7189 eligible='..a.headHits..' percent=15 faint='..yes)
end

function S.late_state()
 SERVER,CLIENT=false,true
 local native=mmdhl.native
 dofile(STUB)(native) native.lifeClock=CurTime
 mmdhl.lifeVoices={List=function() return {{id='one',gender='female'}} end,Ready=function() end}
 local me=you()
 dofile(folder..'/life.lua') local life=mmdhl.life K=life.model
 local e=ragdoll({rig=rig})
 local m,moods=K.New(5,1,0),{}
 for _,n in ipairs(K.MOODS) do moods[n]=0 end
 local function snapshot(state,ordinal,flags)
  m.state=state
  moods.awake=state=='awake' and 1 or 0
  e.nw.MMDHLLifeWho=K.PackWho(1234,2,1)
  e.nw.MMDHLLifeA,e.nw.MMDHLLifeB=K.Pack(m,moods,state=='dead' and 'dead' or 'limp',false,false)
  e.nw.MMDHLLifeA=e.nw.MMDHLLifeA+life.STATE_MARK
  e.nw.MMDHLLifeChoice=ordinal*256+K.STATE[state]+(flags or 0)
 end
 local function send(name,phase,ordinal)
  net.Start(ordinal and life.NET_EPISODE or life.NET) net.WriteUInt(1,5)
  life.WriteEvent({ent=e,ev=name,phase=phase,s=.7,bone=5,seed=9})
  if ordinal then net.WriteUInt(ordinal,23) end
  net.Send(me) deliver(sent[#sent])
 end
 snapshot('dead',2,32) comes(e,'ragdoll',{instance=7}) pass(.2)
 local r=life.here[e]
 local function ended()
  local s=native.lifeStates[7]
  check(life.Stage(e)==4 and s.kind=='dead' and s.moods.awake==0 and not r.ahead,'late cue revived the body')
 end
 send('hit','awake') ended()
 snapshot('awake',3) pass(.2)
 e.nw.MMDHLLifeAir=32+6 pass(.2)
 check(not r.covered and not r.stillChest and r.restriction==.4,'rescue required does not mean the mouth is still covered')
 e.nw.MMDHLLifeAir=32+16+6 pass(.2)
 check(r.covered and r.stillChest and r.restriction==.4,'submersion during recovery still suppresses breathing')
 e.nw.MMDHLLifeAir=0 pass(.2)
 check(not r.covered and not r.stillChest and r.restriction==0,'airway reset leaves the chest free')
 send('faint','out') check(r.state=='out','legacy event can still precede its snapshot')
 snapshot('dead',5,32) pass(.2) ended()
 snapshot('awake',6) pass(.2)
 send('hit','dead',5) check(life.Stage(e)==1 and not r.hit,'a prior owner has no claim on a reused index')
 send('hit','awake',6) check(r.hit and r.hit.s>.6,'a matching new hit survives')
 r.hit=nil
 send('hit','out',7) check(not r.hit,'an early event waits for its own selection')
 snapshot('out',7) pass(.2) check(r.hit and r.state=='out','matching pending hit plays once')
 r.hit=nil pass(.35) check(not r.hit and not r.firstContacts,'no replay after delivery')
 snapshot('going',8,16) pass(.2) send('wake','awake')
 check(life.Stage(e)==3 and not r.ahead,'an earlier wake cannot lift manual passive')
 snapshot('asleep',9,8) pass(.2) send('wake','awake')
 check(r.state=='asleep' and not r.ahead,'sleep remains until the accepted choice changes')
end

function S.controller_owner()
 waterWorld()
 local life,host,e,p,request=stateActors()
 local actor={ent=e,phase='react',id=11,kind='dummy'}
 local resets,holds=0,0
 mmdhl.active={Driven=function() return {[e]=actor} end,Has=function() return true end,
  HoldLife=function(_,kind) actor.lifeRest=kind holds=holds+1 return true end,
  ResetHealth=function(target) check(target==e) resets=resets+1 end,
  DamageSource=function() return false,false,true end}
 RunConsoleCommand('mmdhl_life_passive_after','15')
 local d=damage(38,DMG_BULLET,host,{pos=Vector(0,0,45)})
 hook.Run('EntityTakeDamage',e,d) hook.Run('PostEntityTakeDamage',e,d,true)
 e:SetNW2Bool('MMDHLActiveDriven',true) changes(e,{driven=true}) settle()
 check(not p.m.harm and not p.processed,'the controller already charged the first hit')
 for _,switch in ipairs({'mmdhl_life','mmdhl_life_ragdolls'}) do
  RunConsoleCommand(switch,'0') pass(.2)
  actor.dead,actor.phase,actor.held=true,'limp',true
  check(not life.Happen(e,'death',1),'the disabled layer remains silent')
  RunConsoleCommand(switch,'1') pass(.2)
  p=life.cast[e]
  check(life.Stage(e)==4 and p.rest=='dead' and not p.m.terminal and holds==0,'a spent controller overrides stale awake data')
  e:SetNW2Bool('MMDHLActiveDriven',false) changes(e,{driven=false}) pass(.2)
  check(life.Stage(e)==4 and e.EntityMods.MMDHLLife.rest=='dead','ordinary release preserves the natural death')
  actor.dead,actor.phase,actor.held=nil,'react',nil
  local old=resets
  check(request('awake') and resets==old+1,'explicit revival resets Active health')
  check(request('sleep') and request('wake') and resets==old+1,'an ordinary Wake cannot reset health')
  e:SetNW2Bool('MMDHLActiveDriven',true) changes(e,{driven=true}) pass(.2)
 end
end

function S.controller_terminal()
 waterWorld()
 local life,host,e,p,request=stateActors()
 check(request('kill'))
 local snapshot=life.rest.Snapshot(p,CurTime())
 RunConsoleCommand('mmdhl_life','0') pass(.2)
 local actor={ent=e,phase='react',id=11,kind='dummy',host=true}
 local holds=0
 mmdhl.active={Driven=function() return {[actor.ent]=actor} end,Has=function() return true end,
  HoldLife=function(_,kind) actor.lifeRest=kind holds=holds+1 return true end}
 e:SetNW2Bool('MMDHLActiveDriven',true) changes(e,{driven=true})
 RunConsoleCommand('mmdhl_life','1') pass(.2)
 check(life.Selection(e).terminal and actor.lifeRest=='kill' and holds==1,'restored terminal stops a conflicting controller')
 local copy=ragdoll({rig=rig})
 actor.ent,actor.lifeRest=copy,nil
 comes(copy,'ragdoll') pass(.2)
 copy:SetNW2Bool('MMDHLActiveDriven',true) changes(copy,{driven=true})
 duplicator.f(host,copy,snapshot) pass(.2)
 check(life.Stage(copy)==4 and actor.lifeRest=='kill' and holds==2,'late terminal modifier stops a provisional controller')
 duplicator.f(host,copy,snapshot) pass(.2)
 check(holds==2,'a retained grip has already yielded')
end

function S.held_terminal_return()
 waterWorld()
 local life,_,ent,p,request=stateActors()
 local actor={ent=ent,phase='limp',id=11,kind='dummy',host=true,held=true}
 mmdhl.active={HoldLife=function(e,k) actor.lifeRest=k return true end,
  Driven=function() return {[ent]=actor} end,Has=function() return true end}
 ent:SetNW2Bool('MMDHLActiveDriven',true)
 changes(ent,{driven=true}) pass(.2)
 check(request('kill') and p.m.terminal and actor.lifeRest=='kill')
 for _,switch in ipairs({'mmdhl_life','mmdhl_life_ragdolls'}) do
  RunConsoleCommand(switch,'0') pass(.2)
  check(not life.cast[ent] and ent.EntityMods.MMDHLLife.terminal,'save before disabling')
  RunConsoleCommand(switch,'1') pass(.2)
  p=life.cast[ent]
  check(p.m.terminal and p.m.state=='dead' and life.Selection(ent).terminal,switch..' revived a held body')
 end
 ent:SetNW2Bool('MMDHLActiveDriven',false)
 changes(ent,{driven=false}) pass(.2)
 check(p.m.terminal and life.Stage(ent)==4 and ent.EntityMods.MMDHLLife.rest=='dead')
end

function S.accepted_boundary()
 waterWorld()
 local life,host,ent,p=stateActors()
 RunConsoleCommand('mmdhl_life_headshot','0')
 RunConsoleCommand('mmdhl_life_head_faint','0')
 RunConsoleCommand('mmdhl_life_mortal','80')
 RunConsoleCommand('mmdhl_life_passive_after','60')
 RunConsoleCommand('mmdhl_life_passive_cap','30')
 local function accepted(n)
  local d=damage(n,DMG_BULLET,host,{pos=Vector(0,0,45)})
  hook.Run('EntityTakeDamage',ent,d)
  hook.Run('PostEntityTakeDamage',ent,d,true)
 end
 local function dead(d,why)
  check(d and d.rest=='dead' and d.harm>123 and d.harm<=125 and d.processed==55,why)
 end
 for _,key in ipairs({'mmdhl_life','mmdhl_life_ragdolls','copy'}) do
  accepted(25) settle() pass(.2)
  check(p.processed==25 and p.m.harm<=25 and p.m.harm>24,'fresh controls')
  sent={}
  accepted(100)
  if key=='copy' then
   local snap=life.rest.Snapshot(p,CurTime())
   dead(snap,'the copy lost a confirmed injury')
   settle() pass(.2)
   dead(life.rest.Snapshot(p,CurTime()),'duplicate harm on the source')
   local copy=ragdoll({rig=rig})
   comes(copy,'ragdoll') pass(.2)
   duplicator.f(host,copy,snap) pass(.2)
   dead(life.rest.Snapshot(life.cast[copy],CurTime()),'restoring a copy lost the injury')
  else
   RunConsoleCommand(key,'0')
   dead(ent.EntityMods.MMDHLLife,'the switch lost a confirmed injury: '..key)
   settle()
   check(#messages(life.NET)==0 and #messages(life.NET_EPISODE)==0,'a stopped layer sent late reactions')
   RunConsoleCommand(key,'1') pass(.2)
   p=life.cast[ent]
   dead(life.rest.Snapshot(p,CurTime()),'duplicate harm on restart')
   check(p.m.state=='dead')
   check(life.SetRest(p,'awake')) pass(.2)
  end
 end
end

function S.withdrawn_events()
 waterWorld()
 local life,host,e,p=stateActors()
 local guest=you({host=false})
 life.rest.listeners[host]=true
 local function queue()
  sent={}
  life.Show(life.cast[e],{ev='hit',s=.58,bone=4},CurTime())
 end
 local function retired(why)
  life.Flush()
  check(#messages(life.NET_EPISODE)==0 and #messages(life.NET)==0,why)
 end
 queue()
 changes(e,{asset=OTHER,generation=2})
 retired('a replaced asset inherited a queued hit')
 queue()
 changes(e,{generation=3})
 retired('a reused ragdoll inherited an earlier hit')
 queue()
 e:SetNW2Int('MMDHLGeneration',4)
 retired('the engine had already rebound the model')
 changes(e,{generation=4})
 queue()
 life.Flush()
 check(#messages(life.NET_EPISODE)==1 and #messages(life.NET)==1,'valid hits still reach both listeners')
end

function S.held_mortal_return()
 waterWorld()
 local life,_,ent,p=stateActors()
 local actor={ent=ent,phase='limp',id=11,kind='dummy',host=true,held=true,dead=true}
 mmdhl.active={Driven=function() return {[ent]=actor} end,Has=function() return true end}
 ent:SetNW2Bool('MMDHLActiveDriven',true)
 changes(ent,{driven=true}) pass(.2)
 check(life.Happen(ent,'death',1) and p.rest=='dead' and not p.m.terminal)
 for _,switch in ipairs({'mmdhl_life','mmdhl_life_ragdolls'}) do
  RunConsoleCommand(switch,'0') pass(.2)
  check(not life.cast[ent] and ent.EntityMods.MMDHLLife.rest=='dead')
  RunConsoleCommand(switch,'1') pass(.2)
  p=life.cast[ent]
  check(p.rest=='dead' and p.m.state=='dead' and not p.m.terminal,switch..' revived a mortal injury')
 end
 ent:SetNW2Bool('MMDHLActiveDriven',false)
 changes(ent,{driven=false}) pass(12)
 check(life.Stage(ent)==4 and p.m.state=='dead' and not p.m.terminal)
 -- A later, intentional fresh controller can start this independent body again.
 actor.dead,actor.phase,actor.held=nil,'react',nil
 ent:SetNW2Bool('MMDHLActiveDriven',true)
 changes(ent,{driven=true}) pass(.2)
 check(p.m.state=='awake' and p.rest=='awake','a new controller was mistaken for the spent one')
end

function S.event_peer()
 local life,host,e,p=stateActors()
 local guest=you({host=false})
 local function register(who,version)
  net.Start(life.NET_ASK) net.WriteUInt(0,4) net.WriteUInt(version,4) net.SendToServer() deliver(sent[#sent],who)
 end
 register(host,1) register(guest,2)
 sent={}
 life.Show(p,{ev='hit',s=.7,bone=2},CurTime()) life.Flush()
 local tagged,legacy=messages(life.NET_EPISODE),messages(life.NET)
 check(#tagged==1 and tagged[1].to==host and #legacy==1 and legacy[1].to==guest)
 check(tagged[1].bits==legacy[1].bits+23,'one counter per event')
 sent.reading=tagged[1].data at=1
 check(net.ReadUInt(5)==1 and life.ReadEvent().index==e:EntIndex())
 check(net.ReadUInt(23)==math.floor(p.selection/256),'accepted binding is sent')
end

function S.head_ownership()
 local life,owner,ent=stateActors()
 goes(ent)
 local n=E.new('npc_citizen',{rig=rig,health=120})
 comes(n,'npc') pass(.2)
 local p=life.cast[n]
 local limit=0
 mmdhl.active={HoldLife=function() return true end,
  Setting=function(name,fallback) return name=='min_damage' and limit or fallback end}
 RunConsoleCommand('mmdhl_life_head_faint','100')
 for _,why in ipairs({'veto','zero','no_post','same_pos','before_offer'}) do
  local at=Vector(0,0,62)
  local d=damage(2,DMG_BULLET,owner)
  local value=why=='zero' and 0 or 2
  function d:GetDamagePosition() return at end
  function d:GetDamage() return value end
  hook.Run('ScaleNPCDamage',n,1,d)
  if why~='before_offer' then hook.Run('EntityTakeDamage',n,d) end
  if why=='veto' or why=='zero' then
   hook.Run('PostEntityTakeDamage',n,d,why=='zero')
   check(not life.rest.groups[d],'post consumed '..why)
  end
  value=2 if why~='same_pos' then at=Vector(0,0,37) end
  hook.Run('EntityTakeDamage',n,d) hook.Run('PostEntityTakeDamage',n,d,true)
  settle()
  check(p.m.state=='awake' and not p.m.headHits,'the next body hit inherited '..why)
 end
 limit=10
 local function accepted(amount,region)
  local d=damage(amount,DMG_BULLET,owner,{pos=Vector(0,0,62)})
  hook.Run('ScaleNPCDamage',n,region or 1,d)
  hook.Run('EntityTakeDamage',n,d)
  hook.Run('PostEntityTakeDamage',n,d,true)
 end
 accepted(6) settle()
 check(not p.m.headHits and p.m.state=='awake','single small head hit')
 accepted(6) accepted(6) settle()
 check(not p.m.headHits and p.m.state=='awake' and p.lastAmount==12,'two small hits share only the visual cue')
 accepted(6) accepted(20,2) settle()
 check(not p.m.headHits and p.m.state=='awake','a chest hit cannot qualify a smaller head hit')
 check(not life.HeadFaint(p,clock,6) and not life.HeadFaint(p,clock) and not p.m.headHits,'a landing must supply its own qualifying amount')
 RunConsoleCommand('mmdhl_life_head_faint','0')
 accepted(6) accepted(10) accepted(11) settle()
 check(p.m.headHits==2 and p.m.state=='awake','two eligible head hits, including the exact threshold')
 RunConsoleCommand('mmdhl_life_head_faint','100')
 accepted(10) settle()
 check(p.m.headHits==3 and p.m.state=='out','a later valid head still works')
 goes(n)
end

function S.handoff_damage()
 local life,owner,ent,p=stateActors()
 RunConsoleCommand('mmdhl_life_headshot','0')
 RunConsoleCommand('mmdhl_life_mortal','80')
 RunConsoleCommand('mmdhl_life_passive_after','60')
 RunConsoleCommand('mmdhl_life_passive_cap','30')
 local function accepted(n)
  local d=damage(n,DMG_BULLET,owner,{pos=Vector(0,0,45)})
  hook.Run('EntityTakeDamage',ent,d) hook.Run('PostEntityTakeDamage',ent,d,true)
 end
 accepted(25) settle()
 check(p.m.harm==25 and p.processed==25,'first undriven hit')
 pass(.2)
 accepted(100)
 ent:SetNW2Bool('MMDHLActiveDriven',true) changes(ent,{driven=true})
 local sum,plan=p.m.harm,p.m.plan
 check(sum>124 and sum<=125 and p.processed==55 and plan and p.m.state=='dying',
  'accepted lethal damage belongs to the loose actor')
 settle()
 check(p.m.harm==sum and p.m.plan==plan and p.processed==55,'the queued callback cannot apply that damage twice')
 goes(ent)
 ent=ragdoll({rig=rig})
 comes(ent,'ragdoll') pass(.2)
 p=life.cast[ent]
 RunConsoleCommand('mmdhl_life_head_faint','100')
 local trace=util.TraceLine
 function util.TraceLine(t)
  if t.ignoreworld then return {Hit=true,Entity=ent,PhysicsBone=3} end
  return trace(t)
 end
 local holds=0
 mmdhl.active={HoldLife=function(e) check(e==ent and p.driven,'new driver owns a faint') holds=holds+1 return true end}
 accepted(4)
 ent:SetNW2Bool('MMDHLActiveDriven',true) changes(ent,{driven=true})
 settle()
 check(p.m.harm==12 and p.processed==4 and holds==1 and p.m.headHits==1 and p.m.state=='out',
  'the loose actor takes the damage, the new carrier responds once')
 goes(ent)
end

function S.callback_ownership()
 local life,owner,ent=stateActors()
 goes(ent)
 local n=E.new('npc_citizen',{rig=rig,health=70})
 comes(n,'npc') pass(.2)
 local p=life.cast[n]
 mmdhl.active={HoldLife=function() return true end}
 RunConsoleCommand('mmdhl_life_head_faint','100')
 -- Scale, offer and accepted damage can each expose a distinct wrapper.
 -- Use a point without a physical trace so only a confirmed group qualifies.
 local function shot(amount,attacker,z)
  return damage(amount,DMG_BULLET,attacker or owner,{pos=Vector(45,12,z or 37)})
 end
 local function scale() hook.Run('ScaleNPCDamage',n,1,shot(4)) end
 local function offer() hook.Run('EntityTakeDamage',n,shot(8)) end
 local function accept(d) hook.Run('PostEntityTakeDamage',n,d or shot(8),true) settle() end
 scale() offer() hook.Run('PostEntityTakeDamage',n,shot(8),false) offer() accept()
 scale() offer() offer() accept()
 scale() offer() accept(shot(8,you({host=false})))
 scale() offer() accept(shot(8,owner,38))
 scale() offer() pass(.2) accept()
 check(not p.m.headHits and p.m.state=='awake','a stale or mismatched wrapper cannot grant a roll')
 scale() offer() accept()
 check(p.m.headHits==1 and p.m.state=='out' and not p.m.plan,'the confirmed hit crosses the three wrappers once')
end

function S.discomfort()
 mind_()
 local function sample(dt)
  local m=K.New(4,1,0)
  for t=1,math.floor(8/dt) do K.Step(m,t*dt,{pressure=.8}) end
  local peak=m.discomfort
  check(peak>.4 and peak<=1 and m.harm==nil and m.vigour==1 and m.effort>0,'persistent without health loss')
  for t=1,math.floor(10/dt) do K.Step(m,8+t*dt,{}) end
  check(m.discomfort>0 and m.discomfort<peak,'gradual release')
  return peak,m.discomfort
 end
 local a,b=sample(.05) local c,d=sample(.25)
 check(near(a,c,.001) and near(b,d,.001),'elapsed simulation time')
 local m=K.New(410,1,0)
 m.posture={pain=.8,discomfort=.4}
 K.Step(m,.25,{})
 check(m.discomfort==.4 and m.pain==.8 and not m.harm and m.vigour==1 and not K.Ongoing(m,.25))
 m.posture=nil K.Step(m,.5,{})
 check(m.pain==0 and m.discomfort==0)
 K.Happen(m,.6,'faint',.5)
 local deadline=m.outTill
 K.Step(m,deadline+.01,{supported=false})
 check(m.state=='out','no floor support')
 K.Step(m,deadline+.1,{supported=true,pinned=true})
 check(m.state=='out','a pinned body cannot recover automatically')
 K.Step(m,deadline+.2,{supported=true})
 check(m.state=='awake','a fresh positive report permits recovery')
end
