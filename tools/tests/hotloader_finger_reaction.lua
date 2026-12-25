-- A stationary carrier with five three-link fingers per hand. Its joint limits and spring data
-- come from the add-on. Each test goes through a Life event and the real finger Think hook.
local scenario,folder=arg[1],arg[2]
local now,dt=0,1/120
local vars,hooks,receive={},{},{}
local writes,steps,contacts,events=0,0,0,0
SERVER,CLIENT=false,true
FCVAR_ARCHIVE,FCVAR_REPLICATED,MASK_SOLID=128,8192,1
function include(name) return dofile(folder..'/'..name:match('mmdhl/(.+)$')) end
function CurTime() return now end
function RealTime() return now end
function Angle(p,y,r) return {p=p,y=y,r=r} end
function Vector(x,y,z) return {x=x or 0,y=y or 0,z=z or 0,DistToSqr=function() return 0 end} end
function EyePos() return Vector() end
function LocalPlayer() return nil end
function IsValid(ent) return type(ent)=='table' end
function istable(t) return type(t)=='table' end
function ErrorNoHalt(reason) error(reason) end
function math.Clamp(n,lo,hi) return math.max(lo,math.min(n,hi)) end
function math.AngleDifference(a,b) return (a-b+180)%360-180 end
function CreateConVar(name,value)
 vars[name]=vars[name] or value
 return {GetBool=function() return tonumber(vars[name])~=0 end,GetFloat=function() return tonumber(vars[name]) end,
  GetString=function() return tostring(vars[name]) end,SetString=function(_,v) vars[name]=v end}
end
CreateClientConVar=CreateConVar
function GetConVar(name) if vars[name] then return CreateConVar(name,vars[name]) end end
cvars={AddChangeCallback=function() end}
hook={Add=function(_,id,fn) hooks[id]=fn end,Remove=function(_,id) hooks[id]=nil end,Run=function() end}
timer={Create=function() end,Simple=function(_,fn) fn() end,Remove=function() end,Exists=function() return true end}
file={Read=function() return '' end}
util={JSONToTable=function() return {} end,TraceHull=function() return {Hit=true} end,
 TraceLine=function() return {Hit=true,StartSolid=false,Fraction=.5,HitNormal=Vector(0,0,1)} end}
net={Receive=function(name,fn) receive[name]=fn end,ReadUInt=function() return 1 end}
local e={angles={},index=4,code=0,held=false}
function e:EntIndex() return self.index end
function e:IsRagdoll() return true end
function e:GetPos() return Vector() end
function e:GetNW2Int() return self.code end
function e:GetNW2Entity() return nil end
function e:GetNW2Bool() return self.held end
function e:WaterLevel() return 0 end
function e:GetBoneMatrix() return {GetAngles=function() return Angle(0,0,0) end,GetTranslation=function() return Vector() end} end
function e:ManipulateBoneAngles(b,a) self.angles[b]=a writes=writes+1 end
function e:GetManipulateBoneAngles(b) return self.angles[b] or Angle(0,0,0) end
function Entity(index) if index==e.index then return e end end
local rig={key='hands'}
mmdhl={native={LifeEvent=function() events=events+1 end,LifeHands=function() end,SetLife=function() return true end},
 Entities=function() return {e} end,Characters=function() return {[e]={kind='ragdoll'}} end,
 IsMMD=function() return true end,PresentationSuppressed=function() return false end,GetRig=function() return rig end}
