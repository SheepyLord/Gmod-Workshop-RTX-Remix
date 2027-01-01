-- Foot and hand support for a driven actor. Source units, world axes, simulation seconds.
-- All samples belong to the current physical body. The actor owns the cache and loses it on handoff.
local M=mmdhl.active if not (M and SERVER) then return end
local S={} M.Support=S
local abs,sqrt,min,max,exp=math.abs,math.sqrt,math.min,math.max,math.exp
local inch=.0254
local maxSpeed2=(10/inch)^2
local soles={14,17}
local hands={7,11}
local onGround={7,11,14,17,6,10,13,16,2,0}
local function finite(x) return x and x==x and abs(x)<math.huge end
local function usable(v) return v and finite(v.x) and finite(v.y) and finite(v.z) end

-- A pose controller, a weapon, the gun, a constraint and a voluntary reach cannot own the same chain.
function S.Free(st,k)
 local limb=M.Moves.LIMBS[k]
 if not limb or not st.bodies or st.externalGrip or IsValid(st.stockHolder) then return false end
 if k<=2 and st.gun and st.gun.kept and (k==2 or st.gun.size=='big') then return false end
 if M.Burden and M.Burden.Pinned and M.Burden.Pinned(st,k) then return false end
 local actor=IsValid(st.npc) and st.npc or st.ent
 if IsValid(actor) and (actor.MMDVMDNPCProxy or actor.GetNW2Bool and actor:GetNW2Bool('MMDVMDNPCDancing',false)) then return false end
 local grip=st.drag and (st.drag.grab or st.drag.body)
 for i=limb.root or limb.a,limb.e do
  local p=st.bodies[i]
  if i==grip or i==st.frozen or not IsValid(p) or ((st.host or not st.id) and not p:IsMotionEnabled()) then return false end
 end
 return true
end

-- Use the point velocity, including a rotating prop's tangential motion. A kinematic
-- brush can report no physics velocity while the map is moving it.
function S.Velocity(ent,phys,at,foot)
 if IsValid(phys) and phys.GetVelocityAtPoint then
  local v=phys:GetVelocityAtPoint(at)
  if usable(v) then
   if v:LengthSqr()>.0001 or not IsValid(ent) or ent:GetMoveType()~=MOVETYPE_PUSH then return v end
   if foot then foot.zero=true end
  end
 end
 local v=IsValid(ent) and ent:GetVelocity()
 return usable(v) and v or vector_origin
end
local function surface(ent,st,snapshot)
 if not ent then return true end
 -- A fresh ray is proof of solid ground even if the surface has no
 -- owner. A friction snapshot may instead refer to a deleted platform.
 if not IsValid(ent) then return not snapshot or game and game.GetWorld and ent==game.GetWorld() end
 return ent:IsWorld() or
  ent~=st.ent and ent~=st.npc and not (ent.MMDHLActivePart or ent:IsRagdoll() or ent:IsPlayer() or ent:IsNPC() or ent:IsWeapon())
end
local function foot()
 return {point=Vector(),v=Vector(),normal=Vector(),weight=0,gap=math.huge}
end
local function set(f,kind,at,n,gap,ent,p,friction,world)
 f.kind,f.gap=kind,gap
 f.entity=IsValid(ent) and not ent:IsWorld() and ent or nil
 f.phys=p
 -- surface() has already rejected retired snapshot owners.
 f.world=world or (not f.entity and ent and (kind=='contact' or IsValid(ent)))
 f.point:Set(at) f.normal:Set(n)
 if f.normal.z<0 then f.normal:Mul(-1) end
 f.zero=nil
 f.v:Set(S.Velocity(f.entity,p,at,f))
 f.dynamic=f.entity and f.entity:GetMoveType()==MOVETYPE_VPHYSICS and IsValid(p) and p:IsMotionEnabled()
 f.friction=finite(friction) and max(0,friction) or .55
end

