-- Local support for a driven or slot-limited downed body (ADR 0754).
-- A load has no motor of its own. Hand and foot targets go through the
-- existing balanced limb solver, which leaves the response to Source.
local M=mmdhl.active if not (M and SERVER) then return end
local K,U,V=M.server,M.Muscles,M.Moves
local R={} M.Burden=R
local min,max,sqrt,sin,cos=math.min,math.max,math.sqrt,math.sin,math.cos
local RAD=math.pi/180

-- Ordinary nearby hostile ankle grabs and strikes still use the player's
-- push setting. Never use a shove to remove someone standing on a body.
function M.Shove(ply,dir,strength,off)
 strength=min(max(tonumber(strength) or 0,0),1)*K.setting('push',100)/100
 if strength<=0 or IsValid(off) or not (IsValid(ply) and ply:IsPlayer() and ply:Alive())
    or ply:InVehicle() or ply:GetMoveType()~=MOVETYPE_WALK then return false end
 local ground=ply.GetGroundEntity and ply:GetGroundEntity()
 if IsValid(ground) and ground:IsRagdoll() then return false end
 local x,y=dir.x,dir.y local l=sqrt(x*x+y*y)
 if l<.01 then return false end
 x,y=x/l,y/l
 local yaw=ply:EyeAngles().y*RAD
 local ahead,right=x*cos(yaw)+y*sin(yaw),x*sin(yaw)-y*cos(yaw)
 ply:ViewPunch(Angle((1.1+2.2*ahead)*strength,.8*right*strength,-(4.2*right+.6)*strength))
 ply:SetVelocity(Vector(x*120*strength,y*120*strength,0))
 return true
end
function R.Load(st,now,recheck)
 local life=mmdhl.life
 if st.dead or st.kind=='corpse' or not (life and life.Burden) then return end
 local load=life.Burden(st.ent,recheck)
 if load and load.by~=st.npc and load.by~=(st.gun and st.gun.ent) then return load end
end
function R.Pinned(st,k)
 local life=mmdhl.life local load=life and life.burdens and life.burdens[st.ent]
 return load and load.by and load.pinned[k] or false
end
function R.Contact(st,data,index,world,other,theirs)
 if world or not (IsValid(other) and other:IsRagdoll()) then return end
 local life=mmdhl.life
 if life and life.Pairs then life.Pairs.Touch(st.ent,other,data.HitPos,st.bodies[index],theirs,CurTime()) end
end
function R.Paired(st)
 local life=mmdhl.life
 local h=life and life.Pairs and life.Pairs.of[st.ent]
 return h and h.owner==st and h.hand~=nil or false
end
local function reset(l)
 l.x,l.k,l.swivel,l.flat,l.soft,l.flex,l.pair=nil,0,nil,nil,nil,nil,nil
end
-- Called only in place of an idle hand by the current arm controller.
function R.Brace(st,now,o,joints,k,dt)
 if k>2 or not R.Paired(st) then return false end
 local pair=mmdhl.life.Pairs
 local h=pair.Target(st.ent,now)
 if not h or h.hand~=k then return false end
 if st.held or st.drag or R.Pinned(st,k) or M.Support and not M.Support.Free(st,k) then
  pair.Release(st.ent) return false
 end
 local limb,l=V.LIMBS[k],o.limbs[k]
 local s,at=o.p[limb.a],h.target
 local reach=joints[limb.a].len+joints[limb.b].len
 if (at.x-s[1])^2+(at.y-s[2])^2+(at.z-s[3])^2>reach^2 then pair.Release(st.ent) return false end
 if l.pair~=h then reset(l) end
 local kx,ky,kz=U.Way(o,joints,2,-.2,limb.side*.85,-.35)
 local strength=h.strength*min(1,(h.till-now)*4)
 U.Aim(o,k,at.x,at.y,at.z,kx,ky,kz,strength,5,dt,.16)
 l.pair=h
 if o.kind=='lie' then o.anchored=nil end
 h.claim,h.x,h.y,h.z=l,l.x,l.y,l.z
 return true
end
function R.Tick(now)
 local life=mmdhl.life
 if life and life.Pairs then life.Pairs.Tick(now) end
end
function R.Together(st)
 local life=mmdhl.life
 if life and life.ForgetBurden and not (life.cast and life.cast[st.ent]) then life.ForgetBurden(st.ent)
 elseif life and life.Pairs then life.Pairs.Release(st.ent) end
end

local function fires(st,o,joints,who,now,dt,power)
 local G=M.Guns
 local gun=st.gun local spec=gun and gun.kept and IsValid(gun.ent) and G.FIRE[gun.class] or nil
 if not spec or K.setting('aim',1)<=0 or not IsValid(who) then return false end
 for i=8,11 do if not st.bodies[i]:IsMotionEnabled() then return false end end
 local s=o.p[9] local len=joints[9].len+joints[10].len
 local c=who:WorldSpaceCenter()
 local x,y,z=c.x-s[1],c.y-s[2],c.z-s[3] local d=max(sqrt(x*x+y*y+z*z),1)
 local kx,ky,kz=U.Way(o,joints,2,-.2,-.8,-.2)
 U.Aim(o,2,s[1]+x/d*len*.9,s[2]+y/d*len*.9,s[3]+z/d*len*.9,kx,ky,kz,power,6,dt,0)
 if K.setting('aim',1)>=2 then G.Shoot(st,gun,spec,who,now) end
 return true
