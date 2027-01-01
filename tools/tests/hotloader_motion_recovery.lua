-- Loaded by the motion recovery tests at the shared harness's dispatch point.
local function motionScene()
 waterWorld()
 local Life=serverSide({times=true})
 local player=you({pos=Vector(120,0,0)})
 local tracked={}
 jointed(tracked)
 local function make(x,mods)
  local e=ragdoll({rig=rig,pos=Vector(x or 0,0,0)})
  if mods then e.EntityMods={MMDHLLife=mods} end
  for i=0,17 do
   e.bodies[i].GetPos=function() return e.pos+Vector(0,0,HEIGHT[i+1]) end
   e.bodies[i].asleep=false
  end
  tracked[e]={bodies=e.bodies,plan={}}
  comes(e,'ragdoll') pass(.2)
  return e,Life.cast[e]
 end
 local function shoot(e,amount,z,kind)
  hook.Run('PostEntityTakeDamage',e,damage(amount,kind or DMG_BULLET,player,{pos=e.pos+Vector(0,0,z or 52)}),true) settle()
 end
 return Life,make,shoot,player
end
local function setMotion(name,n)
 RunConsoleCommand('mmdhl_life_'..name,tostring(n)) settle()
end

function S.motion_provisional()
 SERVER,CLIENT=false,true
 local native=mmdhl.native dofile(STUB)(native) native.lifeClock=CurTime
 local me=you()
 dofile(folder..'/life.lua')
 local Life=mmdhl.life
 -- Reproduce the guest with replicated generation and model, without the asset
 -- or rig strings. A saved corpse can also have the generic ragdoll role.
 local e=ragdoll({rig=rig})
 e.nw.MMDHLGeneration=9 e.nw.MMDHLRole='ragdoll'
 function e:GetNW2String(k,v) return self.nw[k] or v end
 local function groups(dolls,corpses,npcs)
  setMotion('ragdolls',dolls) setMotion('corpses',corpses) setMotion('npcs',npcs)
  pass(.025)
 end
 groups(1,1,1)
 check(Life.Owns(e) and mmdhl.CharacterKind(e)==nil,'generation-only owner before the switch')
 groups(0,1,1)
 check(not Life.Owns(e),'a known ragdoll must not borrow the corpse setting')
 groups(1,0,1)
 check(Life.Owns(e),'ragdoll re-enabled')
 e.nw.MMDHLFormerGeneration=12 pass(.025)
 check(not Life.Owns(e),'a former actor takes precedence over the saved role label')
 groups(0,1,0)
 check(Life.Owns(e),'a corpse uses the corpse setting')
 e.nw.MMDHLActiveKind='npc' pass(.025)
 check(not Life.Owns(e),'a live NPC proxy has its own group')
 e.nw.MMDHLActiveKind='dummy' pass(.025)
 check(not Life.Owns(e),'a living library dummy still follows ragdolls')
 e.nw.MMDHLFormerGeneration=nil e.nw.MMDHLActiveKind=nil
 e.MMDHLCorpse=true pass(.025)
 check(Life.Owns(e),'local corpse designation')
 e.MMDHLCorpse=nil
 e.nw.MMDHLGeneration=0 pass(.025)
 check(Life.Owns(e),'unannounced carriers are still protected before data arrives')
 local oldKind=mmdhl.CharacterKind
 mmdhl.CharacterKind=function() return nil end
 e.nw.MMDHLGeneration=9 cast[e]={kind='corpse',generation=9} pass(.025)
 check(Life.Owns(e),'known same-generation corpse survives a temporary metadata gap')
 e.nw.MMDHLGeneration=10 pass(.025)
 check(not Life.Owns(e),'a reused generation cannot inherit the stale kind')
 e.model='models/ordinary.mdl' groups(1,1,1)
 check(not Life.Owns(e),'ordinary models are not claimed')
 mmdhl.CharacterKind=oldKind cast[e]=nil
end

function S.motion_passive()
 local Life,make,shoot=motionScene()
 setMotion('mortal',75) setMotion('passive_after',15) setMotion('passive_cap',10)
 local e,p=make()
 shoot(e,30)
 check(Life.Stage(e)==1,'the passive counter uses the per-hit cap')
 pass(1) shoot(e,5)
 print('on second hit',Life.Stage(e),p.m.state,p.m.harm,p.m.passive)
 check(Life.Stage(e)==3 and p.m.passive and not p.m.plan,'a capped 10+5 switches to involuntary responses without killing')
 check(not p.m.look and p.m.awake==0,'a passive body has no voluntary gaze')
 check(p.m.harm>30 and p.m.harm<40,'mortality still uses the full weighted hit')
 pass(2) shoot(e,50)
 check(p.m.plan and p.m.plan.t4>CurTime() and Life.Stage(e)==3,'later mortal damage sets a separate end time')
 e.bodies[0].asleep=true pass(80)
 check(Life.Stage(e)==4 and Life.Still(e)>0,'mortality can complete after the passive transition')
 check(Life.SetRest(p,'awake') and Life.Stage(e)==1 and not p.m.passive,'an explicit wake resets both counters')
 shoot(e,1) check(Life.Stage(e)==1,'no debt survives revival')
 goes(e)
 setMotion('mortal',0) setMotion('passive_after',1)
 local d,q=make() shoot(d,1)
 check(Life.Stage(d)==3,'one is a valid threshold')
 pass(320) shoot(d,400) pass(5)
 check(Life.Stage(d)==3 and not q.m.plan and Life.Still(d)==0,'never kill on passive damage alone')
 local copy,owner=make(20,d.EntityMods.MMDHLLife)
 check(Life.Stage(copy)==3 and owner.m.passive,'copy retains involuntary mode without a death clock')
 goes(copy) goes(d)
 setMotion('passive_after',0) setMotion('mortal',10)
 local r=make() shoot(r,15)
 check(Life.Stage(r)==2,'mortality works with the independent passive threshold off')
 goes(r)
end

function S.motion_headshot()
 local Life,make,shoot=motionScene()
 setMotion('headshot',0)
 setMotion('dying',180) setMotion('out',120)
 local e,p=make()
 Life.Kill(p) pass(2)
 local left=p.m.plan.t4-CurTime()
 shoot(e,6,62)
 print('headshot disabled, remaining',left,p.m.plan.t4-CurTime())
 check(p.lastHead,'the registered hit was in the head')
 check(p.m.plan.t4-CurTime()>left*.8,'a later small shot respects disabled instant head response')
 pass(1)
 setMotion('headshot',1)
 shoot(e,6,62)
 check(p.m.plan.t4-CurTime()<.1,'enabling headshots still ends the plan')
 goes(e)
end

function S.motion_percent()
 local Life=motionScene()
 local last,ok=-1,true
 for _,value in ipairs({0,1,50,100,150,160,200}) do
  setMotion('reactions',value)
  local m=K.New(350,1,0) K.SetState(m,1,'dead')
  local a=K.Happen(m,300,'hit',.45,{bone=6})
  Life.Struck(m,a,'hit','armL',300,false)
  a.part,a.s='armL',a.k
  local b=B.New()
  local l=Life.last.Pose(b,300,a,function() return {} end,m)
  local degrees=l and l.angles.elbowL or 0
  print('reaction',value,'stored',Life.Number('reactions'),'motion',a.k,'elbow',degrees)
  ok=ok and Life.Number('reactions')==value and degrees>last and math.abs(degrees-46*1.3*.4*(.35+.75*(.25+.75*.45))*value/100)<1e-5
  last=degrees
 end
 check(ok,'physical responses scale smoothly from 0 to 200 percent, including 1 percent')
end

function S.motion_quiet()
 mind_()
 local counts={0,0}
 for i=1,200 do
  for idx,v in ipairs({0,1}) do
   local m=K.New(i*11,2,0)
   local p=L.Begin(m,0,.2,45,{quietChance=v,quietStrength=1})
   if p.quiet then counts[idx]=counts[idx]+1 end
  end
 end
 print('quiet choices out of 200',counts[1],counts[2])
 check(counts[1]==0 and counts[2]==200,'quiet plans respect both endpoints')
end

function S.motion_priority()
 mind_()
 local list={}
 for i=1,7 do list[i]={who={place=i<=4 and 1 or 0,over=i>4},far=i*i*2500,dead=true,visible=true} end
 local target=list[7]
 target.direct=true
 for _=1,55 do
  L.Rank(list,7)
  local used=0
  for _,x in ipairs(list) do if L.Place(x.who,.015)>0 then used=used+1 end end
  check(used<=4,'an impact competes inside the budget')
 end
 print('directly touched body',target.who.place)
 check(target.who.place==1,'a touch gets a slot ahead of distant spontaneous movement')
