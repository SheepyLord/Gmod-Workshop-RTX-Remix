-- Touch is an observation, never a constraint. Each actor can belong to
-- one short encounter and only the initiator can offer an idle hand.
local Life=mmdhl.life
local B=Life.body
local P={of={}}
Life.Pairs=P
local min,max=math.min,math.max
local function driver(ent)
 local a=mmdhl.active
 return a and a.Driven and a.Driven()[ent] or nil
end
local function held(p,st)
 return p.heldBy or p.movedBy or p.frozen or p.posed or p.dancing or p.still or (p.pins or 0)>0
  or st and (st.drag or st.held or st.frozen or st.tie or st.externalPin or st.externalGrip)
  or p.ent.IsPlayerHolding and p.ent:IsPlayerHolding()
end
local function aware(p)
 local m=p.m
 return m.state=='awake' and not (m.manualSleep or m.manualPassive or m.terminal or m.passive
  or m.faint or p.rest=='lifeless' or p.facts and p.facts.swims)
end
local function free(p,st,k)
 local load=Life.burdens[p.ent]
 if load and load.by and load.pinned[k] or k==1 and p.poseL or k==2 and p.poseR then return false end
 if st then
  local a=mmdhl.active
  return not (st.ankle or st.gesture or st.dead or st.fainted or st.gun and st.gun.kept and k==2)
   and (not a.Support or a.Support.Free(st,k))
 end
 if p.driven or (p.grips or 0)~=0 or not p.b then return false end
 for _,layer in ipairs(p.b.layers) do
  if layer.name~='steady' and layer.name~='burden' then
   local side=k==1 and 'L' or 'R'
   if layer.angles['arm'..side] or layer.angles['elbow'..side] or layer.angles['wrist'..side] then return false end
  end
 end
 return true
end
local function valid(p,e,g)
 return IsValid(e) and Life.cast[e]==p and p.ent==e and p.generation==g
  and not (e.IsDormant and e:IsDormant()) and not held(p,driver(e))
end
local function release(h)
 P.of[h.a],P.of[h.b]=nil,nil
 if h.claim then
  local l=h.claim
  -- A new owner might already have repurposed the limb for another task.
  if l.pair==h and l.x==h.x and l.y==h.y and l.z==h.z then l.x,l.k,l.swivel=nil,0,nil end
  if l.pair==h then l.pair=nil end
 end
 if h.layer then h.layer.give=0 end
 if h.token and h.p.m.look and h.p.m.look.said==h.token then
  if IsValid(h.a) and Life.cast[h.a]==h.p then Life.Look(h.a,h.token,nil)
  else h.p.m.look=nil end
 end
end
function P.Release(ent)
 local h=P.of[ent] if h then release(h) end
end

-- Snapshot at most four free arms once per collection. The collision
-- callback can rank points against these measurements without picking an
-- owner, tracing through the map or running a controller in the solver.
local function supported(p,st)
 if st then return st.phase=='floor' or st.phase=='down' or st.support and st.support.grounded end
 return p.facts and p.facts.lying
