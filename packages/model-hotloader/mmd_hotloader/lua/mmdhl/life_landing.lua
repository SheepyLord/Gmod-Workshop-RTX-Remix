-- Contact speeds are shared with body sound. Only the server groups contacts and
-- asks the current owner of a character for damage (ADR 0757).
local L={}
mmdhl.Landing=L
local abs,min,max,sqrt=math.abs,math.min,math.max,math.sqrt
local function finite(x) return type(x)=='number' and abs(x)<math.huge end
local function good(v) return isvector(v) and finite(v.x) and finite(v.y) and finite(v.z) end
local function centre(phys)
 if not IsValid(phys) then return end
 if phys.GetMassCenter and phys.LocalToWorld then return phys:LocalToWorld(phys:GetMassCenter()) end
 if phys.GetPos then return phys:GetPos() end
end
-- PhysicsCollide gives pre-impact linear and local angular velocities. Asking
-- for the body's velocity afterwards would include the solver's own rebound.
local function point(phys,v,w,pos,origin)
 if not good(v) or w and not good(w) then return end
 if not w or w:LengthSqr()<.01 then return v end
 origin=origin or centre(phys)
 if not good(origin) or not phys.LocalToWorldVector then return end
 return v+phys:LocalToWorldVector(w):Cross(pos-origin)*(math.pi/180)
end
function L.Speed(data)
 local pos,n,other=data.HitPos,data.HitNormal,data.HitEntity
 if not good(n) then return 0,0 end
 local len=n:LengthSqr()
 if not (len>.01 and finite(len)) then return 0,0 end
 -- Some map contacts have a null entity and no support sample. A prop
 -- removed during this step may still supply its pre-impact velocities.
 local valid=IsValid(other)
 -- The engine world itself can fail IsValid.
 local world=valid and other:IsWorld() or not valid and (
    other and game.GetWorld and other==game.GetWorld() or
    (not other or other==NULL) and not data.TheirOldVelocity and not data.TheirOldAngularVelocity)
 -- Older contact providers can omit the point. Preserve local feedback,
 -- but without a reliable orientation they cannot request damage.
 if pos==nil and good(data.OurOldVelocity) and world then
  local v=data.OurOldVelocity
  local vn=abs(v:Dot(n))/sqrt(len)
  if finite(vn) then return vn,sqrt(max(0,v:LengthSqr()-vn*vn)) end
 end
 if not good(pos) then return 0,0 end
 local phys=data.PhysObject
 local origin=centre(phys)
 local ours=point(phys,data.OurOldVelocity,data.OurOldAngularVelocity,pos,origin)
 local theirs=vector_origin
 if not world then
  theirs=point(data.HitObject,data.TheirOldVelocity,data.TheirOldAngularVelocity,pos)
 end
 if not good(ours) or not good(theirs) then return 0,0 end
 -- The collision normal points out of our shape. Orient it from support to
 -- body using the contact geometry, never the direction of travel.
 if not good(origin) or (origin-pos):Dot(n)<=0 then n=-n end
 if abs(len-1)>.00001 then n=n/sqrt(len) end
 local relative=ours-theirs
 local vn=relative:Dot(n)
 local total=relative:LengthSqr()
 if not finite(vn) or not finite(total) then return 0,0 end
 return max(0,-vn),sqrt(max(0,total-vn*vn)),n,ours,theirs
end
if not SERVER then return L end
local M=mmdhl.active
if M then M.Landing=L end
L.GROUP=.045
-- Late callbacks can still belong to the same landing for this long.
local TAIL,LIMB_ALLOWANCE=.24,1.12

local function person(ent)
 local life=mmdhl.life
 return life and life.cast and life.cast[ent]
end
local function actor(ent)
 return M and M.Driven and M.Driven()[ent]
end
-- A person follows the rig across control changes. When Life is off, the
-- active controller alone keeps the episode. Neither an entity index nor a
-- serialized modifier identifies a live episode.
local function flight(st,p)
 local f=st and st.landing
 -- A replacement mind can occupy an existing controller before either
 -- fires its next callback. Only an unowned flight can be adopted.
 if f and p and f.bound and p.landing~=f then f=nil end
 f=f or p and p.landing or {id=0}
 if st then st.landing=f end
 if p then p.landing=f f.bound=true end
 return f
