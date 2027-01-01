-- Deterministic fixtures for Life and Dynamic Active Ragdoll water ownership.
local scenario,folder=arg[1],arg[2]
local cases={}
function math.Clamp(v,lo,hi) return math.max(lo,math.min(hi,v)) end
function IsValid(x) return type(x)=='table' and not x.removed end
mmdhl={life={cast={}}}
local Life=mmdhl.life
local function loadFile(name) return dofile(folder..'/'..name..'.lua') end
local K=loadFile('life_model')
loadFile('life_body')
loadFile('life_last')
local D=loadFile('life_drown')
local H=loadFile('life_water')
local amount=100
function Life.Number(k) assert(k=='float') return amount end
local function near(x,y,eps) assert(math.abs(x-y)<=(eps or 1e-6),x..' ~= '..y) end
local function part(kg,volume,ratio)
 local p={kg=kg,volume=volume,ratio=ratio,writes=0}
 function p:GetMass() return self.kg end
 function p:GetVolume() return self.volume end
 function p:GetBuoyancyRatio() return self.ratio end
 function p:SetBuoyancyRatio(v) assert(v>=0 and v<math.huge) self.ratio=v self.writes=self.writes+1 end
 return p
end
local function body(scale)
 local e={}
 function e:GetPhysicsObjectCount() return 18 end
 function e:GetPhysicsObjectNum(i) return self[i] end
 for i=0,17 do e[i]=part(i<3 and 11 or 2,(i<3 and 300 or 50)*scale^3,1) end
 Life.cast[e]={m=K.New(47,1,0)}
 return e
end
-- A reference box per body part. Source resolves actual submerged volumes,
-- centres of buoyancy and drag in game. This toy drop checks the sign and
-- scaling of the part coefficients without pretending to model that solver.
function cases.float()
 local function fall(scale,dt,setting,speed,weight)
  local e=body(scale)
  amount=setting
  local mass=Life.Float(e)
  local displaced=0
  for i=0,17 do displaced=displaced+e[i].volume*H.KG_PER_CUBE*e[i].ratio end
  local z,v,lowest=4*scale,speed,0
  for _=1,math.floor(18/dt) do
   local f=math.Clamp(.5-z/(10*scale),0,1)
   local g=600*(displaced*f/(mass+weight)-1)
   v=(v+dt*g)*math.exp(-dt*f*3)
   z=z+dt*v lowest=math.min(z,lowest)
  end
  return z,v,lowest,displaced/mass
 end
 for _,scale in ipairs({.64,1,1.45}) do
  for _,step in ipairs({1/30,1/66,1/120}) do
   local z,v,low,r=fall(scale,step,100,0,0)
   assert(r>1 and r<1.2 and z<0 and z>=-5*scale and math.abs(v)<.01 and low>-80)
   local a,b,c=fall(scale,step,100,-130,0)
   near(z,a,.05) assert(math.abs(b)<.01 and c<low)
   assert(fall(scale,step,50,0,0)<-500 and fall(scale,step,200,0,0)>z)
   assert(fall(scale,step,100,0,40)<-500)
  end
 end
end
function cases.ownership()
 local e=body(1)
 e[0].ratio=0 e[1].ratio=.723
 e[3].ratio=0/0 e[4].ratio=nil e[5].GetBuoyancyRatio=nil
 e[7].volume=nil e[7].ratio=.8 e[10].volume=0
 e[11].ratio=8
 Life.Float(e)
 assert(e[0].ratio>0 and e[11].ratio~=8)
 near(e[7].ratio,.8*Life.LIFTS[7])
 local chest=e[2].ratio
 Life.Float(e)
 assert(e[0].writes==1 and e[3].writes==0 and e[4].writes==0 and e[5].writes==0)
 near(e[2].ratio,chest)
 local host={host=true,id=1,sync=true}
 Life.Float(e,true,host)
 near(e[2].ratio/chest,9.81/(.0254*600))
 host.supported=true Life.Float(e,true,host) near(e[2].ratio,chest)
 e[2].kg=e[2].kg*1.2 Life.Float(e) near(e[2].ratio,chest*1.2)
 e[2].volume=e[2].volume*1.2 Life.Float(e) near(e[2].ratio,chest)
 e[6]=part(2,100,.22)
 amount=0 Life.Float(e) assert(e[2].ratio==0 and e[6].ratio==0)
 amount=175 Life.Float(e) near(e[2].ratio,chest*1.75)
 e[8].ratio=.6 -- a later edit belongs to its author
 Life.Float(e,false)
 assert(e.MMDHLLifeFloat==nil and e[0].ratio==0 and e[1].ratio==.723 and e[11].ratio==8)
 near(e[6].ratio,.22) near(e[8].ratio,.6)
 Life.Float(e,false)
