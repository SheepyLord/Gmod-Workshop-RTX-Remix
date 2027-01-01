-- Contact speeds are shared with body sound. Only the server groups contacts and
-- asks the current owner of a character for damage (ADR 0757).
local L={}
mmdhl.Landing=L
local abs,min,max,sqrt=math.abs,math.min,math.max,math.sqrt
local MIN_SPIN_SQR=.01
-- Explicitly reject NaN before the range check. In a hot LuaJIT trace
-- an unordered comparison can otherwise hide the next valid spin.
local function finite(x) return type(x)=='number' and x==x and abs(x)<math.huge end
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
 if not w or w:LengthSqr()<MIN_SPIN_SQR then return v end
 origin=origin or centre(phys)
 if not good(origin) or not phys.LocalToWorldVector then return end
 return v+phys:LocalToWorldVector(w):Cross(pos-origin)*(math.pi/180)
end
local function mapAlias(data)
 return (not data.HitEntity or data.HitEntity==NULL) and not data.TheirOldVelocity and not data.TheirOldAngularVelocity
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
    other and game.GetWorld and other==game.GetWorld() or mapAlias(data))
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

-- A low centre speed alone says little about the point of contact.
-- Skip geometry only when rotation and support motion cannot contribute.
local function spinning(w)
 return good(w) and w:LengthSqr()>=MIN_SPIN_SQR
end
function L.Quiet(data)
 if (data.Speed or 0)>=80 then return false end
 local v,t=data.OurOldVelocity,data.TheirOldVelocity
 return (not v or good(v) and v:LengthSqr()<80^2)
    and (not t or good(t) and t:LengthSqr()==0)
    and not spinning(data.OurOldAngularVelocity) and not spinning(data.TheirOldAngularVelocity)
end

local function person(ent)
 local life=mmdhl.life
 return life and life.cast and life.cast[ent]
end
local function actor(ent)
 return M and M.Driven and M.Driven()[ent]
end
-- A callback can queue removal while IsValid still succeeds this tick.
local function available(ent)
 return IsValid(ent) and not (ent.IsMarkedForDeletion and ent:IsMarkedForDeletion())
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
 if not available(ply) or not available(st and st.ent or p and p.ent) then return false end
 p=p or person(st.ent)
 if p and p.landing and p.landing.settling or st and st.landing and st.landing.settling then return false end
 local rest=mmdhl.life and mmdhl.life.rest
 if p and not p.driven and (p.landing and p.landing.pending or rest and rest.PendingDamage and rest.PendingDamage(p)) then
  local ent,mind,gen,serial,f=p.ent,p.m,p.generation,p.gripSerial,p.landing
  local active=actor(ent)
  if rest and rest.ResolveDamage then rest.ResolveDamage(p,CurTime()) else L.SettleAccepted(p) end
  -- Resolving damage can faint the same actor or replace the binding.
  -- Only the original body and grip may carry this release forward.
  if not available(ply) or not available(ent) or person(ent)~=p or p.ent~=ent or p.m~=mind or p.generation~=gen
     or p.driven or actor(ent)~=active or p.gripSerial~=serial or f and p.landing~=f
     or rest and rest.Bound and not rest.Bound(p) then return false end
 end
 local f=flight(st,p)
 f.released=CurTime() throwers[f]=ply
 f.v,f.air,f.pending,f.report,f.left=nil,nil,nil,nil,true
 f.departedAt=nil
 return true
end

-- A recoil can briefly lift the pelvis while the limbs finish landing.
-- During that interval require a later whole-body approach fast enough
-- to hurt, including the same allowance used for measured limb speeds.
local function returning(f,now,closing)
 return f.departedAt and now>f.departedAt and closing*LIMB_ALLOWANCE>M.FALL_SPEED
