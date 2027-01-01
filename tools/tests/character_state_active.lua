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

-- Woken with the engine off, one is hit on its way up. It falls where it is and waits as
-- before, and Life asks for it once more. Without Life nobody would: then it goes on.
function scenarios.parked_hit()
 local w,n,e,st,A=restingActor()
 local p={ent=e}
 w.set('mmdhl_active_ragdoll',0)
 mmdhl.life={Person=function(ent) return ent==e and p or nil end}
 check(A.ResumeLife(e) and st.phase=='cross' and A.Ways.list[st] and not A.AtRest(st),'on its way up')
 w.advance(.1) w.hooks.Tick['MMDHL.ActiveWays']()
 check(not e.bodies[0]:IsMotionEnabled(),'its picture is led')
 e:TakeDamageInfo(w.damage(5))
 check(n.health==95 and not A.Ways.list[st] and st.phase=='down' and e.bodies[0]:IsMotionEnabled(),'a hit drops it: '..tostring(st.phase))
 check(st.parked and A.AtRest(st) and A.LooseLife(e) and p.resumeCarrier and A.Waiting(n),'and it waits again')
 check(w.hookCount('MMDHL.RestingNPC')>0 and not A.Awake() and not st.collide,'heard of by its own hooks')
 e:TakeDamageInfo(w.damage(5))
 check(n.health==90 and st.phase=='down','hit as it lies')
 for i=0,17 do e.bodies[i].vel=Vector() end
 check(A.ResumeLife(e) and w.home(n,4) and not A.Waiting(n),'up at the second try')
 check(w.hookCount('MMDHL.RestingNPC')==0 and not w.errors,w.errors)
 w,n,e,st,A=restingActor()
 w.set('mmdhl_active_ragdoll',0)
 check(A.ResumeLife(e))
 e:TakeDamageInfo(w.damage(5))
 check(n.health==95 and st.phase=='cross' and w.home(n,4) and not A.Waiting(n),'nobody else to ask: it gets up')
 check(w.hookCount('MMDHL.RestingNPC')==0 and not w.errors,w.errors)
end

