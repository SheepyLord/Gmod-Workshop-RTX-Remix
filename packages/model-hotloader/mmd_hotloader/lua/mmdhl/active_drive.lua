-- The Dynamic Active Ragdoll's driven body (ADR 0310). The server's, and only while the switch is on (active.lua
-- includes this file and calls it; nothing here runs by itself).
--
-- Until the fourth round the ragdoll that shows a body the engine moves was placed where the engine had it, with
-- its motion and its collisions off: the engine's own world (a patch of sampled ground, boxes on the walls) was all
-- that stopped it, and whatever that world did not have, a railing, a loose prop, a stair's edge, the floor under a
-- body that lay, the body went through (the user's report of 2026-12-02 on the third round). And the physics gun had
-- nothing to hold: it pulled the engine's body by a spring.
--
-- Now the ragdoll is a simulated one, the game's own, with its motion and its collisions on (mmdhl_active_ragdoll_drive,
-- on by default; 0 places it as before):
--  * every tick the game's 18 bodies are read as the game's physics left them and handed to the engine (the module's
--    Sync): the engine keeps its own state wherever the game did what was asked, and takes the game's where it did
--    not: a body the map, a prop, a player, a vehicle or the range of one of the game's joints stopped or pushed,
--    one a tool holds. What it takes is what it keeps of a body: where the hips are and how they move, and how
--    every body is turned and spins;
--  * the engine steps that one tick from there (the module's Step: its muscles, its joints, its own world);
--  * and what its step made of the body is the motion each of the game's bodies is given for the game's next step
--    (the module's Lead; D.After): a velocity and a spin, never a place. The spin turns each body to where the
--    engine has it, the hips' velocity takes them to their place, and every other body's velocity is the one its
--    joint in the game has, so what is asked is always a motion the game's joints allow. The game's physics does
--    the rest.
-- The engine's gravity is in those motions, so the game's own is off for the bodies meanwhile, and so is their
-- damping; they weigh what the engine's parts weigh. All of it is put back when the engine lets the body go (D.End).
-- What the bodies meet is told by the game (PhysicsCollide; D.Collide) and taken by active.lua each tick: a prop
-- that hits hard hurts, a long fall hurts.
local M=mmdhl.active if not (M and SERVER) then return end
local K=M.server
local D=M.Drive or {} M.Drive=D

-- The fastest the hips are sent (inches a second) and a body is turned (degrees a second); the fastest a joint the
-- game has let come apart is drawn together and the hips are put right (inches a second); and the fastest a body
-- is turned to where the engine put its pose right, over the motion it had (degrees a second: an elbow pulled onto
-- its hinge at a takeover shows as a turn of a quarter of a second, not as a jump). The module's Lead.
D.MOST_V,D.MOST_W,D.CLOSE_V,D.SETTLE_W=1200,2400,30,360
-- The least change of a body's velocity (inches a second) and spin (degrees a second) by the game's physics that
-- the engine is told of, and how near where it was sent (inches, degrees) a body is where it was sent. The gates are
-- next to nothing: a body the game left alone comes back with the very numbers it was given, and what the game's
-- own joints do to two bodies they do to both, a little to the heavy one and much to the light one: with a gate
-- that passed only the light one's, every such nudge was a push on the whole body from nowhere (the first PoC run: a
-- body that stood wandered off, a step every second).
D.GATE_V,D.GATE_W,D.SAME_PLACE,D.SAME_TURN=.05,.5,.02,.1
-- The game's flag for a physics object that meets none of its own entity's (FVPHYSICS_NO_SELF_COLLISIONS).
D.NO_SELF=32768
-- And the fastest the hips are taken and a body is turned to a pose that is not the engine's own physics (a
-- get-up's clip, a blend): as fast as a body moves in one, and no faster. Sent at the first speeds, a foot whose
-- place in the clip lay behind a frozen plate was through the plate in one tick (18 units a tick; the second PoC
-- run).
D.TRACK_V,D.TRACK_W=260,520
-- The physics gun's hold (active.lua): the body it has is given, after the engine's word, the velocity that takes
-- the held point to the gun's: D.HOLD_RATE of the way a second, no faster than D.HOLD_MOST (or than the pace
-- active.lua asks for meanwhile, st.drag.most: a character on its feet is drawn at a pace it has a chance at), and
-- D.HOLD_SPIN of the spin it has (a thing the gun holds does not turn freely).
D.HOLD_RATE,D.HOLD_MOST,D.HOLD_SPIN=14,1200,.5
-- Linear speed/acceleration in Source units and angular speed/acceleration in degrees.
D.CARRY_SPEED,D.CARRY_ACCEL=360,1200
D.ROTATE_SPEED,D.ROTATE_ACCEL=240,720
-- And the body the gun holds weighs D.GRIP_SHARE of the character (the engine's parts' weights), or what it weighs
-- when that is more, until the gun lets go (D.Grip, D.Ungrip): the game's joints draw the rest of the body after it
-- instead of drawing it back. A hand of a third of a kilogram on a body of 54 was 1.2 m from the beam's end it was
-- carried by, and a character drawn by its hand had it up to 0.7 m behind; at a fifth of the body both were within
-- 0.11 m, and every other body within 0.06 (the module's trials against a made-up game with joints).
D.GRIP_SHARE=.2
-- What the bodies met since the last tick (active.lua takes and empties it), at most D.MOST_TOUCHES.
D.touches=D.touches or {}
D.MOST_TOUCHES=96

function D.On() return K.setting('drive',1)~=0 end

local seen,cmd={},{}
local vec=Vector()

-- What the game says of a collision of one of a driven body's 18 bodies.
function D.Collide(st,data)
 local list=D.touches
 if (st.id and not st.host) or st.dead or st.corpse then return end
 local other=data.HitEntity
 if other==st.ent then return end
 local index
 local ours=data.PhysObject
 for i=0,17 do if st.bodies[i]==ours then index=i break end end
 if index==nil then return end
 local world=not IsValid(other) or other:IsWorld()
 local theirs=data.HitObject
 local was,now,own=data.TheirOldVelocity,data.TheirNewVelocity,data.OurOldVelocity
 -- A foot can land first or swing fast on a stationary character. Only the former carries the
 -- body's momentum. Project on the contact normal so a glancing scrape is not a wall hit.
 local normal=data.HitNormal
 local function closing(v)
  if not v then return 0 end
  local relative=was and v-was or v
  return normal and math.abs(relative:Dot(normal)) or relative:Length()
 end
 local hips=st.bodies[0]
 local speed=math.max(closing(st.travel),IsValid(hips) and closing(hips:GetVelocity()) or 0,index<=3 and closing(own) or 0)
 local still=world or (IsValid(theirs) and not theirs:IsMotionEnabled())
 -- Rest contacts from the first actor must not exhaust the queue before another actor lands.
 if still and speed<=M.FALL_SPEED then return end
 local touch={st=st,index=index,other=other,world=world,still=still,mass=(not world and IsValid(theirs)) and theirs:GetMass() or 0,
  speed=data.Speed or 0,own=speed,floor=not normal or math.abs(normal.z)>.6,
  pos=Vector(data.HitPos),was=was and Vector(was) or Vector(),now=now and Vector(now) or (was and Vector(was) or Vector())}
 if still then
  if not st.contact or touch.own>st.contact.own then st.contact=touch end
 elseif #list<D.MOST_TOUCHES then list[#list+1]=touch end
end
function D.Watch(st)
 if not st.collide then st.collide=st.ent:AddCallback('PhysicsCollide',function(_,data) D.Collide(st,data) end) end
end
function D.Unwatch(st)
 if st.collide and IsValid(st.ent) then st.ent:RemoveCallback('PhysicsCollide',st.collide) end
 st.collide=nil st.contact=nil
end

-- The game's physics has the body from here on. Returns true, or false and why.
function D.Begin(st)
 local N=K.N
 local ent=st.ent
 local ok,why=N.Host(st.id,true)
 if not ok then return false,why end
 local keep=st.keep or {} st.keep=keep
 local profile=st.rig.physicsOverrides
 st.noSelf=profile and profile.collisions and profile.collisions.mode=='none'
 local masses=st.bind.masses
 local centres=st.centres or {} st.centres=centres
 for i=0,17 do
  local p=st.bodies[i]
  if IsValid(p) then
   if not keep[i] then
    local linear,angular=p:GetDamping()
    keep[i]={mass=p:GetMass(),inertia=p:GetInertia(),gravity=p:IsGravityEnabled(),linear=linear or 0,angular=angular or 0,self=p:HasGameFlag(D.NO_SELF)}
   end
   p:EnableMotion(true) p:EnableCollisions(true) p:EnableGravity(false) p:SetDamping(0,0)
   -- Leave the forearms, hands and trunk their authored collision pairs. Upper arms touch their
   -- shoulder hulls at bind, so those and the legs still use Delirium's self contacts.
   if st.noSelf or (i>3 and i~=6 and i~=7 and i~=10 and i~=11) then p:AddGameFlag(D.NO_SELF)
   else p:ClearGameFlag(D.NO_SELF) end
   local mass=masses and tonumber(masses[i+1])
   if mass then p:SetMass(math.Clamp(mass,.5,500)) end
   p:Wake()
   local c=p:GetMassCenter()
   centres[i*3+1],centres[i*3+2],centres[i*3+3]=c.x,c.y,c.z
  end
 end
 N.Centres(st.id,centres)
 st.host=true st.sync=true st.syncAt=nil
 D.Watch(st)
 -- Which pairs with it collide is asked of active_body.lua's ShouldCollide (a pane of glass is the engine's wall, a
 -- weapon on the ground is not kicked about).
 ent.MMDHLHosted=true
 ent:SetCustomCollisionCheck(true) ent:CollisionRulesChanged()
 return true