end
local function rearm(f)
 if f.left then return end
 f.left=true
 -- A proven return can precede the first timer. Seal the previous
 -- evidence without making a damage request inside a physics callback.
 local hit=f.pending
 if hit then
  hit.closed=true
  if not hit.split then hit.report,f.report=f.report,nil
  elseif f.report and not hit.deferred then f.report.pendingReturn=nil end
 end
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
  elseif returning(f,now,-away) then rearm(f) end
 end
 if fast and not grounded then
  f.air=f.air or now
 else
  f.air=nil
  if grounded then f.supportAt=now end
 end
 f.v=fast and v or nil
 if traceable and was and dt>=0 and dt<.16 and (not f.pending or f.pending.closed) and was:LengthSqr()>M.FALL_SPEED^2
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
 if not row.bound then return true end
 if not p or row.mind~=p.m or row.body==p.ent and row.generation~=p.generation then return false end
 -- An early head decision can itself change the episode. No other
 -- manual or automatic choice inherits this unfinished landing.
 return row.episode==p.episode or row.headDone and p.cause=='head' and p.m.faint
    and p.episode==(row.episode or 0)+1
end
local function matched(report,hit,p,sample)
 return report and sameOwner(report,p) and abs(report.at-hit.at)<=L.GROUP+.02
    and (report.fall or not report.by or report.by==(sample or hit).other)
end
-- Compare only reports known to belong to one landing. Keep the approval
-- and attacker together. A refusal of a new winner still takes precedence.
local function combine(previous,report,stronger)
 if not previous or not report or previous==report then return report end
 if previous.responded then report.responded=true end
 if previous.pendingReturn then report.pendingReturn=previous.pendingReturn end
 if previous.fall and report.fall and previous.actual>0 and
    (report.actual>0 and report.actual<=previous.actual or report.actual<=0 and not stronger) then
  report.settled=true
  return previous
 end
 return report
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
 local hit=f.pending
 if hit and hit.closed then hit=nil end
 -- The first matching verdict can arrive while the body is still rising.
 -- Only a subsequent report needs separating until a new approach is
 -- confirmed. Life's queued reaction follows the newly observed report.
 local separated=hit and not hit.awaitingWinner and f.departedAt and now>f.departedAt
    and (hit.split or (not hit.waiting or hit.waiting<=f.departedAt) and matched(f.report,hit,hit.p))
 if separated and not hit.split then hit.split,hit.report,f.report=true,f.report,nil end
 local report=f.report
 local recent=report and now-report.at<L.GROUP+.02 and sameOwner(report,p)
 local matches=hit and (not by or by==hit.other)
 -- After ranking closes, the winning contact can still receive its first
 -- verdict before a late timer runs. An earlier limb's approval or refusal
 -- cannot stand in for the new winner's post-damage callback.
 if hit and not separated and now-hit.at>=L.GROUP
    and (now-hit.at>L.GROUP+.02 or not hit.awaitingWinner and matched(report,hit,p)) then
  return automatic and (not by or matches)
 end
 if not recent or kind=='fall' or report.automatic and (not automatic or matches or report.by==by) then
  -- Life can still hold a previous report for its zero-timer response.
  -- A new approval may change the injury after feedback already ran.
  local upgrade=hit and not separated and not st and kind=='fall' and accepted and amount>(hit.paid or 0)
  local previous=hit and not st and kind=='fall' and report and report.fall
     and report.bound and not report.receiver and matched(report,hit,p) and report
  if not recent or previous or upgrade and report.settled or not hit and report.responded then
   report=setmetatable({},weakValues)
  end
  report.at,report.by=now,by
  report.actual,report.attacker=accepted and amount or 0,dmg:GetAttacker()
  report.automatic,report.fall,report.receiver=automatic,kind=='fall',st
  report.bound,report.mind,report.episode=p~=nil,p and p.m,p and p.episode
  report.body,report.generation=p and p.ent,p and p.generation
  if previous then
   -- A veto may precede its limb. Only its measured rank can tell us
   -- whether it rejected a new winner or just an incidental contact.
   -- A second refusal leaves the strongest approved report where it is.
   local kept=hit.beforeVeto
   if separated or accepted or hit.waiting or hit.awaitingWinner then hit.beforeVeto=nil
   elseif not (kept and kept.actual>previous.actual) then hit.beforeVeto=previous end
   report=combine(previous,report,hit.awaitingWinner or not hit.waiting)
  end
  -- The pelvis has left the support, but a new approach has not yet
  -- been measured. Hold a possible duplicate response until it has.
  if separated and report.fall and hit.report and
     (hit.report.responded or hit.report.settled and report.actual<=(hit.paid or 0)) then
   report.pendingReturn=hit
  end
  f.report=report
  if hit and not separated and (report.fall or matches) then
   -- A second report can precede another limb in the same physics step.
   hit.ahead=not hit.waiting and now or nil
   hit.waiting,hit.confirmed,hit.awaitingWinner=nil,nil,nil
   if upgrade then hit.settled=nil end
  end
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
local function harm(life,p,hit,index,amount,now)
 local m=p.m
 local mortal=life.Number('mortal')
 if mortal<=0 or p.kind~='ragdoll' or p.driven or p.still or p.rest=='lifeless' or m.terminal or m.state=='dead'
    or m.state=='dying' or m.state=='going' and m.plan then return end
 p.lastBone,p.lastBy,p.lastKind=p.ent:TranslatePhysBoneToBone(index),hit.attacker,'fall'
 p.lastAmount,p.lastAt,p.lastShare,p.lastHead,p.lastBlast=amount,now,amount/mortal,false,false
 -- Revalue just this group's earlier contribution at the current time.
 -- Other injuries retain their own decay, as if no copy had intervened.
 local prior=hit.paidAt and hit.paid*math.exp(-max(0,now-hit.paidAt)/life.model.HARM_FADES) or 0
 hit.paid,hit.paidAt=amount,now
 if life.model.Harm(m,now,max(0,amount-prior))>=mortal then life.Kill(p) end