end
local function willing(st)
 local life=mmdhl.life local p=life and life.cast and life.cast[st.ent] local m=p and p.m
 if st.held or st.drag or st.dead or st.fainted or st.tie or st.frozen or st.externalGrip or st.externalPin
    or p and (p.heldBy or p.still or p.posed or p.frozen)
    or m and (m.state~='awake' or m.manualSleep or m.manualPassive or m.terminal or m.passive) then return 0 end
 return m and (1-.6*(m.tired or 0))*(1-.7*(m.drowsy or 0)) or 1
end
-- Choose a small movement from the actual pose once per attempt. A hand
-- can slide clear of the torso. A heel can draw in, without lifting the hips.
local function adjust(st,o,joints,k,g,power,dt)
 local limb,l=V.LIMBS[k],o.limbs[k]
 local s,e=o.p[limb.a],o.p[limb.e]
 local len=joints[limb.a].len+joints[limb.b].len
 local distance=sqrt((s[1]-e[1])^2+(s[2]-e[2])^2+(s[3]-e[3])^2)
 if g[k]==nil then
  local reach=min(.26,len*.22/max(distance,1))
  local here=Vector(e[1],e[2],e[3])
  local at=Vector(e[1]+(s[1]-e[1])*reach,e[2]+(s[2]-e[2])*reach,e[3]+(k<=2 and 2 or .7))
  local tr=util.TraceLine({start=here,endpos=at,mask=MASK_SOLID,filter=st.ent})
  g[k]=not (tr.StartSolid or tr.Hit) and at-Vector(s[1],s[2],s[3]) or false
 end
 local offset=g[k]
 if not offset then reset(l) return end
 local tx,ty,tz=s[1]+offset.x,s[2]+offset.y,s[3]+offset.z
 if (tx-e[1])^2+(ty-e[2])^2+(tz-e[3])^2>(len*.4)^2 then reset(l) return end
 local x,y,z=U.Way(o,joints,k<=2 and 2 or 0,k<=2 and -.2 or .8,limb.side*.7,-.2)
 local leverage=min(1,2*distance/max(len,1))
 U.Aim(o,k,tx,ty,tz,x,y,z,power*leverage,4.5,dt,.14)
end
function R.Press(st,now,dt,load,share)
 local o=st.muscle if not (o and o.kind=='lie') then return false end
 local g=o.press local since=load.since or now
 if not g or g.since~=since then
  g={since=since,hot=M.Will.Hot(st)} o.press=g
  o.trunk,o.anchored,o.plan,o.jolt,o.crawl=0,nil,nil,nil,nil
  st.ankle=nil
  if st.loosened then M.Drive.Loosen(st,false) end
  for k=1,4 do reset(o.limbs[k]) end
 end
 o.quiet=now
 local age=now-since
 local ability=willing(st)*min(1,.18+.82*share)*(1-.65*(st.fatigue or 0))
 local scale=.7*K.setting('ground_writhe',55)/55
 local allowed=ability>0 and load.live~=false and IsValid(load.by)
 local n=1+math.floor(age/1.6)
 local t=age-1.6*(n-1)-.24
 local last=load.frozen and 1 or load.blocked and 2 or 3
 local partner=allowed and load.by:IsRagdoll()
 local bout=allowed and not partner and n<=last and t>0 and t<1.1 and scale>0
 local power=bout and min(.8,scale*ability*(1-.25*(n-1))*sin(t*math.pi/1.1)
                  /(1+.45*load.mass/(load.weight or 70))) or 0
 g.state=not allowed and 'given' or age<.24 and 'caught' or bout and 'bout' or n>last and 'given' or 'breathe'
 g.power=power
 if g.n~=n then
  g.n=n
  for k=1,4 do g[k]=nil end
 end
 if allowed and age<1.35 and not (load.regions and load.regions[3]) then
  o.gaze='load'
  o.sees=load.kind=='player' and load.by:EyePos() or load.at
 elseif o.gaze=='load' then o.gaze,o.sees=nil,nil end
 if not (bout or allowed and R.Paired(st)) then
  if g.moving then for k=1,4 do reset(o.limbs[k]) end g.moving=nil end
  return true
 end
 if not U.Read(st,o) then return false end
 local joints=V.Joints(st.bind,st.rig)
 local hand=n%2+1
 if load.pinned and load.pinned[hand] or hand==2 and st.gun and st.gun.kept then hand=3-hand end
 for k=1,4 do
  local l,limb=o.limbs[k],V.LIMBS[k]
  local hurt=st.hurt and st.hurt[limb.name] or 0
  if hurt>.75 or load.pinned and load.pinned[k] then reset(l)
  elseif bout and k==2 and g.hot and load.kind=='player' and fires(st,o,joints,load.by,now,dt,power) then
  elseif M.Support and not M.Support.Free(st,k) then reset(l)
  elseif R.Brace(st,now,o,joints,k,dt) then
  elseif bout and (k==hand or k==5-hand) and not (k==2 and st.gun and st.gun.kept) then
   local localKg=load.limbs and load.limbs[k] or 0
   adjust(st,o,joints,k,g,power*(1-hurt)/(1+localKg/5),dt)
  else reset(l) end
 end
 -- Keep reaction momentum on the parent bones. Never roll or translate the
 -- trunk, move the obstacle, loosen damping, change owner or bypass contacts.
 o.anchored=nil
 U.Work(st,o,dt)
 g.moving=true
 return true
end
function R.Over(st)
 st.unloadedAt=CurTime()
 local o=st.muscle
 if not o then return end
 if o.press then for k=1,4 do reset(o.limbs[k]) end end
 o.press,o.sees,o.plan,o.crawl=nil,nil,nil,nil
 if o.gaze=='load' then o.gaze=nil end
end
return R