end
-- The body is the game's own again, as it was: its weight, its gravity, its damping. It moves on as it moves.
function D.End(st)
 if not st.host then return end
 -- Restore the grip before returning each body to its pre-takeover mass.
 D.Ungrip(st)
 st.host=nil st.sync=nil st.syncAt=nil st.grab=nil st.supported=nil st.observeOnce=nil st.checkFeet=nil
 local N=K.N
 if st.id and N then N.Host(st.id,false) end
 local keep=st.keep
 for i=0,17 do
  local p,k=st.bodies[i],keep and keep[i]
  if IsValid(p) and k then
   p:SetMass(k.mass)
   if k.inertia then p:SetInertia(k.inertia) end
   p:EnableGravity(k.gravity) p:SetDamping(k.linear,k.angular)
   if k.self then p:AddGameFlag(D.NO_SELF) else p:ClearGameFlag(D.NO_SELF) end
   p:Wake()
  end
 end
 st.keep=nil st.noSelf=nil
 local ent=st.ent
 if IsValid(ent) then
  D.Unwatch(st)
  ent.MMDHLHosted=nil
  ent:SetCustomCollisionCheck(false) ent:CollisionRulesChanged()
 end
 st.collide=nil
end
-- Whether the engine has its parts from the game's bodies each tick (D.Sync): it has while it moves the body with its
-- own physics, and has not while it holds every part on a motion of its own (a get-up's clip) or while the body is
-- taken to a pose the picture is blended to. on: true, false, or a time from which it has.
function D.Sync(st,on)
 if not st.host then return end
 if on==true then
  if not st.sync then local ok,why=K.N.Host(st.id,true) if not ok then K.say(st,'host: %s',tostring(why)) return end end
  st.sync=true st.syncAt=nil
 elseif on==false then
  if st.sync then K.N.Host(st.id,false) end
  st.sync=false st.syncAt=nil
 else st.syncAt=on end
end

-- The 18 bodies as the game's physics left them: out[1..216], 12 numbers each (the module's Sync). False when one
-- is gone.
function D.Read(st,out)
 for i=0,17 do
  local p=st.bodies[i]
  if not IsValid(p) then return false end
  local pos,a,v,w=p:GetPos(),p:GetAngles(),p:GetVelocity(),p:GetAngleVelocity()
  local k=i*12
  out[k+1],out[k+2],out[k+3],out[k+4],out[k+5],out[k+6]=pos.x,pos.y,pos.z,a.p,a.y,a.r
  out[k+7],out[k+8],out[k+9],out[k+10],out[k+11],out[k+12]=v.x,v.y,v.z,w.x,w.y,w.z
 end
 return true