end
local function permitted(attacker,ent)
 return not isfunction(ent.CPPICanDamage) or ent:CPPICanDamage(attacker)~=false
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
local function verdict(f,hit,settling)
 -- A copy between the verdict and second contact can include only the
 -- first measured injury. The next callback may yet prove a return.
 -- Keep a provisional report past the ranking deadline available for a
 -- genuine return. It cannot replace the completed group's own verdict.
 if hit.closed or hit.split and (settling or f.report and f.report.at-hit.at>=L.GROUP) then return hit.report end
 -- Without a confirmed second approach, a late verdict still belongs to
 -- this landing. An automatic joint report cannot replace an explicit fall.
 if hit.report and hit.report.fall and not (f.report and f.report.fall) then return hit.report end
 return combine(hit.report,f.report,true)
end
local function decide(f,hit,settling,report)
 -- The original timer is the only deadline. An identical observation
 -- after a snapshot cannot spend health, start a cue or roll again.
 local sample=settling and hit.confirmed or hit
 local prior=hit.paid or 0
 -- A provisional report that never became a new approach can still
 -- increase the amount on the original landing at its deadline.
 if sample.settled and not (hit.split and not hit.closed and not settling and report~=hit.report
    and report and report.fall and report.actual>prior) then return end
 local now=CurTime()
 local st,p=hit.st,hit.p
 local ent=hit.body
 if p and person(p.ent)==p then ent=p.ent end
 if not available(ent) or not matches(hit,p,ent) then return end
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
 if hit.early and (st~=hit.receiver or st and (not p or not p.driven or st.npc)) then return end
 if (not settling and blocked(st,p,ent)) or pinned(active,ent) then return end
 local owner=st and IsValid(st.npc) and st.npc or ent
 if owner~=ent and not available(owner) then return end
 local full=owner~=ent and owner:GetMaxHealth() or st and st.full or 100
 local scale=min(hit.scale,M.Setting('impact',100)/100)
 local amount=M.FallDamage(sample.speed,full,scale)*sample.factor
 local source=matched(report,hit,p,sample)
 if source and report.receiver and report.receiver~=st then return end
 local credit=prior*full/100
 local due=max(0,amount-credit)
 local actual,outcome=0,'safe'
 local accepted=0
 local health=owner~=ent and owner:Health() or st and st.health or p and (p.m.harm or 0)
 if amount>=1 then
  if source and IsValid(report.attacker) and report.attacker~=ent and not report.attacker:IsWorld() then hit.attacker=report.attacker end
  local allowed=true
  if IsValid(hit.attacker) and hit.attacker:IsPlayer() then
   local driven,count,approved=p and p.driven,hit.count,report and report.actual
   allowed=permitted(hit.attacker,ent) and (owner==ent or available(ent) and actor(ent)==active
      and active.npc==owner and available(owner) and permitted(hit.attacker,owner))
   -- The provider can change who owns this body while deciding. Neither
   -- the request nor its head response belongs to the replacement.
   local currentOwner=active and IsValid(active.npc) and active.npc or ent
   if not available(ent) or actor(ent)~=active or currentOwner~=owner or owner~=ent and not available(owner)
      or not matches(hit,hit.p,ent)
      or p and (person(ent)~=p or p.ent~=ent or p.driven~=driven or p.landing~=f) then
    if settling then
     hit.early,hit.settled,report.settled=true,true,true
     sample.settled=true
    end
    return
   end
   -- New evidence is still pending for the original group timer.
   if settling and (hit.count~=count or verdict(f,hit,true)~=report or report.actual~=approved) then return end
  end
  if not allowed then outcome='veto'
  elseif source and report.actual<=0 then outcome='veto'
  elseif source and not (hit.early and st and report.automatic) then
   -- An explicit Source fall already governs this landing. A later
   -- automatic crush authorizes the measured total on the loose body.
   accepted=report.automatic and amount or report.actual
   actual=st and report.receiver==st and accepted or max(0,accepted-prior)
   outcome=report.automatic and 'contact' or 'source'
  elseif not settling and due>0 then
   -- A new controller must approve its own part of a stronger impact.
   -- Convert the loose health already paid to this owner's health scale.
   actual=request(hit,st,ent,owner,due)
   accepted=actual
   outcome=st and 'active' or 'life'
  end
  if accepted<=0 then outcome='veto' end
 end
 local head=accepted>0 and sample.index==3 and not hit.headDone
 if settling then
  -- Early credit survives a new winner. Only the current winner is
  -- settled, and a real return closes the group to further contacts.
  hit.early,sample.settled=true,true
  report.settled=true
  if head then hit.headDone,report.headDone=true,true end
 end
 if f.id==hit.id then
  f.outcome,f.amount=outcome,credit+actual
  f.point,f.part,f.speed,f.support,f.normal=sample.pos,sample.index,sample.speed,sample.support,sample.normal
 end
 -- Keep the public Active hook, but only at a real touchdown. Dispatch
 -- the Life contact through its usual region-aware path below, once.
 if st and (not hit.early or actual>0) and M.server and M.server.ask and available(ent) and actor(ent)==st then
  M.server.ask('MMDHLActiveFeeling',ent,IsValid(st.npc) and st.npc or NULL,'land',min(1,.25+.75*hit.speed/420))
 end
 local life=mmdhl.life
 if p and available(ent) and person(ent)==p and matches(hit,p,ent) then
  if actual>0 and not st then harm(life,p,hit,sample.index,prior+actual,now) end
  if not settling and head and p.m.state=='awake' and not (st and (st.dead or st.corpse))
     and life.HeadFaint then life.HeadFaint(p,now,accepted) end
  if not settling and (not hit.early or actual>0) and (not source or report.automatic) and life.Impact then
   life.Impact(ent,ent:GetPhysicsObjectNum(hit.index),hit.speed,hit.other)
  end
 end
 if life and life.Trace then
  local after=owner~=ent and IsValid(owner) and owner:Health() or st and st.health or p and (p.m.harm or 0)
  life.Trace(ent,'landing','impact',outcome,'episode',hit.id,'speed',sample.speed,'normal',sample.normal.z,'support',sample.support,
    'first',hit.first,'part',sample.index,'surface',sample.surface,'gain',sample.factor,'amount',actual,'before',health,'after',after,
    'contacts',hit.count,'origin',sample.origin,'tangent',sample.tangent,'requested',due,'generation',hit.generation)
 end
 -- A snapshot still needs the original actor's head decision. A takeover
 -- can only make that decision once its new carrier has been registered.
 return actual>0,settling and head and accepted or nil
