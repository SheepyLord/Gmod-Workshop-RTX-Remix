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
 local reads,contact=0,false
 function torso:GetFrictionSnapshot()
  reads=reads+1
  if not contact then return {} end
  return {{Other=phys,Normal=Vector(0,0,1),ContactPoint=Vector(0,0,10),NormalForce=120000}}
 end
 if late then
  -- Last clear sample was less than 90 ms ago and no observer sees this
  -- actor. A softly placed obstruction still blocks the actual transition.
  owner.pos=Vector(5000,0,0)
  p.nearest=nil p.loadAt=clock+100
  check(life.Burden(ent)==nil)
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