end
-- VPhysics owns gravity, linear momentum and leg contacts while the body is hanging.
-- Only a bounded angular correction on the upper body and the gun itself may do work.
local function feetApart(st)
 local shapes=M.Bodies.Shapes(st.rig)
 if not shapes then return false end
 local function bounds(i)
  local p=st.bodies[i] if not IsValid(p) then return end
  local lo,hi=Vector(math.huge,math.huge,math.huge),Vector(-math.huge,-math.huge,-math.huge)
  for _,v in ipairs(shapes[i].points) do
   local w=p:LocalToWorld(v)
   lo.x,lo.y,lo.z=math.min(lo.x,w.x),math.min(lo.y,w.y),math.min(lo.z,w.z)
   hi.x,hi.y,hi.z=math.max(hi.x,w.x),math.max(hi.y,w.y),math.max(hi.z,w.z)
  end
  return lo,hi
 end
 local a,b=bounds(14) local c,d=bounds(17)
 return a and c and (b.x+.25<c.x or d.x+.25<a.x or b.y+.25<c.y or d.y+.25<a.y or b.z+.25<c.z or d.z+.25<a.z)
end
function D.Support(st,on)
 on=on==true
 if not st.host or (st.supported==true)==on then return end
 if on and not st.sync then D.Sync(st,true) end
 st.supported=on or nil
 st.observeOnce=not on st.checkFeet=on and not st.noSelf and 0 or nil
 for i=0,17 do
  local p,k=st.bodies[i],st.keep and st.keep[i]
  if IsValid(p) and k then
   if not on and (i==14 or i==17) then p:AddGameFlag(D.NO_SELF) end
   p:EnableGravity(on and k.gravity or false)
   p:SetDamping(on and k.linear or 0,on and math.max(k.angular,2) or 0)
  end
 end