end

local function finish(f,hit,settling)
 -- Only a measured return can put two timers on the same actor. Unlink
 -- this group alone. Release or a replaced binding retires the whole list.
 local current,newer=f.pending
 while current and current~=hit do newer,current=current,current.previous end
 if not current then return end
 local report,last=verdict(f,hit,settling),f.report
 if not settling then
  if newer then newer.previous=hit.previous else f.pending=hit.previous end
  if not hit.closed then f.report=nil end
 end
 local paid,head=decide(f,hit,settling,report)
 -- The return was confirmed after Life's damage tick. Its response can
 -- now run outside physics on the first timer, after the prior injury.
 if not settling and hit.deferred and not hit.closed then
  -- No return came. What it added belongs to the landing that a copy had
  -- settled without a word: its first response (ADR 0792), unless a lighter
  -- report of the same landing has given it meanwhile.
  local rest=mmdhl.life and mmdhl.life.rest
  if paid and not (report and report.responded or last and last.responded) and rest and rest.ReturnResponse then rest.ReturnResponse(hit,true) end
  hit.deferred=nil
 elseif not settling and hit.closed and hit.deferred then
  local nextReport=newer and newer.closed and newer.report or f.report
  if nextReport and nextReport.pendingReturn==hit then
   nextReport.pendingReturn=nil
   local rest=mmdhl.life and mmdhl.life.rest
   if nextReport.actual>0 and not nextReport.settled and not nextReport.responded
      and rest and rest.ReturnResponse and rest.ReturnResponse(hit) then nextReport.responded=true end
  end
  hit.deferred=nil
 end
 return paid,head
