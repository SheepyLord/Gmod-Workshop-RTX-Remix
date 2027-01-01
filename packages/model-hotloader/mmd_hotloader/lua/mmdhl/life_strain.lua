-- A living ragdoll feels sustained passive resistance. One observation per
-- Life turn, never an extra motor, impact, damage decision or sound (ADR 0755).
local Life=mmdhl.life
local K=Life.model
local S={} Life.strain=S
local exp,min,max=math.exp,math.min,math.max
local function unit(v) return min(1,max(0,v)) end
local function toward(x,target,dt,tau)
 local v=target+(x-target)*exp(-dt/tau)
 return v>.0005 and v or 0
end

-- One history per joint. Local load can deepen an existing resistance,
-- but a load, frozen body or beam alone has no score. Each new direction
-- needs its own uninterrupted onset. The earlier ache may still be fading.
local function advance(site,r,now,dt,load,lasts,motion,window)
 local raw=r.score*(1+.62*load)
 -- Time in a commanded excursion does not count toward a subsequent
 -- obstruction. Keep the measured score and let an existing ache fade.
 if raw<.51 or load>0 or dt>3.5 then motion=nil end
 if site.motion~=motion then site.motion,site.began=motion,motion and now or nil end
 site.skipped=motion and now-site.began<window and motion or nil
 local s=site.skipped and 0 or raw
 local changed=r.axis~=site.axis or r.angle*(site.angle or 0)<0
 if changed or dt>3.5 then site.start,site.hard=nil,nil end
 local held=s>=.68 or site.start and s>=.51
 local hard=held and (s>=1.38 or site.hard and s>=1.16)
 if held then
  site.start=site.start or now
  site.axis,site.angle=r.axis,r.angle
  site.hard=hard and (site.hard or now) or nil
 else site.start,site.hard=nil,nil end
 local u=unit((s-.51)/1.05)
 local severe=unit((s-1.16)/1.16)
 local age=site.start and now-site.start or 0
 local extreme=site.hard and now-site.hard or 0
 -- Crossing an onset half way through the sample interval only earns the
 -- portion after the crossing. Long gaps never manufacture a fresh response.
 local up=age-(.88-.64*u)
 local painUp=extreme-(.38-.22*severe)
 if up>0 then site.d=toward(site.d,.10+.48*u,min(dt,up),1.6-1.15*u)
 else site.d=toward(site.d,0,dt,1.7*lasts) end
 if painUp>0 then site.p=toward(site.p,.06+.77*severe,min(dt,painUp),.84-.59*severe)
 else site.p=toward(site.p,0,dt,1.05*lasts) end
 site.painOn=painUp>0
 site.duration,site.load,site.score=min(age,60),load,raw
 return max(site.p,site.d)
end

-- The two ends of a coupled element belong to one chain. Count only the
-- strongest joint in a chain, then at most a small part of a second chain.
local function chain(child)
 return child<5 and 1 or child<9 and 2 or child<12 and 3 or child<15 and 4 or 5
end
-- The active engine can request a brief excursion the passive springs
-- would resist. Recognize the actual clip or motor, never infer a motion
-- from being upright, a low pelvis speed or the controller's presence.
local function controller(p)
 local a=mmdhl.active
 if not (a and a.Driven and (p.driven or p.ent.MMDHLActive)) then return end
 local st=a.Driven()[p.ent]
 if not st or not st.id or st.held or st.drag or st.externalGrip or st.externalPin or st.frozen or
    st.blockedAt or st.lifeRest or p.still or p.posed or p.heldBy or p.movedBy or
    st.host and (p.pins or 0)>0 then return end
 return st
end
local function excursion(st,i,now)
 if not st then return end
 if st.phase=='rise' and st.clip and now-(st.phaseAt or now)<min(st.riseFor or 6,6) then
  return 'rise',6
 end
 if st.phase~='react' or not st.onFeet or not st.sync then return end
 if i==3 and st.idleLook or i<3 and st.idleTorso then return 'look',1.8 end
 local k=i>=5 and i<=7 and 1 or i>=9 and i<=11 and 2
 local hand=k and st.over and st.reading and st.reading.limbs[k]
 if hand and hand.brow and hand.x and hand.k>.02 then return 'brow',2.6 end