end
-- Before the engine's step: the game's bodies to the engine. Returns false when a body is gone.
function D.Before(st,now)
 if st.syncAt and now>=st.syncAt then D.Sync(st,true) end
 if not D.Read(st,seen) then return false,'missing physics object' end
 if st.checkFeet and now>=st.checkFeet then
  st.checkFeet=now+.1
  -- Enabling an overlapping pair would ask the solver to eject it immediately.
  if not st.noSelf and feetApart(st) then
   for _,i in ipairs({14,17}) do st.bodies[i]:ClearGameFlag(D.NO_SELF) end
   st.ent:CollisionRulesChanged() st.checkFeet=nil
  end
 end
 if st.sync and (st.supported or st.observeOnce) then
  st.observeOnce=nil
  st.gameFelt,st.gameWhich,st.gameFar=0,-1,0
  local ok,why=K.N.Observe(st.id,seen)
  return ok,why
 end
 local felt,which,far=K.N.Sync(st.id,seen,st.sync and 1 or 0,D.GATE_V,D.GATE_W,D.SAME_PLACE,D.SAME_TURN)
 if felt==false then K.say(st,'sync: %s',tostring(which)) return true end
 st.gameFelt,st.gameWhich,st.gameFar=felt or 0,which or -1,far or 0
 return true
end
-- In a suspended hold the selected physics object carries the other bodies through their joints.
-- Source applies gravity to each one. Supply their combined weight at the pivot while keeping the
-- requested change of the character's velocity bounded in whole-body units.
local function supportedLoad(st,p)
 local moving,weight=0,0
 for i=0,17 do
  local b=st.bodies[i]
  if IsValid(b) and b:IsMotionEnabled() then
   local m=b:GetMass()
   moving=moving+m
   if b:IsGravityEnabled() then weight=weight+m end
  end
 end
 local pivot=math.max(p:GetMass(),.1)
 if st.externalPin then return 1,p:IsGravityEnabled() and 1 or 0 end
 return math.max(1,moving/pivot),weight/pivot
