-- The server and the two physical controllers read the same actor record.
-- All times are simulation seconds. Normalized quantities do not depend on
-- a listener, the camera, an effect renderer or any of their settings.
mmdhl=mmdhl or {}
mmdhl.life=mmdhl.life or {}
local K=mmdhl.life.model
local D=mmdhl.life.drown or {} mmdhl.life.drown=D
local min,max,exp=math.min,math.max,math.exp
local rand,clamp=K.Rand,K.Clamp
local function chance(m,p) return rand(m)<p end
local function unit(x) return clamp(x,0,1) end
D.FIGHTS=.45
D.RECOVERS,D.CLEAR=7,.22
D.ENDURANCE,D.BREAK,D.REST,D.RETRY=88,1.5,36,.20

-- Store the last demand on the actor and account for each interval only
-- once. Controllers can change between two observations, even in one tick.
function D.Work(q,now,work,rest)
 local dt=max(0,now-(q.at or now))
 local remaining=q.reserve or 1
 if (q.work or 0)>0 then
  remaining=max(0,remaining-dt*q.work/D.ENDURANCE)
 elseif q.restAt and rest then
  remaining=min(1,remaining+max(0,now-max(q.at,q.restAt+D.BREAK))/D.REST)
 end
 if remaining<=0 then q.empty=true elseif remaining>=D.RETRY then q.empty=nil end
 q.at,q.reserve=now,remaining
 q.restAt=rest and (q.restAt or now) or nil
 q.work=rest and 0 or clamp(work,0,2)
 return remaining
end
function D.Willing(m)
 return (m.state=='awake' or m.state=='under') and not (m.faint or m.manualSleep or m.manualPassive or
  m.terminal or m.passive or m.water and m.water.gone)
end
-- Strength, then coordination. Keep the old duration argument for callers
-- estimating a fresh swim. The running controllers always have a reserve.
function D.Power(m,seconds,deep,stage,wave)
 local q=m.swim
 if not D.Willing(m) or q and q.empty then return 0,0 end
 local remaining=q and q.reserve or (deep and deep<D.KNEELS and 1 or unit(1-seconds/D.ENDURANCE))
 local grip=math.sqrt(remaining)*min(1,remaining*18)
 local drive=stage=='struggle' and .75+.5*(wave or 0) or stage=='hold' and .95 or .8
 return drive*grip*(.55+.45*m.vigour),grip
end
-- An unsupported swimmer cannot rest merely by breaking the surface or
-- changing controllers. A grip interrupts propulsion, and gives no credit.
function D.Exert(m,now,working,supported,steering,lifting,righting)
 local q=m.swim
 if not q then
  if not working then return end
  q={} m.swim=q
 end
 local demand=working and (.8+(steering and .16 or 0)+(lifting and .18 or 0)+(righting and .12 or 0)
  +.2*(m.effort or 0)+.15*(m.tired or 0)+.15*(1-m.vigour)) or 0
 local rest=supported and not (m.lungs and m.lungs.covered) and not (m.water and m.water.gone)
 D.Work(q,now,demand,rest)
end

-- v is mechanically displaceable gas, separate from breathable reserve
-- m.air and from retained water. A dry, relaxed rib cage passively rebounds
-- even on a dead body. That cannot restore m.air or create an inhale.
function D.Lungs(m,now)
 local age=m.state=='dead' and max(0,now-(m.stateAt or now)) or nil
 local t=age and unit((age-160)/40) or 0
 local resting=age and (.8-.4*t*t*(3-2*t)) or 1
 local l=m.lungs
 if not l then
  l={v=m.water and m.water.gone and 0 or resting,full=resting,at=now,compression=0,water=0}
  m.lungs=l
 end
 local dt=max(0,now-(l.at or now))
 local cap=resting*(1-.62*(l.compression or 0))
 l.water=clamp(l.water or 0,0,cap)
 local full=max(0,cap-l.water)
 local left=min(full,l.v)
 if not l.covered and dt>0 and not (m.water and m.water.gone and not m.water.coughs) then
  local spent=(l.full or 0)>0 and unit(1-l.v/l.full) or 1
  -- A load coming off is not an immediate refill. The previous volume
  -- only scales down with age. Increased capacity needs time to fill.
  left=full-(full-min(left,full*(1-spent)))*exp(-dt/(K.AIR_BACK or 3))
 end
 l.v,l.full,l.at=clamp(left,0,full),full,now
 return l.v
