-- Additional scenes for hotloader_life_harness.lua. Build the same 18 joints
-- as the solver. Only the body transforms and supporting contacts are fake.
local function measured()
 mind_()
 mmdhl.anatomy=nil
 local A=dofile(folder..'/anatomy_model.lua')
 local rig=RIG(A)
 local plan=assert(A.Setup(rig))
 local st={plan=plan,bodies={}}
 for i=0,17 do
  local bone=rig.bones[i+1]
  local ph={q=plan.qn[i],pos=Vector(unpack(bone.position)),spin=Vector()}
  function ph:IsValid() return true end
  function ph:GetAngles() return Angle(A.QuatAngles(unpack(self.q))) end
  function ph:GetPos() return self.pos end
  function ph:GetAngleVelocity() return self.spin end
  function ph:IsMotionEnabled() return not self.fixed end
  function ph:IsAsleep() return self.settled end
  function ph:GetFrictionSnapshot() return self.contact and {{ContactPoint=self.pos,NormalForce=6}} or {} end
  st.bodies[i]=ph
 end
 local function rotate(first,last,q,pivot)
  for i=first,last do
   local ph=st.bodies[i]
   ph.q={A.QMul(q[1],q[2],q[3],q[4],unpack(ph.q))}
   local p=ph.pos-pivot
   ph.pos=pivot+Vector(A.QRot(q[1],q[2],q[3],q[4],p.x,p.y,p.z))
  end
 end
 local function flex(i,last,degrees)
  local j=plan.jointOf[i]
  local g=A.JointGradients(j,st.bodies[j.parent].q,st.bodies[i].q)[j.byId.flex.index]
  local x,y,z=A.Norm(unpack(g))
  rotate(i,last,{A.QAxis(x,y,z,math.rad(degrees))},st.bodies[i].pos)
 end
 flex(13,14,68)
 flex(5,7,42)
 flex(6,7,78)
 local l=plan.frame.L
 rotate(0,17,{A.QAxis(l[1],l[2],l[3],math.rad(90))},st.bodies[0].pos)
 return A,st
end

function S.expression_release()
 local A,st=measured()
 local from=B.Angles(A,st,true)
 local knee,arm,elbow,wrist=B.AT.kneeL,B.AT.armL,B.AT.elbowL,B.AT.wristL
 check(B.Lies(A,st)<-.9 and from.raised[3] and from[knee]>60,'bent shin above a prone body')
 check(not from.raised[4] and math.abs(from[B.AT.kneeR])<1,'other leg flat')
 -- The left hand is now braced, even though its shoulder remains free.
 st.bodies[7].contact=true
 from=B.Angles(A,st,true)
 local m=K.New(4701,3,0)
 m.prone=true
 local function release(snapshot)
  local b=B.New()
  local act={pose='releasepose',style='heel',left=true,rise=.8,fall=1.08}
  local l=L.Pose(b,0,act,function() return snapshot end,m)
  check(l and l.release[knee] and not l.release[B.AT.kneeR],'no demonstration lift on the flat leg')
  return b,l
 end
 local b,l=release(from)
 check(l.release[wrist].span<l.release[arm].span and l.release[arm].span<l.release[elbow].span,
  'supported chain loses its wrist then shoulder then elbow')
 B.Step(b,0)
 check(near(b.want[knee],from[knee]) and near(b.want[arm],from[arm]),'first frame matches the observed pose')
 local first=b.share[knee]
 B.Step(b,.22)
 check(b.share[knee]>.96*first and b.want[knee]<=from[knee],'briefly retained, never lifted')
 B.Step(b,1.17)
 check(b.share[knee]>0 and b.share[knee]<first and b.share[wrist]==0,'separate release times')
 check(not B.Step(b,2.02) and not b.releasing,'no lasting support')
 local function sample(rate)
  local b=release(from)
  for i=0,rate do B.Step(b,i/rate) end
  return b.share[knee],b.want[knee]
 end
 local share,angle=sample(30)
 for _,hz in ipairs({66,120}) do
  local nextShare,nextAngle=sample(hz)
  check(near(nextShare,share) and near(nextAngle,angle),'elapsed time, independent of tick count')
 end
 st.bodies[6].spin=Vector(250,0,0)
 local fast=B.Angles(A,st,true)
 check(fast.speed[6]>225,'relative speed observed')
 local _,moving=release(fast)
 check(not moving.release[elbow],'do not catch a fast moving joint')
 st.bodies[0].settled=true
 local sleeping=B.New()
 B.ReleasePose(sleeping,0,m,B.Angles(A,st,true),.4,'passive')
 check(not sleeping.on,'manual state alone does not wake a settled island')
 print(string.format('knee %.2f degrees, 1 s share %.4f, wrist/shoulder/elbow spans %.3f %.3f %.3f',
  from[knee],share,l.release[wrist].span,l.release[arm].span,l.release[elbow].span))