end
-- After it: each body is given its motion for the game's next step. target: a pose to take the bodies to instead
-- of the engine's own (108 numbers), or nil. Returns false when the engine has no word.
function D.After(st,dt,target)
 local taken=target~=nil or not st.sync
 local resistance=1-(st.fatigue or 0)
 if not st.supported or resistance>0 then
  if not K.N.Lead(st.id,cmd,dt,target,taken and D.TRACK_V or D.MOST_V,taken and D.TRACK_W or D.MOST_W,D.CLOSE_V,D.SETTLE_W) then return false end
  if st.held and not st.supported then
   -- Between lifting the beam and the balance reporting a fall, the fitted feet can already
   -- intersect. Reject a separation kick before it reaches even one Source body.
   local hips=st.bodies[0]:GetVelocity()
   for i=12,17 do
    local k=i*7 local p=st.bodies[i]
    if IsValid(p) and cmd[k+7]==0 then
     local requested=Vector(cmd[k+1]-cmd[1],cmd[k+2]-cmd[2],cmd[k+3]-cmd[3])
     local change=requested-(p:GetVelocity()-hips)
     local turn=Vector(cmd[k+4],cmd[k+5],cmd[k+6])-p:GetAngleVelocity()
     if (change:LengthSqr()>240^2 or turn:LengthSqr()>480^2) and not feetApart(st) then
      st.contactHang=true D.Support(st,true)
      K.say(st,'overlapping feet: the game takes the suspended joints')
      break
     end
    end
   end
  end
  for i=0,17 do
   local p=st.bodies[i]
   local k=i*7
   if IsValid(p) and cmd[k+7]==0 and p:IsMotionEnabled() then
    if not st.supported then
     vec:SetUnpacked(cmd[k+1],cmd[k+2],cmd[k+3]) p:SetVelocityInstantaneous(vec)
     if not (st.drag and i==st.drag.body) then
      vec:SetUnpacked(cmd[k+4],cmd[k+5],cmd[k+6]) p:SetAngleVelocityInstantaneous(vec)
     end
     if p:IsAsleep() then p:Wake() end
    elseif i<12 and not st.externalGrip and i~=st.frozen and not (st.drag and i==st.drag.body) then
     local spin=p:GetAngleVelocity()
     local wanted=Vector(cmd[k+4],cmd[k+5],cmd[k+6])
     local rate=wanted:Length()
     if rate>100 then wanted:Mul(100/rate) end
     local change=wanted-spin
     local magnitude=change:Length()
     if magnitude>0 then p:SetAngleVelocityInstantaneous(spin+change*(math.min(1,200*dt/magnitude)*resistance)) end
    end
   end
  end
 end
 -- The physics gun's hold: st.drag (body: which of the 18, at: the held point in that body's own frame, to: where
 -- the gun has it, most: the fastest it is taken there, when that is not the hold's own, free: along the ground
 -- only, up and down being the engine's).
 local d=st.drag
 local p=d and d.body and d.to and st.bodies[d.body]
 if p and IsValid(p) and p:IsMotionEnabled() then
  local point=p:LocalToWorld(d.at)
  local v=(d.to-point)*D.HOLD_RATE
  local load,weight=1,0
  if st.supported then load,weight=supportedLoad(st,p) end
  local spin
  if d.angle then
   local a=p:GetAngles()
   spin=Vector(M.GunSpin(a,d.angle))*8
   local speed=spin:Length()
   if speed>D.ROTATE_SPEED then spin:Mul(D.ROTATE_SPEED/speed) end
   local was=p:GetAngleVelocity()
   local change=spin-was local amount=change:Length()
   local changeMax=D.ROTATE_ACCEL*dt*load
   if amount>changeMax then spin=was+change*(changeMax/amount) end
   -- The beam holds the point clicked, which can be offset from the centre of mass.
   local qx,qy,qz,qw=M.AngleQuat(a.p,a.y,a.r)
   local omega=Vector(M.QRot(qx,qy,qz,qw,spin.x,spin.y,spin.z))*(math.pi/180)
   v=v+omega:Cross(p:LocalToWorld(p:GetMassCenter())-point)
  else spin=p:GetAngleVelocity()*D.HOLD_SPIN end
  local freeZ=d.free and not st.supported
  if freeZ then v.z=0 end
  local speed,most=v:Length(),d.most or (st.supported and D.CARRY_SPEED or D.HOLD_MOST)
  if speed>most then v:Mul(most/speed) end
  if freeZ then v.z=cmd[d.body*7+3] end
  if st.supported then
   local was=p:GetVelocity()
   local dv=v-was
   local length=dv:Length()
   local changeMax=D.CARRY_ACCEL*dt*load
   if length>changeMax then v=was+dv*(changeMax/length) end
   if weight>0 then v=v-physenv.GetGravity()*(dt*weight) end
  end
  if p:IsAsleep() then p:Wake() end
  p:SetVelocityInstantaneous(v)
  p:SetAngleVelocityInstantaneous(spin)
 end
 return true
end
-- In flight preserve the character's momentum. On the ground an impact or a constraint
-- can leave one limb moving much faster than the torso. A mass-weighted mean then turns
-- that local kick into a launch of every resting body. Use the median motion of the bones
-- as the ground reference and remove only the excess speed of each individual body.
local function median(values)
 table.sort(values)
 local half=#values/2
 return (values[math.floor(half+.5)]+values[math.floor(half)+1])*.5