end
function D.Cover(m,now,wet)
 D.Lungs(m,now)
 local l=m.lungs
 if wet then
  l.covered,l.dry=true,nil
  if m.puff then K.Drop(m,m.puff) m.puff=nil end
 elseif l.covered then
  l.dry=l.dry or now
  if now-l.dry>=D.CLEAR then l.covered,l.dry=false,nil end
 end
 return l
end
-- Resolve sustained pressure separately from K.Pressed, the single
-- discrete onset of a physical contact. Pressure cannot pulse every turn.
function D.Chest(m,now,dt,wet,pressure)
 local l=D.Cover(m,now,wet)
 local target=unit(pressure or 0)
 local old=l.compression or 0
 local delta=(target-old)*(1-exp(-dt/(target>old and .20 or .55)))
 l.compression=math.abs(target-old)<.001 and target or unit(old+delta)
 D.Lungs(m,now)
 return l
end
function D.Pressed(m,now,kind,part,s,contact)
 local trunk=part=='chest' or part=='belly'
 local share=kind=='hit' and (trunk and .35+.35*s or part=='head' and .1 or 0) or
  kind=='press' and (trunk or part==nil) and .5 or
  kind=='land' and (trunk and .25+.3*s or part==nil and .2+.25*s or 0) or 0
 local was=D.Lungs(m,now)
 if share<=0 or contact~=nil and contact==m.lungs.contact then return 0,was end
 m.lungs.contact=contact
 local air=was*unit(share)
 m.lungs.v=was-air
 return air,was
end
local function bubble(m,now,kind,s,volume)
 local l=m.lungs
 local released=min(l.v,volume)
 if released<=.001 then return end
 l.v=l.v-released
 K.Do(m,now,{bubbles=kind,s=s*min(1,released/volume),tag='water'})
end
function D.Hold(m,seconds)
 return max(3,seconds*(1-.35*m.effort)*(1.05-.3*m.timid+.15*m.tough)*(.45+.55*m.vigour)*rand(m,.88,1.12))
end
function D.Stage(m)
 local w=m.water if not w then return nil end
 if m.state=='dead' then return 'gone' end
 if w.gone then return w.coughs and 'back' or 'out' end
 if m.state~='under' or not D.Willing(m) then return nil end
 return w.air<D.FIGHTS and 'struggle' or 'hold',w.force or 0
end
local function begins(m,now,f)
 local w={since=now,air=m.air or 1,hold=D.Hold(m,f.hold or 15)}
 m.water=w
 w.limp=not D.Willing(m) or m.vigour<.14
 K.Drop(m,'air') K.Drop(m,'back') K.Drop(m,'rescue')
 if w.limp then
  if m.state~='out' and m.state~='asleep' then K.SetState(m,now,'out') K.Drop(m) K.LookAway(m,now,0) end
  w.first=now+rand(m,.3,.9)
 else
  K.SetState(m,now,'under') K.Drop(m) m.drowsy,m.lies=0,0
  w.first=now+rand(m,.1,.4)
 end
 w.next=now+rand(m,2.5,5)
 return w
end
local function interrupted(m,w)
 if w.coughs or w.pumps then K.Drop(m,'back') end
 w.coughs,w.wakes,w.comes,w.pumps,w.nextCough,w.assisted=nil,nil,nil,nil,nil,nil
 w.second,w.breath,w.pumpAt=nil,nil,nil
end
-- A fully frozen picture suspends exposure. Advance the last observation
-- and the accumulated rescue deadline together so unfreezing costs no gap.
function D.Pause(m,now)
 local w=m.water
 if w then
  if w.gone then w.gone=min(now,w.gone+max(0,now-(w.at or now))) end
  w.at,w.dry=now,nil
  interrupted(m,w)
 end
 if m.lungs then m.lungs.at,m.lungs.dry=now,nil end
 if m.swim then D.Work(m.swim,now,0,false) end
 m.lungAt=now
end
local function lost(m,now,w,f)
 if not w.gone then
  w.gone=now m.held=0 m.vigour=min(m.vigour,.2) m.cold=max(m.cold,.6)
  if not m.manualSleep then m.outTill=1e12 end
  if m.state~='out' and not m.manualSleep then K.SetState(m,now,'out') end
  K.Drop(m) K.LookAway(m,now,0)
  local act=w.limp and {s=.5,tag='water'} or {ev='gulp',s=.8,v='gulp',pose='sinks',give=.5,tag='water'}
  if m.lungs.v>.001 then act.bubbles='last' m.lungs.v=0 end
  if act.bubbles or act.ev then K.Do(m,now,act) end
 end
 local back=f.back or 30
 if back<=0 or now-w.gone<back or w.attempted then return end
 if f.linked then
  -- A temporary body has no authority to kill its NPC. The server
  -- requests ordinary drowning damage once and honors a veto.
  w.fatal=true
 else
  K.SetState(m,now,'dead') K.Drop(m) m.plan=nil m.awake,m.held=0,0
 end
