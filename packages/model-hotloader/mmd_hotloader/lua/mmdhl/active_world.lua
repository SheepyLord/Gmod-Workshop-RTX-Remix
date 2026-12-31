-- The Dynamic Active Ragdoll's world (ADR 0307): what the map is to the engine. The server's, and only while the
-- switch is on (active.lua includes this file and calls it; nothing here runs by itself).
--
-- The engine moves a body in a world of its own, which this file reads from the game for each body:
--  * the ground: a square patch of heights sampled round the body with traces down (W.Sample). Under a living
--    character it is raised by the gap its animation leaves under its soles (W.Raise; active_model.lua's M.Lift says
--    why), so the body stands where the character stood;
--  * walls: boxes laid on what stands round the body, a wall, a pillar, a frozen prop, a door, a pane of glass
--    (W.Tiles; the module's Boxes). In the second round a wall was a spike in the ground's heights, a cell wide and
--    with sloping sides: a body leant into walls and stood on slopes beside them;
--  * what breaks: a tile on a pane of the glass add-on or on a breakable brush is a wall until the body meets it
--    hard enough. The meeting is told to the thing as a crushing hit (W.Glass), and what the glass add-on makes of
--    it, a crack or a hole, is the next tiles' wall or gap;
--  * deep water, which the engine floats a body in (W.Water).
-- Lengths are inches, as the game has them.
local M=mmdhl.active if not (M and SERVER) then return end
local K=M.server
local B=M.Bodies
local W=M.World or {} M.World=W

-- The world as it stands still: the map itself, the brush entities that do not move by physics, props a player
-- froze (a plate in the air is ground to stand on) and what stands without the physics moving it (a pane of the
-- glass add-on, a door, a scripted wall). Everything that moves meets the body's shapes instead.
-- The traces take everything solid (MASK_SOLID) and this filter leaves out what moves: with the game's brush-only
-- mask, as in the second round, the game's own rule drops every entity that is no brush before the filter is asked,
-- and a frozen prop or a pane of glass was neither a wall nor ground (the first PoC run of the third round).
function W.Still(e)
 if e:GetSolid()==SOLID_BSP then return e:GetMoveType()~=MOVETYPE_VPHYSICS end
 if e.MMDHLActivePart or e:IsRagdoll() or e:IsNPC() or e:IsPlayer() or e:IsWeapon() then return false end
 local move=e:GetMoveType()
 if move==MOVETYPE_VPHYSICS then
  local p=e:GetPhysicsObject()
  return IsValid(p) and not p:IsMotionEnabled()
 end
 return e:GetSolid()==SOLID_VPHYSICS and (move==MOVETYPE_NONE or move==MOVETYPE_PUSH)
end
local result={}
local from,to,mins,maxs=Vector(),Vector(),Vector(),Vector()
local line={start=from,endpos=to,mask=MASK_SOLID,filter=W.Still,output=result}
local hull={start=from,endpos=to,mins=mins,maxs=maxs,mask=MASK_SOLID,filter=W.Still,output=result}
local wet={start=from,endpos=to,mask=MASK_WATER,output=result}
-- (What the filter costs, measured in the PoC beside a frozen plate, a body's own 18 shapes and ragdoll in every
-- trace's way: a sweep 3.7 microseconds with it, 2.2 with the brush-only mask and none; a line down 2.0 and 1.8. A
-- list of the body's own things to pass, tried in its place, was no faster: 3.9 and 3.3.)

-- Ground ----------------------------------------------------------------------------------------------------------
-- The ground's height under a point, for placing a character on its feet, and the thing that is the ground there.
function W.GroundUnder(x,y,z,above)
 from:SetUnpacked(x,y,z+(above or 24)) to:SetUnpacked(x,y,z-M.PATCH_REACH)
 util.TraceLine(line)
 if result.Hit and not result.StartSolid then return result.HitPos.z,result.Entity end
 return nil
end
-- Only queried after a fast body abruptly loses motion. The engine's own world may
-- arrest it before a Source collision ever fires. Check the direction it actually hit.
function W.ImpactSurface(st,pose,v)
 if -v.z>M.FALL_SPEED then
  local gap,_,_,index,x,y,z=M.SupportGap(st.bind,st.rig,pose,W.GroundUnder)
  if gap and gap>=-8 and gap<=6 and W.GroundUnder(x,y,z,8) and result.HitNormal then
   return result.HitPos,result.HitNormal,result.Entity,result.SurfaceProps,index
  end
 end
 local speed=v:Length()
 if speed<=M.FALL_SPEED then return end
 local dir=v/speed
 mins:SetUnpacked(-2,-2,-2) maxs:SetUnpacked(2,2,2)
 for i=0,3 do
  local k=i*6
  from:SetUnpacked(pose[k+1],pose[k+2],pose[k+3])
  to:SetUnpacked(from.x+dir.x*12,from.y+dir.y*12,from.z+dir.z*12)
  util.TraceHull(hull)
  if result.Hit and not result.StartSolid and result.HitNormal and -dir:Dot(result.HitNormal)>.1 then
   return result.HitPos,result.HitNormal,result.Entity,result.SurfaceProps,i
  end
 end
end

-- The engine's ground for a body, `lift` over the heights sampled (st.heights keeps those as they are).
local raised={}
function W.Raise(st,lift,refresh)
 local patch,heights=st.patch,st.heights
 if not (patch and heights) then return false,'no ground' end
 local send=heights
 if lift~=0 then
  send=raised
  for k=1,patch.cells*patch.cells do raised[k]=heights[k]+lift end
 end
 local ok,why=K.N.World(st.id,0,0,0,0,patch.x0,patch.y0,patch.cell,patch.cells,patch.cells,send,refresh==true and st.releaseTerrain==true or nil)
 if not ok then return false,why end
 -- A lift change can reuse the previous heights. Only a replacement
 -- ground sample can retire stale foot contacts after loss of support.
 if refresh then st.releaseTerrain=nil end
 st.raised=lift
 return true
end
-- Samples the patch round (x, y) for a body whose hips are at z, and gives it to the engine with the lift the body
-- has (st.raised).
-- All of it at once is 625 traces in one tick: that is for a body that has none, or has left it (W.NeedsNow). One that
-- only nears its edge or grows old is taken W.ROWS rows a tick, into a table of its own, and given when it is whole.
W.ROWS=5
local function rows(job,heights,unknown,count)
 local cell,cells,top,bottom=job.cell,job.cells,job.top,job.bottom
 for iy=job.row,math.min(job.row+count,cells)-1 do
  local py,n=job.y0+iy*cell,iy*cells
  for ix=0,cells-1 do
   from:SetUnpacked(job.x0+ix*cell,py,top) to:SetUnpacked(job.x0+ix*cell,py,bottom)
   util.TraceLine(line)
   n=n+1
   -- A sample that meets nothing is a drop. One that starts inside something has no height of its own.
   if result.StartSolid then heights[n]=top unknown[n]=true else heights[n]=result.Hit and result.HitPos.z or bottom unknown[n]=nil end
  end
 end
 job.row=math.min(job.row+count,cells)
 return job.row>=cells
end
local function begin(job,x,y,z)
 job.cell,job.cells=M.CELL,M.CELLS
 job.x0,job.y0=M.PatchOrigin(x,y,job.cell,job.cells)
 job.top=z+M.PATCH_ABOVE job.bottom=job.top-M.PATCH_REACH job.row=0
 return job
end
local function give(st,job,heights,unknown,now)
 -- With walls as tiles such a sample is ground as high as its neighbours (M.FillGround); without them it is the
 -- wall itself, as it was in the second round.
 M.FillGround(heights,unknown,job.cells,job.top+M.PATCH_WALL,K.setting('walls',1)~=0 and M.FILL_PASSES or 0)
 local patch=st.patch or {} st.patch=patch
 patch.x0,patch.y0,patch.cell,patch.cells,patch.top,patch.at,patch.broke=job.x0,job.y0,job.cell,job.cells,job.top,now,nil
 return W.Raise(st,st.raised or 0,true)
end
local whole,unknown={},{}
function W.Sample(st,x,y,z,now)
 st.sampling=nil
 local heights=st.heights or {} st.heights=heights
 rows(begin(whole,x,y,z),heights,unknown,M.CELLS)
 return give(st,whole,heights,unknown,now)
end
-- Whether a body cannot wait for its ground: it has none, what it lay on broke, it is over the edge of what it has, or at
-- another height.
function W.NeedsNow(patch,x,y,z)
 if not patch or patch.broke then return true end
 local span,near=patch.cell*(patch.cells-1),patch.cell*2
 return x<patch.x0+near or x>patch.x0+span-near or y<patch.y0+near or y>patch.y0+span-near or z>patch.top-M.PATCH_RISE or z<patch.top-M.PATCH_DROP
end
-- One tick's share. Returns true when the new patch was given (or why it was not), nil while there is more to take.
function W.SampleSome(st,x,y,z,now)
 local job=st.sampling
 if not job then job=begin(st.sampled or {heights={},unknown={}},x,y,z) st.sampling=job end
 if not rows(job,job.heights,job.unknown,W.ROWS) then return nil end
 -- (The table it had is the next one's: nothing new is made.)
 st.sampling,st.sampled=nil,job
 local old=st.heights or {} st.heights,job.heights=job.heights,old
 return give(st,job,st.heights,job.unknown,now)
end

-- Walls -----------------------------------------------------------------------------------------------------------
-- How far the sweeps reach (and how much further for a body that moves, per inch a second of its speed, at most as
-- far again); how often a moving body's tiles are taken, and a still one's; half the width of the box swept. A box,
-- not a line: a post or a railing's bar between two lines would be no wall at all.
W.REACH,W.REACH_SPEED,W.EVERY,W.EVERY_STILL,W.MOVING,W.SWEEP=60,.25,.1,.5,15,3
-- Whether a thing is one a body can break: a pane of the glass add-on, the game's own breakable brushes.
function W.Breaks(e)
 if not IsValid(e) then return false end
 if e.NLGlassDefinition then return true end
 local class=e:GetClass()
 return class=='func_breakable_surf' or class=='func_breakable'
end
local hits,pool,hitEnt,which={},{},{},{}
-- Takes the tiles round a body again (active_model.lua's M.WallTiles) and gives them to the engine: st.tiles (16
-- numbers each), st.tileCount, st.tileEnt[n] (the thing tile n lies on when it is one that breaks, else false) and
-- st.glass (true while one of them is). speed: how fast the body moves.
function W.Tiles(st,now,speed)
 local N=K.N
 st.tilesAt=now
 if K.setting('walls',1)==0 then
  if (st.tileCount or 0)>0 then N.Boxes(st.id) end
  st.tileCount=0 st.glass=nil
  return
 end
 local hips,bind=st.hips,st.bind
 local h=bind.hips+bind.ankle
 local ground=W.GroundUnder(hips.x,hips.y,hips.z)
 local base=math.max(ground or -math.huge,hips.z-h)
 local reach=W.REACH+math.min((speed or 0)*W.REACH_SPEED,W.REACH)
 local dirs,rings,side=M.TILE_DIRS,M.TILE_RINGS,W.SWEEP
 local inside=0
 for ring=0,rings-1 do
  local z,half=M.RingBand(ring,h)
  mins:SetUnpacked(-side,-side,-half) maxs:SetUnpacked(side,side,half)
  for dir=0,dirs-1 do
   local k=ring*dirs+dir+1
   local a=dir/dirs*math.pi*2
   from:SetUnpacked(hips.x,hips.y,base+z) to:SetUnpacked(hips.x+math.cos(a)*reach,hips.y+math.sin(a)*reach,base+z)
   util.TraceHull(hull)
   if result.StartSolid then inside=inside+1 hits[k]=false hitEnt[k]=nil
   elseif result.Hit then
    local n,p=result.HitNormal,result.HitPos
    -- The box's middle is where it stopped: the surface is as far on as the box reaches that way.
    local on=(math.abs(n.x)+math.abs(n.y))*side+math.abs(n.z)*half
    local hit=pool[k] if not hit then hit={} pool[k]=hit end
    hit[1],hit[2],hit[3],hit[4],hit[5],hit[6]=p.x-n.x*on,p.y-n.y*on,p.z-n.z*on,n.x,n.y,n.z
    hits[k]=hit
    hitEnt[k]=W.Breaks(result.Entity) and result.Entity or nil
   else hits[k]=false hitEnt[k]=nil end
  end
 end
 -- Most sweeps began inside something (the hips are in a wall, or under a thing): the tiles it has stay.
 if inside*2>dirs*rings then return end
 local tiles=st.tiles or {} st.tiles=tiles
 local count=M.WallTiles(hits,base,h,tiles,which)
 local tileEnt=st.tileEnt or {} st.tileEnt=tileEnt
 local glass=false
 for n=1,count do
  local e=hitEnt[which[n]] or false
  tileEnt[n]=e
  if e then glass=true end
 end
 for n=count+1,st.tileCount or 0 do tileEnt[n]=nil end
 if count>0 then
  local ok,why=N.Boxes(st.id,tiles)
  if ok==false then K.say(st,'walls: %s',tostring(why)) end
 elseif (st.tileCount or 0)>0 then N.Boxes(st.id) end
 st.tileCount=count st.glass=glass or nil
end

-- Glass -----------------------------------------------------------------------------------------------------------
local pose,motion={},{}
local at,turn=Vector(),Angle()
local best={}
local function meeting(e,energy,mass,closing,x,y,z,vx,vy,vz)
 local b=best[e]
 if not b then b={energy=-1} best[e]=b end
 if energy>b.energy then b.energy,b.mass,b.closing,b.x,b.y,b.z,b.vx,b.vy,b.vz=energy,mass,closing,x,y,z,vx,vy,vz end
end
-- What the body is about to meet of the things that break: each part against the tiles that lie on one, and against
-- the thing it stands or falls on (st.under at the height st.underZ: a glass roof, a skylight). One hit a thing, by
-- the part that brings the most, and no second one by this body for M.GLASS_AGAIN seconds. Before the engine's step:
-- a thing that breaks is no wall in the step that would have stopped the body at it.
function W.Glass(st,now,dt)
 local floor=st.under
 if not (st.glass or floor) then return end
 local scale=K.setting('glass',100)/100
 if scale<=0 then return end
 local N=K.N
 local shapes=B.Shapes(st.rig)
 if not (shapes and N.Pose(st.id,pose) and N.Motion(st.id,motion)) then return end
 local tiles,tileEnt,masses,weight=st.tiles,st.tileEnt,st.bind.masses,st.bind.weight or 60
 local met=st.glassAt if not met then met=setmetatable({},{__mode='k'}) st.glassAt=met end
 if floor and not (IsValid(floor) and (met[floor] or -1)+M.GLASS_AGAIN<=now) then floor=nil end
 local any=false
 for i=0,17 do
  local k=i*6
  local s=shapes[i]
  at:SetUnpacked(pose[k+1],pose[k+2],pose[k+3]) turn:SetUnpacked(pose[k+4],pose[k+5],pose[k+6])
  local c=LocalToWorld(s.centre,angle_zero,at,turn)
  local vx,vy,vz=motion[k+1],motion[k+2],motion[k+3]
  local mass
  if st.glass then
   for n=1,st.tileCount do
    local e=tileEnt[n]
    if e and IsValid(e) and (met[e] or -1)+M.GLASS_AGAIN<=now then
     local closing=M.TileMeets(tiles,n-1,c.x,c.y,c.z,vx,vy,vz,s.radius,dt,M.GLASS_GATE)
     if closing then
      mass=mass or M.GlassMass(i,masses and masses[i+1],weight)
      meeting(e,mass*closing*closing,mass,closing,c.x,c.y,c.z,vx,vy,vz) any=true
     end
    end
   end
  end
  if floor and -vz>=M.GLASS_GATE then
   local gap=c.z-s.radius-st.underZ
   if gap>-s.radius and gap<=-vz*dt*M.GLASS_AHEAD+M.GLASS_NEAR then
    mass=mass or M.GlassMass(i,masses and masses[i+1],weight)
    meeting(floor,mass*vz*vz,mass,-vz,c.x,c.y,st.underZ,vx,vy,vz) any=true
   end
  end
 end
 if not any then return end
 for e,b in pairs(best) do
  best[e]=nil
  local amount=M.GlassDamage(b.mass,b.closing,scale)
  if amount>=1 and IsValid(e) then
   met[e]=now
   local d=DamageInfo()
   d:SetDamage(amount) d:SetDamageType(DMG_CRUSH)
   d:SetAttacker(IsValid(st.npc) and st.npc or st.ent) d:SetInflictor(st.ent)
   d:SetDamagePosition(Vector(b.x,b.y,b.z)) d:SetDamageForce(Vector(b.vx,b.vy,b.vz)*b.mass)
   local ok,err=pcall(e.TakeDamageInfo,e,d)
   if not ok then K.fail('a thing that breaks',err) end
   -- What broke is no wall and no ground any more: both are taken again at once, and whole (a share of the ground taken
   -- before has rows with the pane still in them).
   st.tilesAt=nil
   -- (The patch itself stays till then: without one a body that stands counts as fallen.)
   if e==st.under then
    st.sampling,st.under=nil,nil
    if st.patch then st.patch.at,st.patch.broke=-math.huge,true end
   end
   K.say(st,'met %s at %.0f with %.0f kg behind it: %.0f damage',IsValid(e) and e:GetClass() or 'a thing that broke',b.closing,b.mass,amount)
  end
 end
end

-- Water -----------------------------------------------------------------------------------------------------------
-- The engine floats a body whose hips are near the surface of water and leaves one that stands in the shallows
-- alone; told of shallow water, the body it stood in went down and floated (the offline trial). So only water at
-- least W.WATER_DEEP of the standing hips' height deep is told to it. Looked at every W.WATER_EVERY seconds.
W.WATER_EVERY,W.WATER_DEEP,W.WATER_ABOVE,W.WATER_STEPS=.5,.8,300,16
-- The surface of the deep water a point is under, or nil. h: how high the body's hips stand.
-- The surface is looked for upward, W.WATER_ABOVE at a time for W.WATER_STEPS steps, and then from the first place
-- out of the water down to the last one in it. A single look W.WATER_ABOVE over the point, as the third round
-- had it, took that height for the surface whenever it was under water itself: a body that had sunk 500 units into
-- a lake was told the surface was 300 over it, floated up to there and stayed, 250 under the real one (the game
-- run r4f).
local function isWet(x,y,z)
 from:SetUnpacked(x,y,z)
 return bit.band(util.PointContents(from),CONTENTS_WATER+CONTENTS_SLIME)~=0
end
function W.Surface(x,y,z)
 if not isWet(x,y,z) then return nil end
 local low,high=z,nil
 for _=1,W.WATER_STEPS do
  local up=low+W.WATER_ABOVE
  if isWet(x,y,up) then low=up else high=up break end
 end
 if not high then return nil end
 -- From the first height out of the water down: the surface itself, where the air is open over it.
 from:SetUnpacked(x,y,high) to:SetUnpacked(x,y,low)
 util.TraceLine(wet)
 if result.Hit and not result.StartSolid and result.Fraction>0 then return result.HitPos.z end
 -- (Something solid over the water: the surface is where the water ends under it.)
 for _=1,8 do
  local mid=(low+high)*.5
  if isWet(x,y,mid) then low=mid else high=mid end
 end
 return (low+high)*.5
end
function W.DeepWater(point,h)
 local top=W.Surface(point.x,point.y,point.z)
 if not top then return nil end
 local ground=W.GroundUnder(point.x,point.y,point.z)
 if ground and top-ground<W.WATER_DEEP*h then return nil end
 return top
end
-- Hosted bodies use Source's actual immersed shapes for passive lift and
-- drag. The native module's water plane remains for placed bodies only.
-- A small hysteresis stops swimming/standing switching at every wave.
W.WADE=.45
W.WADE_ON=4
W.STAND_DEPTH,W.SWIM_EVERY,W.SWIM_REACH,W.SWIM_STEP,W.SWIM_DIRS=.55,1,1400,70,16
W.SWIM_SPEED,W.SWIM_GAIN=42,4.8
-- A body that is under: its hips more than W.RISE_UNDER below the surface. It is pushed up toward W.RISE_SPEED as it
-- is pushed toward the shore (the engine's float alone brings a body up at 25 units a second).
W.RISE_UNDER,W.RISE_SPEED=18,70
-- How far over the surface the joint of her head is to be, inches, and how fast it is brought there (a second, for each inch).
-- HEAD_GAIN: the share of what is wanting of that speed that she gets, a second. Not with her hips nearer to the surface than
-- HEAD_HIPS: with her head down she would be pushed out of the water feet first.
W.HEAD_HIPS=2
W.HEAD_OUT,W.HEAD_UP,W.HEAD_GAIN=5.5,8,13
-- How upright she is in it (the sine of her trunk's angle to the water): as one that treads water, not flat on her front with her
-- mouth in every wave. TREADS: how hard she is brought there, metres a second a second, and how much of its turning is taken from it.
W.TREAD,W.TREADS,W.TREAD_EASE=.95,35,7
local INCH=.0254
local probe=Vector()
-- The nearest place a body that swims can stand, or nil.
function W.Shore(st,surface)
 local hips=st.hips
 local deep=W.STAND_DEPTH*(st.bind.hips+st.bind.ankle)
 mins:SetUnpacked(-6,-6,-2) maxs:SetUnpacked(6,6,2)
 for ring=1,math.floor(W.SWIM_REACH/W.SWIM_STEP) do
  local r=ring*W.SWIM_STEP
  for dir=0,W.SWIM_DIRS-1 do
   local a=(dir+ring*.5)/W.SWIM_DIRS*math.pi*2
   local x,y=hips.x+math.cos(a)*r,hips.y+math.sin(a)*r
   local ground=W.GroundUnder(x,y,surface+8)
   if ground and ground<=surface+6 and surface-ground<=deep and (not result.HitNormal or result.HitNormal.z>.56) then
    -- Nothing in the way at the surface (a pool's wall, a pier's post).
    from:SetUnpacked(hips.x,hips.y,surface+6) to:SetUnpacked(x,y,math.max(surface,ground)+6)
    util.TraceHull(hull)
    if not result.StartSolid and (not result.Hit or result.HitNormal and result.HitNormal.z>.56 and result.Fraction>.9) then return Vector(x,y,ground) end
   end
  end
 end
 return nil
end
local function swimStart(st,surface,now)
 local N,id=K.N,st.id
 N.StopTask(id) N.Send(id,'stopAllBehaviours')
 st.swim={surface=surface,since=now,look=0}
 st.water=surface st.braceUntil=nil
 M.Guns.Event(st,'down')
 K.say(st,'in deep water: it swims')
end
local function swimEnd(st,now,why)
 local N,id=K.N,st.id
 local to=st.swim and st.swim.to
 N.Send(id,'stopAllBehaviours')
 W.EndWork(st,now)
 st.swim=nil st.water=nil st.hitAt=now
 if not why or (st.swimReserve and st.swimReserve.empty) or st.fainted or st.held or st.drag or st.dead
  or M.AtRest and M.AtRest(st) then return end
 local life=mmdhl.life
 local canStand=not (life and life.water) or life.water.Support(st.ent,st)
 if canStand and (st.upright or 0)>=M.DOWN_UPRIGHT then
  N.Balance(id)
  K.say(st,'out of the deep water (%s): it finds its feet',why)
 else
  N.CatchFall(id) st.waded=now
  if to and canStand then st.wade={to=to,till=now+W.WADE_ON} end
  K.say(st,'out of the deep water (%s): it lands in the shallows',why)
 end
end
function W.Water(st,now)
 if not st.id or now<(st.waterAt or 0) then return end
 st.waterAt=now+W.WATER_EVERY
 local h=st.bind.hips+st.bind.ankle
 local hips=st.hips
 if not st.host then
  local surface=W.DeepWater(hips,h)
  if surface then
   if not st.water or math.abs(st.water-surface)>1 then K.N.Water(st.id,surface) st.water=surface end
  elseif st.water then K.N.Water(st.id) st.water=nil end
  return
 end
 local life=mmdhl.life
 local was=st.inWater
 probe:SetUnpacked(hips.x,hips.y,hips.z-(st.swim and h*.4 or 0))
 local top=W.Surface(probe.x,probe.y,probe.z)
 local surface=top
 if top then
  local ground=W.GroundUnder(probe.x,probe.y,probe.z,2)
  if ground and top-ground<(st.swim and W.WADE or W.WATER_DEEP)*h then surface=nil end
 elseif st.swim then
  probe.z=hips.z-h*1.3 surface=W.DeepWater(probe,h*W.WADE/W.WATER_DEEP)
 end
 st.inWater=top~=nil or surface~=nil
 if life and life.Float then
  if st.inWater then life.Float(st.ent,true,st)
  elseif was and not (life.cast and life.cast[st.ent]) then life.Float(st.ent,false) end
 end
 if st.inWater then st.waterAt=now+.16 end
 if K.setting('swim',1)==0 or st.phase=='limp' or st.dead or st.kind=='corpse' or st.fainted or M.AtRest and M.AtRest(st) then
  if st.swim then swimEnd(st,now) end
  st.wade=nil return
 end
 if surface then
  if not st.swim then
   if st.phase=='floor' or st.phase=='rise' then K.afloat(st,now) end
   swimStart(st,surface,now)
  else st.swim.surface=surface st.water=surface end
 elseif st.swim then swimEnd(st,now,'shallow') end
end

-- Stairs. The engine starts its roll down stairs by itself after each of its own steps, and leaves that out for a
-- body a host moves (its FOLLOW mode), so its rule is kept here: a body that moves over W.STAIRS_SPEED along ground
-- that lies more than W.STAIRS_DROP lower W.STAIRS_AHEAD further on rolls down it, tucked and slowing itself with
-- its arms, instead of sliding down as it fell: at once when it is off its feet, at the W.STAIRS_STEPS-th such
-- look in a row while it still keeps its balance (onFeet). Once a fall; looked for every W.STAIRS_EVERY seconds.
-- Two things are this file's own. The ground has to go on down: as much again, less a third, another
-- W.STAIRS_AHEAD further on. By the engine's rule alone a body that slid off a kerb four units high rolled, and
-- went on rolling over the level ground beyond it (the game run r4f: six units a second for as long as it lay).
-- And the roll ends: after W.STAIRS_END looks in a row at which the body is slow or the ground ahead level, the
-- engine is told so and the body breaks its fall as after any other.
W.STAIRS_SPEED,W.STAIRS_AHEAD,W.STAIRS_DROP,W.STAIRS_STEPS,W.STAIRS_EVERY,W.STAIRS_END=20,20,4,2,.1,3
function W.Stairs(st,now,onFeet)
 if not (st.host and st.sync and st.id) or st.swim then return end
 if not st.rolling and (st.rolled or st.phase~='react') then return end
 if now<(st.stairsAt or 0) then return end
 st.stairsAt=now+W.STAIRS_EVERY
 local hips=st.bodies[0]
 if not IsValid(hips) then return end
 local at,v=hips:GetPos(),hips:GetVelocity()
 local speed=math.sqrt(v.x*v.x+v.y*v.y)
 local drop,more
 if speed>=W.STAIRS_SPEED then
  local dx,dy=v.x/speed*W.STAIRS_AHEAD,v.y/speed*W.STAIRS_AHEAD
  local here=W.GroundUnder(at.x,at.y,at.z)
  local there=W.GroundUnder(at.x+dx,at.y+dy,at.z)
  local beyond=W.GroundUnder(at.x+dx*2,at.y+dy*2,at.z)
  if here and there then drop=here-there more=beyond and there-beyond or drop end
 end
 local down=drop and drop>W.STAIRS_DROP
 if st.rolling then
  -- (A roll goes on over one level step: stairs have landings.)
  st.level=down and 0 or (st.level or 0)+1
  if st.level>=W.STAIRS_END then
   st.rolling=nil st.level=nil
   K.N.Send(st.id,'rollDownStairs start=false')
   if not onFeet then K.N.CatchFall(st.id) end
   K.say(st,'the ground is level again: the roll is over')
  end
  return
 end
 if not (down and more>W.STAIRS_DROP*.67) then st.stairs=nil return end
 st.stairs=(st.stairs or 0)+1
 if onFeet and st.stairs<W.STAIRS_STEPS then return end
 st.rolled=true st.rolling=true st.level=0 st.stairs=nil
 K.N.Send(st.id,'rollDownStairs start=true')
 K.say(st,'the ground is %.0f units lower %.0f further on, and %.0f more beyond: it rolls down',drop,W.STAIRS_AHEAD,more)
end

-- No pedal, windmill or head motor may continue on the last settings
-- after power has gone. Change cadence in bands to avoid sending a native
-- command every tick. Include pauses near exhaustion.
local function strokes(st,s,now,gain)
 if gain<=0 and not s.stopped then K.N.Send(st.id,'headLook start=false') end
 s.stopped=gain<=0
 local band=gain<=0 and 0 or math.ceil(gain*4)
 if band<3 and now%3>gain*5 then band=0 end
 if band==s.band then return end
 s.band=band
 local N,id=K.N,st.id
 if band==0 then
  N.Send(id,'pedalLegs start=false') N.Send(id,'armsWindmill start=false')
  s.cadence=0
 else
  s.cadence=3+band
  N.Send(id,string.format('pedalLegs start=true legStiffness=%d radius=%.3f angularSpeed=%d',4+band,.05+.0375*band,s.cadence))
  N.Send(id,'armsWindmill start=true')
 end
end
local function power(st,now)
 local life=mmdhl.life
 if life and life.water then return life.water.Controller(st,now,true) end
 -- A stand-alone active controller has no Life actor. Keep its fallback
 -- on the controller across grips, deep/shallow edges and native rebuilds.
 local q=st.swimReserve or {reserve=1,at=now}
 st.swimReserve=q
 local dt=math.max(0,now-(q.at or now)) q.at=now
 if st.dead or st.held or st.drag or st.frozen or st.fainted or M.AtRest and M.AtRest(st) then return 0,0 end
 q.reserve=math.max(0,q.reserve-dt/88)
 q.empty=q.reserve<=0
 local gain=math.sqrt(q.reserve)
 return gain,gain
end

-- Finish the last interval before the movement owner disappears. With no
-- Life mind, sample only while recovery is outstanding. Held, underwater
-- or unsupported time neither charges strokes nor earns a rest.
function W.EndWork(st,now)
 local q=st.swimReserve
 if not q or q.retired then return end
 local life=mmdhl.life
 if life and life.drown then life.drown.Work(q,now,0,false)
 else q.at,q.work,q.restAt=now,0,nil end
 st.restCheck=nil
end
local function recover(st,now)
 local q=st.swimReserve
 if not q or q.retired then return end
 if (q.work or 0)>0 then W.EndWork(st,now) end
 if (q.reserve or 1)>=1 or st.dead or st.kind=='corpse' then return end
 local life=mmdhl.life
 local p=life and life.cast and life.cast[st.ent]
 if p and p.rest~='lifeless' then return end
 if not (life and life.water and life.drown) then q.at=now return end
 if st.held or st.drag or st.frozen or st.externalPin or st.externalGrip or st.fainted or st.carried or st.tie or IsValid(st.stockHolder) then
  if q.restAt then W.EndWork(st,now) end
  return
 end
 if now<(st.restCheck or 0) then return end
 st.restCheck=now+.4
 local head=st.bodies[3]
 local at=IsValid(head) and head:GetPos()
 local covered=at and life.water.Wet(at)
 local clear=at and not covered and life.water.Support(st.ent,st)
 if not p and not st.id then
  local hips=st.bodies[0]
  local wet=covered or IsValid(hips) and life.water.Wet(hips:GetPos())
  life.Float(st.ent,wet==true,st)
 end
 life.drown.Work(q,now,0,clear)
end
function W.Exhausted(st,now)
 recover(st,now)
 local q=st.swimReserve
 return q and q.empty==true or false
end

function W.Swim(st,now)
 local s,wade=st.swim,st.wade
 if not st.id or not (s or wade) then
  if st.swimReserve then recover(st,now) end
  return
 end
 local N,id=K.N,st.id
 local hips=st.bodies[0]
 if not IsValid(hips) then W.EndWork(st,now) return end
 if st.phase=='limp' or st.kind=='corpse' or st.dead or K.setting('swim',1)==0 then
  if s then swimEnd(st,now) end
  st.wade=nil recover(st,now) return
 end
 local at,v=hips:GetPos(),hips:GetVelocity()
 local dt=math.min(engine.TickInterval(),.05)
 local gain=1-math.exp(-W.SWIM_GAIN*dt)
 local strength,coordination=power(st,now)
 if wade and not s then
  if now>=wade.till or not st.inWater or not isWet(at.x,at.y,at.z) or st.phase=='rise' or strength<=0 then
   st.wade=nil W.EndWork(st,now) return
  end
  local dx,dy=wade.to.x-at.x,wade.to.y-at.y
  local l=math.sqrt(dx*dx+dy*dy)
  if l>=8 then N.Velocity(id,(dx/l*W.SWIM_SPEED-v.x)*gain*strength,(dy/l*W.SWIM_SPEED-v.y)*gain*strength,0) end
  return
 end
 st.wade=nil
 s.power,s.right,s.lift,s.steer=strength,0,0,0
 strokes(st,s,now,coordination)
 if strength<=0 then
  s.to=nil
  if st.swimReserve and st.swimReserve.empty and not (st.held or st.drag or st.frozen or st.externalPin or st.externalGrip) then
   -- Leave an exhausted body to VPhysics. The downed path waits for
   -- actual support before permitting another motor or a get-up.
   if K.down and mmdhl.life and mmdhl.life.water then
    st.swim=nil K.down(st,now)
   end
  end
  return
 end
 if now>=(s.look or 0) then
  s.look=now+W.SWIM_EVERY
  local to=W.Shore(st,s.surface)
  if to and not s.to then K.say(st,'it swims for the shallows %.0f units off',math.sqrt((to.x-st.hips.x)^2+(to.y-st.hips.y)^2)) end
  s.to=to
  if to then
   local k=INCH/(st.bind.scale or 1)
   N.Send(id,string.format('headLook start=true pos=%.3f,%.3f,%.3f',to.x*k,to.y*k,(s.surface+20)*k))
  else N.Send(id,'headLook start=false') end
 end
 local up=0
 if s.surface-at.z>W.RISE_UNDER then up=math.max(0,(W.RISE_SPEED-v.z)*gain) end
 local head=st.bodies[3]
 local low=IsValid(head) and s.surface+W.HEAD_OUT-head:GetPos().z or 0
 if low>0 and at.z<s.surface-W.HEAD_HIPS then
  up=math.max(up,(math.min(low*W.HEAD_UP,W.RISE_SPEED)-v.z)*(1-math.exp(-W.HEAD_GAIN*dt)))
 end
 -- Paired impulses rotate the trunk. A common scaled limit on lift and
 -- righting prevents an abrupt boost after a pin or on crossing a lip.
 s.lift=math.min(up,dt*480)*strength
 local chest=st.bodies[2]
 if IsValid(chest) then
  local c=chest:GetPos() local x,y,z=c.x-at.x,c.y-at.y,c.z-at.z
  local long=math.max(math.sqrt(x*x+y*y+z*z),1)
  local want=math.Clamp((W.TREAD-z/long)*W.TREADS-(chest:GetVelocity().z-v.z)*INCH*W.TREAD_EASE,-8,8)
  local ns=want*(st.mass or 45)*.5*dt*strength
  if math.abs(ns)>.02 then
   s.right=ns
   N.Push(id,c.x,c.y,c.z,0,0,ns) N.Push(id,at.x,at.y,at.z,0,0,-ns)
  end
 end
 local dx,dy,l=0,0,0
 if s.to then dx,dy=s.to.x-at.x,s.to.y-at.y l=math.sqrt(dx*dx+dy*dy) end
 if l>=8 then
  dx,dy=(dx/l*W.SWIM_SPEED-v.x)*gain*strength,(dy/l*W.SWIM_SPEED-v.y)*gain*strength
  s.steer=math.sqrt(dx*dx+dy*dy)
 else dx,dy=0,0 end
 if s.steer>0 or s.lift>0 then N.Velocity(id,dx,dy,s.lift) end
end
return W