-- A kinematic physics shadow can report only its last substep's velocity.
-- Compare translation over whole game ticks before limiting acceleration.
-- Correct the common motion alone, retaining rotation at each contact.
local function translation(s,dt)
 local l,r,h=s.left,s.right,s.ride
 local e=l.entity
 if not (l.loaded and r.loaded and IsValid(e) and e==r.entity and e:GetMoveType()==MOVETYPE_PUSH) then
  if h then h.phys,h.ent=nil,nil end
  return
 end
 local p=e:GetPhysicsObject()
 -- Never ask Source to compare a physics object it has already removed.
 -- A brush that never had a shadow can still supply its entity velocity.
 if not IsValid(p) then
  s.discontinuous=IsValid(l.phys) or IsValid(r.phys) or h and h.phys~=nil
  if h then h.phys,h.ent=nil,nil end
  return
 end
 if not IsValid(l.phys) or not IsValid(r.phys) or p~=l.phys or p~=r.phys then
  s.discontinuous=true
  if h then h.phys,h.ent=nil,nil end
  return
 end
 if not h then h={} s.ride=h end
 local tick=engine.TickCount()
 local same=IsValid(h.phys) and h.phys==p and h.ent==e and h.dt==dt
 if same and h.tick==tick then
  s.discontinuous=h.jump
  return h.shiftX,h.shiftY
 end
 local pos=p:GetPos()
 local reset=not same or h.tick+1~=tick
 local jump=h.phys~=nil and reset
 local x,y,z=pos.x,pos.y,pos.z
 local dx,dy,dz=(x-(h.x or x))/dt,(y-(h.y or y))/dt,(z-(h.z or z))/dt
 h.phys,h.ent,h.tick,h.dt=p,e,tick,dt
 h.x,h.y,h.z,h.shiftX,h.shiftY=x,y,z,nil,nil
 local speed2=dx*dx+dy*dy
 if not reset and not (speed2+dz*dz<maxSpeed2) then jump=true end
 h.jump,s.discontinuous=jump,jump
 -- Only a silent shadow needs the entity fallback. With any rotation,
 -- preserve even a zero at the origin or a stationary contact point.
 local v=p.GetVelocityAtPoint and p:GetVelocityAtPoint(pos)
 if not usable(v) or l.zero and r.zero and v:LengthSqr()<=.0001 then v=l.v end
 local a=p:GetAngles()
 if reset or jump then
  h.prevX,h.prevY,h.olderX,h.olderY,h.untilTick,h.moved=nil,nil,nil,nil,nil,nil
  h.firstX,h.firstY,h.pitch,h.yaw,h.roll=v.x,v.y,a.p,a.y,a.r
  return
 end
 local ex,ey=dx-v.x,dy-v.y
 -- Leave coherent velocities and stationary receivers alone. A mismatch
 -- above one cm/s admits three intervals, including the current one.
 if speed2>.0001 then h.moved=true end
 -- A receiver that has neither travelled nor turned since the first sample
 -- and reports the same speed as then still has it from an earlier trip.
 if h.firstX and (speed2+dz*dz>.0001 or v.x~=h.firstX or v.y~=h.firstY or a.p~=h.pitch or a.y~=h.yaw or a.r~=h.roll) then h.firstX=nil end
 if (h.moved or h.firstX) and ex*ex+ey*ey>(.01/inch)^2 then h.untilTick=tick+2 end
 if h.untilTick and tick<=h.untilTick and s.v:LengthSqr()<maxSpeed2 then
  local n=h.olderX and 3 or h.prevX and 2 or 1
  h.shiftX=(dx+(h.prevX or 0)+(h.olderX or 0))/n-v.x
  h.shiftY=(dy+(h.prevY or 0)+(h.olderY or 0))/n-v.y
 end
 h.olderX,h.olderY,h.prevX,h.prevY=h.prevX,h.prevY,dx,dy
 return h.shiftX,h.shiftY
