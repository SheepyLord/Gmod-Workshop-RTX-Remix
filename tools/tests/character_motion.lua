-- Reuse the active server/client fixtures. Exercise the actual drive, grip and transition code.
local launch,stand=assert(loadfile(arg[3]))()
local function near(a,b,eps)
 assert(math.abs(a-b)<(eps or .00001),tostring(a)..' vs '..tostring(b))
end
local function scene(dt,drive)
 local w=launch('server',true,{drive=drive~=false})
 w.ground=0
 w.set('mmdhl_active_ragdoll',1)
 engine.TickInterval=function() return dt end
 engine.TickCount=function() return math.floor(w.now/dt+.5) end
 local A=w.M
 local rag=w.ragdoll()
 assert(A.Wake(rag,NULL))
 local st=A.Driven()[rag]
 w.poseAt=stand(A,rag,st,0)
 st.phase,st.onFeet,st.trunk,st.upright='react',true,1,1
 w.states[st.id]={[A.S.balancing]=1}
 local line=util.TraceLine
 util.TraceLine=function(t)
  local r=line(t)
  if t.mask~=MASK_WATER then
   r.HitNormal=w.slope or Vector(0,0,1)
   if w.gone or r.HitPos.z<t.endpos.z or r.HitPos.z>t.start.z then r.Hit=false end
  end
  return r
 end
 for i=0,17 do
  local p=rag.bodies[i]
  function p:GetFrictionSnapshot() return self.contacts or {} end
  function p:GetVelocityAtPoint() return self.vel end
 end
 return w,A,st,rag
end
local function finish(w)
 assert(not w.errors,w.errors)
 w.set('mmdhl_active_ragdoll',0)
 assert(not w.errors,w.errors)
end