end
local function blocked(st,p,ent)
 if st and (st.dead or st.corpse or st.drag or st.tie or st.held or st.frozen or st.externalPin or st.externalGrip or IsValid(st.stockHolder)
    or st.phase=='rise' or st.phase=='return' or st.phase=='cross') then return true end
 if p and (not st and (p.still or p.frozen) or p.dancing or p.heldBy or IsValid(p.movedBy) or p.m.terminal) then return true end
 return ent.MMDHLManual and next(ent.MMDHLManual)~=nil or ent.IsPlayerHolding and ent:IsPlayerHolding()
end
local function pinned(st,ent)
 if st and st.id and not st.host then return false end -- drive 0 parks the visible rig
 for i=0,ent:GetPhysicsObjectCount()-1 do
  local ph=ent:GetPhysicsObjectNum(i)
  if IsValid(ph) and not ph:IsMotionEnabled() then return true end
 end
 return false
end
local weakValues={__mode='v'}
local throwers=setmetatable({},{__mode='kv'})
function L.Release(st,p,ply)
 if not IsValid(ply) then return end
 p=p or person(st.ent)
 if p and p.landing then L.SettleAccepted(p) end
 local f=flight(st,p)
 f.released=CurTime() throwers[f]=ply
 f.v,f.air,f.pending,f.report,f.left=nil,nil,nil,nil,true
 f.departedAt=nil
end

-- A recoil can briefly lift the pelvis while the limbs finish landing.
-- During that interval require a later whole-body approach fast enough
-- to hurt, including the same allowance used for measured limb speeds.
local function returning(f,now,closing)
 return f.departedAt and now>f.departedAt and closing*LIMB_ALLOWANCE>M.FALL_SPEED
end
function L.Travel(st,p,v,now,pos,grounded)
 if not M or not good(v) or not good(pos) then return end
 local ent=st and st.ent or p.ent
 local fast=v:LengthSqr()>80*80
 if not fast and not (st and st.landing or p and p.landing) then return end
 p=p or person(ent)
 local f=flight(st,p)
 local was=f.v
 -- Eligibility belongs to the sample being tested. This tick's reversal
 -- cannot use the speed of an earlier, already charged descent (ADR 0778).
 local traceable=not f.landed or f.left or f.at and f.at-f.landed>=TAIL
 local dt=now-(f.at or now)
 if f.pos and dt>=0 and dt<.4 and pos:Distance(f.pos)>36+dt*max(v:Length(),was and was:Length() or 0)*1.6 then
  f.invalid=now+.06
 end
 f.at,f.pos=now,pos
 if blocked(st,p,ent) or now<(f.invalid or 0) then f.v,f.air,f.departedAt=nil,nil,nil return end
 if f.normal and f.landed and not f.left and now-f.landed<TAIL then
  local away=v:Dot(f.normal)-(f.support or 0)
  if not grounded and away>90 then f.departedAt=now
  elseif returning(f,now,-away) then f.left=true end
 end
 if fast and not grounded then
  f.air=f.air or now
 else
  f.air=nil
  if grounded then f.supportAt=now end
 end
 f.v=fast and v or nil
 if traceable and was and dt>=0 and dt<.16 and not f.pending and was:LengthSqr()>M.FALL_SPEED^2
    and was:Dot(was-v)>80*was:Length() then return was end
end

local function factor(index,st,other,object,surface)
 local feet=index==14 or index==17
 local brace=feet and st and st.id and not st.carried and (st.upright or 0)>.7 and st.phase=='react'
 local k=index==3 and 1.16 or brace and .76 or feet and .87 or index>=4 and .94 or 1
 if IsValid(other) and not other:IsWorld() and IsValid(object) and object:IsMotionEnabled() then
  local mass=object:GetMass()
  local weight=st and st.bind and st.bind.weight or 55
  if finite(mass) and mass>0 and finite(weight) and weight>0 then
   -- A light support can give way under a falling character.
   k=k*(.35+.65*mass/(mass+weight))
  end
 end
 local name=surface and util.GetSurfacePropName and util.GetSurfacePropName(surface)
 if name then
  if name:find('rubber') or name:find('carpet') or name:find('sand') or name:find('flesh') then k=k*.68
  elseif name:find('wood') or name:find('grass') or name:find('dirt') then k=k*.88 end
 end
 return k
