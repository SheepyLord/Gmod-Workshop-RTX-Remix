-- Exercise Active's real server hooks against its regular Source fixtures.
local function restingActor()
 local w=game('server',true,{drive=true})
 w.set('mmdhl_active_ragdoll',1)
 w.set('mmdhl_active_ragdoll_npcs',2)
 w.ground=0
 local n=w.char({asset='asset',health=100,full=100,pos=Vector(10,20,0)})
 local A=w.M
 check(A.HoldLife(n,'sleep'),'take a standing NPC directly to its loose body')
 local e=w.created[1]
 local st=e and A.Driven()[e]
 check(st and not st.id and st.phase=='down' and A.AtRest(st) and A.LinkedNPC(e)==n and A.Waiting(n),'linked body')
 return w,n,e,st,A
end

function scenarios.held_carrier()
 local w,n,e,st,A=restingActor()
 local function ticks(k)
  for _=1,k do w.advance(1/66) w.tick() end
  check(not w.errors,w.errors)
 end
 check(not A.HoldLife(e,'kill') and not A.HandBack(n,'dance'),'no terminal or unrequested handoff')
 w.set('mmdhl_active_ragdoll_max',1)
 local other=w.ragdoll({pos=Vector(600,10,0)})
 check(A.Wake(other,NULL),'the resting body left the slot available')
 ticks(240)
 check(n.nodraw and A.Waiting(n) and st.phase=='down' and st.lifeRest=='sleep' and not st.id)
 check(A.HoldLife(e,'passive') and n.health==100,'different manual condition')
 local another=w.char({asset='asset',health=100,full=100,pos=Vector(120,80,0)})
 check(A.HoldLife(another,'faint'),'a full budget still permits a loose NPC')
 ticks(260)
 check(A.Waiting(n) and A.Waiting(another) and not st.id and st.lifeRest=='passive')
 e.bodies[6]:EnableMotion(false)
 check(A.ResumeLife(e),'eligibility can be restored while pinned')
 ticks(170)
 check(not e.bodies[6]:IsMotionEnabled() and not st.id and A.Waiting(n),'no unfreeze or instant standing')
 e.bodies[6]:EnableMotion(true)
 A.Release(other,'test')
 w.getUp={3,1}
 for _=1,550 do
  ticks(1)
  if st.id or not A.Waiting(n) then break end
 end
 check(st.id or not A.Waiting(n),'recovery can resume after support returns: '..tostring(st.getup)..' '..tostring(st.quietAt)..' '..tostring(st.phase))
 w.set('mmdhl_active_ragdoll',0)
 hook.Run('PreCleanupMap')
 check(not w.errors,w.errors)
end

function scenarios.resting_switch()
 local w,n,e,st,A=restingActor()
 w.set('mmdhl_active_ragdoll',0)
 check(not A.Awake() and A.LinkedNPC(e)==n and st.parked and not st.id)
 check(w.hookCount('MMDHL.RestingNPC')>0 and not w.hooks.Tick['MMDHL.RestingNPC'],'lifecycle hooks only')
 e:TakeDamageInfo(w.damage(5))
 check(n.health==95 and not st.id,'ordinary damage still reaches the linked NPC once')
 w.set('mmdhl_active_ragdoll',1)
 check(not st.parked and A.Waiting(n) and not st.id and not w.errors,w.errors)
 w.advance(4) w.tick()
 check(A.Waiting(n) and st.lifeRest=='sleep' and not st.id,'no silent wake')
 w.set('mmdhl_active_ragdoll',0)
 e:TakeDamageInfo(w.damage(120))
 check(n.dead and e.valid and not e.MMDHLStandsIn and not A.Waiting(n),'genuine death transfers one corpse')
 check(w.hookCount('MMDHL.RestingNPC')==0 and not w.errors,w.errors)
end

function scenarios.resting_damage()
 local w,n,e,st,A=restingActor()
 local offer=w.hooks.EntityTakeDamage['MMDHL.Active']
 local post=w.hooks.PostEntityTakeDamage['MMDHL.Active']
 local d=w.damage(12)
 offer(e,d) post(e,d,false)
 check(n.health==100 and not st.pending,'a rejected proxy hit does nothing')
 n.immune=true e:TakeDamageInfo(w.damage(20)) n.immune=nil
 check(n.health==100 and not st.pending,'an immune NPC is not hurt through its carrier')
 local original=n.TakeDamageInfo
 n.TakeDamageInfo=function() error('external hook') end
 e:TakeDamageInfo(w.damage(4))
 check(w.errors and w.errors:find('external hook') and not st.passing and not st.pending and not st.forwarded,
  'a failed external callback cannot poison the next hit')
 n.TakeDamageInfo=original w.errors=nil
 d=w.damage(8)
 offer(e,d) post(e,d,true) post(e,d,true)
 check(n.health==92 and not st.pending and not st.id,'one injury after duplicate reports')
 e:TakeDamageInfo(w.damage(7))
 check(n.health==85 and not st.id and st.lifeRest=='sleep','a second independent injury in the same tick')
 w.set('mmdhl_active_ragdoll',0)
 n:Remove()
 check(not e.valid and not A.Waiting(n) and not A.Has(e) and w.hookCount('MMDHL.RestingNPC')==0,'removal releases the retained carrier')
 check(not w.errors,w.errors)
end