end

-- An early copy or takeover can record only the accepted injury so far.
-- A stronger physical contact may still arrive before the original timer.
local function settleAccepted(f,hit,p)
 local paid,heads
 if hit.previous then paid,heads=settleAccepted(f,hit.previous,p) end
 local report=verdict(f,hit,true)
 local sample=hit.confirmed or hit
 if not sample.settled and not hit.st and not hit.receiver and hit.p==p and hit.body==p.ent and matched(report,hit,p,sample)
    and report.bound and report.body==p.ent and report.actual>0 then
  local applied,amount=finish(f,hit,true)
  paid=paid or applied
  if amount then
   heads=heads or {}
   heads[#heads+1]=amount
  end
 end
 return paid,heads
end
function L.SettleAccepted(p)
 local f=p.landing
 if f and f.pending and not f.settling and p.kind=='ragdoll' and not p.driven and person(p.ent)==p then
  -- A permission callback may ask the duplicator to snapshot this actor
  -- before the first decision is complete. Leave other actors independent.
  f.settling=true
  local ok,paid,heads=pcall(settleAccepted,f,f.pending,p)
  f.settling=nil
  if not ok then error(paid,0) end
  return paid,heads
 end
end

-- The new controller can drive an already planted foot back into its
-- support. Remember each contact, including those that lost the ranking.
-- Only a change of controller filters repeats. A copy leaves motion alone.
local function repeated(hit,st,index,other)
 if hit.st then return false end
 local key=other or NULL
 local parts=hit.loose
 local mask=bit.lshift(1,index)
 if st then return hit.early and parts and bit.band(parts[key] or 0,mask)~=0 end
 if not parts then parts={} hit.loose=parts end
 parts[key]=bit.bor(parts[key] or 0,mask)
end

-- Coalesce only this actor's contacts, and let a measured contact outrank
-- the controller's surface estimate. No damage or rig changes inside physics.
local function queue(st,p,ent,index,speed,tangent,n,pos,other,object,surface,support,origin,incoming)
 local now=CurTime()
 local f=flight(st,p)
 if blocked(st,p,ent) or now<(f.invalid or 0) or now-(p and p.born or st and st.born or 0)<.06 then return false end
 if incoming and speed>M.FALL_SPEED and returning(f,now,incoming) then rearm(f) end
 local hit=f.pending
 if hit and not matches(hit,p,ent) then
  if not hit.early then f.landed=nil end
  hit,f.pending,f.report=nil,nil,nil
 end
 if not hit or hit.closed then
  if f.landed and not f.left and now-f.landed<TAIL then return true end
  f.landed,f.normal,f.left,f.supportAt=now,n,nil,now
  f.departedAt,f.support=nil,support
  f.id=f.id+1
  hit={previous=hit,id=f.id,st=st,p=p,mind=p and p.m,generation=p and p.generation,
       body=ent,first=index,at=now,count=0,scale=M.Setting('impact',100)/100}
  hit.bound,hit.episode,hit.created=p~=nil,p and p.episode,ent.GetCreationID and ent:GetCreationID()
  if not p and ent.GetNW2Int then hit.generation=ent:GetNW2Int('MMDHLGeneration',0) end
  hit.asset=p and p.asset or ent.GetNW2String and ent:GetNW2String('MMDHLAsset','')
  local by=ent.GetPhysicsAttacker and ent:GetPhysicsAttacker(5)
  if not IsValid(by) and f.released and now-f.released<5 then by=throwers[f] end
  hit.attacker=by
  f.pending=hit
  timer.Simple(L.GROUP,function() finish(f,hit) end)
 elseif now-hit.at>=L.GROUP then return true end
 hit.count=hit.count+1
 if origin=='trace' and hit.origin=='contact' then return true end
 if origin=='contact' and repeated(hit,st,index,other) then return true end
 -- This contact did not prove a return. If a post-recoil verdict came
 -- first, it belongs to this same group. Otherwise leave the limb waiting
 -- for its report so a refusal cannot be mistaken for a different flight.
 local k=factor(index,st,other,object,surface)
 local rank=M.FallDamage(speed,100,1)*k
 local stronger=hit.origin~=origin or rank>hit.rank
 local ahead=hit.split or hit.ahead==now or hit.beforeVeto
 if ahead then
  f.report=combine(hit.report or hit.beforeVeto,verdict(f,hit,false),stronger)
  if hit.split then
   if f.report then
    f.report.pendingReturn=nil
    if f.report.fall and f.report.actual>(hit.paid or 0) then hit.settled=nil end
   end
   -- What was held back is this landing's own now. It waits for the deadline
   -- where a copy had settled the landing without a word, and else is over.
   if not f.report or f.report.responded then hit.deferred=nil end
  end
  hit.beforeVeto=nil
  hit.split,hit.report,hit.waiting,hit.confirmed,hit.ahead=nil,nil,nil,nil,nil
  hit.awaitingWinner=nil
 elseif hit.origin or not f.report then hit.waiting=now end
 if stronger or rank==hit.rank and (speed>hit.speed or speed==hit.speed and index<hit.index) then
  -- A copy can fall between the stronger limb and its verdict. Keep the
  -- prior measurement available for early settlement only. The ordinary
  -- deadline still considers every eligible contact in the group.
  if not st and hit.origin and not ahead and not hit.confirmed and matched(f.report,hit,p) and f.report.actual>0 then
   hit.confirmed={index=hit.index,speed=hit.speed,factor=hit.factor,other=hit.other,normal=hit.normal,
      pos=hit.pos,support=hit.support,surface=hit.surface,origin=hit.origin,tangent=hit.tangent,settled=hit.settled}
  end
  if hit.origin and not ahead and stronger then hit.awaitingWinner=true end
  hit.settled,hit.receiver=nil,st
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
 if still and L.Quiet(data) then return true end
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
 if mapAlias(data) and game.GetWorld then other=game.GetWorld() end
 if speed<150 then
  -- Keep the local sound and contact speed. Avoid a second generic
  -- touchdown only on the same face of the same measured support.
  local hit=f and f.pending
  if hit and not hit.closed and hit.origin=='contact' and hit.other==other and hit.normal:Dot(n)>.99
     and matches(hit,p,ent) then
   local dt=CurTime()-hit.at
   if dt>=0 and dt<L.GROUP and abs((data.HitPos-hit.pos):Dot(hit.normal)-hit.support*dt)<2 then
    return true,speed,true
   end
  end
  return true,speed
 end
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
