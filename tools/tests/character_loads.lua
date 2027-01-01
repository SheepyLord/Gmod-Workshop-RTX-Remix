-- Deterministic contact episodes using generated actors and the production
-- Life, anatomy and active joint solvers. No map or game assets required.
local folder=arg[2]
local game,_,makeRig=assert(loadfile(arg[3]))()
local w=game('server',true,{drive=true})
local active=w.M
local anatomy=dofile(folder..'/anatomy_model.lua')
local B=dofile(folder..'/life_body.lua')
local life=mmdhl.life
life.cast={}
life.Crowded=function(p) return p.over end
local looks=0
life.Look=function(ent,by,target)
 local p=life.cast[ent]
 p.m.look=target and {said=by,ent=target,untill=w.now+.6} or nil
 if target then looks=looks+1 end
end
dofile(folder..'/life_burden.lua')
local P=dofile(folder..'/life_pairs.lua')
local noticed,press=0,0
hook.Add('MMDHLBurden','LoadTest',function(ent,l)
 noticed=noticed+1 if l and l.fresh then press=press+1 end
end)
local nearby={}
ents.FindInBox=function() return nearby end
local wall
util.TraceLine=function(t) return {Hit=wall==true,Fraction=wall and .25 or 1} end
local function near(a,b,e) assert(math.abs(a-b)<(e or 1e-5),tostring(a)..' expected '..b) end
local tracked={}
anatomy.active=true
anatomy.Tracked=function() return tracked end
local function part(e,ph)
 function ph:GetEntity() return e end
 function ph:GetFrictionSnapshot() self.read=(self.read or 0)+1 return self.contacts or {} end
 function e:LocalToWorld(v) return self.pos+v end
 function e:WorldToLocal(v) return v-self.pos end