end

-- A Source report and the explicit request can both be observed by Life, a
-- temporary carrier and its NPC. Only the health owner's verdict is final.
local sending
local function sameOwner(row,p)
 return not row.bound or p and row.mind==p.m and row.episode==p.episode
    and (row.body~=p.ent or row.generation==p.generation)
end
function L.Observed(ent,dmg,took,st,p)
 if not (M and M.Kind) or not (p or st or sending) then return end
 local bits=dmg:GetDamageType()
 local kind=M.Kind(bits)
 if kind~='fall' and (kind~='crush' or bit.band(bits,DMG_CRUSH)==0) then return end
 local amount=dmg:GetDamage()
 local accepted=took==true and finite(amount) and amount>0
 local request=sending
 if request and (ent==request.ent or ent==request.owner) then
  if ent==request.owner then request.actual=accepted and amount or 0 end
  return true
 end
 if not st and not (p and p.kind=='ragdoll' and not p.driven and p.rest~='lifeless' and p.m.state~='dead') then return end
 local by=dmg.GetInflictor and dmg:GetInflictor()
 if not IsValid(by) or by==ent or by:IsWorld() then by=nil end
 local f=flight(st,p)
 local now=CurTime()
 -- The NPC and its carrier can report the same damage. Never let a later
 -- carrier acknowledgement replace the actual NPC's verdict.
 if st and IsValid(st.npc) and ent~=st.npc then return end
 -- VPhysics can report many crush hits on a library body, each with its own
 -- preset damage. A ragdoll has no health pool. Use the accepted contact as
 -- authorization for one measured Life injury, never the sum of those hits.
 local automatic=not st and kind=='crush'
 local report=f.report or setmetatable({},weakValues)
 local recent=report.at and now-report.at<L.GROUP+.02 and sameOwner(report,p)
 local matches=f.pending and (not by or by==f.pending.other)
 if not recent or kind=='fall' or report.automatic and (not automatic or matches or report.by==by) then
  report.at,report.by=now,by
  report.actual,report.attacker=accepted and amount or 0,dmg:GetAttacker()
  report.automatic,report.fall=automatic,kind=='fall'
  report.bound,report.mind,report.episode=p~=nil,p and p.m,p and p.episode
  report.body,report.generation=p and p.ent,p and p.generation
  f.report=report
 end
 if automatic and (not by or matches) then return true end
end
local function request(hit,st,ent,owner,amount)
 local by=IsValid(hit.other) and hit.other or (game.GetWorld and game.GetWorld() or NULL)
 local attacker=hit.attacker
 if not IsValid(attacker) then attacker=by end
 local d=DamageInfo()
 d:SetAttacker(attacker) d:SetInflictor(by)
 d:SetDamage(amount) d:SetDamageType(bit.bor(hit.normal.z>.45 and DMG_FALL or DMG_CRUSH,M.DMG.PREVENT_PHYSICS_FORCE))
 d:SetDamagePosition(hit.pos) d:SetDamageForce(vector_origin)
 local previous=sending
 sending=hit hit.ent,hit.owner=ent,owner
 local ok,err
 if st then ok,err=pcall(L.Hit,ent,d) else ok,err=pcall(ent.TakeDamageInfo,ent,d) end
 sending=previous
 if not ok then ErrorNoHalt('[Model Hotloader] landing: '..tostring(err)..'\n') end
 return hit.actual or 0
end
-- A library ragdoll has virtual health. Only an accepted, measured landing
-- adds to its mortal damage. Its passive movement threshold remains separate.
local function harm(life,p,hit,amount,now)
 local m=p.m
 local mortal=life.Number('mortal')
 if mortal<=0 or p.kind~='ragdoll' or p.driven or p.still or p.rest=='lifeless' or m.terminal or m.state=='dead'
    or m.state=='dying' or m.state=='going' and m.plan then return end
 p.lastBone,p.lastBy,p.lastKind=p.ent:TranslatePhysBoneToBone(hit.index),hit.attacker,'fall'
 p.lastAmount,p.lastAt,p.lastShare,p.lastHead,p.lastBlast=amount,now,amount/mortal,false,false
 if life.model.Harm(m,now,amount)>=mortal then life.Kill(p) end
