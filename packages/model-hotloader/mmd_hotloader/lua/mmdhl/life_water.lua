-- Server observations for Life and Dynamic Active Ragdoll. Source owns all
-- submerged volume, angular response and drag on a simulated physics object.
-- Only an awake swimmer applies stroke impulses. No timers or entity scans.
local Life=mmdhl.life
local D=Life.drown
local H={} Life.water=H
local min,max,abs,clamp=math.min,math.max,math.abs,math.Clamp
local function finite(v) return type(v)=='number' and v>=0 and v<math.huge end

-- Source volumes are in cubic inches. A ratio of mass / displaced mass makes
-- a completely immersed shape neutral in fresh water. Lift a little more at
-- the ribs and less at the feet. Every segment still responds to its own shape.
H.KG_PER_CUBE=1000*.0254^3
Life.LIFTS={[0]=1,1.1,1.28,1,.95,.92,.88,.88,.95,.92,.88,.88,.92,.86,.82,.92,.86,.82}
function H.Ratio(i,share,base,kg,volume,breath,gravity)
 if share<=0 then return 0 end
 local shape=Life.LIFTS[i] or 1
 if i==2 then shape=shape-.14*(1-breath) end
 if not (finite(volume) and volume>.01 and finite(kg) and kg>0) then
  -- Generated boxes and spheres do not report a usable volume.
  return clamp(base*share*shape,0,4)
 end
 return kg/(volume*H.KG_PER_CUBE)*shape*1.085*share*gravity
end
local function driven(ent)
 local active=mmdhl.active
 return active and active.Driven and active.Driven()[ent]
end
-- Drive 0 places a whole visible rig with Source motion turned off.
-- That is an active controller, not a group of Physics Gun freezes.
function H.Placed(ent)
 local st=driven(ent)
 return st and st.id~=nil and not st.host or false
end
local function weight(st)
 -- A hosted free mover's vertical acceleration is supplied in metres
 -- by its controller. Supported bodies use Source gravity again.
 if not (st and st.id and st.host and st.sync and not st.supported) then return 1 end
 local g=physenv and physenv.GetGravity and -physenv.GetGravity().z or 600
 return g>0 and clamp(9.81/(.0254*g),.25,2) or 1
end
function Life.Float(ent,water,st)
 local cache=ent.MMDHLLifeFloat
 if water==false and not cache then return end
 st=st or driven(ent)
 local p=Life.cast and Life.cast[ent]
 if water~=false and (p and p.still or st and st.id and not st.host) then return end
 local m=p and p.m
 local share,gravity=Life.Number('float')/100,weight(st)
 local breath=(m and (m.state=='dead' or m.terminal)) and 0 or m and (m.air or 1) or 1
 -- Quantize the small lung contribution. No write for a steady reading.
 breath=math.floor(clamp(breath,0,1)*8+.5)/8
 if not cache then cache={} ent.MMDHLLifeFloat=cache end
 local mass=0
 local missing=false
 for i=0,ent:GetPhysicsObjectCount()-1 do
  local ph=ent:GetPhysicsObjectNum(i)
  if IsValid(ph) and (water==false or not ph.IsMotionEnabled or ph:IsMotionEnabled()) then
   local kg=ph:GetMass()
   mass=mass+kg
   -- Some branches only expose a setter. Preserve that native ratio.
   local ratio=ph.GetBuoyancyRatio and ph:GetBuoyancyRatio()
   if finite(ratio) and ph.SetBuoyancyRatio then
    local prior=cache[i]
    if type(prior)~='table' or not IsValid(prior.object) or prior.object~=ph then
     -- The same numeric index can now name a different object. A live Lua
     -- refresh from the old numeric cache still knows the original ratio.
     prior={object=ph,base=finite(prior) and prior or ratio}
     cache[i]=prior
    end
    local owned=prior.set==nil or abs(ratio-prior.set)<1e-5*max(1,ratio)
    if water==false then
     if owned and ratio~=prior.base then ph:SetBuoyancyRatio(prior.base) end
    else
     -- A material/weight edit can replace a ratio while in the water. Keep
     -- that newer baseline, never multiply our own last write a second time.
     if not owned then prior.base=ratio end
     local volume=ph.GetVolume and ph:GetVolume()
     local target=H.Ratio(i,share,prior.base,kg,volume,breath,gravity)
     if finite(target) and abs(target-ratio)>1e-6*max(1,ratio) then ph:SetBuoyancyRatio(target) end
     prior.set=target
    end
   elseif not ph.GetBuoyancyRatio and water~=false and ph.GetVolume and ph.GetVelocity then
    local v=ph:GetVolume()
    if finite(v) and v>.01 and kg>0 then
     local item=cache[i]
     if type(item)~='table' or not IsValid(item.object) or item.object~=ph then item={object=ph} cache[i]=item end
     item.native=v*H.KG_PER_CUBE
     item.target=item.native*H.Ratio(i,share,1,kg,v,breath,gravity)
     item.radius=clamp((v*.2387324)^(1/3),1,10)
     item.mass,item.readOnly=kg,true
     missing=true
    end
   end
  end
 end
 if missing or cache.readOnly then
  H.Fallback(ent,cache,missing and share>0,p and p.surface or st and st.water)
 end
 if water==false then ent.MMDHLLifeFloat=nil else cache.mass=mass end
 return mass