include('mmdhl/anatomy.lua')
local A=mmdhl.anatomy
local bones={}
for i=0,17 do bones['ValveBiped.Bip01_'..A.BODIES[i]]=i end
function e:LookupBone(name) return bones[name] end
-- Isolate the finger integration from fitting the skeleton, already covered by the anatomy harness.
function A.Setup() return {stature=1.75} end
function A.JointAngle() return 0 end
local function name(side,index,k) return 'ValveBiped.Bip01_'..(side==1 and 'L_' or 'R_')..'Finger'..index..(k==1 and '' or k-1) end
local function id(side,index,k) return (side==1 and 20 or 40)+index*3+k end
function A.SetupHand(_,side)
 local hand={handBone='ValveBiped.Bip01_'..(side==1 and 'L_Hand' or 'R_Hand'),fingers={}}
 for index=0,4 do
  local data=A.FINGER_DATA[index+1] local finger={index=index,chain={}}
  for k=1,3 do
   local bone=name(side,index,k) bones[bone]=id(side,index,k)
   finger.chain[k]={bone=bone,axis={0,0,1},bindFlex=0,length=.023,reach={.023,0,0},mass=data.mass[k],
    rel={0,0,0,1},offset={.023,0,0},rest=data.rest[k],base=data.base and data.base[k],
    tenodesis=data.tenodesis[k],supination=data.supination[k],stiffness=data.stiffness[k],lo=data.lo[k],hi=data.hi[k]}
  end
  hand.fingers[index+1]=finger
 end
 return hand
end
local step=A.FingerStep
function A.FingerStep(f,hp,hq,theta,omega,targets,...)
 steps=steps+1
 for k,c in ipairs(f.chain) do assert(targets[k]>=c.lo and targets[k]<=c.hi,'target outside joint limits') end
 return step(f,hp,hq,theta,omega,targets,...)
end
function A.ContactCorrection() contacts=contacts+1 return 0 end
A.SetActive(true)
include('mmdhl/life.lua')
local L=mmdhl.life local K=L.model
L.active=true
local r={ent=e,instance=1,on=true,kind='dead',stage=4,state='dead',seed=1021}
L.here[e]=r
local function send(ev,bone,s,seed,hands)
 L.ReadEvent=function() return {index=e.index,ev=ev,bone=bone,s=s or 1,seed=seed or 2,hands=hands} end
 receive[L.NET]()
end
local function angle(side,i,k) return e:GetManipulateBoneAngles(id(side,i,k or 2)).y end
local function frames(seconds,watch)
 for i=1,math.floor(seconds/dt+.5) do
  now=now+dt
  if hooks['MMDHL.ActiveHands'] then hooks['MMDHL.ActiveHands']() end
  hooks['MMDHL.AnatomyFingers']()
  if watch then watch(i*dt) end
 end
end
frames(3)
local base={}
for i=0,4 do base[i]=angle(1,i) assert(base[i]>10,'no resting curl') end
local scenarios={}
function scenarios.impact()
 for _,fps in ipairs({30,66,120}) do
  dt=1/fps
  local at=steps local set=writes
  frames(1) assert(steps==at and set==writes,'an idle hand ran the solver')
  send('hit',7,1,17)
  local first,last,peak=nil,nil,0
  frames(3,function(t)
   for i=0,4 do
    local move=angle(1,i)-base[i]
    peak=math.max(peak,move)
    if move>2 then first=first or t last=t end
    assert(math.abs(angle(-1,i)-base[i])<.1,'the wrong hand moved')
   end
  end)
  assert(first and first<.16 and peak>20 and peak<44 and last>.42,'unreadable hand response')
  assert(not L.FingerCue(e,1),'motion did not expire')
  for i=0,4 do assert(math.abs(angle(1,i)-base[i])<.1,'a finger kept moving') end
  print(string.format('%d fps, %.2f degree peak, %.3f to %.3f s',fps,peak,first,last))
 end
 -- An uninterrupted burst cannot hold a hand frozen at the first frame, or over-bend a joint.
 dt=1/120 local peak=0
 for n=1,40 do send('hit',11,1,n) frames(.025) peak=math.max(peak,angle(-1,2)-base[2]) end
 assert(peak>20 and peak<48,'volley failed')