-- The height correction needs real contact after a settled stance. A
-- neighbouring floor can guide a step without lifting a swinging foot.
local function seating(dt)
 local w,A,st,rag=scene(dt)
 w.ground=-.4
 local left,right=rag.bodies[14],rag.bodies[17]
 local function platform()
  local deck=w.prop(300)
  function deck:GetMoveType() return MOVETYPE_PUSH end
  function deck.phys:GetEntity() return deck end
  function deck.phys:GetVelocityAtPoint() return self.vel end
  return deck
 end
 local deck=platform()
 w.groundEntity=deck
 st.quietAt=w.now
 local function contact(e,y,z)
  if not e then return {} end
  return {{Other=e.phys,ContactPoint=Vector(0,y,z or 0),Normal=Vector(0,0,1),NormalForce=0,FrictionCoefficient=.8}}
 end
 local function sample(l,r,lz,rz)
  left.contacts,right.contacts=contact(l,-3,lz),contact(r,3,rz)
  w.advance(dt)
  assert(A.Drive.Before(st,w.now))
  return w.last('Sync')[14]
 end
 local function settle(contactsOnly)
  st.quietAt=w.now
  for _=1,math.ceil((A.SETTLE_TIME+.1)/dt) do sample(deck,deck) end
  assert(sample(deck,deck)==true,'two stationary soles after the quiet interval')
  if not contactsOnly then assert(sample(nil,nil)==false,'two floor rays with no foot contacts') end
 end
 for _=1,math.floor(.5/dt) do assert(sample(deck,deck)==nil) end
 assert(sample(nil,nil)==nil,'omit during initial calibration')
 st.quietAt=w.now-2
 assert(sample(deck,deck)==nil,'one new sample cannot calibrate')
 settle(true)
 -- A separating foot can retain a contact point over an inch above
 -- the traced plate. An unmoved plate still has the same top.
 assert(sample(deck,deck,.07,.45)==true,'diverging contact points after calibration')
 assert(sample(deck,nil,.68)==true,'the last contact can move with the boot')
 assert(sample(nil,nil)==false,'both rays still locate the calibrated top')
 w.ground=-4
 assert(sample(nil,nil)==nil,'a lower surface on the same prop')
 w.ground=-.4
 assert(sample(deck,deck,.07,.45)==nil,'uneven contacts cannot start calibration')
 settle()
 st.quietAt=nil
 assert(sample(deck,nil)==true and sample(nil,deck)==true,'either contact counts, even at zero normal force')
 assert(sample(nil,nil)==false,'retain a known floor throughout the recovery step')
 local snaps=left.GetFrictionSnapshot
 left.GetFrictionSnapshot=function() return nil end
 assert(sample(nil,nil)==nil,'missing contact observation')
 left.GetFrictionSnapshot=nil
 assert(sample(nil,nil)==nil,'legacy host with no snapshots')
 left.GetFrictionSnapshot=snaps
 assert(sample(nil,nil)==nil)
 settle()
 left.GetFrictionSnapshot=function() return {{Other=NULL}} end
 assert(sample(nil,nil)==nil,'retired or incomplete snapshot')
 left.GetFrictionSnapshot=snaps
 settle()
 local retired=platform()
 retired.valid=false
 assert(IsValid(retired.phys) and sample(retired,nil)==nil and not st.support.left.checked,
  'a still-valid collider on a retired owner leaves the sample incomplete')
 settle()
 left.GetFrictionSnapshot=function()
  local rows={}
  for i=1,13 do rows[i]={Other=deck.phys,ContactPoint=Vector(),Normal=Vector(1,0,0)} end
  return rows
 end
 assert(sample(nil,nil)==nil,'the contact list exceeded the sampling budget')
 left.GetFrictionSnapshot=snaps
 settle()
 w.advance(dt*3)
 assert(sample(nil,nil)==nil,'a gap in observations ends the calibration')
 settle()
 w.ground=.2
 assert(sample(nil,nil)==nil,'a ray that starts below the floor is inconclusive')
 w.ground=-.4
 settle()
 w.slope=Vector(.17,0,.985)
 assert(sample(nil,nil)==nil,'a grade is not a flat patch')
 w.slope=nil
 settle()
 deck.phys.vel=Vector(21,0,0)
 assert(sample(nil,nil)==nil,'moving receivers use the previous calculation')
 deck.phys.vel=Vector()
 assert(sample(nil,nil)==nil)
 -- Stale zero velocities are possible on the substep following a move.
 settle(true)
 deck.phys.pos.z=deck.phys.pos.z-.5
 w.ground=-.9
 assert(sample(nil,nil)==nil,'a silent vertical move invalidates the old surface')
 w.ground=-.4
 settle()
 left.pos.z=left.pos.z+2 right.pos.z=right.pos.z+2
 deck.phys.pos.x=deck.phys.pos.x+.5
 assert(sample(nil,nil)==nil and not st.support.grounded,'travel while both feet are up')
 left.pos.z=left.pos.z-2 right.pos.z=right.pos.z-2
 settle()
 deck.phys.ang.y=deck.phys.ang.y+5
 assert(sample(deck,deck)==nil,'the plate rotated without reporting angular motion')
 deck.GetMoveType=function() return MOVETYPE_VPHYSICS end
 deck.phys.motion=false
 settle(true)
 deck.phys.pos.z=deck.phys.pos.z-.5
 w.ground=-.9
 assert(sample(nil,nil)==nil,'a repositioned frozen prop cannot retain the calibration')
 w.ground=-.4
 settle()
 local other=platform()
 w.groundEntity=other
 assert(sample(nil,nil)==nil,'no carry-over to another plate')
 w.groundEntity=deck
 settle()
 assert(sample(deck,other)==nil,'distinct receivers')
 w.groundEntity=other
 assert(sample(nil,nil)==nil)
 deck=other
 settle()
 local old=deck.phys
 old.valid=false
 deck.phys=platform().phys
 function deck.phys:GetEntity() return deck end
 assert(sample(nil,nil)==nil,'the same entity has a new collider')
 settle()
 for _,field in ipairs({'held','drag','externalGrip','externalPin','inWater','swim','rolling','blendAt','gesture','shotMotion'}) do
  st[field]=true
  assert(sample(nil,nil)==nil,field)
  st[field]=nil
  assert(sample(nil,nil)==nil,'recalibrate after '..field)
  settle()
 end
 local ply=w.player()
 hook.Run('OnPhysgunPickup',ply,rag)
 assert(st.stockHolder==ply)
 hook.Run('PhysgunDrop',ply,rag)
 assert(not st.stockHolder and sample(nil,nil)==nil,'stock hold and release in one tick')
 settle()
 A.Drive.Grip(st,7)
 A.Drive.Ungrip(st)
 assert(sample(nil,nil)==nil,'a grip acquired and thrown between samples')
 settle()
 A.Drive.Support(st,true)
 sample(deck,deck)
 A.Drive.Support(st,false)
 local observed=w.called('Observe')
 sample(nil,nil)
 assert(w.called('Observe')==observed+1,'the release still observes the throw')
 assert(sample(nil,nil)==nil)
 settle()
 for _,mode in ipairs({A.LEG_SOURCE,A.LEG_OFF}) do
  A.Drive.LegContacts(st,mode)
  assert(sample(deck,deck)==nil and sample(nil,nil)==nil)
 end
 A.Drive.LegContacts(st,A.LEG_INTERNAL)
 assert(sample(nil,nil)==nil)
 settle()
 st.selfPairs={}
 assert(sample(nil,nil)==nil,'authored collision policy')
 st.selfPairs=nil
 assert(sample(nil,nil)==nil)
 settle()
 A.Drive.Sync(st,false)
 A.Drive.Sync(st,true)
 assert(sample(nil,nil)==nil,'a new hosted interval starts uncalibrated')
 settle()
 st.kind='npc'
 assert(sample(nil,nil)==nil,'a different owner uses the existing support path')
 st.kind='dummy'
 settle()
 w.groundEntity=nil
 assert(sample(nil,nil)==nil,'an unknown owner supplies no evidence')
 deck=platform()
 deck.world=true
 w.groundEntity=deck
 settle()
 assert(sample(deck,deck,.07,.45)==nil,'the world can include a stair between two contacts')
 settle()
 w.ground=-.65
 assert(sample(nil,nil)==nil,'a later ray differs from the first measured floor')
 settle()
 assert(sample(nil,nil)==false,'allow the measured skin between contact point and first ray')
 w.gone=true
 assert(sample(nil,nil)==nil)
 w.gone=nil
 settle(true)
 w.ground=-4
 assert(sample(nil,nil)==nil,'even the first ray must reject a lower stair on the same world')
 finish(w)