end
-- Water and ground observations. A physical sample should agree on two
-- clients with different rendering options. Cosmetic waves have no vote.
local function wet(pos)
 return bit.band(util.PointContents(pos),bit.bor(CONTENTS_WATER,CONTENTS_SLIME or 0))~=0
end
H.Wet=wet
local waterTrace={}
function H.Surface(pos)
 if not wet(pos) then return nil end
 local top=pos+Vector(0,0,64)
 local rise=64
 for _=1,7 do
  if not wet(top) then break end
  rise=rise*2 top.z=pos.z+rise
 end
 if wet(top) then return nil end
 waterTrace.start,waterTrace.endpos,waterTrace.mask=top,pos,bit.bor(CONTENTS_WATER,CONTENTS_SLIME or 0)
 local tr=util.TraceLine(waterTrace)
 if tr.Hit and not tr.StartSolid and tr.HitPos.z>=pos.z then return tr.HitPos.z end
 -- A roof over the water can put the trace inside solid. The contents
 -- transition still gives the physical level.
 local lo=pos.z
 for _=1,14 do
  local mid=(lo+top.z)*.5
  local z=top.z top.z=mid
  if wet(top) then lo=mid top.z=z end
 end
 return (lo+top.z)*.5
end
-- Read-only physics objects. Source still owns drag and displaces their
-- native volume. Estimate only the missing lift, and only after observing
-- downward motion. No controller can accumulate error while pinned.
local falling={}
function H.Residual(ent,cache,g,dt)
 local p=Life.cast and Life.cast[ent]
 if g<=0 or dt<=0 or p and p.still then return false end
 local total,wanted,actual,speed=0,0,0,0
 local level=cache.level
 for i=0,ent:GetPhysicsObjectCount()-1 do
  local a=cache[i]
  if a and a.readOnly then
   a.share=0
   local ph=a.object
   if IsValid(ph) and ph:IsMotionEnabled() and not ph:IsAsleep() then
    local at=ph:LocalToWorld(ph:GetMassCenter())
    local r=a.radius
    -- The equivalent sphere's submerged cap. Reject a dry part beside
    -- a bank even when the torso is in the water.
    if wet(at-vector_up*r) then
     level=level or H.Surface(at-vector_up*r)
     if level then
      local h=clamp(.5+.5*(level-at.z)/r,0,1)
      local fraction=h*h*(3-2*h)
      a.share=a.mass*fraction
      actual=actual+fraction*a.native wanted=wanted+fraction*a.target
      speed=speed+a.share*ph:GetVelocity().z total=total+a.share
     end
    end
   end
  end
 end
 if total<.01 or wanted<=actual then return false end
 speed=speed/total
 if not cache.descended and speed> -12 then return false end
 cache.descended=true cache.level=level
 -- Bound the residual to a fraction of one weight. Taper on ascent rather
 -- than counteracting a launch or undoing the velocity from a grab.
 local delta=min(.72,(wanted-actual)/total)*g*min(dt,.05)*clamp(1-max(0,speed)/32,0,1)
 cache.correction=delta
 if delta>0 then
  for i=0,ent:GetPhysicsObjectCount()-1 do
   local a=cache[i]
   -- Applying at each part's own centre gives the resultant torque about
   -- the actor's centre of mass with no separate righting motor.
   if a and a.readOnly and a.share>0 and IsValid(a.object) then a.object:ApplyForceCenter(vector_up*(a.share*delta)) end
  end
 end
 return true
