-- One server sample of the loads on a ragdoll for both controllers (ADR 0754).
-- The primary contact still supplies by/kind/at/body. mass is the sum carried,
-- in equivalent kg, and regions divides it between the affected physics bones.
local Life=mmdhl.life
local min,max,abs=math.min,math.max,math.abs
Life.BURDEN_EVERY=.09
Life.BURDEN_KEEPS=.4
Life.BURDEN_LEAST=2
local loads=setmetatable({},{__mode='k'})
Life.burdens=loads
local LIMB={[4]=1,[5]=1,[6]=1,[7]=1,[8]=2,[9]=2,[10]=2,[11]=2,[12]=3,[13]=3,[14]=3,[15]=4,[16]=4,[17]=4}
local CORE={[0]=.45,[1]=1,[2]=1}
local FEET={'ValveBiped.Bip01_L_Foot','ValveBiped.Bip01_R_Foot'}
local MAX_SOURCES,MAX_CONTACTS,MAX_MASS=12,16,800
local function clear(a) for k in pairs(a) do a[k]=nil end end
local function centre(ph)
 if ph.GetMassCenter and ph.LocalToWorld then return ph:LocalToWorld(ph:GetMassCenter()) end
 return ph:GetPos()
end
local function weight(e)
 local n=e:GetPhysicsObjectCount()
 if n<=1 then local ph=e:GetPhysicsObject() return IsValid(ph) and ph:GetMass() or 0 end
 local total=0
 for i=0,min(n,18)-1 do
  local ph=e:GetPhysicsObjectNum(i)
  if IsValid(ph) then total=total+ph:GetMass() end
 end
 return total
end
local function bodyAt(ent,at,who)
 local tr=util.TraceLine({start=at+Vector(0,0,14),endpos=at-Vector(0,0,22),filter=who,mask=MASK_SOLID})
 if tr.Entity==ent and tr.PhysicsBone then return tr.PhysicsBone end
 local chosen,best=0,math.huge
 for i=0,min(ent:GetPhysicsObjectCount(),18)-1 do
  local ph=ent:GetPhysicsObjectNum(i)
  if IsValid(ph) then local d=ph:GetPos():DistToSqr(at) if d<best then chosen,best=i,d end end
 end
 return chosen
end
local function footOf(who,ent,body)
 local at,ph=who:GetPos(),ent:GetPhysicsObjectNum(body)
 local to=IsValid(ph) and ph:GetPos() or at
 local best,bestD
 for _,name in ipairs(FEET) do
  local b=who:LookupBone(name) local pos=b and who:GetBonePosition(b)
  if pos and pos:DistToSqr(at)<45*45 then
   local d=pos:DistToSqr(to) if not best or d<bestD then best,bestD=pos,d end
  end
 end
 return best or at
end

local reclaim
-- Keep the scratch tables for a source only while it is nearby. A single
-- crate can touch many bones. Never assign its mass once per bone.
local function source(load,e,kind)
 local s=load.items[e]
 if not s then
  if load.count>=MAX_SOURCES then
   if load.reclaimed~=load.scan then reclaim(load) end
   if load.count>=MAX_SOURCES then load.full=true return end
  end
  s=load.previous and load.previous[e] or {kind=kind,shares={},force={},bodies={},above={}}
  load.items[e]=s load.count=load.count+1
 end
 if s.scan~=load.scan then
  s.scan,s.body=load.scan,nil
  clear(s.shares) clear(s.force) clear(s.bodies) clear(s.above)
  s.support,s.forceKg,s.contactMass,s.fixed=0,0,0,nil
  s.x,s.y,s.z=0,0,0
 end
 return s
end
local function standing(ent,load,e,kind,kg)
 local on=e:GetGroundEntity()
 if on~=ent then
  if kind=='player' and IsValid(on) and not on:IsWorld() then
   load.on[on]=min(MAX_MASS,(load.on[on] or 0)+max(kg,weight(e)))
  end
  return
 end
 local s=source(load,e,kind)
 if not s then
  -- Direct players are sampled first. At true overflow only, a sleeping
  -- support can yield its weight for one scan while keeping its anchors.
  -- Prefer a mobile support over any fixed obstruction.
  if kind~='player' or load.standing then return end
  local movable,fixed
  for _,old in pairs(load.items) do
   if old.anchored==load.scan then
    if old.fixed then
     if not fixed or old.kg<fixed.kg then fixed=old end
    elseif not movable or old.kg<movable.kg then movable=old end
   end
  end
  if not (movable or fixed) then return end
  load.standing,load.omit=e,movable or fixed
  s=load.foot or {kind='player',shares={}}
  load.foot=s clear(s.shares)
 end
 local i=bodyAt(ent,e:GetPos(),e)
 s.support,s.shares[i],s.kg,s.body=1,1,min(MAX_MASS,max(kg,weight(e))),i
 s.since=s.since or load.sample
 s.seen,s.column=load.sample,true