end
-- An incomplete snapshot can report a hit but cannot prove absence.
local function contact(st,p,f)
 local point=p:GetPos()
 local best,complete=-1,true
 local snapshot=p:GetFrictionSnapshot()
 if not snapshot then return false end
 for i,h in ipairs(snapshot) do
  if i>12 then return false end
  local q,at,n=h.Other,h.ContactPoint,h.Normal
  local valid=IsValid(q)
  local e=valid and q.GetEntity and q:GetEntity()
  local floor=valid and surface(e,st,true)
  if not e or (not floor and not IsValid(e)) then complete=false end
  if not valid or not usable(n) or not usable(at) then
   complete=false
  elseif floor and abs(n.z)>=.7 and at.z<=point.z+.5 then
   local force=(tonumber(h.NormalForce) or 0)*abs(n.z)
   if force>best then
    best=force
    set(f,'contact',at,n,0,e,q,h.FrictionCoefficient)
   end
  end
 end
 return complete
end
-- Crawling and moving away from a wall need a real reaction from below.
-- The old pose's ground height alone cannot carry the body over an edge.
function S.Traction(st)
 local measured=false
 local f=st.traction or foot() st.traction=f
 local gravity=abs(physenv.GetGravity().z)
 for _,i in ipairs(onGround) do
  local p=st.bodies[i]
  if IsValid(p) and p.GetFrictionSnapshot then
   measured=true f.kind=nil
   contact(st,p,f)
   if f.kind and not f.dynamic and f.friction>0 and abs(p:GetVelocity().z-f.v.z)<40 then
    return f.point.z,min(.8,f.friction)*gravity*f.normal.z,f.v,f.entity
   end
  end
 end
 if measured then return end
 local hip=st.bodies[0]:GetPos()
 local z=M.World.GroundUnder(hip.x,hip.y,hip.z,4)
 if z and abs(hip.z-z)<st.bind.hips*.4 then return z,.45*gravity,vector_origin end
end
local function new(st)
 local s={left=foot(),right=foot(),v=Vector(),com=Vector(),velocity=Vector(),capture=Vector(),
  frame=Vector(),pose={},mass={}}
 s[14],s[17]=s.left,s.right
 local line={start=Vector(),endpos=Vector(),mask=MASK_SOLID,filter={st.ent,st.npc},output={}}
 -- SupportGap invokes this once per fitted heel and toe. No hit means a real edge.
 function s.probe(x,y,z,_,i)
  local f=s[i]
  if not f or f.kind=='contact' then return end
  f.probed=true
  line.start:SetUnpacked(x,y,z+3)
  line.endpos:SetUnpacked(x,y,z-s.reach)
  local tr=util.TraceLine(line) or line.output
  if not tr.Hit or tr.StartSolid or not usable(tr.HitNormal) or tr.HitNormal.z<.7 or not surface(tr.Entity,st) then return end
  local gap=z-tr.HitPos.z
  if gap< -2.5 or gap>=f.gap then return end
  local e=tr.Entity
  local phys=IsValid(e) and not e:IsWorld() and e:GetPhysicsObject()
  local material=tr.SurfaceProps and util.GetSurfaceData and util.GetSurfaceData(tr.SurfaceProps)
  set(f,'sole',tr.HitPos,tr.HitNormal,gap,e,phys,material and material.friction,tr.HitWorld)
 end
 return s
end