end
local function settle()
 local dt,g=engine.TickInterval(),max(0,-physenv.GetGravity().z)
 for ent,cache in pairs(falling) do
  if not IsValid(ent) or ent.MMDHLLifeFloat~=cache or not H.Residual(ent,cache,g,dt) then
   falling[ent]=nil cache.descended,cache.correction=nil,nil
  end
 end
 if not next(falling) then hook.Remove('Tick','MMDHL.LifeDisplacement') end
end
function H.Fallback(ent,cache,on,level)
 cache.readOnly=on
 if not on then
  falling[ent]=nil
  if not next(falling) then hook.Remove('Tick','MMDHL.LifeDisplacement') end
  return
 end
 cache.level=level
 if falling[ent]==cache then return end
 local chest=ent:GetPhysicsObjectNum(2)
 if not IsValid(chest) or chest:IsAsleep() or chest:GetVelocity().z> -12 then return end
 if not next(falling) then hook.Add('Tick','MMDHL.LifeDisplacement',settle) end
 falling[ent]=cache
end
function H.Airway(p,eyes,front,up)
 local ent=p.ent
 local scale=IsValid(ent) and ent.GetModelScale and ent:GetModelScale() or 1
 local mouth=eyes-(up or vector_up)*(2.4*scale)+front*(.6*scale)
 -- Prefer a distinct, plausible mouth attachment and update its world
 -- position from the physical head even between bone refreshes.
 local ragdoll=IsValid(ent) and ent.LookupAttachment and ent:IsRagdoll()
 local ph=ragdoll and ent:GetPhysicsObjectNum(3)
 if IsValid(ph) and ph.WorldToLocal then
  -- Invalid Source physics objects cannot even be compared for equality.
  if not IsValid(p.mouthOn) or p.mouthOn~=ph then
   p.mouthOn,p.mouthAt=ph,nil
   local id=ent:LookupAttachment('mouth') or 0
   if id>0 and id~=ent:LookupAttachment('eyes') then
    local a=ent:GetAttachment(id)
    if a and a.Pos:DistToSqr(ph:GetPos())<(14*scale)^2 then p.mouthAt=ph:WorldToLocal(a.Pos) end
   end
  end
  if p.mouthAt then mouth=ph:LocalToWorld(p.mouthAt) end
 else
  p.mouthOn,p.mouthAt=nil,nil
 end
 if ragdoll and not p.mouthAt and (not IsValid(p.eyesOn) or p.eyesOn~=ent) then
  -- Missing attachment. The head's actual side and the axis of the neck
  -- are a better fallback than the ragdoll entity's spawn angles.
  local head,chest=ent:GetPhysicsObjectNum(3),ent:GetPhysicsObjectNum(2)
  if IsValid(head) and IsValid(chest) then
   local at=head:GetPos()
   local neck=(at-chest:GetPos()):GetNormalized()
   mouth=at+head:GetAngles():Forward()*(2*scale)-neck*(.4*scale)
  end
 end
 p.mouth=mouth
 local was=p.m.lungs and p.m.lungs.covered
 if wet(mouth) then
  local z=H.Surface(mouth)
  p.surface=z
  return was or not z or mouth.z<z-.30
 end
 -- Once covered, require both a little clearance and a little time.
 return was and wet(mouth-Vector(0,0,.16)) or false