end
local function fixed(e,ph,s,now)
 if not ph:IsMotionEnabled() or e:IsVehicle() or IsValid(e:GetParent()) then return true end
 if now>=(s.nextWeld or 0) then
  s.nextWeld=now+.4
  local weld=constraint and constraint.FindConstraint and constraint.FindConstraint(e,'Weld')
  s.weld=weld~=nil and weld~=false
 end
 return s.weld
end
local function accepts(ent,e)
 return IsValid(e) and e~=ent and not e:IsPlayer() and not e:IsWeapon() and not e.MMDHLActivePart
  and (e:GetMoveType()==MOVETYPE_VPHYSICS or e:IsVehicle() or e:IsRagdoll())
  and not e:GetNW2Bool('MMDHLActiveTaken',false)
end
-- Each contact point names the body by a handle of its own. Two handles of
-- one body are equal but never the same table key, so compare them.
local function counted(s,ph)
 for _,known in ipairs(s.bodies) do if known==ph then return true end end
 s.bodies[#s.bodies+1]=ph
end
-- Sample just one side of the manifold. Normal signs differ between the
-- two sides, so use the mass centre above the contact to decide who bears it.
local function contact(ent,load,i,ph,e,other,c,up,g,pin)
 local at,n=c.ContactPoint,c.Normal
 if not at or not IsValid(ph) then return end
 -- Two that already rest against each other have not just met.
 if e:IsRagdoll() and Life.Pairs and not (ph:IsAsleep() and other:IsAsleep()) then Life.Pairs.Touch(ent,e,at,ph,other,load.sample) end
 local above=(centre(other)-at):Dot(up)
 local vertical=n and min(1,abs(n:Dot(up))) or 1
 if pin then vertical=1
 elseif above<.1 or vertical<.32 then return end
 -- Do not turn a closing blow or sliding step into sustained pressure.
 -- The collision event is handled independently by the landing path.
 if n and ph.GetVelocityAtPoint and other.GetVelocityAtPoint then
  local v=ph:GetVelocityAtPoint(at)-other:GetVelocityAtPoint(at)
  if abs(v:Dot(n))>42 then return end
 end
 local s=source(load,e,e:IsVehicle() and 'vehicle' or 'thing') if not s then return end
 local force=tonumber(c.NormalForce)
 if not counted(s,other) then
  s.contactMass=s.contactMass+other:GetMass()
  s.fixed=s.fixed or pin or fixed(e,other,s,load.sample)
 end
 -- The highest measured value is bounded again below. Repeated normals
 -- on one face share the load, including on a host without NormalForce.
 if force and force>0 then
  local kg=min(MAX_MASS,force/g)*vertical
  s.forceKg=s.forceKg+kg s.force[i]=(s.force[i] or 0)+kg
 end
 s.x,s.y,s.z=s.x+at.x*vertical,s.y+at.y*vertical,s.z+at.z*vertical
 s.support=s.support+vertical s.shares[i]=(s.shares[i] or 0)+vertical
 if not s.body or (s.shares[i] or 0)>(s.shares[s.body] or 0) then
  s.body,s.ph,s.other=i,ph,other
 end
end
-- Older carriers may expose only the counterparty's snapshot, and the own one
-- of a bone that sleeps or is frozen may be left unread. Never combine this
-- path with a bone's own observations. A snapshot's handle equals the bone
-- but is no table key.
local function fromOther(ent,load,e,up,g)
 for k=0,min(e:GetPhysicsObjectCount(),18)-1 do
  local ph=e:GetPhysicsObjectNum(k)
  if IsValid(ph) and ph.GetFrictionSnapshot and not ph:IsAsleep() then
   local hits=ph:GetFrictionSnapshot() or {}
   for j=1,min(#hits,MAX_CONTACTS) do
    local c=hits[j]
    if IsValid(c.Other) and c.Other:GetEntity()==ent then
     for i,bone in pairs(load.ids) do
      if bone==c.Other then contact(ent,load,i,c.Other,e,ph,c,up,g) break end
     end
    end
   end
  end
 end
end
-- A wall on its own supports a body. A second fixed face squeezing
-- that same bone against it is a pin even when gravity is tangential.
local function lateral(hits,c,up,g)
 if not (c.Normal and abs(c.Normal:Dot(up))<.32 and not c.Other:IsMotionEnabled()) then return false end
 for j=1,min(#hits,MAX_CONTACTS) do
  local d=hits[j]
  if IsValid(d.Other) and d.Other~=c.Other and d.Normal and d.Normal:Dot(c.Normal)<-.8
     and not d.Other:IsMotionEnabled() and max(d.NormalForce or 0,c.NormalForce or 0)>g*.5 then return true end
 end
 return false
end
local function scan(ent,load)
 local gravity=physenv and physenv.GetGravity and physenv.GetGravity() or Vector(0,0,-600)
 local g=gravity:Length()
 local up=g>1 and gravity*(-1/g) or Vector(0,0,1)
 g=max(1,g)
 load.up=up clear(load.on)
 for _,ply in ipairs(player.GetAll()) do
  if ply:Alive() then standing(ent,load,ply,'player',85) end
 end
 local lo,hi
 clear(load.ids)
 -- A sleeping bone can still list what it touches. That is read only while
 -- no load is known: one can have come to rest before the first look.
 local first=load.count==0
 local kg=0
 for i=0,min(ent:GetPhysicsObjectCount(),18)-1 do
  local ph=ent:GetPhysicsObjectNum(i)
  if IsValid(ph) then
   load.ids[i]=ph
   local p=ph:GetPos()
   kg=kg+(ph.GetMass and ph:GetMass() or 4)
   if not lo then lo,hi=Vector(p),Vector(p)
   else
    lo.x,lo.y,lo.z=min(lo.x,p.x),min(lo.y,p.y),min(lo.z,p.z)
    hi.x,hi.y,hi.z=max(hi.x,p.x),max(hi.y,p.y),max(hi.z,p.z)
   end
   if ph.GetFrictionSnapshot then
    local asleep=ph:IsAsleep()
    local hits=(first or not asleep) and ph:GetFrictionSnapshot() or nil
    if hits and not (asleep and #hits==0) then load.ids[i]=nil for j=1,min(#hits,MAX_CONTACTS) do
     local c=hits[j] local other=c.Other local e=IsValid(other) and other:GetEntity()
     if accepts(ent,e) then contact(ent,load,i,ph,e,other,c,up,g,lateral(hits,c,up,g)) end
    end end
   end
  end
 end
 load.weight=max(30,kg)
 if not lo then return end
 local near=ents.FindInBox(lo-Vector(9,9,7),hi+Vector(9,9,16))
 for j=1,min(#near,32) do
  local e=near[j]
  if IsValid(e) and e~=ent and not e:IsPlayer() and not e:GetNW2Bool('MMDHLActiveTaken',false) then
   if e:IsNPC() or e.IsNextBot and e:IsNextBot() then standing(ent,load,e,'npc',60)
   elseif next(load.ids) and accepts(ent,e) then fromOther(ent,load,e,up,g) end
  end
 end
 clear(load.ids)
end

-- Estimate only one hop through a bottom prop when force is unavailable.
-- Count a box resting on it once, never recursively visit a pile.
local function above(ent,e,s,load)
 local ph=s.other
 if e:IsRagdoll() or not ph.GetFrictionSnapshot then return end
 local hits=ph:GetFrictionSnapshot() or {}
 local up=load.up
 for i=1,min(#hits,MAX_CONTACTS) do
  local c=hits[i] local other=c.Other
  local top=IsValid(other) and other:GetEntity()
  if top~=e and not s.above[top] and not load.items[top] and accepts(ent,top) and c.ContactPoint
     and (not c.Normal or abs(c.Normal:Dot(up))>.32) and (centre(other)-c.ContactPoint):Dot(up)>.1 then
   s.above[top]=other:GetMass()
   load.ids[top]=(load.ids[top] or 0)+1
  end
 end
end
local function anchor(ph,at)
 return ph.WorldToLocal and ph:WorldToLocal(at) or at-ph:GetPos()
end
local function place(ph,v)
 return ph.WorldToLocal and ph:LocalToWorld(v) or ph:GetPos()+v
end
local function finish(e,s,load)
 if s.column then return end
 local now=load.sample
 local kg=max(.1,s.contactMass)
 -- A transmitted normal load includes the weight above. Add no estimate
 -- to a measurement. Limit an isolated impact before smoothing the total.
 local sensed=s.forceKg>.01
 local extra=0
 for top,mass in pairs(s.above) do extra=extra+mass/load.ids[top] end
 clear(s.above)
 local target=sensed and min(s.forceKg,kg+350) or kg+min(250,extra)
 s.rider=load.on[e]
 if s.rider then target=sensed and max(target,kg+s.rider) or target+s.rider end
 if s.fixed then target=max(target,kg) end
 if not s.since then s.since=now end
 if s.kg then
  local alpha=1-math.exp(-max(0,now-s.seen)/.2)
  s.kg=s.kg+(target-s.kg)*alpha
 else s.kg=min(kg+(s.rider or 0),target) end
 s.kg=min(MAX_MASS,s.kg)
 s.seen=now
 local at=Vector(s.x/s.support,s.y/s.support,s.z/s.support)
 s.localAt=e:WorldToLocal(at)
 -- When Source puts the contact island to sleep there is no snapshot.
 -- Remember both anchors, so even moving a frozen object breaks the hold.
 s.here,s.there=anchor(s.ph,at),anchor(s.other,at)
 local shares,total=s.shares,s.support
 if sensed then shares,total=s.force,s.forceKg end
 for i,v in pairs(s.shares) do s.shares[i]=(shares[i] or 0)/total end
end
-- Freezing can empty the manifold before the island reports sleep. Keep
-- only an observed contact whose two anchors still coincide. Motion and
-- welds can change either way without a new collision or a physics wake.
local function resting(e,s,now)
 if s.column or not (IsValid(s.ph) and IsValid(s.other)) then return false end
 if s.other:IsMotionEnabled() and not s.other:IsAsleep() then return false end
 if place(s.ph,s.here):DistToSqr(place(s.other,s.there))>3.5^2 then return false end
 s.fixed=fixed(e,s.other,s,now)
 for _,ph in ipairs(s.bodies) do
  if IsValid(ph) and not ph:IsMotionEnabled() then s.fixed=true break end
 end
 return true
end
-- Only at capacity, make room for real contacts before applying the
-- short interruption allowance. A source not seen yet may arrive later
-- in this scan, so keep its smoothing history until collection ends.
reclaim=function(load)
 load.reclaimed=load.scan
 for e,s in pairs(load.items) do
  if s.scan~=load.scan then
   local valid=IsValid(e)
   if valid and resting(e,s,load.sample) then
    s.anchored=load.scan
   else
    if valid and (s.column or IsValid(s.other)) then
     load.previous=load.previous or {}
     load.previous[e]=s
    end
    load.items[e]=nil load.count=load.count-1
   end
  end
 end
end
local function add(load,s,restrictionsOnly)
 local kg=restrictionsOnly and 0 or s.kg
 load.mass=load.mass+kg
 if s.fixed then load.frozen=true end
 if s.kind=='player' or s.rider then load.player=true end
 if s.fixed or s.column or s.rider then load.blocked=true end
 for i,share in pairs(s.shares) do
  local carried=kg*share
  load.regions[i]=(load.regions[i] or 0)+carried
  if s.fixed then load.fixed[i]=true end
  local limb=LIMB[i]
  if limb then
   load.limbs[limb]=(load.limbs[limb] or 0)+carried
   if s.fixed or share>0 and (s.column or s.rider) then load.pinned[limb]=true end
  end
  if CORE[i] then load.compression=load.compression+carried*CORE[i] end
 end
end
local function tell(ent,load)
 local ok,err=pcall(hook.Run,'MMDHLBurden',ent,load)
 if not ok then ErrorNoHalt('[Model Hotloader] MMDHLBurden: '..tostring(err)..'\n') end
end
local function update(ent,load,now)
 -- A removed representative can trigger a second scan at this same
 -- simulation time. Keep elapsed time for smoothing, and use a distinct
 -- sequence for scratch contacts so a retired body is never read again.
 load.scan=(load.scan or 0)+1
 load.sample,load.full=now,nil
 scan(ent,load)
 if load.previous and load.reclaimed==load.scan then clear(load.previous) end
 -- Split an estimated top load among the distinct supports under it.
 for e,s in pairs(load.items) do
  if s.scan==load.scan and not s.column and s.forceKg<=.01 then above(ent,e,s,load) end
 end
 local who,best,retained=load.standing,load.standing and load.foot.kg or -1,nil
 for e,s in pairs(load.items) do
  if IsValid(e) and s.scan==load.scan then finish(e,s,load)
  elseif IsValid(e) and (s.anchored==load.scan or resting(e,s,now)) then
   -- Player movement can change the support while the prop itself sleeps.
   local rider=load.on[e]
   if rider~=s.rider then
    s.kg=min(MAX_MASS,max(s.contactMass,s.kg-(s.rider or 0))+(rider or 0))
    s.rider=rider
   end
   s.seen,s.scan=now,load.scan
  elseif IsValid(e) and now-s.seen<Life.BURDEN_KEEPS then retained=true
  else load.items[e]=nil load.count=load.count-1 end
  if s==load.omit then s.scan=nil end
  if s.scan==load.scan and load.items[e] then
   local score=s.kg*(e==load.by and 1.2 or 1)
   if score>best then best,who=score,e end
  end
 end
 clear(load.ids) clear(load.on)
 -- Across a short interruption keep the episode, but never keep driving
 -- toward a stale point. A departed member of a stack contributes nothing.
 if not who and retained and load.by and load.items[load.by] then
  load.live=false
  if load.full then load.blocked=true end
  return
 end
 clear(load.regions) clear(load.fixed) clear(load.limbs) clear(load.pinned)
 load.mass,load.compression,load.blocked,load.frozen,load.player=0,0,false,nil,nil
 if load.standing then
  add(load,load.foot)
  -- Even if every support is fixed, no pin becomes a free limb.
  if load.omit.fixed then add(load,load.omit,true) end
  load.standing,load.omit=nil,nil
 end
 for _,s in pairs(load.items) do if s.scan==load.scan then add(load,s) end end
 local scale=load.weight/70
 load.compression=min(1,load.compression/(85*scale))
 for k=1,4 do
  local kg=load.limbs[k] or 0
  if kg>=(k<=2 and 8 or 16)*scale then load.pinned[k]=true end
 end
 load.blocked=load.blocked or load.full==true or load.mass>=20*scale
 if load.mass<Life.BURDEN_LEAST*(load.by and .65 or 1) and not load.blocked then who=nil end
 if who then
  local s=load.items[who] or load.foot
  load.since=load.since or now
  load.new=who~=load.by
  load.onset=not load.pressure and load.compression>=.08
  load.fresh=load.by==nil or load.onset
  load.pressBody=nil
  if load.onset then
   for i=0,2 do
    if (load.regions[i] or 0)>(load.regions[load.pressBody] or 0) then load.pressBody=i end
   end
  end
  load.by,load.kind,load.body,load.live=who,s.kind,s.body,true
  load.localAt=s.localAt
  load.pressure=load.compression>=(load.pressure and .03 or .08)
 elseif load.by then
  load.by,load.kind,load.body,load.since,load.localAt,load.live=nil,nil,nil,nil,nil,nil
  load.pressure,load.onset=nil,nil
  tell(ent,nil)
 end
end
function Life.Burden(ent,recheck)
 if not IsValid(ent) or not ent:IsRagdoll() then return end
 local now,load=CurTime(),loads[ent]
 if not load then
  load={next=0,items={},count=0,ids={},on={},regions={},fixed={},limbs={},pinned={}}
  loads[ent]=load
 end
 -- A player can step onto a body after ordinary maintenance, even in
 -- the same tick. Only the first recovery decision needs a fresh scan.
 if now>=load.next or recheck and load.confirmed~=now or load.by and not IsValid(load.by) then
  load.next,load.confirmed=now+Life.BURDEN_EVERY,recheck and now or nil
  update(ent,load,now)
 end
 if not load.by then return end
 local s=load.items[load.by]
 if load.kind=='player' or load.kind=='npc' then load.at=footOf(load.by,ent,load.body)
 elseif IsValid(s.other) then load.at=place(s.other,s.there)
 else load.at=load.by:LocalToWorld(load.localAt) end
 if load.new or load.onset then load.new,load.onset=nil,nil tell(ent,load) end
 return load
end
function Life.JointLoad(ent,index)
 local l=loads[ent]
 if not (l and l.by and l.live) then return 0 end
 return l.fixed[index] and 1 or min(1,(l.regions[index] or 0)/(LIMB[index] and 12 or 55))
end
function Life.Blocked(ent)
 local load=loads[ent]
 return load and (load.full or load.by~=nil and load.blocked) or false
end
function Life.ForgetBurden(ent)
 if ent==nil then return end
 loads[ent]=nil
 if Life.Pairs then Life.Pairs.Release(ent) end
end
return Life.Burden