end

local function platform(dt)
 local w,A,st,rag=scene(dt)
 local deck=w.prop(300)
 deck.GetMoveType=function() return MOVETYPE_PUSH end
 local speed=0
 deck.phys.GetEntity=function() return deck end
 deck.phys.GetVelocityAtPoint=function(_,at) return Vector(speed-at.y*.02,0,0) end
 local mu=.3
 for _,i in ipairs({14,17}) do
  local p=st.bodies[i]
  p.contacts={{Other=deck.phys,NormalForce=240,ContactPoint=p.pos-Vector(0,0,3),
   Normal=Vector(0,0,-1),FrictionCoefficient=mu}}
 end
 -- A fresh frame is optional. Quiescent static support sends none.
 local function read(v)
  for i=0,17 do rag.bodies[i].vel=Vector(v,0,0) end
  w.advance(dt)
  assert(A.Drive.Before(st,w.now))
  return w.last('Sync')[11]
 end
 assert(not read(0))
 local last=0
 for n=1,math.floor(.8/dt) do
  speed=math.min(n*dt*100,30)
  local x=assert(read(last))
  assert(math.abs(x-last)<=mu*600*dt+.0001)
  last=x
 end
 near(last,30,.01)
 local s=st.support
 assert(s.grounded and s.left.kind=='contact' and s.right.kind=='contact' and s.left.weight>.95)
 assert(s.left.normal.z>0 and s.left.v.x~=s.right.v.x and s.margin>0)
 -- Too little friction, an external impulse or two different decks prevent transport.
 st.bodies[14].contacts[1].FrictionCoefficient=0
 assert(not read(last))
 st.bodies[14].contacts[1].FrictionCoefficient=mu
 assert(not read(55))
 assert(read(0)>0)
 st.bodies[17].contacts=nil
 assert(not read(0))
 assert(st.support.left.loaded and st.support.right.kind=='sole')
 -- The walking limit may be disabled. Losing the floor still ends balance.
 w.set('mmdhl_active_ragdoll_step_limit',0)
 st.bodies[14].contacts=nil
 w.gone=true
 local falls=w.called('CatchFall')
 for n=1,math.ceil(.4/dt) do assert(not read(0)) end
 assert(not st.support.grounded and st.patch.broke and st.releaseTerrain and w.called('CatchFall')==falls+1)
 A.World.Raise(st,0)
 assert(st.releaseTerrain and not w.last('World')[13],'a lift change cannot consume a terrain refresh')
 A.World.Sample(st,0,0,40,w.now)
 assert(not st.releaseTerrain and w.last('World')[13]==true)
 A.World.Sample(st,0,0,40,w.now)
 assert(not w.last('World')[13],'the foot contact release is one shot')
 w.gone=nil
 w.slope=Vector(.94,0,.34)
 assert(not read(0) and not st.support.grounded)
 w.slope=Vector(.27,0,.96)
 read(0)
 assert(st.support.grounded)
 -- Capture leaves the feet at speed. A reachable step stays the native controller's.
 read(70)
 assert(st.support.margin<0)
 assert(not A.Support.Blocked(st,st.support,w.now) and st.support.step)
 w.gone=true
 for i=1,4 do w.advance(.09) if A.Support.Blocked(st,st.support,w.now) then break end end
 assert(st.support.checkStep>w.now+.5)
 finish(w)
end