end
local function under(m,now,dt,f,w,l)
 w.dry=nil interrupted(m,w)
 if w.gone then
  w.air=max(0,w.air-dt/max(w.hold*.5,1)) m.air=w.air
  l.water=min(1,l.water+.09*dt)
  lost(m,now,w,f)
  return
 end
 w.limp=not D.Willing(m) or m.vigour<.14
 if not w.limp and m.state=='awake' then
  -- Explicit Wake can release a sleep or faint in the middle of the
  -- existing exposure. Keep its clock and suppress a queued dry yawn.
  K.SetState(m,now,'under') K.Drop(m,'idle')
 end
 if w.first and now>=w.first then
  bubble(m,now,w.limp and 'string' or 'few',.4,w.limp and .08 or .03)
  w.first=nil
 end
 local seconds=w.hold*(w.limp and .5 or 1)/(1+.35*l.compression+.12*m.effort)
 local left=w.air*seconds
 w.air=max(0,w.air-dt/seconds) m.air=w.air
 if w.air<D.FIGHTS then
  local starved=min(left,D.FIGHTS*seconds)-max(0,left-dt)
  l.water=min(1,l.water+.05*max(0,starved)+.09*max(0,dt-left))
 end
 if w.air<=0 then
  local at=now-max(0,dt-left)
  lost(m,at,w,f)
  if now>at then lost(m,now,w,f) end
  return
 end
 if w.limp then m.held=0 return end
 m.held=unit(.14+.86*(1-w.air)^1.25)
 m.fear=max(m.fear,(.2+.5*(1-w.air))*(.5+.6*m.timid)) m.effort=min(1,m.effort+dt*.05)
 if w.air>=D.FIGHTS then
  if now>=w.next then w.next=now+rand(m,2.8,5.5) bubble(m,now,'few',.3,.03) end
  w.force=0
 else
  if not w.wave or now>=w.wave then
   local need=1-w.air/D.FIGHTS
   w.from=now w.lasts=rand(m,.9,1.7) w.wave=now+w.lasts+rand(m,.5,1.2)*(1-.5*need) w.most=.55+.45*need
   w.waves=(w.waves or 0)+1
   if w.waves==1 or chance(m,.5) then bubble(m,now,'burst',.5+.5*need,.075) end
   if not (m.swim and m.swim.empty) then K.Do(m,now+rand(m,0,.2),{ev='effort',s=.4+.4*need,tag='water'}) end
  end
  local t=(now-w.from)/w.lasts
  w.force=t<1 and w.most*math.sin(math.pi*unit(t))^.6 or .12
  m.strain=max(m.strain,.35+.5*w.force)
 end
end
local function breathe(m,now,dt,l,rest)
 if l.covered or m.state=='dead' or m.terminal or m.state=='going' then return end
 local gain=(1-.8*l.compression)*(rest and 1.25 or .8)
 l.water=max(0,l.water-dt*gain*.13)
 m.air=min(1,(m.air or 1)+dt*gain*(1-.6*l.water)/D.RECOVERS)
 if m.water then m.water.air=m.air end
end
local function cough(m,w,l,now,s)
 w.coughAt,w.coughSize=now,s
 local spit=min(.12*s,l.water)
 l.water=l.water-spit
 K.Do(m,now,{ev='cough',s=s,v='cough',vs=.4+.5*s,pose='cough',spit=spit/.12,tag='back'})
