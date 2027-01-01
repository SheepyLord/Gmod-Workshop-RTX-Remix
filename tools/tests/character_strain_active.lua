-- Exercise the real gesture overlay and body-frame motor output with the
-- generated carrier and game API provided by the regular Active harness.
local harness,folder=arg[1],arg[2]
arg={'fixture',folder}
local game,stood=assert(loadfile(harness))()
local w=game('server',true,{drive=true})
w.set('mmdhl_active_ragdoll',1)
local A=w.M
local rag=w.ragdoll()
assert(A.Wake(rag,NULL))
local st=assert(A.Driven()[rag])
local joints=A.Moves.Joints(st.bind,st.rig)
local function orientation(i)
 local a=st.bodies[i]:GetAngles()
 return {A.AngleQuat(a.p,a.y,a.r)}
end
local function pose(i,angle)
 local f=orientation(i-1)
 local j=joints[i]
 local p=math.rad(angle)*.5
 local x,y,z,u=A.QMul(f[1],f[2],f[3],f[4],j.rx,j.ry,j.rz,j.rw)
 st.bodies[i].ang=Angle(A.QuatAngles(A.QMul(x,y,z,u,0,math.sin(p),0,math.cos(p))))
end
local function relative(motors,i)
 local h,f
 for k=1,#(motors or {}),5 do
  local n=motors[k]
  local q=orientation(n)
  local spin=Vector(A.QRot(q[1],q[2],q[3],q[4],motors[k+1],motors[k+2],motors[k+3]))
  if n==i then h=spin elseif n==i-1 then f=spin end
 end
 if not h then return end
 local v,q=h-f,orientation(i)
 return Vector(A.QRot(-q[1],-q[2],-q[3],q[4],v.x,v.y,v.z))
end
local cmd={}
for i=1,126 do cmd[i]=0 end
for _,dt in ipairs({1/50,1/100}) do
 for _,k in ipairs({1,2}) do
  local hand,other=k==1 and 7 or 11,k==1 and 11 or 7
  st.gesture,st.reading,st.over=nil,nil,nil
  stood(A,rag,st)
  local j=joints[hand]
  j.lo,j.hi={-25,-35,-85},{25,35,75}
  pose(hand,30)
  assert(A.Acts.Gesture(st,'brow',1.5))
  st.gesture.seed=k==1 and .2 or .8
  local function step()
   local motors=A.Acts.Arms(st,cmd,w.now,dt)
   w.advance(dt)
   assert(not relative(motors,other),'the opposite arm has no target')
   return relative(motors,hand)
  end
  -- The original gesture retained all wrist drift from the engine. A
  -- stationary 30-degree deviation now gets a limited restoring command.
  local v
  for i=1,math.floor(.5/dt) do v=step() end
  local l=st.reading.limbs[k]
  assert(v and v.y<-.1 and math.abs(v.x)+math.abs(v.z)<.001,'restoring wrist command')
  assert(v:Length()<=A.Muscles.HARD.hand*l.k*dt+.001,'ordinary hand acceleration limit')
  -- Turning the complete arm cannot create a relative wrist demand.
  pose(hand,0)
  assert(step():Length()<.001,'neutral wrist stays neutral')
  j.lo[2]=12 pose(hand,12)
  assert(step():Length()<.001,'custom wrist stop takes priority')
  j.lo[2]=-35 pose(hand,-30)
  w.advance(1.15)
  v=step()
  assert(v and v.y>.1 and l.ended,'lowers the same hand, under control')
  st.bodies[hand].motion=false
  assert(not step() and not l.x,'no motion into a frozen hand')
  st.bodies[hand].motion=true
  assert(not step(),'no motor replay when the hand is thawed')
 end
end
-- While one hand is at the brow the other arm can steady a neighbour. Only
-- the gesture's own hand gets its wrist, and with it the grace from strain.
for _,dt in ipairs({1/50,1/100}) do
 for _,k in ipairs({1,2}) do
  st.gesture,st.reading,st.over,st.hurt=nil,nil,nil,nil
  stood(A,rag,st)
  local pair={owner=st,strength=.4,till=math.huge}
  local function side(n)
   local limb=A.Moves.LIMBS[n]
   local s,e=st.bodies[limb.a].pos,st.bodies[limb.e].pos
   pair.hand,pair.target=n,s+(e-s)*.8
  end
  local function steadies(on)
   mmdhl.life=on and {Pairs={of={[rag]=pair},Target=function() return pair end,Release=function() error('the brace is in reach') end}} or nil
  end
  local function step()
   A.Acts.Arms(st,cmd,w.now,dt)
   w.advance(dt)
   return st.reading.limbs[k],st.reading.limbs[3-k]
  end
  side(3-k) steadies(true)
  assert(A.Acts.Gesture(st,'brow',1.2))
  st.gesture.seed=k==1 and .2 or .8
  local own,other
  for i=1,math.floor(.5/dt) do
   own,other=step()
   assert(own.x and own.brow and not own.ended,'the hand at the brow')
   assert(other.x and other.pair==pair and not other.brow,'the arm that braces has no part in the gesture')
  end
  steadies(false)
  for i=1,math.floor(.3/dt) do
   own,other=step()
   assert(own.brow and other.ended and not other.brow,'nor has it on the way down')
  end
  w.advance(.6)
  own=step()
  assert(own.ended and own.x and own.brow,'the gesture keeps its wrist through the lowering')
  for i=1,math.floor(2.5/dt) do own,other=step() assert(not other.brow) end
  assert(not own.x and own.brow==nil and not st.over,'and gives it up with the hand')
  -- An arm too hurt for the gesture, which braces instead.
  st.hurt={[A.Moves.LIMBS[k].name]=.9} side(k) steadies(true)
  assert(A.Acts.Gesture(st,'brow',1))
  st.gesture.seed=k==1 and .2 or .8
  for i=1,math.floor(.2/dt) do own=step() assert(own.x and own.pair==pair and not own.brow,'a hurt arm is not at the brow') end
  -- Taken away in the middle of the gesture.
  st.hurt=nil steadies(false)
  for i=1,math.floor(.2/dt) do own=step() end
  assert(own.brow)
  st.bodies[A.Moves.LIMBS[k].e].motion=false
  own=step() assert(not own.x and own.brow==nil,'no flag on a frozen hand')
  st.bodies[A.Moves.LIMBS[k].e].motion=true
 end
end
st.hurt=nil
w.set('mmdhl_active_ragdoll',0)
assert(not w.errors,w.errors)
io.write('PASS brow_wrist\n')