end

local reach={[0]=6,[2]=6,[14]=5,[17]=5,[13]=4,[16]=4,[7]=3,[11]=3}
local supportParts={0,2,14,17,13,16,7,11}
local probe={}
function H.Support(ent,st,surface)
 if st and not st.swim and st.support and st.support.grounded then return true,0 end
 local scale=st and st.bind and st.bind.scale or ent.GetModelScale and ent:GetModelScale() or 1
 probe.mask,probe.filter=MASK_SOLID,ent
 for _,i in ipairs(supportParts) do
  local ph=ent:GetPhysicsObjectNum(i)
  if IsValid(ph) and (ph:IsMotionEnabled() or st and st.id and not st.host) then
   local pos=ph:GetPos()
   if (i~=7 and i~=11) or not surface or pos.z>=surface-3 then
    probe.start,probe.endpos=pos,pos-Vector(0,0,reach[i]*scale+1.5)
    local t=util.TraceLine(probe)
    if t.Hit and not t.StartSolid and not t.AllSolid and (not t.HitNormal or t.HitNormal.z>.56) then
     local b=t.Entity
     if not IsValid(b) or not (b:IsPlayer() or b:IsNPC() or b:IsRagdoll()) then
      local v=ph:GetVelocity()
      local other=IsValid(b) and b:GetPhysicsObject()
      if IsValid(other) and other.GetVelocityAtPoint then v=v-other:GetVelocityAtPoint(t.HitPos)
      elseif IsValid(b) then v=v-b:GetVelocity() end
      if math.abs(v.z)<22 and v:LengthSqr()<48^2 then probe.filter=nil return true,math.sqrt(v:LengthSqr()) end
     end
    end
   end
  end
 end
 probe.filter=nil
 return false
end
-- A wet foot gets its own partial lift, never an airway event. Only a wet
-- torso or mouth qualifies for treading. Sample a torso on its actual side
-- of the bank instead of extrapolating a remembered surface across a wall.
function H.Observe(p,now,mid)
 local ent=p.ent
 local chest=ent:GetPhysicsObjectNum(2)
 local torso=IsValid(chest) and chest:GetPos() or mid
 local inWater=wet(torso) or wet(mid)
 local level=ent.WaterLevel and ent:WaterLevel() or 0
 local water=inWater or p.facts.mouth or level>0
 local st=driven(ent)
 if water then
  p.wetSince=p.wetSince or now
  if not p.facts.mouth or not p.surface then p.surface=H.Surface(torso) or H.Surface(mid) end
  if not (st and st.id and not st.host) then Life.Float(ent,true,st) end
 elseif p.wetSince or ent.MMDHLLifeFloat then
  p.wetSince,p.surface=nil,nil Life.Float(ent,false)
 end
 return inWater
end
function H.Facts(p,now)
 local f,m,ent=p.facts,p.m,p.ent
 local st=driven(ent)
 local load=Life.burdens and Life.burdens[ent]
 f.compression=load and load.compression
 f.linked=p.kind=='body' or st and IsValid(st.npc)
 -- f.pinned belongs to the load reader. The expression controller
 -- indexes it by limb. A physics lock must never replace it with a flag.
 if type(f.pinned)=='table' and not next(f.pinned) then f.pinned=nil end
 local locked=(p.pins or 0)>0 and not (st and st.id and not st.host)
 if locked or st and (st.frozen or st.externalPin) or load and load.blocked then f.blocked=true end
 local q=m.swim
 if not (p.wetSince or m.water or q and ((q.reserve or 1)<1 or (q.work or 0)>0)) then return end
 local free=not (f.held or f.pinned or f.blocked)
 f.supported=false
 if free then f.supported,f.supportSpeed=H.Support(ent,st,p.surface) end
 f.swimDriven=st and st.id~=nil and st.swim~=nil
 f.treads=free and p.kind=='ragdoll' and not p.driven and f.drown and p.wetSince~=nil and p.surface~=nil and not f.lying
  and not (st and st.id)
 if f.treads and not f.mouth and not f.supported then f.swims=q and q.reserve or 1 end
 if q and q.empty then f.swims=nil end
 if Life.Trace and now>=(p.waterTraceAt or 0) then
  p.waterTraceAt=now+.5
  local s=st and st.swim or Life.swimmers and Life.swimmers[p]
  local l=m.lungs
  local cache=ent.MMDHLLifeFloat
  Life.Trace(ent,'water','sample',f.mouth and 'covered' or 'open',
   'supported',f.supported,'reserve',q and q.reserve,'power',s and s.power,
   'lift',s and s.lift,'steer',s and s.steer,'right',s and s.right,
   'cadence',s and s.cadence,'air',m.air,'water',l and l.water,
   'gas',l and l.v,'pressure',l and l.compression,'correction',cache and cache.correction)
 end