end
local function permitted(attacker,ent)
 return not (IsValid(attacker) and attacker:IsPlayer() and isfunction(ent.CPPICanDamage)) or ent:CPPICanDamage(attacker)~=false
end
local function matches(hit,p,ent)
 if hit.p and (p~=hit.p or not sameOwner(hit,p)) then return false end
 if hit.body~=ent and not hit.p then return false end
 if hit.body==ent and hit.created and ent:GetCreationID()~=hit.created then return false end
 local gen=p and p.generation or hit.generation
 if gen and ent.GetNW2Int and ent:GetNW2Int('MMDHLGeneration',gen)~=gen then return false end
 local asset=ent.MMDHLLocalAsset or ent.GetNW2String and ent:GetNW2String('MMDHLAsset','')
 return not (asset and asset~='' and hit.asset and asset~=hit.asset)
end
local function matched(report,hit,p)
 return report and sameOwner(report,p) and abs(report.at-hit.at)<=L.GROUP+.02
    and (report.fall or not report.by or report.by==hit.other)
end
local function finish(f,hit,settling)
 if f.pending~=hit then return end
 f.pending=nil
 local now=CurTime()
 local st,p=hit.st,hit.p
 local ent=hit.body
 if p and person(p.ent)==p then ent=p.ent end
 if not IsValid(ent) or not matches(hit,p,ent) then return end
 if p and person(ent)~=p then
  if person(ent) or person(p.ent) then return end
  p=nil -- Life was disabled. Only the same active owner may still commit.
 end
 local active=actor(ent)
 if not p and (active~=st or not st or st.landing~=f) then return end
 -- During registration Active may already have installed its controller.
 -- An accepted loose-body injury still belongs to the outgoing Life mind.
 if not settling then st=active end
 if not st and not (p and p.kind=='ragdoll' and p.rest~='lifeless' and not p.driven) then return end
 if (not settling and blocked(st,p,ent)) or pinned(active,ent) then return end
 local owner=st and IsValid(st.npc) and st.npc or ent
 local full=owner~=ent and owner:GetMaxHealth() or st and st.full or 100
 local scale=min(hit.scale,M.Setting('impact',100)/100)
 local amount=M.FallDamage(hit.speed,full,scale)*hit.factor
 local report=f.report
 f.report=nil
 local source=matched(report,hit,p)
 local actual,outcome=0,'safe'
 local health=owner~=ent and owner:Health() or st and st.health or p and (p.m.harm or 0)
 if amount>=1 then
  if source and IsValid(report.attacker) and report.attacker~=ent and not report.attacker:IsWorld() then hit.attacker=report.attacker end
  if not permitted(hit.attacker,ent) or owner~=ent and not permitted(hit.attacker,owner) then outcome='veto'
  elseif source then
   actual=report.actual
   if report.automatic and actual>0 then actual=amount end
   outcome=report.automatic and 'contact' or 'source'
  elseif not settling then actual=request(hit,st,ent,owner,amount) outcome=st and 'active' or 'life' end
  if actual<=0 then outcome='veto' end
 end
 f.outcome,f.amount=outcome,actual
 if settling then report.settled=true end
 f.point,f.part,f.speed,f.support,f.normal=hit.pos,hit.index,hit.speed,hit.support,hit.normal
 -- Keep the public Active hook, but only at a real touchdown. Dispatch
 -- the Life contact through its usual region-aware path below, once.
 if st and M.server and M.server.ask and IsValid(ent) and actor(ent)==st then
  M.server.ask('MMDHLActiveFeeling',ent,IsValid(st.npc) and st.npc or NULL,'land',min(1,.25+.75*hit.speed/420))
 end
 local life=mmdhl.life
 if p and IsValid(ent) and person(ent)==p and matches(hit,p,ent) then
  if actual>0 and not st then harm(life,p,hit,actual,now) end
  if not settling and actual>0 and hit.index==3 and p.m.state=='awake' and not (st and (st.dead or st.corpse))
     and life.HeadFaint then life.HeadFaint(p,now,actual) end
  if not settling and (not source or report.automatic) and life.Impact then life.Impact(ent,ent:GetPhysicsObjectNum(hit.index),hit.speed,hit.other) end
 end
 if life and life.Trace then
  local after=owner~=ent and IsValid(owner) and owner:Health() or st and st.health or p and (p.m.harm or 0)
  life.Trace(ent,'landing','impact',outcome,'episode',f.id,'speed',hit.speed,'normal',hit.normal.z,'support',hit.support,
    'first',hit.first,'part',hit.index,'surface',hit.surface,'gain',hit.factor,'amount',actual,'before',health,'after',after,
    'contacts',hit.count,'origin',hit.origin,'tangent',hit.tangent,'requested',amount,'generation',hit.generation)
 end
 -- A snapshot still needs the original actor's head decision. A takeover
 -- can only make that decision once its new carrier has been registered.
 return actual>0,settling and actual>0 and hit.index==3 and actual or nil
