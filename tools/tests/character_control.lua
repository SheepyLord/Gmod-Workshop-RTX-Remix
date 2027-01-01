-- Exercise NPC carrier ownership and model-space fitting on a simulated server.
local launch,_,makeRig=assert(loadfile(arg[3]))()
-- Source decides which pairs can collide as the ragdoll spawns. An owner
-- installed after that first overlap cannot retire a queued separation task.
do
 local w=launch('server',true,{drive=true})
 w.set('mmdhl_active_ragdoll',1)
 local M,make=w.M,ents.Create
 local creator,protected=w.player(),w.player()
 local function takeover(case,collide)
  local npc=w.char({asset='asset',health=40,full=40,creator=creator})
  function npc:CPPIGetOwner()
   if case=='no-provider' then error('provider stopped') end
   return protected
  end
  local hull=npc:GetPhysicsObject()
  hull:EnableCollisions(collide)
  local carrier,owner
  ents.Create=function(class)
   local e=make(class)
   if class=='prop_ragdoll' then
    carrier=e
    local spawn=e.Spawn
    function e:Spawn()
     owner=self:GetOwner()
     assert(npc:IsSolid() and hull:IsCollisionEnabled()==collide,'leave the NPC alone at spawn')
     spawn(self)
     if case=='reset' then self:SetOwner(NULL) end
     if case=='removed' then self:Remove() end
    end
    function e:CPPISetOwner(who)
     assert(IsValid(self),'a removed carrier reached prop protection')
     self.protected=who
     if case=='mirror' then self:SetOwner(who) end
     if case=='deny' then self:Remove() end
     if case=='refuse' then return false end
     if case=='failure' then error('provider unavailable') end
     if case=='reassigned' then npc:SetNW2Int('MMDHLGeneration',77) end
     if case=='off' then w.set('mmdhl_active_ragdoll',0) end
    end
    function e:CPPIGetOwner() return self.protected end
    if case=='count' then function e:GetPhysicsObjectCount() return 17 end end
   end
   return e
  end
  w.refuseSpawn=case=='agent' and 'test rejection' or nil
  local ok=M.TakeNPC(npc)
  ents.Create,w.refuseSpawn=make,nil
  assert(carrier and owner==npc,'the NPC must own the carrier before Spawn')
  assert(hull:IsCollisionEnabled()==collide)
  if case=='count' or case=='agent' or case=='removed' or case=='deny' or case=='no-provider'
    or case=='failure' or case=='off' or case=='refuse' or case=='reassigned' then
   assert(not ok and not IsValid(carrier) and not M.Driven()[carrier])
   if case=='off' then assert(not M.active) w.set('mmdhl_active_ragdoll',1) end
  else
   assert(ok and not npc:IsSolid() and M.Waiting(npc) and carrier:GetOwner()==npc)
   assert(carrier:GetCreator()==creator,'the player remains the creator')
   assert(carrier:CPPIGetOwner()==protected,'keep the independent prop protection owner')
   for i=0,17 do assert(carrier:GetPhysicsObjectNum(i):IsCollisionEnabled()) end
   if case=='death' then
    npc:TakeDamageInfo(w.damage(500))
    assert(not M.Waiting(npc) and not IsValid(carrier:GetOwner()))
    w.advance(.2)
    assert(not IsValid(npc) and IsValid(carrier))
    return
   end
   assert(M.HandBack(npc,'fixture'))
   w.advance(1.1)
   assert(not IsValid(carrier))
  end
  assert(not M.Waiting(npc) and npc:IsSolid() and npc:GetMoveType()==MOVETYPE_STEP)
  assert(hull:IsCollisionEnabled()==collide)
  npc:Remove()
 end
 takeover('return',true)
 takeover('return',false)
 takeover('reset',true)
 takeover('mirror',true)
 takeover('removed',true)
 takeover('deny',true)
 takeover('refuse',true)
 takeover('no-provider',true)
 takeover('failure',true)
 takeover('reassigned',true)
 takeover('off',true)
 takeover('count',true)
 takeover('agent',false)
 takeover('death',true)
 -- Remove queues an entity for the next tick. Both entities still pass
 -- IsValid during the call that requested removal and in later callbacks.
 local function queued(stage,source,resting)
  local label=stage..(source and ' NPC' or ' carrier')..(resting and ' resting' or ' active')
  local npc=w.char({asset='asset',health=40,full=40,creator=creator})
  local queue,carrier,marked,later={},nil,nil,nil
  local votes,taken=0,0
  local function defer(e)
   local remove=e.Remove
   function e:IsMarkedForDeletion() return self.queued==true end
   function e:Remove()
    assert(not self.queued,label..' removed twice')
    self.queued=true
    queue[#queue+1]=function() self.Remove=remove remove(self) end
   end
  end
  local function visit(where)
   if marked then later=later or where return end
   if stage~=where then return end
   marked=source and npc or carrier
   marked:Remove()
   assert(IsValid(marked) and marked:IsMarkedForDeletion(),label)
  end
  defer(npc)
  hook.Add('MMDHLActiveCanTake','queue.vote',function(e)
   if e==npc then votes=votes+1 visit('permission') end
  end)
  hook.Add('MMDHLActiveTaken','queue.taken',function(e)
   if e==npc then taken=taken+1 end
  end)
  local inherit,begin=mmdhl.InheritCorpse,M.Drive.Begin
  mmdhl.InheritCorpse=function(e,r)
   inherit(e,r)
   if r==carrier then visit('inherit') end
  end
  M.Drive.Begin=function(st)
   local ok,why=begin(st)
   if st.ent==carrier then visit('drive') end
   return ok,why
  end
  function npc:CPPIGetOwner() visit('get protection') return protected end
  function npc:GetCreator() visit('get creator') return creator end
  ents.Create=function(class)
   local e=make(class)
   if class=='prop_ragdoll' then
    carrier=e defer(e)
    local spawn,activate,owner,get,network=e.Spawn,e.Activate,e.SetOwner,e.GetOwner,e.SetNW2Bool
    function e:GetOwner()
     if self.spawned then visit('get owner') end
     return get(self)
    end
    function e:SetOwner(who) owner(self,who) visit(self.spawned and 'restore' or 'owner') end
    function e:Spawn() spawn(self) visit('spawn') end
    function e:Activate() activate(self) visit('activate') end
    function e:SetCreator(ply) self.creator=ply visit('set creator') end
    function e:CPPISetOwner(ply)
     self.owner=ply
     if stage=='refuse' then visit('refuse') return false end
     visit('set protection')
    end
    function e:SetNW2Bool(key,value)
     network(self,key,value)
     if key=='MMDHLActiveDriven' and value then
      assert(not M.HoldLife(self,'sleep'),'an NPC carrier cannot rest before its link is complete')
      visit('publish')
     end
    end
    visit('create')
   end
   return e
  end
  local spawned,freed=w.called('Spawn'),w.called('Free')
  local ok
  if resting then ok=M.HoldLife(npc,'sleep') else ok=M.TakeNPC(npc) end
  ents.Create,mmdhl.InheritCorpse,M.Drive.Begin=make,inherit,begin
  hook.Remove('MMDHLActiveCanTake','queue.vote')
  hook.Remove('MMDHLActiveTaken','queue.taken')
  assert(marked and not ok and not M.Waiting(npc) and taken==0,label..' taken despite pending removal')
  assert(votes==1 and not later,label..' reached '..tostring(later))
  assert(npc:IsSolid() and npc:GetMoveType()==MOVETYPE_STEP and not npc:GetNW2Bool('MMDHLActiveTaken'),label)
  assert((not carrier)==(stage=='permission'),label)
  if carrier then
   assert(carrier:IsMarkedForDeletion() and not M.Driven()[carrier],label..' orphaned carrier')
   assert(not carrier:GetNW2Bool('MMDHLActiveDriven'),label)
  end
  local allocated=w.called('Spawn')-spawned
  local expected=not resting and (stage=='drive' or stage=='publish') and 1 or 0
  assert(allocated==expected and w.called('Free')-freed==allocated,label..' leaked agent')
  for _,remove in ipairs(queue) do remove() end
  w.advance(.15)
  assert(not IsValid(carrier) and not M.Waiting(npc) and not npc.MMDHLHidden,label..' stale callback')
  assert(IsValid(npc)~=source,label..' affected the wrong entity')
  if not source then
   assert(not npc:IsMarkedForDeletion() and npc:IsSolid() and npc:GetMoveType()==MOVETYPE_STEP,label)
   npc:Remove() queue[#queue]()
  end
 end
 queued('permission',true,true)
 for _,where in ipairs({'create','owner','spawn','activate','get creator','set creator','get protection',
     'set protection','refuse','get owner','restore','inherit','drive','publish'}) do
  queued(where,false,false)
  queued(where,true,false)
 end
 queued('spawn',false,true)
 queued('set protection',true,true)
 queued('publish',false,true)
 -- A request can address either half of a pair that was taken earlier.
 -- Only the removal hook should retire an agent that is already queued.
 for _,which in ipairs({'live','npc','carrier','drop','load','taken'}) do
  local npc=w.char({asset='asset',health=40,full=40,creator=creator})
  local freed=w.called('Free')
  local function mark(e)
   assert(IsValid(e))
   function e:IsMarkedForDeletion() return true end
  end
  if which=='taken' then
   hook.Add('MMDHLActiveTaken','queue.link',function(e) if e==npc then mark(e) end end)
   assert(not M.HoldLife(npc,'sleep'),'removed by the takeover callback')
   hook.Remove('MMDHLActiveTaken','queue.link')
  else
   if which=='drop' then npc.weapon=w.entity('weapon_pistol',{owner=npc,parent=npc}) end
   assert(M.TakeNPC(npc))
  end
  local rag=w.created[#w.created]
  local st=assert(M.Driven()[rag])
  assert(M.LinkedNPC(rag)==npc)
  if which=='live' then
   assert(M.HoldLife(npc,'sleep') and M.ResumeLife(rag))
   assert(M.HoldLife(rag,'passive') and M.ResumeLife(npc))
  elseif which=='npc' or which=='carrier' then
   local id,phase=st.id,st.phase
   mark(which=='npc' and npc or rag)
   assert(not M.HoldLife(rag,'sleep') and not M.HoldLife(npc,'passive'),which..' already queued')
   assert(st.id==id and st.phase==phase and not st.lifeRest and w.called('Free')==freed,which)
  elseif which=='drop' then
   hook.Add('MMDHLActiveWeaponDropped','queue.link',function(e,_,r) if e==npc and r==rag then mark(e) end end)
   assert(not M.HoldLife(rag,'sleep') and npc:IsMarkedForDeletion(),'removed while dropping a weapon')
   hook.Remove('MMDHLActiveWeaponDropped','queue.link')
  elseif which=='load' then
   assert(M.HoldLife(rag,'sleep'))
   local load=M.Burden.Load
   M.Burden.Load=function() mark(npc) end
   assert(not M.ResumeLife(rag) and st.lifeRest=='sleep','removed during the load check')
   M.Burden.Load=load
   assert(not M.ResumeLife(npc) and not M.HoldLife(rag,'passive') and st.lifeRest=='sleep')
  end
  if which=='carrier' then rag:Remove() end
  if IsValid(npc) then npc:Remove() end
  w.advance(.15)
  assert(not M.Waiting(npc) and not M.Driven()[rag] and not IsValid(rag),which)
  assert(w.called('Free')-freed==(which=='taken' and 0 or 1),which..' agent count')
 end
 for _,change in ipairs({'remove','stop','generation','dance','veto'}) do
  w.set('mmdhl_active_ragdoll_npcs',2)
  local npc=w.char({asset='asset',health=40,full=40,creator=creator})
  local votes,spawned=0,0
  hook.Add('MMDHLActiveCanTake','check.vote',function(e)
   if e~=npc then return end
   votes=votes+1
   if change=='remove' then e:Remove()
   elseif change=='stop' then w.set('mmdhl_active_ragdoll',0)
   elseif change=='generation' then e:SetNW2Int('MMDHLGeneration',72)
   elseif change=='dance' then e:SetNW2Bool('MMDVMDNPCDancing',true)
   else return false end
  end)
  ents.Create=function(class)
   if class=='prop_ragdoll' then spawned=spawned+1 end
   return make(class)
  end
  local ok,taken=pcall(M.HoldLife,npc,'sleep')
  ents.Create=make
  hook.Remove('MMDHLActiveCanTake','check.vote')
  assert(ok and not taken and votes==1 and spawned==0 and not M.Waiting(npc),change)
  if IsValid(npc) then npc:Remove() end
  if not M.active then w.set('mmdhl_active_ragdoll',1) end
 end
 -- A per-spawn add-on can change the source while the new body is being
 -- prepared. A refusal cannot leave a second actor or a frozen original.
 for _,change in ipairs({'parent','dance','death','disable'}) do
  w.set('mmdhl_active_ragdoll_npcs',2)
  local npc=w.char({asset='asset',health=40,full=40,creator=creator})
  local carrier,votes=nil,0
  hook.Add('MMDHLActiveCanTake','check.gate',function(e)
   if e==npc then votes=votes+1 end
  end)
  ents.Create=function(class)
   local e=make(class)
   if class=='prop_ragdoll' then
    carrier=e
    local spawn=e.Spawn
    function e:Spawn()
     spawn(self)
     if change=='parent' then function npc:GetParent() return creator end
     elseif change=='dance' then npc:SetNW2Bool('MMDVMDNPCDancing',true)
     elseif change=='death' then npc.health=0
     else w.set('mmdhl_active_ragdoll_npcs',0) end
    end
   end
   return e
  end
  local taken=M.HoldLife(npc,'sleep')
  ents.Create=make
  hook.Remove('MMDHLActiveCanTake','check.gate')
  assert(not taken and carrier and not IsValid(carrier) and not M.Waiting(npc),change)
  assert(votes==1 and npc:IsSolid() and npc:GetMoveType()==MOVETYPE_STEP,change)
  npc:Remove()
 end
 w.set('mmdhl_active_ragdoll',0)
 assert(not w.errors,w.errors)
end

-- The weapon, the shapes, the taken marker and the fall come after the pair is
-- registered. Each can run a hook that removes one of the two, at once or at the
-- end of the tick. The other one is as it was and nobody hears of a takeover.
local function midway(stage,late,source)
 local label=stage..(source and ' NPC' or ' carrier')..(late and ' queued' or ' at once')
 -- Only a body that the engine places gets shapes of its own here.
 local w=launch('server',true,{drive=false})
 w.set('mmdhl_active_ragdoll',1)
 local M,make=w.M,ents.Create
 local npc=w.char({asset='asset',health=40,full=40})
 local gun=w.entity('weapon_pistol',{owner=npc,parent=npc})
 local original=function() end
 npc.weapon,npc.OnEntityCopyTableFinish=gun,original
 local carrier,removed,later
 local function strike()
  if removed then return end
  removed=source and npc or carrier
  if not late then removed:Remove() return end
  function removed:IsMarkedForDeletion() return true end
  later=function() removed.IsMarkedForDeletion=nil removed:Remove() end
 end
 ents.Create=function(class)
  local e=make(class)
  if class=='prop_ragdoll' then carrier=e
  elseif stage=='shape' and class==M.Bodies.CLASS then
   local spawn=e.Spawn
   function e:Spawn() spawn(self) strike() end
  end
  return e
 end
 function gun:SetParent(to)
  self.parent=to
  if stage=='weapon' and to==carrier then strike() end
 end
 local network=npc.SetNW2Bool
 function npc:SetNW2Bool(key,value)
  network(self,key,value)
  if stage=='marker' and key=='MMDHLActiveTaken' and value then strike() end
 end
 local taken=0
 hook.Add('MMDHLActiveTaken','midway',function() taken=taken+1 end)
 hook.Add('MMDHLActiveWeaponDropped','midway',function() if stage=='fall' then strike() end end)
 local ok,result=pcall(stage=='fall' and M.HoldLife or M.TakeNPC,npc,'sleep')
 ents.Create=make
 assert(removed,label..' was never reached')
 assert(ok and not result and not w.errors,label..': '..tostring(ok and w.errors or result))
 assert(taken==0 and not M.Waiting(npc) and not M.Driven()[carrier],label..' was announced or kept')
 if later then later() end
 w.advance(1.2)
 assert(not IsValid(carrier) and IsValid(npc)==not source,label..' ended the wrong one')
 assert(w.called('Spawn')==w.called('Free'),label..' leaked an agent')
 for _,part in ipairs(w.parts) do assert(not part.valid,label..' left a shape') end
 if not source then
  assert(npc:IsSolid() and npc:GetMoveType()==MOVETYPE_STEP and not npc:GetNoDraw()
   and not npc:GetNW2Bool('MMDHLActiveTaken'),label..' changed the original')
  assert(npc.OnEntityCopyTableFinish==original and (stage=='fall' or gun.parent==npc),label..' kept what is its own')
 end
 w.set('mmdhl_active_ragdoll',0)
 assert(not w.errors,w.errors)
end
for _,stage in ipairs({'weapon','shape','marker','fall'}) do
 for _,late in ipairs({false,true}) do
  midway(stage,late,false) midway(stage,late,true)
 end
end
io.write('PASS removal during takeover\n')

-- ResolveDamage has taken the volley off its queue before it tells pain
-- listeners. A nested request cannot stand up ahead of that fatal verdict.
do
 local w=launch('server',true,{drive=true})
 w.set('mmdhl_active_ragdoll',1)
 local e,ply,A=w.ragdoll(),w.player(),w.M
 local p={ent=e,kind='ragdoll',m={state='awake'}}
 local deciding,settled=false,false
 local rest={}
 mmdhl.life={Person=function(ent) if ent==e then return p end end,rest=rest}
 function rest.Deciding(who) return who==p and deciding end
 function rest.ResolveDamage()
  if settled then return end
  assert(not deciding,'an in-flight verdict cannot be resolved twice')
  deciding=true
  assert(not A.Wake(e,NULL) and not A.Wake(e,ply),'a pain callback took the dying body')
  deciding,settled=false,true
  p.m.state,p.m.plan='dying',{}
  return true
 end
 assert(not A.Wake(e,NULL) and settled and w.called('Spawn')==0)
 p.m.state,p.m.plan='awake',nil
 assert(A.Wake(e,NULL) and w.called('Spawn')==1,'a later revival can stand')
 mmdhl.life=nil
 w.set('mmdhl_active_ragdoll',0)
 assert(not w.errors,w.errors)
end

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

-- The fitter can return polygon faces. Use a closed prism, including a
-- six-sided ring with three collinear leading vertices. Each cap has one
-- plane and no interior diagonal belongs to the hull's edge list.
local function prism(ring)
 local hull,faces={},{{},{}}
 local n=#ring
 for k,p in ipairs(ring) do
  hull[k]={p[1],p[2],-5}
  hull[k+n]={p[1],p[2],5}
  faces[1][k]=k-1
  faces[2][k]=k+n-1
  faces[k+2]={k-1,k%n,k%n+n,k-1+n}
 end
 return hull,faces
end
local rings={
 {{-3,-4.65},{3,-4.65},{3,4.65},{-3,4.65}},
 {{-3,-4.65},{0,-4.65},{3,-4.65},{3,4.65},{0,4.65},{-3,4.65}},
 {{-2,-4.65},{2,-4.65},{3,-4},{3,4},{2,4.65},{-2,4.65},{-3,4},{-3,-4}},
}
for _,ring in ipairs(rings) do
 local r=carrier('polygon'..#ring,4.65)
 r.bodies[3].hull,r.bodies[3].faces=prism(ring)
 local b=assert(M.Bind(r))
 local hull=M.Bodies.Shapes(r)[2]
 assert(#hull.planes==#ring+2 and #hull.edges==3*#ring)
 for _,plane in ipairs(hull.planes) do
  near(plane[1]:Length(),1)
  for _,point in ipairs(hull.points) do assert(plane[1]:Dot(point)<=plane[2]+1e-5) end
 end
 assert(b.armOut and b.armOut[5] and b.armOut[9])
 local pose=M.Stand(b)
 assert(M.Drive.ArmIntersects({rig=r},6,usual) and not M.Drive.ArmIntersects({rig=r},6,pose))
 assert(width(pose)>width(usual) and b.armOut[5]<.23)
 if #ring==4 then near(width(pose),width(fitted)) end
end
for i,bad in ipairs({99,-1,1.5,'x',0}) do
 local r=carrier('malformed-polygon'..i,4.65)
 r.bodies[3].hull,r.bodies[3].faces=prism(rings[3])
 r.bodies[3].faces[1][8]=bad
 assert(not M.Bind(r).armOut,'invalid final corner must invalidate the hull')
 local hull=M.Bodies.Shapes(r)[2]
 assert(#hull.planes==0 and #hull.edges==0)
end


-- Narrow legal intervals must not be skipped between two sampled slopes.
for _,case in ipairs({{4.65,43},{4.7,41},{4.74,41},{4.8,41}}) do
 local r=carrier('bounded'..case[1],case[1])
 r.bodies[6].lower[1]=case[2]
 local b=assert(M.Bind(r))
 assert(b.armOut and b.armOut[5],'reachable clearance between coarse trials')
 local pose=M.Stand(b)
 assert(not M.Drive.ArmIntersects({rig=r},6,pose))
 local p,a=pose[4],pose[5]
 local _,_,_,_,outside=M.Moves.Within(p[4],p[5],p[6],p[7],M.Moves.Joints(b,r)[5],a[4],a[5],a[6],a[7])
 near(outside,0)
end

-- Both coarse trials miss a legal 41 to 42 degree interval.
local window=carrier('window',4.74)
window.bodies[6].lower[1],window.bodies[6].upper[1]=41,42
local bounded=assert(M.Bind(window))
assert(bounded.armOut and bounded.armOut[5]>.205 and bounded.armOut[5]<.27)
local function legalShoulder(b,r,pose)
 local p,a=pose[4],pose[5]
 local _,_,_,_,outside=M.Moves.Within(p[4],p[5],p[6],p[7],M.Moves.Joints(b,r)[5],a[4],a[5],a[6],a[7])
 near(outside,0)
end
legalShoulder(bounded,window,M.Stand(bounded))
assert(not M.Drive.ArmIntersects({rig=window},6,M.Stand(bounded)))
-- A newly created NPC has its animation's actual pose. Use only available
-- shoulder range, even when an extremely tight stop precludes full clearance.
for _,limit in ipairs({-88,41,46}) do
 local r=carrier('npc'..limit,4.65)
 r.bodies[6].lower[1]=limit
 local b=assert(M.Bind(r))
 local pose=M.Stand(b)
 M.StandArm(b,pose,5,.14)
 local e=w.ragdoll()
 for i=0,17 do
  local a,p=pose[i],e.bodies[i]
  p.pos=Vector(a[1],a[2],a[3])
  p.ang=Angle(M.QuatAngles(a[4],a[5],a[6],a[7]))
  p.vel=Vector(1,2,3)
 end
 M.Drive.FitSpawnArms(e,r,b)
 local st={bodies=e.bodies,rig=r}
 local after=M.Drive.Places(st)
 legalShoulder(b,r,after)
 assert(M.Drive.ArmIntersects(st,6,after)==(limit==46))
 for i=5,7 do near(e.bodies[i].vel:Distance(Vector(1,2,3)),0) end
end
-- Forearm against thigh with no hand contact. This can recoil on the
-- initial Source solve, before the internal leg solver takes over.
local thigh=carrier('forearm-thigh',2,{mode='custom',pairs={{6,12},{10,15}}})
for _,index in ipairs({13,16}) do thigh.bodies[index].hull=box(2,2,7) end
w.set('mmdhl_active_ragdoll_leg_self_collision',M.LEG_INTERNAL)
local clear=assert(M.Bind(thigh))
assert(clear.armOut and not M.Drive.ArmIntersects({rig=thigh},6,M.Stand(clear)))
w.set('mmdhl_active_ragdoll_leg_self_collision',M.LEG_OFF)
assert(not M.Bind(thigh).armOut)
w.set('mmdhl_active_ragdoll_leg_self_collision',M.LEG_INTERNAL)

-- Incomplete triangles and arbitrary tables cannot be treated as known geometry.
local cases={
 function(r) r.bodies[7].faces=nil end,
 function(r) r.bodies[7].faces=5 end,
 function(r) r.bodies[7].faces={{0,1}} end,
 function(r) r.bodies[7].faces={false,{},false,false} end,
 function(r) r.bodies[7].faces={{0,1,42},{0,2,4},{1,4,5},{1,5,7}} end,
 function(r) r.bodies[7].hull[1]=false end,
 function(r) r.bodies[7].hull[1]={0,0} end,
 function(r) r.bodies[7].hull[1]={0,math.huge,0} end,
 function(r) r.bodies[7].hull=false end,
 function(r) r.bodies[7]=false end,
 function(r) r.bodies=1 end,
 function(r) r.physicsOverrides=1 end,
 function(r) r.physicsOverrides={collisions=3} end,
 function(r) r.physicsOverrides={collisions={mode='custom',pairs={false}}} end,
 function(r) r.physicsOverrides={collisions={mode='custom',pairs={{6,2},{-1,2}}}} end,
 function(r) r.physicsOverrides={collisions={mode='custom',pairs=1}} end,
}
for i,mutate in ipairs(cases) do
 local r=carrier('malformed'..i,4.65)
 mutate(r)
 local b=assert(M.Bind(r))
 assert(not (b.armOut and b.armOut[5]),'invalid hull or profile '..i)
 M.Drive.FitSpawnArms(w.ragdoll(),r)
end
for i,limits in ipairs({{-88},{-88,'bad',-80},{-88,0/0,-80},{-88,-math.huge,-80},{89,-80,-80}}) do
 local r=carrier('range'..i,4.65)
 r.bodies[6].lower=limits
 local b=assert(M.Bind(r))
 assert(not (b.armOut and b.armOut[5]) and not M.Moves.Joints(b,r)[5].known)
 assert(not M.ElbowLimits(r,'L_UpperArm'))
end

-- Three fit policies can coexist. Reusing a key cannot change the pose or
-- body ID that another live (possibly gripped) character already owns.
local shared=carrier('same',4.65)
mmdhl.GetRig=function(e) return e.asset and shared end
local function acquire()
 local e=w.ragdoll()
 assert(M.Wake(e,NULL))
 local st=M.Driven()[e]
 near(width(st.bind.stand),width(M.Stand(M.Bind(shared))))
 return st
end
w.ground=0
w.set('mmdhl_active_ragdoll_drive',0)
assert(not M.Bind(carrier('placed',4.65)).armOut)
local placedBody=acquire()
local saved=placedBody.bind
assert(M.Drive.ArmIntersects(placedBody,6,saved.stand))
w.set('mmdhl_active_ragdoll_drive',1)
local hosted=acquire()
assert(hosted.body~=placedBody.body and hosted.bind~=saved and placedBody.bind==saved)
assert(not M.Drive.ArmIntersects(hosted,6,hosted.bind.stand))
local before=w.called('Body')
w.set('mmdhl_active_ragdoll_drive',0)
assert(acquire().bind==saved and w.called('Body')==before)
assert(M.HoldLife(placedBody.ent,'sleep') and not placedBody.id)
w.set('mmdhl_active_ragdoll_drive',1)
assert(M.ResumeLife(placedBody.ent))
w.getUp={3,1}
for _=1,600 do
 w.advance(1/66) w.tick()
 if placedBody.id then break end
end
assert(placedBody.id and placedBody.host and placedBody.bind==hosted.bind and placedBody.body==hosted.body)
assert(w.called('Body')==before,'resume should reuse the matching fit')

shared=carrier('hand-thigh',2,{mode='custom',pairs={{7,12},{11,15}}})
shared.bodies[13].hull=box(2,3.5,6)
shared.bodies[16].hull=box(2,3.5,6)
w.set('mmdhl_active_ragdoll_leg_self_collision',M.LEG_OFF)
local off=acquire()
local initial=off.bind
assert(not initial.armOut)
w.set('mmdhl_active_ragdoll_leg_self_collision',M.LEG_INTERNAL)
local internal=acquire()
assert(internal.body~=off.body and internal.bind.armOut and initial==off.bind)
assert(not M.Drive.ArmIntersects(internal,7,internal.bind.stand))
w.set('mmdhl_active_ragdoll_leg_self_collision',M.LEG_SOURCE)
local source=acquire()
assert(internal.bind==source.bind and internal.body==source.body,'both enabled leg modes need clearance')
-- Changing the fit policy during a grip leaves ownership, the local pivot and
-- the native agent alone. Releasing must restore the original arm mass.
local selected=source.ent.bodies[6]
local mass=selected:GetMass()
local user=w.player({weapon=w.entity('weapon_physgun'),keys={[IN_ATTACK]=true}})
local hit=selected:GetPos()+Vector(1,2,0)
user.trace={Entity=source.ent,PhysicsBone=6,HitPos=hit}
user.aim=(hit-user:EyePos()):GetNormalized()
assert(w.hooks.PhysgunPickup['MMDHL.Active'](user,source.ent)==false)
local grip,id,fit=assert(source.drag),source.id,source.bind
local at=Vector(grip.at)
local builds=w.called('Body')
for _,drive in ipairs({0,1}) do
 w.set('mmdhl_active_ragdoll_drive',drive)
 w.set('mmdhl_active_ragdoll_leg_self_collision',drive)
 w.advance(.015) w.tick()
 assert(source.id==id and source.bind==fit and source.drag==grip and grip.grab==6)
 near(grip.at:Distance(at),0)
end
user.keys[IN_ATTACK]=nil w.advance(.015) w.tick()
assert(not source.drag and not source.held and not source.grip and w.called('Body')==builds)
near(selected:GetMass(),mass)
local freed=w.called('FreeBody')
w.set('mmdhl_active_ragdoll',0)
assert(w.called('FreeBody')==freed+4,'all four completed fits were freed exactly once')
assert(not w.errors,w.errors)
-- Drive the public entry points through first observation and cleanup. A
-- missing optional hull falls back. A malformed policy must allocate nothing.
w.set('mmdhl_active_ragdoll',1)
local function checkWake(r,expected)
 shared=r
 local e=w.ragdoll()
 for i=0,17 do e.bodies[i].GetFrictionSnapshot=function() return {} end end
 local starts,ends=w.called('Spawn'),w.called('Free')
 assert(M.Wake(e,NULL)==expected,'Wake '..tostring(r.key))
 local st=M.Driven()[e]
 if expected then
  assert(st)
  w.advance(.015)
  assert(M.Drive.Before(st,w.now))
  M.Release(e,'fixture')
  assert(w.called('Spawn')==starts+1 and w.called('Free')==ends+1)
 else
  assert(not st and w.called('Spawn')==starts and w.called('Free')==ends)
 end
end
for i,mutate in ipairs(cases) do
 local r=carrier('admission'..i,4.65)
 mutate(r)
 checkWake(r,i<=11)
end
local anonymous=carrier('no-key',4.65) anonymous.key=nil
checkWake(anonymous,false)
checkWake(carrier('default',4.65),true)
checkWake(carrier('none',4.65,{mode='none'}),true)
checkWake(carrier('empty-list',4.65,{mode='custom'}),true)
local text=carrier('numbers',4.65)
text.bodies[7].lower={'-88','-80','-80'}
local limits=assert(M.ElbowLimits(text,'L_Forearm'))
for _,v in ipairs(limits) do assert(type(v)=='number') end
checkWake(text,true)
local large=carrier('not-single',4.65)
large.bodies[7].lower[1]=-1e80
assert(not M.ElbowLimits(large,'L_Forearm'))
checkWake(large,true)
-- A bad hull point can also arrive through a foot rather than an arm.
-- It must not reach the engine as a non-representable trace coordinate.
local trace=util.TraceLine
util.TraceLine=function(t)
 for _,v in ipairs({t.start,t.endpos}) do
  assert(M.RigTriple({v.x,v.y,v.z}),'invalid support probe')
 end
 return trace(t)
end
for i,x in ipairs({1,-1e80,-math.huge,0/0}) do
 local foot=carrier('foot'..i,4.65)
 foot.bodies[15].hull[1]={x,0,-2.9}
 checkWake(foot,true)
end
util.TraceLine=trace
for _,mode in ipairs({'invalid','custom'}) do
 shared=carrier('actor-'..mode,4.65,{mode=mode,pairs={false}})
 local npc=w.char({asset='asset',health=100,full=100})
 local starts,carriers=w.called('Spawn'),#w.created
 assert(not M.TakeNPC(npc) and not M.Waiting(npc))
 assert(w.called('Spawn')==starts and #w.created==carriers)
 npc:Remove()
end
w.set('mmdhl_active_ragdoll',0)
assert(w.called('Body')==w.called('FreeBody'))
assert(not w.errors,w.errors)
io.write('PASS generated stance\n')
do return end

-- From here on the text belongs to the Life harness: test_character_control.py puts it
-- there, behind the landing and state fixtures. What a hook can do from inside a verdict.
local function bullet(ent,amount,group)
 local d=damage(amount,DMG_BULLET,NULL,{pos=Vector(0,0,44)})
 if group then hook.Run('ScaleNPCDamage',ent,group,d) end
 hook.Run('EntityTakeDamage',ent,d)
 hook.Run('PostEntityTakeDamage',ent,d,true)
end

-- The change of stage and the blow to somebody who feels nothing are told inside the
-- verdict. Both find the injury paid, and neither can get her out of a fatal one.
function S.verdict_hooks()
 local life,host,first=stateActors()
 goes(first)
 local R=life.rest
 for _,event in ipairs({'MMDHLLifeStage','MMDHLLifeBlow'}) do
  for _,fatal in ipairs({true,false}) do
   local label=event..(fatal and ' fatal' or ' harmless')
   RunConsoleCommand('mmdhl_life_mortal',fatal and '15' or '100')
   RunConsoleCommand('mmdhl_life_passive_after',event=='MMDHLLifeStage' and '5' or '0')
   RunConsoleCommand('mmdhl_life_passive_cap','50')
   local ent=ragdoll({rig=rig})
   comes(ent,'ragdoll') pass(.2)
   local p=life.cast[ent]
   if event=='MMDHLLifeBlow' then check(R.Change(p,'passive',clock),label..' passive first') pass(.2) end
   local calls,seen=0,{}
   hook.Add(event,'Verdict',function(body)
    if body~=ent or calls>0 then return end
    calls=calls+1
    seen.deciding,seen.harm=R.Deciding(p),R.Snapshot(p,clock).harm
    seen.lifeless=fatal and life.Asked(host,ent,'lifeless','',p.selection)
    seen.wake=R.Change(p,'wake',clock)
   end)
   bullet(ent,20) settle()
   hook.Remove(event,'Verdict')
   check(calls==1 and near(seen.harm or 0,20),label..' heard '..calls..' time(s), harm '..tostring(seen.harm))
   check(seen.deciding==fatal and not R.Deciding(p),label..' decision lifetime')
   if fatal then
    check(not seen.wake and not seen.lifeless and p.m.plan and p.rest=='dead',label..' was evaded')
    pass(150) check(p.m.state=='dead',label..' never ended')
   else check(seen.wake and not p.m.plan and not p.m.passive,label..' blocked an ordinary choice') end
   goes(ent)
  end
 end
 -- A listener strikes her once more and has that worked out at once. The lighter hit comes
 -- and goes inside the fatal one and does not stand in for it.
 RunConsoleCommand('mmdhl_life_mortal','100') RunConsoleCommand('mmdhl_life_headshot','1')
 for _,event in ipairs({'MMDHLLifeStage','MMDHLLifeBlow'}) do
  RunConsoleCommand('mmdhl_life_passive_after',event=='MMDHLLifeStage' and '5' or '0')
  local ent=ragdoll({rig=rig})
  comes(ent,'ragdoll') pass(.2)
  local p=life.cast[ent]
  if event=='MMDHLLifeBlow' then check(R.Change(p,'passive',clock),'nested: passive first') pass(.2) end
  local before,within,after,wake
  hook.Add(event,'Verdict',function(body)
   if body~=ent or before~=nil then return end
   before=R.Deciding(p) bullet(ent,1) R.Snapshot(p,clock) after=R.Deciding(p)
  end)
  hook.Add('MMDHLLifeBlow','Within',function(body)
   if body==ent and before~=nil and after==nil then within,wake=R.Deciding(p),R.Change(p,'wake',clock) end
  end)
  bullet(ent,20,1) settle()
  hook.Remove(event,'Verdict') hook.Remove('MMDHLLifeBlow','Within')
  check(before and within and after,event..' nested: open '..tostring(before)..', '..tostring(within)..', '..tostring(after))
  check(not wake and p.m.plan and p.rest=='dead' and not R.Deciding(p),event..' nested: the lighter hit hid the fatal one')
  pass(150) check(p.m.state=='dead',event..' nested: never ended')
  goes(ent)
 end
 RunConsoleCommand('mmdhl_life_passive_after','0')
 RunConsoleCommand('mmdhl_life_headshot','0')
end

-- A drop ends its own grip, also when no flight can begin: in the middle of a landing's
-- verdict, or when the settlement changes who drives the body. Never a newer one.
function S.verdict_grip()
 local q,_,_,life=dropScene()
 local R=life.rest
 local function pick(ent,bone)
  q.player.trace={Entity=ent,PhysicsBone=bone}
  hook.Run('OnPhysgunPickup',q.player,ent)
 end
 for _,mode in ipairs({'settling','driven','newer'}) do
  local ent,p=q.make()
  pick(ent,6)
  check(p.heldBy==q.player and p.movedBy==q.player and p.heldBody==6,mode..' pickup')
  p.landing={id=1,settling=mode=='settling' or nil,pending=mode~='settling' and {} or nil}
  local resolve=R.ResolveDamage
  function R.ResolveDamage()
   p.landing.pending=nil
   if mode=='driven' then p.driven=true else pick(ent,10) end
  end
  hook.Run('PhysgunDrop',q.player,ent)
  R.ResolveDamage,p.driven,p.landing=resolve,nil,nil
  if mode=='newer' then check(p.heldBy==q.player and p.heldBody==10 and p.b.gripped,'the drop ended a newer grip')
  else check(not p.heldBy and not p.movedBy and not p.heldBody and not p.b.gripped,mode..' left the grip behind') end
  goes(ent)
 end
end

-- Pending harm is more than a landing. A shot of the same tick is worked out before the
-- hand closes or opens, so nobody is lifted or let go as if she were awake.
function S.verdict_pickup()
 local q,_,_,life=dropScene()
 life.HeadFaint=q.headDecision
 RunConsoleCommand('mmdhl_life_headshot','0')
 local happen,awake=life.Happen,0
 function life.Happen(ent,kind,...)
  local p=life.cast[ent]
  if (kind=='lift' or kind=='release' or kind=='drop') and p and p.m.state=='awake' and not p.m.plan then awake=awake+1 end
  return happen(ent,kind,...)
 end
 for _,drop in ipairs({false,true}) do
  for _,fatal in ipairs({true,false}) do
   local label=(drop and 'drop ' or 'pickup ')..(fatal and 'fatal' or 'head')
   RunConsoleCommand('mmdhl_life_mortal',fatal and '5' or '250')
   RunConsoleCommand('mmdhl_life_head_faint',fatal and '0' or '100')
   local ent,p=q.make()
   q.player.trace={Entity=ent,PhysicsBone=6}
   if drop then hook.Run('OnPhysgunPickup',q.player,ent) pass(.2) end
   awake=0
   bullet(ent,20,1)
   check(not p.m.plan and not p.m.faint,label..' waits for the end of the tick')
   hook.Run(drop and 'PhysgunDrop' or 'OnPhysgunPickup',q.player,ent)
   if fatal then check(p.m.plan,label..' is not dying') else check(p.m.state=='out' and p.cause=='head',label..' did not faint') end
   check((p.heldBy==q.player)==not drop and (p.movedBy==q.player)==not drop,label..' grip')
   settle() pass(.1)
   check(awake==0 and (p.m.headHits or 0)==(fatal and 0 or 1),label..' reacted as if awake, or twice')
   goes(ent)
  end
 end
end

-- Several reports of one landing. Two refusals ahead of a weaker limb leave the amount that
-- was approved before them. A part settled by a copy without a word, raised while the
-- pelvis recoils, still gets its one response, although no second flight follows.
function S.verdict_reports()
 local q,_,L,life=dropScene()
 local happen,care=life.Happen,life.Care
 local land,witness=0,0
 function life.Happen(ent,kind,...)
  if kind=='land' then land=land+1 end
  return happen(ent,kind,...)
 end
 function life.Care(...) witness=witness+1 return care(...) end
 for refusals=1,3 do
  local ent,p=q.make()
  ent.bodies[0].v=Vector(0,0,-730)
  q.touch(ent,2,690)
  report(ent,DMG_FALL,23,NULL)
  for _=1,refusals do report(ent,DMG_FALL,35,NULL,false) end
  q.touch(ent,14,500)
  pass(.15,.015)
  check(near(p.m.harm or 0,23,.025) and #q.calls==0,refusals..' refusals left '..tostring(p.m.harm))
  goes(ent)
 end
 for _,raised in ipairs({35,10}) do
  local ent,p=q.make()
  land,witness=0,0
  ent.bodies[0].v=Vector(0,0,-600)
  q.touch(ent,2,600) report(ent,DMG_FALL,12,NULL)
  life.rest.Snapshot(p,clock)
  pass(.008,.008)
  check(land==0 and near(p.m.harm,12,.025),'the copy settled the first part without a word')
  ent.bodies[0].v=Vector(0,0,230)
  L.Travel(nil,p,ent.bodies[0].v,clock,Vector(0,0,23),false)
  pass(.008,.008)
  report(ent,DMG_FALL,10,NULL) pass(.006,.006)
  report(ent,DMG_FALL,raised,NULL) pass(.006,.006)
  pass(.12,.015)
  local once=raised>12 and 1 or 0
  check(near(p.m.harm,math.max(raised,12),.025) and #q.calls==0,raised..' charge '..p.m.harm)
  check(land==once and witness==once,raised..' responses '..land..' / '..witness)
  goes(ent)
 end
 -- One more limb comes down while the pelvis still rises. That is no second flight either, and
 -- a report that follows it answers for the same landing: one response, whoever gives it.
 for _,after in ipairs({0,9,40}) do
  local ent,p=q.make()
  land,witness=0,0
  ent.bodies[0].v=Vector(0,0,-600)
  q.touch(ent,2,600) report(ent,DMG_FALL,12,NULL)
  life.rest.Snapshot(p,clock)
  pass(.008,.008)
  ent.bodies[0].v=Vector(0,0,230)
  L.Travel(nil,p,ent.bodies[0].v,clock,Vector(0,0,23),false)
  pass(.008,.008)
  report(ent,DMG_FALL,10,NULL) pass(.006,.006)
  report(ent,DMG_FALL,35,NULL) pass(.006,.006)
  ent.bodies[2].v=Vector(0,0,-400)
  q.touch(ent,2,400)
  if after>0 then report(ent,DMG_FALL,after,NULL) end
  pass(.006,.006) pass(.12,.015)
  check(near(p.m.harm,math.max(after,35),.05) and #q.calls==0,'another limb, then '..after..': charge '..p.m.harm)
  check(land==1 and witness==1,'another limb, then '..after..': responses '..land..' / '..witness)
  goes(ent)
 end
end

-- A head hit decides something only where somebody can faint from one.
function S.verdict_chance()
 local life,host,first=stateActors()
 goes(first)
 local R=life.rest
 RunConsoleCommand('mmdhl_life_headshot','0')
 for _,chance in ipairs({0,100}) do
  RunConsoleCommand('mmdhl_life_head_faint',tostring(chance))
  local ent=ragdoll({rig=rig})
  comes(ent,'ragdoll') pass(.2)
  local p=life.cast[ent]
  local deciding,slept
  hook.Add('MMDHLLifeFeeling','Chance',function(body,kind)
   if body~=ent or kind~='pain' then return end
   deciding,slept=R.Deciding(p),R.Change(p,'sleep',clock)
  end)
  bullet(ent,20,1) settle()
  hook.Remove('MMDHLLifeFeeling','Chance')
  check(deciding==(chance>0) and slept==(chance==0),chance..' percent: '..tostring(deciding)..', '..tostring(slept))
  check((p.m.headHits or 0)==(chance>0 and 1 or 0),chance..' percent: '..tostring(p.m.headHits)..' decisions')
  goes(ent)
 end
 local player=you({host=false}) comes(player,'player') pass(.1)
 local p=life.cast[player]
 p.notifyingHit,p.notifyingAt=R.Contact(p,{heads={20}}),CurTime()
 check(not R.Deciding(p),'a player cannot faint from a head hit')
 p.notifyingHit.lethal=true
 check(R.Deciding(p),'a fatal one is still decided first')
 p.notifyingHit=nil
 goes(player)
end