end
local function collect(ctx,pose,now,lasts,st)
 local sample,sites,groups=ctx.sample,ctx.sites,ctx.groups
 local dt=now-(pose.at or now)
 local best,second,nearest,peak,other=nil,nil,nil,0,0
 local closest
 for i=1,5 do groups[i]=nil end
 for n,r in ipairs(sample) do
  local i=r.child
  if r.score>0 and (not closest or r.score>closest.score) then closest=r end
  local site=sites[i]
  if not r.enabled then sites[i]=nil
  elseif r.score>=.3 or site then
   local load=r.score>=.3 and Life.JointLoad and Life.JointLoad(ctx.ent,i) or 0
   if not site then site={p=0,d=0} sites[i]=site end
   local motion,window=excursion(st,i,now)
   local weight=advance(site,r,now,dt,unit(load),lasts,motion,window)
   site.weight,site.index=weight,n
   if weight>0 then
    local group=chain(i)
    local prev=groups[group]
    if not prev or weight>prev.weight then groups[group]=site end
   elseif site.start and (not nearest or nearest.score<site.score) then nearest=site end
  end
 end
 for i=1,5 do
  local site=groups[i]
  if site then
   if site.weight>peak then second,other,best,peak=best,peak,site,site.weight
   elseif site.weight>other then second,other=site,site.weight end
  end
 end
 best=best or nearest
 pose.at=now
 pose.discomfort=best and best.d or 0
 pose.pain=best and best.p or 0
 if second then
  pose.discomfort=pose.discomfort+.20*second.d*(1-pose.discomfort)
  pose.pain=pose.pain+.15*second.p*(1-pose.pain)
 end
 if best then
  local r=sample[best.index]
  pose.child,pose.name,pose.side=r.child,r.name,r.side
  pose.duration,pose.load=best.duration,best.load
  pose.recovering=not best.start or not best.hard and pose.pain>.03
  closest=r
 else
  pose.child,pose.name,pose.side=nil,nil,nil
  pose.duration,pose.load,pose.recovering=0,0,false
 end
 -- Keep the accepted sample independent of the next physics callback,
 -- including for a comfortable joint close to the edge of its range.
 local r=closest
 pose.measured,pose.source=r and r.child,sample.source
 if r then
  pose.axis,pose.angle,pose.lo,pose.hi=r.axis,r.angle,r.lo,r.hi
  pose.moment,pose.slope=r.moment,r.slope
  pose.flex,pose.flexLo,pose.flexHi=r.flex,r.flexLo,r.flexHi
 end
 -- The label describes this joint. The combined pain and recovery
 -- signals above still govern the response. Both display to two decimals.
 local observed=r and sites[r.child]
 if not best then pose.reason=observed and observed.skipped or 'comfortable'
 elseif not best.start or not best.hard and best.p>.03 then pose.reason='recovering'
 elseif best.hard then pose.reason=best.painOn and best.p>=.005 and 'overstrain' or 'onset'
 else pose.reason=best.d>=.005 and 'awkward' or 'onset' end
end

local function unavailable(p)
 local m,A=p.m,mmdhl.anatomy
 if not Life.active or p.rest=='lifeless' then return 'life_off' end
 if not A or not A.active or not A.PoseSample then return 'anatomy_off' end
 if m.terminal or m.state=='dead' then return 'terminal' end
 if m.manualPassive or m.passive then return 'passive' end
 if m.manualSleep or m.state=='asleep' then return 'asleep' end
 if m.state~='awake' then return m.state end
 if p.dancing then return 'dance' end
 if not IsValid(p.ent) or not p.ent:IsRagdoll() then return 'no_body' end
end
local function letLookGo(m,now)
 if m.look and m.look.kind=='posture' then K.LookAway(m,now,0) end
end
function S.Clear(p,now,reason)
 local m=p.m
 letLookGo(m,now)
 if m.posture then
  if m.posture.pain>0 and m.pain==m.posture.pain then m.pain=m.injuryPain or 0 end
  if m.posture.discomfort>0 and m.discomfort==m.posture.discomfort then m.discomfort=m.ache or 0 end
 end
 m.posture,p.jointRead,p.jointReason=nil,nil,reason
end
-- An explicit switch-off can otherwise leave a distant, sleeping actor
-- advertising the last pain sample for the whole far interval.
function S.Off()
 if not Life.cast then return end
 local now=CurTime()
 for _,p in pairs(Life.cast) do
  if p.jointRead then S.Clear(p,now,'anatomy_off') p.nextAt,p.nextStep=0,0 end
 end
end
function S.Check(p,now)
 if not (p.jointRead or p.m.posture) then return end
 local reason=unavailable(p)
 if reason then S.Clear(p,now,reason) end
end