end
local function bounded(m)
 local l=m.lungs
 if m.air then assert(m.air>=0 and m.air<=1,'breathable reserve') end
 if m.swim then assert(m.swim.reserve>=0 and m.swim.reserve<=1,'work range') end
 if l then
  assert(l.v>=0 and l.v<=l.full and l.full<=1,'displaceable gas')
  assert(l.water>=0 and l.water+l.v<=1+1e-7,'capacity')
  assert(l.compression>=0 and l.compression<=1,'compression')
 end
end
local function fixture(seed)
 local m=K.New(seed or 20,1,0)
 local t=0
 local function advance(seconds,f,step)
  step=step or .05
  local endAt=t+seconds
  while t+1e-8<endAt do
   local dt=math.min(step,endAt-t)
   t=t+dt m.f=f
   D.Step(m,t,dt,f)
   bounded(m)
  end
  return t
 end
 return m,advance
end

function cases.chest()
 for _,step in ipairs({.01,.055,.25}) do
  local m,run=fixture()
  local started=run(.25,{mouth=true,back=0},step)
  local first,base=D.Pressed(m,started,'press','chest',.8,5)
  assert(first>0)
  near(D.Pressed(m,started,'press','chest',.8,5),0)
  near(D.Pressed(m,started,'hit','armL',1,6),0)
  near(D.Lungs(m,started),base-first)
  local second=D.Pressed(m,started,'press','belly',.8,7)
  assert(second>0 and second<first)
  local spent=m.lungs.v
  run(2,{mouth=true,compression=1,back=0},step)
  assert(m.lungs.compression>.99 and m.lungs.v<=spent)
  local before=m.lungs.v
  run(1.5,{mouth=true,compression=0,back=0},step)
  assert(m.lungs.compression<.1 and m.lungs.v<=before,'recoil created submerged gas')
  local air=m.air
  run(.1,{mouth=false,supported=true},step)
  near(m.air,air)
  run(2,{mouth=false,supported=true},step)
  assert(m.air>air and m.lungs.v>before,'clear airway')
  local last=m.lungs.v
  run(10,{compression=.85,supported=true},step)
  assert(m.lungs.v<last and m.lungs.compression>.84)
  local n=#m.queue
  run(10,{compression=.85,supported=true},step)
  assert(n==#m.queue,'pressure is not a repeated hit')
  run(12,{compression=0,supported=true},step)
  assert(m.lungs.v>.94)
  local volume=m.lungs.v
  D.Step(m,93,0,{mouth=true})
  near(m.lungs.v,volume)
 end
 local m,run=fixture()
 local endAt=run(80,{mouth=true,back=0},.2)
 near(m.lungs.full,0)
 near(D.Pressed(m,endAt,'hit','chest',1),0)
 run(30,{mouth=false,supported=true})
 assert(m.lungs.v>.9 and m.air==1 and m.lungs.water==0)
end

function cases.exposure()
 for _,step in ipairs({.015,.07,.2}) do
  local m,run=fixture()
  local wet={mouth=true,back=0,hold=6}
  run(.1,{mouth=false,water=2},step)
  assert(m.water==nil,'torso only')
  run(.15,wet,step)
  assert(m.water and m.lungs.water==0 and m.air>.8)
  local air=m.air
  for i=1,5 do
   run(.15,{mouth=false},step)
   assert(m.state=='under' and m.lungs.covered)
   run(.2,wet,step)
   assert(m.air<air) air=m.air
  end
  run(10,wet,step)
  assert(m.state=='out' and m.lungs.water>.2)
  run(10,{mouth=false,held=true,supported=false},step)
  assert(m.state=='out' and not m.water.coughs)
  assert(not K.Happen(m,25,'pump',1,{}))
  run(6,{mouth=false,supported=false},step)
  assert(m.state=='out' and not m.water.coughs,'a wall is not a bank')
  local t=run(.6,{mouth=false,supported=true},step)
  for i=1,3 do
   assert(K.Happen(m,t,'pump',1,{}))
   t=run(.3,{mouth=false,supported=true},step)
  end
  run(1,{mouth=false,supported=true},step)
  assert(m.water.coughs and m.water.assisted)
  local carriedWater,available=m.lungs.water,m.air
  run(.5,wet,step)
  assert(not m.water.coughs and not m.water.assisted and m.air<available and m.lungs.water>=carriedWater)
  for _,a in ipairs(m.queue) do assert(a.tag~='back','old recovery') end
  run(38,{mouth=false,supported=true},step)
  assert(m.state=='awake' and not m.water and m.air==1 and m.lungs.water==0)
 end
 local f={mouth=true,hold=5,back=4}
 local m,run=fixture()
 run(24,f,24)
 assert(m.state=='under' and m.air>.9,'a previously dry update gap was charged as exposure')
 m,run=fixture()
 run(.2,f) run(100,f,100)
 assert(m.state=='dead' and D.Stage(m)=='gone','elapsed exposure gap')
 m,run=fixture()
 run(120,{mouth=true,drown=false},.4)
 assert(not m.water and m.state=='awake' and m.lungs.covered)
end

function cases.states()
 for _,flag in ipairs({'manualSleep','manualPassive','terminal','faint'}) do
  local m,run=fixture()
  m[flag]=true
  m.state=({manualSleep='asleep',manualPassive='going',terminal='dead',faint='out'})[flag]
  local state=m.state
  run(20,{mouth=true,back=0,hold=5,treads=true})
  assert(m.state==state and D.Power(m,0,8,'struggle',1)==0)
  if flag=='manualSleep' then
   assert(m.water.gone)
   run(34,{mouth=false,supported=true})
   assert(m.state=='asleep' and not m.water and m.manualSleep)
  end
 end
 local m,run=fixture()
 m.state='asleep' m.manualSleep=true
 local submerged={mouth=true,back=0,hold=15}
 local t=run(.8,submerged)
 local w,air=m.water,m.air
 m.manualSleep=nil
 K.Happen(m,t,'wake',.5)
 run(.2,submerged)
 assert(D.Stage(m)=='hold' and m.water==w and m.air<air,'explicit wake while submerged')
 m,run=fixture()
 m.state='asleep' m.manualSleep=true
 run(16,{mouth=true,back=4,hold=5})
 assert(m.state=='dead','sleep does not block genuine mortality')
 m,run=fixture()
 local f={mouth=true,hold=5,back=4,linked=true}
 run(16,f)
 assert(m.state=='out' and m.water.fatal)
 local deaths=0
 local npc={Health=function() return 40 end,GetPos=function() return 3 end,TakeDamageInfo=function() deaths=deaths+1 end}
 mmdhl.active={LinkedNPC=function() return npc end}
 local function noop() end
 game={GetWorld=noop}
 function DamageInfo() return {SetDamage=noop,SetDamageType=noop,SetAttacker=noop,SetInflictor=noop,SetDamagePosition=noop} end
 local p={m=m,ent={}}
 H.Fatal(p) run(10,f) H.Fatal(p)
 assert(deaths==1 and m.state=='out','a veto is final')
 run(24,{mouth=false,supported=true})
 assert(m.state=='awake')
end

function cases.handoff()
 local old=K.New(3,1,0)
 old.state='out' old.water={gone=.08}
 D.Step(old,.3,.3,{mouth=true,back=0})
 assert(old.water.gone==.08 and old.air==0 and old.lungs.v==0,'prior episode gained air')
 local m,run=fixture()
 local t=run(4.2,{mouth=true,treads=true,hold=5,back=0})
 assert(m.swim.reserve<1 and m.air<1 and m.water)
 local saved=D.Save(m,t)
 local b=K.New(9,1,130)
 D.Restore(b,saved,130)
 near(b.swim.reserve,m.swim.reserve) near(b.air,m.air) near(b.lungs.water,m.lungs.water) near(b.lungs.v,m.lungs.v)
 D.Step(b,130.05,.05,{mouth=true,treads=true,hold=5,back=0})
 assert(b.air<=m.air and b.swim.reserve<=m.swim.reserve)
 local endAt=run(9,{mouth=true,hold=5,back=0})
 D.Restore(b,D.Save(m,endAt),160)
 near(160-b.water.gone,endAt-m.water.gone)
 assert(b.state=='out' and #b.queue==0)
 D.Restore(b,{reserve=0/0,water=-9,air=32,v='bad',compression=1e9,gone=4},161)
 bounded(b)
 -- A swimmer saved before she had lungs of her own comes back with a resting chest, not an empty one.
 local fresh=K.New(9,1,162)
 fresh.swim={at=162,reserve=.4}
 local save=D.Save(fresh,162)
 assert(save.v==nil and save.reserve==.4)
 D.Restore(b,save,163)
 near(b.lungs.v,1) near(b.swim.reserve,.4) assert(b.air==1 and not b.water)
 D.Restore(b,{air=0,hold=15,gone=4},164)
 near(b.lungs.v,0) assert(b.water.gone==160 and b.state=='out','somebody who drowned has no air')
end
local V={} V.__index=V
function Vector(x,y,z) return setmetatable({x=x or 0,y=y or 0,z=z or 0},V) end
function V:SetUnpacked(x,y,z) self.x,self.y,self.z=x,y,z end
function V:Dot(o) return self.x*o.x+self.y*o.y+self.z*o.z end
function V:LengthSqr() return self:Dot(self) end
V.__add=function(a,b) return Vector(a.x+b.x,a.y+b.y,a.z+b.z) end
V.__sub=function(a,b) return Vector(a.x-b.x,a.y-b.y,a.z-b.z) end
V.__mul=function(a,b) return Vector(a.x*b,a.y*b,a.z*b) end
Angle=Vector
vector_up=Vector(0,0,1)
local tick,surface,normal,platform
SERVER=true CONTENTS_WATER=32 CONTENTS_SLIME=16 MASK_SOLID=1
engine={TickInterval=function() return tick end}
util={PointContents=function(pos) return pos.z<surface and 32 or 0 end}
function util.TraceLine(t)
 if t.mask==48 then return {Hit=true,HitPos=Vector(t.start.x,t.start.y,surface)} end
 return {Hit=normal~=nil,HitPos=t.endpos,HitNormal=normal,Entity=platform}
end
local function fixtureBody()
 local e=body(1)
 for i=0,17 do
  local ph=e[i]
  ph.pos=Vector(i*4,0,-12) ph.vel=Vector() ph.push=Vector()
  function ph:GetPos() return self.pos end
  function ph:GetVelocity() return self.vel end
  function ph:IsMotionEnabled() return not self.frozen end
  function ph:ApplyForceCenter(force) self.push=self.push+force end
 end
 local p=Life.cast[e]
 p.ent=e p.facts={supported=false}
 surface=0
 return e,p,p.m
end
function cases.pose()
 local e,p,m=fixtureBody()
 local st={id=12,host=false}
 mmdhl.active={Driven=function() return {[e]=st} end}
 assert(H.Placed(e))
 Life.Float(e)
 assert(not e.MMDHLLifeFloat,'placed actor received a physical override')
 local pins={[2]=true}
 p.pins=18 p.facts.pinned=pins
 H.Facts(p,0)
 assert(not p.facts.blocked and p.facts.pinned==pins)
 st.host=true p.pins=1
 H.Facts(p,0)
 assert(p.facts.blocked and p.facts.pinned==pins,'lost the per-limb map')
 m.f=p.facts
 assert(not m.f.pinned[1] and m.f.pinned[2])
 if Life.body.Free then assert(Life.body.Free(m,1) and not Life.body.Free(m,2)) end
 p.facts={pinned={}} p.pins=0
 H.Facts(p,0)
 assert(not p.facts.pinned and not p.facts.blocked,'empty load prevented recovery')
 local x,run=fixture()
 local wet={mouth=true,hold=5,back=5,treads=true}
 local t=run(7,wet)
 assert(x.state=='out' and x.water.gone)
 local elapsed=t-x.water.gone
 local air,gas,q=x.air,x.lungs.v,x.swim.reserve
 D.Pause(x,t)
 D.Pause(x,t+60)
 near(t+60-x.water.gone,elapsed)
 near(x.air,air) near(x.lungs.v,gas) near(x.swim.reserve,q)
 D.Step(x,t+60.1,60.1,wet)
 near(t+60.1-x.water.gone,elapsed+.1)
 assert(x.state=='out','charged frozen time on release')
 D.Step(x,t+66,5.9,wet)
 assert(x.state=='dead','release canceled genuine exposure')
end
function cases.readonly()
 local e,p=fixtureBody()
 tick=1/66
 local active
 hook={Add=function(_,_,f) active=f end,Remove=function() active=nil end}
 physenv={GetGravity=function() return Vector(0,0,-600) end}
 for i=0,17 do
  local ph=e[i]
  ph.GetBuoyancyRatio=nil
  function ph:LocalToWorld() return self.pos end
  function ph:GetMassCenter() return Vector() end
  function ph:IsAsleep() return self.sleeping end
 end
 p.surface=surface
 Life.Float(e) assert(not active,'never start at rest')
 for i=0,17 do e[i].vel.z=-35 end
 Life.Float(e)
 assert(active,'descent started a correction')
 active()
 local correction=e.MMDHLLifeFloat.correction
 assert(correction>0 and correction<=.72*600/66)
 for i=0,17 do
  assert(e[i].writes==0,'read-only ratio')
  near(e[i].push.z,e[i].kg*correction)
  e[i].vel.z=33
 end
 active() near(e.MMDHLLifeFloat.correction,0)
 for i=0,17 do e[i].pos.z=30 end
 active() assert(not active,'dry exit')
 for i=0,17 do e[i].pos.z=-12 e[i].vel.z=-25 end
 Life.Float(e)
 assert(active)
 amount=0 Life.Float(e) assert(not active,'zero disables correction')
 amount=100 Life.Float(e)
 for i=0,17 do e[i].sleeping=true end
 active() assert(not active,'physics sleep')
 Life.Float(e,false) assert(not e.MMDHLLifeFloat)
end
function cases.support()
 local e,p=fixtureBody()
 normal=Vector(0,0,-1) assert(not H.Support(e,nil,0),'underside')
 normal=Vector(1,0,0) assert(not H.Support(e,nil,0),'vertical lip')
 normal=Vector(0,.3,.95) assert(H.Support(e,nil,0),'bank')
 local function no() return false end
 platform={IsPlayer=no,IsNPC=no,IsRagdoll=no,GetPhysicsObject=no,GetVelocity=function() return Vector(92,0,0) end}
 assert(not H.Support(e,nil,0),'slipping')
 e[14].vel=Vector(92,0,0)
 assert(H.Support(e,nil,0),'moving with support')
 e[14].frozen=true assert(not H.Support(e,nil,0),'frozen limb')
 platform.GetVelocity=function() return Vector(0,0,160) end
 e[14].frozen=false e[14].vel=platform:GetVelocity()
 p.facts.speed=160 p.facts.lifted=true p.wetSince=0
 H.Facts(p,0)
 assert(p.facts.supported and p.facts.supportSpeed==0,'elevator speed relative to support')
 local m,run=fixture()
 run(20,{mouth=true,back=0,hold=5})
 run(18,p.facts)
 assert(m.state=='awake','resting on a moving platform')
 local front=Vector(1,0,0)
 assert(H.Airway(p,Vector(0,0,2),front))
 D.Cover(p.m,0,true)
 assert(H.Airway(p,Vector(0,0,2.43),front))
 assert(not H.Airway(p,Vector(0,0,2.8),front))
 function e:IsRagdoll() return true end
 function e:LookupAttachment(which) return which=='mouth' and 2 or 1 end
 function e:GetAttachment() return {Pos=Vector(13,0,-1)} end
 function e:WorldToLocal(a) return a end
 local ph=e[3]
 function ph:WorldToLocal(a) return a-self.pos end
 function ph:LocalToWorld(a) return a+self.pos end
 function V:DistToSqr(other) return (self-other):LengthSqr() end
 assert(H.Airway(p,Vector(0,0,8),front),'mouth attachment takes priority')
 ph.pos.z=0
 assert(not H.Airway(p,Vector(0,0,1),front),'mouth follows the moving head')
end
function cases.motors()
 for _,rate in ipairs({33,66,100}) do
  tick=1/rate
  local e,p,m=fixtureBody()
  local calls={push=0,velocity=0}
  local N={}
  function N.Push() calls.push=calls.push+1 end
  function N.Velocity() calls.velocity=calls.velocity+1 end
  function N.Send(id,cmd)
   local key,on=cmd:match('^(%w+) start=(%w+)')
   if key then calls[key]=on=='true' end
  end
  mmdhl.active={server={N=N,setting=function() return 1 end}}
  local W=loadFile('active_world')
  local function host()
   return {id=1,ent=e,bodies=e,host=true,phase='react',swim={surface=0,look=1e9,to=Vector(500,0,0)}}
  end
  local st=host()
  W.Swim(st,0)
  assert(st.swim.lift>0 and st.swim.right>0 and st.swim.steer>0)
  assert(calls.pedalLegs and calls.armsWindmill and not calls.buoyancy)
  local q=m.swim
  local s={power=1,phase=0,mass=65,over=4,shore=Vector(1,0,0),z=0}
  local cutoff,stopped
  for i=1,rate*140 do
   local t=i*tick
   local old=q.reserve
   if i==16*rate then st=host() end
   st.held=t>=19 and t<21
   if t>=24 and t<40 then
    D.Exert(m,t,true,false,true,true,false)
    s.power=D.Power(m,0,nil,'hold',0)
    H.Stroke(p,s,t,tick,600)
    assert(s.lift>0 and s.steer>0,'plain path')
   else
    W.Swim(st,t)
    if st.held then
     assert(st.swim.power==0 and st.swim.lift==0 and st.swim.right==0 and st.swim.steer==0)
    end
   end
   assert(q==m.swim and q.reserve<=old,'handoff or grip refilled reserve')
   local once=q.reserve
   D.Work(q,t,q.work,false)
   near(q.reserve,once)
   if q.empty then
    cutoff=cutoff or t
    stopped=stopped or calls.velocity+calls.push
    assert(st.swim.power==0 and st.swim.lift==0 and st.swim.right==0 and st.swim.steer==0 and st.swim.cadence==0)
    assert(not calls.pedalLegs and not calls.armsWindmill and calls.velocity+calls.push==stopped)
   end
  end
  assert(cutoff>60 and cutoff<95,'finite interval')
  local prior=e[2].push
  H.Stroke(p,s,141,tick,600)
  assert(e[2].push==prior and s.lift==0 and s.steer==0,'stale plain command')
  D.Exert(m,150,false,true)
  D.Exert(m,151,false,true)
  near(q.reserve,0)
  D.Exert(m,155,false,true)
  assert(q.reserve>0 and D.Power(m,0,10)==0,'no rapid restart')
  D.Exert(m,166,false,true)
  assert(D.Power(m,0,10)>0 and q.reserve<1)
  D.Exert(m,190,false,true)
  near(q.reserve,1)
  q.retired=true q.reserve=0 m.swim=nil
  st=host() W.Swim(st,191)
  assert(m.swim~=q and m.swim.reserve==1,'revival restored a retired controller')
  print('tread rate',rate,'cutoff',cutoff)
 end
end
function cases.airbits()
 local e,p,m=fixtureBody()
 local written={}
 function e:SetNW2Int(key,value) assert(key==Life.AIR) written[#written+1]=value end
 Life.AIR='MMDHLLifeAir'
 H.Publish(p,true) assert(#written==0)
 m.lungs={compression=.4,covered=true}
 H.Publish(p,true) assert(written[1]==22)
 m.water={gone=0}
 H.Publish(p,true) H.Publish(p,true)
 assert(#written==2 and written[2]==54,'one additional rescue bit')
 m.lungs.covered=false m.water.coughs=.5
 H.Publish(p,true)
 assert(written[3]==38,'a clear mouth alone does not release a rescue')
 m.water=nil H.Publish(p,true)
 assert(written[4]==6,'pressure survives the end of rescue')
 m.water={gone=1} m.lungs=nil H.Publish(p,true)
 assert(written[5]==32,'earlier record with no chest sample')
 H.Publish(p,false) assert(written[6]==0)
end

-- Engine physics userdata reject even equality with an invalidated peer.
function cases.stale()
 local e,p=fixtureBody()
 local mt={__eq=function(a,b)
  assert(not a.removed and not b.removed,'consulted a disposed physics object')
  return rawequal(a,b)
 end}
 local function head(x)
  local h=setmetatable(part(4,70,.52),mt)
  h.pos=Vector(x,0,-5)
  function h:GetPos() return self.pos end
  function h:WorldToLocal(at) return at-self.pos end
  function h:LocalToWorld(at) return self.pos+at end
  return h
 end
 function e:IsRagdoll() return true end
 function e:LookupAttachment(which) return which=='mouth' and 2 or 1 end
 function e:GetAttachment() return {Pos=self[3].pos+Vector(0,0,self.offset)} end
 function V:DistToSqr(other) return (self-other):LengthSqr() end
 local eyes,face=Vector(0,0,6),Vector(1,0,0)
 for i=1,4 do
  if e[3] then e[3].removed=true end
  e[3]=head(i) e.offset=i%2==0 and 10 or 2
  assert(H.Airway(p,eyes,face)==(i%2==1),'mouth reused the previous attachment')
  Life.Float(e)
 end
 local old=e[3] old.removed=true e[3]=nil
 H.Airway(p,eyes,face)
 assert(not p.mouthOn and not p.mouthAt)
 e[3]=head(5)
 Life.Float(e,false)
 near(e[3].ratio,.52)
end
local function controller(ent)
 return {id=10,ent=ent,host=true,phase='react',bodies=ent,
  swim={surface=0,look=1e9,to=Vector(500,0,0),lift=1,right=1}}
end

function cases.toggle()
 local e,p,m=fixtureBody()
 p.asset,p.generation='one',7
 local st=controller(e)
 mmdhl.active={Driven=function() return {[e]=st} end}
 local function drive(a,b)
  for i=a,b do H.Controller(st,i/10,true) end
 end
 drive(0,80)
 local q=st.swimReserve
 local old=D.Save(m,8)
 H.Park(p,8)
 Life.cast[e]=nil
 drive(81,380)
 local spent=q.reserve
 assert(spent<old.reserve-.4 and spent>.3)
 assert(st.swimMind.swim==q)
 assert(old.at==nil and old.parkedAt==nil and old.generation==nil)
 local function restore(saved,t,copy)
  m=K.New(7,1,t)
  p.m,Life.cast[e]=m,p
  D.Restore(m,saved,t)
  H.Rebind(p,t,copy)
 end
 restore(old,38)
 assert(m.swim==q and st.swimMind.swim==q and st.swimReserve==q)
 near(m.swim.reserve,spent)
 drive(380,380)
 near(m.swim.reserve,spent)
 drive(381,430)
 local second=q.reserve
 assert(second<spent)
 H.Park(p,43)
 Life.cast[e]=nil
 drive(430,430)
 near(q.reserve,second)
 -- A fresh controller finds the very same actor while Life is still off.
 st=controller(e)
 drive(431,450)
 assert(st.swimReserve==q and q.reserve<second)
 restore(old,45)
 assert(m.swim==q and m.swim.reserve<second)
 -- A real duplicator restore, even on a provisional driven actor, wins.
 restore(old,46,true)
 assert(m.swim~=q and st.swimMind.swim==m.swim and st.swimReserve==m.swim)
 near(m.swim.reserve,old.reserve)
 H.Controller(st,46,true)
 near(m.swim.reserve,old.reserve)
 -- Losing the active controller on a dry interval leaves the stored
 -- amount alone. That time must not be charged again by the plain path.
 local last=m.swim.reserve
 st.swim=nil H.Park(p,46) Life.cast[e]=nil
 restore(D.Save(m,46),146)
 near(m.swim.reserve,last)
 D.Exert(m,146,true,false)
 near(m.swim.reserve,last)
end

function cases.binding()
 local e,p,m=fixtureBody()
 local st=controller(e)
 local npc,second={},{}
 local people={[npc]={generation=4,asset='one'},[second]={generation=8,asset='two'}}
 mmdhl.Characters=function() return people end
 mmdhl.active={Driven=function() return {[st.ent]=st} end}
 p.asset,p.generation,p.npc='one',31,npc
 st.npc=npc
 H.Controller(st,1,true)
 H.Controller(st,6,true)
 local q=m.swim
 assert(q.reserve<1)
 local e2=fixtureBody()
 Life.cast[e]=nil
 p.ent,p.generation=e2,32
 Life.cast[e2]=p
 st=controller(e2) st.npc=npc
 H.Controller(st,6,true)
 assert(st.swimReserve==q,'carrier generation erased NPC effort')
 -- A fresh binding on the same underlying entity cannot inherit depletion.
 q.empty=true q.reserve=0
 p.m=K.New(72,1,6) p.asset='two'
 people[npc]={generation=5,asset='two'}
 st=controller(e2) st.npc=npc
 assert(H.Controller(st,6,true)>0 and st.swimReserve~=q)
 q=st.swimReserve q.empty=true q.reserve=0
 people[npc].generation=6
 assert(H.Controller(st,6,true)>0 and st.swimReserve~=q,'generation alone changed')
 q=st.swimReserve q.reserve=0 q.empty=true
 Life.cast[e2]=nil st.npc=second
 assert(H.Controller(st,6,true)>0 and st.swimReserve~=q,'different live owner')
 -- Brought to life on purpose, with no mind to end the old one: the next controller of this body starts fresh.
 q=st.swimReserve q.reserve=0 q.empty=true
 local body=IsValid(st.npc) and st.npc or st.ent
 assert(H.Controller(st,6,true)==0 and st.swimReserve==q,'still spent')
 H.Retire({}) H.Retire(body)
 assert(q.retired and not q.empty)
 local next={ent=st.ent,npc=st.npc,id=1}
 assert(H.Controller(next,6,true)>0 and next.swimReserve~=q and next.swimReserve.reserve>.9,'a revived swimmer sank again')
end

function cases.dry()
 local e,p,m=fixtureBody()
 tick=1/60
 local function noop() end
 local st=controller(e)
 mmdhl.active={server={N={Push=noop,Velocity=noop,Send=noop},setting=function() return 1 end},
  Driven=function() return {[e]=st} end}
 local W=loadFile('active_world')
 Life.cast[e]=nil
 local function run(first,last)
  for i=first,last do W.Swim(st,i*tick) end
 end
 run(0,600)
 local q=st.swimReserve
 local swim=st.swim
 local used=q.reserve
 assert(used>.8 and used<.9 and q.work>0)
 st.swim=nil surface=-100 st.support={grounded=true}
 run(601,6000)
 assert(q.work==0 and q.reserve==1,'dry contact must restore, not charge')
 st.swim=swim surface=0 st.support=nil
 run(6001,6001)
 assert(st.swim.power>0 and not q.empty)
 near(q.reserve,1)
 run(6002,6601)
 st.swim=nil
 run(6602,6602)
 local after=q.reserve
 -- Ground far below, then a held body and a submerged head. No credit.
 run(6603,12000)
 near(q.reserve,after)
 st.support={grounded=true}
 run(12001,12400)
 near(q.reserve,after)
 surface=-100 st.held=true
 run(12401,13000)
 near(q.reserve,after)
 st.held=nil
 run(13001,13061)
 near(q.reserve,after)
 run(13062,13241)
 assert(q.reserve>after and q.reserve<1)
 -- Fresh, real recovery is newer than the smaller snapshot.
 local recovered=q.reserve
 Life.cast[e]=p
 D.Restore(m,{reserve=after},13241*tick)
 H.Rebind(p,13241*tick)
 near(m.swim.reserve,recovered)
 assert(st.swimMind.swim==m.swim and st.swimReserve==m.swim)
 st.swim=swim st.support=nil surface=0
 run(13242,13242)
 assert(st.swim.power>0 and not q.empty)
 near(q.reserve,recovered)
end
assert(cases[scenario],"unknown case")()
print('PASS '..scenario)