end

-- Close only an already accepted loose-body landing at an ownership or
-- save boundary. A speculative contact retains its ordinary 45 ms window.
-- finish clears the pending entry before any recursive save or death hook.
function L.SettleAccepted(p)
 local f=p.landing
 local hit=f and f.pending
 if not hit or hit.st or hit.p~=p or hit.body~=p.ent or p.kind~='ragdoll' or p.driven or person(p.ent)~=p then return end
 local report=f.report
 if not matched(report,hit,p) or not report.bound or report.body~=p.ent or report.actual<=0 then return end
 return finish(f,hit,true)
end

-- Coalesce only this actor's contacts, and let a measured contact outrank
-- the controller's surface estimate. No damage or rig changes inside physics.
local function queue(st,p,ent,index,speed,tangent,n,pos,other,object,surface,support,origin,incoming)
 local now=CurTime()
 local f=flight(st,p)
 if blocked(st,p,ent) or now<(f.invalid or 0) or now-(p and p.born or st and st.born or 0)<.06 then return false end
 local hit=f.pending
 if hit and not matches(hit,p,ent) then
  hit,f.pending,f.landed,f.report=nil,nil,nil,nil
 end
 if not hit then
  if f.landed and not f.left and now-f.landed<TAIL
     and not (incoming and speed>M.FALL_SPEED and returning(f,now,incoming)) then return true end
  f.landed,f.normal,f.left,f.supportAt=now,n,nil,now
  f.departedAt,f.support=nil,support
  f.id=f.id+1
  hit={st=st,p=p,mind=p and p.m,generation=p and p.generation,body=ent,first=index,at=now,count=0,scale=M.Setting('impact',100)/100}
  hit.bound,hit.episode,hit.created=p~=nil,p and p.episode,ent.GetCreationID and ent:GetCreationID()
  if not p and ent.GetNW2Int then hit.generation=ent:GetNW2Int('MMDHLGeneration',0) end
  hit.asset=p and p.asset or ent.GetNW2String and ent:GetNW2String('MMDHLAsset','')
  local by=ent.GetPhysicsAttacker and ent:GetPhysicsAttacker(5)
  if not IsValid(by) and f.released and now-f.released<5 then by=throwers[f] end
  hit.attacker=by
  f.pending=hit
  timer.Simple(L.GROUP,function() finish(f,hit) end)
 end
 hit.count=hit.count+1
 if origin=='trace' and hit.origin=='contact' then return true end
 local k=factor(index,st,other,object,surface)
 local rank=M.FallDamage(speed,100,1)*k
 if hit.origin~=origin or rank>hit.rank or rank==hit.rank and (speed>hit.speed or speed==hit.speed and index<hit.index) then
  hit.origin,hit.rank,hit.factor,hit.index=origin,rank,k,index
  hit.speed,hit.tangent,hit.normal,hit.pos=speed,tangent,Vector(n),Vector(pos)
  hit.other,hit.surface,hit.support=other,surface,support
 end
 return true
end