end
local function free(m,now,dt,f,w,l)
 w.dry=w.dry or now
 if l.covered then return end
 m.held=0
 if not w.gone then
  local need=1-w.air
  m.air,m.airAt=w.air,now m.water=nil m.underFor=0
  K.Drop(m,'water')
  if m.state=='under' and D.Willing(m) then
   K.SetState(m,now,'awake') m.nextIdle=now+8
   local act=K.Happen(m,now,'air',clamp(.2+.95*need,.2,1))
   if act then act.tag='air' K.Do(m,now,act) end
   m.effort=max(m.effort,.35+.6*need) m.cold=max(m.cold,.35+.4*need)
   if need>.25 then
    K.Do(m,now+rand(m,1.5,2.4),{pose='wipe',s=.6,left=chance(m,.5),tag='air'})
    K.Do(m,now+rand(m,2.6,3.6),{finds='round',seconds=1.6,tag='air'})
   end
  end
  return
 end
 -- A clear mouth arrests further exposure. Actual breathing and recovery
 -- after a gulp require support, including when somebody uses the chest.
 w.gone=min(now,w.gone+dt)
 if f.held or f.lifted and not f.supported or f.blocked or f.supported==false or (f.supportSpeed or f.speed or 0)>140 then
  interrupted(m,w)
  return
 end
 if not w.comes then w.comes=now+rand(m,1.2,3.2) end
 if now<w.comes then return end
 -- Only one recovery can be in flight. Emit the next action when due,
 -- so a renewed immersion, grab or change of owner cannot replay a fit.
 if not w.coughs then
  w.coughs=now w.nextCough=now+rand(m,.8,1.4)
  cough(m,w,l,now,1)
 elseif w.nextCough and now>=w.nextCough then
  if not w.second then
   w.second=true cough(m,w,l,now,.8)
   w.nextCough=now+rand(m,.9,1.4)
  elseif not w.breath then
   w.breath=true K.Do(m,now,{ev='air',s=.55,v='rattle',instead='air',vs=.6,tag='back'})
   w.nextCough=now+rand(m,1.2,2)
  else
   cough(m,w,l,now,.45)
   w.nextCough=nil w.wakes=now+(w.assisted and rand(m,.4,1) or rand(m,1.2,4))
  end
 end
 breathe(m,now,dt,l,true)
 if w.wakes and now>=w.wakes and m.air>=.45 and l.water<.25 then
  m.water=nil m.airAt=now m.outTill=0 m.underFor=0
  m.vigour=max(.25,min(m.vigour,.35)) m.tired=max(m.tired,.65) m.effort=max(m.effort,.7) m.cold=max(m.cold,.9)
  if m.manualSleep then K.SetState(m,now,'asleep') m.awake=0 return end
  local act=K.Happen(m,now,'wake',.8,{by=f.who})
  if act then act.tag='rescue' K.Do(m,now,act) end
  if not D.Willing(m) then return end
  local left=chance(m,.5)
  K.Do(m,now+rand(m,.5,.9),{pose='raise',turn=true,s=.85,left=left,slow=1.1,ev='effort',tag='rescue'})
  K.Do(m,now+rand(m,2.3,2.9),{ev='cough',s=.55,v='cough',vs=.45,pose='cough',spit=0,tag='rescue'})
  K.Do(m,now+rand(m,3.8,4.6),{pose='wipe',s=.6,left=not left,tag='rescue'})
  K.Do(m,now+rand(m,5.2,6),{pose='raise',turn=true,s=.6,left=not left,slow=1.2,finds='round',seconds=1.6,tag='rescue'})
 end
end
-- The lift of somebody who strokes, as an upward speed change a second, 0 to D.STRONGEST times gravity g. s: her record while she swims
-- ({carries=, phase=}); low: how far her mouth is under where she wants it (units, above it: negative); up: how fast she rises.
-- What she weighs in the water depends on the settings and on what is on her: s.carries learns it, so that she stays up there.
D.STRONGEST=2.1
function D.Lift(s,low,up,g,dt,now)
 local most=D.STRONGEST*g
 s.carries=clamp((s.carries or .4*g)+clamp(low,-7,10)*dt*.22*g,0,1.7*g)
 local want=clamp(low*5,-22,75)
 -- (In strokes: three in two seconds, with a third less between them.)
 -- (s.sits: she stays where she is and holds her face out, quietly.)
 return clamp(s.carries+(want-up)*9,0,most)*(s.sits and .84 or .84+.16*math.sin(now*9.4+(s.phase or 0)))
end
D.KNEELS=44
-- Her way to the shore, as a speed change a second along it: along, how fast she goes there already. She swims, and where her knees
-- touch the ground she crawls, one arm after the other, which takes more; how much more the ground says, and s.pulls learns it.
function D.Ashore(s,along,deep,now,dt)
 if not (deep and deep<D.KNEELS) then s.pulls=nil return clamp((34-along)*2,0,70) end
 s.pulls=clamp((s.pulls or 260)+(22-along)*(dt or .015)*34,120,1500)
 return clamp(s.pulls+(22-along)*9,0,1500)*(.65+.35*math.sin(now*4.6+(s.phase or 0)))