end
function scenarios.gestures()
 local fingers,echoes,forward,reverse={},0,false,false
 for n=1,16 do
  send('nerve',7,.9,n)
  local c=L.FingerCue(e,1)
  local which=c.first
  local high,late=0,0
  fingers[which]=true
  frames(2,function(t)
   local move=angle(1,which)-base[which]
   high=math.max(high,move)
   if t>.59 then late=math.max(late,move) end
   for i=0,4 do
    if i==0 or math.abs(i-which)>1 then assert(math.abs(angle(1,i)-base[i])<.1,'unrelated finger moved') end
   end
  end)
  assert(high>17,'no visible finger twitch')
  if late>2 then echoes=echoes+1 end
  send('nerve',10,.9,n)
  local a,b
  frames(2,function(t)
   if not a and angle(-1,1)>base[1]+1 then a=t end
   if not b and angle(-1,4)>base[4]+1 then b=t end
  end)
  assert(a and b and math.abs(a-b)>.035,'all fingers moved together')
  forward=forward or a<b reverse=reverse or b<a
 end
 assert(fingers[1] and fingers[2] and fingers[3] and fingers[4] and echoes>0 and forward and reverse,'insufficient variation')
 send('nerve',3) assert(not L.FingerCue(e,1) and not L.FingerCue(e,-1),'eyelid moved a hand')
 for _,ev in ipairs({'faint','death'}) do
  send(ev) local high,low,at=0,0,0
  frames(6,function(t)
   for _,side in ipairs({1,-1}) do
    local d=angle(side,2)-base[2] high=math.max(high,d) low=math.min(low,d)
    if math.abs(d)>1 then at=t end
   end
  end)
  assert(high>10 and low< -3 and at>1.5 and at<5.4,'missing curl or release on '..ev)
  print(string.format('%s, %.1f degree curl then %.1f degree release, %.2f s',ev,high,low,at))
 end
 send(nil,nil,nil,1,{'spread','fist'}) frames(.5)
 assert(angle(1,2)<base[2]-20 and angle(-1,2)>base[2]+15,'hands were not independent')
 send(nil,nil,nil,1,{'auto','auto'}) frames(2)
 assert(math.abs(angle(1,2)-base[2])<.1 and math.abs(angle(-1,2)-base[2])<.1,'hands did not come back')
end
function scenarios.ownership()
 for _,ev in ipairs({'lift','release','drop'}) do send(ev,7) frames(.25) end
 assert(not r.cues,'a physics gun gesture started a cue')
 for key,ev in pairs({hands='hit',reactions='hit',twitch='nerve'}) do
  local name='mmdhl_life_'..key local prior=vars[name] vars[name]='0'
  send(ev,7) frames(.13)
  assert(not L.FingerCue(e,1) and math.abs(angle(1,1)-base[1])<.1,key..' off')
  vars[name]=prior
 end
 mmdhl.hands={Holds=function() return true end}
 send('hit',7) assert(not L.FingerCue(e,1),'bypassed the other finger solver')
 mmdhl.hands=nil
 send(nil,nil,nil,nil,{'leave','support'}) send('hit',2)
 local set=writes frames(1.4) assert(writes==set,'external hand or weapon moved')
 send(nil,nil,nil,nil,{'auto','auto'})
 vars.mmdhl_realistic_ragdoll_finger_contact='1'
 e:ManipulateBoneAngles(id(1,1,3),Angle(0,27,0))
 send('land',2) frames(.32)
 assert(contacts>0,'contact was bypassed')
 assert(angle(1,1,3)==27 and angle(1,2)==0,'the poser lost the hand')
 assert(angle(-1,2)>base[2]+1,'free hand ignored the landing')
 A.SetActive(false)
 assert(angle(1,1,3)==27 and angle(-1,2)==0,'releasing ownership lost the tool pose')