-- A kinematic receiver can advance on a shorter clock. Three generated
-- displacement samples average 16 in/s. The last substep speeds do not.
local function shadow(dt)
 local w,A,st,rag=scene(dt)
 local deck=w.prop(500)
 function deck:GetMoveType() return MOVETYPE_PUSH end
 local speed,spin=0,.2
 local function attach()
  local ph=deck.phys
  ph.pos=Vector()
  function ph:GetEntity() return deck end
  function ph:GetVelocityAtPoint(at) return Vector(speed-at.y*spin,0,0) end
  for _,i in ipairs({14,17}) do
   rag.bodies[i].contacts={{Other=ph,NormalForce=200,ContactPoint=Vector(0,i==14 and -3 or 3,0),
    Normal=Vector(0,0,-1),FrictionCoefficient=.8}}
  end
 end
 attach()
 local velocity=0
 local function read(measured,reported,elapsed)
  speed=reported
  deck.phys.pos.x=deck.phys.pos.x+measured*dt
  for i=0,17 do rag.bodies[i].vel=Vector(velocity,0,0) end
  w.advance(elapsed or dt)
  assert(A.Drive.Before(st,w.now))
  local frame=w.last('Sync')[11]
  if frame then assert(math.abs(frame-velocity)<=.55*600*dt+.00001) end
  velocity=frame or 0
  return frame
 end
 assert(not read(0,0))
 local history=st.support.ride
 -- A stationary pivot must not inherit the origin's linear velocity.
 spin=1 deck.velocity=Vector(3,0,0)
 for i=1,8 do read(3,3) end
 near(st.support.left.v.x,6) near(st.support.right.v.x,0) near(velocity,3)
 -- A shadow reporting only rotation does not override measured travel.
 spin=.2 deck.velocity=Vector(16,0,0)
 for i=1,10 do read(16,0) end
 near(st.support.left.v.x,16.6) near(st.support.right.v.x,15.4) near(velocity,16)
 for i=1,54 do read(i%3==1 and 0 or 24,24) end
 near(velocity,16)
 -- The last reported velocity can persist after the deck has stopped.
 for i=1,12 do read(0,16) end
 near(velocity,0)
 deck.velocity=Vector()
 for i=1,6 do read(0,0) end
 if dt==.015 then
  -- A coherent deck retains exactly the current input, including acceleration.
  for i=1,96 do
   local target=20*math.sin(i*.12)
   near(read(target,target),target)
   assert(not history.shiftX)
  end
 else
  local advance,last={9.875,19.4,18.725},{19.75,25.875,7.5}
  for n=1,72 do
   local j=(n-1)%3+1
   local x=read(advance[j],last[j])
   if n>3 then
    near(x,16)
    local s=st.support
    near(s.left.v.x,16.6) near(s.right.v.x,15.4)
    near(s.left.slip,.6) near(s.right.slip,.6)
    near(s.v.x,16)
    assert(s.ride==history)
   end
  end
  -- Some path controllers report no translation at all.
  for i=1,16 do read(-11,0) end
  near(velocity,-11)
  for i=1,5 do read(0,0) end
  near(velocity,0)
  -- A teleport or missed tick must never become transport.
  assert(not read(1000,14) and st.support.discontinuous)
  assert(not read(0,0))
  assert(not read(12,12,dt*3) and st.support.discontinuous)
  deck.phys=w.prop(800).phys
  assert(not read(5,5) and st.support.discontinuous,'stale physics object')
  attach()
  assert(not read(0,0))
  for i=1,7 do read(11,0) end
  near(velocity,11)
  -- A valid mover can replace its physics shadow between two readings.
  -- The engine rejects an equality comparison against the previous one.
  local function validEquality(a,b)
   assert(a.valid and b.valid,'comparison with retired physics shadow')
   return rawequal(a,b)
  end
  local checked={__eq=validEquality}
  local previous=setmetatable(deck.phys,checked)
  deck.phys=setmetatable(w.prop(900).phys,checked)
  previous.valid=false
  attach()
  assert(not read(6,6) and st.support.discontinuous,'replaced but still standing on the same mover')
  for i=1,7 do read(11,0) end
  near(velocity,11)
  rag.bodies[14].contacts=nil w.gone=true
  assert(not read(11,0) and not st.support.ride.phys)
  attach() w.gone=false
  read(0,0)
  assert(not history.shiftX and math.abs(velocity)<=.6,'only rotation survives a fresh contact')
  near(st.support.left.v.x,.6) near(st.support.right.v.x,-.6)
 end
 -- A friction snapshot may survive removal of the shadow's owner.
 deck.valid=false w.gone=true
 local falls=w.called('CatchFall')
 for i=1,math.ceil(.4/dt) do read(0,0) end
 assert(not st.support.grounded and not st.support.left.phys and w.called('CatchFall')==falls+1,'deleted mover')
 finish(w)
end

-- One missed sample must not end a ride. By then the body has the deck's speed,
-- which is over the limit for a body that has still to be carried along.
local function missed(dt)
 local w,A,st,rag=scene(dt)
 local deck=w.prop(500)
 function deck:GetMoveType() return MOVETYPE_PUSH end
 function deck.phys:GetEntity() return deck end
 local speed=Vector()
 function deck.phys:GetVelocityAtPoint() return speed end
 local rows={{Other=deck.phys,NormalForce=200,ContactPoint=Vector(),Normal=Vector(0,0,1),FrictionCoefficient=.8}}
 local step=.55*600*dt
 local function read(v,lost)
  deck.phys.pos=deck.phys.pos+speed*dt
  for i=0,17 do rag.bodies[i].vel=v end
  for _,i in ipairs({14,17}) do rag.bodies[i].contacts=not lost and rows or nil end
  w.gone=lost
  w.advance(dt)
  assert(A.Drive.Before(st,w.now))
  local sync=w.last('Sync')
  return sync[11] and Vector(sync[11],sync[12],sync[13])
 end
 local function is(frame,want) near(frame.x,want.x) near(frame.y,want.y) near(frame.z,0) end
 for _,ride in ipairs({{Vector(1,0,0),16},{Vector(-.8,.6,0),40}}) do
  local way,top=ride[1],ride[2]
  speed=Vector() for n=1,20 do read(Vector()) end
  speed=way*top
  local v=Vector()
  for n=1,math.ceil(top/step) do v=assert(read(v)) end
  is(v,speed)
  for _,later in ipairs({1,1,30}) do
   for n=1,later do is(assert(read(speed)),speed) end
   assert(not read(speed,true) and not st.support.platform)
   is(assert(read(speed),'the ride goes on after one missed sample'),speed)
  end
  st.support.platform=nil st.support.frame:Zero()
  is(assert(read(speed),'or when only the host lost the frame'),speed)
  -- What the body has of the speed is not to be given to it again. The rest keeps its limit.
  for _,has in ipairs({0,.5}) do
   read(speed*has,true)
   is(assert(read(speed*has)),way*math.min(top,top*has+step))
  end
  -- Its own pace on the deck is no reason to leave it behind. A run is.
  local side=Vector(way.y,-way.x,0)
  for _,pace in ipairs({way*10,side*10}) do read(speed+pace,true) is(assert(read(speed+pace)),speed) end
  for _,pace in ipairs({way*14,side*14,way*(-top-14)}) do read(speed+pace,true) assert(not read(speed+pace)) end
 end
 finish(w)