end
-- An authored pose owns the physical and visible channels. It takes no
-- impulses, ratio writes or delayed recovery actions. Keep the mouth clock
-- running unless the whole ragdoll is explicitly frozen as a picture.
function H.Posed(p,now,headOf)
 local ent,m=p.ent,p.m
 if Life.swimmers then Life.swimmers[p]=nil end
 if p.frozen or ent:GetNWBool('IsStatue',false) then
  D.Pause(m,now) p.waterPicture=true
  return 1
 end
 if p.waterPicture then H.Resume(p,now) end
 local eyes,front,up=headOf(p)
 local covered=H.Airway(p,eyes,front,up)
 local load=Life.burdens and Life.burdens[ent]
 local l=m.lungs
 if not (covered or m.water or l and (l.covered or (l.compression or 0)>0 or (l.water or 0)>0) or
  (m.air or 1)<1 or load and (load.compression or 0)>0 or m.swim and (m.swim.work or 0)>0) then return 1 end
 local f=p.facts
 f.mouth,f.under=covered,covered
 f.drown,f.hold,f.back=Life.Number('drown')~=0,Life.Number('drown_hold'),Life.Number('drown_back')
 f.compression=load and load.compression
 f.linked=p.kind=='body' or IsValid(p.npc)
 f.treads,f.swims,f.swimDriven,f.supported,f.blocked=false,nil,false,false,true
 local dt=max(0,now-(m.lungAt or m.at or now))
 D.Step(m,now,dt,f)
 return (covered or m.water) and .2 or 1
end
function H.Resume(p,now)
 D.Pause(p.m,now)
 p.waterPicture=nil
end
-- Passive, terminal and scenery-only bodies bypass the normal mind update.
-- Recheck immediately during mass fitting, then use their ordinary cadence.
function H.Passive(p,now,headOf)
 local ent,m=p.ent,p.m
 if not ent:IsRagdoll() then return end
 if headOf then
  local eyes,front,up=headOf(p)
  p.facts.mouth=H.Airway(p,eyes,front,up)
 else
  local head=ent:GetPhysicsObjectNum(3)
  p.facts.mouth=IsValid(head) and wet(head:GetPos()) or false
 end
 H.Observe(p,now,ent:WorldSpaceCenter())
 local load=Life.burdens and Life.burdens[ent]
 if p.facts.mouth or load and load.compression or m.lungs then
  D.Chest(m,now,max(0,now-(p.physicalAt or now)),p.facts.mouth,load and load.compression)
  p.physicalAt=now
 end
 if p.wetSince and now-p.wetSince<1 then p.nextAt=min(p.nextAt,now+.1) end
end
function H.Publish(p,alive)
 local l,w=p.m.lungs,p.m.water
 local value=alive and l and ((l.covered and 16 or 0)+math.floor((l.compression or 0)*15+.5)) or 0
 if alive and w and w.gone then value=value+32 end
 if value~=(p.sentAir or 0) then p.ent:SetNW2Int(Life.AIR,value) p.sentAir=value end
end