-- Switched on again: the one on its way up keeps its own tick alone, and the one that the
-- engine has no body for keeps the hooks it waits with. Every hit still counts once.
function scenarios.parked_switch()
 local w,n,e,st,A=restingActor()
 w.set('mmdhl_active_ragdoll',0)
 check(A.ResumeLife(e) and st.phase=='cross')
 w.set('mmdhl_active_ragdoll',1)
 check(A.Ways.list[st] and st.phase=='cross' and not st.collide and not st.parked,'not watched as well')
 check(w.hookCount('MMDHL.RestingNPC')==0,'the engine hears of it')
 e:TakeDamageInfo(w.damage(5))
 check(n.health==95 and st.phase=='down' and st.collide and not A.Ways.list[st],'a hit gives it to the watch')
 w,n,e,st,A=restingActor()
 local n2=w.char({asset='asset',health=100,full=100,pos=Vector(220,20,0)})
 check(A.HoldLife(n2,'passive'))
 local e2=w.created[#w.created]
 local st2=A.Driven()[e2]
 w.set('mmdhl_active_ragdoll',0)
 check(st.parked and st2.parked)
 local rig=st2.rig
 st2.rig={key='unfit',bones={}}
 w.set('mmdhl_active_ragdoll',1)
 check(not st.parked and st.collide and st2.parked and not st2.collide,'one is the engine\'s again')
 check(w.errors and w.errors:find('unfit',1,true),'said so') w.errors=nil
 check(w.hookCount('MMDHL.RestingNPC')>0,'the other still waits with its hooks')
 e:TakeDamageInfo(w.damage(5)) e2:TakeDamageInfo(w.damage(5))
 check(n.health==95 and n2.health==95,'a hit counted '..(100-n.health)/5+(100-n2.health)/5 ..' times for two')
 w.set('mmdhl_active_ragdoll',0)
 check(st.parked and st2.parked and w.hookCount('MMDHL.RestingNPC')>0)
 st2.rig=rig
 w.set('mmdhl_active_ragdoll',1)
 check(not st2.parked and st2.collide and w.hookCount('MMDHL.RestingNPC')==0,'the last one takes them away')
 check(not w.errors,w.errors)
end

-- What an ordinary Wake may not stand up, whoever asks: a mind that is passive, dying or dead,
-- a spent body in any state, one that a listener just made lifeless, one that is being removed.
function scenarios.wake_refusals()
 local w=game('server',true,{drive=true})
 w.set('mmdhl_active_ragdoll',1)
 local A=w.M
 local function try(label,m,o,expected)
  local e=w.ragdoll()
  local p={ent=e,kind='ragdoll',m=m,rest=o.rest or 'awake'}
  if o.spent then local q=A.server.account(e,true) q.health,q.full=0,100 end
  if o.before then o.before(e,p) end
  mmdhl.life={Person=function(ent) return ent==e and p or nil end,rest={ResolveDamage=function() if o.during then o.during(e,p) end end}}
  local spawned,woken=w.called('Spawn'),0
  hook.Add('MMDHLActiveWoken','refusal',function() woken=woken+1 end)
  local stands=A.Wake(e,NULL)
  hook.Remove('MMDHLActiveWoken','refusal')
  check(stands==expected and A.Has(e)==expected,label..': '..tostring(stands))
  check(w.called('Spawn')-spawned==(expected and 1 or 0) and woken==(expected and 1 or 0),label..' engine or event')
  if expected then A.Release(e,'fixture') end
  mmdhl.life=nil
 end
 local function doomed(e) function e:IsMarkedForDeletion() return true end end
 try('awake',{state='awake'},{},true)
 try('passive by the threshold',{state='going',passive=true},{},false)
 try('dying',{state='dying',plan={}},{},false)
 try('dying in this tick',{state='awake'},{during=function(_,p) p.m.state,p.m.plan='dying',{} end},false)
 try('dead',{state='dead'},{},false)
 try('made lifeless by a listener',{state='awake'},{during=function(_,p) p.rest='lifeless' end},false)
 -- The library's ragdolls are lifeless until something wakes them.
 try('lifeless since its spawn',{state='awake'},{rest='lifeless'},true)
 for _,state in ipairs({'awake','out','under','asleep','going','dying'}) do
  try('spent and '..state,{state=state},{spent=true},false)
 end
 try('spent and lifeless',{state='dead'},{spent=true,rest='lifeless'},true)
 try('queued for removal',{state='awake'},{before=doomed},false)
 try('queued by a listener',{state='awake'},{during=doomed},false)
 local e=w.ragdoll() doomed(e)
 check(not A.Wake(e,NULL) and not A.Has(e),'without Life as well')
 check(not w.errors,w.errors)
end

-- A retired physics handle throws from its comparison. A late hit still finds its part.
function scenarios.retired_handle()
 local w=game('server',true,{drive=true})
 w.set('mmdhl_active_ragdoll',1)
 local e=w.ragdoll()
 check(w.M.Wake(e,NULL))
 local st=w.M.Driven()[e]
 local meta={__eq=function(a,b) if not (a.valid and b.valid) then error('a retired handle was compared') end return rawequal(a,b) end}
 for i=0,17 do setmetatable(e.bodies[i],meta) end
 local gone=setmetatable({valid=false},meta)
 st.bodies[2]=gone
 local trace,bone=util.TraceLine,5
 util.TraceLine=function(t) if t.ignoreworld then return {Hit=true,Entity=e,PhysicsBone=bone} end return trace(t) end
 local offer=w.hooks.EntityTakeDamage['MMDHL.Active']
 local function hit()
  local d=w.damage(5)
  local ok,why=pcall(offer,e,d)
  check(ok,why)
  return w.M.server.damage[d].part
 end
 check(hit()==5,'the struck arm')
 local was=e.bodies[5]
 e.bodies[5]=gone
 hit() -- (a retired handle from the trace itself)
 e.bodies[5]=was
 util.TraceLine=trace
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

local function healthFixture()
 local w=game('server',true,{drive=true})
 w.set('mmdhl_active_ragdoll',1) w.ground=0
 local A,ply=w.M,w.player()
 local function fresh(serial)
  local e=w.ragdoll({pos=Vector(160*serial,0,0)})
  e:SetNW2Int('MMDHLGeneration',serial)
  e:SetNW2String('MMDHLAsset','test-asset')
  return e
 end
 local function stand(e,expected)
  check(A.Wake(e,ply),'stand')
  local st=A.Driven()[e]
  near(st.health,expected,1e-6,'remembered controller health')
  return st
 end
 local function released(e)
  for i=1,360 do w.advance(1/66) w.tick() if not A.Has(e) then break end end
  check(not A.Has(e) and not w.errors,w.errors or 'release')
 end
 local function down(e)
  check(A.Rest(e),'put down') released(e)
 end
 return w,A,ply,fresh,stand,down,released
end

function scenarios.controller_health()
 local w,A,ply,fresh,stand,down=healthFixture()
 local e=fresh(5)
 local initial=stand(e,100)
 local d=w.damage(38)
 e:TakeDamageInfo(d)
 w.hooks.PostEntityTakeDamage['MMDHL.Active'](e,d,true)
 check(initial.health==62,'duplicate report')
 down(e)
 local again=stand(e,62)
 check(initial~=again and again.full==100,'a new controller, the same character')
 down(e)
 w.set('mmdhl_active_ragdoll_health',0)
 local free=stand(e,0)
 e:TakeDamageInfo(w.damage(150))
 check(not free.dead and free.full==0,'zero still disables mortality')
 down(e)
 w.set('mmdhl_active_ragdoll_health',200)
 check(stand(e,124).full==200,'scale the fraction to the new maximum')
 e:TakeDamageInfo(w.damage(12))
 down(e) stand(e,112) down(e)
 e:SetNW2Int('MMDHLGeneration',6)
 stand(e,200)
 e:TakeDamageInfo(w.damage(30)) down(e)
 e:SetNW2String('MMDHLAsset','different')
 stand(e,200) down(e)
 local other=fresh(6) other.index=e.index
 stand(other,200)
end

function scenarios.controller_copy()
 local w,A,ply,fresh,stand,down=healthFixture()
 local e,twin=fresh(1),fresh(2)
 stand(e,100)
 e:TakeDamageInfo(w.damage(38))
 local first=duplicator.CopyEntTable(e).EntityMods
 check(first.MMDHLNative and first.MMDHLActiveHealth.health==62,'copy live health and preserve appearance')
 e:TakeDamageInfo(w.damage(7))
 check(first.MMDHLActiveHealth.health==62,'copy has no shared controller reference')
 down(e)
 local second=duplicator.CopyEntTable(e).EntityMods.MMDHLActiveHealth
 check(second.health==55 and not second.generation,'loose copy carries no binding')
 A.server.restoreHealth(ply,twin,first.MMDHLActiveHealth)
 stand(twin,62) down(twin)
 stand(e,55) down(e)
 for _,bad in ipairs({0/0,math.huge,-1,101}) do
  local record=table.Copy(second) record.health=bad
  A.server.restoreHealth(ply,twin,record)
 end
 local stale=table.Copy(second) stale.asset='different'
 A.server.restoreHealth(ply,twin,stale)
 local current=stand(twin,62)
 A.server.restoreHealth(ply,twin,second)
 check(current.health==55,'late modifier replaces the provisional value')
 down(twin)
 A.ResetHealth(twin)
 check(not duplicator.CopyEntTable(twin).EntityMods.MMDHLActiveHealth,'fresh revival has no prior injury')
 stand(twin,100)
end

-- A save or a copy can hand over the health before the carrier has its character, or before
-- the character is bound once more. It waits for that character's first controller.
function scenarios.controller_order()
 local w,A,ply,fresh,stand,down=healthFixture()
 local restore=A.server.restoreHealth
 local function saved(asset,health) return {version=1,asset=asset or 'test-asset',health=health or 62,full=100} end
 local function copied(e) local m=duplicator.CopyEntTable(e).EntityMods m=m and m.MMDHLActiveHealth return m and m.health end
 local late=w.ragdoll({pos=Vector(160,0,0)})
 late.asset=nil
 restore(ply,late,saved())
 check(copied(late)==62,'a copy made meanwhile keeps it')
 late.asset='asset'
 late:SetNW2String('MMDHLAsset','test-asset') late:SetNW2Int('MMDHLGeneration',3)
 stand(late,62) down(late)
 local twice=fresh(2)
 restore(ply,twice,saved())
 twice:SetNW2Int('MMDHLGeneration',9)
 check(copied(twice)==62,'bound again')
 stand(twice,62)
 twice:TakeDamageInfo(w.damage(12)) down(twice) stand(twice,50) down(twice)
 twice:SetNW2Int('MMDHLGeneration',10)
 stand(twice,100) down(twice)
 local other=fresh(3)
 restore(ply,other,saved('different'))
 stand(other,100) down(other)
 local healed=fresh(4)
 restore(ply,healed,saved()) A.ResetHealth(healed)
 healed:SetNW2Int('MMDHLGeneration',11)
 stand(healed,100) down(healed)
 local spent=fresh(5)
 restore(ply,spent,saved(nil,0))
 spent:SetNW2Int('MMDHLGeneration',12)
 check(not A.Wake(spent,NULL),'a spent body stays so')
 for _,mark in ipairs({'MMDHLStandsIn','MMDHLCorpse'}) do
  local body=fresh(6) body[mark]=true
  restore(ply,body,saved()) body[mark]=nil
  check(copied(body)==nil,mark)
 end
end

function scenarios.controller_dormant()
 local w,A,ply,fresh,stand,down,released=healthFixture()
 local e=fresh(1)
 local function dormant()
  mmdhl.life={active=false,Serves=function() return false end,Person=function() end,Happen=function() return false end}
 end
 dormant()
 local retired=0
 mmdhl.life.water={Retire=function(ent) check(ent==e) retired=retired+1 end}
 e.EntityMods={other={keep=1},MMDHLLife={version=2,rest='lifeless',seed=582,asset='test-asset',temper='shy',voice='one'}}
 stand(e,100)
 check(e.EntityMods.MMDHLLife.rest=='awake','initial activation of a lifeless body')
 check(retired==1,'a new life has a new swimmer\'s reserve')
 e:TakeDamageInfo(w.damage(38)) down(e) stand(e,62) down(e)
 check(retired==1,'an ordinary Stand keeps the spent one')
 local saved=e.EntityMods.MMDHLLife
 saved.rest,saved.terminal,saved.harm='dead',true,25
 check(not A.Wake(e,NULL),'no external revival of a saved terminal body')
 e.CPPICanTool=function(_,who,property) return property~='mmdhl_life' end
 check(not A.Wake(e,ply) and saved.terminal,'respect protection on both controls')
 e.CPPICanTool=nil
 w.set('mmdhl_active_ragdoll_max',1)
 local busy=fresh(2) stand(busy,100)
 check(not A.Wake(e,ply) and saved.terminal and e.EntityMods.MMDHLLife==saved,'no revival on failed admission')
 down(busy)
 local live=stand(e,100)
 saved=e.EntityMods.MMDHLLife
 check(saved.rest=='awake' and not saved.terminal and not saved.harm and saved.seed==582 and saved.voice=='one'
  and saved.temper=='shy' and e.EntityMods.other.keep==1,'authorized revival retains preferences only')
 mmdhl.life={Person=function() return {ent=e,kind='ragdoll',m={terminal=true,state='dead'}} end}
 hook.Run('MMDHLLifeOwns',e,true)
 check(not live.id and not A.Has(e),'an incompatible terminal claim stops balancing')
 dormant()
 local held=stand(e,100)
 local gun=w.player({weapon=w.entity('weapon_physgun'),keys={[IN_ATTACK]=true}})
 gun.trace={Entity=e,PhysicsBone=2,HitPos=e.bodies[2]:GetPos()}
 w.hooks.PhysgunPickup['MMDHL.Active'](gun,e)
 check(held.drag,'a held body')
 e:TakeDamageInfo(w.damage(150))
 saved=e.EntityMods.MMDHLLife
 check(held.dead and held.health==0 and saved.rest=='dead' and not saved.terminal,'natural death while Life is off')
 check(not A.Wake(e,ply) and held.dead and held.health==0,'the spent beam owner cannot stand')
 gun.keys[IN_ATTACK]=nil
 released(e)
 check(e.EntityMods.MMDHLLife.rest=='dead','physical release cannot revive the actor')
 stand(e,100)
 check(e.EntityMods.MMDHLLife.rest=='awake','a later authorized revival can start a fresh life')
end

function scenarios.takeover_authority()
 -- The actual property receiver admits an awake independent actor. Damage
 -- then gives other add-ons a chance to change each fact independently.
 for _,mode in ipairs({'allowed','pre','owner','tool','range','policy','generation','token','binding',
                       'mind','disabled','removed','disconnect','trusted'}) do
  local w,A,ply,fresh=healthFixture()
  local e=fresh(1)
  local actor={ent=e,kind='ragdoll',m={state='awake'}}
  local selected={token=443,state='awake'}
  local owned,canTool,inRange,permitted,calls=mode~='pre',true,true,true,0
  mmdhl.OwnsEntity=function() return owned end
  function e:CPPICanTool() return canTool end
  local life={active=true,cast={[e]=actor},rest={}}
  mmdhl.life=life
  function life.Person(target) return life.cast[target] end
  function life.Serves() return true end
  function life.Selection() return selected end
  function life.MayAsk() return inRange end
  function life.rest.MayChange() return permitted end
  function life.rest.Independent() return true end
  function life.rest.Current(p,token) return life.cast[e]==p and token==selected.token end
  function life.rest.ResolveDamage()
   calls=calls+1
   if mode=='owner' then owned=false
   elseif mode=='tool' then canTool=false
   elseif mode=='range' then inRange=false
   elseif mode=='policy' then permitted=false
   elseif mode=='generation' then e:SetNW2Int('MMDHLGeneration',2)
   elseif mode=='token' then selected.token=444
   elseif mode=='binding' then life.cast[e]={ent=e,kind='ragdoll',m={state='awake'}}
   elseif mode=='mind' then actor.m={state='awake'}
   elseif mode=='disabled' then w.set('mmdhl_active_ragdoll',0)
   elseif mode=='removed' then e:Remove()
   elseif mode=='disconnect' then ply:Remove() end
   return true
  end
  if mode=='trusted' then
   owned=false
   check(A.Wake(e,NULL),'server takeover remains available without a requesting player')
  else
   local step=0
   MAX_EDICT_BITS=13
   net.ReadEntity=function() return e end
   net.ReadUInt=function() step=step+1 return step==1 and 1 or 443 end
   w.properties.mmdhl_active_wake:Receive((#'mmdhl_active_wake'+1)*8+MAX_EDICT_BITS+64,ply)
  end
  check(calls==(mode=='pre' and 0 or 1),mode..' settlement order')
  check(A.Has(e)==(mode=='allowed' or mode=='trusted'),mode..' stale controller admission')
  check(not w.errors,w.errors)
  mmdhl.life=nil w.set('mmdhl_active_ragdoll',0)
 end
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