-- Where the measured centre of mass is heading relative to the segment between
-- the loaded feet. sqrt(height/g) is the time scale of an inverted pendulum.
local function capture(st,s,seen)
 local x,y,z,vx,vy,vz,total=0,0,0,0,0,0,0
 local refresh=s.grip~=(st.grip or false)
 local centres=st.centres
 for i=0,17 do
  local n,c=i*12,i*3
  if refresh then s.mass[i]=st.bodies[i]:GetMass() end
  local m=s.mass[i]
  local qx,qy,qz,qw=M.AngleQuat(seen[n+4],seen[n+5],seen[n+6])
  local dx,dy,dz=M.QRot(qx,qy,qz,qw,centres[c+1],centres[c+2],centres[c+3])
  x,y,z=x+(seen[n+1]+dx)*m,y+(seen[n+2]+dy)*m,z+(seen[n+3]+dz)*m
  vx,vy,vz=vx+seen[n+7]*m,vy+seen[n+8]*m,vz+seen[n+9]*m
  total=total+m
 end
 s.grip=st.grip or false
 s.com:SetUnpacked(x/total,y/total,z/total)
 s.velocity:SetUnpacked(vx/total,vy/total,vz/total)
 s.margin=nil
 if not s.grounded then return end
 local a,b=s.left.point,s.right.point
 if not s.left.loaded then a=b elseif not s.right.loaded then b=a end
 local height=math.Clamp(s.com.z-(a.z+b.z)*.5,1,st.bind.hips*1.5)
 local time=sqrt(height/max(s.gravity,1))
 x,y=s.com.x+(s.velocity.x-s.v.x)*time,s.com.y+(s.velocity.y-s.v.y)*time
 local dx,dy=b.x-a.x,b.y-a.y
 local alpha=math.Clamp(((x-a.x)*dx+(y-a.y)*dy)/max(.001,dx*dx+dy*dy),0,1)
 local rx,ry=x-a.x-alpha*dx,y-a.y-alpha*dy
 s.capture:SetUnpacked(x,y,a.z+(b.z-a.z)*alpha)
 s.margin=height*.12-sqrt(rx*rx+ry*ry)
end

-- The solver takes exactly one relative step. Change the frame at most as fast
-- as friction can carry the mass. A free prop transfers its own momentum.
function S.Transport(st,s,dt)
 local l,r,v=s.left,s.right,s.frame
 -- A body can already move with the support it meets, or meets again after a missed sample.
 -- Begin with the share of that velocity it has, and only hold back the rest.
 if not s.platform then
  local along=s.velocity.x*s.v.x+s.velocity.y*s.v.y
  local share=along>0 and min(1,along/(s.v.x^2+s.v.y^2)) or 0
  v:SetUnpacked(s.v.x*share,s.v.y*share,0)
 end
 local dx,dy=s.velocity.x-v.x,s.velocity.y-v.y
 if not (st.sync and st.phase=='react' and st.onFeet and not st.held and not st.supported and not st.blendAt
  and not st.swim and not st.inWater and not st.rolling and not st.stay and not st.steadyUntil
  and l.loaded and r.loaded and l.entity and l.entity==r.entity and not l.dynamic and not r.dynamic
  and abs(l.gap)<.04/inch and abs(r.gap)<.04/inch and abs(l.vertical)<.38/inch and abs(r.vertical)<.38/inch
  and not s.discontinuous and l.friction>0 and r.friction>0 and s.v:LengthSqr()<maxSpeed2
  and dx*dx+dy*dy<(.34/inch)^2 and (not s.platform or s.platform==l.entity)) then
  s.platform=nil v:Zero() return
 end
 dx,dy=s.v.x-v.x,s.v.y-v.y
 local speed=sqrt(dx*dx+dy*dy)
 if speed<.001 and not s.platform and v:LengthSqr()<.0001 then return end
 local step=min(.55,l.friction,r.friction)*s.gravity*dt
 if speed>step then dx,dy=dx*step/speed,dy*step/speed end
 v:SetUnpacked(v.x+dx,v.y+dy,0)
 s.platform=v:LengthSqr()>.0001 and l.entity or nil
 return v
end

-- The velocity can be silent on a moving shadow or a frozen prop the
-- player repositioned. Compare with the calibrated transform even while
-- a step has unloaded the feet and transport has dropped its history.
local function stationary(q,p,ride)
 local x,y,z
 if ride and IsValid(ride.phys) and ride.phys==p then
  x,y,z=ride.x,ride.y,ride.z
 else
  local at=p:GetPos()
  x,y,z=at.x,at.y,at.z
 end
 local turn=p:GetAngles()
 if not q.x then
  q.x,q.y,q.z=x,y,z
  q.pitch,q.yaw,q.roll=turn.p,turn.y,turn.r
 end
 return (x-q.x)^2+(y-q.y)^2+(z-q.z)^2<=.01^2
  and abs(math.AngleDifference(turn.p,q.pitch))<=.05
  and abs(math.AngleDifference(turn.y,q.yaw))<=.05
  and abs(math.AngleDifference(turn.r,q.roll))<=.05
