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
function W.GroundUnder(x,y,z)
 from:SetUnpacked(x,y,z+24) to:SetUnpacked(x,y,z-M.PATCH_REACH)
 util.TraceLine(line)
 if result.Hit and not result.StartSolid then return result.HitPos.z,result.Entity end
 return nil
end
-- The engine's ground for a body, `lift` over the heights sampled (st.heights keeps those as they are).
local raised={}
function W.Raise(st,lift)
 local patch,heights=st.patch,st.heights
 if not (patch and heights) then return false,'no ground' end
 local send=heights
 if lift~=0 then
  send=raised
  for k=1,patch.cells*patch.cells do raised[k]=heights[k]+lift end
 end
 local ok,why=K.N.World(st.id,0,0,0,0,patch.x0,patch.y0,patch.cell,patch.cells,patch.cells,send)
 if not ok then return false,why end
 st.raised=lift
 return true
end
-- Samples the patch round (x, y) for a body whose hips are at z, and gives it to the engine with the lift the body
-- has (st.raised).
local unknown={}
function W.Sample(st,x,y,z,now)
 local cell,cells=M.CELL,M.CELLS
 local x0,y0=M.PatchOrigin(x,y,cell,cells)
 local top=z+M.PATCH_ABOVE local bottom=top-M.PATCH_REACH
 local heights=st.heights or {} st.heights=heights
 local n=0
 for iy=0,cells-1 do
  local py=y0+iy*cell
  for ix=0,cells-1 do
   from:SetUnpacked(x0+ix*cell,py,top) to:SetUnpacked(x0+ix*cell,py,bottom)
   util.TraceLine(line)
   n=n+1
   -- A sample that meets nothing is a drop. One that starts inside something has no height of its own.
   if result.StartSolid then heights[n]=top unknown[n]=true else heights[n]=result.Hit and result.HitPos.z or bottom end
  end
 end
 -- With walls as tiles such a sample is ground as high as its neighbours (M.FillGround); without them it is the
 -- wall itself, as it was in the second round.
 M.FillGround(heights,unknown,cells,top+M.PATCH_WALL,K.setting('walls',1)~=0 and M.FILL_PASSES or 0)
 local patch=st.patch or {} st.patch=patch
 patch.x0,patch.y0,patch.cell,patch.cells,patch.top,patch.at=x0,y0,cell,cells,top,now
 return W.Raise(st,st.raised or 0)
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
   -- What broke is no wall and no ground any more: both are taken again at once.
   st.tilesAt=nil
   if e==st.under and st.patch then st.patch.at=-math.huge st.under=nil end
   K.say(st,'met %s at %.0f with %.0f kg behind it: %.0f damage',IsValid(e) and e:GetClass() or 'a thing that broke',b.closing,b.mass,amount)
  end
 end
end

-- Water -----------------------------------------------------------------------------------------------------------
-- The engine floats a body whose hips are near the surface of water and leaves one that stands in the shallows
-- alone; told of shallow water, the body it stood in went down and floated (the offline trial). So only water at
-- least W.WATER_DEEP of the standing hips' height deep is told to it. Looked at every W.WATER_EVERY seconds.
W.WATER_EVERY,W.WATER_DEEP,W.WATER_ABOVE=.5,.8,300
-- The surface of the deep water a point is under, or nil. h: how high the body's hips stand.
function W.DeepWater(point,h)
 if bit.band(util.PointContents(point),CONTENTS_WATER+CONTENTS_SLIME)==0 then return nil end
 from:SetUnpacked(point.x,point.y,point.z+W.WATER_ABOVE) to:SetUnpacked(point.x,point.y,point.z)
 util.TraceLine(wet)
 local top=(result.StartSolid or result.Fraction==0) and from.z or result.Hit and result.HitPos.z or nil
 if not top then return nil end
 local ground=W.GroundUnder(point.x,point.y,point.z)
 if ground and top-ground<W.WATER_DEEP*h then return nil end
 return top
end
function W.Water(st,now)
 if now<(st.waterAt or 0) then return end
 st.waterAt=now+W.WATER_EVERY
 local surface=W.DeepWater(st.hips,st.bind.hips+st.bind.ankle)
 if surface then
  if not st.water or math.abs(st.water-surface)>1 then K.N.Water(st.id,surface) st.water=surface end
 elseif st.water then K.N.Water(st.id) st.water=nil end
end
return W