-- A change of controller on this carrier retains exposure. A new carrier,
-- actor, rig or anatomy session cannot inherit a cached observation.
function S.Update(p,now)
 local m,A,ent=p.m,mmdhl.anatomy,p.ent
 local reason=unavailable(p)
 if reason then
  if p.jointRead or m.posture then S.Clear(p,now,reason) end
  return
 end
 local ctx,pose=p.jointRead,m.posture
 if not ctx or not pose or ctx.ent~=ent or ctx.generation~=p.generation or ctx.revision~=A.revision or now<(pose.at or now) then
  letLookGo(m,now)
  ctx={ent=ent,generation=p.generation,revision=A.revision,sample={},sites={},groups={}}
  pose={pain=0,discomfort=0}
  p.jointRead,m.posture=ctx,pose
 end
 if pose.at==now then return end
 local editing=p.posed or p.still or p.heldBy or p.movedBy or (p.pins or 0)>0
 local sample,why=A.PoseSample(ent,now,ctx.sample,editing,p.touchedAt)
 if not sample then S.Clear(p,now,why) return end
 if ctx.rig and sample.rig~=ctx.rig then
  letLookGo(m,now)
  ctx.sites,ctx.cued,pose.at={},nil,nil
 end
 ctx.rig=sample.rig
 local lasts=min(3,max(.25,(Life.Number('lasting') or 100)/100))
 collect(ctx,pose,now,lasts,controller(p))
 p.jointReason=nil
 if p.still or p.posedEyes or p.posedFace or pose.recovering or not pose.child or
    ctx.cued~=pose.child or ctx.driven~=p.driven then letLookGo(m,now) end
 ctx.driven=p.driven
 if p.still then
  -- K.Step is deliberately suspended for a tool pose. Its independent
  -- injury and fatigue clocks remain untouched.
  ctx.cued=pose.child
  m.pain=max(m.injuryPain or 0,pose.pain)
  m.discomfort=max(m.ache or 0,pose.discomfort)
 end
 if max(pose.pain,pose.discomfort)<.03 then ctx.cued=nil end
end

-- Call after the mind has had its turn. A self-look uses the existing bone
-- message. Life.Neck ignores it. Suppressed and stale cues are never queued.
function S.Finish(p,now)
 local m,ctx,pose=p.m,p.jointRead,p.m.posture
 if not ctx or not pose then return end
 local reason=unavailable(p)
 if reason then S.Clear(p,now,reason) return end
 if not p.still then mmdhl.anatomy.Observe(p.ent,ctx.sample,p.nextStep) end
 if pose.recovering or not pose.child or ctx.cued==pose.child or max(pose.pain,pose.discomfort)<.13 then return end
 ctx.cued=pose.child
 local f,l=p.facts or {},m.look
 if pose.child<5 or p.still or p.posed or p.posedEyes or p.posedFace or f.under or f.swims or
    (f.threat or 0)>.05 or (m.fear or 0)>.35 or now<(ctx.again or 0) or
    l and now<l.untill and (l.strong or l.said or (l.interest or 0)>.5) or
    Life.Number('gaze')==0 or Life.Number('feeling')==0 then return end
 local bone=p.ent:LookupBone('ValveBiped.Bip01_'..mmdhl.anatomy.BODIES[pose.child])
 if not bone or bone<0 then return end
 ctx.again=now+4
 K.LookAt(m,now,.8+.6*pose.discomfort,{bone=bone,kind='posture',interest=.29+.14*pose.pain})
end

-- A physics pose keeps every motion channel. Only a free face may show
-- the posture itself. A statue or a Face Poser capture remains untouched.
function S.PosedFace(p)
 local s=p.m.posture
 return s and p.still and not p.posedFace and not (p.said and p.said.kind=='posed') and (p.posed or p.frozen) and
  max(s.pain,s.discomfort)>.04 and Life.Number('feeling')>0 and
  not p.ent:GetNWBool('IsStatue',false) and not p.ent:GetNW2Bool('MMDHLFaceHeld',false)
end
function S.PosedMoods(p)
 local out,s=p.moods,p.m.posture
 for i=1,#K.MOODS do out[K.MOODS[i]]=0 end
 out.awake,out.pain,out.strain=1,s.pain,.75*s.discomfort
 return out
end

-- Read the most recent turn only. Opening the menu cannot cause a sample,
-- an onset, a new random decision or an extra wire update.
function Life.StrainReport(ent)
 local p=Life.Person(ent)
 if not p then return 'reason=no_actor' end
 local reason=unavailable(p)
 local s=p.m.posture
 if reason or not s then return 'reason='..(reason or p.jointReason or 'waiting') end
 if not s.measured then return 'reason=comfortable discomfort=0 pain=0' end
 local A=mmdhl.anatomy
 local side=A.SIDE[s.measured]
 local mode=p.posedFace and 'face_held' or Life.Number('feeling')==0 and 'expression_off' or p.still and 'posed' or s.source
 local coupled=s.flex and s.axis~='flex' and string.format(' flex=%.1f[%.1f..%.1f]',s.flex,s.flexLo,s.flexHi) or ''
 return string.format('%s.%s.%s %.1fdeg [%.1f..%.1f] M=%.2fNm K=%.2fNm/deg load=%.2f t=%.2fs discomfort=%.2f pain=%.2f reason=%s mode=%s',
  side>0 and 'L' or side<0 and 'R' or 'C',A.JOINTS[s.measured].name,s.axis,s.angle,s.lo,s.hi,s.moment,s.slope,s.load,s.duration,
  s.discomfort,s.pain,s.reason,mode..coupled):sub(1,220)
end
return S
