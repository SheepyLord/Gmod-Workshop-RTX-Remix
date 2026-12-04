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
 local masses=st.bind.masses
 local centres=st.centres or {} st.centres=centres
 for i=0,17 do
  local p=st.bodies[i]
  if IsValid(p) then
   if not keep[i] then
    local linear,angular=p:GetDamping()
    keep[i]={mass=p:GetMass(),gravity=p:IsGravityEnabled(),linear=linear or 0,angular=angular or 0,self=p:HasGameFlag(D.NO_SELF)}
   end
   p:EnableMotion(true) p:EnableCollisions(true) p:EnableGravity(false) p:SetDamping(0,0)
   -- Leave the forearms, hands and trunk their authored collision pairs. Upper arms touch their
   -- shoulder hulls at bind, so those and the legs still use Delirium's self contacts.
   if i>3 and i~=6 and i~=7 and i~=10 and i~=11 then p:AddGameFlag(D.NO_SELF) end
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
 -- (The body the gun held is put back with the rest.)
 st.grip=nil
 st.host=nil st.sync=nil st.syncAt=nil st.grab=nil
 local N=K.N
 if st.id and N then N.Host(st.id,false) end
 local keep=st.keep
 for i=0,17 do
  local p,k=st.bodies[i],keep and keep[i]
  if IsValid(p) and k then
   p:SetMass(k.mass) p:EnableGravity(k.gravity) p:SetDamping(k.linear,k.angular)
   if not k.self then p:ClearGameFlag(D.NO_SELF) end
   p:Wake()
  end
 end
 st.keep=nil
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
-- Before the engine's step: the game's bodies to the engine. Returns false when a body is gone.
function D.Before(st,now)
 if st.syncAt and now>=st.syncAt then D.Sync(st,true) end
 if not D.Read(st,seen) then return false end
 local felt,which,far=K.N.Sync(st.id,seen,st.sync and 1 or 0,D.GATE_V,D.GATE_W,D.SAME_PLACE,D.SAME_TURN)
 if felt==false then K.say(st,'sync: %s',tostring(which)) return true end
 st.gameFelt,st.gameWhich,st.gameFar=felt or 0,which or -1,far or 0
 return true
end
-- After it: each body is given its motion for the game's next step. target: a pose to take the bodies to instead
-- of the engine's own (108 numbers), or nil. Returns false when the engine has no word.
function D.After(st,dt,target)
 local taken=target~=nil or not st.sync
 if not K.N.Lead(st.id,cmd,dt,target,taken and D.TRACK_V or D.MOST_V,taken and D.TRACK_W or D.MOST_W,D.CLOSE_V,D.SETTLE_W) then return false end
 for i=0,17 do
  local p=st.bodies[i]
  local k=i*7
  -- (One the game never showed has no word yet; one a tool froze stays frozen: the engine takes it as held.)
  if IsValid(p) and cmd[k+7]==0 and p:IsMotionEnabled() then
   vec:SetUnpacked(cmd[k+1],cmd[k+2],cmd[k+3]) p:SetVelocityInstantaneous(vec)
   vec:SetUnpacked(cmd[k+4],cmd[k+5],cmd[k+6]) p:SetAngleVelocityInstantaneous(vec)
   if p:IsAsleep() then p:Wake() end
  end
 end
 -- The physics gun's hold: st.drag (body: which of the 18, at: the held point in that body's own frame, to: where
 -- the gun has it, most: the fastest it is taken there, when that is not the hold's own, free: along the ground
 -- only, up and down being the engine's).
 local d=st.drag
 local p=d and d.body and d.to and st.bodies[d.body]
 if p and IsValid(p) and p:IsMotionEnabled() then
  local v=(d.to-p:LocalToWorld(d.at))*D.HOLD_RATE
  -- (Up and down as the engine has it, where active.lua leaves that to the character: st.drag.free.)
  if d.free then v.z=0 end
  local speed,most=v:Length(),d.most or D.HOLD_MOST
  if speed>most then v:Mul(most/speed) end
  if d.free then v.z=cmd[d.body*7+3] end
  p:SetVelocityInstantaneous(v)
  p:SetAngleVelocityInstantaneous(p:GetAngleVelocity()*D.HOLD_SPIN)
 end
 return true
end
function D.Grip(st,body)
 D.Ungrip(st)
 local p,masses=st.bodies[body],st.bind and st.bind.masses
 if not (IsValid(p) and masses) then return end
 local total=0 for i=1,18 do total=total+(tonumber(masses[i]) or 0) end
 local own=p:GetMass()
 local heavy=math.Clamp(math.max(own,total*D.GRIP_SHARE),.5,500)
 if heavy>own then p:SetMass(heavy) st.grip={body=body,mass=own} end
end
function D.Ungrip(st)
 local g=st.grip st.grip=nil
 local p=g and st.bodies[g.body]
 if IsValid(p) then p:SetMass(g.mass) end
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