-- One record per actor, also while the active controller runs without Life.
-- Weak keys never retain an old entity when a numeric index is reused.
local reserves=setmetatable({},{__mode='k'})
-- Compare simulation samples only within one live actor. A duplicate
-- gets a new key even if the engine recycles the same numeric index.
local function owner(st,p)
 local actor=st and IsValid(st.npc) and st.npc or p and IsValid(p.npc) and p.npc or st and st.ent or p.ent
 -- The temporary body's generation differs from the NPC's. Use the
 -- permanent actor's binding, also when Life is disabled.
 local who=p and p.ent==actor and p or mmdhl.Characters and mmdhl.Characters()[actor]
 return actor,who and who.asset or p and p.asset,who and who.generation
end
local function newer(q,candidate,now,asset,generation)
 if candidate and not candidate.retired and candidate.at and candidate.at<=now
  and (not candidate.asset or not asset or candidate.asset==asset)
  and (not candidate.generation or not generation or candidate.generation==generation)
  and (not q or candidate.at>q.at) then return candidate end
 return q
end
local function latest(st,actor,now,asset,generation)
 local q=newer(nil,reserves[actor],now,asset,generation)
 if st and (not st.swimOwner or IsValid(st.swimOwner) and st.swimOwner==actor) then
  q=newer(q,st.swimReserve,now,asset,generation)
  q=newer(q,st.swimMind and st.swimMind.swim,now,asset,generation)
 end
 return q
end
local function bind(st,actor,m,q,asset,generation)
 if q then q.asset,q.generation=asset or q.asset,generation or q.generation end
 reserves[actor]=q
 if m then m.swim=q end
 if st then
  st.swimOwner,st.swimReserve=actor,q
  if st.swimMind then st.swimMind.swim=q end
 end
end
-- A toggle saves the scalar reserve. Keep the observation boundary only
-- on the live object. Absolute timestamps never enter a save or copy.
function H.Park(p,now)
 local m=p.m
 if not m.swim or m.swim.retired then return end
 local st=driven(p.ent)
 local actor,asset,generation=owner(st,p)
 local q=newer(latest(st,actor,now,asset,generation),m.swim,now,asset,generation)
 if not q then return end
 q.parkedAt=now
 if not (st and st.id and (st.swim or st.wade)) then
  q.at,q.work,q.restAt=now,0,nil
 end
 bind(st,actor,m,q,asset,generation)
end
-- Reconcile before publishing or storing the restored mind, including
-- an exhausted swimmer with no future powered tick. A duplicator callback
-- deliberately replaces any provisional activity on the new body.
function H.Rebind(p,now,copy)
 local st=driven(p.ent)
 local actor,asset,generation=owner(st,p)
 local current=latest(st,actor,now,asset,generation)
 local m=p.m
 local q=m.swim
 if not copy and not m.terminal and m.state~='dead' and current and current.parkedAt
  and (current.at>current.parkedAt or current.at==now or not q) then
  q=current
 end
 if current~=q and current then current.retired=true current.empty=nil end
 if q then q.parkedAt=nil end
 bind(st,actor,m,q,asset,generation)
end
-- A new life on the same body, without a mind that could end the old one (K.Revive does, where there is one).
function H.Retire(ent)
 local q=reserves[ent]
 if q then q.retired=true q.empty=nil reserves[ent]=nil end
end
function H.Controller(st,now,swimming)
 local p=Life.cast and Life.cast[st.ent]
 local f=p and p.facts
 local actor,asset,generation=owner(st,p)
 local m=p and p.m
 if not m then
  if not st.swimMind then st.swimMind={state='awake',vigour=1} end
  m=st.swimMind
 end
 local q=latest(st,actor,now,asset,generation)
 if p then
  q=newer(q,m.swim,now,asset,generation)
  if q then q.parkedAt=nil end
 end
 q=q or {}
 if not p and not q.parkedAt then q.parkedAt=now end
 bind(st,actor,m,q,asset,generation)
 local blocked=st.fainted or st.dead or st.held or st.drag or st.frozen or st.externalGrip or st.externalPin
  or f and (f.held or f.pinned or f.blocked) or mmdhl.active and mmdhl.active.AtRest and mmdhl.active.AtRest(st)
 local willing=not blocked and D.Willing(m)
 local supported=f and f.supported or not f and st.support and st.support.grounded and not st.swim
 local s=st.swim or st.wade
 local working=swimming and willing
 D.Exert(m,now,working,supported and not blocked,s and s.to,s and (s.lift or 0)>0,s and (s.right or 0)~=0)
 if not working then return 0,0 end
 local stage,x=D.Stage(m)
 return D.Power(m,0,nil,stage,x)
