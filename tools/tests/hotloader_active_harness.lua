-- The Model Hotloader's active ragdolls (ADR 0303) outside the game: active_model.lua's arithmetic on a made-up
-- carrier, and active.lua on a made-up game (stubs of the API it uses and of the engine's module).
-- Usage: luajit hotloader_active_harness.lua <scenario> <the add-on's lua/mmdhl folder>
-- Prints "PASS <scenario>"; any failure is an error (exit code 1). test_hotloader_active.py runs every scenario.
local scenario,folder=arg[1],arg[2]
assert(scenario and folder,'usage: luajit hotloader_active_harness.lua <scenario> <lua/mmdhl folder>')
local function check(ok,what) if not ok then error('FAILED: '..tostring(what),2) end end
local function near(a,b,tolerance,what) if math.abs(a-b)>(tolerance or 1e-4) then error(string.format('FAILED: %s: %.5f is not %.5f',tostring(what),a,b),2) end end

-- A ValveBiped carrier of a character 62 inches tall, facing -X with its left at -Y (as the Hotloader's carriers
-- are), arms out in an A pose: 18 physical bones, the spine's and neck's other bones, and fingers and a toe that
-- nothing physical hangs from. {name, parent's name, x, y, z, physical body or -1}
local BONES={
 {'Pelvis',nil,0,0,38,0},{'Spine','Pelvis',0,0,38.1,-1},{'Spine1','Spine',0,0,38.2,1},{'Spine2','Spine1',0,0,41,-1},
 {'Spine4','Spine2',0,0,45,2},{'Neck1','Spine4',0,0,52,-1},{'Head1','Neck1',0,0,55,3},{'forward','Head1',-2,0,55,-1},
 {'L_Clavicle','Spine4',0,-1,51,4},{'L_UpperArm','L_Clavicle',0,-4,50,5},{'L_Forearm','L_UpperArm',0,-11,45,6},
 {'L_Hand','L_Forearm',0,-18,40,7},{'L_Finger1','L_Hand',0,-20,38,-1},{'L_Finger11','L_Finger1',0,-21,37,-1},
 {'R_Clavicle','Spine4',0,1,51,8},{'R_UpperArm','R_Clavicle',0,4,50,9},{'R_Forearm','R_UpperArm',0,11,45,10},
 {'R_Hand','R_Forearm',0,18,40,11},
 {'L_Thigh','Pelvis',0,-3,37,12},{'L_Calf','L_Thigh',0,-3,20,13},{'L_Foot','L_Calf',0,-3,3,14},{'L_Toe0','L_Foot',-5,-3,1,-1},
 {'R_Thigh','Pelvis',0,3,37,15},{'R_Calf','R_Thigh',0,3,20,16},{'R_Foot','R_Calf',0,3,3,17},
}
local function makeRig(change)
 local index,bones={}, {}
 for k,b in ipairs(BONES) do
  index[b[1]]=k-1
  local name=b[1]=='forward' and 'ValveBiped.forward' or 'ValveBiped.Bip01_'..b[1]
  -- A turn about the upright that differs by bone: a rig's bones point their own ways.
  local a=math.rad(11*k) *.5
  bones[k]={name=name,parent=b[2] and index[b[2]] or -1,physics=b[6],position={b[3],b[4],b[5]},rotation={0,0,math.sin(a),math.cos(a)}}
 end
 -- The feet's hulls, in their bones' frames (a turn about the upright): soles on the model's ground, 3 under the ankles.
 local hull={{-6,-1,-3},{2,-1,-3},{2,1,-3},{-6,1,-3},{0,0,1},{-3,0,.5}}
 local rig={key='rig-a',bones=bones,bodies={{name='ValveBiped.Bip01_Pelvis',hull={{0,0,-50}}},
  {name='ValveBiped.Bip01_L_Foot',hull=hull},{name='ValveBiped.Bip01_R_Foot',hull=hull}}}
 if change then change(rig,index) end
 return rig
end

mmdhl={}
local M=dofile(folder..'/active_model.lua')
local scenarios={}

function scenarios.skeleton()
 local rig=makeRig()
 local s=assert(M.Skeleton(rig))
 -- The 18 physical bones and the three between them and the root; fingers, the toe and the head's marker stay out.
 check(s.count==21,'21 bones, got '..tostring(s.count))
 check(#s.parents==21 and #s.positions==63 and #s.rotations==84 and #s.parts==21 and #s.joints==21 and #s.physics==21,'the tables\' lengths')
 local seen,parts={},{}
 for k=1,21 do
  check(s.parents[k]<k-1,'bone '..k..' comes after its parent')
  if s.physics[k]>=0 then check(not seen[s.physics[k]],'a body twice') seen[s.physics[k]]=true check(s.parts[k]>=0,'a physical bone on no part') end
  if s.parts[k]>=0 then check(not parts[s.parts[k]],'part '..s.parts[k]..' twice') parts[s.parts[k]]=true end
 end
 for i=0,17 do check(seen[i],'body '..i..' missing') end
 -- Every part but the one above the hips' joint has a bone to turn with; the hips are the root.
 for p=0,20 do check(parts[p],'no bone on part '..p) end
 check(s.parents[1]==-1 and s.parts[1]==0 and s.physics[1]==0,'the hips first')
 -- The spine's first three bones give the fit no joint (the module seats the hips and the lower spine from the hip
 -- joints); Spine4, where the carrier's own ragdoll bends, the neck and the head give theirs.
 local joints={}
 for k=1,21 do if s.joints[k]>=0 then check(not joints[s.joints[k]],'joint '..s.joints[k]..' twice') joints[s.joints[k]]=true end end
 check(not joints[7] and not joints[8] and not joints[9] and joints[10] and joints[11] and joints[12],'the spine\'s joints')
 for _,j in ipairs({0,1,2,3,4,5,6,13,14,15,16,17,18,19,20}) do check(joints[j],'joint '..j) end
 near(s.positions[1],0) near(s.positions[3],38) near(s.rotations[4],math.cos(math.rad(11)*.5),1e-6,'the hips\' rotation')
 check(M.PART_OF_BODY[3]==12 and M.PART_OF_BODY[14]==3 and M.BODY_OF_PART[10]==2 and M.BODY_OF_PART[9]==1,'bodies and parts')
 for body=0,17 do check(M.BODY_OF_PART[M.PART_OF_BODY[body]]==body,'body '..body..' and its part') end
 -- What a rig may not be.
 local _,why=M.Skeleton(makeRig(function(r) r.bones[21].physics=-1 end)) check(why and why:find('no body 14'),why)
 _,why=M.Skeleton(makeRig(function(r) r.bones[3].name='ValveBiped.Bip01_Other' end)) check(why and why:find('body 1 is'),why)
 _,why=M.Skeleton(makeRig(function(r) r.bones[2].physics=1 end)) check(why and why:find('body 1'),why)
 _,why=M.Skeleton(makeRig(function(r,i) r.bones[1].parent=i.Spine4 end)) check(why~=nil,'a circle of bones')
 -- Nothing physical may sit above the hips: a root over them that is a body.
 _,why=M.Skeleton(makeRig(function(r)
  table.insert(r.bones,1,{name='ValveBiped.Bip01_R_Foot',parent=-1,physics=17,position={0,0,0},rotation={0,0,0,1}})
  for k=2,#r.bones do r.bones[k].parent=r.bones[k].parent+1 end
  r.bones[26].physics=-1 r.bones[26].name='ValveBiped.Bip01_R_Toe0'
 end))
 check(why=='a body above the hips',tostring(why))
 -- A root over the hips that is no body rides along.
 local rooted=assert(M.Skeleton(makeRig(function(r)
  table.insert(r.bones,1,{name='root',parent=-1,physics=-1,position={0,0,0},rotation={0,0,0,1}})
  for k=2,#r.bones do r.bones[k].parent=r.bones[k].parent+1 end
 end)))
 check(rooted.count==22 and rooted.parts[1]==-1 and rooted.parts[2]==0 and rooted.parents[2]==0,'a root over the hips')
 _,why=M.Skeleton({}) check(why=='no rig',why)
 -- A rig whose bones are not parents first is refused, not laid out wrongly.
 local swapped=makeRig()
 swapped.bones[5],swapped.bones[7]=swapped.bones[7],swapped.bones[5]
 _,why=M.Skeleton(swapped) check(why~=nil,'bones out of order')
end

function scenarios.bind_stand_place()
 local rig=makeRig()
 local bind=assert(M.Bind(rig))
 -- Forward -X, left -Y, up +Z, a right-handed set.
 near(bind.F[1],-1) near(bind.F[2],0) near(bind.L[2],-1) near(bind.U[3],1)
 local cx,cy,cz=bind.L[2]*bind.U[3]-bind.L[3]*bind.U[2],bind.L[3]*bind.U[1]-bind.L[1]*bind.U[3],bind.L[1]*bind.U[2]-bind.L[2]*bind.U[1]
 near(cx,bind.F[1]) near(cy,bind.F[2]) near(cz,bind.F[3])
 near(bind.hips,35,1e-6,'the hips over the ankles') near(bind.ankle,3,1e-6,'the ankles over the ground')
 local stand=M.Stand(bind)
 for _,arm in ipairs({{5,6,7,-1},{9,10,11,1}}) do
  local s,e,h=stand[arm[1]],stand[arm[2]],stand[arm[3]]
  -- The arm hangs: elbow under the shoulder, hand under the elbow, a little out to its own side; lengths kept.
  check(e[3]<s[3]-7 and h[3]<e[3]-7,'the arm hangs')
  check((e[2]-s[2])*arm[4]>0 and math.abs(e[2]-s[2])<2,'a little out')
  local b1,b2=bind.frames[arm[1]],bind.frames[arm[2]]
  local was=math.sqrt((b2[1]-b1[1])^2+(b2[2]-b1[2])^2+(b2[3]-b1[3])^2)
  near(math.sqrt((e[1]-s[1])^2+(e[2]-s[2])^2+(e[3]-s[3])^2),was,1e-4,'the upper arm\'s length')
  near(s[1],b1[1]) near(s[2],b1[2]) near(s[3],b1[3])
  near(e[4]^2+e[5]^2+e[6]^2+e[7]^2,1,1e-5,'a unit rotation')
 end
 -- The rest of the body is the bind pose.
 for _,i in ipairs({0,1,2,3,4,8,12,13,14,15,16,17}) do for k=1,7 do near(stand[i][k],bind.frames[i][k]) end end
 -- The skeleton the engine's body is fitted to: the carrier's with its arms hanging; the carrier's own is untouched.
 local fitted=M.StandSkeleton(bind)
 local s=bind.skeleton
 check(fitted.count==s.count and fitted.parents==s.parents and fitted.parts==s.parts and fitted.joints==s.joints and fitted.physics==s.physics,'the same bones')
 check(#fitted.positions==#s.positions and #fitted.rotations==#s.rotations and fitted.positions~=s.positions,'its own places')
 for body=0,17 do
  local slot=s.slot[body] check(s.physics[slot]==body,'body '..body..' is at its slot')
  local f=({[5]=true,[6]=true,[7]=true,[9]=true,[10]=true,[11]=true})[body] and stand[body] or bind.frames[body]
  for k=1,3 do near(fitted.positions[slot*3-3+k],f[k],1e-9,'body '..body..' place') end
  for k=1,4 do near(fitted.rotations[slot*4-4+k],f[3+k],1e-9,'body '..body..' rotation') end
  for k=1,3 do near(s.positions[slot*3-3+k],bind.frames[body][k],1e-9,'the carrier\'s own skeleton') end
 end
 near(fitted.positions[s.slot[6]*3],stand[6][3]) check(stand[6][3]<bind.frames[6][3]-3,'the forearm hangs lower than the A pose has it')
 -- Placed: the hips over the point, the ground at z, facing the yaw asked for.
 local out=M.Place(bind,stand,100,200,-50,90)
 check(#out==108,'108 numbers')
 near(out[1],100) near(out[2],200) near(out[3],-50+38)
 -- Facing +Y (yaw 90): the left shoulder, on the character's left, is at -X of the hips.
 check(out[5*6+1]<100-3,'the left shoulder at '..out[5*6+1])
 near(out[5*6+2],200,1e-3,'the left shoulder beside the hips')
 -- The feet on the ground height the model has them at.
 near(out[14*6+3],-50+3) near(out[17*6+3],-50+3)
 -- A body's angles are its bind rotation turned with the model: the hips' yaw is their own plus the turn.
 local p,y,r=M.QuatAngles(M.QMul(0,0,math.sin(math.rad(270)*.5),math.cos(math.rad(270)*.5),bind.frames[0][4],bind.frames[0][5],bind.frames[0][6],bind.frames[0][7]))
 near(out[4],p,1e-3) near((out[5]-y+180)%360-180,0,1e-3,'the hips\' yaw') near(out[6],r,1e-3)
 -- The yaw a character faces, from its hips' angles: placed facing 90, it faces 90; facing -120, -120.
 near(M.Facing(bind,out[4],out[5],out[6]),90,1e-3,'facing')
 local turned=M.Place(bind,stand,0,0,0,-120)
 near(M.Facing(bind,turned[4],turned[5],turned[6]),-120,1e-3,'facing')
 -- On its back (the hips pitched a quarter turn about the character's side axis): no facing.
 local s=math.sin(math.rad(45)) local b=bind.frames[0]
 local lx,ly,lz,lw=M.QMul(bind.L[1]*s,bind.L[2]*s,bind.L[3]*s,math.cos(math.rad(45)),b[4],b[5],b[6],b[7])
 check(M.Facing(bind,M.QuatAngles(lx,ly,lz,lw))==nil,'no facing on its back')
 -- A pose between two: the ends are the ends, places go the straight way, turns the short way round.
 local a,c={},{}
 for k=1,108 do a[k]=0 c[k]=0 end
 a[1],a[5]=10,170 c[1],c[5]=20,-170 c[3]=8
 local mid=M.Blend(a,c,.5)
 near(mid[1],15) near(mid[3],4) near(math.abs(mid[5]),180,1e-3,'through 180, not through 0')
 local first,last=M.Blend(a,c,0),M.Blend(a,c,1)
 near(first[1],10) near(first[5],170,1e-3) near(last[1],20) near(last[5],-170,1e-3)
 check(M.Blend(a,c,.5,first)==first,'into the table given')
 -- Angles and quaternions agree both ways.
 for _,a in ipairs({{10,20,30},{-45,170,-120},{80,-95,15}}) do
  local p2,y2,r2=M.QuatAngles(M.AngleQuat(a[1],a[2],a[3]))
  near(p2,a[1],1e-3) near(y2,a[2],1e-3) near(r2,a[3],1e-3)
 end
 local _,why=M.Bind(makeRig(function(r) r.bones[7].position={0,0,38} end)) check(why and why:find('head'),why)
end

function scenarios.soles()
 -- The model's ground from its foot hulls: here 3 under the ankles, at z 0.
 local rig=makeRig()
 local sole,measured=M.Sole(rig) near(sole,0) check(measured==true,'from the hulls')
 local bind=assert(M.Bind(rig)) near(bind.sole,0) near(bind.ankle,3) check(bind.soleMeasured==true,'the bind says so')
 -- A carrier whose bind pose is raised (an NPC carrier's is): the ground rises with it, the ankle's height stays.
 local raised=makeRig(function(r) for _,b in ipairs(r.bones) do b.position[3]=b.position[3]+2.4 end end)
 bind=assert(M.Bind(raised)) near(bind.sole,2.4) near(bind.ankle,3) near(bind.hips,35)
 -- Placed, a raised carrier's feet are where an unraised one's are.
 local out=M.Place(bind,bind.frames,0,0,-50,180) near(out[14*6+3],-50+3) near(out[3],-50+38)
 -- No hull: a little under the lowest bone of the feet (the toe, at 1); a hull that makes no sense: the same.
 local bare=makeRig(function(r) r.bodies=nil end)
 sole,measured=M.Sole(bare) near(sole,1-M.SOLE_UNDER_BONE) check(measured==false,'from the bones')
 bind=assert(M.Bind(bare)) near(bind.ankle,3-(1-M.SOLE_UNDER_BONE))
 local odd=makeRig(function(r) r.bodies[2].hull={{0,0,-30}} r.bodies[3].hull={{0,0,-30}} end)
 sole,measured=M.Sole(odd) near(sole,1-M.SOLE_UNDER_BONE) check(measured==false,'a sole 30 under the ankle is no sole')
 odd=makeRig(function(r) r.bodies[2].hull={{0,0,4}} r.bodies[3].hull={{0,0,4}} end)
 sole,measured=M.Sole(odd) check(measured==false,'a sole over the ankle is no sole')
 -- A root at the ground or a skirt's bone below it is not a foot's bone.
 local rooted=makeRig(function(r) r.bodies=nil r.bones[#r.bones+1]={name='skirt',parent=0,physics=-1,position={0,0,-5},rotation={0,0,0,1}} end)
 sole=M.Sole(rooted) near(sole,1-M.SOLE_UNDER_BONE)
 -- The fit's ankles: near enough is left; the first step is the gap itself, the next a secant step; never past the cap.
 check(M.NextDrop(0,.1)==nil and M.NextDrop(0,-.2)==nil,'near enough')
 near(M.NextDrop(0,2.6),2.6)
 near(M.NextDrop(2.6,-.78,0,2.6),2.0,1e-6,'the secant step')
 near(M.NextDrop(0,30),M.SOLE_MOST) near(M.NextDrop(0,-30),-M.SOLE_MOST)
 check(M.NextDrop(M.SOLE_MOST,5,0,30)==nil,'at the cap it stops')
end

function scenarios.damage()
 local D=M.DMG
 check(M.Kind(D.BULLET)=='shot' and M.Kind(D.BUCKSHOT)=='shot' and M.Kind(D.SNIPER)=='shot' and M.Kind(D.AIRBOAT)=='shot','shots')
 check(M.Kind(D.BLAST)=='blast' and M.Kind(D.BLAST_SURFACE)=='blast' and M.Kind(D.BLAST+D.BULLET)=='blast','blasts first')
 check(M.Kind(D.CLUB)=='blow' and M.Kind(D.SLASH)=='blow','blows')
 check(M.Kind(D.SHOCK)=='shock' and M.Kind(D.ENERGYBEAM)=='shock','shocks')
 check(M.Kind(D.BURN)=='fire' and M.Kind(D.SLOWBURN)=='fire' and M.Kind(D.PLASMA)=='fire','fire')
 check(M.Kind(D.CRUSH)=='crush' and M.Kind(D.VEHICLE)=='crush' and M.Kind(D.PHYSGUN)=='crush','crushing')
 check(M.Kind(D.FALL)=='fall','a fall')
 -- What no body reacts to with its muscles.
 for _,bits in ipairs({0,D.POISON,D.DROWN,D.NERVEGAS,D.RADIATION,D.ACID,D.PARALYZE,D.DISSOLVE,D.DISSOLVE+D.BULLET,D.DIRECT}) do check(M.Kind(bits)==nil,'kind of '..bits) end
 check(M.Kind(nil)==nil and M.Kind('x')==nil,'no bits')
 -- A bullet that also never gibs or prevents physics force is still a shot.
 check(M.Kind(D.BULLET+D.PREVENT_PHYSICS_FORCE+D.REMOVENORAGDOLL)=='shot','flags beside the kind')
 -- Health on the engine's scale: full is 200, the knockdown share is 100, a living character never under 50, dead 0.
 near(M.EngineHealth(40,40,.35),200) near(M.EngineHealth(14,40,.35),100) near(M.EngineHealth(0,40,.35),0) near(M.EngineHealth(-5,40,.35),0)
 local last=0
 for health=1,40 do
  local e=M.EngineHealth(health,40,.35)
  check(e>last,'more health, more engine health') last=e
  check(e>=50 and e<=200,'in range')
  check((health/40>=.35)==(e>=100),'on its feet from the knockdown share up ('..health..': '..e..')')
 end
 near(M.EngineHealth(1,40,0),100+100/40,1e-6,'no knockdown share: always on its feet')
 check(M.EngineHealth(60,40,.35)==200,'more than full is full')
 check(M.EngineHealth(10,0,.35)==200,'no full health: what it has is full')
 check(M.EngineHealth(10,100,2)<100,'a share over the top is capped')
 -- A 9 mm round's damage force (about 670) is about 17 newton seconds; none gives one from the damage.
 near(M.ShotPush(670,5,1),17.018,1e-3) near(M.ShotPush(0,25,1),30,1e-6) near(M.ShotPush(670,5,2),34.036,1e-3)
 check(M.ShotPush(1e7,5,1)==M.PUSH_MAX and M.ShotPush(2,5,1)==M.PUSH_MIN,'limits')
 check(M.ShotPush(670,5,0)==0,'no force, no push')
 check(M.BlowImpulse(0,10,1)==45 and M.BlowImpulse(1e7,10,1)==M.BLOW_MAX and M.BlowImpulse(100,10,1)==M.BLOW_MIN,'a blow\'s limits')
 near(M.BlowImpulse(2500,1,1),63.5,1e-3) near(M.BlowImpulse(2500,1,.5),31.75,1e-3)
 local radius,speed=M.Blast(100,80,1)
 near(radius,80*1.6,1e-3,'a blast reaches past the body') near(speed,15/.0254,1e-2,'a grenade at 15 m/s')
 radius,speed=M.Blast(5,10,1) near(radius,3/.0254,1e-2) near(speed,3.6/.0254,1e-2)
 radius,speed=M.Blast(1000,2000,1) near(radius,9/.0254,1e-2) near(speed,18/.0254,1e-2)
end

function scenarios.ground()
 local x0,y0=M.PatchOrigin(103,-47,10,25)
 near(x0,-20) near(y0,-170)
 -- A body anywhere in a cell gets the same sample points; the body is in the patch's middle.
 for dx=-4.9,4.9,2.45 do local a,b=M.PatchOrigin(100+dx,-50+dx,10,25) near(a,-20) near(b,-170) end
 check(x0%10==0 and y0%10==0,'on the grid')
 near(x0+120,100,6,'the middle')
 local patch={x0=-20,y0=-170,cell=10,cells=25,top=60,at=100}
 check(M.PatchStale(nil,0,0,0,0)==true,'no patch')
 check(not M.PatchStale(patch,100,-50,40,100.5),'in the middle, just made')
 -- Out of the middle half, either way.
 check(M.PatchStale(patch,100-61,-50,40,100.5) and M.PatchStale(patch,100+61,-50,40,100.5) and M.PatchStale(patch,100,-50+61,40,100.5),'near an edge')
 check(not M.PatchStale(patch,100-59,-50,40,100.5),'still inside')
 -- Hips that rise near the height the samples started from, or drop far under it.
 check(M.PatchStale(patch,100,-50,51,100.5),'risen') check(not M.PatchStale(patch,100,-50,49,100.5),'not yet')
 check(M.PatchStale(patch,100,-50,19,100.5),'dropped') check(not M.PatchStale(patch,100,-50,21,100.5),'not yet')
 -- Too old.
 check(M.PatchStale(patch,100,-50,40,102.5),'old') check(not M.PatchStale(patch,100,-50,40,104,5),'kept longer on request')
end

local function state(values) local s={} for i=1,34 do s[i]=0 end for name,v in pairs(values or {}) do s[M.S[name]]=v end return s end
function scenarios.decide()
 local o={settle=.7,least=.8,rise=6,limp=12,quiet=1.5}
 -- A character on its feet and steady is handed back, but not at once and not while it still moves.
 local st={kind='npc',phase='react',born=0,phaseAt=0,upright=1}
 local standing=state({balancing=1,settled=1})
 check(M.Decide(st,standing,.5,o)==nil,'not before the least time')
 check(M.Decide(st,standing,.9,o)=='handback','steady')
 st.hitAt=.6 check(M.Decide(st,standing,1.0,o)==nil,'hit a moment ago') check(M.Decide(st,standing,1.4,o)=='handback','settled after the hit')
 st.upright=.5 check(M.Decide(st,standing,2,o)==nil,'crouched low')
 st.upright=1
 check(M.Decide(st,state({balancing=1,settled=1,fallen=1}),2,o)==nil,'fallen')
 check(M.Decide(st,state({settled=1}),2,o)==nil,'not balancing')
 -- Not settled by the engine's word, but slow for long enough.
 st.quietAt=nil
 check(M.Decide(st,state({balancing=1,velX=5}),3,o)==nil,'slow since now') check(M.Decide(st,state({balancing=1,velX=5}),3.8,o)=='handback','slow long enough')
 check(M.Decide(st,state({balancing=1,velX=50}),4,o)==nil and st.quietAt==nil,'moving again')
 -- A ragdoll brought to life is never handed back.
 local dummy={kind='dummy',phase='react',born=0,phaseAt=0,upright=1}
 check(M.Decide(dummy,standing,5,o)==nil,'a dummy stays')
 -- Lying still long enough (the engine's word): helped up; up: on its feet with a fresh agent.
 check(M.Decide(dummy,state({fallen=1,getUp=1}),5,o)=='rise' and M.Decide(st,state({fallen=1,getUp=1}),5,o)=='rise','due to get up')
 local rising={kind='npc',phase='rise',born=0,phaseAt=10,upright=.3}
 check(M.Decide(rising,state({fallen=1}),11,o)==nil,'on its way up')
 rising.upright=.9 check(M.Decide(rising,state({fallen=1}),11.5,o)=='risen','up, whatever the fallen flag says')
 rising.upright=.3 check(M.Decide(rising,state({fallen=1}),16.1,o)=='rise_failed','it took too long')
 rising.upright=M.RISEN-.01 check(M.Decide(rising,state({fallen=1}),11.5,o)==nil,'not yet up')
 check(M.Decide(rising,state({fallen=1,getUp=1}),11.5,o)==nil,'no second get-up while it is helped up')
 -- A limp body is let go when the engine says it rests, when it has lain slow, or at the latest after the limit.
 local limp={kind='corpse',phase='limp',born=0,phaseAt=30}
 check(M.Decide(limp,state({velZ=-200}),30.5,o)==nil,'falling')
 check(M.Decide(limp,state({resting=1,velZ=-200}),30.5,o)=='release','the engine says it rests')
 check(M.Decide(limp,state({}),31,o)==nil and M.Decide(limp,state({}),32.4,o)==nil and M.Decide(limp,state({}),32.6,o)=='release','slow for a while')
 limp.quietAt=nil
 check(M.Decide(limp,state({velX=100}),42.5,o)=='release','the limit')
 -- A limp body never gets up and is never handed back.
 check(M.Decide({kind='npc',phase='limp',born=0,phaseAt=0,upright=1},state({balancing=1,settled=1,getUp=1,velX=100}),5,o)==nil,'limp stays limp')
 -- A fault ends everything.
 for _,phase in ipairs({'react','rise','limp'}) do check(M.Decide({kind='npc',phase=phase,born=0,phaseAt=0},state({broken=1}),1,o)=='fault',phase) end
end

-- The game ----------------------------------------------------------------------------------------------------------
-- A made-up game for active.lua: the API it uses, a clock, entities with physical bodies, and the engine's module
-- as a recorder.
local function game(realm,installed)
 local w={hooks={},timers={},net={},cvars={},callbacks={},globals={},required=0,now=10,entities={},created={},calls={},removed={}}
 SERVER,CLIENT=realm=='server',realm=='client'
 FCVAR_ARCHIVE,FCVAR_REPLICATED=128,8192
 MASK_SOLID_BRUSHONLY,SOLID_BSP,SOLID_NONE,SOLID_VPHYSICS,SOLID_BBOX=1,1,0,6,2
 MOVETYPE_VPHYSICS,MOVETYPE_NONE,MOVETYPE_STEP,MOVETYPE_NOCLIP,OBS_MODE_NONE=6,0,3,8,0
 COLLISION_GROUP_DEBRIS,DMG_REMOVENORAGDOLL=1,4194304
 HITGROUP_HEAD,HITGROUP_CHEST,HITGROUP_STOMACH,HITGROUP_LEFTARM,HITGROUP_RIGHTARM,HITGROUP_LEFTLEG,HITGROUP_RIGHTLEG=1,2,3,4,5,6,7
 NULL={IsValid=function() return false end}
 bit=bit or require('bit')
 local vmeta={}
 vmeta.__index=vmeta
 function Vector(x,y,z) return setmetatable({x=x or 0,y=y or 0,z=z or 0},vmeta) end
 vmeta.__add=function(a,b) return Vector(a.x+b.x,a.y+b.y,a.z+b.z) end
 vmeta.__sub=function(a,b) return Vector(a.x-b.x,a.y-b.y,a.z-b.z) end
 vmeta.__mul=function(a,b) if type(b)=='number' then return Vector(a.x*b,a.y*b,a.z*b) end return Vector(a*b.x,a*b.y,a*b.z) end
 vmeta.__unm=function(a) return Vector(-a.x,-a.y,-a.z) end
 function vmeta:SetUnpacked(x,y,z) self.x,self.y,self.z=x,y,z end
 function vmeta:Length() return math.sqrt(self.x^2+self.y^2+self.z^2) end
 function vmeta:LengthSqr() return self.x^2+self.y^2+self.z^2 end
 function vmeta:Distance(o) return (self-o):Length() end
 function vmeta:DistToSqr(o) return (self-o):LengthSqr() end
 function vmeta:IsZero() return self.x==0 and self.y==0 and self.z==0 end
 function vmeta:GetNormalized() local l=self:Length() if l<1e-9 then return Vector() end return Vector(self.x/l,self.y/l,self.z/l) end
 local ameta={}
 ameta.__index=ameta
 function Angle(p,y,r) return setmetatable({p=p or 0,y=y or 0,r=r or 0},ameta) end
 function ameta:SetUnpacked(p,y,r) self.p,self.y,self.r=p,y,r end
 angle_zero=Angle()
 function IsValid(e) return e~=nil and e~=NULL and e.valid==true end
 function istable(t) return type(t)=='table' end
 math.Clamp=function(v,a,b) return math.max(a,math.min(b,v)) end
 math.Rand=function(a,b) return (a+b)/2 end
 function CurTime() return w.now end
 function SysTime() return w.now end
 function ErrorNoHalt(text) w.errors=(w.errors or '')..text end
 engine={TickInterval=function() return .015 end}
 local function convar(name,default)
  if w.cvars[name]==nil then w.cvars[name]=tostring(default) end
  return {GetString=function() return w.cvars[name] end,GetBool=function() return (tonumber(w.cvars[name]) or 0)~=0 end,GetInt=function() return math.floor(tonumber(w.cvars[name]) or 0) end,GetFloat=function() return tonumber(w.cvars[name]) or 0 end}
 end
 function CreateConVar(name,default) return convar(name,default) end
 function GetConVar(name) if w.cvars[name]==nil then w.cvars[name]='0' end return convar(name,'0') end
 cvars={AddChangeCallback=function(name,f) w.callbacks[name]=f end}
 function w.set(name,value) local old=w.cvars[name] w.cvars[name]=tostring(value) if w.callbacks[name] then w.callbacks[name](name,old,tostring(value)) end end
 hook={Add=function(event,id,f) w.hooks[event]=w.hooks[event] or {} w.hooks[event][id]=f end,
  Remove=function(event,id) if w.hooks[event] then w.hooks[event][id]=nil end end,
  Run=function(event,...) w.ran=w.ran or {} w.ran[#w.ran+1]={event,...} for _,f in pairs(w.hooks[event] or {}) do local r=f(...) if r~=nil then return r end end end}
 function w.hookCount(id) local n=0 for _,t in pairs(w.hooks) do if t[id] then n=n+1 end end return n end
 timer={Simple=function(delay,f) w.timers[#w.timers+1]={at=w.now+delay,f=f} end,Create=function() end,Remove=function() end}
 function w.advance(seconds)
  w.now=w.now+seconds
  local due=w.timers w.timers={}
  for _,t in ipairs(due) do if t.at<=w.now then t.f() else w.timers[#w.timers+1]=t end end
 end
 net={Start=function(name) w.net[#w.net+1]={name} end,WriteBool=function(v) local m=w.net[#w.net] m[#m+1]=v end,Broadcast=function() end,
  Receive=function(name,f) w.receive=w.receive or {} w.receive[name]=f end,ReadBool=function() return w.incoming end,WriteEntity=function() end,ReadEntity=function() end}
 util={AddNetworkString=function(name) w.strings=w.strings or {} w.strings[name]=true end,
  IsBinaryModuleInstalled=function(name) w.asked=name return installed==true end,
  TraceLine=function(t) w.traces=(w.traces or 0)+1 local r=t.output r.StartSolid=false r.Hit=true r.HitPos=Vector(t.start.x,t.start.y,w.ground or 0) return r end}
 function SetGlobal2String(name,value) w.globals[name]=value end
 function GetGlobal2String(name,default) return w.globals[name] or default end
 function SafeRemoveEntityDelayed(e,delay) timer.Simple(delay,function() if e.valid then w.removed[#w.removed+1]=e e.valid=false end end) end
 gamemode={Call=function() end}
 properties={Add=function(name,t) w.properties=w.properties or {} w.properties[name]=t end}
 function LocalPlayer() return NULL end
 function print() end
 -- Entities.
 local function physical(ent,i,x,y,z)
  local p={valid=true,pos=Vector(x,y,z),ang=Angle(0,0,0),motion=true,vel=Vector(),placed=0}
  function p:GetPos() return Vector(self.pos.x,self.pos.y,self.pos.z) end
  function p:GetAngles() return Angle(self.ang.p,self.ang.y,self.ang.r) end
  function p:SetPos(v) self.pos=Vector(v.x,v.y,v.z) self.placed=self.placed+1 end
  function p:SetAngles(a) self.ang=Angle(a.p,a.y,a.r) end
  function p:GetVelocity() return self.vel end
  function p:EnableMotion(on) self.motion=on end
  function p:IsMotionEnabled() return self.motion end
  function p:Wake() self.woken=(self.woken or 0)+1 end
  function p:SetVelocityInstantaneous(v) self.vel=Vector(v.x,v.y,v.z) end
  function p:SetAngleVelocityInstantaneous(v) self.spin=Vector(v.x,v.y,v.z) end
  function p:WorldToLocalVector(v) return v end
  return p
 end
 function w.entity(class,fields)
  local e={valid=true,class=class,nw={},pos=Vector(0,0,0),ang=Angle(0,0,0),health=0,solid=true,move=MOVETYPE_STEP,nodraw=false,conditions={}}
  for k,v in pairs(fields or {}) do e[k]=v end
  function e:GetClass() return self.class end
  function e:EntIndex() return self.index or 1 end
  function e:IsRagdoll() return self.class=='prop_ragdoll' end
  function e:IsNPC() return self.class:sub(1,4)=='npc_' end
  function e:IsPlayer() return false end function e:IsWorld() return false end function e:IsWeapon() return false end function e:IsVehicle() return false end
  function e:GetNW2Bool(k,d) local v=self.nw[k] if v==nil then return d end return v end
  function e:GetNW2String(k,d) return self.nw[k] or d end
  function e:GetNW2Int(k,d) return self.nw[k] or d end
  function e:SetNW2Bool(k,v) self.nw[k]=v end function e:SetNW2String(k,v) self.nw[k]=v end function e:SetNW2Int(k,v) self.nw[k]=v end function e:SetNW2Entity(k,v) self.nw[k]=v end
  function e:GetPhysicsObjectCount() return self.bodies and 18 or 0 end
  function e:GetPhysicsObjectNum(i) return self.bodies and self.bodies[i] end
  function e:TranslatePhysBoneToBone(i) return i end
  function e:GetBoneMatrix(i) local b=BONES[1] return {GetTranslation=function() return Vector(self.pos.x,self.pos.y,self.pos.z+38-i) end,GetAngles=function() return Angle(0,i,0) end} end
  function e:GetPos() return Vector(self.pos.x,self.pos.y,self.pos.z) end function e:SetPos(v) self.pos=Vector(v.x,v.y,v.z) end
  function e:GetAngles() return self.ang end function e:SetAngles(a) self.ang=a end
  function e:GetVelocity() return self.velocity or Vector() end
  function e:GetModel() return 'models/carrier.mdl' end function e:SetModel() end function e:GetSkin() return 0 end function e:SetSkin() end
  function e:GetBodyGroups() return {} end function e:Spawn() self.spawned=true end function e:Activate() end
  function e:Remove() self.valid=false w.removed[#w.removed+1]=self for _,f in pairs(w.hooks.EntityRemoved or {}) do f(self) end end
  function e:Health() return self.health end function e:GetMaxHealth() return self.full or self.health end
  function e:GetParent() return NULL end
  function e:IsSolid() return self.solid end function e:SetNotSolid(v) self.solid=not v end function e:GetSolid() return self.solid and SOLID_BBOX or SOLID_NONE end
  function e:GetMoveType() return self.move end function e:SetMoveType(m) self.move=m end
  function e:GetNoDraw() return self.nodraw end function e:SetNoDraw(v) self.nodraw=v end function e:DrawShadow(v) self.shadow=v end
  function e:SetCondition(c) self.conditions[#self.conditions+1]=c end
  function e:GetActiveWeapon() return NULL end
  function e:SetCollisionGroup(g) self.group=g end
  function e:EyePos() return Vector(self.pos.x,self.pos.y,self.pos.z+60) end
  function e:WorldSpaceCenter() return Vector(self.pos.x,self.pos.y,self.pos.z+30) end
  function e:TakeDamageInfo(d) w.passed=(w.passed or 0)+1
   for _,f in pairs(w.hooks.EntityTakeDamage or {}) do f(self,d) end
   if not self.immune then self.health=self.health-d.amount end
   if self.health<=0 and self.valid and not self.dead then self.dead=true for _,f in pairs(w.hooks.OnNPCKilled or {}) do f(self) end end
   for _,f in pairs(w.hooks.PostEntityTakeDamage or {}) do f(self,d,not self.immune) end
  end
  w.entities[#w.entities+1]=e
  return e
 end
 function w.ragdoll(fields)
  local e=w.entity('prop_ragdoll',fields) e.bodies={}
  for i=0,17 do e.bodies[i]=physical(e,i,e.pos.x,e.pos.y,e.pos.z+38-i) end
  e.asset='asset'
  return e
 end
 ents={Create=function(class) local e=class=='prop_ragdoll' and w.ragdoll() or w.entity(class) w.created[#w.created+1]=e return e end,
  FindInSphere=function() return w.nearby or {} end}
 function w.damage(amount,kind,force)
  local d={amount=amount,kind=kind or M.DMG.BULLET,force=force or Vector(700,0,0),position=Vector(1,2,3)}
  function d:GetDamage() return self.amount end function d:GetDamageType() return self.kind end function d:SetDamageType(k) self.kind=k end
  function d:GetDamageForce() return self.force end function d:GetDamagePosition() return self.position end
  function d:GetAttacker() return NULL end function d:GetInflictor() return NULL end
  return d
 end
 -- The Hotloader around it.
 local rig=makeRig()
 mmdhl={IsMMD=function(e) return e.asset~=nil end,GetRig=function(e) return e.asset and rig or nil end,L=function(k) return k end,
  InheritCorpse=function(source,corpse) corpse.asset=source.asset corpse.inherited=source end,
  anatomy={Untrack=function(e) w.untracked=e end}}
 -- The engine's module: every call recorded, a pose that lifts the body an inch a step.
 local N={VERSION='0.1.0'}
 local function record(name,...) w.calls[#w.calls+1]={name,...} end
 function w.called(name) local n=0 for _,c in ipairs(w.calls) do if c[1]==name then n=n+1 end end return n end
 function w.last(name) for i=#w.calls,1,-1 do if w.calls[i][1]==name then return w.calls[i] end end end
 local simple={'Close','Switches','FreeBody','Free','Renew','World','Boxes','Send','Push','Velocity','Explosion','Melee','Flinch','Fire','Tase','Balance','CatchFall','HighFall','Relax','Dead','StopTask','Strength','Reactions','Override','Hold','Follow','Incoming','Rise','Leash','Unleash','Water'}
 for _,name in ipairs(simple) do N[name]=function(...) record(name,...) return true end end
 N.Open=function(...) record('Open',...) w.open=true return true,157,100 end
 N.Info=function() return w.open,0,0,0 end
 -- A body's soles: w.soleGap over the model's as fitted, lower by w.soleGain (1.3) of the drop asked for.
 N.Body=function(...)
  record('Body',...) w.bodyId=(w.bodyId or 6)+1
  local drop=select(12,...) or 0
  return w.bodyId,1,40,w.soleLow and w.soleLow(drop) or (w.soleGap or 0)-(w.soleGain or 1.3)*drop
 end
 N.Spawn=function(...) record('Spawn',...) if w.refuseSpawn then return false,w.refuseSpawn end w.spawned=(w.spawned or 0)+1 return 100+w.spawned end
 N.Step=function(dt) record('Step',dt) w.steps=(w.steps or 0)+1 return 1 end
 N.Pose=function(id,out) for i=0,17 do local k=i*6 out[k+1],out[k+2],out[k+3],out[k+4],out[k+5],out[k+6]=5+i,6,100+(w.steps or 0)-i,1,2,3 end return true end
 N.Motion=function(id,out) for k=1,108 do out[k]=k end return true end
 N.State=function(id,out,after) w.getUpAfter=after local s=w.state or {} for i=1,34 do out[i]=s[i] or 0 end return true end
 N.Shot=function(...) record('Shot',...) return 10 end
 N.NearestPart=function(...) record('NearestPart',...) return w.part or 10 end
 N.Broken=function() return 'a made-up fault' end
 N.Events=function() return {} end
 package.loaded.nldelirium=nil
 function require(name) w.required=w.required+1 check(name=='nldelirium','require '..tostring(name)) if not installed then error('module not found') end nldelirium=N return N end
 nldelirium=nil
 function include(path) return dofile(folder..'/'..path:gsub('^mmdhl/','')) end
 w.N=N
 w.M=dofile(folder..'/active.lua')
 w.M=mmdhl.active
 return w
end

function scenarios.soles_fitted()
 -- In the game: the body is made again with its ankles lower until its soles are the model's, and the bodies tried
 -- before are freed.
 local w=game('server',true)
 w.soleGap=2.6
 w.set('mmdhl_active_ragdoll',1)
 local rag=w.ragdoll()
 check(w.M.Wake(rag,NULL)==true,'brought to life')
 check(w.called('Body')==3 and w.called('FreeBody')==2,'three bodies tried, two freed: '..w.called('Body')..', '..w.called('FreeBody'))
 local drops={} for _,c in ipairs(w.calls) do if c[1]=='Body' then drops[#drops+1]=c[13] end end
 near(drops[1],0) near(drops[2],2.6) near(drops[3],2.0,1e-6,'the third try')
 check(w.last('Spawn')[2]==9,'the last body is the one driven')
 -- The soles already right: one body.
 w=game('server',true)
 w.set('mmdhl_active_ragdoll',1)
 check(w.M.Wake(w.ragdoll(),NULL)==true and w.called('Body')==1 and w.called('FreeBody')==0,'one body')
 -- Soles that do not answer the drop at all: it stops at the cap. Soles that answer it crookedly: at the tries allowed.
 w=game('server',true)
 w.soleGap=5 w.soleGain=0
 w.set('mmdhl_active_ragdoll',1)
 check(w.M.Wake(w.ragdoll(),NULL)==true and w.called('Body')==3 and w.last('Body')[13]==M.SOLE_MOST,'stopped at the cap')
 w=game('server',true)
 w.soleLow=function(drop) return 5-drop*drop/2 end
 w.set('mmdhl_active_ragdoll',1)
 check(w.M.Wake(w.ragdoll(),NULL)==true and w.called('Body')==M.SOLE_TRIES and w.called('FreeBody')==M.SOLE_TRIES-1,'no more than the tries allowed')
end

function scenarios.off_is_inert()
 for _,realm in ipairs({'server','client'}) do
  local w=game(realm,true)
  check(w.cvars.mmdhl_active_ragdoll=='0','off by default')
  check(w.required==0 and nldelirium==nil,'the module is not loaded while off ('..realm..')')
  check(w.hookCount('MMDHL.Active')==(realm=='client' and 1 or 0),'no hook but the client\'s one-off read')
  check(#w.timers==0 and #w.net==0 and next(w.calls)==nil and w.properties==nil,'no timer, message, call or menu entry')
  check(w.M.active==false,'inactive')
  for _,d in ipairs(w.M.SETTINGS) do check(w.cvars[d[1]]==d[2],d[1]) check(d[1]:find('^mmdhl_active_ragdoll_'),d[1]) end
  check(w.cvars.mmdhl_active_ragdoll_npcs=='2','every hit by default, as the user chose')
 end
 -- The client's one-off read removes itself.
 local w=game('client',true)
 w.hooks.InitPostEntity['MMDHL.Active']()
 check(w.hookCount('MMDHL.Active')==0 and w.M.active==false and w.properties==nil,'read once, still off')
end

function scenarios.switch()
 -- No module in the game: the switch stays without effect, with a word for the settings page and no error.
 local w=game('server',false)
 w.set('mmdhl_active_ragdoll',1)
 check(w.M.active==false and w.hookCount('MMDHL.Active')==0 and w.globals.MMDHLActiveStatus=='no_module','no module: '..tostring(w.globals.MMDHLActiveStatus))
 check(w.asked=='nldelirium' and w.required==0 and w.errors==nil,'asked, not loaded, no error')
 -- With it: opened, the hooks on, the clients told; off: everything let go and closed.
 w=game('server',true)
 w.set('mmdhl_active_ragdoll',1)
 check(w.M.active==true and w.required==1 and w.called('Open')==1 and w.globals.MMDHLActiveStatus=='on','on')
 check(w.hookCount('MMDHL.Active')==12,'12 hooks, got '..w.hookCount('MMDHL.Active'))
 check(w.hooks.Think==nil or w.hooks.Think['MMDHL.Active']==nil,'no frame hook')
 check(w.net[1][1]=='mmdhl_active' and w.net[1][2]==true,'the clients are told')
 check(w.properties.mmdhl_active_wake and w.properties.mmdhl_active_rest,'the right-click entries')
 local switches=w.last('Switches') check(switches[2]==true and switches[3]==false and switches[4]==true,'the step limit on, the engine\'s head shot rule off')
 w.set('mmdhl_active_ragdoll_step_limit',0) check(w.last('Switches')[2]==false,'a switch follows its setting')
 w.set('mmdhl_active_ragdoll',0)
 check(w.M.active==false and w.hookCount('MMDHL.Active')==0 and w.called('Close')==1 and w.globals.MMDHLActiveStatus=='off','off')
 check(w.net[#w.net][2]==false,'the clients are told')
 -- On again: the module is not required twice, the engine is opened again.
 w.set('mmdhl_active_ragdoll',1)
 check(w.required==1 and w.called('Open')==2 and w.M.active,'opened again')
 -- A client: told by the server, it registers the entries; they show only while the server says the engine runs.
 local c=game('client',true)
 c.incoming=true c.receive.mmdhl_active()
 check(c.M.active and c.properties.mmdhl_active_wake,'the client\'s entries')
 local rag=c.ragdoll() rag.nw.MMDHLNativeBodyCount=18
 local wake=c.properties.mmdhl_active_wake
 check(wake.Filter(wake,rag,NULL)==false,'not while the engine is not running')
 c.globals.MMDHLActiveStatus='on' check(wake.Filter(wake,rag,NULL)==true,'offered')
 rag.nw.MMDHLActiveDriven=true check(wake.Filter(wake,rag,NULL)==false,'not on a driven body')
 local rest=c.properties.mmdhl_active_rest
 check(rest.Filter(rest,rag,NULL)==false,'Put down only on a ragdoll brought to life') rag.nw.MMDHLActiveKind='dummy' check(rest.Filter(rest,rag,NULL)==true,'Put down')
 rag.nw.MMDHLPhysicsTestCopy=true check(rest.Filter(rest,rag,NULL)==false,'not the physics editor\'s copy')
 check(c.required==0,'a client never loads the module')
end

function scenarios.ragdoll()
 local w=game('server',true)
 w.set('mmdhl_active_ragdoll',1)
 local A=w.M
 local rag=w.ragdoll({pos=Vector(50,60,70)})
 check(A.Wake(w.entity('prop_physics'),NULL)==false,'not a prop')
 check(A.Wake(rag,NULL)==true,'brought to life')
 check(w.called('Body')==1 and w.called('Spawn')==1 and w.called('World')==1 and w.called('Balance')==1,'a body, an actor, its ground, its balance')
 check(w.untracked==rag,'the collision joints let go of it')
 check(rag.nw.MMDHLActiveDriven==true and rag.nw.MMDHLActiveKind=='dummy' and rag.MMDHLActive==true,'marked')
 for i=0,17 do check(rag.bodies[i].motion==false,'body '..i..' is placed, not simulated') end
 local body=w.last('Body')
 check(#body[2]==21 and #body[3]==63 and body[8]==2,'the carrier\'s skeleton at the size the engine picks')
 -- Fitted with its arms hanging: the left forearm (the carrier's eleventh bone) lower than its A pose has it (45).
 check(body[3][11*3]<45-3 and body[3][5*3]==45,'arms hanging, the spine as it is: '..body[3][11*3])
 local spawn=w.last('Spawn')
 check(spawn[2]==7 and #spawn[3]==108 and #spawn[4]==108 and spawn[5]==.015,'where the bodies are and were')
 near(spawn[3][1],50) near(spawn[3][3],108) near(spawn[3][6*17+3],108-17)
 local world=w.last('World')
 check(world[10]==25 and world[11]==25 and #world[12]==625 and w.traces==625,'a patch of 25 by 25 heights')
 check(A.Wake(rag,NULL)==true and w.called('Spawn')==1,'twice is once')
 -- A tick: the engine steps, and the bodies are where it has them.
 w.hooks.Tick['MMDHL.Active']()
 check(w.called('Step')==1,'one step call a tick')
 near(rag.bodies[0].pos.z,101) near(rag.bodies[17].pos.x,22) near(rag.bodies[3].ang.y,2)
 for i=0,17 do check(rag.bodies[i].motion==false and rag.bodies[i].placed==1,'placed once') end
 check(w.getUpAfter==2,'the get-up time is the setting')
 -- A body something set moving again (the physics gun unfreezes what it grabs) is placed, not simulated; and a driven
 -- body is not picked up by hand.
 rag.bodies[5].motion=true
 w.hooks.Tick['MMDHL.Active']()
 check(rag.bodies[5].motion==false and rag.bodies[5].placed==2,'still placed')
 check(w.hooks.AllowPlayerPickup['MMDHL.Active'](NULL,rag)==false and w.hooks.AllowPlayerPickup['MMDHL.Active'](NULL,w.ragdoll())==nil,'not picked up by hand while driven')
 check(w.hooks.OnPhysgunFreeze['MMDHL.Active'](NULL,NULL,rag)==false,'not frozen by the physics gun while driven')
 -- A second carrier of the same rig shares the engine's body.
 local other=w.ragdoll({pos=Vector(500,0,0)})
 check(A.Wake(other,NULL) and w.called('Body')==1 and w.called('Spawn')==2,'one body a carrier')
 -- The most at once.
 w.set('mmdhl_active_ragdoll_max',2)
 check(A.Wake(w.ragdoll(),NULL)==false,'no third body')
 -- A shot: the engine's reaction with the health it has left; health 100, 40 damage, knockdown 35 %.
 local d=w.damage(40)
 w.hooks.EntityTakeDamage['MMDHL.Active'](rag,d)
 local shot=w.last('Shot')
 near(shot[9],100+100*(.6-.35)/.65,1e-3,'60 of 100 left') near(shot[10],700*.0254,1e-3,'the bullet\'s push') check(shot[11]=='POWERFUL_WEAPON','a hard hit')
 -- Poison is nothing to its muscles.
 w.hooks.EntityTakeDamage['MMDHL.Active'](rag,w.damage(1000,M.DMG.POISON))
 check(w.called('Shot')==1,'no reaction to poison')
 -- Fallen and lying still (the engine's word): helped up by the chest; up, it gets a fresh agent standing where it
 -- hangs, and the picture is faded from the hanging pose to the engine's.
 local S=M.S
 w.state={[S.fallen]=1,[S.getUp]=1}
 w.hooks.Tick['MMDHL.Active']()
 local leash=w.last('Leash')
 check(leash and leash[3]==10 and A.Driven()[other].phase=='rise','a leash on the chest: '..tostring(A.Driven()[other].phase))
 near(leash[9],0+45+2,1e-3,'reeled to where the chest is when it stands, over the ground')
 check(w.called('Renew')==0,'not up yet')
 -- The harness's pose has the hips at 100 and more over the ground: up. The ground under where it hangs now is 7
 -- higher than where it lay: it is stood on that.
 w.state={[S.fallen]=1}
 w.ground=7
 w.advance(.5) w.hooks.Tick['MMDHL.Active']()
 w.ground=nil
 local renew=w.last('Renew')
 check(renew and #renew[3]==108 and A.Driven()[other].phase=='react','a fresh agent: '..tostring(A.Driven()[other].phase))
 near(renew[3][1],5) near(renew[3][2],6) near(renew[3][3],7+38,1e-3,'standing on the ground under where it hangs')
 check(w.last('Balance')[2]==renew[2],'which balances')
 -- Held by the chest where it stands for a moment, then let go.
 local hold=w.last('Leash')
 check(hold[2]==renew[2] and hold[3]==10 and hold[10]==w.M.STEADY_REACH,'a short leash on the chest')
 near(hold[6],7+45,1e-3,'at the chest\'s standing height') near(hold[9],7+45,1e-3)
 local unleashed=w.called('Unleash')
 local placedBefore=other.bodies[0].placed
 w.advance(w.M.BLEND_TIME/2) w.hooks.Tick['MMDHL.Active']()
 check(other.bodies[0].placed==placedBefore+1,'placed')
 local z=other.bodies[0].pos.z
 check(z>100 and z<100+w.steps,'the picture is between the pose it hung in and the engine\'s: '..z)
 w.advance(w.M.BLEND_TIME) w.hooks.Tick['MMDHL.Active']()
 near(other.bodies[0].pos.z,100+w.steps,1e-6,'then the engine\'s')
 check(w.called('Unleash')==unleashed,'still held')
 w.advance(w.M.STEADY_TIME) w.hooks.Tick['MMDHL.Active']()
 check(w.called('Unleash')>unleashed,'let go once it has had its moment')
 w.state=nil
 -- A shot to the head kills a ragdoll brought to life, whatever it has left.
 w.part=12 w.hooks.EntityTakeDamage['MMDHL.Active'](rag,w.damage(1))
 check(w.last('Shot')[9]==0 and w.last('Dead')[3]==true,'a head shot')
 -- Dead: limp, then let go once it lies slow: Source's ragdoll again, moving as the engine had it.
 w.advance(1) w.hooks.Tick['MMDHL.Active']()
 check(rag.nw.MMDHLActiveDriven==true,'still driven while it falls')
 w.advance(2) w.hooks.Tick['MMDHL.Active']()
 check(rag.nw.MMDHLActiveDriven==false and rag.MMDHLActive==nil,'let go')
 for i=0,17 do check(rag.bodies[i].motion==true,'simulated again') end
 near(rag.bodies[1].vel.x,7) near(rag.bodies[1].spin.z,12)
 check(w.called('Free')==1,'its actor is freed')
 -- Put down: limp at once (the behaviours stop first), let go when it lies.
 check(A.Rest(other)==true and w.called('Relax')>=1 and w.last('Send')[3]=='stopAllBehaviours','put down')
 check(A.Rest(rag)==false,'not a driven body')
 -- A body removed while driven is forgotten; the switch off lets every body go.
 local third=w.ragdoll() w.set('mmdhl_active_ragdoll_max',6) check(A.Wake(third,NULL))
 local freed=w.called('Free')
 third:Remove()
 check(A.Driven()[third]==nil and w.called('Free')==freed+1,'forgotten, its actor freed')
 -- And its place is free again: with room for two (the other one still driven), a new one is taken, a second is not.
 w.set('mmdhl_active_ragdoll_max',2)
 local fourth=w.ragdoll() check(A.Wake(fourth,NULL)==true,'its place is free again')
 check(A.Wake(w.ragdoll(),NULL)==false,'and only its place')
 fourth:Remove()
 w.set('mmdhl_active_ragdoll_max',6)
 w.set('mmdhl_active_ragdoll',0)
 check(next(A.Driven())==nil and other.nw.MMDHLActiveDriven==false and other.bodies[5].motion==true,'everything let go')
 check(w.called('FreeBody')==1 and w.called('Close')==1,'the engine is emptied and closed')
 check(w.errors==nil,w.errors)
end

function scenarios.npc()
 local w=game('server',true)
 w.set('mmdhl_active_ragdoll',1)
 local A=w.M
 local npc=w.entity('npc_citizen',{asset='asset',health=40,full=40,pos=Vector(10,20,30),velocity=Vector(100,0,0)})
 -- A hit: a body takes its place in its pose, moving as it moved; the NPC waits, frozen, not solid.
 npc:TakeDamageInfo(w.damage(5))
 local st=A.Driven()[w.created[1]]
 check(#w.created==1 and st and st.npc==npc and A.Waiting(npc),'a body stands in')
 local rag=w.created[1]
 check(rag.inherited==npc and rag.DoNotDuplicate==true and rag.spawned,'the character\'s look goes to the body')
 near(rag.bodies[4].pos.z,30+38-4) near(rag.bodies[4].ang.y,4)
 check(npc.solid==false and npc.move==MOVETYPE_NONE and npc.conditions[1]==67 and npc.nw.MMDHLActiveTaken==true,'the NPC waits')
 check(npc.nodraw==false,'hidden a moment later, once the client has the body')
 local spawn=w.last('Spawn')
 near(spawn[3][1]-spawn[4][1],100*.015,1e-6,'moving as the NPC moved')
 -- The hit's reaction comes once the game says how much health is left: 35 of 40.
 local shot=w.last('Shot')
 near(shot[9],100+100*(.875-.35)/.65,1e-3) check(shot[11]=='*','a light hit')
 check(w.called('Shot')==1 and npc.health==35,'one reaction, the NPC\'s own health')
 -- The damage that took it is marked: a waiting NPC leaves no body of its own.
 local d=w.damage(1)
 w.hooks.EntityTakeDamage['MMDHL.Active'](npc,d)
 check(bit.band(d.kind,DMG_REMOVENORAGDOLL)~=0,'no second body')
 w.advance(.2) check(npc.nodraw==true and npc.shadow==false,'hidden')
 -- The NPC is where the body is.
 w.hooks.Tick['MMDHL.Active']()
 near(npc.pos.x,5) near(npc.pos.z,101-38)
 -- A hit on the body is the NPC's.
 rag:TakeDamageInfo(w.damage(10))
 check(npc.health==25 and w.called('Shot')==2 and w.called('NearestPart')==1,'the body\'s hit is the NPC\'s')
 local scaled for _,r in ipairs(w.ran) do if r[1]=='ScaleNPCDamage' then scaled=r end end
 check(scaled and scaled[2]==npc and scaled[3]==HITGROUP_CHEST,'the game scales it by where it hit')
 -- An NPC that takes no damage (a script's) is not reacted for.
 npc.immune=true rag:TakeDamageInfo(w.damage(10)) npc.immune=nil
 check(w.called('Shot')==2,'no reaction to a hit that did nothing')
 -- Steady on its feet: handed back where the body stands, the body goes a moment later.
 w.state={} w.state[M.S.balancing]=1 w.state[M.S.settled]=1
 w.ground=101-38
 w.advance(2) w.hooks.Tick['MMDHL.Active']()
 check(A.Waiting(npc)==false and next(A.Driven())==nil,'handed back')
 check(npc.solid==true and npc.move==MOVETYPE_STEP and npc.nodraw==false and npc.conditions[2]==68 and npc.nw.MMDHLActiveTaken==false,'the NPC is itself again')
 check(npc.nw.MMDHLFormerActor==rag,'its drawn model comes back from the body')
 check(rag.nw.MMDHLFormerActor==NULL and rag.nodraw==true and rag.shadow==false,'and the body no longer asks for it back')
 near(npc.pos.z,101-38+1,1e-6,'on the ground')
 check(rag.valid and rag.solid==false,'the body is not solid at once') w.advance(.4) check(not rag.valid,'and gone a moment later')
 local returned for _,r in ipairs(w.ran) do if r[1]=='MMDHLActiveReturned' then returned=r end end
 check(returned and returned[2]==npc and returned[3]=='steady','add-ons are told')
 -- Killed in one hit: the body is its corpse, the NPC leaves none of its own and goes.
 w.state=nil
 npc:TakeDamageInfo(w.damage(500))
 local corpse=w.created[2]
 check(#w.created==2 and A.Driven()[corpse] and A.Driven()[corpse].kind=='corpse' and A.Waiting(npc)==false,'the body is the corpse')
 check(w.last('Shot')[9]==0 and w.last('Dead')[3]==true and w.called('Shot')==3,'the killing shot is reacted to once')
 local told for _,r in ipairs(w.ran) do if r[1]=='CreateEntityRagdoll' and r[3]==corpse then told=r end end
 check(told and told[2]==npc,'the game\'s word for add-ons: this NPC left this body')
 check(corpse.group==COLLISION_GROUP_DEBRIS and corpse.nw.MMDHLActiveKind=='corpse','a corpse')
 check(npc.valid,'the dead NPC is still there for the game\'s own death code') w.advance(.2) check(w.removed[#w.removed]==npc,'and goes a moment later')
 -- At rest: Source's ragdoll again, and gone after the time corpses stay.
 w.hooks.Tick['MMDHL.Active']()
 check(corpse.nw.MMDHLActiveDriven==true,'driven while it has not lain slow for long')
 w.advance(2) w.hooks.Tick['MMDHL.Active']()
 check(corpse.nw.MMDHLActiveDriven==false and corpse.valid,'let go')
 w.advance(31) check(not corpse.valid,'removed after the corpse time')
 -- An add-on that needs the NPC itself (a dance about to start) has it put back at once.
 local waiting=w.entity('npc_citizen',{asset='asset',health=40,full=40})
 check(A.HandBack(waiting,'dance')==false,'not waiting')
 waiting:TakeDamageInfo(w.damage(5))
 check(#w.created==3 and A.Waiting(waiting),'taken')
 check(A.HandBack(waiting,'dance')==true and A.Waiting(waiting)==false and waiting.solid==true and waiting.nw.MMDHLActiveTaken==false,'put back')
 for _,r in ipairs(w.ran) do if r[1]=='MMDHLActiveReturned' and r[2]==waiting then returned=r end end
 check(returned[3]=='dance','with the reason')
 w.advance(.4) check(not w.created[3].valid,'its body gone')
 waiting.valid=false
 -- What is left alone: a dancer, a hit under the least damage, the killing hit only.
 local dancer=w.entity('npc_citizen',{asset='asset',health=40})
 dancer.nw.MMDVMDNPCDancing=true dancer:TakeDamageInfo(w.damage(5))
 check(#w.created==3,'a dancer keeps dancing')
 -- The Animation Player's own table says so a tick before its networked flag does.
 local starting=w.entity('npc_citizen',{asset='asset',health=40})
 MMDVMDNPC={Playbacks={[starting]={}}} starting:TakeDamageInfo(w.damage(5)) MMDVMDNPC=nil
 check(#w.created==3,'a dance that starts this tick')
 local other=w.entity('npc_combine_s',{asset='asset',health=50})
 w.set('mmdhl_active_ragdoll_min_damage',10) other:TakeDamageInfo(w.damage(5)) check(#w.created==3,'too light a hit')
 w.set('mmdhl_active_ragdoll_min_damage',0) w.set('mmdhl_active_ragdoll_npcs',1)
 other:TakeDamageInfo(w.damage(5)) check(#w.created==3,'not the killing hit')
 w.set('mmdhl_active_ragdoll_npcs',0) other.health=3 other:TakeDamageInfo(w.damage(5)) check(#w.created==3,'never')
 w.set('mmdhl_active_ragdoll_npcs',2)
 check(#w.created==3 and w.entity('npc_zombie',{asset='asset',health=50}):TakeDamageInfo(w.damage(5))==nil and #w.created==3,'only citizens and Combine soldiers')
 local plain=w.entity('npc_citizen',{health=40}) plain:TakeDamageInfo(w.damage(5)) check(#w.created==3,'only Model Hotloader characters')
 -- An add-on may refuse.
 hook.Add('MMDHLActiveCanTake','test',function() return false end)
 local refused=w.entity('npc_citizen',{asset='asset',health=40}) refused:TakeDamageInfo(w.damage(5)) check(#w.created==3,'refused by an add-on')
 hook.Remove('MMDHLActiveCanTake','test')
 -- An NPC removed while it waits takes its body with it; the switch off puts a waiting NPC back.
 local gone=w.entity('npc_citizen',{asset='asset',health=40}) gone:TakeDamageInfo(w.damage(5))
 local body=w.created[4] gone:Remove()
 check(not body.valid and next(A.Driven())==nil,'the body goes with its NPC')
 local last=w.entity('npc_citizen',{asset='asset',health=40}) last:TakeDamageInfo(w.damage(5))
 w.set('mmdhl_active_ragdoll',0)
 check(last.solid==true and last.nodraw==false and last.conditions[#last.conditions]==68 and next(A.Driven())==nil,'put back when switched off')
 check(w.errors==nil,w.errors)
end

function scenarios.faults()
 -- The engine refuses an actor: nothing is taken, the NPC keeps its animation, the ragdoll its physics.
 local w=game('server',true)
 w.set('mmdhl_active_ragdoll',1)
 w.refuseSpawn='a made-up refusal'
 local rag=w.ragdoll()
 check(w.M.Wake(rag,NULL)==false and rag.bodies[0].motion==true and rag.nw.MMDHLActiveDriven==nil,'not taken')
 local npc=w.entity('npc_citizen',{asset='asset',health=40})
 npc:TakeDamageInfo(w.damage(5))
 check(npc.solid==true and npc.move==MOVETYPE_STEP and not w.created[1].valid and next(w.M.Driven())==nil,'the NPC is left as it was')
 w.refuseSpawn=nil
 -- A fault inside the engine while a body is driven: the NPC is handed back, an error is said once.
 npc:TakeDamageInfo(w.damage(5))
 w.state={} w.state[M.S.broken]=1
 w.hooks.Tick['MMDHL.Active']()
 check(next(w.M.Driven())==nil and npc.solid==true and npc.conditions[#npc.conditions]==68,'handed back on a fault')
 check(w.errors and w.errors:find('a made%-up fault'),'said: '..tostring(w.errors))
 -- A step that fails does not stop the game's tick.
 w.errors=nil w.state=nil
 check(w.M.Wake(rag,NULL))
 w.N.Step=function() return false,'no step' end
 w.hooks.Tick['MMDHL.Active']()
 check(w.errors and w.errors:find('no step') and w.M.Driven()[rag],'said, and the body kept')
end

local run=scenarios[scenario]
if not run then error('no scenario '..tostring(scenario)) end
run()
io.write('PASS '..scenario..'\n')
