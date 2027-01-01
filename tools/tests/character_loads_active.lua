-- Run in the real Active harness, with its real retained NPC helper.
function scenarios.loaded_resume()
 local parked,removed=arg[4]=='parked',arg[4]=='removed'
 arg[4]=nil -- the active harness reserves this argument for a custom rig
 local w,n,e,st,A=restingActor()
 if parked then w.set('mmdhl_active_ragdoll',0) end
 local c=w.prop(200,{pos=Vector(0,0,20)})
 function c:WorldToLocal(at) return at-self.pos end
 function c:LocalToWorld(at) return at+self.pos end
 function c.phys:GetEntity() return c end
 local contact=false
 local chest=e.bodies[2]
 function chest:GetFrictionSnapshot()
  if not contact then return {} end
  return {{Other=c.phys,Normal=Vector(0,0,1),NormalForce=120000,ContactPoint=Vector(0,0,10)}}
 end
 chest.asleep=false e.bodies[0].pos.z=8
 ents.FindInBox=function() return {} end
 mmdhl.life={cast={}}
 dofile(folder..'/life_burden.lua')
 check(not mmdhl.life.Burden(e),'initially free')
 contact=true w.advance(.015)
 check(not A.ResumeLife(e) and st.lifeRest and A.Waiting(n),'last-moment contact stops handoff')
 check(mmdhl.life.Blocked(e) and not st.id,'restraint needs no native slot')
 if removed then
  e:Remove()
  check(not mmdhl.life.burdens[e],'an uncast carrier must leave no burden record')
  return
 end
 contact=false w.advance(.55)
 check(A.ResumeLife(e),'recovery allowed after release')
 if parked then check(w.home(n,4) and not A.Waiting(n),'the disabled controller can hand back again') end
 check(not w.errors,w.errors)
end
