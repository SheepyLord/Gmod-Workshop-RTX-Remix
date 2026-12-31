-- Exercise the server's real model-space fit with generated hulls and joint ranges.
local launch,_,makeRig=assert(loadfile(arg[3]))()
local w=launch('server',true,{drive=true})
w.set('mmdhl_active_ragdoll',1)
local M=w.M
local function near(a,b) assert(math.abs(a-b)<.00001,tostring(a)..' vs '..tostring(b)) end
local faces={{0,1,2},{0,2,3},{4,5,6},{4,6,7},{0,1,5},{0,5,4},{2,3,7},{2,7,6},{0,3,7},{0,7,4},{1,2,6},{1,6,5}}
local function box(x,y,z)
 return {{-x,-y,-z},{x,-y,-z},{x,y,-z},{-x,y,-z},{-x,-y,z},{x,-y,z},{x,y,z},{-x,y,z}}
end
local function carrier(key,width,profile)
 local rig=makeRig()
 rig.key=key rig.bodies={}
 if profile then rig.physicsOverrides={collisions=profile} end
 for _,b in ipairs(rig.bones) do
  b.rotation={0,0,0,1}
  local i=b.physics
  if i>=0 then
   local arm=i==6 or i==10
   local hull=i==2 and box(3,width,5) or arm and box(.6,.6,.6) or box(.25,.25,.25)
   rig.bodies[i+1]={name=b.name,hull=hull,faces=faces,lower={-88,-80,-80},upper={88,80,80}}
  end
 end
 return rig
end
local function relative(parent,child)
 local x,y,z,w=-parent[4],-parent[5],-parent[6],parent[7]
 local dx,dy,dz=M.QRot(x,y,z,w,child[1]-parent[1],child[2]-parent[2],child[3]-parent[3])
 return {dx,dy,dz,M.QMul(x,y,z,w,child[4],child[5],child[6],child[7])}
end
local function width(pose) return math.abs(pose[7][2]-pose[11][2]) end
local function checkJoint(pose,bind,i)
 local raw,fit=relative(bind.frames[i-1],bind.frames[i]),relative(pose[i-1],pose[i])
 for k=1,7 do near(raw[k],fit[k]) end
end
local rig=carrier('crowded',4.65)
local bind=assert(M.Bind(rig))
local ordinary=assert(M.Bind(carrier('clear',2)))
assert(not ordinary.armOut)
local usual=M.Stand(ordinary)
local fitted=M.Stand(bind)
assert(bind.armOut and bind.armOut[5] and bind.armOut[9],'both forearms need room')
near(bind.armOut[5],bind.armOut[9])
assert(bind.armOut[5]>.14 and bind.armOut[5]<.25,'small adjustment')
assert(width(fitted)>width(usual))
local st={rig=rig}
for _,i in ipairs({6,10}) do
 assert(M.Drive.ArmIntersects(st,i,usual))
 assert(not M.Drive.ArmIntersects(st,i,fitted))
end
for _,i in ipairs({6,7,10,11}) do checkJoint(fitted,bind,i) end
local skeleton=M.StandSkeleton(bind)
for i=0,17 do
 for k=1,7 do
  near(bind.frames[i][k],ordinary.frames[i][k])
  if i<=4 or i==8 or i>=12 then near(fitted[i][k],usual[i][k]) end
 end
 local slot=skeleton.slot[i]
 for k=1,3 do near(skeleton.positions[slot*3-3+k],fitted[i][k]) end
end
-- The fallback uses the same corrected model frames at a different world yaw.
local placed=M.Place(bind,bind.stand,100,-21,6,90)
near(math.abs(placed[7*6+1]-placed[11*6+1]),width(fitted))
local one=M.Bind(carrier('custom',4.65,{mode='custom',pairs={{6,2}}}))
assert(one.armOut and one.armOut[5] and not one.armOut[9],'only one authored pair')
local arm=M.Stand(one)
for i=9,11 do for k=1,7 do near(arm[i][k],usual[i][k]) end end
assert(not M.Bind(carrier('disabled',4.65,{mode='none'})).armOut)
assert(not M.Bind(carrier('empty',4.65,{mode='custom',pairs={}})).armOut)
local locked=carrier('locked',4.65)
locked.bodies[6].lower[1]=46
assert(not M.Bind(locked).armOut[5],'respect the fitted shoulder limit')
local missing=carrier('missing',4.65)
missing.bodies[6].upper=nil
assert(not M.Bind(missing).armOut[5],'no range information for the shoulder')
assert(not M.Bind(carrier('too-wide',30)).armOut,'no reachable placement')
w.set('mmdhl_active_ragdoll_drive',0)
assert(not M.Bind(carrier('placed',4.65)).armOut)
w.set('mmdhl_active_ragdoll',0)
assert(not w.errors,w.errors)
io.write('PASS generated stance\n')