end
local function measure(arms,p)
 if not aware(p) then return end
 local st=driver(p.ent)
 local ready=supported(p,st)
 local power=(1-.55*(p.m.tired or 0))*(1-.75*(p.m.drowsy or 0))
 for k=1,2 do
  if free(p,st,k) then
   local i=k==1 and 5 or 9
   local arm,fore,hand=p.ent:GetPhysicsObjectNum(i),p.ent:GetPhysicsObjectNum(i+1),p.ent:GetPhysicsObjectNum(i+2)
   if IsValid(arm) and IsValid(fore) and IsValid(hand) and arm:IsMotionEnabled() and fore:IsMotionEnabled() and hand:IsMotionEnabled() then
    local s,c,e=arm:GetPos(),fore:GetPos(),hand:GetPos()
    local len=s:Distance(c)+c:Distance(e)
    if len>3 then arms[#arms+1]={p=p,k=k,s=s,e=e,len=len,power=power,ready=ready} end
   end
  end
 end
end
local function hands(h)
 local arms={}
 measure(arms,h.p) measure(arms,h.q)
 return arms
end
local function reach(arm,at)
 local len=arm.len
 if arm.s:DistToSqr(at)>=(len*1.02)^2 then return end
 local gap=arm.e:Distance(at)/len
 local score=arm.power-gap*.5
 if gap<.84 and score>.12 then return score end
end
-- Keep the best three distinct pairs of touching bones even when a foot
-- or pelvis was reported first. An unsupported arm can become available
-- on a second observation, but a supported arm ranks ahead of it.
local function offer(h,at,pa,pb,now)
 local pts=h.points
 if not pts or now>=h.till or h.retry and now<h.retry then return end
 h.arms=h.arms or hands(h)
 local score=0
 for _,arm in ipairs(h.arms) do
  local value=reach(arm,at)
  if value then score=max(score,value+(arm.ready and 1 or 0)) end
 end
 -- A support can rebuild one physics object without changing the actor.
 -- Retired objects are unsafe even to compare and cannot keep a candidate slot.
 for i=#pts,1,-1 do
  if not IsValid(pts[i].pa) or not IsValid(pts[i].pb) then table.remove(pts,i) end
 end
 local slot
 for i=1,#pts do
  local pt=pts[i]
  if pt.pa==pa and pt.pb==pb then
   if score<=pt.score then return end
   slot=i break
  end
 end
 if not slot then
  if #pts<3 then slot=#pts+1 pts[slot]={}
  elseif score>pts[3].score then slot=3
  else return end
 end
 local pt=pts[slot]
 pt.pa,pt.pb,pt.ap,pt.bp,pt.score=pa,pb,pa:WorldToLocal(at),pb:WorldToLocal(at),score
 while slot>1 and pts[slot-1].score<score do
  pts[slot]=pts[slot-1] slot=slot-1
 end
 pts[slot]=pt
end
function P.Touch(a,b,at,pa,pb,now)
 if not (Life.cast and at and IsValid(pa) and IsValid(pb)) or a==b then return end
 local p,q=Life.cast[a],Life.cast[b]
 if not (p and q) then return end
 local h=P.of[a] or P.of[b]
 if h then
  if not h.points or h.p.generation~=h.ga or h.q.generation~=h.gb then return end
  if h.a==a and h.b==b and h.p==p and h.q==q then offer(h,at,pa,pb,now)
  elseif h.a==b and h.b==a and h.p==q and h.q==p then offer(h,at,pb,pa,now) end
  return
 end
 if not (aware(p) or aware(q)) then return end
 -- A brush while somebody holds either of them is ignored altogether.
 if held(p,driver(a)) or held(q,driver(b)) then return end
 -- Continued contact extends the quiet interval. No chain through a third
 -- actor, no reference to a previous partner on the persistent mind.
 local ready=now>=max(p.braceAfter or 0,q.braceAfter or 0)
 p.braceAfter,q.braceAfter=now+2.5,now+2.5
 if not ready then return end
 h={a=a,b=b,p=p,q=q,ga=p.generation,gb=q.generation,points={},since=now,till=now+.42}
 offer(h,at,pa,pb,now)
 P.of[a],P.of[b]=h,h
end
local function clear(a,b,start,at)
 local tr=util.TraceLine({start=start,endpos=at,filter={a,b},mask=MASK_SOLID})
 return not (tr.StartSolid or tr.AllSolid or tr.Hit or (tr.Fraction or 1)<.99)
end
local function touching(pt)
 if not (IsValid(pt.pa) and IsValid(pt.pb) and pt.pa:IsMotionEnabled() and pt.pb:IsMotionEnabled()) then return end
 local a,b=pt.pa:LocalToWorld(pt.ap),pt.pb:LocalToWorld(pt.bp)
 if a:DistToSqr(b)<=4^2 then return (a+b)*.5 end
end
-- Check the actual pose and obstruction on a controller turn. A rejected
-- first sample gets one chance to settle with a newly observed contact.
local function choose(h,now)
 local arms=hands(h)
 local best,selected,point,where,reachable
 for _,pt in ipairs(h.points) do
  local at=touching(pt)
  if at then
   for _,arm in ipairs(arms) do
    local score=arm.ready and reach(arm,at)
    if score then reachable=true end
    if score and (not best or score>best or score==best and arm.p.ent:EntIndex()<selected.p.ent:EntIndex())
       and clear(h.a,h.b,arm.s,at) and clear(h.a,h.b,arm.e,at) then
     best,selected,point,where=score,arm,pt,at
    end
   end
  end
 end
 h.arms=nil
 if not selected then return false,reachable end
 h.points=nil
 h.pa,h.pb,h.ap,h.bp=point.pa,point.pb,point.ap,point.bp
 if selected.p==h.q then
  h.a,h.b,h.p,h.q,h.ga,h.gb=h.b,h.a,h.q,h.p,h.gb,h.ga
  h.pa,h.pb,h.ap,h.bp=h.pb,h.pa,h.bp,h.ap
 end
 h.hand,h.strength,h.owner=selected.k,min(.5,.25+.25*best),driver(h.a)
 h.till=now+.85
 h.p.braceAfter,h.q.braceAfter=now+2.5,now+2.5
 local p=h.p
 if not (p.posedEyes or p.posedFace or p.m.look and (p.m.look.untill or 0)>h.since) and Life.Look and p.head
    and clear(h.a,h.b,p.head,where) then
  h.token={}
  Life.Look(h.a,h.token,h.b,.48,.55)
 end
 return true
end
local function step(h,now)
 if now>=h.till or not valid(h.p,h.a,h.ga) or not valid(h.q,h.b,h.gb) then return false end
 if not h.hand then
  if not (aware(h.p) or aware(h.q)) then return false end
  if #h.points==0 then return true end
  local chosen,obstructed=choose(h,now)
  if not chosen then
   if h.retry or obstructed then return false end
   h.points,h.retry={},now+.09
   return true
  end
 end
 if not (h.hand and aware(h.p) and driver(h.a)==h.owner and supported(h.p,h.owner)
    and free(h.p,h.owner,h.hand) and touching(h)) then return false end
 local i=h.hand==1 and 5 or 9
 local s,c,e=h.a:GetPhysicsObjectNum(i),h.a:GetPhysicsObjectNum(i+1),h.a:GetPhysicsObjectNum(i+2)
 if not (IsValid(s) and IsValid(c) and IsValid(e) and s:IsMotionEnabled()
    and c:IsMotionEnabled() and e:IsMotionEnabled()) then return false end
 local hand,elbow,shoulder=e:GetPos(),c:GetPos(),s:GetPos()
 local at=h.pb:LocalToWorld(h.bp)
 local reach=shoulder:Distance(elbow)+elbow:Distance(hand)
 if at:DistToSqr(shoulder)>(1.03*reach)^2 or not clear(h.a,h.b,hand,at) then return false end
 -- End at the skin on this side of the point. No reaching into, welding
 -- to or applying a separate impulse to the partner.
 local delta=shoulder-at
 h.target=at+delta*(min(1,1.2/max(.01,delta:Length())))
 return true
end
local nextCheck=0
function P.Tick(now)
 if next(P.of)==nil or now<nextCheck then return end
 nextCheck=now+.05
 for ent,h in pairs(P.of) do
  if ent==h.a and h.checked~=now then
   h.checked=now
   if not step(h,now) then release(h) end
  end
 end
end
function P.Target(ent,now)
 local h=P.of[ent]
 if not h or h.a~=ent or not h.hand then return end
 if now>=h.till or not valid(h.p,h.a,h.ga) or not valid(h.q,h.b,h.gb) or not aware(h.p)
    or not IsValid(h.pa) or not IsValid(h.pb) then release(h) return end
 return h
end

-- Plain Life uses the anatomy solver's own degrees of freedom. Project a
-- small turn towards the new support on its measured angular gradients.
-- One attempt samples the current pose once, with no accumulated error.
local function pose(p,st,k,at,now,give,name)
 local A=mmdhl.anatomy
 local base=B.Angles(A,st)
 if not base or not st.plan.jointOf then return end
 local arm=k==1 and 5 or 9
 local hand=st.bodies[arm+2]:GetPos()
 local to=at-hand
 local angles={}
 for i=arm,arm+1 do
  local j=st.plan.jointOf[i]
  if j then
   local r=hand-st.bodies[i]:GetPos()
   local turn=r:Cross(to)*(math.deg(i==arm and .62 or .38)/max(16,r:LengthSqr()))
   local a,b=st.bodies[j.parent]:GetAngles(),st.bodies[j.child]:GetAngles()
   local grad=A.JointGradients(j,{A.AngleQuat(a.p,a.y,a.r)},{A.AngleQuat(b.p,b.y,b.r)})
   for n,c in ipairs(B.CHANNELS) do
    local dof=c[2]==i and j.byId[c[3]]
    if dof and base[n] then
     local v=grad[dof.index]
     local d=turn.x*v[1]+turn.y*v[2]+turn.z*v[3]
     angles[c[1]]=base[n]+max(-24,min(24,d))
    end
   end
  end
 end
 if not next(angles) then return end
 return B.Play(p.b,now,name,{angles=angles,base=base,lead=true,give=give,rise=.36,hold=.16,fall=.28})
end
local function releaseAttempt(p)
 if p.bout and p.bout.layer then p.bout.layer.give=0 end
 p.bout=nil
end
function P.Plain(p,now,ability)
 local load=Life.burdens[p.ent]
 local h=P.Target(p.ent,now)
 if p.kind~='ragdoll' or p.driven or ability<=0 or not aware(p) or held(p) or not (h or load and load.by and load.live) then
  releaseAttempt(p) return
 end
 local A=mmdhl.anatomy
 local st=A and A.active and A.Tracked and A.Tracked()[p.ent]
 if not st or p.over or Life.Crowded(p) then
  if h then h.tried=true end
  releaseAttempt(p) return
 end
 if h then
  releaseAttempt(p)
  if not h.tried and now<h.till-.34 then
   h.tried=true
   h.layer=pose(p,st,h.hand,h.target,now,h.strength,'steady')
  end
  return
 end
 if not IsValid(load.by) or load.by:IsRagdoll() or P.of[p.ent] then releaseAttempt(p) return end
 local age=now-load.since
 if age<.24 or age>4.4 then return end
 local n=1+math.floor(age/1.6)
 local t=p.bout
 if t and t.since==load.since and t.n>=n or age-1.6*(n-1)>.76 then return end
 t={since=load.since,n=n} p.bout=t
 local give=.72*(1-.26*(n-1))/(1+load.mass/load.weight*.38)
 if load.frozen then give=give*.65 end
 if give*ability<.09 then return end
 for j=1,2 do
  local k=1+(p.m.seed+n+j)%2
  if free(p,nil,k) then
   local arm=k==1 and 5 or 9
   local hand,shoulder=st.bodies[arm+2],st.bodies[arm]
   if IsValid(hand) and IsValid(shoulder) and hand:IsMotionEnabled() and shoulder:IsMotionEnabled() then
    local at=hand:GetPos()
    local target=at+(shoulder:GetPos()-at)*.26+Vector(0,0,1.5)
    if clear(p.ent,p.ent,at,target) then
     t.layer=pose(p,st,k,target,now,give,'burden')
     if t.layer then
      p.m.strain=min(1,p.m.strain+.16*give)
      p.m.effort=min(1,p.m.effort+.12*give)
      return
     end
    end
   end
  end
 end
end
return P