end
function D.SettleCorpse(st,grounded,share)
 share=share or 1
 local reference,mass=Vector(),0
 local xs,ys,zs={},{},{}
 for i=0,17 do
  local p=st.bodies[i]
  if IsValid(p) then
   local v,m=p:GetVelocity(),p:GetMass()
   reference:Add(v*m) mass=mass+m
   if grounded then xs[#xs+1]=v.x ys[#ys+1]=v.y zs[#zs+1]=v.z end
  end
 end
 if mass<=0 then return end
 if grounded then reference:SetUnpacked(median(xs),median(ys),median(zs)) else reference:Mul(1/mass) end
 local cap=grounded and 24 or 100
 local residual,motion=Vector(),{}
 for i=0,17 do
  local p=st.bodies[i]
  if IsValid(p) then
   local v=p:GetVelocity()-reference
   local speed=v:Length() if speed>cap then v:Mul(cap/speed) end
   motion[i]=v
   if not grounded then residual:Add(v*p:GetMass()) end
  end
 end
 if not grounded then residual:Mul(1/mass) end
 for i,v in pairs(motion) do
  local p=st.bodies[i]
  local current=p:GetVelocity()
  local change=reference+v-residual-current
  if change:LengthSqr()>.000001 then p:SetVelocityInstantaneous(current+change*share) end
  local spin=p:GetAngleVelocity() local speed=spin:Length()
  local limit=grounded and 55 or 150
  if speed>limit then p:SetAngleVelocityInstantaneous(spin*(1-share*(1-limit/speed))) end
 end
end

-- The first Source contact steps can separate overlapping hulls after the motor has
-- already let go. Limit that residual motion briefly, leaving gravity and contacts live.
local settling={}
function D.GroundHandoff(st,now) settling[st.ent]={st=st,at=now} end
function D.EndSettling(ent) settling[ent]=nil end
function D.IsSettling(ent) return settling[ent]~=nil end
function D.ClearSettling() for ent in pairs(settling) do settling[ent]=nil end end
function D.SettleTick(now)
 for ent,record in pairs(settling) do
  local age=now-record.at
  if age>=.5 or not IsValid(ent) or ent:IsPlayerHolding() then settling[ent]=nil
  else D.SettleCorpse(record.st,true,math.Clamp((.5-age)/.25,0,1)) end
 end
end
function D.Grip(st,body)
 D.Ungrip(st)
 local p,masses=st.bodies[body],st.bind and st.bind.masses
 if not (IsValid(p) and masses) then return end
 local total=0 for i=1,18 do total=total+(tonumber(masses[i]) or 0) end
 if not p:IsMotionEnabled() then p:EnableMotion(true) end
 p:Wake()
 local own=p:GetMass()
 st.grip={body=body,mass=own,inertia=p:GetInertia()}
 local heavy=math.Clamp(math.max(own,total*D.GRIP_SHARE),.5,500)
 if heavy>own then p:SetMass(heavy) end
 -- A forearm's long axis has very little inertia. Give the held joint enough
 -- rotational leverage for the hanging mass, using half the fitted leg height
 -- as its radius in metres. The other joints keep their own inertia and motion.
 local radius=st.bind.hips*.0254*.5
 local minInertia=total*radius*radius
 local inertia=p:GetInertia()
 if math.min(inertia.x,inertia.y,inertia.z)<minInertia then
  p:SetInertia(Vector(math.max(inertia.x,minInertia),math.max(inertia.y,minInertia),math.max(inertia.z,minInertia)))
 end
end
function D.Ungrip(st)
 local g=st.grip st.grip=nil
 local p=g and st.bodies[g.body]
 if IsValid(p) then
  p:SetMass(g.mass)
  if g.inertia then p:SetInertia(g.inertia) end
 end
end
-- Held by the gun off its feet, lifted, fallen or taken where it lay, a character hangs as one that is carried: its
-- trunk firm, its limbs loose (the engine's carried, without its own spring: the game's physics holds the body). The
-- user's report of 2026-12-02 on the pull of the rounds before: "too active and unstable, or might even feel too
-- light". One that is on its feet when the gun takes it is held by the same hold and is told nothing: it keeps its
-- balance (active.lua's gunHold). Let go, a carried one finds its feet if it stands, and breaks its fall if it does
-- not.
function D.Held(st,on)
 local N,id=K.N,st.id
 if not id then return end
 if on then
  N.StopTask(id) N.Send(id,'stopAllBehaviours')
  N.Send(id,'carried start=true hold=false')
 else
  N.Send(id,'carried start=false') N.Send(id,'stopAllBehaviours')
  if (st.upright or 0)>=M.DOWN_UPRIGHT then N.Balance(id) else N.CatchFall(id) end
 end
end
return D