end

-- A lift can keep the speed of its last trip after it has stopped. From the second sample on
-- its place and its turn say that it stands still, also to someone who meets it only now.
local function stale(dt)
 -- Its entity alone reports it, or its physics shadow too.
 for _,both in ipairs({false,true}) do
  local w,A,st,rag=scene(dt)
  local lift=w.prop(500)
  function lift:GetMoveType() return MOVETYPE_PUSH end
  function lift.phys:GetEntity() return lift end
  lift.velocity=Vector(40,0,0)
  function lift.phys:GetVelocityAtPoint() return both and lift.velocity or Vector() end
  local function read(lost,travel,turn)
   lift.phys.pos.x=lift.phys.pos.x+(travel or 0)*dt
   lift.phys.ang.y=lift.phys.ang.y+(turn or 0)
   for _,i in ipairs({14,17}) do
    rag.bodies[i].contacts=not lost and {{Other=lift.phys,NormalForce=200,ContactPoint=Vector(),Normal=Vector(0,0,1),FrictionCoefficient=.8}} or nil
   end
   w.gone=lost
   w.advance(dt)
   assert(A.Drive.Before(st,w.now))
   return w.last('Sync')[11]
  end
  for _=1,2 do
   read()
   for n=1,6 do
    near(read() or 0,0)
    near(st.support.left.v.x,0) near(st.support.right.v.x,0) near(st.support.v.x,0)
   end
   read(true)
  end
  -- It turns, or sets off again: then the report counts as before.
  read() read(false,0,2)
  near(st.support.v.x,40)
  read(true) read() near(read() or 0,0)
  lift.velocity=Vector(16,0,0)
  for n=1,8 do read(false,16) end
  near(st.support.v.x,16)
  finish(w)
 end
end

-- The floor disappears right after the ground was sampled. That sample shows the old floor,
-- however new it is.
local function vanished(dt)
 local w,A,st,rag=scene(dt)
 local floor=w.prop(100)
 floor.phys.motion=false
 function floor.phys:GetEntity() return floor end
 for _,i in ipairs({14,17}) do
  rag.bodies[i].contacts={{Other=floor.phys,NormalForce=200,ContactPoint=Vector(),Normal=Vector(0,0,1),FrictionCoefficient=.8}}
 end
 for n=1,4 do w.advance(dt) w.tick() end
 assert(st.support.grounded)
 local hips=st.hips
 A.World.Sample(st,hips.x,hips.y,hips.z,w.now)
 local taken,at=w.called('World'),w.now
 for _,i in ipairs({14,17}) do rag.bodies[i].contacts=nil end
 w.gone=true floor.valid=false
 repeat w.advance(dt) w.tick() until st.releaseTerrain or w.now-at>1
 assert(st.releaseTerrain and st.patch.broke and w.called('World')==taken and w.now-at<A.PATCH_EVERY-dt)
 -- (The end of a muscle hold can ask for its age before that.)
 local old=A.PatchStale(st.patch,hips.x,hips.y,hips.z,w.now)
 w.advance(dt) w.tick()
 assert(w.called('World')>taken and w.last('World')[13]==true and not st.releaseTerrain,'the next tick takes the ground again')
 assert(old,'its age is that of no sample')
 finish(w)
end

local function moment()
 local w,A,st,rag=scene(.015)
 w.set('mmdhl_active_ragdoll_leg_self_collision',1)
 local p,q=rag.bodies[17],rag.bodies[14]
 p.pos,q.pos=Vector(0,0,3),Vector(4,0,3)
 p.ang,q.ang=Angle(),Angle()
 p.mass,q.mass=2,2
 p.inertia,q.inertia=Vector(.004,.004,.004),Vector(.004,.004,.004)
 p.contacts={{Other=q,Normal=Vector(1,0,0),ContactPoint=Vector(2,2,3)}}
 w.N.Lead=function(id,out)
  for i=1,126 do out[i]=0 end
  out[17*7+1],out[14*7+1]=10,-10
  return true
 end
 assert(st.legEnabled and A.Drive.After(st,.015))
 near(p.vel.x+q.vel.x,0)
 near(p.spin.z+q.spin.z,0)
 -- Impulse in kg in/s, 2 inch arm and the principal inertia in kg m².
 local impulse=2*(10-p.vel.x)
 near(.004*math.rad(p.spin.z),2*impulse*.0254^2)
 near(p.vel.x-q.vel.x-2*math.rad(p.spin.z-q.spin.z),1)
 finish(w)