end
-- She is ashore: the water is a hand deep where her chest is, and her face is out of it.
function D.Landed(deep,stage) return deep~=nil and deep<5 and stage==nil end
-- K.Step calls this before time-limited states. An exposure gap uses the
-- actual simulation clock, independent of the mood integrator's dt cap.
function D.Step(m,now,dt,f)
 if dt<=0 then return end
 local w=m.water
 if w and w.at then dt=max(0,now-w.at)
 elseif m.lungAt then dt=min(dt,max(0,now-m.lungAt)) end
 if dt<=0 then return end
 m.lungAt=now
 local wet=f.mouth==true
 if w and (not w.hold or w.air==nil) then
  -- A previously started unconscious episode can carry just the gulp
  -- time. Keep that deadline and do not manufacture a recovered breath.
  w.hold=w.hold or f.hold or 15
  w.air=w.air or (w.gone and 0 or m.air or 1)
  w.next=w.next or now+3
 end
 -- A quiet actor may have spent seconds between the last dry sample and
 -- this first wet one. Only a known continuing exposure spans that gap.
 if wet and not w then dt=min(dt,.12) end
 local l=D.Chest(m,now,dt,wet,f.compression)
 if not f.swimDriven then
  local s=m.swim
  local works=f.treads and D.Willing(m) and not (f.held or f.pinned or f.blocked)
  D.Exert(m,now,works,f.supported and not (f.held or f.pinned or f.blocked),s and s.steer,wet,false)
 end
 if m.state=='dead' or m.state=='dying' or m.state=='going' or m.manualPassive or m.terminal then return end
 if wet and f.drown~=false then
  if not w then w=begins(m,now,f) end
  under(m,now,dt,f,w,l)
 elseif w and not wet then free(m,now,dt,f,w,l)
 elseif not wet then breathe(m,now,dt,l,f.supported)
 elseif w then interrupted(m,w) w.dry=nil end
 if m.water then m.water.at=now end
 D.Lungs(m,now)
end
function K.HAPPEN.pump(m,now,s,o)
 local w,l=m.water,m.lungs
 if not (w and w.gone and w.dry and l and not l.covered and (m.state=='out' or m.manualSleep))
  or m.terminal or m.manualPassive or w.coughs or now<(w.pumpAt or 0) then return nil end
 local f=m.f or K.NOTHING
 if f.held or f.lifted and not f.supported or f.blocked or f.supported==false or f.mouth then return nil end
 w.pumps=now>(w.pumpAt or 0)+2 and 1 or (w.pumps or 0)+1
 w.pumpAt=now+.25
 if w.pumps>=3 then w.assisted=true w.comes=min(w.comes or 1e12,now+.35) end
 local spit=w.pumps>=2 and min(l.water,.018) or 0
 l.water=l.water-spit
 return {ev='press',s=.9,v='press',vs=.7,pose='pumped',spit=spit/.12,tag='back'}
end

-- A save or duplicate carries values and elapsed time. No queued act,
-- controller handle, entity pointer or old absolute timestamp crosses over.
function D.Save(m,now)
 local q,l,w=m.swim,m.lungs,m.water
 if not (q or l or w) then return nil end
 return {reserve=q and q.reserve,empty=q and q.empty,air=m.air,v=l and l.v,water=l and l.water,
  compression=l and l.compression,covered=l and l.covered,hold=w and w.hold,
  gone=w and w.gone and clamp(now-w.gone,0,86400),attempted=w and w.attempted}
end
function D.Restore(m,s,now)
 if type(s)~='table' then return end
 K.Drop(m,'water') K.Drop(m,'back') K.Drop(m,'air') K.Drop(m,'rescue')
 m.water=nil
 local function num(x,lo,hi)
  if type(x)=='number' and x>=lo and x<=hi then return x end
 end
 local reserve=num(s.reserve,0,1)
 if reserve then m.swim={at=now,reserve=reserve,empty=reserve==0 or s.empty==true and reserve<D.RETRY} end
 m.air=num(s.air,0,1) or 1
 local l={at=now,compression=num(s.compression,0,1) or 0,covered=s.covered==true,
  -- (A save without a volume had no lungs of its own yet: full, as a fresh chest is, but for somebody who drowned.)
  v=num(s.v,0,1) or (s.gone and 0 or 1),water=num(s.water,0,1) or 0,full=1}
 m.lungs=l
 D.Lungs(m,now)
 local hold=num(s.hold,3,120)
 if not hold or m.terminal or m.passive or m.state=='dying' or m.state=='dead' then return end
 local gone=num(s.gone,0,86400)
 local w={since=now,at=now,hold=hold,air=m.air,next=now+3,limp=not D.Willing(m)}
 if gone and m.air<1 then
  w.gone,w.attempted=now-gone,s.attempted==true
  if not m.manualSleep then K.SetState(m,now,'out') m.outTill=1e12 end
 elseif D.Willing(m) and l.covered then K.SetState(m,now,'under') end
 m.water=w
end
return D
