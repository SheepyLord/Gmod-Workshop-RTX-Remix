-- Active ragdolls (ADR 0303): the data and the arithmetic, free of the game's API, so
-- tools/tests/hotloader_active_harness.lua runs it under LuaJIT. active.lua applies it in the game.
--
-- The engine is Delirium Physics, run by the module nldelirium (the package's delirium-physics part): a body of 21
-- parts with a motor on every joint, whose behaviours (balance, stagger, catching a fall, a shot's reaction) set the
-- motors sixty times a second. It moves the body with its own physics and the carrier's ragdoll follows. A Model
-- Hotloader carrier is an 18-body ValveBiped skeleton: this file says which bone is which part, lays a rig out for
-- the engine, turns the game's damage into the engine's hits, and decides when a body is handed back.
-- Lengths are inches and angles degrees, as the game has them; body i (0..17) is PhysObj i, as in anatomy_model.lua.
mmdhl=mmdhl or {}
local M=mmdhl.active or {} mmdhl.active=M
M.MODEL_VERSION=1
local sqrt,atan2,abs,max,min,sin,cos,floor=math.sqrt,math.atan2,math.abs,math.max,math.min,math.sin,math.cos,math.floor
local RAD,DEG=math.pi/180,180/math.pi

M.BODIES={[0]='Pelvis','Spine1','Spine4','Head1','L_Clavicle','L_UpperArm','L_Forearm','L_Hand','R_Clavicle','R_UpperArm','R_Forearm','R_Hand','L_Thigh','L_Calf','L_Foot','R_Thigh','R_Calf','R_Foot'}
-- The engine's parts: 0 the hips; 1-3 the left thigh, shin, foot; 4-6 the right; 7-10 the spine from the hips up
-- (10 the chest); 11 the neck; 12 the head; 13-16 the left collarbone, upper arm, forearm, hand; 17-20 the right.
-- A carrier bone -> {the part it turns with, the joint its place gives the fit}; -1 none.
-- The spine's first three bones give no joint. A carrier's Pelvis bone lies 8 cm over its hip joints and ahead of
-- them, and Spine and Spine1 lie on it (under a tenth of an inch apart): fitted to those places, the engine's hips sat
-- pitched 42 degrees in their limits and its legs hung 6.6 cm high. The module seats the hips, the first spine joint
-- and the neck's lower joint from the hip joints and the collarbones instead, as the engine's own body has them (the
-- places of Pelvis and Neck1 are only what it falls back on), and lays the two spine joints between on the line up
-- to Spine4, the joint the carrier's own ragdoll bends at.
M.BONES={
 Pelvis={0,0},Spine={7,-1},Spine1={8,-1},Spine2={9,-1},Spine4={10,10},Neck1={11,11},Head1={12,12},
 L_Clavicle={13,13},L_UpperArm={14,14},L_Forearm={15,15},L_Hand={16,16},
 R_Clavicle={17,17},R_UpperArm={18,18},R_Forearm={19,19},R_Hand={20,20},
 L_Thigh={1,1},L_Calf={2,2},L_Foot={3,3},R_Thigh={4,4},R_Calf={5,5},R_Foot={6,6},
}
-- The engine's part of each physical body, and the body that shows each part.
M.PART_OF_BODY={[0]=0,8,10,12,13,14,15,16,17,18,19,20,1,2,3,4,5,6}
M.BODY_OF_PART={[0]=0,12,13,14,15,16,17,1,1,1,2,3,3,4,5,6,7,8,9,10,11}

-- Vectors and quaternions as plain numbers (x,y,z[,w]).
local function dot(ax,ay,az,bx,by,bz) return ax*bx+ay*by+az*bz end
local function cross(ax,ay,az,bx,by,bz) return ay*bz-az*by,az*bx-ax*bz,ax*by-ay*bx end
local function norm(x,y,z) local l=sqrt(x*x+y*y+z*z) if l<1e-12 then return 0,0,0,0 end return x/l,y/l,z/l,l end
local function qmul(ax,ay,az,aw,bx,by,bz,bw)
 return aw*bx+ax*bw+ay*bz-az*by,aw*by-ax*bz+ay*bw+az*bx,aw*bz+ax*by-ay*bx+az*bw,aw*bw-ax*bx-ay*by-az*bz
end
local function qrot(qx,qy,qz,qw,vx,vy,vz)
 local tx,ty,tz=2*(qy*vz-qz*vy),2*(qz*vx-qx*vz),2*(qx*vy-qy*vx)
 return vx+qw*tx+(qy*tz-qz*ty),vy+qw*ty+(qz*tx-qx*tz),vz+qw*tz+(qx*ty-qy*tx)
end
local function qnorm(x,y,z,w) local l=sqrt(x*x+y*y+z*z+w*w) if l<1e-12 then return 0,0,0,1 end return x/l,y/l,z/l,w/l end
-- The shortest rotation taking unit vector u to unit vector v.
local function qarc(ux,uy,uz,vx,vy,vz)
 local d=dot(ux,uy,uz,vx,vy,vz)
 if d<-0.999999 then
  local px,py,pz=cross(ux,uy,uz,1,0,0) if px*px+py*py+pz*pz<1e-6 then px,py,pz=cross(ux,uy,uz,0,1,0) end
  px,py,pz=norm(px,py,pz) return px,py,pz,0
 end
 local cx,cy,cz=cross(ux,uy,uz,vx,vy,vz)
 return qnorm(cx,cy,cz,1+d)
end
-- Source's QAngle (pitch, yaw, roll) as a quaternion and back: Rz(yaw) Ry(pitch) Rx(roll).
function M.AngleQuat(p,y,r)
 local sp,cp=sin(p*RAD*.5),cos(p*RAD*.5) local sy,cy=sin(y*RAD*.5),cos(y*RAD*.5) local sr,cr=sin(r*RAD*.5),cos(r*RAD*.5)
 return sr*cp*cy-cr*sp*sy,cr*sp*cy+sr*cp*sy,cr*cp*sy-sr*sp*cy,cr*cp*cy+sr*sp*sy
end
function M.QuatAngles(x,y,z,w)
 local m00,m10,m20=1-2*(y*y+z*z),2*(x*y+z*w),2*(x*z-y*w)
 local m01,m11,m21=2*(x*y-z*w),1-2*(x*x+z*z),2*(y*z+x*w)
 local m22=1-2*(x*x+y*y)
 local xy=sqrt(m00*m00+m10*m10)
 if xy>0.001 then return atan2(-m20,xy)*DEG,atan2(m10,m00)*DEG,atan2(m21,m22)*DEG end
 return atan2(-m20,xy)*DEG,atan2(-m01,m11)*DEG,0
end
M.QMul,M.QRot,M.QArc,M.QNorm=qmul,qrot,qarc,qnorm

local function short(name) return type(name)=='string' and name:match('^ValveBiped%.Bip01_(.+)$') or nil end
local function number3(t) return tonumber(t and t[1]) or 0,tonumber(t and t[2]) or 0,tonumber(t and t[3]) or 0 end

-- A rig (rig.json: bones with name, parent, physics body, model-space position and rotation x,y,z,w) as the module's
-- Body takes it: the 18 physical bones and every bone between one of them and the root, parents first. Returns
-- {count, parents, positions, rotations, parts, joints, physics, bone (the rig's bone of each body)} or nil, reason.
function M.Skeleton(rig)
 if type(rig)~='table' or type(rig.bones)~='table' then return nil,'no rig' end
 local bones=rig.bones local n=#bones
 local bodyBone={}
 for k,b in ipairs(bones) do
  local i=tonumber(b.physics)
  if i and i>=0 and i<=17 then
   if b.name~='ValveBiped.Bip01_'..M.BODIES[i] then return nil,'body '..i..' is '..tostring(b.name) end
   if bodyBone[i] then return nil,'two bones for body '..i end
   bodyBone[i]=k
  end
 end
 for i=0,17 do if not bodyBone[i] then return nil,'the rig has no body '..i end end
 local need={}
 for i=0,17 do
  local k,steps=bodyBone[i],0
  while k and not need[k] do
   need[k]=true steps=steps+1 if steps>n then return nil,'the bones run in a circle' end
   local p=tonumber(bones[k].parent) k=(p and p>=0) and p+1 or nil
   if k and not bones[k] then return nil,'a bone has no parent '..tostring(p) end
  end
 end
 local out={parents={},positions={},rotations={},parts={},joints={},physics={},bone=bodyBone,slot={}}
 local index,count={},0
 for k,b in ipairs(bones) do
  if need[k] then
   local p=tonumber(b.parent) or -1 local parent=-1
   if p>=0 then parent=index[p+1] if not parent then return nil,tostring(b.name)..' comes before its parent' end end
   index[k]=count count=count+1
   out.parents[count]=parent
   local x,y,z=number3(b.position)
   out.positions[#out.positions+1]=x out.positions[#out.positions+1]=y out.positions[#out.positions+1]=z
   local r=b.rotation
   local qx,qy,qz,qw=qnorm(tonumber(r and r[1]) or 0,tonumber(r and r[2]) or 0,tonumber(r and r[3]) or 0,tonumber(r and r[4]) or 1)
   local q=out.rotations q[#q+1]=qx q[#q+1]=qy q[#q+1]=qz q[#q+1]=qw
   local map=M.BONES[short(b.name) or ''] local body=tonumber(b.physics) or -1
   out.parts[count]=map and map[1] or -1 out.joints[count]=map and map[2] or -1
   out.physics[count]=(body>=0 and body<=17) and body or -1
   -- Where a physical body's bone is in the tables (1-based).
   if out.physics[count]>=0 then out.slot[out.physics[count]]=count end
  end
 end
 -- The hips need not be the root, but nothing physical may sit above them.
 local p=tonumber(bones[bodyBone[0]].parent)
 while p and p>=0 do
  local up=bones[p+1] local body=tonumber(up.physics)
  if body and body>=0 then return nil,'a body above the hips' end
  p=tonumber(up.parent)
 end
 out.count=count
 return out
end

-- The model's own ground in the rig's space (z): the lowest point of its foot bodies' hulls (rig.bodies, as the
-- importer made them: a hull's points are in its bone's frame). A carrier's bind pose need not stand on z=0: an NPC
-- carrier's is 2.4 inches up. Returns the height and true; with no hull, or one that puts the ankles under the
-- ground or higher than a third of the legs, a little under the lowest bone of the feet (toe bones lie 0.5 to 1.2
-- inches over the sole in the rigs measured) and false.
M.SOLE_UNDER_BONE=.8
function M.Sole(rig)
 local bones=rig.bones
 local feet,hipsZ={},nil
 for k,b in ipairs(bones) do
  local name=short(b.name)
  if name=='L_Foot' or name=='R_Foot' then feet[k]=true elseif name=='Pelvis' then local _,_,z=number3(b.position) hipsZ=z end
 end
 local ankle
 for k in pairs(feet) do local _,_,z=number3(bones[k].position) if not ankle or z<ankle then ankle=z end end
 if not ankle then return 0,false end
 local low
 for _,body in ipairs(type(rig.bodies)=='table' and rig.bodies or {}) do
  local name=type(body)=='table' and short(body.name)
  if (name=='L_Foot' or name=='R_Foot') and type(body.hull)=='table' then
   for k in pairs(feet) do
    local bone=bones[k]
    if bone.name==body.name then
     local _,_,z=number3(bone.position) local r=bone.rotation
     local qx,qy,qz,qw=qnorm(tonumber(r and r[1]) or 0,tonumber(r and r[2]) or 0,tonumber(r and r[3]) or 0,tonumber(r and r[4]) or 1)
     for _,h in ipairs(body.hull) do
      if type(h)=='table' then local _,_,hz=qrot(qx,qy,qz,qw,number3(h)) if not low or z+hz<low then low=z+hz end end
     end
    end
   end
  end
 end
 if low and ankle-low>=0 and (not hipsZ or ankle-low<=(hipsZ-ankle)/3) then return low,true end
 -- The lowest bone of a foot and of what hangs from it.
 low=ankle
 for k,b in ipairs(bones) do
  local p,steps=k,0
  while p and not feet[p] and steps<=#bones do local up=tonumber(bones[p].parent) p=(up and up>=0) and up+1 or nil steps=steps+1 end
  if p and feet[p] then local _,_,z=number3(b.position) if z<low then low=z end end
 end
 return low-M.SOLE_UNDER_BONE,false
end
-- The engine's foot is a bare one, and a model in shoes or heels stands higher over its sole than that: left so, a
-- character would stand ankle-deep in the floor (6.6 cm with the first carriers measured), start every takeover
-- with a short fall, and be helped up to a height its feet do not reach. So the fit's ankles are lowered (the
-- module's Body, `drop`) until the engine's soles are the model's. drop: what the last body was made with; off:
-- how far its soles were over the model's (the module's `low` less the sole); the try before, if any. Returns the
-- next drop to try, or nil when the soles are within M.SOLE_NEAR. The soles answer a drop by more than the drop (the
-- foot's shape follows the leg's length: 8.6 cm for 6.6), so the second try on is a secant step.
M.SOLE_NEAR,M.SOLE_MOST,M.SOLE_TRIES=.2,10,4
function M.NextDrop(drop,off,dropBefore,offBefore)
 if abs(off)<=M.SOLE_NEAR then return nil end
 local next=drop+off
 if dropBefore and abs(off-offBefore)>1e-3 then next=drop-off*(drop-dropBefore)/(off-offBefore) end
 next=min(max(next,-M.SOLE_MOST),M.SOLE_MOST)
 if abs(next-drop)<1e-3 then return nil end
 return next
end

-- The character's own forward, left and up in model space, from its bind pose (up from the hips to the head, left
-- from the right shoulder to the left one), and the 18 bodies' bind frames {x,y,z,qx,qy,qz,qw}.
function M.Bind(rig)
 local skeleton,why=M.Skeleton(rig) if not skeleton then return nil,why end
 local frames={}
 for i=0,17 do
  local b=rig.bones[skeleton.bone[i]] local x,y,z=number3(b.position) local r=b.rotation
  local qx,qy,qz,qw=qnorm(tonumber(r and r[1]) or 0,tonumber(r and r[2]) or 0,tonumber(r and r[3]) or 0,tonumber(r and r[4]) or 1)
  frames[i]={x,y,z,qx,qy,qz,qw}
 end
 local ux,uy,uz,ul=norm(frames[3][1]-frames[0][1],frames[3][2]-frames[0][2],frames[3][3]-frames[0][3])
 if ul<1e-3 then return nil,'the head is on the hips' end
 local lx,ly,lz=frames[5][1]-frames[9][1],frames[5][2]-frames[9][2],frames[5][3]-frames[9][3]
 local along=dot(lx,ly,lz,ux,uy,uz) lx,ly,lz=lx-ux*along,ly-uy*along,lz-uz*along
 local ll lx,ly,lz,ll=norm(lx,ly,lz)
 if ll<1e-3 then return nil,'the shoulders are one point' end
 local fx,fy,fz=cross(lx,ly,lz,ux,uy,uz)
 local feet=min(frames[14][3],frames[17][3])
 local sole,measured=M.Sole(rig)
 return {frames=frames,F={fx,fy,fz},L={lx,ly,lz},U={ux,uy,uz},skeleton=skeleton,
  -- How high the hips stand over the ankles, the ankles over the model's ground, and where that ground is.
  hips=frames[0][3]-feet,ankle=max(feet-sole,0),sole=sole,soleMeasured=measured}
end

-- A standing pose from the bind pose: each arm hanging down, a little out, instead of the model's A or T pose (the
-- shortest arc about the shoulder, carried by the forearm and hand). The 18 frames, as M.Bind's.
M.ARM_OUT=.14
function M.Stand(bind)
 local out={} for i=0,17 do local f=bind.frames[i] out[i]={f[1],f[2],f[3],f[4],f[5],f[6],f[7]} end
 local U,L=bind.U,bind.L
 for _,arm in ipairs({{5,6,7,1},{9,10,11,-1}}) do
  local s,e=bind.frames[arm[1]],bind.frames[arm[2]]
  local dx,dy,dz,dl=norm(e[1]-s[1],e[2]-s[2],e[3]-s[3])
  if dl>1e-3 then
   local tx,ty,tz=norm(-U[1]+L[1]*M.ARM_OUT*arm[4],-U[2]+L[2]*M.ARM_OUT*arm[4],-U[3]+L[3]*M.ARM_OUT*arm[4])
   local rx,ry,rz,rw=qarc(dx,dy,dz,tx,ty,tz)
   for k=1,3 do
    local f=bind.frames[arm[k]] local o=out[arm[k]]
    local x,y,z=qrot(rx,ry,rz,rw,f[1]-s[1],f[2]-s[2],f[3]-s[3])
    o[1],o[2],o[3]=s[1]+x,s[2]+y,s[3]+z
    o[4],o[5],o[6],o[7]=qnorm(qmul(rx,ry,rz,rw,f[4],f[5],f[6],f[7]))
   end
  end
 end
 return out
end

-- The skeleton the engine's body is fitted to and bound in: the carrier's, with its arms as M.Stand has them. The
-- pose a body is fitted in is the engine's neutral pose, the one its muscles hold when nothing else asks: fitted in
-- the model's A or T pose, a character brought to life stood with its arms out like a scarecrow, and one stood up
-- with its arms down was pulled off its feet as they swung back out (the fifth PoC run). Returns a copy of
-- bind.skeleton with the six arm bones' places and rotations from bind.stand (made if it is not there yet).
function M.StandSkeleton(bind)
 bind.stand=bind.stand or M.Stand(bind)
 local s=bind.skeleton
 local out={count=s.count,parents=s.parents,parts=s.parts,joints=s.joints,physics=s.physics,bone=s.bone,slot=s.slot,positions={},rotations={}}
 for k,v in ipairs(s.positions) do out.positions[k]=v end
 for k,v in ipairs(s.rotations) do out.rotations[k]=v end
 for _,body in ipairs({5,6,7,9,10,11}) do
  local slot,f=s.slot[body],bind.stand[body]
  out.positions[slot*3-2],out.positions[slot*3-1],out.positions[slot*3]=f[1],f[2],f[3]
  out.rotations[slot*4-3],out.rotations[slot*4-2],out.rotations[slot*4-1],out.rotations[slot*4]=f[4],f[5],f[6],f[7]
 end
 return out
end

-- 18 model-space frames put into the world: the hips over (x, y), the model's ground at z, the character's forward
-- turned to `yaw` degrees. Writes x, y, z, pitch, yaw, roll for each body into out[1..108] and returns it.
function M.Place(bind,frames,x,y,z,yaw,out)
 out=out or {}
 local F=bind.F local turn=(yaw-atan2(F[2],F[1])*DEG)*RAD
 local s,c=sin(turn*.5),cos(turn*.5)
 local hips=frames[0]
 for i=0,17 do
  local f=frames[i]
  -- The turn is about the upright through the hips.
  local px,py=qrot(0,0,s,c,f[1]-hips[1],f[2]-hips[2],0)
  local qx,qy,qz,qw=qmul(0,0,s,c,f[4],f[5],f[6],f[7])
  local p,yw,r=M.QuatAngles(qnorm(qx,qy,qz,qw))
  local k=i*6
  out[k+1],out[k+2],out[k+3],out[k+4],out[k+5],out[k+6]=x+px,y+py,z+f[3]-(bind.sole or 0),p,yw,r
 end
 return out
end

-- Damage ----------------------------------------------------------------------------------------------------------
-- The game's damage type bits (DMG_*), as numbers so the tests need no game.
local band=bit and bit.band or function(a,b) local r,m=0,1 while a>0 and b>0 do if a%2==1 and b%2==1 then r=r+m end a,b,m=floor(a/2),floor(b/2),m*2 end return r end
M.DMG={CRUSH=1,BULLET=2,SLASH=4,BURN=8,VEHICLE=16,FALL=32,BLAST=64,CLUB=128,SHOCK=256,SONIC=512,ENERGYBEAM=1024,
 PREVENT_PHYSICS_FORCE=2048,DROWN=16384,PARALYZE=32768,NERVEGAS=65536,POISON=131072,RADIATION=262144,ACID=1048576,
 SLOWBURN=2097152,REMOVENORAGDOLL=4194304,PHYSGUN=8388608,PLASMA=16777216,AIRBOAT=33554432,DISSOLVE=67108864,
 BLAST_SURFACE=134217728,DIRECT=268435456,BUCKSHOT=536870912,SNIPER=1073741824}
local D=M.DMG
-- What a hit is to the engine: 'blast', 'shot', 'shock', 'blow' (a club, a blade), 'fire', 'crush' (a prop, a
-- vehicle, the physics gun), 'fall', or nil for what no body reacts to with its muscles (poison, drowning, a
-- dissolve, a hit without a kind).
function M.Kind(bits)
 bits=tonumber(bits) or 0
 if band(bits,D.DISSOLVE)~=0 then return nil end
 if band(bits,D.BLAST+D.BLAST_SURFACE)~=0 then return 'blast' end
 if band(bits,D.BULLET+D.BUCKSHOT+D.SNIPER+D.AIRBOAT)~=0 then return 'shot' end
 if band(bits,D.SHOCK+D.ENERGYBEAM)~=0 then return 'shock' end
 if band(bits,D.CLUB+D.SLASH)~=0 then return 'blow' end
 if band(bits,D.BURN+D.SLOWBURN+D.PLASMA)~=0 then return 'fire' end
 if band(bits,D.CRUSH+D.VEHICLE+D.PHYSGUN+D.SONIC)~=0 then return 'crush' end
 if band(bits,D.FALL)~=0 then return 'fall' end
 return nil
end
-- The engine's health figure (0 to 200) for a character with `health` of `full` left: 100 and over staggers and
-- fights to stay up, under 100 goes down, under 50 is a kill. A living character is at 100 and over until its health
-- falls under `knock` (a share of full, 0 to 1), and never under 50; a dead one is 0.
function M.EngineHealth(health,full,knock)
 health,full=tonumber(health) or 0,tonumber(full) or 0
 if health<=0 then return 0 end
 if full<=0 then full=health end
 local share=min(health/full,1) knock=min(max(tonumber(knock) or 0,0),.95)
 if share>=knock then return 100+100*(share-knock)/(1-knock) end
 return 50+49*share/knock
end
local INCH=.0254
-- A bullet's push in newton seconds: the game's damage force is an impulse in kilogram inches a second (a 9 mm
-- round's is about 670); a hit that carries none gets one from its damage.
M.PUSH_MIN,M.PUSH_MAX=4,140
function M.ShotPush(force,damage,scale)
 force,damage,scale=tonumber(force) or 0,tonumber(damage) or 0,tonumber(scale) or 1
 local ns=force>1 and force*INCH or 10+damage*.8
 return min(max(ns*scale,M.PUSH_MIN*min(scale,1)),M.PUSH_MAX*max(scale,1))
end
-- A blow's or a crushing prop's impulse (N s).
M.BLOW_MIN,M.BLOW_MAX=25,220
function M.BlowImpulse(force,damage,scale)
 force,damage,scale=tonumber(force) or 0,tonumber(damage) or 0,tonumber(scale) or 1
 local ns=force>1 and force*INCH or 30+damage*1.5
 return min(max(ns,M.BLOW_MIN),M.BLOW_MAX)*scale
end
-- A blast: how far it throws (inches) and how fast the nearest parts go (inches a second), from its damage to this
-- body and the body's distance from it. The engine's own room uses 5 m and 15 m/s for a grenade at one's feet.
function M.Blast(damage,distance,scale)
 damage,distance,scale=tonumber(damage) or 0,tonumber(distance) or 0,tonumber(scale) or 1
 local speed=min(max(3+damage*.12,3),18)*scale
 local radius=min(max(distance*INCH*1.6,3),9)
 return radius/INCH,speed/INCH
end

-- Ground ----------------------------------------------------------------------------------------------------------
-- The engine's world for a body is a square patch of ground heights sampled round it. The patch's corner for a
-- body at (x, y): on the cell grid, so that a patch taken again a little further on reuses the same sample points.
M.CELL,M.CELLS=10,25
function M.PatchOrigin(x,y,cell,cells)
 cell,cells=cell or M.CELL,cells or M.CELLS
 local half=(cells-1)/2
 return (floor(x/cell+.5)-half)*cell,(floor(y/cell+.5)-half)*cell
end
-- Whether a patch {x0, y0, cell, cells, top, at} still serves a body whose hips are at (x, y, z) at time `now`: the
-- hips within the patch's middle half, between the heights it was sampled for (its samples were taken downward from
-- `top`: hips that rise near it would find the walls too low, hips that drop far under it would have what overhangs
-- them for ground), and the patch not older than `keep` seconds.
M.PATCH_KEEP,M.PATCH_DROP,M.PATCH_RISE,M.PATCH_ABOVE=2,40,10,20
function M.PatchStale(patch,x,y,z,now,keep)
 if not patch then return true end
 local span=patch.cell*(patch.cells-1) local margin=span*.25
 if x<patch.x0+margin or x>patch.x0+span-margin or y<patch.y0+margin or y>patch.y0+span-margin then return true end
 if z>patch.top-M.PATCH_RISE or z<patch.top-M.PATCH_DROP then return true end
 return now-patch.at>(keep or M.PATCH_KEEP)
end

-- A pose between two: out[1..108] = `from` moved a share k (0 to 1) of the way to `to` (each x, y, z, pitch, yaw,
-- roll for 18 bodies), places on the straight line, turns the short way round.
function M.Blend(from,to,k,out)
 out=out or {}
 for i=0,17 do
  local n=i*6
  out[n+1],out[n+2],out[n+3]=from[n+1]+(to[n+1]-from[n+1])*k,from[n+2]+(to[n+2]-from[n+2])*k,from[n+3]+(to[n+3]-from[n+3])*k
  local ax,ay,az,aw=M.AngleQuat(from[n+4],from[n+5],from[n+6]) local bx,by,bz,bw=M.AngleQuat(to[n+4],to[n+5],to[n+6])
  if ax*bx+ay*by+az*bz+aw*bw<0 then bx,by,bz,bw=-bx,-by,-bz,-bw end
  out[n+4],out[n+5],out[n+6]=M.QuatAngles(qnorm(ax+(bx-ax)*k,ay+(by-ay)*k,az+(bz-az)*k,aw+(bw-aw)*k))
 end
 return out
end
-- The yaw (degrees) a character faces, from its hips' angles now: their turn against the bind pose, applied to the
-- bind pose's forward. nil when the hips' forward points up or down (a body on its back or its face).
function M.Facing(bind,pitch,yaw,roll)
 local F=bind.F local b=bind.frames[0]
 local qx,qy,qz,qw=M.AngleQuat(pitch,yaw,roll)
 local rx,ry,rz,rw=qmul(qx,qy,qz,qw,-b[4],-b[5],-b[6],b[7])
 local fx,fy=qrot(rx,ry,rz,rw,F[1],F[2],F[3])
 if fx*fx+fy*fy<.01 then return nil end
 return atan2(fy,fx)*DEG
end

-- Body shapes (ADR 0305) -------------------------------------------------------------------------------------------
-- A character's 18 bodies have colliders of their own shape in the game's physics (active_body.lua): props, players
-- and other characters meet those, and what they do to them is what the engine's body gets.
--
-- Which living characters carry them while nothing has touched them yet: the `most` nearest to a player within
-- `range`. list: {{key, distance, has}} (has: it carries them now); returns a set {[key]=true}. One that has them
-- keeps them until another is nearer by M.SHAPE_KEEP, so two about as far away do not swap every half second.
M.SHAPE_KEEP=150
function M.PickShapes(list,most,range)
 local near={}
 for _,c in ipairs(list) do
  local bonus=c[3] and M.SHAPE_KEEP or 0
  if c[2]<=range+bonus then near[#near+1]={c[1],c[2]-bonus} end
 end
 table.sort(near,function(a,b) return a[2]<b[2] end)
 local out={}
 for k=1,min(#near,max(floor(most),0)) do out[near[k][1]]=true end
 return out
end
-- A touch that starts a reaction. What a prop loses to a character's shapes along its own way (its mass in kilograms
-- times how much slower it goes the way it went, inches a second, as newton seconds) adds up and fades by half every
-- M.TOUCH_FADE seconds: a tap is nothing, a crate pushed into a character or thrown at it is. A prop that stood still
-- (slower than M.TOUCH_REST) lost nothing: the character walked into it, which is its animation's affair; so did one
-- the character's own limb sent on its way faster.
M.TOUCH_FADE,M.TOUCH_REST=.12,20
function M.TouchImpulse(mass,wx,wy,wz,nx,ny,nz)
 local speed=sqrt(wx*wx+wy*wy+wz*wz)
 if speed<M.TOUCH_REST then return 0 end
 local lost=((wx-nx)*wx+(wy-ny)*wy+(wz-nz)*wz)/speed
 return max(lost,0)*(tonumber(mass) or 0)*INCH
end
function M.Touch(felt,since,impulse) return (tonumber(felt) or 0)*.5^(max(tonumber(since) or 0,0)/M.TOUCH_FADE)+(tonumber(impulse) or 0) end
-- What a thing hitting a character costs it in health, from the energy of the meeting: speed, how fast the two
-- closed (inches a second); mass, the thing's (kg); weight, the character's (kg). The first M.IMPACT_FREE joules are
-- free, then a point of health every M.IMPACT_JOULES. A 30 kg crate tossed at 300 (7.6 m/s) against 47 kg: 12, at
-- 411: 24 (at half these numbers it killed a citizen outright in the PoC, which a tossed crate should not); a melon
-- of 10 kg at 600: 23; a car at 600 (55 km/h): a kill. (With its box out of the physics, the game itself no longer
-- says what a prop does to a character that carries shapes.)
M.IMPACT_FREE,M.IMPACT_JOULES=40,40
function M.ImpactDamage(speed,mass,weight,scale)
 speed,mass,weight=(tonumber(speed) or 0)*INCH,tonumber(mass) or 0,tonumber(weight) or 0
 if mass<=0 or weight<=0 then return 0 end
 local energy=.5*mass*weight/(mass+weight)*speed*speed
 return max(energy-M.IMPACT_FREE,0)/M.IMPACT_JOULES*(tonumber(scale) or 1)
end
-- A player running into a living character. Whether they meet: their boxes (half widths hp and hc) within `gap` of
-- each other and their feet within `tall`; returns how fast the player closes on it (inches a second, along the
-- flat), or nil when they do not touch.
function M.Meets(px,py,pz,vx,vy,cx,cy,cz,hp,hc,gap,tall)
 local dx,dy=cx-px,cy-py
 if abs(dx)>hp+hc+gap or abs(dy)>hp+hc+gap or abs(cz-pz)>tall then return nil end
 local d=sqrt(dx*dx+dy*dy) if d<1e-3 then return nil end
 return (vx*dx+vy*dy)/d
end
-- The push (N s) of a player who ran into it at `speed`, or nil under `least` (0: never). A person keeps its feet
-- through about 60: at 250 the push is 48, at 400 (a sprint) 76.
M.SHOVE_GAIN=.19
function M.Shove(speed,least,scale)
 speed,least=tonumber(speed) or 0,tonumber(least) or 0
 if least<=0 or speed<least then return nil end
 return speed*M.SHOVE_GAIN*(tonumber(scale) or 1)
end
-- The body (0..17) whose place is nearest a point, in a pose of 108 numbers (Pose's).
function M.NearestBody(pose,x,y,z)
 local best,which=math.huge,0
 for i=0,17 do
  local k=i*6 local dx,dy,dz=pose[k+1]-x,pose[k+2]-y,pose[k+3]-z
  local d=dx*dx+dy*dy+dz*dz
  if d<best then best,which=d,i end
 end
 return which
end

-- Decisions -------------------------------------------------------------------------------------------------------
-- The module's State numbers by name.
M.S={balancing=1,fallen=2,settled=3,relaxing=4,catching=5,rolled=6,awake=7,dead=8,task=9,lying=10,faceUp=11,
 headX=12,headY=13,headZ=14,comX=15,comY=16,comZ=17,velX=18,velY=19,velZ=20,mass=21,energy=22,burning=23,water=24,
 hasStance=25,stanceX=26,stanceY=27,stanceZ=28,resting=29,shocked=30,jumping=31,broken=32,steps=33,getUp=34,rising=35}
local S=M.S
-- What to do with a body the engine moves now. st: kind ('npc' a living character, 'dummy' a ragdoll brought to
-- life, 'corpse'), phase ('react'; 'rise' helped up; 'limp' dying or put down; 'return' its picture on the way back
-- to its animation), born, hitAt (the last hit), phaseAt, quietAt (since when it has been slow), upright (how high
-- the hips are, as a share of standing), held (a player pulls at it, or it is tied).
-- s: the module's State. o: settle (seconds on its feet and steady before a character is handed back), least (the
-- least seconds a takeover lasts), rise (the most a get-up takes), limp (the most a limp body is the engine's),
-- quiet (seconds a limp body lies slow before it is let go), down (seconds a fallen body lies slow before it is the
-- game's own ragdoll).
-- Returns nil (carry on) or 'fault', 'release' (the game's ragdoll for good), 'down' (the game's ragdoll until it
-- gets up), 'handback', 'risen', 'rise_failed'.
--
-- ADR 0305: a body that has gone down is the game's own ragdoll from the moment it lies slow. The engine's body is
-- 21 capsules the size of a person's; lying, a model's own shape (its head, its chest) sat in the floor, and its
-- joints rested where the engine's limits let them, not where the model's do (the user's report of 2026-12-02).
M.RISEN=.82
M.SLOW=12
M.DOWN_UPRIGHT=.6
function M.Decide(st,s,now,o)
 if s[S.broken]~=0 then return 'fault' end
 local speed=sqrt(s[S.velX]^2+s[S.velY]^2+s[S.velZ]^2)
 if speed>M.SLOW then st.quietAt=nil elseif not st.quietAt then st.quietAt=now end
 local quiet=st.quietAt and now-st.quietAt or 0
 if st.phase=='limp' then
  if st.held then return nil end
  if s[S.resting]~=0 or quiet>=o.quiet or now-st.phaseAt>=o.limp then return 'release' end
  return nil
 end
 if st.phase=='rise' then
  if st.clip then
   -- Getting up by the engine's clip (st.riseFor seconds): the module says when it is over.
   if s[S.rising]==2 then return 'risen' end
   if s[S.rising]~=1 or now-st.phaseAt>=(st.riseFor or 0)+o.rise then return 'rise_failed' end
   return nil
  end
  if (st.upright or 0)>=M.RISEN then return 'risen' end
  if now-st.phaseAt>=o.rise then return 'rise_failed' end
  return nil
 end
 if st.phase=='return' then return nil end
 if not st.held and s[S.balancing]==0 and (s[S.fallen]~=0 or (st.upright or 0)<M.DOWN_UPRIGHT) and quiet>=o.down then return 'down' end
 if st.kind=='npc' and not st.held and s[S.balancing]~=0 and s[S.fallen]==0 and (st.upright or 0)>=.82
  and now-st.born>=o.least and now-(st.hitAt or st.born)>=o.settle and (s[S.settled]~=0 or quiet>=o.settle) then
  return 'handback'
 end
 return nil
end
-- A body that lies as the game's own ragdoll and lives (phase 'down'). speed: how fast its hips move (inches a
-- second); held: a player holds it; getup: the seconds it lies slow before it gets up. Returns 'rise' or nil.
M.DOWN_SLOW=30
function M.DecideDown(st,speed,now,getup,held)
 if held or speed>M.DOWN_SLOW then st.quietAt=nil elseif not st.quietAt then st.quietAt=now end
 if st.quietAt and now-st.quietAt>=getup then return 'rise' end
 return nil
end
return M