end

-- Contact points in the plate trials were .43 to .67 inches above
-- the traced surface. Allow that difference on the first ray only.
local function sameLevel(q,f)
 local z=f.point.z
 -- Contact points can rise with a separating foot. Once calibrated on
 -- the same rigid prop, use its transform and the ray for floor height.
 if f.kind=='contact' then return (q.ready and q.phys~=nil) or abs(z-q.contactZ)<=.5 end
 if q.rayZ then return abs(z-q.rayZ)<=.1 end
 if z>q.contactZ+.1 or z<q.contactZ-.8 then return false end
 q.rayZ=z
 return true
end

-- A ray identifies the nearby floor. A friction snapshot identifies
-- actual contact. First establish a steady stance on that receiver.
-- During a recovery step, false prevents a new seating increase and nil
-- keeps the original estimate (ADR 0783).
function S.SeatContact(st,s,now,dt,frame)
 local a,b=s.left,s.right
 if st.kind~='dummy' or st.legMode~=M.LEG_INTERNAL or st.noSelf or st.selfPairs
  or not st.sync or st.phase~='react' or not st.onFeet or st.blendAt or st.rolling or st.inWater or st.stay
  or st.held or st.drag or st.grip or st.frozen or st.externalGrip or st.externalPin or st.tie or IsValid(st.stockHolder)
  or st.gesture or st.over or st.aiming or st.supported or st.muscle
  or (st.externalMotors or 0)~=0 or (st.angularMotors or 0)~=0 or st.steadyUntil or st.shotMotion
  or frame or s.discontinuous or not a.checked or not b.checked or not a.kind or not b.kind
  or a.dynamic or b.dynamic or a.normal.z<.999 or b.normal.z<.999 or a.v:LengthSqr()>.01 or b.v:LengthSqr()>.01
  or (a.kind=='sole' and b.kind=='sole' and min(a.gap,b.gap)<=0) then
  s.seat=nil return
 end
 local e,p=a.entity,a.phys
 if e or b.entity then
  if not IsValid(e) or not IsValid(b.entity) or e~=b.entity or not IsValid(p) or not IsValid(b.phys) or p~=b.phys
   or s.ride and s.ride.ent==e and s.ride.moved then s.seat=nil return end
 else
  if not (a.world and b.world) then s.seat=nil return end
  p=nil
 end
 local q=s.seat
 if q and ((q.entity and not IsValid(q.entity)) or q.entity~=e
    or (q.phys and not IsValid(q.phys)) or q.phys~=p
    or q.dt~=dt or now<q.last or now-q.last>dt*1.5) then
  s.seat=nil q=nil
 end
 local pair=a.kind=='contact' and b.kind=='contact'
 if a.kind==b.kind and not (pair and p and q and q.ready) and abs(a.point.z-b.point.z)>.25 then
  s.seat=nil return
 end
 local both=pair and abs(a.vertical)<.38/inch and abs(b.vertical)<.38/inch
 if not q then
  if not both then return end
  q={entity=e,phys=p,dt=dt,since=now,contactZ=(a.point.z+b.point.z)*.5} s.seat=q
 end
 if (p and not stationary(q,p,s.ride)) or not sameLevel(q,a) or not sameLevel(q,b) then
  s.seat=nil return
 end
 q.last=now
 if not q.ready then
  q.both=both and (q.both or now) or nil
  if not q.both or now-q.both<.08 or not st.quietAt or now-max(st.quietAt,q.since)<M.SETTLE_TIME then return end
  q.contactZ=(a.point.z+b.point.z)*.5
  q.ready=true
 end
 return a.kind=='contact' or b.kind=='contact'
end