local function contact(st,p,ent,data,index)
 local other=data.HitEntity
 local world=not IsValid(other) or other:IsWorld()
 local object=data.HitObject
 local still=world or IsValid(object) and not object:IsMotionEnabled()
 local v=data.OurOldVelocity
 if still and good(v) and v:LengthSqr()<80^2 and (data.Speed or 0)<80 then return true end
 local speed,tangent,n,ours,theirs=L.Speed(data)
 if not n then
  if data.HitNormal or not good(data.TheirOldVelocity) then return true,0 end
  return still -- legacy incoming prop with only a linear velocity
 end
 local support=theirs:Dot(n)
 -- An incoming prop stays on the prop/vehicle path. A moving floor under a
 -- falling character is a support, even when it can move under the load.
 local own=-ours:Dot(n)
 if not still and support>max(0,own)+20 then return false,speed end
 if speed<150 or own<80 then return true,speed end
 local f=st and st.landing or p and p.landing
 local hips=st and st.bodies[0] or ent:GetPhysicsObjectNum(0)
 local bulk=index<=2 and -v:Dot(n)+support or 0
 local root=IsValid(hips) and -hips:GetVelocity():Dot(n)+support or 0
 bulk=max(bulk,root)
 if f and f.v and CurTime()-f.at<.08 then bulk=max(bulk,-f.v:Dot(n)+support) end
 local s=st and st.support
 if s and s.margin~=nil and s.at and CurTime()-s.at<.06 and good(s.velocity) then bulk=max(bulk,-s.velocity:Dot(n)+support) end
 -- A swinging ankle cannot supply a whole body's momentum.
 speed=min(speed,max(0,bulk)*LIMB_ALLOWANCE)
 if speed<150 then return true,speed end
 -- A real collision can precede the next controller sample. The pelvis
 -- itself also has an incoming velocity in its own collision callback.
 local incoming=index==0 and -v:Dot(n)+support or root
 local accepted=queue(st,p,ent,index,speed,tangent,n,data.HitPos,other,object,data.TheirSurfaceProps,support,'contact',incoming)
 return true,speed,accepted
end
function L.Contact(st,data,index)
 return contact(st,person(st.ent),st.ent,data,index)
end
-- A replaced physics body can throw from its equality metamethod. A bad
-- earlier slot must not hide the valid one that reported this contact.
function L.Index(ent,phys)
 if not IsValid(phys) then return end
 for i=0,ent:GetPhysicsObjectCount()-1 do
  local candidate=ent:GetPhysicsObjectNum(i)
  if IsValid(candidate) and candidate==phys then return i end
 end
end
function L.Plain(p,data)
 if not M or not M.Setting or p.kind=='corpse' or p.rest=='lifeless' or p.m.state=='dead' or p.m.terminal then return false end
 local ent=p.ent
 local st=actor(ent)
 if st and (st.dead or st.corpse) then return false end
 if blocked(st,p,ent) then return true end
 -- A retained NPC has lifecycle hooks but no drive collision callback while
 -- Active is off. Life supplies the contact, the NPC still owns its health.
 if st and not st.parked then return st.host or not st.id end
 if not st and (p.kind~='ragdoll' or p.driven) then return false end
 local index=L.Index(ent,data.PhysObject)
 if index==nil then return false end
 local _,_,queued=contact(st,p,ent,data,index)
 return queued
end
-- The sampled controller sometimes stops a body before Source has a callback.
-- Only accept a nearby support along the incoming path.
function L.Surface(st,v,pos,n,other,surface,index)
 if not good(n) or not good(pos) or not good(v) then return end
 local support,phys=vector_origin
 if IsValid(other) and not other:IsWorld() then
  phys=other:GetPhysicsObject()
  if M.Support and M.Support.Velocity then support=M.Support.Velocity(other,phys,pos)
  else support=IsValid(phys) and phys.GetVelocityAtPoint and phys:GetVelocityAtPoint(pos) or other:GetVelocity() end
 end
 if not good(support) then return end
 local relative=v-support
 local speed=-relative:Dot(n)
 if not finite(speed) or speed<=M.FALL_SPEED then return end
 queue(st,person(st.ent),st.ent,index,speed,sqrt(max(0,relative:LengthSqr()-speed^2)),n,pos,other,phys,surface,support:Dot(n),'trace')
end
return L
