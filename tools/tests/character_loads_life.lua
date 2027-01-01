-- Inserted after the character-state helpers in hotloader_life_harness.
function S.loaded_faint()
 waterWorld()
 local life,owner,ent,_,request=stateActors()
 goes(ent)
 local npc=E.new('npc_citizen',{rig=rig,health=120})
 comes(npc,'npc') pass(.2)
 local parked,late=arg[4]=='parked',arg[4]=='late'
 local resumes=0
 local actor={ent=ent,phase='down',lifeRest='faint',npc=npc}
 mmdhl.active={
  active=true,HoldLife=function() return true end,
  ResumeLife=function() resumes=resumes+1 actor.lifeRest=nil return true end,
  LinkedNPC=function(e) if e==ent then return npc end end,
  LooseLife=function(e) return e==ent and actor.lifeRest~=nil end,
  Driven=function() return {[ent]=actor} end}
 check(request('faint',npc),'faint accepted')
 ent:SetNW2Bool('MMDHLActiveDriven',true)
 comes(ent,'body',{of=npc,driven=true}) changes(npc,{hidden=true}) pass(.2)
 local p=life.cast[ent]
 if parked then mmdhl.active.active=false actor.parked=true end
 local box=E.new('prop_physics',{pos=Vector(0,0,20)})
 local phys=body(false) box.bodies[0]=phys
 function box:GetMoveType() return MOVETYPE_VPHYSICS end
 function box:GetPhysicsObjectCount() return 1 end
 function box:IsVehicle() return false end
 function box:GetParent() return NULL end
 function box:WorldToLocal(v) return v-self.pos end
 function box:LocalToWorld(v) return self.pos+v end
 function phys:GetPos() return box.pos end
 function phys:GetMass() return 200 end
 function phys:GetEntity() return box end
 local torso=ent.bodies[2] torso.asleep=false
 local reads,contact,previous=0,false,nil
 function torso:GetFrictionSnapshot()
  reads=reads+1
  if previous then return previous end
  if not contact then return {} end
  return {{Other=phys,Normal=Vector(0,0,1),ContactPoint=Vector(0,0,10),NormalForce=120000}}
 end
 if late or arg[4]=='capacity' then
  -- Last clear sample was less than 90 ms ago and no observer sees this
  -- actor. A softly placed obstruction still blocks the actual transition.
  owner.pos=Vector(5000,0,0)
  p.nearest=nil p.loadAt=clock+100
  if late then
   check(life.Burden(ent)==nil)
  else
   previous={}
   for i=1,12 do
    local item=E.new('prop_physics',{pos=Vector(0,0,20)})
    local ph=body(false)
    item.bodies[0]=ph
    for _,method in ipairs({'GetMoveType','GetPhysicsObjectCount','IsVehicle','GetParent','WorldToLocal','LocalToWorld'}) do
     item[method]=box[method]
    end
    function ph:GetPos() return item.pos end
    function ph:GetMass() return .5 end
    function ph:GetEntity() return item end
    previous[i]={Other=ph,Normal=Vector(0,0,1),ContactPoint=Vector(0,0,10),NormalForce=300}
   end
   local before=life.Burden(ent,true)
   check(before and before.mass==6 and not before.blocked,'safe light contacts before the deadline')
   previous=nil
  end
  p.m.outTill=clock+.01 p.nextAt,p.nextStep=0,0
  contact=true
  pass(.075)
 elseif parked then
  -- No collision callback while parked. Use the normal slow nearby check.
  contact=true pass(2.5)
 else
  contact=true
  life.Impact(ent,torso,90,box) pass(.25)
 end
 check(life.Blocked(ent) and resumes==0,'a retained carrier must see the load before recovery')
 pass(25)
 check(resumes==0 and p.m.state=='out' and p.facts.blocked and actor.lifeRest=='faint','wait under sustained load')
 check(p.m.lungs and p.m.lungs.compression>.8,'chest pressure reaches breathing')
 check(reads<=72,'no frame-rate burden scans: '..reads)
 contact=false pass(3)
 check(resumes==1 and p.m.state=='awake' and not life.Blocked(ent),'resume once after real release')
 check(p.m.lungs.compression<.1,'compression fades separately from recovery')
 if parked then
  goes(ent)
 else
  ent.valid=false p.nextAt=0 pass(.2)
 end
 check(not life.burdens[ent] and not life.Pairs.of[ent],'removed carrier releases the contact record')
 pass(.1)
 check(not next(life.cast) and not created['MMDHL.Life'],'no recurring work after the last carrier')
end

function S.loaded_passive()
 waterWorld()
 local life,owner=serverSide(),you()
 local e=ragdoll({rig=rig})
 comes(e,'ragdoll')
 local p=life.cast[e]
 check(life.Asked(owner,e,'passive','',life.Selection(e).token),'passive before the first mind update')
 local chest,box=e.bodies[2],E.new('prop_physics',{pos=Vector(0,0,20)})
 local block=body(false) box.bodies[0]=block
 function box:GetMoveType() return MOVETYPE_VPHYSICS end
 function box:GetPhysicsObjectCount() return 1 end
 function box:IsVehicle() return false end
 function box:GetParent() return NULL end
 function box:WorldToLocal(v) return v-self.pos end
 function box:LocalToWorld(v) return self.pos+v end
 function block:GetPos() return box.pos end
 function block:GetMass() return 85 end
 function block:GetEntity() return box end
 local samples,snapshots=0,0
 local read=life.Burden
 life.Burden=function(actor,...)
  if actor==e then samples=samples+1 end
  return read(actor,...)
 end
 function chest:GetFrictionSnapshot()
  snapshots=snapshots+1
  return {{Other=block,Normal=Vector(0,0,1),ContactPoint=Vector(0,0,10),NormalForce=51000}}
 end
 pass(6)
 check(not p.nearest and samples==0 and snapshots==0,'no idle burden scan')
 owner.pos=Vector(1700,0,0) chest.asleep=false e.bodies[0].asleep=false
 pass(2)
 check(samples==0,'no need to inspect a distant passive body')
 owner.pos=Vector(200,0,0)
 pass(1.65)
 check(life.Blocked(e) and snapshots>0,'nearby passive body with a quiet load')
 local l=life.burdens[e]
 check(l.compression>.8 and p.m.manualPassive and not p.m.faint,'pressure without waking')
 pass(4)
 check(p.m.lungs and p.m.lungs.compression>.5,'the breathing record receives the load')
 box.valid=false
 pass(1.6)
 check(not life.Blocked(e) and p.m.manualPassive,'load removed, still passive')
 goes(e)
end