end

function S.motion_retire()
 local Life,make=motionScene()
 local e,p=make()
 Life.SetRest(p,'dead')
 Life.Pose(p,{pose='jerk',ev='hit',s=.7,k=.7,bone=6},CurTime())
 check(p.b.on,'there was a response')
 p.over,p.place=true,0
 for _=1,30 do
  -- The test is deliberately isolated from the 10 Hz ranking timer.
  clock=clock+.1
  check(not Life.Muscles(e),'no work over budget')
 end
 print('after 3s at zero share',p.b.on,#p.b.layers)
 check(not p.b.on and #p.b.layers==0,'a missed response expires even without a slot')
 goes(e)
end
function S.motion_direction()
 mind_()
 local function response(part,side,amount,base)
  local b=B.New()
  local l=L.Pose(b,0,{pose='jerk',ev='hit',part=part,lateral=side,s=amount},
    function() return base or {} end,K.New(9,1,0))
  check(l,'no impulse')
  return b,l
 end
 local b,l=response('chest',.8,.75)
 local _,r=response('chest',-.8,.75)
 check(l.angles.neckTurn>0 and near(l.angles.neckTurn,-r.angles.neckTurn),'left and right chest hits produce opposite turns')
 B.Step(b,.022)
 check(b.want[B.AT.chest]>.05 and b.want[B.AT.elbowL]==0,'the hit leads the linked joints')
 B.Step(b,.1)
 check(b.want[B.AT.elbowL]>1,'the elbow follows the torso')
 check(not B.Step(b,2),'all joints let go')
 local bent={[B.AT.elbowL]=122,[B.AT.kneeR]=119}
 _,l=response('armL',.3,1.8,bent)
 check(l.angles.elbowL<0 and bent[B.AT.elbowL]+l.angles.elbowL>=3,'a bent elbow can open')
 _,l=response('legR',-.9,1.9,bent)
 check(l.angles.kneeR<0 and bent[B.AT.kneeR]+l.angles.kneeR>=3,'a folded knee can open')
 local pinned={[B.AT.neck]=51,[B.AT.neckTurn]=-47}
 _,l=response('head',-.6,2,pinned)
 check(l.angles.neck<=0 and l.angles.neckTurn>=0,'never push farther out of the current range')
 -- Retain the starting pose and the stronger excursion through a quick second hit.
 local x,first=response('armL',.4,.9)
 local elbow=first.angles.elbowL
 L.Pose(x,.11,{pose='jerk',ev='hit',part='armL',s=.2},function() return {[B.AT.elbowL]=40} end)
 check(#x.layers==1 and near(x.layers[1].angles.elbowL,elbow),'a soft echo does not snap back')
end

function S.motion_joints()
 mind_()
 mmdhl.anatomy=nil dofile(folder..'/anatomy_model.lua')
 local A=mmdhl.anatomy
 local bodies=RIG(A)
 for _,relative in ipairs({.5,1,2.04,3}) do
  local mass={} for i=0,17 do mass[i]=relative*57/18 end
  local plan,why=A.Setup(bodies,mass) check(plan,why)
  local q,w={},{}
  for i=0,17 do q[i]=plan.qn[i] w[i]={0,0,0} end
  local largest,residual=0,0
  for _,part in ipairs({'head','chest','belly','legL','armR','legR','armL'}) do
   local b=B.New()
   L.Pose(b,0,{pose='jerk',part=part,ev='hit',lateral=.7,s=2.2},function() return {} end)
   for _,t in ipairs({.015,.09,.22,.55,1.15,2}) do
    if B.Step(b,t) then
     local impulses=A.Step(plan,q,w,nil,.015,plan.scale,nil,nil,b)
     local net={0,0,0}
     for i=0,17 do
      for axis=1,3 do
       local v=impulses[i][axis]
       check(v==v and math.abs(v)<1e5,'non-finite impulse')
       net[axis]=net[axis]+v
       largest=math.max(largest,math.abs(v))
      end
     end
     residual=math.max(residual,math.abs(net[1])+math.abs(net[2])+math.abs(net[3]))
    end
   end
   check(not b.on,'the contact did not settle')
  end
  print('mass',plan.totalMass,'peak angular impulse',largest,'residual',residual)
  check(largest>0 and residual<1e-6,'paired impulses at '..relative)
 end
end

function S.motion_budget()
 mind_()
 local list={}
 L.Limits(list,6,4,2)
 for i=1,20 do list[i]={who={},far=i*i*100,dead=i<9,direct=i==6,visible=i~=1,id=i} end
 L.Rank(list,20)
 check(list.moving==6 and list.dead==3 and list.pulses==2,'independent automatic and contact slots')
 local first={who={},far=100,dead=true,visible=false}
 local second={who={},far=169,dead=true,visible=true}
 local q={first,second}
 L.Limits(q,1,1,1) L.Rank(q,2)
 check(first.who.over and not second.who.over,'an unobstructed body can take priority')
 for i=1,10 do L.Pressure(q,true) end
 local hidden={b=B.New()}
 check(not L.Takes(q,hidden,true,false,0,1,false),'under pressure hidden movement waits')
 check(L.Takes(q,hidden,true,true,0,1,false),'a direct event still reaches its actor')
 for i=1,50 do L.Pressure(q,false) end
 check(q.pressure==0,'recovery after pressure')
 for n=1,20 do
  L.Limits(list,n,16,18)
  for i=1,60 do
   L.Rank(list,20)
   local used,dead=0,0
   for _,x in ipairs(list) do
    if L.Place(x.who,.015)>0 then used=used+1 if x.dead then dead=dead+1 end end
   end
   check(used<=n and dead<=math.min(n,16),'body count above '..n)
  end
 end
end

function S.motion_crowd()
 local Life,make,shoot=motionScene()
 setMotion('moving_budget',3) setMotion('passive_budget',2) setMotion('nerve_budget',1)
 local actors={}
 for i=1,10 do
  local e,p=make(100+i*50)
  Life.SetRest(p,'dead')
  actors[i]=e
 end
 local function measure()
  local total=0
  for _,e in ipairs(actors) do if Life.Muscles(e) then total=total+1 end end
  check(total<=2,'a real hit exceeded the passive budget')
  return total
 end
 for i,e in ipairs(actors) do
  shoot(e,12)
  check(Life.cast[e].b.on and not Life.cast[e].over,'fresh direct response missed for actor '..i)
  check(measure()>0,'no response to a real hit')
 end
 for i=1,80 do pass(.03,.03) measure() end
 check(measure()==0,'crowd returns to rest')
 local e=actors[#actors]
 local p=Life.cast[e]
 local function pulse(q)
  Life.Pose(q,{pose='nerve',chain='fore',left=true,deg=8,rise=.12,hold=.08,fall=.44},CurTime())
 end
 pulse(p) pulse(Life.cast[actors[1]])
 check(measure()==1 and Life.cast[actors[1]].b.on,'automatic pulses have their own cap')
 for _,a in ipairs(actors) do goes(a) end
 check(not Life.going and #Life.movers==0,'no active slots remain')
end

-- A reciprocal look and a hand glance can share a server turn.
function S.motion_return_glance()
 local Life=serverSide({voices={List=function() return {} end,Clip=function() end}})
 local me=you({pos=Vector(130,20,0)})
 local a=E.new('npc_citizen',{rig=rig,pos=Vector(0,0,0)})
 local b=E.new('npc_citizen',{rig=rig,pos=Vector(0,45,0)})
 comes(a,'npc') comes(b,'npc') pass(.35)
 local p,q=Life.cast[a],Life.cast[b]
 -- Two real, legal intervals: a delayed glance at a hand and a return glance.
 -- Both are originally due on the same 50 ms server turn, the return first.
 local function conflict()
  for _,who in ipairs({p,q}) do
   K.Drop(who.m)
   who.nextAt,who.nextStep,who.m.nextIdle=0,0,clock+15
   who.m.look,who.m.lookAgain,who.mates=nil,clock+10,{}
   who.m.distress,who.m.pain=0,0
   who.m.warm=.8
  end
  p.mates[b],q.mates[a]=false,false
  p.pairAt,q.pairAt=0,clock+5
  K.Do(q.m,clock+.55,{look={pos=Vector(45,55,25),kind='place',interest=.55,key='place'},seconds=.65,tag='idle'})
  local old=math.Rand
  math.Rand=function(lo,hi) if lo==.45 and hi==1 then return .48 end return old(lo,hi) end
  pass(.10,.05)
  math.Rand=old
  local offered
  for _,act in ipairs(q.m.queue) do if act.mate==a then offered=act end end
  check(offered,'a genuine return glance was queued')
  return offered
 end
 local function sent()
  local k,n=K.UnpackLook(b:GetNW2Int(Life.LOOK,0))
  return k==1 and n==a:EntIndex()
 end
 local reply=conflict()
 pass(.55,.05)
 check(q.m.look and q.m.look.kind=='place','let the scheduled hand glance show')
 check(not q.mates[a] and not sent(),'an unpublished return was counted as completed')
 pass(1.05,.05)
 check(sent() and q.mates[a] and Life.LooksAt(b)==a,'the partner must receive the published look')
 -- Explicit tool control during the wait must not be taken back.
 reply=conflict()
 local commanded=Vector(260,77,70)
 check(Life.Look(b,'manual',commanded,.8,4),'manual target accepted')
 pass(1.65,.05)
 check(Life.LooksAt(b)==commanded and not q.mates[a],'manual target lost to a stale social gesture')
 -- Another look in the same frame, a removed carrier or a reused address
 -- cannot create a successful encounter with the old actor.
 reply=conflict()
 goes(a)
 pass(1.65,.05)
 check(not q.mates[a] and not sent(),'removed actor was marked acknowledged')
end

-- Exercise the actual server damage callback, including its deferred hit flush.
function S.motion_observers()
 local Life=serverSide({times=true})
 local me=you({pos=Vector(-42,0,0)})
 local victim=E.new('npc_citizen',{rig=rig,pos=Vector(0,0,0)}) comes(victim,'npc')
 local observers,ids,seen,turn,attempts,hits={},{},{},{},0,0
 for i=1,20 do
  local e=E.new('npc_citizen',{rig=rig,pos=Vector(i*15,0,0)})
  observers[i],ids[e]=e,i comes(e,'npc')
 end
 pass(.25)
 local original=Life.Happen
 Life.Happen=function(e,k,...)
  local result=original(e,k,...)
  if k=='friend' and ids[e] then
   local i=ids[e] attempts=attempts+1
   check(result and not turn[i],'wasted or repeated observer '..tostring(i))
   turn[i]=true seen[i]=(seen[i] or 0)+1
  elseif k=='hit' and e==victim then hits=hits+1 end
  return result
 end
 local function strike(dt)
  turn,attempts={},0
  clock=clock+dt
  hook.Run('PostEntityTakeDamage',victim,damage(24,DMG_BULLET,me,{pos=Vector(0,0,52)}),true)
  settle()
  check(attempts<=5,'more than five witnesses')
 end
 for i=1,6 do
  strike(3.1)
  check(attempts==5 and turn[1] and turn[2],'nearest eligible witnesses skipped')
  if i==1 then for n=1,5 do check(turn[n],'cold start did not choose nearest five') end end
 end
 check(hits==6,'the victim lost a direct hit')
 for i=1,20 do check(seen[i],'observer never reacted '..i) end
 local last=turn
 strike(.25)
 for i in pairs(last) do check(not turn[i],'cooldown bypassed') end
 for i=1,20 do
  local q=Life.cast[observers[i]]
  q.still=i<=5 q.dancing=i==6 q.m.pain=i==7 and .85 or 0
  if i==8 then q.rest='lifeless' end
  if i==9 then q.m.state='asleep' end
 end
 local trace=util.TraceLine
 util.TraceLine=function(t)
  if t.start.x==150 or t.start.x==165 then return {Hit=true} end
  return trace(t)
 end
 -- The lower intensity checks visibility. Two blocked witnesses cannot consume slots.
 clock=clock+4 turn,attempts={},0
 Life.Care(Life.cast[victim],.4,me)
 check(attempts==5 and turn[12] and turn[13],'available observers did not fill blocked slots')
 for i=1,11 do check(not turn[i],'ineligible observer consumed a place '..i) end
 util.TraceLine=trace
 Life.Happen=original
end

function S.motion_trim_focus()
 local Life,make,shoot,player=motionScene()
 local actors,people={},{}
 for i=1,6 do
  local e,p=make(145+i*53)
  Life.SetRest(p,'dead') actors[i],people[i]=e,p
 end
 pass(1.4)
 local traces=0
 function player:GetEyeTrace() traces=traces+1 return self.trace or {} end
 for _,name in ipairs({'moving_budget','passive_budget'}) do
  for i=1,6 do
   for _,q in ipairs(people) do B.Rest(q.b) end
   setMotion('moving_budget',6) setMotion('passive_budget',6)
   pass(1.5)
   player.trace={Entity=actors[7-i]}
   for _,e in ipairs(actors) do shoot(e,28,52) end
   pass(.13)
   check(Life.movers.moving==6 and Life.movers.dead==6,'expected six simultaneous contacts')
   -- Aim can move since admission. A trim must test the current view.
   player.trace={Entity=actors[i]}
   setMotion(name,1) pass(.16)
   check(Life.movers.moving==1 and Life.movers.dead==1,'lowered cap was not enforced')
   for k,q in ipairs(people) do
    check((not not(q.b.on and not q.over))==(k==i),'live cap lost focus '..i..' to '..k)
   end
  end
 end
 local before=traces
 pass(2.5)
 check(traces==before,'steady state polled for gaze after a trim')
end

function S.motion_direct_view()
 local Life,make,shoot,player=motionScene()
 local a,b={},{}
 for i=1,8 do
  local e,p=make(120+i*30)
  Life.SetRest(p,'dead') a[i],b[i]=e,p
 end
 pass(1.5)
 for _,cap in ipairs({1,4,6}) do
  setMotion('moving_budget',cap) setMotion('passive_budget',cap) setMotion('nerve_budget',cap)
  for _,q in ipairs(b) do B.Rest(q.b) end
  pass(1)
  player.trace={Entity=a[1],PhysicsBone=2}
  for i=1,cap do shoot(a[i],28,52) end
  check(b[1].b.on,'initial focused response missing')
  a[8].pos=Vector(2500,0,0)
  shoot(a[8],25,52)
  check(not b[8].b.on and b[1].b.on,'an unseen hit stole motion from a nearby character')
  pass(.12)
  check(not b[8].b.on and b[1].b.on,'a distant deferred gesture replayed')
  shoot(a[7],28,52)
  check(b[1].b.on,'a non-target stole the focused slot')
  check((not not b[7].b.on)==(cap>1),'a fresh visible event did not get the available peer slot')
  player.trace={Entity=a[7]}
  shoot(a[7],28,52)
  check(b[7].b.on,'a new focus did not receive immediate movement')
  check(Life.movers.moving<=cap and Life.movers.dead<=cap,'view priority exceeded the configured cap')
 end
end

function S.motion_choices()
 mind_()
 local function plan(o)
  local m=K.New(20,2,0)
  K.Die(m,.1,.1,30,o)
  return m
 end
 local m=plan({motion=true,support=true,amount=25,up=true,speed=42})
 check(m.plan.motion=='stumble','an optional upright stumble')
 for _,why in ipairs({'held','air','driven','lies'}) do
  local q=plan({motion=true,support=true,up=true,amount=35,[why]=true})
  check(not q.plan.motion,'no extra support while '..why)
 end
 m=plan({motion=true,up=true,support=false,deathStiff=false})
 check(not m.plan.tone and not m.plan.motion,'no tension or unsupported step')
 m=plan({guardWound=false,organic=false,grip=false,part='chest',quietChance=1,quietStrength=1})
 check(m.plan.quiet and m.plan.quietStrength==1,'100 percent removes the quiet bias')
 for _,item in ipairs(L.BAG) do
  if item.id=='raise' or item.id=='crawl' then
   m.prone=item.id=='crawl'
   check(item.weight(m,m.plan,.1,6)>0,'a quieter plan may still '..item.id)
  end
 end
 for i=1,500 do
  local t=.1+i*.05
  K.Step(m,t,{near=60})
  while true do
   local a=K.Due(m,t) if not a then break end
   check(a.pose~='press' and a.pose~='small' and a.pose~='grasp','disabled injury/organic pose '..tostring(a.pose))
  end
 end
end

function S.motion_inputs()
 local Life,make,shoot,ply=motionScene()
 setMotion('seed',415)
 local e,p=make()
 local other,q=make(200)
 check(p.m.seed==415 and q.m.seed==415,'comparison seed applies to fresh entities')
 local copy,saved=make(400,{version=1,seed=941,rest='lifeless'})
 check(saved.m.seed==941 and Life.Stage(copy)==nil,'a saved seed and lifeless state win')
 setMotion('passive_after',1) shoot(copy,20)
 check(Life.Stage(copy)==nil and not saved.m.passive,'a prop remains a prop')
 setMotion('passive_after',0)
 setMotion('grip',0) setMotion('guard_wound',0)
 B.Rest(p.b)
 Life.Pose(p,{pose='wound',bone=3,s=.8},CurTime())
 check(not p.b.on,'disabled wound guarding')
 setMotion('guard_wound',1)
 Life.Pose(p,{pose='wound',bone=3,s=.8},CurTime())
 check(p.b.on,'enabled wound guarding')
 B.Rest(p.b)
 setMotion('reflex',1)
 p.facts.lying,p.facts.near,p.facts.held=true,80,false
 p.reflexAt=0 p.m.distress=0
 Life.RestingReflex(p,CurTime())
 check(p.b.on and p.b.layers[1].name=='nerve','a controlled idle contraction')
 B.Rest(p.b) p.reflexAt=0 p.facts.held=true
 Life.RestingReflex(p,CurTime())
 check(not p.b.on and not p.reflexAt,'no deferred reflex while held')
 for _,a in ipairs({e,other,copy}) do goes(a) end
end

function S.motion_handling()
 local Life,make,shoot,ply=motionScene()
 local e,p=make()
 Life.SetRest(p,'dead') pass(4)
 local blows,feelings=0,0
 hook.Add('MMDHLLifeBlow','motion',function() blows=blows+1 end)
 hook.Add('MMDHLLifeFeeling','motion',function(_,what) if what=='pain' then feelings=feelings+1 end end)
 shoot(e,24)
 check(blows==1 and feelings==0 and p.b.on,'the hit is physical, with no new pain event')
 hook.Run('OnPhysgunPickup',ply,e)
 check(not p.b.on,'a pickup interrupts the current movement')
 Life.Impact(e,e.bodies[2],200,NULL) settle() pass(.5)
 hook.Run('PhysgunDrop',ply,e) settle() pass(.5)
 check(blows==1,'the held contact is silent')
 for i=0,17 do e.bodies[i].moves=false end
 pass(2) shoot(e,20)
 check(not p.b.on and blows==1,'a frozen body is respected after full rest')
 for i=0,17 do e.bodies[i].moves=true end
 pass(2) shoot(e,20)
 check(blows==2 and p.b.on,'fresh contact after release')
 B.Rest(p.b) pass(3)
 Life.Happen(e,'land',.65,{part='chest',bone=3})
 check(p.b.on and p.b.layers[1].name=='jerk','a real drop produces a yielding motion')
 B.Rest(p.b)
 setMotion('reactions',0)
 shoot(e,30)
 check(not p.b.on,'zero suppresses all passive movement')
 goes(e)
end
function S.motion_twitch()
 mind_()
 local last=-1
 for _,value in ipairs({0,1,50,100,150}) do
  local m=K.New(4573,5,0)
  K.Die(m,0,.25,0,{up=false,quietChance=0,twitch=value/100,out=0})
  L.Die(m,m.plan.t4)
  local p=m.plan
  print('twitch',value,'groups',p.count,'strength',p.size)
  check(p.count>last,'nonzero slider levels have their own motion')
  check(value~=0 or p.count==0,'zero must suppress independently')
  last=p.count
 end
end

function S.motion_saved()
 local Life,make,shoot,ply=motionScene()
 setMotion('dying',180) setMotion('out',120) setMotion('weight',204) setMotion('float',50)
 setMotion('passive_after',1)
 local d,p=make()
 Life.Kill(p) pass(2)
 local ends=p.m.plan.t4
 shoot(d,2)
 check(p.m.passive and Life.Stage(d)==3,'voluntary actions give way to contact responses')
 check(p.m.plan.t4>CurTime()+.9*(ends-CurTime()),'a small hit does not discard the remaining clock')
 check(Life.Number('dying')==180 and Life.Number('out')==120 and Life.Number('weight')==204 and Life.Number('float')==50,'no saved changes')
 for _,a in ipairs(p.m.queue) do check(a.tag~='dying' and a.tag~='hit','no lingering conscious plans') end
 goes(d)
 setMotion('passive_after',12) setMotion('passive_cap',6) setMotion('mortal',0)
 d,p=make()
 for i=1,2 do
  hook.Run('PostEntityTakeDamage',d,damage(20,DMG_BULLET,ply,{pos=Vector(0,0,52)}),true)
 end
 settle()
 check(p.processed==12 and p.m.passive,'same-tick pellets are capped individually')
 goes(d)
end

function S.motion_pressure()
 local Life=motionScene()
 local m=K.New(217,2,0) K.SetState(m,1,'dead')
 local last=0
 for _,level in ipairs({1,50,100,150,200}) do
  setMotion('reactions',level)
  local a=K.Happen(m,100,'press',.8,{part='chest'})
  Life.Struck(m,a,'press','chest',100,false)
  local b=B.New()
  local layer=Life.last.Pose(b,100,a,function() return {} end,m)
  local turn=math.abs(layer.angles.neckTurn)
  check(turn>last and turn<=59,'sustained pressure scales safely')
  last=turn
 end
 local a=K.Happen(m,20,'hit',.9,{kind='shock',bone=5})
 Life.Struck(m,a,'hit','armL',20,false)
 local b=B.New()
 local l=Life.last.Pose(b,20,a,function() return {} end,m)
 check(l.angles.elbowL<=128 and l.angles.wristR<=66,'shock cannot override joint travel')
 check(not B.Step(b,24),'a shock releases')
end
function S.motion_zero_stages()
 mind_()
 local m=K.New(5134,4,0)
 K.Die(m,.1,.07,0,{out=0,twitch=0,up=true,part='chest'})
 check(m.plan.t2==.1 and m.plan.t3==.1 and m.plan.t4==.1,'zero settings assign no interval to either stage')
 L.Step(m,.1)
 print('both disabled',m.state,m.plan.t3-m.plan.t2,m.plan.t4-m.plan.t3)
 check(#m.queue==1 and m.queue[1].ev=='death','the same step delivers exactly one final cue')
 check(L.Stage(m)==4 and m.plan.t4==.1,'zero durations skip both intermediate stages')
 for _,act in ipairs(m.queue) do check(act.tag~='dying' and not act.pose,'no voluntary movements at zero') end
 local skip=K.New(5134,4,0)
 K.Die(skip,.1,.07,0,{out=120,up=true,part='chest'})
 check(L.Stage(skip)==3 and skip.plan.t4>.1+60,'skip consciousness while retaining the ordinary involuntary interval')
 local hold=K.New(5134,4,0)
 K.Die(hold,.1,.07,180,{out=0,up=true,part='chest'})
 check(L.Stage(hold)==2 and hold.plan.t4==hold.plan.t3,'a long hold without an extra involuntary interval')
 K.Step(hold,hold.plan.t3+.01,{near=100})
 check(L.Stage(hold)==4,'settle at the agreed deadline')
end

function S.motion_reclassify()
 local Life,make=motionScene()
 setMotion('moving_budget',4)
 setMotion('passive_budget',1)
 setMotion('nerve_budget',1)
 local d={}
 for i=1,4 do
  local e,p=make(90+i*20)
  Life.Kill(p) d[i]=e
 end
 pass(.4)
 for _,e in ipairs(d) do
  local p=Life.cast[e]
  p.m.plan.t2=CurTime()-.4
  p.m.plan.t3=CurTime()+.02
  p.m.plan.t4=CurTime()+8
  p.nextAt,p.nextStep=0,0
  Life.Pose(p,{pose='heel',left=true,s=.7},CurTime())
 end
 pass(.05)
 local n=0
 for _,e in ipairs(d) do
  check(Life.Stage(e)==3,'all four changed stage')
  if Life.Muscles(e) then n=n+1 end
 end
 print('first tick in stage three',n)
 check(n<=1,'reclassify immediately when the host limit is one')
 for _,e in ipairs(d) do goes(e) end
end
function S.motion_release()
 local Life,make,shoot=motionScene()
 setMotion('twitch',0)
 local d,p=make()
 Life.Kill(p) pass(2.1)
 p.b=B.New()
 local at=CurTime()
 local layer=B.Play(p.b,at,'press',{angles={elbowL=118},base={[B.AT.elbowL]=5},lead=true,rise=1.4,hold=3,fall=1})
 pass(.1)
 Life.Muscles(d)
 local first=p.b.want[B.AT.elbowL]
 check(first<12,'the initial reach is just starting')
 Life.last.End(p.m,CurTime())
 pass(.25)
 Life.Muscles(d)
 print('abrupt release',Life.Stage(d),first,p.b.want[B.AT.elbowL])
 check(Life.Stage(d)==4,'an immediate second fatal hit ends the clock')
 check(not p.b.on or p.b.want[B.AT.elbowL]<=first+.01,'the hand stops rather than completing its reach')
 pass(.7)
 check(not Life.Muscles(d),'a pre-death reach does not survive the cutoff')
 goes(d)
end

function S.motion_rest_reflex()
 local Life,make,shoot=motionScene()
 local d,p=make()
 setMotion('reflex',1)
 p.facts.lying,p.facts.near,p.facts.held=true,90,false
 p.reflexAt=0 p.m.distress=0
 B.Rest(p.b)
 Life.RestingReflex(p,CurTime())
 local l=p.b.twitch
 check(l and l.rest and l.rise>=.7 and l.hold>=1.8 and l.fall>=2.5,'resting contraction differs from a rapid injury twitch')
 shoot(d,5)
 check(not p.b.twitch,'contact interrupts a resting contraction')
 local chest=Life.BonesOf(d)[2]
 B.Rest(p.b)
 Life.Happen(d,'hit',.42,{bone=chest,dir=Vector(0,-1,0)})
 local contact=p.b.layers[1]
 check(contact and contact.name=='flinch' and contact.angles.neckTurn<0,'an awake character also follows the impact vector')
 goes(d)
end

-- A hit, its hand release and its ownership travel through the production event codec.
function S.motion_wire_state()
 local Life,make,shoot=motionScene()
 setMotion('mortal',0) setMotion('passive_after',1) setMotion('reactions',100)
 local e,p=make()
 local before=e.nw[Life.A]
 check(before>=Life.STATE_MARK and before<2^31,'the state support marker fits the signed integer')
 local a,b=K.New(1,1,0),{}
 for _,k in ipairs(K.MOODS) do b[k]=1 end
 local full,other=K.Pack(a,b,'limp',false,false)
 check(full+Life.STATE_MARK==2^31-1,'full packed A range remains nonnegative')
 local legacy=K.Unpack(full,other) local modern=K.Unpack(full+Life.STATE_MARK,other)
 for _,field in ipairs(K.MOODS) do check(legacy[field]==modern[field],'legacy field '..field) end
 sent={} shoot(e,30,10)
 local state,kind,face,eyes,name=K.Unpack(e.nw[Life.A],e.nw[Life.B])
 check(name=='going' and kind=='out' and state.awake==0,'initial state is published before the contact flush')
 local first=told(Life,function(a) return a.ev=='hit' end)
 check(first and first.phase=='going' and first.hands and first.hands[1]=='limp' and not first.air,'a limb needs no air sentinel')
 sent={} pass(.1)
 check(not told(Life,function(a) return a.hands and a.hands[1]=='limp' end),'no later hand release can erase this cue')
 Life.SetRest(p,'awake') pass(.1)
 check(told(Life,function(a) return not a.ev and a.phase=='awake' end),'a revival also carries its own indication')
 local visual={}
 for seed=0,255 do
  net.Start('check')
  local x={ent=e,ev='hit',s=.56,seed=seed,phase='going',bone=6}
  Life.WriteEvent(x)
  local length=bits
  sent.reading=wire at=1
  local plain=Life.ReadEvent()
  check(plain.ev=='hit' and plain.seed==seed and plain.phase=='going' and plain.bone==6 and not plain.v,'silent hit seed '..seed)
  net.Start('check')
  x.phase=nil Life.WriteEvent(x)
  check(length==bits,'preserve the unvoiced width')
  net.Start('check')
  x.v,x.vs,x.dice,x.air='hurt2',.8,4095-seed,.62
  Life.WriteEvent(x)
  sent.reading=wire at=1
  local old=Life.ReadEvent()
  check(not Life.EventState(old,full) and old.seed==seed,'do not reinterpret an older server seed')
  length=bits
  x.phase='awake'
  net.Start('check') Life.WriteEvent(x)
  check(length==bits,'preserve the voiced width')
  sent.reading=wire at=1
  local voiced=Life.ReadEvent()
  check(voiced.v==x.v and voiced.ev=='hit' and voiced.dice==x.dice and near(voiced.air,.6),'combined take unchanged')
  check(Life.EventState(voiced,before)=='awake','new voiced state')
  visual[voiced.seed]=true
 end
 for dice=0,7 do
  for seed=0,31 do
   local x={ent=e,ev='land',s=.82,seed=seed,phase='dead',v='slump2',vs=.66,dice=dice,air=.35}
   net.Start('contact') Life.WriteEvent(x) sent.reading=wire at=1
   local y=Life.ReadEvent()
   check(Life.EventState(y,before)=='dead' and y.v=='slump2' and y.dice==dice,'retain combined descent')
   visual[y.seed]=true
  end
 end
 for seed=0,255 do check(visual[seed],'full visual seed range '..seed) end
 goes(e)
end

-- Delay and reorder the replicated fields relative to physical events. A legacy sender
-- supplies the original eight-bit seed and advertises no encoding on its packed mood.
function S.motion_dispatch()
 SERVER,CLIENT=false,true
 local native=mmdhl.native dofile(STUB)(native) native.lifeClock=CurTime
 mmdhl.lifeVoices={List=function() return {} end,Ready=function() end,Clip=function() return {seconds=.73} end}
 local me=you()
 native.LifeVersion=function() return 6 end
 native.LifeProfile=function(i,style,intensity,stage) native.lifeStates[i].stage=stage return true end
 native.LifeBody=function(i,kind,parts) native.lifeStates[i].kind=kind native.lifeStates[i].parts=parts return true end
 native.LifeMouthMap=function() return true end
 dofile(folder..'/life.lua')
 local Life=mmdhl.life K=Life.model
 local e=ragdoll({rig=rig})
 local m=K.New(8,1,100)
 local blows,events,transitions=0,{},{}
 hook.Add('MMDHLLifeBlow','dispatch',function(ent,stage,kind,part)
  if ent==e then blows=blows+1 end
 end)
 hook.Add('MMDHLLifeStage','dispatch',function(ent,stage)
  if ent==e then transitions[#transitions+1]=stage end
 end)
 native.LifeEvent=function(index,ev,s,way,bone,seed,air,seconds)
  local x=native.lifeStates[index]
  events[#events+1]={body=x.kind,awake=x.moods.awake,stage=x.stage,ev=ev,seed=seed,air=air,seconds=seconds,parts=x.parts}
  return true
 end
 local function snapshot(state,old)
  K.SetState(m,CurTime(),state)
  local alive=state=='awake'
  local a,b=K.Pack(m,{awake=alive and 1 or 0,fading=state=='going' and .7 or 0},
    state=='dead' and 'dead' or state=='going' and 'out' or 'limp',false,false)
  e.nw[Life.WHO]=K.PackWho(8,1,0)
  e.nw[Life.A],e.nw[Life.B]=a+(old and 0 or Life.STATE_MARK),b
  return e.nw[Life.A],e.nw[Life.B]
 end
 local function send(list)
  net.Start(Life.NET) net.WriteUInt(#list,5)
  for _,x in ipairs(list) do x.ent=e x.seed=x.seed or 252 x.s=.65 Life.WriteEvent(x) end
  net.Send(me) deliver(sent[#sent])
  check(at==#wire+1,'no extra fields or trailing bytes')
 end
 local function heard(i,ev,stage)
  local x=events[i]
  check(x and x.ev==ev and x.stage==stage,'event '..i..' must enter '..stage)
  if stage>=3 then check(x.awake<.2 and x.body==(stage==3 and 'out' or 'dead'),'native receives passive contact '..i)
  else check(x.body=='limp' and x.awake>.5,'native receives live impact '..i) end
 end
 local liveA,liveB=snapshot('awake')
 comes(e,'ragdoll',{instance=7}) pass(.2)
 local voiceCalls={}
 Life.here[e].voice='test'
 Life.voice.Play=function(r,what,s,dice) voiceCalls[#voiceCalls+1]={what,dice} return .73 end
 send({{ev='hit',phase='going',bone=6,hands={'limp','limp'}},{ev='hit',phase='going',bone=3,air=.67}})
 heard(1,'hit',3) heard(2,'hit',3)
 check(not events[1].air and events[2].air>.6 and blows==2,'limb and chest contact')
 pass(.18)
 check(Life.Stage(e)==3 and #transitions==1,'old poll cannot revert the passive transition')
 local outA,outB=snapshot('going')
 e.nw[Life.A]=liveA
 pass(.15)
 send({{ev='press',phase='going',v='sink2',vs=.9,dice=3751,bone=3,air=.5}})
 heard(3,'press',3)
 -- A seed of 3751 applies 102% pitch to this 730 ms clip.
 check(voiceCalls[1][1]=='sink2' and voiceCalls[1][2]==3751 and math.abs(events[3].seconds-73/102)<1e-6,
  'combined pressure and lips retain the chosen take and follow its playback duration')
 e.nw[Life.A]=outA pass(.11)
 send({{ev='land',phase='dead',v='slump2',vs=.8,dice=511,bone=3,air=.5}})
 heard(4,'land',4)
 check(voiceCalls[2][1]=='slump2' and voiceCalls[2][2]==511,'combined landing and voice')
 snapshot('dead') pass(.12)
 send({{phase='awake'},{ev='hit',phase='awake',bone=6,v='hurt2',vs=.85,dice=4095}})
 heard(5,'hit',1)
 check(blows==4 and voiceCalls[3][1]=='hurt2' and voiceCalls[3][2]==4095,'no passive voice after revival')
 pass(.16) check(Life.Stage(e)==1,'the previous body can still be on the wire after a revive')
 snapshot('awake') pass(.15)
 check(#events==5 and #transitions==3,'no duplicate event or transition')
 -- Both directions before a poll, with the first passive interval still unconfirmed.
 send({{ev='hit',phase='going',bone=7},{phase='awake'},{ev='hit',phase='awake'}})
 heard(6,'hit',3) heard(7,'hit',1)
 e.nw[Life.A],e.nw[Life.B]=outA,outB pass(.15)
 check(Life.Stage(e)==1,'a superseded passive snapshot must not undo a fresh revival')
 snapshot('awake') pass(.15)
 check(#transitions==5 and blows==5,'no replay of superseded contact')
 -- A late snapshot or intentional manual lock can still suspend the face.
 e.nw.MMDHLFaceHeld=true
 send({{ev='hit',phase='going',bone=3,air=.7}})
 heard(8,'hit',3)
 check(events[8].parts and events[8].parts~=511,'face lock retained')
 e.nw.MMDHLFaceHeld=false
 send({{phase='awake'}})
 snapshot('awake',true) pass(.11)
 send({{ev='hit',v='hurt2',vs=.8,dice=1123,bone=4,seed=255}})
 heard(9,'hit',1)
 check(events[9].seed==255 and #events==9,'legacy high seed not a passive stage')
 goes(e)
end
-- A voiced first contact can also arrive while the owner and its packed state
-- are still in the process of becoming visible on this client.
function S.motion_first_snapshot()
 SERVER,CLIENT=false,true
 local native=mmdhl.native dofile(STUB)(native) native.lifeClock=CurTime
 mmdhl.lifeVoices={List=function() return {} end,Ready=function()end,Clip=function() end}
 local me=you()
 native.LifeVersion=function() return 6 end
 native.LifeProfile=function(i,style,intensity,stage) native.lifeStates[i].stage=stage return true end
 native.LifeBody=function(i,kind) native.lifeStates[i].kind=kind return true end
 native.LifeMouthMap=function() return true end
 dofile(folder..'/life.lua') local Life=mmdhl.life K=Life.model
 local function setup(e,state)
  local m=K.New(43,1,100)
  K.SetState(m,CurTime(),state)
  e.nw[Life.WHO]=K.PackWho(43,1,0)
  local a,b=K.Pack(m,{awake=state=='awake' and 1 or 0},state=='awake' and 'limp' or 'dead',false,false)
  e.nw[Life.A],e.nw[Life.B]=a+Life.STATE_MARK,b
 end
 local events,clips=0,0
 native.LifeEvent=function(i,kind)
  events=events+1
  local x=native.lifeStates[i]
  if i==7 then check(x.kind=='dead' and x.stage==4 and x.moods.awake==0,'first voiced contact sees the correct owner')
  else check(i==9 and kind=='hit' and x.kind=='limp' and x.stage==1,'stale impact replay or missed next hit') end
  return true
 end
 Life.voice.Play=function(r,v,s,dice) check(v=='slump2' and dice==113,'first voice preserved') clips=clips+1 return .8 end
 local function transmit(e,item)
  item.ent=e item.seed=222 item.bone=3 item.s=.6
  net.Start(Life.NET) net.WriteUInt(1,5) Life.WriteEvent(item) net.Send(me) deliver(sent[#sent])
 end
 local e=ragdoll({rig=rig})
 comes(e,'ragdoll',{instance=7})
 transmit(e,{ev='land',v='slump2',air=.6,dice=113,phase='dead'})
 pass(.2) check(events==0,'no delivery to an uninitialized rig')
 setup(e,'dead') pass(.21)
 check(events==1 and clips==1,'voiced first contact was released once')
 goes(e)
 local removed=ragdoll({rig=rig})
 comes(removed,'ragdoll',{instance=8})
 transmit(removed,{ev='hit',phase='going'})
 goes(removed) pass(.15)
 local revived=ragdoll({rig=rig})
 comes(revived,'ragdoll',{instance=9})
 transmit(revived,{ev='hit',phase='going'})
 transmit(revived,{phase='awake'})
 transmit(revived,{ev='hit',phase='awake'})
 setup(revived,'awake') pass(.25)
 check(events==2,'the new live hit survived, earlier contact was not replayed')
 goes(revived)
end
function S.motion_contact_fade()
 SERVER,CLIENT=false,true
 local native=mmdhl.native dofile(STUB)(native) native.lifeClock=CurTime
 mmdhl.lifeVoices={List=function() return {} end,Ready=function() end,Clip=function() end}
 local me=you()
 native.LifeVersion=function() return 6 end
 native.LifeProfile=function(i,style,intensity,stage) native.lifeStates[i].stage=stage return true end
 native.LifeBody=function(i,kind) native.lifeStates[i].kind=kind return true end
 native.LifeMouthMap=function() return true end
 dofile(folder..'/life.lua') local Life=mmdhl.life K=Life.model
 local delivered=0
 native.LifeEvent=function(i,ev)
  local who=native.lifeStates[i]
  check(who.stage==3 and who.kind=='out','a fading body still uses its physical response')
  delivered=delivered+1
  return true
 end
 for i=1,2 do
  local e=ragdoll({rig=rig}) local m=K.New(8,1,100)
  local instance=80+i
  e.nw[Life.WHO]=K.PackWho(8,1,0)
  local a,b=K.Pack(m,{awake=1},'limp',false,false)
  e.nw[Life.A],e.nw[Life.B]=a+Life.STATE_MARK,b
  comes(e,'ragdoll',{instance=instance}) pass(.2)
  K.SetState(m,CurTime(),'going') m.awake=.86 m.fading=.71
  a,b=K.Pack(m,K.Moods(m,{}),'out',false,false)
  local function snapshot() e.nw[Life.A],e.nw[Life.B]=a+Life.STATE_MARK,b end
  if i==1 then snapshot() end
  net.Start(Life.NET) net.WriteUInt(1,5)
  Life.WriteEvent({ent=e,phase='going',ev='hit',bone=3,air=.54,seed=33,s=.5})
  net.Send(me) deliver(sent[#sent])
  if i==2 then
   check(native.lifeStates[instance].moods.awake==0,'old snapshot cannot authorize a living reaction')
   snapshot() pass(.15)
  end
  local awake=native.lifeStates[instance].moods.awake
  print('stage three fade',i,awake)
  check(near(awake,6/7),'the genuine fade was flattened by a provisional contact')
  goes(e)
 end
 check(delivered==2,'one contact per body')
end

-- On a client-only corpse no message will fix an event delivered on the old body.
function S.motion_dispatch_local()
 SERVER,CLIENT=false,true
 local native=mmdhl.native dofile(STUB)(native) native.lifeClock=CurTime
 mmdhl.lifeVoices={List=function() return {} end,Ready=function() end,Clip=function() end}
 you()
 native.LifeVersion=function() return 6 end
 native.LifeProfile=function(i,style,intensity,stage) native.lifeStates[i].stage=stage return true end
 native.LifeBody=function(i,kind,parts) native.lifeStates[i].kind=kind native.lifeStates[i].parts=parts return true end
 native.LifeMouthMap=function() return true end
 dofile(folder..'/life.lua') local Life=mmdhl.life K,B=Life.model,Life.body
 setMotion('dying',0) setMotion('out',0) setMotion('twitch',0)
 local e=ragdoll({rig=rig,index=-1})
 local death,hit,blows=0,0,0
 jointed({[e]={bodies=e.bodies,plan={}}})
 hook.Add('MMDHLLifeBlow','local',function(ent,stage)
  if ent==e then check(stage==4,'local contact stage') blows=blows+1 end
 end)
 native.LifeEvent=function(i,ev)
  if ev=='hit' or ev=='death' then
   local x=native.lifeStates[i]
   check(i==7 and x.stage==4 and x.kind=='dead' and x.moods.awake==0,'native state before local '..ev)
   if ev=='death' then death=death+1 else hit=hit+1 end
  end
  return true
 end
 comes(e,'corpse',{instance=7}) pass(.5)
 for i=0,17 do e.bodies[i].asleep=true end
 pass(.3)
 e.bodies[0].asleep=false e.bodies[2].v=Vector(250,0,0)
 pass(.25)
 check(death==1 and hit==1 and blows==1,'one local death and one contact')
 goes(e)
 check(not timer.Exists('MMDHL.LifeWatch'),'watcher retired')
end

-- Inspect the actual message sent to one listener, in delivery order.
local function motionPacket(Life,recipient)
 local result={}
 for _,packet in ipairs(messages(Life.NET)) do
  if packet.to==recipient then
   sent.reading=packet.data at=1
   local n=net.ReadUInt(5)
   check(n<=Life.MOST_EVENTS,'message cap')
   for _=1,n do result[#result+1]=Life.ReadEvent() end
   check(at==#packet.data+1,'consumed all fields')
  end
 end
 return result
end
function S.motion_queue()
 local Life,make,shoot,ply=motionScene()
 local people={}
 for i=1,20 do local e,p=make(i*25) people[i]=p end
 local target=people[20]
 Life.SetRest(target,'dead') pass(.18)
 local reasons={}
 Life.Trace=function(ent,domain,requested,result)
  if domain=='queue' then reasons[result]=(reasons[result] or 0)+1 end
 end
 for _,count in ipairs({17,23,24,25,39,47,48,65}) do
  sent={}
  for i=1,count do Life.Show(people[(i-1)%19+1],{ev='blink',s=.4,tag='idle'},CurTime()) end
  check(Life.Happen(target.ent,'hit',.8,{bone=7,part='armL'}),'accepted physical hit')
  Life.Flush()
  local packet=motionPacket(Life,ply)
  local hits=0
  for _,e in ipairs(packet) do
   if e.ev=='hit' and e.index==target.ent:EntIndex() and e.bone==7 then hits=hits+1 end
  end
  print('earlier blinks',count,'events',#packet,'direct hits',hits)
  check(#packet==math.min(24,count+1) and hits==1,'direct hit lost behind '..count..' blinks')
 end
 check((reasons.server_displaced or 0)>0 and (reasons.server_full or 0)>0,'server overflow recorded')
 check((reasons.recipient_displaced or 0)>0 and (reasons.recipient_full or 0)>0,'listener overflow recorded')
 -- All slots are already contacts. Drop a redundant entry of the volley
 -- before the only notice about a separate limb or another actor.
 for _,count in ipairs({24,48,65}) do
  sent={}
  Life.Show(people[1],{ev='hit',s=.3,bone=7},CurTime())
  for i=1,count do Life.Show(people[1],{ev='hit',s=.4,bone=3},CurTime()) end
  Life.Show(target,{ev='hit',s=.8,bone=3},CurTime())
  Life.Flush()
  local packet=motionPacket(Life,ply)
  check(#packet==24 and packet[1].bone==7 and packet[24].index==target.ent:EntIndex(),'a volley concealed a new limb')
 end
 -- A direct line, a hand release, a limb hit and a stage change survive in chronological order.
 sent={}
 for i=1,50 do Life.Show(people[1],{ev='nerve',bone=6,s=.2,autoPulse=true},CurTime()) end
 SoundDuration=function() return .77 end
 Life.Words({Entity=people[2].ent,SoundName='vo/check.wav'})
 Life.Hands(people[3].ent,'test','auto','auto')
 Life.Happen(target.ent,'hit',.5,{bone=11,part='armR'})
 Life.Show(target,{ev='death',s=.5},CurTime())
 Life.Flush()
 local list=motionPacket(Life,ply)
 check(#list==24 and list[21].v=='words' and list[22].hands and list[22].hands[1]=='auto','line and hand release precede contact')
 check(list[23].ev=='hit' and list[23].bone==11 and list[24].ev=='death','original contact and death order')
 for _,p in ipairs(people) do goes(p.ent) end
end
function S.motion_listeners()
 local Life,make,shoot,host=motionScene()
 local guest=you({host=false})
 local a,p=make(60)
 local b,q=make(90)
 local c,r=make(120)
 Life.SetRest(r,'dead') pass(.2)
 -- A is visible only to the host. B is visible only to the guest. Both can see C.
 host.blind=b guest.blind=a
 sent={}
 for i=1,26 do Life.Show(p,{ev='blink',s=.4,tag='idle'},CurTime()) end
 for i=1,12 do Life.Show(q,{ev='nerve',s=.3,bone=7},CurTime()) end
 Life.Happen(c,'hit',.6,{bone=3,part='chest'})
 Life.Flush()
 local mine,theirs=motionPacket(Life,host),motionPacket(Life,guest)
 check(#mine==24 and #theirs==13,'per-listener selection')
 check(mine[24].ev=='hit' and theirs[13].ev=='hit','both listeners receive the contact')
 for _,x in ipairs(mine) do check(x.index~=b:EntIndex(),'host received hidden entity') end
 for _,x in ipairs(theirs) do check(x.index~=a:EntIndex(),'guest received hidden entity') end
 -- Even the strongest event cannot cross a visibility boundary.
 host.blind=c sent={}
 Life.Happen(c,'hit',.9,{bone=7,part='armL'})
 Life.Flush()
 check(#motionPacket(Life,host)==0 and #motionPacket(Life,guest)==1,'no visibility bypass')
 goes(a) goes(b) goes(c)
end
function S.motion_booking()
 local Life,make,shoot,host=motionScene()
 local a,speaker=make(65)
 local b,row=make(110)
 local m=speaker.m
 speaker.near=host speaker.voice='test' speaker.lastVoiceDice=777
 mmdhl.lifeVoices={List=function() return {{id='test',gender='female'}} end,
  Clip=function() return {seconds=.8} end,Dice=function() return 95 end}
 m.ownTill=CurTime()-.5 m.ownScaled=nil m.quietTill=CurTime()-.2
 local owns,quiet,at_,until_=m.ownTill,m.quietTill,m.spokeAt,m.spokeTill
 local function reset()
  check(not m.last['v:hum'] and m.spokeAt==at_ and m.spokeTill==until_,'an unheard cue consumed a speaking slot')
  check(m.ownTill==owns and m.quietTill==quiet and not m.ownScaled and speaker.lastVoiceDice==777,'lost social or take state')
 end
 local function high(n)
  for i=1,n do Life.Show(row,{ev='hit',s=.6,bone=i%18+1},CurTime()) end
 end
 -- Refused at the global cap before selection.
 sent={} high(48)
 check(not Life.Say(a,'hum',.5,true),'a request refused globally cannot report success')
 Life.Flush() reset()
 -- A later impact displaces a previously reserved voice inside the global queue.
 sent={} check(Life.Say(a,'hum',.5,true),'initial voice reservation')
 high(48) Life.Flush() reset()
 -- The listener cap alone can drop the only copy.
 sent={} high(24)
 check(Life.Say(a,'hum',.5,true),'queued before listeners are chosen')
 Life.Flush() reset()
 -- A second listener receives the same cue while the first has no room for it.
 local guest=you({host=false}) guest.blind=b
 sent={} high(24)
 check(Life.Say(a,'hum',.5,true),'the previous rejection cannot silence a retry')
 Life.Flush()
 local theirs=motionPacket(Life,guest)
 check(#theirs==1 and theirs[1].v=='hum' and theirs[1].dice==95,'an eligible guest hears it')
 check(#motionPacket(Life,host)==24 and m.last['v:hum']==CurTime() and m.spokeTill>CurTime(),'a delivered cue retains the reservation')
 check(not Life.Say(a,'hum',.5,true),'repeated request must not claim the earlier success')
 -- A later, real engine line supersedes a provisional synthetic voice.
 guest.blind=nil
 pass(2)
 sent={}
 check(Life.Say(a,'hurt3',.8),'important cue reservation')
 SoundDuration=function() return 2 end
 Life.Words({Entity=a,SoundName='vo/check.wav'})
 high(48) Life.Flush()
 check(m.spokeMoment=='words' and m.spokeTill>=CurTime()+1.9,'capacity restored an obsolete voice over game speech')
 goes(a) goes(b)
end

-- The server event can precede either the local native instance or its first
-- replicated state. Only the same carrier is eligible when the wait ends.
local function coldFixture()
 SERVER,CLIENT=false,true
 local native=mmdhl.native dofile(STUB)(native) native.lifeClock=CurTime
 mmdhl.lifeVoices={List=function() return {} end,Ready=function() end,Clip=function() end}
 local me=you()
 dofile(folder..'/life.lua') local Life=mmdhl.life K=Life.model
 local delivered={}
 native.LifeEvent=function(index,ev,s,dir,bone)
  local list=delivered[index] or {} delivered[index]=list
  list[#list+1]={ev=ev,bone=bone}
  return true
 end
 local function actor()
  local e=E.new('npc_citizen',{rig=rig})
  e.creation=e:EntIndex()+1234
  function e:GetCreationID() return self.creation end
  function e:GetNW2String(k,default) return self.nw[k] or default end
  return e
 end
 local function snap(e,seed)
  local m=K.New(seed or 81,1,clock)
  e.nw[Life.WHO]=K.PackWho(seed or 81,1,0)
  local a,b=K.Pack(m,K.Moods(m,{}),'living',false,false)
  e.nw[Life.A],e.nw[Life.B]=a+(Life.STATE_MARK or 0),b
 end
 local function emit(e,ev,bone,phase)
  net.Start(Life.NET) net.WriteUInt(1,5)
  Life.WriteEvent({ent=e,ev=ev,s=.65,bone=bone,phase=phase or 'awake',seed=12})
  net.Send(me) deliver(sent[#sent])
 end
 local function attach(e,id,asset,gen)
  comes(e,'npc',{instance=id,asset=asset or ASSET,generation=gen or 1})
 end
 return Life,actor,snap,emit,attach,delivered
end

function S.motion_cold_contact()
 local Life,actor,snap,emit,attach,hits=coldFixture()
 for i,order in ipairs({'contact','snapshot','registered','change','combined'}) do
  local e=actor()
  if order=='snapshot' then snap(e) end
  if order=='registered' or order=='change' then attach(e,i) end
  emit(e,'hit',5)
  if order=='contact' then check(not timer.Exists('MMDHL.LifeWatch'),'a pre-registration contact starts no timer') end
  pass(.12)
  if order=='change' then changes(e,{dancing=false}) end
  if order=='combined' then
   attach(e,i) pass(.08) changes(e,{hidden=false}) emit(e,'hit',6)
  end
  if order~='snapshot' then snap(e) end
  if order=='contact' or order=='snapshot' then attach(e,i) end
  pass(.25) changes(e,{dancing=false}) pass(.2)
  local seen=hits[i] or {}
  check(#seen==(order=='combined' and 2 or 1) and seen[1].bone==5,order..' lost or duplicated a contact')
  if order=='combined' then check(seen[2].bone==6,'second limb preserved in order') end
  goes(e)
 end
 local e=actor()
 emit(e,'hit',5,'going') emit(e,nil,nil,'awake') emit(e,'hit',9)
 snap(e) attach(e,6) pass(.15)
 check(hits[6] and #hits[6]==1 and hits[6][1].bone==9,'only the new hit survives a pending revival')
 goes(e)
 local nextOwner=actor()
 emit(nextOwner,'hit',3) emit(nextOwner,'hit',4)
 local notify=mmdhl.native.LifeEvent
 mmdhl.native.LifeEvent=function(...)
  local ok=notify(...)
  nextOwner.model='models/mmd/bbb111/other.mdl'
  return ok
 end
 snap(nextOwner) attach(nextOwner,7) pass(.18)
 check(hits[7] and #hits[7]==1 and hits[7][1].bone==3,'a rebinding callback cannot transfer remaining contacts')
 goes(nextOwner)
 check(not timer.Exists('MMDHL.LifeWatch'),'the last watcher retires')
end

function S.motion_cold_identity()
 local Life,actor,snap,emit,attach,hits=coldFixture()
 for id,reason in ipairs({'model','creation','zero_creation','generation','asset','seed','instance','same_instance_new_asset',
   'recycled','invalid','ordinary','gone','expired','same_deadline','off','hidden','group'}) do
  local e=actor()
  if reason=='ordinary' then e.model='models/ordinary.mdl' end
  if reason=='generation' then e.nw.MMDHLGeneration=7 end
  if reason=='zero_creation' then e.creation=0 end
  if reason=='asset' then e.nw.MMDHLAsset=ASSET end
  if reason=='seed' then snap(e,41) end
  if reason=='invalid' then e.valid=false end
  if reason=='instance' or reason=='same_instance_new_asset' or reason=='same_deadline' then attach(e,id) end
  if reason=='group' then setMotion('npcs',0) end
  emit(e,'hit',7) pass(.12)
  if reason=='model' or reason=='ordinary' then e.model='models/mmd/abc123/new.mdl'
  elseif reason=='creation' or reason=='zero_creation' then e.creation=e.creation+1
  elseif reason=='generation' then e.nw.MMDHLGeneration=8
  elseif reason=='asset' then e.nw.MMDHLAsset=OTHER
  elseif reason=='invalid' then e.valid=true
  elseif reason=='instance' then changes(e,{instance=id+100})
  elseif reason=='same_instance_new_asset' then changes(e,{asset=OTHER})
  elseif reason=='gone' then hook.Run('MMDHLCharacterGone',e,{kind='npc',instance=id})
  elseif reason=='expired' then pass(1)
  elseif reason=='same_deadline' then pass(.46) changes(e,{dancing=false}) pass(.51)
  elseif reason=='off' then setMotion('show',0) setMotion('show',1)
  elseif reason=='hidden' then Life.SetActive(false) Life.SetActive(true)
  elseif reason=='group' then setMotion('npcs',1)
  elseif reason=='recycled' then
   local old=e local index=e.index old.valid=false old.index=-index e=actor() e.index=index
  end
  snap(e)
  if not cast[e] then attach(e,id,reason=='asset' and OTHER or ASSET,reason=='generation' and 8 or 1) end
  pass(.16)
  local instance=reason=='instance' and id+100 or id
  check(not hits[instance],reason..' replayed a stale contact')
  emit(e,'hit',11)
  check(hits[instance] and #hits[instance]==1 and hits[instance][1].bone==11,reason..' rejected a fresh contact')
  goes(e)
 end
end

function S.motion_cold_limits()
 local Life,actor,snap,emit,attach,hits=coldFixture()
 local batch=Life.MOST_EVENTS
 local list={}
 for i=1,2*batch+5 do
  local e=actor() list[i]=e
  emit(e,'blink',1) emit(e,'hit',2)
 end
 check(not timer.Exists('MMDHL.LifeWatch'),'a burst cannot install a new watcher')
 for i,e in ipairs(list) do snap(e) attach(e,100+i) end
 pass(.15)
 local total=0
 for i,e in ipairs(list) do
  local seen=hits[100+i] or {}
  check(#seen==0 or #seen==1 and seen[1].ev=='hit','no idle blink is retained')
  total=total+#seen goes(e)
 end
 check(total==2*batch,'pre-registration bound '..total)
 local e=actor()
 for i=1,batch+3 do emit(e,'hit',i) end
 snap(e) attach(e,201) pass(.15)
 check(#(hits[201] or {})==batch,'first contact bound')
 goes(e)
end