end

function S.expression_load()
 local A,st=measured()
 local m=K.New(107,2,0)
 local knee=B.AT.kneeL
 local b=B.New()
 local from=B.Angles(A,st,true)
 local function arm()
  return B.ReleasePose(b,0,m,from,1,'passive')
 end
 local l=arm()
 check(l and l.angles.kneeL==from[knee],'passive keeps the current angle')
 local j=st.plan.jointOf[13]
 local index=j.byId.flex.index
 local function moment(at,off,frozen)
  B.Step(b,at)
  j.angle[index]=from[knee]-off
  A.Moments(st.plan)
  local before=j.moment[index]
  B.Moments(st.plan,b,frozen)
  return j.moment[index]-before
 end
 check(near(moment(0,0),0),'no impulse on handoff')
 local small=moment(.1,4)
 check(small>0 and small<36,'limited resistance to a small displacement')
 check(near(moment(.14,36),0) and near(moment(.17,4),0),'a yield cannot store a return impulse')
 arm()
 check(near(moment(.06,5,{[14]=true}),0),'a frozen ankle retires the whole chain immediately')
 check(near(moment(.12,5,{}),0) and b.share[knee]==0,'thaw cannot replay a stale request')
 arm() b.pinned={[3]=true}
 check(near(moment(.1,3),0),'load owns the pinned knee')
 b.pinned=nil
 check(near(moment(.15,4),0),'unloading cannot revive the old goal')
 st.bodies[14].fixed=true
 local frozen=B.Angles(A,st,true)
 check(not B.ReleasePose(b,.18,m,frozen,.6,'faint').release[knee],'fixed ankle never undertakes a request')
 st.bodies[14].fixed=false
 local nextPose=B.Angles(A,st,true) nextPose[knee]=39
 local new=B.ReleasePose(b,.25,m,nextPose,.4,'sleep')
 B.Step(b,.25)
 check(near(b.want[knee],39) and new.release[knee].effort<.40,'interruption starts at the new angle')
 check(not B.Step(b,.75),'finite release')
end

-- A single free shin with a fixed thigh. The test supplies gravity, inertia
-- and an inelastic stop. Life supplies its actual bounded moments and slopes.
-- No animation curve can decide where a real foot will land.
function S.expression_gravity()
 mind_()
 local knee=B.AT.kneeL
 local function trial(hz,stop,weight)
  local m,b=K.New(450,2,0),B.New()
  local from={[knee]=68,raised={[3]=true}}
  local layer=B.ReleasePose(b,0,m,from,2,'release',{left=true,style='heel'})
  local joint={byId={flex={index=1}},moment={},slope={},angle={}}
  local plan={jointOf={[13]=joint}}
  local dt,inertia=1/hz,.23
  local degrees,speed,contact=68,0
  for tick=1,4*hz do
   local t=tick*dt
   joint.moment[1],joint.slope[1],joint.angle[1]=0,0,degrees
   if B.Step(b,t) then B.Moments(plan,b) end
   local stiffness=-math.deg(joint.slope[1])
   local damping=.56+1.2*math.sqrt(inertia*stiffness)
   local load=7*weight*math.cos(math.rad(degrees))
   speed=(speed+dt*(joint.moment[1]-load)/inertia)/(1+dt*(damping+dt*stiffness)/inertia)
   degrees=degrees+math.deg(speed)*dt
   if degrees<=stop then contact=contact or t degrees,speed=stop,0 end
   if tick==math.floor(hz*.25) then check(degrees>61,'premature collapse') end
   if contact then check(degrees==stop,'motor lifted the calf off a new support') end
   check(math.abs(joint.moment[1])<=36 and degrees<=68,'bounded release')
  end
  check(contact and degrees==stop and not b.on,'the leg must rest at the actual stop')
  return contact,layer.release[knee].span
 end
 local baseline=trial(66,0,1)
 for _,hz in ipairs({30,66,120}) do
  local floor=trial(hz,0,1)
  local crate=trial(hz,31,1)
  local weighted,deadline=trial(hz,0,1.8)
  check(math.abs(floor-baseline)<.04 and crate<floor and weighted<floor and weighted<deadline,
   'the support, load and elapsed time govern the endpoint')
  print(string.format('%d Hz, floor %.3f s, prop %.3f s, loaded %.3f s',hz,floor,crate,weighted))
 end