function scenarios.parked_recovery()
 local w,n,e,st,A=restingActor()
 w.set('mmdhl_active_ragdoll',0)
 check(st.parked and not A.Awake() and not st.id)
 e.bodies[7]:EnableMotion(false)
 check(not A.ResumeLife(e) and st.lifeRest and A.Waiting(n),'a frozen hand keeps the parked body')
 e.bodies[7]:EnableMotion(true)
 e.bodies[0].pos.z=120
 check(not A.ResumeLife(e),'the body is still suspended')
 e.bodies[0].pos.z=8
 check(A.ResumeLife(e) and A.Waiting(n),'the clear handoff starts without instant standing')
 check(w.home(n,4) and not A.Waiting(n),'the grounded NPC is itself again')
 check(w.hookCount('MMDHL.RestingNPC')==0 and not w.errors,w.errors)
end

function scenarios.resting_grip()
 for _,drive in ipairs({false,true}) do
  local w=game('server',true,{drive=drive})
  w.set('mmdhl_active_ragdoll',1)
  local A=w.M
  local n=w.char({asset='asset',health=100,full=100,pos=Vector(10,20,0)})
  check(A.TakeNPC(n))
  local e=w.created[1]
  local st=A.Driven()[e]
  local ply=w.player({weapon=w.entity('weapon_physgun'),keys={[IN_ATTACK]=true}})
  ply.trace={Entity=e,PhysicsBone=6,HitPos=e.bodies[6]:GetPos()+Vector(1,1,1)}
  w.hooks.PhysgunPickup['MMDHL.Active'](ply,e)
  local d=st.drag
  check(d and d.grab==6 and A.HoldLife(e,'faint'),'an owned pivot')
  for _=1,20 do w.advance(.015) w.tick() end
  check(st.drag==d and d.grab==6 and A.RestHeld(e) and st.id and A.Waiting(n),'grip through faint')
  check(not A.ResumeLife(e),'wake must leave the grip intact')
  ply.keys[IN_ATTACK]=nil
  w.advance(.015) w.tick()
  check(not st.id and st.phase=='down' and A.Waiting(n) and not st.drag,'the released carrier remains down')
  check(A.ResumeLife(e) and not st.lifeRest,'wake after release')
  check(not w.errors,w.errors)
 end
end

function scenarios.held_end()
 for _,reason in ipairs({'kill','passive','sleep','faint','freeze'}) do
  local w=game('server',true,{drive=true})
  w.set('mmdhl_active_ragdoll',1) w.ground=0
  local A=w.M
  local ply=w.player({weapon=w.entity('weapon_physgun'),keys={[IN_ATTACK]=true}})
  local rag=w.ragdoll({pos=Vector(160,0,0)})
  check(A.Wake(rag,NULL))
  local st=A.Driven()[rag]
  st.upright=.3 st.onFeet=false
  ply.trace={Entity=rag,PhysicsBone=2,HitPos=rag.bodies[2]:GetPos()}
  w.hooks.PhysgunPickup['MMDHL.Active'](ply,rag)
  if reason=='freeze' then
   ply.keys[IN_ATTACK2]=true w.advance(.015) w.tick()
   check(st.frozen==2 and not rag.bodies[2]:IsMotionEnabled(),'freeze the selected part')
  else
   check(st.drag and A.HoldLife(rag,reason) and st.drag,'retain the grip through the state change')
  end
  check(A.Rest(rag),'put down')
  ply.keys[IN_ATTACK]=nil
  for i=1,300 do w.advance(1/66) w.tick() end
  check(not st.id and not st.drag and not A.Has(rag) and not rag:GetNW2Bool('MMDHLActiveDriven'),
   reason..' must not leave an unowned Active carrier after Put down')
  check(IsValid(rag) and not w.errors,w.errors)
  if reason=='freeze' then check(not rag.bodies[2]:IsMotionEnabled(),'Put down cannot undo a physical freeze') end
 end
end

function scenarios.still_turn()
 local w=game('server',true,{drive=true})
 w.set('mmdhl_active_ragdoll',1) w.ground=0
 local A=w.M
 local rag=w.ragdoll({pos=Vector(160,0,0)})
 check(A.Wake(rag,NULL))
 local st=A.Driven()[rag]
 A.server.down(st,CurTime())
 for i=0,17 do rag.bodies[i].vel=Vector() end
 local lands=0
 mmdhl.life=mmdhl.life or {}
 mmdhl.life.Happen=function(_,kind) if kind=='land' then lands=lands+1 end end
 check(A.server.stir(st,CurTime(),3))
 check(lands==0,'a stationary recovery is not an impact')
end

function scenarios.takeover_gate()
 local w=game('server',true,{drive=true})
 w.set('mmdhl_active_ragdoll',1)
 local rag=w.ragdoll()
 local p={ent=rag,kind='ragdoll',m={state='awake'}}
 local calls=0
 mmdhl.life={Person=function(e) if e==rag then return p end end,
  rest={ResolveDamage=function(who,now)
   check(who==p and not w.M.Driven()[rag],'damage resolves before the new agent')
   calls=calls+1 p.m.state='dying' p.m.plan={} return true
  end}}
 check(not w.M.Wake(rag,NULL) and calls==1 and not w.M.Driven()[rag],'cannot stand or revive over a pending fatal hit')
 check(not w.errors,w.errors)
end