end
local function actor(x,state)
 local e=w.ragdoll({pos=Vector(x,0,0)})
 local rig=makeRig()
 -- The active harness gives each bone an arbitrary heading. Align its X
 -- axis with the limb for the anatomical angle solver.
 for _,b in ipairs(rig.bones) do
  local i=b.physics
  if i>=0 then
   local pitch,yaw=-90,0
   if i>=4 and i<=11 then pitch,yaw=35,i<8 and -90 or 90
   elseif i>=12 then pitch=90 if i==14 or i==17 then pitch,yaw=0,180 end end
   b.rotation={anatomy.AngleQuat(pitch,yaw,0)}
  end
 end
 for _,side in ipairs({'L','R'}) do
  local y=side=='L' and -20 or 20
  for _,finger in ipairs(side=='L' and {2,4} or {1,2,4}) do
   rig.bones[#rig.bones+1]={name='ValveBiped.Bip01_'..side..'_Finger'..finger,position={finger*.5,y,38},physics=-1}
  end
 end
 local p={ent=e,m={state=state or 'awake',seed=1,strain=0,effort=0},kind='ragdoll',generation=1,
  head=Vector(x,0,55),b=B.New(),facts={lying=true}}
 for _,b in ipairs(rig.bones) do
  local ph=e.bodies[b.physics]
  if ph then
   ph.pos=Vector(unpack(b.position))+e.pos ph.mass=70/18
   ph.ang=Angle(anatomy.QuatAngles(unpack(b.rotation)))
   part(e,ph)
  end
 end
 tracked[e]={bodies=e.bodies,plan=assert(anatomy.Setup(rig))}
 life.cast[e]=p
 return e,p
end
local function box(kg,z)
 local e=w.prop(kg,{pos=Vector(0,0,z or 54)})
 part(e,e.phys)
 function e:GetPhysicsObjectCount() return 1 end
 function e:GetPhysicsObjectNum() return self.phys end
 return e
end
-- As in the game each contact point names a body by a new handle. It equals
-- every other handle of that body, but is never the same table key.
local real={}
local mt={__index=function(h,k) return real[h][k] end,__newindex=function(h,k,v) real[h][k]=v end}
mt.__eq=function(x,y)
 assert(IsValid(x) and IsValid(y),'retired physics comparison')
 return rawequal(real[x] or x,real[y] or y)
end
local function handle(ph)
 setmetatable(ph,{__eq=mt.__eq})
 local h=setmetatable({},mt) real[h]=ph
 return h
end
local function hit(e,force,z,n)
 return {Other=handle(e.phys),NormalForce=force,ContactPoint=Vector(0,0,z or 49),Normal=n or Vector(0,0,1)}
end
local function sample(ent,dt)
 w.now=w.now+(dt or .1)
 return life.Burden(ent)
end
local a,p=actor(0)
local light,heavy,fixed=box(4),box(85),box(1)
local chest,arm=a.bodies[2],a.bodies[6]
local floor=box(300,34)
chest.contacts={hit(floor,180000)}
assert(not sample(a),'a supporting floor cannot become an obstacle')
chest.contacts={hit(light),hit(light),hit(light)}
arm.contacts={hit(light)}
local l=sample(a)
near(l.mass,4) near(l.regions[2],3) near(l.regions[6],1)
assert(not l.blocked and not l.pinned[1] and l.count==1 and not life.Blocked(a))
local read=arm.read
for i=1,10 do assert(life.Burden(a)==l) end
assert(arm.read==read,'no additional snapshots within the sampling interval')
-- Six light contacts must dominate a single one. Measured forces on a
-- bottom box include transmitted mass and are summed only in the normal.
chest.contacts={} arm.contacts={}
for i=1,6 do chest.contacts[i]=hit(box(4)) end
l=sample(a)
near(l.mass,24) assert(l.blocked and l.compression>.25)
local bottom=box(8)
chest.contacts={hit(bottom,600*15),hit(bottom,600*10)}
arm.contacts={hit(bottom,600*20)}
for i=1,16 do l=sample(a) end
near(l.mass,45,.06) near(l.regions[2],25,.05) near(l.limbs[1],20,.05)
assert(l.pinned[1] and not l.pinned[2] and life.JointLoad(a,6)==1 and life.JointLoad(a,10)==0)
near(l.regions[2]+l.regions[6],l.mass)
local age=l.since
-- Fallback on an engine that reports no normal force. Two points from
-- the same top box, a second object and a bottom floor. Only one hop.
chest.contacts={hit(light)}
arm.contacts={}
local cap=box(7,68)
light.phys.contacts={hit(heavy,nil,56),hit(cap,nil,56),hit(cap,nil,56),hit(floor)}
heavy.phys.pos.z=62
for i=1,18 do l=sample(a) end
near(l.mass,96,.15) assert(cap.phys.read==nil,'no recursive pile walk')
assert(l.since==age,'changing the largest contact does not refill effort')
-- The standing player stays in charge and removing one load leaves the others.
local ply=w.player({pos=chest.pos+Vector(0,0,4)})
function ply:GetGroundEntity() return self.ground end
function ply:LookupBone() return nil end
ply.ground=a
l=sample(a) near(l.mass,181,.14)
assert(l.player and l.blocked and press==2,'one new trunk onset, no pulses when the primary changes: '..press)
chest.contacts={} l=sample(a) near(l.mass,85)
ply.ground=nil
assert(sample(a).live==false and life.JointLoad(a,2)==0,'a step keeps the episode but drops the live target')
assert(not sample(a,.5) and not life.Blocked(a))
-- A previously mobile prop can freeze and thaw without a new friction
-- snapshot. Its cached weight remains tied to the original anchors.
local quiet=box(4)
arm.contacts={hit(quiet)}
l=sample(a)
assert(l and not l.frozen and not l.blocked)
arm.contacts={} quiet.phys.asleep=true quiet.phys.motion=false
l=sample(a,.6)
assert(l and l.frozen and l.blocked and l.pinned[1],'asleep prop frozen after contact')
quiet.phys.motion=true
l=sample(a,.6)
assert(l and not l.frozen and not l.blocked and not l.pinned[1],'thaw while still supported')
quiet.phys.asleep=false quiet.phys.motion=false
l=sample(a,.6)
assert(l and l.frozen and life.JointLoad(a,6)==1,'silent fixed contact while physics updates')
quiet.phys.pos.x=quiet.phys.pos.x+17
assert(not sample(a,.6),'fixed but moved clear')
-- Tiny frozen and welded contacts both block. A sleeping snapshot must
-- persist only while the two original contact anchors still coincide.
fixed.phys.motion=false arm.contacts={hit(fixed)}
l=sample(a) assert(l.frozen and l.blocked and l.pinned[1] and life.JointLoad(a,6)==1)
fixed.phys.asleep=true arm.contacts={}
assert(sample(a,.6).by==fixed)
arm.pos=arm.pos+Vector(0,20,0)
assert(not sample(a,.6),'moving the body ends a sleeping contact')
constraint={FindConstraint=function(e,name) if e==light and name=='Weld' then return {} end end}
light.phys.contacts={} chest.contacts={hit(light)}
assert(sample(a).frozen,'anchored box')
constraint=nil
local car=box(2) car.vehicle=true chest.contacts={hit(car)}
assert(sample(a).kind=='vehicle' and life.Blocked(a))
chest.contacts={hit(heavy,1e7)} heavy.valid=false
assert(not sample(a,.6),'removed objects leave no claim')
for i=1,18 do chest.contacts[i]=hit(box(3)) end
l=sample(a)
assert(l.count<=12 and l.blocked and l.full and l.mass<=36,'bounded dense contact set')
life.ForgetBurden(a)
assert(not life.burdens[a] and not life.Blocked(a))
-- One cap across two bottom props is counted only once. Body support
-- against a single wall is not pressure, two opposing obstructions can pin.
local b1,b2,top=box(4),box(6),box(20,70)
b1.phys.contacts={hit(top,nil,60)} b2.phys.contacts={hit(top,nil,60)}
chest.contacts={hit(b1),hit(b2)}
for i=1,14 do l=sample(a) end
near(l.mass,30,.05)
ply.ground=b1
for i=1,14 do l=sample(a) end
assert(l.blocked and l.player,'standing on supported prop') near(l.mass,115,.1)
ply.ground=nil
life.ForgetBurden(a)
chest.contacts={}
local edge=box(2) edge.phys.motion=false
arm.contacts={hit(edge,1200,49,Vector(1,0,0))}
assert(not sample(a),'one wall does not pin')
arm.contacts[2]=hit(fixed,1200,49,Vector(-1,0,0))
l=sample(a) assert(l.blocked and l.pinned[1] and not l.pinned[2],'arm under opposed pressure')
life.ForgetBurden(a)
-- A heavy closing impact belongs to landing, not pressure. Include the
-- local point velocity, a slanted normal and non-default gravity.
arm.contacts={}
chest.contacts={hit(b1,6000,49,Vector(.8,0,.6))}
function chest:GetVelocityAtPoint() return Vector() end
function b1.phys:GetVelocityAtPoint() return Vector(0,0,-150) end
assert(not sample(a),'no transient pressure on impact')
function b1.phys:GetVelocityAtPoint() return Vector() end
physenv.GetGravity=function() return Vector(0,0,-300) end
for i=1,18 do l=sample(a) end
near(l.mass,12,.1)
physenv.GetGravity=function() return Vector(0,0,-600) end
life.ForgetBurden(a)
-- Plain attempts use measured joint angles on the other side, never
-- a scripted push on the player or a whole-body pose.
local plain,person=actor(0)
plain.bodies[6].contacts={hit(heavy)}
heavy.valid=true
local pressure=sample(plain)
w.now=w.now+.4 P.Plain(person,w.now,1)
local first=assert(person.bout.layer)
assert(first.base and first.angles.armR and not first.angles.armL and not first.angles.chest)
local startGive=first.give
w.now=w.now+1.6 P.Plain(person,w.now,1)
assert(person.bout.layer.give<startGive and person.bout.layer.angles.armR)
plain.bodies[6].contacts={}
assert(not sample(plain,.55))
P.Plain(person,w.now,1)
assert(not person.bout and first.give==0,'release clears a plain joint target')
-- A full set of small contacts is safe. A different, heavy contact in
-- the next sample must not wait for any of those twelve records to expire.
local function filled()
 local ent=actor(0)
 local chest=ent.bodies[2] local items={}
 chest.contacts={}
 for i=1,12 do
  items[i]=box(.5)
  chest.contacts[i]=hit(items[i])
 end
 local load=assert(sample(ent))
 assert(load.mass==6 and not load.full and not life.Blocked(ent),'twelve real light sources are safe')
 return ent,chest,items,load.since
end
for _,mode in ipairs({'moved','removed','same tick','retired'}) do
 local ent,chest,items,since=filled()
 for _,old in ipairs(items) do
  if mode~='moved' then
   old.valid=mode=='retired' old.phys.valid=false
   function old.phys:IsAsleep() error('read a retired physics object') end
  end
 end
 local heavy=box(80)
 chest.contacts={hit(heavy)}
 if mode~='same tick' then w.now=w.now+.1 end
 local l=life.Burden(ent,true)
 assert(l and l.by==heavy and l.live and l.blocked and life.Blocked(ent),'fresh obstruction: '..mode)
 assert(l.mass==80 and l.regions[2]==80 and l.compression>.9 and l.count<=12 and not l.full)
 assert(l.since==since,'changing pressure preserves the effort clock')
 life.ForgetBurden(ent)
end
do
 local ent,chest,items=filled()
 -- A sleeping support can stay genuine even when absent from the
 -- snapshot. Old moving contacts still yield room to new reports.
 for i=1,10 do items[i].phys.asleep=true end
 local light=box(2)
 chest.contacts={hit(light),hit(items[11])}
 local l=sample(ent)
 near(l.mass,7.5)
 assert(not l.blocked and not l.full and l.count==12,'a new light load is not overflow')
 -- Order must not change the smoothing history on a source that is
 -- observed again after the new contact has requested a slot.
 local later=box(3)
 chest.contacts={hit(later),hit(light,600*14)}
 l=sample(ent)
 near(l.mass,5+3+2+12*(1-math.exp(-.1/.2)))
 assert(not l.full and not l.blocked and l.count==12)
 local large=box(80) chest.contacts[3]=hit(large)
 l=sample(ent)
 assert(l.full and l.blocked and life.Blocked(ent) and l.count==12,'real overflow blocks recovery')
 chest.contacts={}
 l=sample(ent)
 near(l.mass,5)
 assert(not l.full and not life.Blocked(ent),'sleeping supports survive overflow')
 life.ForgetBurden(ent)
end
do
 local ent,chest,items=filled()
 for _,old in ipairs(items) do old.phys.asleep=true end
 chest.contacts={hit(box(80))}
 local l=sample(ent)
 assert(l.full and l.live and l.blocked and life.Blocked(ent),'overflow with sleeping supports')
 items[1].phys.pos.x=items[1].phys.pos.x+20
 l=sample(ent)
 near(l.mass,85.5)
 assert(not l.full and l.blocked,'moved sleeper releases its slot')
 life.ForgetBurden(ent)
end
do
 local ent,chest=filled()
 chest.contacts={}
 ply.ground=ent
 local l=sample(ent)
 assert(l.by==ply and l.player and l.blocked and l.mass==85,'a standing player cannot be crowded out')
 ply.ground=nil
 life.ForgetBurden(ent)
end
do
 local ent,chest,items=filled()
 for _,e in ipairs(items) do e.phys.asleep=true end
 chest.contacts={}
 ply.pos=Vector(chest.pos) ply.ground=ent
 local l=sample(ent)
 assert(l.full and l.player and l.by==ply and l.kind=='player' and life.Blocked(ent),'standing on a sleeping pile')
 near(l.mass,90.5) near(l.compression,1)
 -- The player uses one detail slot. Leaving it does not destroy the
 -- silent support that shared it, even if this takes longer than a hop.
 l=sample(ent,.7) near(l.mass,90.5)
 ply.ground=nil l=sample(ent)
 near(l.mass,6)
 assert(l.count==12 and not l.full and not life.Blocked(ent) and not l.player,'all twelve sleepers survive')
 life.ForgetBurden(ent)
end
do
 -- The first recovery query can follow an ordinary observation in the
 -- same tick. Repeated recovery queries share its result.
 local ent,chest,items=filled()
 for _,old in ipairs(items) do old.phys.asleep=true end
 chest.contacts={} ply.pos=Vector(chest.pos) ply.ground=ent
 local before=chest.read
 local l=life.Burden(ent,true)
 assert(l and l.by==ply and l.blocked and l.full,'recovery must see the newly grounded player')
 for _=1,10 do assert(life.Burden(ent,true)==l) end
 assert(chest.read==before+1,'exactly one recovery observation in a tick')
 ply.ground=nil life.ForgetBurden(ent)
end
for _,allFixed in ipairs({false,true}) do
 local ent,chest,items=filled()
 local fore=ent.bodies[6]
 local clamp=box(.1)
 chest.contacts[12]=nil
 fore.contacts={hit(clamp)}
 for i=1,11 do items[i].phys.motion=not allFixed end
 clamp.phys.motion=false
 local l=sample(ent)
 assert(l.pinned[1] and life.JointLoad(ent,6)==1,'wrist starts under the fixed prop')
 for i=1,11 do items[i].phys.asleep=true end
 chest.contacts={} fore.contacts={}
 ply.pos=Vector(chest.pos) ply.ground=ent
 l=sample(ent)
 assert(l.by==ply and l.full and l.blocked and l.frozen and l.pinned[1] and not l.pinned[2])
 assert(life.JointLoad(ent,6)==1,'standing cannot release a fixed wrist')
 near(l.mass,allFixed and 90.5 or 90.1)
 ply.ground=nil
 l=sample(ent)
 near(l.mass,5.6)
 assert(l.pinned[1] and not l.full,'the same fixed wrist survives release')
 life.ForgetBurden(ent)
end
io.write('PASS loads\n')

-- The snapshot of a frozen or sleeping bone is not read, that of the prop on
-- it is.
do
 local function on(ph,force)
  return {Other=handle(ph),NormalForce=force,ContactPoint=Vector(0,0,49),Normal=Vector(0,0,-1)}
 end
 local ent=actor(0)
 local chest,fore=ent.bodies[2],ent.bodies[6]
 local crate=box(80)
 crate.phys.contacts={on(fore,600*80),on(floor.phys,600*5)} nearby={crate}
 chest.contacts,fore.contacts={},{}
 assert(not sample(ent) and not crate.phys.read,'an awake body reports for itself')
 fore.motion,fore.asleep=false,true
 local l=sample(ent)
 assert(l and l.by==crate and l.live and l.body==6 and l.pinned[1] and l.blocked,'a prop on the frozen limb of an awake body')
 near(l.mass,80) near(l.regions[6],80)
 -- Across an awake chest and that forearm one plank is seen from both sides.
 -- Each contact counts once.
 life.ForgetBurden(ent)
 local plank=box(20)
 chest.contacts={hit(plank,600*12)}
 plank.phys.contacts={on(chest,600*12),on(fore,600*8)} nearby={plank}
 l=sample(ent)
 near(l.mass,20) near(l.regions[2],12) near(l.regions[6],8)
 -- A whole body at rest under the crate, and a part that is retired in between.
 life.ForgetBurden(ent)
 for i=0,17 do ent.bodies[i].asleep=true end
 local gone=on(box(9).phys) gone.Other.valid=false
 crate.phys.contacts={gone,on(chest,600*80)} chest.contacts={} nearby={crate}
 l=sample(ent)
 near(l.mass,80) assert(l.regions[2]==l.mass and l.compression>.9,'a prop on a sleeping body')
 -- Once the crate sleeps too there is nothing to read. The anchors keep it.
 crate.phys.asleep=true crate.phys.contacts={}
 local read=crate.phys.read
 for i=1,10 do l=sample(ent) end
 assert(l.by==crate and crate.phys.read==read,'a settled pile costs no snapshots')
 near(l.mass,80)
 -- Both can sleep before anybody looks, for instance under a crate laid down
 -- from far away. In the game her bones still list their contacts then. They
 -- are read until a load is known, those of every part of it.
 life.ForgetBurden(ent)
 chest.contacts={hit(crate,600*80)}
 local own=chest.read
 l=sample(ent)
 assert(l and l.by==crate and chest.read==own+1 and crate.phys.read==read,'a load that sleeps since before the first look')
 near(l.mass,80)
 for i=1,10 do l=sample(ent) end
 assert(l.by==crate and chest.read==own+1,'found once, its anchors keep it')
 near(l.mass,80)
 life.ForgetBurden(ent)
 local pair,second=box(20),box(12).phys
 part(pair,second) pair.phys.asleep,second.asleep=true,true
 function pair:GetPhysicsObjectCount() return 2 end
 function pair:GetPhysicsObjectNum(i) return i==0 and self.phys or second end
 chest.contacts,fore.contacts={hit(pair,600*20)},{hit({phys=second},600*12)} nearby={pair}
 l=sample(ent)
 near(l.mass,32) near(l.regions[2],20) near(l.regions[6],12)
 -- Two bodies that already rest against each other have not just met. That
 -- starts neither a hand nor a look, but the weight counts.
 life.ForgetBurden(ent)
 local friend=actor(4)
 for i=0,17 do friend.bodies[i].asleep=true end
 local arm=friend.bodies[5] arm.pos=Vector(0,0,54)
 chest.contacts,fore.contacts={hit({phys=arm},600*3)},{} nearby={friend}
 local met,touch=0,life.Pairs.Touch
 life.Pairs.Touch=function() met=met+1 end
 l=sample(ent)
 assert(l and l.by==friend and met==0,'two at rest met anew')
 life.ForgetBurden(ent) chest.asleep,arm.asleep=false,false
 sample(ent)
 assert(met==1,'a touch of two that move is one')
 life.Pairs.Touch=touch
 chest.asleep=true chest.contacts={} life.ForgetBurden(ent)
 -- What sleeps beside her is not read for it, however much there is.
 nearby={} for i=1,20 do nearby[i]=box(5) nearby[i].phys.asleep=true end
 for i=1,5 do assert(not sample(ent)) end
 for _,e in ipairs(nearby) do assert(not e.phys.read,'a sleeping neighbour was read') end
 nearby={} life.ForgetBurden(ent)
end
io.write('PASS sleepers\n')

-- A weld can come and go while the prop lies still, without a new contact.
-- Looking for one copies every constraint of the prop, so it stays limited.
do
 local ent=actor(0) local fore=ent.bodies[6]
 local items,welded,finds={},{},0
 constraint={FindConstraint=function(e,name) finds=finds+1 return name=='Weld' and welded[e] and {} or nil end}
 fore.contacts={}
 for i=1,12 do items[i]=box(.5) fore.contacts[i]=hit(items[i]) end
 local l=sample(ent)
 assert(l.count==12 and not l.frozen and not l.blocked)
 for _,e in ipairs(items) do e.phys.asleep=true end
 fore.contacts={}
 sample(ent)
 welded[items[7]]=true
 for i=1,5 do l=sample(ent) end
 assert(l.frozen and l.blocked and l.pinned[1] and life.JointLoad(ent,6)==1,'welded while it sleeps')
 near(l.mass,6)
 welded[items[7]]=nil
 for i=1,5 do l=sample(ent) end
 assert(not l.frozen and not l.blocked and not l.pinned[1],'cut loose while it sleeps')
 finds=0
 for i=1,264 do w.now=w.now+1/66 life.Burden(ent) end
 assert(finds>=12 and finds<=12*10,'bounded weld lookups in four seconds: '..finds)
 constraint=nil life.ForgetBurden(ent)
end
io.write('PASS welds\n')

-- A flat prop rests on several points at once. Its own mass counts once,
-- however many there are. What lies or stands on it comes on top.
do
 local ent=actor(0) local chest,fore=ent.bodies[2],ent.bodies[6]
 local function points(e,n,force)
  local list={} for i=1,n do list[i]=hit(e,force) end return list
 end
 local function settled() local l for i=1,24 do l=sample(ent) end return l end
 fore.contacts={}
 for n=1,8 do
  -- Nothing measured, and too little measured under a prop that is held.
  for _,mode in ipairs({'free','frozen','welded','vehicle'}) do
   local crate=box(20)
   crate.phys.motion,crate.vehicle=mode~='frozen',mode=='vehicle'
   if mode=='welded' then constraint={FindConstraint=function(e) return e==crate and {} or nil end} end
   chest.contacts=points(crate,n,mode~='free' and 600*.5 or nil)
   local l=sample(ent)
   near(l.mass,20) near(l.regions[2],20) near(l.compression,20/85)
   assert(l.by==crate and (l.frozen==true)==(mode~='free'),mode..' on '..n..' points')
   near(settled().mass,20)
   constraint=nil life.ForgetBurden(ent)
  end
 end
 -- On two bones too, where one of them may be read from the prop's side.
 local plank=box(20) plank.phys.motion=false
 chest.contacts,fore.contacts=points(plank,3),points(plank,3)
 near(sample(ent).mass,20)
 life.ForgetBurden(ent)
 fore.asleep=true
 plank.phys.contacts={{Other=handle(fore),ContactPoint=Vector(0,0,49),Normal=Vector(0,0,-1)}}
 fore.contacts={} nearby={plank}
 local l=sample(ent)
 near(l.mass,20) assert(l.regions[2]>l.regions[6] and l.regions[6]>0,'read from both sides')
 fore.asleep,nearby=false,{} life.ForgetBurden(ent)
 -- A measured load starts at the prop's own weight and stays within 350 kg of
 -- it. Twelve kilograms on six points remain twelve.
 local plate=box(45)
 chest.contacts=points(plate,6,600*100/6)
 near(sample(ent).mass,45) near(settled().mass,100,.1)
 chest.contacts=points(plate,6,600*1000)
 near(settled().mass,395,.1)
 chest.contacts=points(plate,6,600*2)
 near(settled().mass,12,.1)
 -- A player on it adds their weight once. When they step off while the plate
 -- sleeps, one plate is left, not six.
 ply.ground=plate near(settled().mass,130,.1)
 plate.phys.asleep=true chest.contacts={}
 near(sample(ent).mass,130,.1)
 ply.ground=nil near(sample(ent).mass,45,.1)
 ply.ground=plate near(sample(ent).mass,130,.1)
 ply.ground=nil near(sample(ent).mass,45,.1)
 life.ForgetBurden(ent)
 -- Each part of another body counts, and each of them once.
 local friend=actor(4)
 local arm,hand=friend.bodies[5],friend.bodies[7]
 arm.pos,hand.pos=Vector(0,0,54),Vector(0,0,54) arm.mass,hand.mass=6,3
 chest.contacts={} for i=1,8 do chest.contacts[i]=hit({phys=i%2==0 and arm or hand}) end
 l=sample(ent)
 near(l.mass,9) assert(l.by==friend and not l.frozen)
 -- Held after both fell asleep, whichever of the two parts it is.
 chest.contacts={} arm.asleep,hand.asleep=true,true
 for _,ph in ipairs({arm,hand}) do
  ph.motion=false assert(sample(ent).frozen,'one held part is enough')
  ph.motion=true assert(not sample(ent).frozen)
 end
 near(sample(ent).mass,9)
 life.ForgetBurden(ent)
end
io.write('PASS points\n')

-- A contact arrives twice, with opposite observers. Only one eligible
-- hand can act. The responder remains free to fall, sleep or be lifted.
local function touch(a,b)
 local here=Vector(1,-13,42)
 P.Touch(a,b,here,a.bodies[2],b.bodies[2],w.now)
 P.Touch(b,a,here,b.bodies[2],a.bodies[2],w.now)
end
local function advance(dt)
 w.now=w.now+(dt or .12) P.Tick(w.now)
end
local function episode(sa,sb)
 local a,p=actor(0,sa) local b,q=actor(2,sb)
 assert(not P.of[a] and not P.of[b],'proximity alone creates no hand claim')
 touch(a,b) advance()
 return a,p,b,q,P.of[a]
end
-- A hidden NPC has no weight, but the visible ragdoll carrying it is a
-- genuine physical partner. Exercise the sampler route alongside callbacks.
local lower,low=actor(0)
local carrier,high=actor(2,'out')
carrier.MMDHLStandsIn=true
lower.bodies[2].contacts={{Other=carrier.bodies[2],ContactPoint=Vector(1,-13,42),
                            Normal=Vector(0,0,-1),NormalForce=1800}}
local carried=sample(lower)
assert(carried and carried.by==carrier,'the actual NPC carrier bears on the lower body')
advance()
assert(P.of[lower] and P.of[lower].hand==1,'a visible carrier can receive support')
life.ForgetBurden(carrier)
assert(not next(P.of),'the carrier handoff releases both claims')
looks=0
local a,p,b,q,h=episode()
assert(h and h.a==a and h.hand==1 and P.of[b]==h and looks==1,'deterministic initiator and one look')
local c,r=actor(1)
touch(c,b) advance()
assert(not P.of[c] and P.of[a]==h and not P.Target(b,w.now),'third person cannot form a chain')
P.Plain(p,w.now,1) P.Plain(q,w.now,1)
assert(h.layer and #p.b.layers==1 and #q.b.layers==0,'one plain joint layer')
for name,angle in pairs(h.layer.angles) do
 assert(name:sub(-1)=='L','wrong arm')
 assert(math.abs(angle-h.layer.base[B.AT[name]])<=24.001,'no distant target')
end
assert(B.Step(p.b,w.now+.2))
assert(p.b.share[B.AT.armR]==0 and p.b.share[B.AT.armL]>0)
q.heldBy=ply advance()
assert(not next(P.of) and h.layer.give==0 and not p.m.look,'lifting either body cancels the attempt')
q.heldBy=nil touch(a,b) advance()
assert(not next(P.of),'cooldown')
advance(3)
touch(a,b) advance() assert(P.of[a])
p.generation=p.generation+1 advance()
assert(not next(P.of),'a new binding on the same entity cannot inherit support')
for _,state in ipairs({'asleep','out','dead','going'}) do
 a,p,b,q,h=episode(state,'awake')
 assert(h and h.a==b and h.b==a and p.m.state==state,'only the alert partner can act')
 b.bodies[2].pos.x=50 advance()
 assert(not next(P.of) and p.m.state==state,'no retained wrist or wakeup')
 a,p,b,q,h=episode(state,state)
 assert(not h,'two unresponsive actors cannot initiate')
end
a,p,b,q,h=episode()
p.m.manualPassive=true q.m.terminal=true advance()
assert(not next(P.of),'new passive state cancels the active support')
wall=true a,p,b,q,h=episode() wall=false
assert(not h,'an obstruction blocks even a contact candidate')
a,p,b,q,h=episode()
a.bodies[7].motion=false advance() assert(not P.of[a],'frozen arm releases')
a,p,b,q,h=episode()
b.valid=false advance() assert(not P.of[a],'removal releases both ends')
a,p,b,q,h=episode()
advance(1) assert(not next(P.of))
for i=1,20 do touch(a,b) advance(.5) end
assert(not next(P.of),'a sustained close pair cannot keep stirring')
a,p=actor(0) b,q=actor(2)
-- An unreachable foot contact cannot hide a second, reachable contact.
P.Touch(a,b,Vector(0,0,3),a.bodies[14],b.bodies[14],w.now)
touch(a,b) advance()
assert(P.of[a] and P.of[a].hand==1,'bounded choice between contact points')
P.of[a].p.facts.lying=false advance()
assert(not next(P.of),'loss of support')
a,p=actor(0) b,q=actor(2,'out')
p.poseL=true
touch(a,b) advance()
assert(not P.Target(a,w.now),'an authored hand cannot be reassigned')
advance(.12) touch(a,b) advance(.06)
assert(not next(P.of),'a second contact cannot take an authored hand')
a,p=actor(0) b,q=actor(2,'out')
touch(a,b) advance() h=P.of[a]
p.over=true P.Plain(p,w.now,1) p.over=nil P.Plain(p,w.now+.1,1)
assert(h.tried and not h.layer,'a lost slot cannot replay support')
P.Release(a)
-- The actor falling across the other one can report pelvis/hand and
-- torso contacts before a reachable forearm. The supported person's
-- free arm must see the later contact regardless of callback direction.
local good=Vector(1,-13,42)
local cluster={
 {7,0,Vector(0,-21,38)}, {2,10,Vector(0,0,48)},
 {1,11,Vector(0,0,44)}, {6,1,good},
}
local function clusterTouch(a,b,order,reverse)
 for _,i in ipairs(order) do
  local item=cluster[i]
  local pa,pb=a.bodies[item[1]],b.bodies[item[2]]
  if reverse then P.Touch(b,a,item[3],pb,pa,w.now)
  else P.Touch(a,b,item[3],pa,pb,w.now) end
 end
end
for _,reverse in ipairs({true,false}) do
 for _,order in ipairs({{1,2,3,4},{4,3,2,1},{2,1,4,3}}) do
  a,p=actor(0) b,q=actor(2) q.facts.lying=false
  clusterTouch(a,b,order,reverse)
  assert(#P.of[a].points<=3,'only three distinct bone pairs')
  advance(.06) h=P.of[a]
  assert(h and h.a==a and h.hand==1 and h.pa==a.bodies[6],'the supported arm sees the fourth contact')
  local role=h.a q.facts.lying=true p.facts.lying=false
  advance(.06) touch(a,b) advance(.08)
  assert(role==a and not P.of[a],'a lost support cannot swap initiators')
 end
end
-- A new observation can find support after the brief first impact.
-- It cannot revive a failed observation alone or reassign a committed hand.
a,p=actor(0) b,q=actor(2,'out')
p.facts.lying=false touch(a,b) advance(.06)
assert(P.of[a] and not P.Target(a,w.now) and #P.of[a].points==0,'no hand before support')
p.facts.lying=true advance(.12)
assert(not P.Target(a,w.now),'an old observation alone cannot start a reach')
touch(a,b) advance(.06)
assert(P.Target(a,w.now) and P.of[a].hand==1,'fresh supported contact gets a second look')
P.Release(a)
touch(a,b) advance(.12)
assert(not next(P.of),'claimed hand keeps the cooldown')
a,p=actor(0) b,q=actor(2,'out')
p.facts.lying=false touch(a,b) advance(.06)
p.facts.lying=true q.generation=q.generation+1 advance(.12) touch(a,b) advance(.06)
assert(not next(P.of),'a new partner binding is not the old contact')
a,p=actor(0) b,q=actor(2,'out')
p.facts.lying=false touch(a,b) advance(.06)
b.valid=false advance(.06)
assert(not next(P.of),'gone partner expires during collection')
a,p=actor(0) b,q=actor(2,'out')
p.facts.lying=false touch(a,b) advance(.06)
p.facts.lying=true advance(.5)
assert(not next(P.of),'unconfirmed contact expires')
a,p=actor(0) b,q=actor(2,'out')
p.facts.lying=false touch(a,b) advance(.06) advance(.12) touch(a,b) advance(.06)
assert(not next(P.of),'two failed samples finish the attempt')
p.facts.lying=true
for i=1,12 do touch(a,b) advance(.25) end
assert(not next(P.of),'continuing contact does not loop')
-- A brush while somebody carries one of them is no contact of theirs. It
-- starts no quiet interval and extends none, whichever of the two is held.
for _,mode in ipairs({'beam','hand','other'}) do
 a,p=actor(0) b,q=actor(2)
 if mode=='hand' then function b:IsPlayerHolding() return self.carried end b.carried=true
 elseif mode=='beam' then q.heldBy=ply else p.heldBy=ply end
 for i=1,4 do touch(a,b) advance() end
 assert(not next(P.of) and not p.braceAfter and not q.braceAfter,'no cooldown while held: '..mode)
 p.heldBy,q.heldBy,b.carried=nil,nil,nil
 touch(a,b) advance()
 assert(P.of[a] and P.of[a].hand==1,'released at once, they can steady each other: '..mode)
 P.Release(a)
 local till=p.braceAfter
 q.heldBy=ply advance(.5) touch(a,b)
 assert(till>w.now and p.braceAfter==till and q.braceAfter==till,'a held touch leaves a running interval alone: '..mode)
 q.heldBy=nil advance(.5) touch(a,b)
 assert(not next(P.of) and p.braceAfter==w.now+2.5,'a free touch extends it: '..mode)
end
-- A dense manifold has bounded geometry collection and no visibility
-- queries in a physics callback. Repeated reports for a single pair of
-- bones can improve its point without retaining additional candidates.
a,p=actor(0) b,q=actor(2,'out')
local lookups,traces=0,0
local get,trace=a.GetPhysicsObjectNum,util.TraceLine
function a:GetPhysicsObjectNum(i) lookups=lookups+1 return get(self,i) end
util.TraceLine=function(t) traces=traces+1 return trace(t) end
for i=1,500 do clusterTouch(a,b,{1,2,3,4},i%2==0) end
assert(#P.of[a].points==3 and lookups<=6 and traces==0,'bounded candidate geometry')
advance(.06)
assert(P.of[a].hand==1 and traces<=14,'bounded visibility checks')
P.Release(a)
local before=lookups+traces
for i=1,200 do advance(.06) end
assert(before==lookups+traces,'no idle geometry or obstruction checks')
util.TraceLine=trace
a,p=actor(0) b,q=actor(2,'out')
P.Touch(a,b,Vector(0,-22,38),a.bodies[6],b.bodies[2],w.now)
P.Touch(a,b,good,a.bodies[6],b.bodies[2],w.now)
assert(#P.of[a].points==1,'one point per pair of bones')
advance(.06)
assert(P.of[a].hand==1,'more useful observation on the same surface')
P.Release(a)
io.write('PASS pairs\n')

-- On a driven carrier the same decision goes exclusively to the existing
-- IK arm. Releasing a claim may not reset an intervening higher priority aim.
local rig=makeRig()
a,p=actor(0) b,q=actor(2,'out')
local st={ent=a,bodies=a.bodies,rig=rig,bind=assert(active.Bind(rig)),phase='floor'}
active.Driven()[a]=st
p.driven=true
local o=active.Muscles.New() active.Muscles.Weigh(st,o)
assert(active.Muscles.Read(st,o))
local joints=active.Moves.Joints(st.bind,st.rig)
active.Burden.Contact(st,{HitPos=Vector(1,-13,42)},2,false,b,b.bodies[2])
advance()
assert(active.Burden.Paired(st))
assert(active.Burden.Brace(st,w.now,o,joints,1,.015))
assert(not active.Burden.Brace(st,w.now,o,joints,2,.015))
assert(o.limbs[1].x and not o.limbs[2].x)
active.Burden.Together(st)
assert(not next(P.of) and not o.limbs[1].x,'release resets just the owned aim')
advance(3) touch(a,b) advance()
assert(active.Burden.Brace(st,w.now,o,joints,1,.015))
o.limbs[1].x=111
life.ForgetBurden(b)
assert(o.limbs[1].x==111 and not next(P.of),'a replacement aim survives')
-- No load motor can move a hand held by the player or under the box.
-- Run the same attempt at two different tick rates. Reaction momentum
-- must be balanced and no body may receive a late correction at release.
st.muscle=o o.kind='lie'
for _,rate in ipairs({66,120}) do
 local load={by=light,kind='thing',mass=12,weight=70,body=6,at=Vector(1,-13,42),
             since=w.now,pinned={[1]=true},limbs={[1]=12},live=true}
 local peak,net=0,0
 for step=1,rate*6 do
  w.now=w.now+1/rate
  for _,ph in pairs(a.bodies) do ph.vel,ph.spin=Vector(),Vector() end
  assert(active.Burden.Press(st,w.now,1/rate,load,1))
  assert(not o.limbs[1].x,'pinned limb')
  local total=Vector()
  for _,ph in pairs(a.bodies) do total=total+ph.vel*ph.mass end
  net=math.max(net,total:Length())
  peak=math.max(peak,o.limbs[2].k or 0)
 end
 assert(peak>.12 and net<.01,'bounded attempt and balanced reactions at '..rate..' Hz')
 assert(not o.limbs[2].x and o.press.state=='given','no residual request')
 active.Burden.Over(st)
 assert(not o.press and not o.sees and not o.limbs[2].x)
end
local held={by=light,kind='thing',mass=12,body=2,at=Vector(1,0,42),since=w.now-.7}
for _,flag in ipairs({'manualSleep','manualPassive','terminal'}) do
 p.m[flag]=true active.Burden.Press(st,w.now,.015,held,1)
 assert(o.press.state=='given' and not o.limbs[1].x and not o.limbs[2].x,flag)
 p.m[flag]=nil active.Burden.Over(st)
end
w.set('mmdhl_active_ragdoll_ground_writhe',0)
active.Burden.Press(st,w.now,.015,held,1)
assert(o.press.power==0,'writhe disabled')
io.write('PASS driven\n')

-- Rebuilding one supporting part between two nearby reports must not claim an
-- old point, compare a retired physics object or invent a pin.
do
 local checked={__eq=function(x,y)
  assert(x.valid and y.valid,'retired physics comparison')
  return rawequal(x,y)
 end}
 local a,b=actor(0),actor(2)
 local point=Vector(1,-13,42)
 local torso=setmetatable(a.bodies[2],checked)
 local old=setmetatable(b.bodies[2],checked)
 P.Touch(a,b,point,torso,old,w.now)
 local fresh=setmetatable(w.prop(8).phys,checked)
 part(b,fresh)
 b.bodies[2],old.valid=fresh,false
 P.Touch(a,b,point,torso,fresh,w.now+.01)
 assert(P.of[a] and #P.of[a].points==1 and P.of[a].points[1].pb==fresh)
 P.Release(a)
 local first,second=box(70),box(60)
 first.phys.motion,second.phys.motion=false,false
 setmetatable(first.phys,checked)
 setmetatable(second.phys,checked)
 second.phys.valid=false
 torso.contacts={hit(first,1800,45,Vector(1,0,0)),hit(second,1300,45,Vector(-1,0,0))}
 local load=sample(a)
 assert(not load or not load.blocked)
end

-- If a representative disappears before the simulation clock advances,
-- re-read the remaining manifold, including an unchanged sleeping support.
do
 local a=actor(0)
 local fallen,shifted,still=box(70),box(8),box(5)
 local chest,arm=a.bodies[2],a.bodies[6]
 chest.contacts={hit(fallen),hit(shifted),hit(still)}
 near(sample(a).mass,83)
 function fallen.phys:GetFrictionSnapshot() error('retired prop read twice') end
 fallen.phys.valid,fallen.valid=false,false
 still.phys.asleep=true
 chest.contacts={} arm.contacts={hit(shifted)}
 local remaining=assert(life.Burden(a))
 near(remaining.mass,13) near(remaining.regions[2],5) near(remaining.regions[6],8)
 assert(remaining.by==shifted and not remaining.blocked)
end

-- A hand target can be read before the next 50 ms contact check.
do
 local a,b=actor(0),actor(2,'out')
 touch(a,b) advance(.06)
 local h=assert(P.Target(a,w.now))
 h.pb.valid=false
 assert(not P.Target(a,w.now+.01) and not P.of[b],'no hand on a retired support')
end