end
-- Apply the plain controller's impulses only for the last confirmed
-- physical owner. A handoff between samples or crossing completely onto
-- the bank cuts the drive immediately, without resetting the reserve.
function H.Stroke(p,s,now,dt,g)
 local m,ent,f=p.m,p.ent,p.facts
 s.lift,s.steer,s.right=0,0,0
 if s.sits and f.supported and not f.mouth then return end
 if not (s.power>0 and s.z and D.Willing(m)) or p.still or p.driven or p.heldBy or f.held or f.blocked or
  (p.pins or 0)>0 or m.swim and m.swim.empty then return end
 local active=mmdhl.active
 if active and active.Has and active.Has(ent) then return end
 local belly,chest,head=ent:GetPhysicsObjectNum(1),ent:GetPhysicsObjectNum(2),ent:GetPhysicsObjectNum(3)
 if not (IsValid(belly) and IsValid(chest) and IsValid(head)) or not
  (belly:IsMotionEnabled() and chest:IsMotionEnabled() and head:IsMotionEnabled()) then return end
 local at=chest:GetPos()
 if at.z>=s.z+9 or not (wet(at) or wet(belly:GetPos()) or wet(head:GetPos())) then return end
 local v=chest:GetVelocity()
 local power=s.power
 s.lift=D.Lift(s,s.z+s.over-head:GetPos().z,v.z,g,dt,now)*power*dt
 local up=s.lift*s.mass
 chest:ApplyForceCenter(Vector(0,0,up*.62))
 belly:ApplyForceCenter(Vector(0,0,up*.2))
 head:ApplyForceCenter(Vector(0,0,up*.18))
 if not s.shore then return end
 -- A distant plan is a direction only. A newly parked prop or a vertical
 -- step on the last few feet blocks the pull, including in the shallows.
 if now>=(s.pathAt or 0) then
  s.pathAt=now+.2
  probe.start=Vector(at.x,at.y,s.z+3) probe.endpos=probe.start+s.shore*16
  probe.mask,probe.filter=MASK_SOLID,ent
  local t=util.TraceLine(probe)
  probe.filter=nil
  s.obstacle=t.StartSolid or t.Hit and (not t.HitNormal or t.HitNormal.z<.56)
 end
 if s.obstacle then s.pulls=nil return end
 local deep=f.supported and s.deep or nil
 s.steer=D.Ashore(s,v:Dot(s.shore),deep,now,dt)*power*dt
 local push=s.steer*s.mass
 chest:ApplyForceCenter(s.shore*(push*.6))
 belly:ApplyForceCenter(s.shore*(push*.4))
end
function H.Fatal(p)
 local w=p.m.water
 if not (w and w.fatal and not w.attempted) then return false end
 local active=mmdhl.active
 local npc=p.kind=='npc' and p.ent or active and active.LinkedNPC and active.LinkedNPC(p.ent)
 local st=driven(p.ent)
 if not IsValid(npc) then npc=p.kind=='body' and p.npc or st and st.npc end
 if not IsValid(npc) then return false end
 w.fatal,w.attempted=nil,true
 if npc:Health()>0 then
  local by=st and (st.drag and st.drag.ply or st.stockHolder) or p.heldBy
  local d=DamageInfo()
  d:SetDamage(npc:Health()+100) d:SetDamageType(DMG_DROWN or 16384)
  d:SetAttacker(IsValid(by) and by or game.GetWorld()) d:SetInflictor(game.GetWorld())
  d:SetDamagePosition(npc:GetPos())
  npc:TakeDamageInfo(d)
 end
 return true
end
return H