end

local function freeze()
 for _,drive in ipairs({true,false}) do
  local w=launch('server',true,{drive=drive})
  w.set('mmdhl_active_ragdoll',1)
  local rag=w.ragdoll()
  rag.bodies[6]:EnableMotion(false)
  local ok=w.M.Wake(rag,NULL)
  assert((ok==true)==drive)
  assert(not rag.bodies[6]:IsMotionEnabled())
  if ok then
   assert(not w.M.Support.Free(w.M.Driven()[rag],1))
   w.advance(.015) w.tick()
  end
  finish(w)
  assert(not rag.bodies[6]:IsMotionEnabled())
 end
end

local function unsupported()
 local w,A,st,rag=scene(.015)
 st.phase='floor'
 st.bodies[2].pos.x=10
 A.Muscles.Begin(st,'lie',w.now)
 A.Ground.Beside=function() return 1 end
 A.World.GroundUnder=function() return nil end
 local floor=w.prop(100)
 floor.phys.motion=false
 floor.phys.GetEntity=function() return floor end
 local hand=rag.bodies[7]
 hand.contacts={{Other=floor.phys,ContactPoint=hand.pos-Vector(0,0,1),Normal=Vector(0,0,1),FrictionCoefficient=.31}}
 local z,limit=A.Support.Traction(st)
 near(z,hand.pos.z-1) near(limit,.31*600)
 hand.contacts=nil
 assert(not A.Support.Traction(st))
 assert(not A.Ground.Aside(st,w.now,.015,1,{aside=true,at=w.now-.2}))
 assert(not A.Ground.Crawl(st,w.now,.015,1,60,0))
 for i=0,17 do near(rag.bodies[i].vel:Length(),0) end
 finish(w)
end

local function cross()
 local w,A,st,rag=scene(.015)
 local to={}
 for i=0,17 do
  local n=i*6
  for j=1,6 do to[n+j]=w.poseAt[n+j] end
  to[n+1]=to[n+1]+7
 end
 st.npc=w.entity('npc_citizen',{asset='asset',health=100,full=100})
 st.npcAt=w.now
 assert(A.Ways.Begin(st,'test',to))
 for n=1,4 do w.advance(.015) A.Ways.Tick() end
 assert(A.Ways.Drop(st) and not A.Ways.Drop(st))
 assert(rag.bodies[0].vel.x>1 and rag.bodies[0].vel.x<100)
 assert(rag.bodies[0].motion and rag.bodies[0].collide)
 st.npc=nil
 finish(w)
end

local function glide()
 local w=launch('client',true)
 local G=mmdhl.active.Glide
 local npc=w.entity('npc_citizen',{pos=Vector(0,0,0)})
 local ent=w.entity('prop_ragdoll',{pos=Vector(12,0,0)})
 local who={generation=1,instance=1}
 mmdhl.Characters=function() return {[ent]=who} end
 function npc:IsDormant() return false end
 function ent:IsDormant() return false end
 function ent:SetupBones() end
 function npc:SetupBones() end
 function ent:InvalidateBoneCache() end
 function ent:AddCallback(_,fn) self.build=fn return 1 end
 function ent:RemoveCallback() self.build=nil end
 local matrix=ent.GetBoneMatrix
 function ent:GetBoneMatrix(i)
  local m=matrix(self,i)
  function m:SetTranslation() end
  return m
 end
 function ent:SetBoneMatrix() self.moves=(self.moves or 0)+1 end
 assert(G.Begin(ent,npc))
 w.advance(.14)
 who.generation=2
 ent.build(ent,1)
 assert(not ent.moves)
 assert(G.Begin(ent,npc))
 w.advance(.10)
 assert(ent.build and G.list[ent],'the old timer cannot end the new glide')
 ent.build(ent,1)
 assert(ent.moves==1)
 ent.pos.x=300
 ent.build(ent,1)
 assert(ent.moves==1,'a teleport cancels interpolation')
 w.advance(.20)
 assert(not ent.build and not next(G.list))
end

local function wall()
 local w,A,st,rag=scene(.015)
 local panel=w.prop(90)
 panel.pos=Vector(st.bodies[2].pos.x+12,0,0)
 function panel:WorldToLocal(p) return p-self.pos end
 function panel:LocalToWorld(p) return p+self.pos end
 util.TraceLine=function(t)
  if not panel.valid or t.endpos.x<panel.pos.x then return {Hit=false} end
  local f=(panel.pos.x-t.start.x)/(t.endpos.x-t.start.x)
  return {Hit=true,HitNormal=Vector(-1,0,0),HitPos=t.start+(t.endpos-t.start)*f,Entity=panel}
 end
 local cmd={}
 w.N.Lead(st.id,cmd)
 local function arms()
  w.advance(.055)
  A.Acts.Arms(st,cmd,w.now,.015)
  return st.gesture and st.gesture.targets
 end
 st.bodies[2].vel=Vector(85,0,0)
 st.gun={size='small',kept=true}
 A.Acts.Walls(st,w.now)
 local targets=assert(arms())
 assert(targets[1] and not targets[2])
 local hand=targets[1]
 local y=hand.point.y
 panel.pos.y=panel.pos.y+2
 assert(arms()[1]==hand)
 near(hand.point.y-y,2)
 w.sweepInside=true
 assert(not arms()[1])
 w.sweepInside=false
 assert(arms()[1])
 st.bodies[6]:EnableMotion(false)
 assert(not arms()[1] and not st.reading.limbs[1].x)
 st.bodies[6]:EnableMotion(true)
 panel.valid=false
 assert(not arms()[1])
 st.gun=nil
 st.gesture=nil
 w.set('mmdhl_active_ragdoll_walls',0)
 A.Acts.Walls(st,w.now)
 assert(not st.gesture)
 finish(w)