end

function S.expression_memory()
 mind_()
 local m=K.New(85,1,0)
 local p={stuck={}}
 local last
 for i=1,32 do
  local left=L.Side(m,p,i,'reachout')
  check(left~=nil and left~=last,'an equivalent hand is available')
  last=left
 end
 m.f={pinned={[1]=true}}
 check(L.Side(m,p,34,'reachout',true)==false,'the other hand is free')
 m.posture={child=10,discomfort=.8}
 check(L.Side(m,p,35,'reachout')==nil,'pressure plus measured discomfort rules both hands out')
 m.posture.recovering=true
 check(L.Side(m,p,36,'reachout')==false,'relief restores eligibility')
 local act={pose='reachout',left=false,at=36,tag='dying'}
 check(L.Allowed(m,act,36.1) and not L.Allowed(m,act,38),'an expired reach is discarded')
 for _,key in ipairs({'manualSleep','manualPassive','terminal'}) do
  m[key]=true
  check(not L.Allowed(m,act,36.1),'a superseded gesture cannot play')
  check(L.Allowed(m,{hands={'auto','auto'},tag='dying'},36.1),'a release is still allowed')
  m[key]=nil
 end
 p.stuck.armR=39
 check(L.Side(m,p,38,'grasp')==nil and L.Side(m,p,40,'grasp')==false,'an obstructed arm waits')
end