function S.Update(st,now,seen)
 if st.dead or st.kind=='corpse' or st.swim or not st.host or not st.bind or
    not (st.phase=='react' or st.phase=='rise' or st.drag) then st.support=nil st.releaseTerrain=nil return end
 local l,r=st.bodies[14],st.bodies[17]
 if not (IsValid(l) and IsValid(r) and l.GetFrictionSnapshot and r.GetFrictionSnapshot) then
  st.support=nil st.releaseTerrain=nil return
 end
 local s=st.support or new(st) st.support=s
 if s.at==now and not seen then return s end
 if not seen then s.platform=nil s.frame:Zero() s.seat=nil end
 local dt=engine.TickInterval()
 local elapsed=s.at and min(.08,max(0,now-s.at)) or dt
 local previous=s.grounded
 s.reach=8+max(0,st.raised or 0)
 s.gravity=abs(physenv.GetGravity().z)
 local need=false
 for _,i in ipairs(soles) do
  local p,f=st.bodies[i],s[i]
  f.kind,f.probed,f.gap,f.old,f.entity,f.phys=nil,nil,math.huge,f.entity,nil,nil
  f.checked=contact(st,p,f)
  if not f.kind then need=true end
 end
 if need then
  for _,i in ipairs(soles) do
   local p=st.bodies[i]
   local n=i*6
   if seen then for j=1,6 do s.pose[n+j]=seen[i*12+j] end
   else
    local pos,a=p:GetPos(),p:GetAngles()
    s.pose[n+1],s.pose[n+2],s.pose[n+3],s.pose[n+4],s.pose[n+5],s.pose[n+6]=pos.x,pos.y,pos.z,a.p,a.y,a.r
   end
  end
  M.SupportGap(st.bind,st.rig,s.pose,s.probe,true)
 end
 for _,i in ipairs(soles) do
  local f,p=s[i],st.bodies[i]
  if not f.kind and not f.probed then
   local at=p:GetPos()
   s.probe(at.x,at.y,at.z-st.bind.ankle,3,i)
  end
 end
 if s.left.entity and s.left.entity==s.right.entity and s.left.zero~=s.right.zero then
  -- One foot is at the pivot of a rotating mover. A zero there is real.
  if s.left.zero then s.left.v:Zero() else s.right.v:Zero() end
 end
 s.grounded=false s.at=now s.v:Zero()
 local total=0
 for _,i in ipairs(soles) do
  local f,p=s[i],st.bodies[i]
  local near=false
  if f.kind then
   local v=p.GetVelocityAtPoint and p:GetVelocityAtPoint(f.point) or p:GetVelocity()
   local x,y,z=v.x-f.v.x,v.y-f.v.y,v.z-f.v.z
   f.slip,f.vertical,f.relX,f.relY=sqrt(x*x+y*y),z,x,y
   near=f.gap<=.04/inch+max(0,st.raised or 0) and abs(z)<48
  else f.v:Zero() f.slip=nil f.vertical=nil end
  if f.old~=f.entity then f.weight=0 end
  f.old=nil
  f.weight=f.weight+((near and 1 or 0)-f.weight)*(1-exp(-(near and 30 or 18)*elapsed))
  f.loaded=near and f.weight>=.2
  if f.loaded then
   s.grounded=true
   s.v:Add(f.v*f.weight)
   total=total+f.weight
  end
 end
 if total>0 then s.v:Mul(1/total) end
 s.discontinuous=nil
 local x,y=translation(s,dt)
 if x then
  s.v.x,s.v.y=s.v.x+x,s.v.y+y
  for _,i in ipairs(soles) do
   local f=s[i]
   f.v.x,f.v.y=f.v.x+x,f.v.y+y
   f.slip=sqrt((f.relX-x)^2+(f.relY-y)^2)
  end
 end
 if seen and st.centres then capture(st,s,seen) else s.margin=nil end
 if s.grounded then s.air=nil s.falling=nil st.releaseTerrain=nil
 elseif previous and st.onFeet and not st.held then
  s.air=now
 end
 if s.air and not s.stale and now-s.air>.08 and not st.held and not s.left.kind and not s.right.kind and st.patch then
  -- A frozen platform can have moved out from under an otherwise current terrain patch.
  -- The next tick samples it again, however new it is.
  st.sampling,st.patch.at,st.patch.broke=nil,-math.huge,true s.stale=true st.releaseTerrain=true
 elseif s.grounded then s.stale=nil end
 return s