end
function scenarios.active()
 include('mmdhl/active_model.lua') local M=mmdhl.active
 M.active=true include('mmdhl/active_hands.lua')
 e.code=M.HandCode(M.HAND.limp,M.HAND.grip)
 frames(.7) assert(M.Hands.Holds(e),'controller did not take the hand')
 local free,grip=angle(1,2),angle(-1,2)
 send(nil,nil,nil,nil,{'leave','leave'}) send('hit',2)
 local peak=0 frames(2,function()
  peak=math.max(peak,angle(1,2)-free)
  assert(angle(-1,2)==grip,'weapon grip changed')
 end)
 assert(peak>8 and math.abs(angle(1,2)-free)<.4,'driven ragdoll did not react and settle')
 e.code=0 send(nil,nil,nil,nil,{'auto','auto'}) frames(2)
 assert(not M.Hands.Holds(e) and math.abs(angle(1,2)-base[2])<.1,'hand did not pass back')
end
function scenarios.revive()
 -- The usual weapon grips are part of WHO, while explicit gestures are short-lived messages.
 local watch
 timer.Exists=function() return false end
 timer.Create=function(id,_,_,fn) if id=='MMDHL.LifeWatch' then watch=fn end end
 mmdhl.native.LifeSettings=function() end mmdhl.native.LifeMood=function() return true end
 local allowed
 mmdhl.native.LifeVersion=function() return 5 end
 mmdhl.native.LifeBody=function(_,_,parts) allowed=parts end
 mmdhl.native.LifeTemper=function() end mmdhl.native.LifeGaze=function() end
 function e:IsPlayer() return false end
 local m=K.New(1021,1,now)
 local data={[L.WHO]=K.PackWho(1021,1,0,K.GRIP.one)}
 function e:GetNW2Int(key,default) return data[key] or default end
 local function state(name,kind)
  m.state=name
  data[L.A],data[L.B]=K.Pack(m,K.Moods(m),kind)
  if watch then watch() end
 end
 mmdhl.Characters=function() return {[e]={kind='ragdoll',instance=1}} end
 state('dead','dead') L.parts[#L.parts].on()
 assert(watch and r.stage==4)
 send('death',nil,nil,nil,{'limp','limp'})
 assert(r.left=='limp' and r.right=='limp' and r.cues)
 state('awake','limp')
 assert(not r.cues and r.left=='auto' and r.right=='grip','the weapon did not get its hand back')
 state('dying','limp') send('hit',7,1,nil,{'leave','limp'}) state('awake','limp')
 assert(not r.cues and r.left=='leave' and r.right=='grip','the poser lost its hand on revive')
 state('going','out') assert(allowed==231,'unconscious body inherited voluntary movement')
 send('faint',nil,nil,nil,{'limp','limp'}) state('awake','limp')
 assert(not r.cues and r.left=='auto' and r.right=='grip','the final release survived revival')
 state('out','limp') send('faint',nil,nil,nil,{'limp','limp'})
 send('wake',nil,nil,nil,{'auto','auto'})
 assert(not r.cues and r.left=='auto' and r.right=='grip','the last twitch carried over')
end
function scenarios.local_corpse()
 e.index=-1
 local sleeping,speed=true,0
 local ph={IsAsleep=function() return sleeping end,GetVelocity=function() return {Length=function() return speed end} end}
 function e:GetPhysicsObject() return ph end
 function e:GetPhysicsObjectCount() return 18 end
 function e:GetPhysicsObjectNum(i) if i==11 then return ph end end
 function e:IsPlayerHolding() return self.held end
 r.mind=K.New(1234,1,now) r.mind.state='dead' r.mind.plan={stage='still'}
 L.Alone(r) assert(r.slept)
 e.held=true sleeping=false speed=470 L.Alone(r)
 e.held=false L.Alone(r)
 assert(events==0 and not r.cues,'tool movement looked like an impact')
 K.Do(r.mind,now,{ev='nerve',shows='hand',left=true,s=.9})
 L.Alone(r) frames(.15)
 assert(L.FingerCue(e,1) and not L.FingerCue(e,-1),'local event missed the left hand')
 frames(2) sleeping=true L.Alone(r)
 vars.mmdhl_life_muscles='0' sleeping=false L.Alone(r)
 assert(events==2 and L.FingerCue(e,-1),'a subsequent impact was lost')
end
assert(scenarios[scenario],scenario)()
print('PASS '..scenario)