function S.expression_grip()
 local A,st=measured()
 B.Angles(A,st)
 local plan=st.plan
 local targets={}
 for _,ch in ipairs(B.CHANNELS) do targets[ch[1]]=21 end
 for i=0,17 do
  local b=B.New()
  B.Play(b,0,'mixed',{angles=targets,rise=.02,hold=4,fall=.3})
  B.Head(b,31,5,7,.8)
  B.Step(b,.2)
  local group=B.Chain(i)
  local function inspect()
   local free=0
   for c,ch in ipairs(B.CHANNELS) do
    if B.Chain(ch[2])==group then
     check(b.share[c]==0 and b.want[c]==0,'a held body still has a target on '..ch[1])
    elseif b.share[c]>.1 then free=free+1 end
   end
   check(free>10,'a grip suppressed unrelated joints')
  end
  B.Grip(b,i) inspect() -- also invalidates a previously cached motor
  B.Play(b,.25,'tuck') B.Play(b,.3,'pull')
  B.Step(b,.65) inspect()
  A.Moments(plan)
  local moments,slopes={},{}
  for c,ch in ipairs(B.CHANNELS) do
   local j=plan.jointOf[ch[2]]
   local n=j.byId[ch[3]].index
   moments[c],slopes[c]=j.moment[n],j.slope[n]
  end
  B.Moments(plan,b)
  for c,ch in ipairs(B.CHANNELS) do
   if B.Chain(ch[2])==group then
    local j=plan.jointOf[ch[2]]
    local n=j.byId[ch[3]].index
    check(j.moment[n]==moments[c] and j.slope[n]==slopes[c],'passive resistance changed on '..ch[1])
   end
  end
  -- A renewed request can arrive between the last sample and the drop.
  B.Play(b,.66,'mixed',{angles=targets,rise=.02,hold=4,fall=.3})
  B.Grip(b,nil) B.Step(b,.70) inspect()
  check(#b.layers==1 and b.layers[1].name=='mixed','stale carry requests after release')
  B.Play(b,.75,'new',{angles=targets,rise=.02,hold=1,fall=.3})
  B.Step(b,.82)
  for c,ch in ipairs(B.CHANNELS) do check(b.share[c]>.1,'permanent mask on '..ch[1]) end
 end
end

function S.expression_pending()
 mind_()
 local m=K.New(832,2,0)
 m.state='asleep'
 local b=B.New()
 mmdhl.anatomy={active=false,Tracked=function() return {} end}
 B.ReleasePose(b,0,m,nil,.4,'sleep')
 check(not b.on and not b.deferred,'no waiting motor with the joints disabled')
 mmdhl.anatomy.active=true
 B.ReleasePose(b,.2,m,nil,.4,'sleep')
 check(b.on and b.deferred,'a tracker has a bounded chance to arrive')
 B.Expire(b,.62,m)
 check(not b.on and not b.deferred,'untracked handoff expired')
 B.ReleasePose(b,1,m,nil,.4,'passive')
 B.Expire(b,1.1,m,true)
 check(not b.on and not b.deferred,'wake discarded the old request')
 B.ReleasePose(b,2,m,nil,.4,'faint')
 local stamp=B.ResolvedPose
 B.ResolvedPose=function() return {[B.AT.kneeL]=65} end
 B.Deferred(b,2.22,m,{})
 B.ResolvedPose=stamp
 check(b.releasing and near(b.releasing.hold,.18),'late acquisition restarted the release')
 B.Expire(b,2.42,m)
 check(not b.on and not b.releasing,'a vanished callback cannot reserve the motor')
end

function S.expression_individual()
 mind_()
 local ratings={}
 for i=1,#K.TEMPERS do
  local m=K.New(411,i,0)
  local before=m.rng
  L.Traits(i,m.seed,m)
  local out={sad=.5,shy=.3,curious=.5,awake=1,strain=.1,joy=.1}
  m.posture={pain=.4,discomfort=.9}
  L.Expression(m,out)
  check(out.strain>.3 and out.joy<.03 and m.rng==before,'sore expression never draws gameplay dice')
  local alternate=L.Traits(i,m.seed+13,{})
  check(not near(m.emphasis,alternate.emphasis,1e-6),'seeded individuality')
  ratings[K.TEMPERS[i].id]={tempo=L.Slow(m,.2),feeling=out.sad,attention=m.engagement}
 end
 check(ratings.sleepy.tempo>ratings.cheerful.tempo and ratings.shy.feeling>ratings.cool.feeling and
  ratings.shy.attention<ratings.gentle.attention,'temperaments affect distinct choices')
 local function run(silent)
  local m=K.New(1173,3,0)
  local original=K.VoiceRate
  K.VoiceRate=function() return silent and 0 or 1 end
  local series={}
  for i=1,20 do
   if not silent then
    L.CueSeed(m,'voice')
    L.Says(m,{t2=0,t3=200,part='chest'},i*6)
   end
   series[i]=L.CueSeed(m,'hit')
   K.Moods(m)
  end
  K.VoiceRate=original
  return table.concat(series,','),m.rng
 end
 local seed,rng=run(false)
 local muted,same=run(true)
 check(seed==muted and rng==same,'audio and diagnostics cannot choose the next hit')
end

function S.expression_quiet()
 mind_()
 local m=K.New(3921,2,0)
 K.Die(m,0,.4,0,{out=0,twitch=1})
 L.Step(m,0)
 check(K.Due(m,0).ev=='death' and not K.Due(m,0),'one zero-length boundary')
 local p=m.plan
 p.count,p.done,p.next,p.firstAt,p.ends,p.stiff=3,0,2,2,40,nil
 L.Nerves(m,6,false)
 check(not K.Due(m,6),'the missed movement is not played at the next observation')
 L.Nerves(m,41,false)
 check(p.stage=='still' and not L.Nerves(m,500,false),'the plan runs down and stays down')
 local b=B.New()
 local act={ev='hit',pose='jerk',part='chest',lateral=.7,s=.75}
 L.Pose(b,501,act,function() return {} end,m)
 B.Step(b,501.02)
 check(b.want[B.AT.chest]>0 and b.want[B.AT.elbowL]==0,'the struck area leads')
 B.Step(b,501.1)
 check(b.want[B.AT.elbowL]>0,'a connected joint follows')
 check(not B.Step(b,503) and p.stage=='still' and #m.queue==0,'the contact cannot restart an old plan')
end