end

-- A still native foot can retain its old contacts after its heightfield has
-- changed. Losing the entire floor is a physical fall even without a step limit.
function S.Lost(st,s,now)
 if not s.air or s.falling or s.grounded or s.left.kind or s.right.kind or now-s.air<.16 then return false end
 if st.phase~='react' or not st.onFeet or st.held or st.swim or st.supported or st.blendAt then return false end
 s.falling=true
 return true
end

-- The native controller owns the ankles and the swing leg. Only challenge
-- a continued step after the predicted centre has passed the loaded sole.
-- A reachable landing needs a walkable patch and room to swing a foot there.
local function room(st,s,dx,dy,side,tr)
 if not S.Free(st,side) then return end
 local i=side==3 and 14 or 17
 local p=st.bodies[i]:GetPos()
 local hip=st.bodies[side==3 and 12 or 15]:GetPos()
 local height=st.bind.hips
 local x,y=hip.x+dx,hip.y+dy
 local z=s.capture.z
 tr.start=Vector(x,y,z+height*.35)
 tr.endpos=Vector(x,y,z-height*.34)
 local h=util.TraceLine(tr) or tr.output
 if not h.Hit or h.StartSolid or not h.HitNormal or h.HitNormal.z<.7 or not surface(h.Entity,st) then return end
 local at=h.HitPos
 if abs(at.z-z)>height*.29 or (p.x-x)^2+(p.y-y)^2>(height*.93)^2 then return end
 local lift=max(z,at.z)+height*.15
 local hit=util.TraceHull({start=Vector(p.x,p.y,lift),endpos=Vector(x,y,lift),filter=tr.filter,mask=MASK_SOLID,
  mins=Vector(-1.5,-1.5,-1),maxs=Vector(1.5,1.5,1),output={}})
 if not hit.StartSolid and not hit.Hit then return at end
end
function S.Blocked(st,s,now)
 if now<(s.checkStep or 0) or st.held or st.dead or st.swim or st.steadyUntil or st.blendAt or st.rolling then return false end
 s.checkStep=now+.08
 local dx,dy=s.velocity.x-s.v.x,s.velocity.y-s.v.y
 local speed=sqrt(dx*dx+dy*dy)
 if not s.margin or s.margin> -st.bind.hips*.08 or speed<22 then
  s.noStep=nil s.step=nil return false
 end
 local reach=min(st.bind.hips*.56,max(st.bind.hips*.2,speed*.19))
 dx,dy=dx*reach/speed,dy*reach/speed
 local tr={filter={st.ent,st.npc},mask=MASK_SOLID,output={}}
 local first=s.left.weight<s.right.weight and 3 or 4
 local at=room(st,s,dx,dy,first,tr) or room(st,s,dx,dy,7-first,tr)
 if at then s.noStep=nil s.step=at return false end
 s.step=nil
 local g=st.gesture
 if g and g.targets and next(g.targets) then s.noStep=nil return false end
 s.noStep=s.noStep or now
 if now-s.noStep<.18 then return false end
 s.noStep=nil s.checkStep=now+.6
 return true
end

-- Share the weight already borne by the floor. Only the selected object receives
-- the gun's remaining lift. Moving the beam upward immediately restores full lift.
function S.Borne(st,point)
 local d,s=st.drag,st.support
 if not s or not d or not d.to or d.to.z>point.z+3 or CurTime()-s.at>.08 then return 0 end
 local t=max(0,(d.to.z-point.z)/3)
 local load=0
 for _,i in ipairs(soles) do
  local f=s[i]
  if f.loaded and f.gap<1 and f.vertical<8 then load=load+.32*f.weight end
 end
 for _,i in ipairs(hands) do
  local p=st.bodies[i]
  if i~=d.body and IsValid(p) and p.GetFrictionSnapshot then
   local f=s.hand or foot() s.hand=f f.kind=nil
   contact(st,p,f)
   if f.kind then load=load+.14 end
  end
 end
 return min(.85,load)*(1-t*t*(3-2*t))
end
return S