end

local function grip(dt,body)
 local w,A,st,rag=scene(dt)
 local ply=w.player({weapon=w.entity('weapon_physgun'),keys={[IN_ATTACK]=true}})
 local p=rag.bodies[body]
 local start=p:GetPos()+Vector(1,2,0)
 ply.trace={Entity=rag,PhysicsBone=body,HitPos=start}
 ply.aim=(start-ply:EyePos()):GetNormalized()
 local mass,inertia=p:GetMass(),p:GetInertia()
 p.ratio=.37
 function p:GetBuoyancyRatio() return self.ratio end
 function p:SetBuoyancyRatio(v) self.ratio=v end
 function p:SetMass(m) self.mass=m self.ratio=.99 end
 local pickup=w.hooks.PhysgunPickup['MMDHL.Active']
 assert(pickup(ply,rag)==false)
 local d=assert(st.drag)
 assert(d.grab==body and d.body==body)
 near(p.ratio,.37)
 local at=Vector(d.at)
 for _,mode in ipairs({0,1,2}) do
  w.set('mmdhl_active_ragdoll_leg_self_collision',mode)
  w.advance(dt) w.tick()
  assert(st.drag==d and d.body==body)
  near(at:Distance(d.at),0)
 end
 for i=0,17 do rag.bodies[i].vel=Vector() end
 A.Drive.Support(st,true)
 d.to=p:LocalToWorld(d.at) d.angle=p:GetAngles()
 w.advance(.08) A.Support.Update(st,w.now)
 A.Drive.Hold(st,dt)
 local partial=p.vel.z
 for i=0,17 do rag.bodies[i].pos.z=rag.bodies[i].pos.z+110 rag.bodies[i].vel=Vector() end
 d.to=p:LocalToWorld(d.at)
 w.advance(.08) A.Support.Update(st,w.now)
 A.Drive.Hold(st,dt)
 assert(partial<p.vel.z*.85 and partial>=0,'the loaded feet bear some of the weight')
 local renew=w.called('Renew')
 for i=1,math.ceil(1/dt) do
  for j=0,17 do rag.bodies[j].vel=Vector(52,-33,14) end
  w.advance(dt) w.tick()
 end
 assert(st.carried and not d.walking and w.called('Renew')==renew)
 -- Rotate an off-centre point with no external force. The centre must move
 -- along the chord of this tick's turn, not along a straight tangent.
 for i=0,17 do rag.bodies[i].gravity=false end
 p.spin=Vector(0,0,135) p.vel=Vector() p.ang=Angle()
 d.angle=Angle(0,30,0) d.to=p:LocalToWorld(d.at)
 local lever=d.at-p:GetMassCenter()
 A.Drive.Hold(st,dt)
 local half=math.rad(p.spin.z*dt)*.5
 local rotated=Vector(A.QRot(0,0,math.sin(half),math.cos(half),lever.x,lever.y,lever.z))
 near((p.vel*dt+rotated-lever):Length(),0,.00001)
 -- A release uses an observation of the real motion. Neither ownership nor
 -- the temporary inertial changes may survive it.
 for i=0,17 do rag.bodies[i].vel=Vector(52,-33,14) end
 local observe=w.called('Observe')
 ply.keys[IN_ATTACK]=nil w.advance(dt) w.tick()
 assert(not st.drag and not st.grip and not st.held and w.called('Observe')>observe)
 near(p:GetMass(),mass) near(p:GetInertia():Distance(inertia),0) near(p.ratio,.37)
 p:EnableMotion(false)
 assert(pickup(ply,rag)==false and not st.drag and not p:IsMotionEnabled())
 p:EnableMotion(true)
 finish(w)
end

local function prone(drive,turn)
 local w,A,st,rag=scene(.015,drive)
 A.server.down(st,w.now)
 local hip=Vector(st.bodies[0].pos)
 for i=0,17 do
  local p=st.bodies[i]
  local qx,qy,qz,qw=A.AngleQuat(0,0,turn)
  local d=p.pos-hip
  p.pos=Vector(A.QRot(qx,qy,qz,qw,d.x,d.y,d.z))+Vector(0,0,6)
  p.ang=Angle(A.QuatAngles(A.QMul(qx,qy,qz,qw,A.AngleQuat(p.ang.p,p.ang.y,p.ang.r))))
  p.vel=Vector()
 end
 w.getUp={3,1}
 st.getup=.1 st.quietAt=w.now-1
 return w,A,st,rag
end
local function rise(drive,turn)
 local w,A,st=prone(drive,turn)
 w.sweepInside=true
 w.advance(.015) w.tick()
 assert(st.phase=='down' and st.riseReason=='overhead' and not w.last('GetUp'))
 local retry=st.riseRetryAt
 for n=1,20 do w.advance(.015) w.tick() end
 assert(st.riseRetryAt==retry and not w.last('GetUp'))
 w.sweepInside=false
 w.slope=Vector(1,0,.1)
 assert(not A.Ground.CanRise(st,w.now))
 w.slope=nil
 local deck=w.prop(200)
 w.groundEntity=deck deck.velocity=Vector(0,0,40)
 assert(not A.Ground.CanRise(st,w.now))
 w.groundEntity=nil
 st.held=true assert(not A.Ground.CanRise(st,w.now)) st.held=nil
 local old=A.Burden.Load
 A.Burden.Load=function() return {blocked=true} end
 assert(not A.Ground.CanRise(st,w.now))
 A.Burden.Load=old
 w.advance(1) w.tick()
 assert(st.phase=='rise' and st.riseBrace and w.called('GetUp')==1,w.errors or st.phase)
 w.sweepInside=true
 w.advance(.12) w.tick()
 assert(st.phase=='down' and w.called('GetUpStop')==1 and not st.clip)
 finish(w)
end

-- A slow lift moves less than two inches between two checks of a clip. Add
-- up its travel from where the attempt began, and start anew with the next.
local function lift(drive,way)
 local w,A,st=prone(drive,-90)
 local N=A.Ground
 local hull=util.TraceHull
 util.TraceHull=function(t)
  local r=hull(t)
  if t.start.z+t.mins.z<w.ground then r.StartSolid=true end
  return r
 end
 w.advance(.015) w.tick()
 assert(st.phase=='rise' and st.clip and st.host==(drive or nil),w.errors or st.phase)
 -- The trace may waver about the same floor for the whole clip.
 for n=1,40 do
  w.ground=(n%3-1)*.9
  local clear,why=N.CanRise(st,w.now,true)
  assert(clear,'floor noise: '..tostring(why))
 end
 w.ground=0
 -- (A placed clip is seated on the floor as it is, and goes along.)
 for inch=1,drive and 10 or 20 do
  w.ground=w.ground+way
  for i=0,17 do local p=st.bodies[i] p.pos=p.pos+Vector(0,0,way) end
  local clear,why=N.CanRise(st,w.now,true)
  if drive and inch>2 then assert(not clear and why=='moved',inch..' in travelled: '..tostring(why))
  else assert(clear,inch..' in: '..tostring(why)) end
 end
 finish(w)
end
-- On a lift that keeps moving each attempt ends. Once it has stopped she
-- gets up at that height.
local function aboard(way)
 local w,A,st=prone(true,-90)
 w.set('mmdhl_active_ragdoll_variety',0) -- (the same wait after each attempt)
 local deck=w.prop(200)
 w.groundEntity=deck w.state={[A.S.rising]=1}
 local function ride(seconds,speed)
  deck.velocity=Vector(0,0,speed)
  for n=1,math.floor(seconds/.015+.5) do
   w.ground=w.ground+speed*.015
   for i=0,17 do
    -- The deck carries the body, and the clip is where the body is.
    local p,k=st.bodies[i],i*6
    p.pos,p.vel=p.pos+Vector(0,0,speed*.015),Vector(0,0,speed)
    w.poseAt[k+1],w.poseAt[k+2],w.poseAt[k+3]=p.pos.x,p.pos.y,p.pos.z
    w.poseAt[k+4],w.poseAt[k+5],w.poseAt[k+6]=p.ang.p,p.ang.y,p.ang.r
   end
   w.advance(.015) w.tick()
   if st.phase=='rise' then assert(math.abs(w.ground-st.riseLanding.z)<3.2,'still rising on a moving lift') end
  end
 end
 ride(.5,12*way)
 assert(w.called('GetUp')==1 and w.called('GetUpStop')==1 and st.phase=='down' and st.riseReason=='moved',tostring(st.riseReason))
 ride(6,12*way)
 local tries=w.called('GetUp')
 assert(tries==3 and w.called('GetUpStop')==3,'spaced retries: '..tries)
 ride(3,0)
 assert(w.called('GetUp')==4 and st.phase=='rise' and st.riseClear and st.riseLanding.z==w.ground,'up where the lift stopped: '..tostring(st.riseReason))
 finish(w)
end

for _,dt in ipairs({1/120,.015,.025}) do
 platform(dt)
 for _,body in ipairs({2,6,16}) do grip(dt,body) end
end
wall()
shadow(.015)
shadow(.020)
missed(.015)
missed(.020)
stale(.015)
stale(.020)
vanished(.015)
vanished(.020)
seating(.015)
seating(.020)
moment()
for _,drive in ipairs({true,false}) do for _,turn in ipairs({-90,90,78}) do rise(drive,turn) end end
for _,way in ipairs({1,-1}) do lift(true,way) lift(false,way) aboard(way) end
freeze()
unsupported()
cross()
glide()
io.write('PASS character motion\n')
