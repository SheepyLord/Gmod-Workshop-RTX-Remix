-- Life and feelings, the server's half (life.lua says how the parts fit together): it keeps a mind for every character
-- somebody can see, finds the facts (hits, noises, who holds her, water, fire, a gun, people, a friend that is hurt), and
-- tells the clients what follows from them: her lasting feelings and whom she looks at as networked numbers, only when they
-- change, and what happens as one short message a tick. It never says how a face looks; the clients' natives know that.
--
-- One timer (Life.EVERY) serves whoever is due: five times a second while something is going on, less when she is at
-- ease, every few seconds with nobody near. Without characters there is no timer and no hook.
local Life=mmdhl.life
local R=Life.rest
local K,B,L,D=Life.model,Life.body,Life.last,Life.drown
local number=Life.Number
local clamp,floor,min,max=math.Clamp,math.floor,math.min,math.max
Life.EVERY=.05
Life.NEAR=1000        -- units: whom she notices
Life.FAR=2600         -- further than this from everybody she waits
Life.BUSY,Life.EASY,Life.WAIT=.1,.24,2.5
Life.STEPS=10         -- characters worked out in one turn of the timer at most
local cast={}         -- entity shown -> person
local away=setmetatable({},{__mode='k'}) -- an entity somebody stands in for (an NPC with a body, active.lua) -> person
Life.cast=cast
local out={}          -- events of this tick

-- A viewer can opt into tagged events for its own connection. This carries
-- no entity or command, and has no effect on other listeners or simulation.
R.listeners=setmetatable({},{__mode='k'})

-- Choices for a character, kept for good: {[asset]={temper=,voice=}} ------------------------------------------------------
Life.CHOICES='mmd_hotloader/life_characters.json'
local choices,choicesDirty,choicesWritable
local function hexId(v) return isstring(v) and #v==64 and not v:find('[^0-9a-f]') end
local function allChoices()
 if choices then return choices end
 choices={}
 local raw=file.Read(Life.CHOICES,'DATA')
 local saved=util.JSONToTable(raw or '')
 local valid=istable(saved) and istable(saved.characters)
 choicesWritable=not raw or raw=='' or valid and (tonumber(saved.version) or 1)<=2
 if not choicesWritable then MsgN('[Model Hotloader] Kept the unreadable or newer character choices file. Only automatic choices can be made in this session.') end
 for asset,c in pairs(valid and saved.characters or {}) do
  if hexId(asset) and istable(c) then
   -- Until version 2 either edit set the same flag. Treat both fields as chosen in that case.
   local both=c.own==true and not (c.ownVoice or c.ownTemper)
   choices[asset]={temper=K.TemperIndex(c.temper) and c.temper or nil,
    voice=isstring(c.voice) and #c.voice<=32 and c.voice or nil,own=c.own==true or nil,
    ownVoice=both or c.ownVoice==true or nil,ownTemper=both or c.ownTemper==true or nil,
    importedVoice=c.importedVoice==true or nil}
  end
 end
 return choices
end
local function writeChoices(requester)
 if not choicesWritable then return Life.SaveProblem(Life.CHOICES,requester) end
 return Life.SavePreference(Life.CHOICES,{version=2,characters=choices},true,requester)
end
local function saveChoices()
 if not choicesWritable or choicesDirty then return end
 choicesDirty=true
 timer.Create('MMDHL.LifeChoices',2,1,function() choicesDirty=nil writeChoices() end)
end
-- The voices there are (lane of life_voices.lua): {{id=,name=,gender=,temper=}, ...}, none without them.
function Life.Voices() local v=mmdhl.lifeVoices return v and v.List and v.List() or {} end
function Life.VoiceIndex(id) for i,v in ipairs(Life.Voices()) do if v.id==id then return i end end return 0 end
local function genderOf(ent)
 local rig=mmdhl.GetRig(ent)
 local profile=rig and rig.animation and rig.animation.profile
 return isstring(profile) and profile:find('_male$') and 'male' or 'female'
end
-- How tall she is: her head's joint over her foot's, in units (a grown one has 50 to 58, a small one down to 35).
local function heightOf(ent)
 local rig=IsValid(ent) and mmdhl.GetRig(ent) or nil
 local head,foot
 for _,b in ipairs(rig and istable(rig.bones) and rig.bones or {}) do
  if b.name=='ValveBiped.Bip01_Head1' then head=istable(b.position) and tonumber(b.position[3]) elseif b.name=='ValveBiped.Bip01_L_Foot' then foot=istable(b.position) and tonumber(b.position[3]) end
 end
 return head and foot and head-foot or nil
end
-- A voice for a character that has none yet: of her gender, near the pitch of somebody her size, rather one that few have; and
-- her own number decides among those.
function Life.VoiceFor(asset,gender,height)
 local used={} for _,c in pairs(allChoices()) do if c.voice then used[c.voice]=(used[c.voice] or 0)+1 end end
 height=clamp(height or 53,30,75)
 local pitch=gender=='male' and clamp(150-(height-52)*5,85,190) or clamp(430-(height-40)*11,195,430)
 local own=K.Hash(asset)%9967+1
 local best,least
 for _,v in ipairs(Life.Voices()) do
  if v.gender==gender and not v.hidden then
   local away=v.hz and v.hz>0 and math.abs(math.log(v.hz/pitch)/math.log(2)) or .3
   local cost=away*2+(used[v.id] or 0)*.4+(K.Hash(v.id)%9973+1)*own%10007/10007*.7
   if not least or cost<least then best,least=v,cost end
  end
 end
 return best
end
-- The voice somebody had for this model in the Workshop's voice add-on (its two files, read once, never written): what they
-- chose by hand first, then what it had drawn.
local before,explicit
local function voiceBefore(model,manualOnly)
 if not isstring(model) or model=='' then return nil end
 -- Only an exact manual override can supersede an automatic voice already in a Life save.
 local theirs=mmdhl.lifeVoices and mmdhl.lifeVoices[manualOnly and 'Override' or 'Before']
 if theirs then local id=theirs(model) return id and (id=='none' or Life.VoiceIndex(id)>0) and id or nil end
 if not before then
  before,explicit={},{}
  for _,name in ipairs({'assignments','overrides'}) do
   local saved=util.JSONToTable(file.Read('eeer_injury_voice/'..name..'.json','DATA') or '')
   for path,v in pairs(istable(saved) and saved or {}) do
    -- (bank none: somebody had silenced this model.)
    local voice=istable(v) and (v.bank=='none' and 'none' or isstring(v.persona) and v.persona) or nil
    if voice and isstring(path) and mmdhl.IsCarrierModel(path) then
     local key=path:lower()
     before[key]=voice
     if name=='overrides' then explicit[key]=voice end
    end
   end
  end
 end
 local id=(manualOnly and explicit or before)[model:lower()]
 return id and (id=='none' or Life.VoiceIndex(id)>0) and id or nil
end
-- What a model is given: its temper and voice, chosen once and kept.
function Life.ChoiceOf(asset,gender,model,ent)
 if not hexId(asset) then return {temper='balanced'} end
 local c=allChoices()[asset]
 if not c then c={} choices[asset]=c end
 if not c.ownVoice and not c.importedVoice and c.voice~='none' then
  local manual=voiceBefore(model,true)
  if manual then
   c.voice,c.importedVoice=manual,true
   if Life.Trace then Life.Trace(ent,'settings','voice','imported','silent',manual=='none') end
   saveChoices()
  elseif not c.voice then
   local had=voiceBefore(model,false)
   if had then c.voice=had saveChoices() end
  end
 end
 if not c.voice then local v=Life.VoiceFor(asset,gender,heightOf(ent)) if v then c.voice=v.id if not c.temper and v.temper then c.temper=K.TemperIndex(v.temper) and v.temper or nil end saveChoices() end end
 if not c.temper then c.temper=K.TEMPERS[K.OwnTemper(K.Hash(asset))].id saveChoices() end
 return c
end
function Life.Choose(asset,what,value,requester)
 if not hexId(asset) or what~='temper' and what~='voice' then return false end
 if what=='temper' and value~=nil and not K.TemperIndex(value) then return false end
 if what=='voice' and value~=nil and value~='none' and Life.VoiceIndex(value)==0 then return false end
 local old=allChoices()[asset]
 local flag=what=='voice' and 'ownVoice' or 'ownTemper'
 -- Confirming an automatic value for the first time is an edit. Picking it again is not.
 if old and old[flag] and old[what]==value then return true end
 local c={}
 for k,v in pairs(old or {}) do c[k]=v end
 c[what],c.own,c[flag]=value,true,true
 if what=='voice' then c.importedVoice=nil end
 choices[asset]=c
 -- Keep the last accepted choice and any pending automatic batch on failure.
 if not writeChoices(requester) then choices[asset]=old return false,'save_failed' end
 if choicesDirty then timer.Remove('MMDHL.LifeChoices') choicesDirty=nil end
 for _,p in pairs(cast) do if p.asset==asset then Life.Dress(p) end end
 return true
end

-- A person: her mind, her muscles, where she is -----------------------------------------------------------------------------
Life.MODIFIER='MMDHLLife'
local function wanted(ent,who)
 -- What was stored with a copy or a save, checked: anybody can write a dupe.
 local d=ent.EntityMods and ent.EntityMods[Life.MODIFIER]
 if not d and who and who.kind=='body' and IsValid(who.of) then
  local mods=who.of.EntityMods d=mods and mods[Life.MODIFIER]
 end
 if not istable(d) then return {} end
 if d.asset and who and d.asset~=who.asset then return {} end
 return {saved=d.version==2 and d or nil,seed=isnumber(d.seed) and d.seed>=1 and d.seed<65536 and floor(d.seed) or nil,temper=isstring(d.temper) and K.TemperIndex(d.temper) and d.temper or nil,
  voice=isstring(d.voice) and #d.voice<=32 and d.voice or nil,rest=(d.rest=='asleep' or d.rest=='lifeless' or d.rest=='awake' or d.rest=='dead' or d.rest=='passive') and d.rest or nil}
end
function R.Store(ent,data)
 -- Garry's Mod merges a modifier into its existing table. A missing flag
 -- or deadline must also disappear after a Wake, rescue or revival.
 if duplicator.ClearEntityModifier then duplicator.ClearEntityModifier(ent,Life.MODIFIER) end
 duplicator.StoreEntityModifier(ent,Life.MODIFIER,data)
end
local function store(p)
 if not duplicator or not IsValid(p.ent) then return end
 local data=R.Snapshot(p,CurTime(),true)
 R.Store(p.ent,data)
 local npc=R.NPC(p)
 if npc and npc~=p.ent then R.Store(npc,data) end
end
Life.Store=store
-- A late save modifier or a Life switch can arrive after the physical
-- controller. A terminal mind and a live balancing agent cannot coexist.
function R.EndController(p)
 if p.kind~='ragdoll' or p.m.state~='dead' then return end
 local a=mmdhl.active
 local st=a and a.Driven and a.Driven()[p.ent]
 if st and st.kind=='dummy' and not st.dead and st.lifeRest~='kill' and a.HoldLife then
  a.HoldLife(p.ent,'kill')
 end
end
if duplicator then
 duplicator.RegisterEntityModifier(Life.MODIFIER,function(_,ent,data)
  if not IsValid(ent) or not istable(data) then return end
  ent.EntityMods=ent.EntityMods or {} ent.EntityMods[Life.MODIFIER]=data
  local p=cast[ent]
  if p and (p.kind=='ragdoll' or p.kind=='npc') then
   p.want=wanted(ent,p)
   -- A duplicator can apply the modifier after the carrier's registration.
   -- Adopt the source character's first random streams before packing WHO.
   -- Never carry the provisional spawn's queued work into the restored actor.
   if p.want.seed and p.want.saved and p.want.saved.asset==p.asset then
    R.Cancel(p)
    if Life.swimmers then Life.swimmers[p]=nil end
    p.episode=(p.episode or 0)+1
    p.m,p.b=K.New(p.want.seed,1,CurTime()),B.New()
    p.neckOn,p.lifts,p.bout,p.jointRead,p.restoreCarrier,p.resumeCarrier=nil,nil,nil,nil,nil,nil
   end
   Life.Dress(p)
   if p.kind=='ragdoll' then Life.SetRest(p,p.want.rest or p.rest,true) end
   R.Restore(p,CurTime()) p.want.saved=nil
   R.EndController(p)
   Life.water.Rebind(p,CurTime(),true)
   p.selection=nil p.nextAt,p.nextStep=0,0 R.Publish(p)
  end
 end)
end
-- Her temper and voice: this one's own, else her model's.
function Life.Dress(p)
 local c=Life.ChoiceOf(p.asset,p.gender,IsValid(p.ent) and p.ent:GetModel() or nil,p.ent)
 p.ownTemper,p.ownVoice=p.want.temper,p.want.voice
 local temper=K.TemperIndex(p.ownTemper or c.temper) or 1
 if p.m.temper~=temper then K.SetTemper(p.m,temper) end
 p.voice=p.ownVoice or c.voice
 p.who=K.PackWho(p.m.seed,temper,Life.VoiceIndex(p.voice),p.grips)
 p.sentWho=nil p.nextAt=0
end
local function newPerson(ent,who)
 local want=wanted(ent,who)
 -- A saved seed always wins. An explicit comparison seed applies only to a fresh spawn.
 local seed=floor(number('seed'))
 local m=K.New(want.seed or seed>0 and seed or math.random(1,65535),1,CurTime())
 local p={ent=ent,kind=who.kind,asset=who.asset,m=m,b=B.New(),want=want,gender=genderOf(ent),moods={},facts={},list={},pool={},ctx={},vis={},feel={},nextAt=0,nextStep=0,lookCount=0,born=CurTime(),rest=who.kind=='ragdoll' and want.rest or nil}
 Life.Dress(p)
 return p
end
-- What networked numbers an entity had from us are taken back.
local function undress(ent,p)
 -- A hidden actor can return on the very same entity. Invalidating just the
 -- networked fields would leave their cached values suppressing the next send.
 p.sentA,p.sentB,p.sentLook,p.sentAt,p.sentWho,p.boneOf,p.selection,p.sentAir=nil,nil,nil,nil,nil,nil,nil,nil
 p.mouthOn,p.mouthAt,p.eyesOn,p.eyesAt,p.eyesTo=nil,nil,nil,nil,nil
 if Life.ForgetBurden then Life.ForgetBurden(ent) end
 if not IsValid(ent) then return end
 for _,name in ipairs({Life.A,Life.B,Life.LOOK,Life.WHO,Life.CHOICE,Life.AIR}) do if ent:GetNW2Int(name,0)~=0 then ent:SetNW2Int(name,0) end end
end
local function impacts(p,on)
 -- One callback for a ragdoll's collisions: lane sound's when it is there (Life.ImpactsComeFrom), else this one.
 local ent=p.ent
 if p.callback and IsValid(p.callbackOn) then p.callbackOn:RemoveCallback('PhysicsCollide',p.callback) end
 p.callback,p.callbackOn=nil,nil
 if on and Life.ImpactsComeFrom==nil and IsValid(ent) and ent:IsRagdoll() and ent.AddCallback then
  p.callbackOn=ent
  p.callback=ent:AddCallback('PhysicsCollide',Life.Collided)
 end
end
-- Another engine has let go of somebody it had for her last moments: they go on at once, with the hand it had on the wound.
local function handed(p,now) local said=p.ent.MMDHLKilled L.Down(p.m,now,istable(said) and said.left) p.nextAt,p.nextStep=0,0 end
-- Successful pickup owns one chain until its matching drop, even
-- through a state change that cancelled the original voluntary response.
local function endGrip(p)
 p.gripSerial=(p.gripSerial or 0)+1
 p.heldBody,p.heldBy,p.movedBy,p.try,p.facts.gripped=nil,nil,nil,nil,nil
 B.Grip(p.b,nil)
 K.Drop(p.m,'lift') K.Drop(p.m,'strain')
end
local function put(p,ent,who)
 local old=p.ent
 if cast[old]==p then cast[old]=nil end
 if old~=ent then
  if p.heldBy or p.movedBy or p.b.gripped then endGrip(p) end
  if IsValid(old) and old:IsRagdoll() then Life.Float(old,false) end
  p.wetSince,p.surface,p.mouth,p.drowns,p.physicalAt=nil,nil,nil,nil,nil
  if Life.swimmers then Life.swimmers[p]=nil end
  undress(old,p)
 end
 local down=p.driven and not who.driven and p.m.plan~=nil
 p.ent,p.kind,p.driven,p.dancing,p.neckOn=ent,who.kind,who.driven,who.dancing,nil
 p.generation,p.npc=who.generation,who.kind=='body' and who.of or nil
 p.toolsAt=nil
 cast[ent]=p
 impacts(p,p.kind=='ragdoll' or p.kind=='corpse')
 p.nextAt,p.nextStep=0,0
 if down then handed(p,CurTime()) end
 return p
end
local function leave(ent,keep)
 local p=cast[ent] if not p then return end
 if Life.switching and not keep then Life.water.Park(p,CurTime()) end
 cast[ent]=nil
 if p.heldBy or p.movedBy or p.b.gripped then endGrip(p) end
 if not keep then R.ClearContacts(p) end
 impacts(p,false) undress(ent,p)
 if IsValid(ent) and ent:IsRagdoll() then Life.Float(ent,false) end
 if keep then away[ent]=p end
 return p
end
-- Which leg of a body that runs is behind, and will swing next.
local function legBehind(ent,v)
 local l,r=ent:GetPhysicsObjectNum(14),ent:GetPhysicsObjectNum(17)
 if not (IsValid(l) and IsValid(r)) then return nil end
 return v:Dot(l:GetPos()-r:GetPos())<0 and 'L' or 'R'
end
-- A deadly hit: her last moments begin (life_last.lua), by what is known of it. The Dynamic Active Ragdoll, which has the fall of
-- those it drives, leaves what it knows in ent.MMDHLKilled: {by=, part= 0..17, amount=, head=, blast=, speed=, running=}.
local function dying(p,now)
 local m,ent=p.m,p.ent
 local npc=R.NPC(p)
 if npc and npc:Health()>0 then return end
 if m.passive and not m.plan and m.state=='going' then
  -- This is the first actual mortal hit. The earlier passive threshold started no clock.
  K.SetState(m,now,'out')
 elseif L.Stage(m)>1 and m.state~='out' then return end
 local said=istable(ent.MMDHLKilled) and ent.MMDHLKilled or K.NOTHING
 local fresh=p.lastAt and now-p.lastAt<1.5
 -- (Where it struck: this layer's own word whenever it knows the place, yes or no; the other engine's only when it does not. A burst that ended
 -- in a leg was a shot in the head because "no" had gone on to ask the other one.)
 local head,blast
 if fresh and (p.lastBone~=nil or p.lastKind~='shot') then head=p.lastHead==true else head=said.head==true end
 if fresh then blast=p.lastBlast==true else blast=said.blast==true end
 head=head and number('headshot')~=0
 local sudden=blast and .9 or head and .82 or 0
 if fresh then sudden=max(sudden,clamp(((p.lastShare or 0)-.55)*1.1,0,.85)) end
 local part=fresh and Life.PartOf(Life.BonesOf(ent),p.lastBone) or isnumber(said.part) and B.PART[said.part] or nil
 -- (An arm or a leg takes its time, however hard the hit was.)
 if part and not head and not blast and (part:sub(1,3)=='arm' or part:sub(1,3)=='leg') then sudden=sudden*.45 end
 local v=ent:GetVelocity() local root=ent:IsRagdoll() and ent:GetPhysicsObject() if IsValid(root) then v=root:GetVelocity() end
 local speed=max(Vector(v.x,v.y,0):Length()*.8,isnumber(said.speed) and said.speed or 0,p.ranAt and now-p.ranAt<.6 and p.ran or 0)
 local own=p.kind=='ragdoll'
 local f=p.facts
 local support=false
 local motion=number('death_motion')~=0
 if motion and not own and not p.driven and not head and not blast and not p.heldBy and not f.lifted and math.abs(v.z)<110 and ent:IsRagdoll() then
  -- A foot within one step of solid ground can still take some weight.
  for foot=14,17,3 do
   local ph=ent:GetPhysicsObjectNum(foot)
   if IsValid(ph) then
    local at=ph:GetPos()
    local t=util.TraceLine({start=at,endpos=at-Vector(0,0,11),filter=ent,mask=MASK_SOLID})
    if t.Hit and (not t.HitNormal or t.HitNormal.z>.45) and not t.StartSolid then support=true break end
   end
  end
 end
 K.Die(m,now,sudden,number('dying'),{
  part=part,
  bone=fresh and p.lastBone or nil,kind=fresh and p.lastKind or nil,
  by=fresh and IsValid(p.lastBy) and p.lastBy or IsValid(said.by) and said.by or m.by,
  head=head,quietChance=number('quiet_chance')/100,quietStrength=number('quiet_strength')/100,
  guardWound=number('guard_wound')~=0,grip=number('grip')~=0,organic=number('organic')~=0,
  deathStiff=number('death_stiff')~=0,motion=motion,support=support,amount=fresh and p.lastAmount or said.amount,
  speed=speed,leg=speed>L.STANDS_FAR and ent:IsRagdoll() and legBehind(ent,v) or nil,
  up=not own,lies=own and not f.lifted,air=f.lifted==true,held=p.heldBy~=nil,
  driven=p.driven==true,runs=number('run_on')~=0,twitch=m.passive and 0 or number('twitch')/100,out=number('out'),
  -- (Twice what kills her, by a blast: it was close by.)
  gone=m.state=='out' or blast and fresh and (p.lastShare or 0)>=2})
 if Life.Trace and m.plan then
  Life.Trace(ent,'motion','plan','begin','quiet',m.plan.quiet,'strength',m.plan.quietStrength,
   'part',part,'posture',m.plan.motion,'stage3',m.plan.t3-now,'stage4',m.plan.t4-now,'seed',m.seed)
 end
 p.heldBy=nil p.try=nil
 -- (Kept with her body: a copy or a save of it is dead, and so is she when the layer comes back to it.)
 if ent:IsRagdoll() then p.rest='dead' store(p) end
end
-- A ragdoll from the library that has had too much.
function Life.Kill(p)
 if not R.Independent(p) or p.driven or p.rest=='lifeless' or cast[p.ent]~=p then return false end
 dying(p,CurTime()) p.nextAt,p.nextStep=0,0
 return true
end
-- Puts an entity's person where she belongs now: called when a character came, became something else or a setting changed.
local function settle(ent,who)
 local serve=Life.Serves(who.kind) and not who.hidden
 local p=cast[ent]
 if not serve then
  if p then
   if not who.hidden and (p.kind=='ragdoll' or p.kind=='npc' or p.kind=='body') then
    R.ResolveDamage(p,CurTime(),false,true)
    store(p)
   end
   leave(ent,who.hidden) Life.Tell(ent,false)
  end
  return
 end
 local now=CurTime()
 if p and p.generation~=who.generation then
  R.ClearContacts(p)
  p.mouthOn,p.mouthAt,p.eyesOn,p.eyesAt,p.eyesTo=nil,nil,nil,nil,nil
 end
 if p and p.asset~=who.asset or p and who.kind=='player' and p.generation and p.generation~=who.generation then leave(ent) p=nil end
 if p and p.generation~=who.generation and (p.heldBy or p.movedBy or p.b.gripped) then endGrip(p) end
 if not p then
  local of=who.of
  p=away[ent] away[ent]=nil
  -- (A new life has a mind of its own, whatever the last one left.)
  if p and (p.asset~=who.asset or who.kind=='player' and p.generation~=who.generation) then p=nil end
  -- A model choice can change during a period with no one on screen.
  if p and p.ent==ent then Life.Dress(p) end
  if not p and of and (who.kind=='body' or who.kind=='corpse') then
   p=cast[of] or away[of]
   if p and p.asset~=who.asset then p=nil end
   if p then away[of]=who.kind=='body' and p or nil end
  end
  if p then
   put(p,ent,who)
   if who.kind=='body' and (p.m.manualSleep or p.m.faint or p.m.manualPassive) then store(p) end
  else
   p=put(newPerson(ent,who),ent,who)
   if who.kind=='ragdoll' then
    -- A beam can retain a spent controller. A deliberate Active-only
    -- revival has already replaced the saved state before registration.
    local saved=p.want.saved
    local active=who.driven and mmdhl.active
    local actor=active and active.Driven and active.Driven()[ent]
    local ended=actor and actor.kind=='dummy' and actor.dead or
     saved and saved.asset==p.asset and p.want.rest=='dead'
    local rest=ended and 'dead' or who.driven and 'awake' or p.want.rest or ({[0]='awake','asleep','lifeless'})[number('ragdoll_state')]
    Life.SetRest(p,rest or 'lifeless',true)
   end
   if who.kind=='ragdoll' or who.kind=='npc' or who.kind=='body' then
    R.Restore(p,now) p.want.saved=nil
    R.EndController(p)
    Life.water.Rebind(p,now)
    if who.kind=='body' and IsValid(who.of) then away[who.of]=p end
   end
   -- Store the resolved choice. A later default change must affect only future spawns, never this
   -- character, a saved copy, or a body re-registered when the life layer is toggled off and back on.
   if who.kind=='ragdoll' or who.kind=='npc' then store(p) end
  end
  Life.Tell(ent,true)
 else
  if p.driven and not who.driven and p.m.plan then handed(p,now) end
  -- (Dead for this layer, and another engine gets her up: she lives.)
  local woken=who.kind=='ragdoll' and who.driven and not p.driven
  -- Registration can beat the damage timer, including a change requested
  -- by another controller. Finish the loose body's accepted injury before
  -- changing its health owner. That injury cannot authorize a revival.
  local resolved,heads
  if woken then resolved,heads=R.ResolveDamage(p,now,true) end
  if p.driven~=who.driven then p.toolsAt,p.nextStep=nil,0 end
  p.kind,p.driven,p.dancing=who.kind,who.driven,who.dancing impacts(p,(p.kind=='ragdoll' or p.kind=='corpse') and not p.driven)
  if heads then R.RollHeads(p,now,heads) end
  if woken and not resolved and not (p.m.manualSleep or p.m.passive or p.m.faint or p.m.water or p.m.terminal)
     and (p.rest=='lifeless' or p.m.state=='dead' or p.m.state=='dying' or p.m.state=='going' or p.m.state=='asleep' or p.m.state=='out') then Life.SetRest(p,'awake') end
 end
 p.generation,p.npc=who.generation,who.kind=='body' and who.of or nil
 if who.kind=='corpse' then
  -- (One who has been dead before does not die again: the layer was off for a while, a save was loaded.)
  if p.want.rest=='dead' and p.m.state=='awake' then p.rest='dead' K.SetState(p.m,now,'dead') p.m.awake=0 K.Drop(p.m) K.LookAway(p.m,now,1e6) else dying(p,now) end
  -- What lies there is a body: a crate rests on it instead of falling through (players still walk through, as the game has it).
  if not p.driven and number('reactions')~=0 and ent:IsRagdoll() then
   local g=ent:GetCollisionGroup()
   if g==COLLISION_GROUP_DEBRIS or g==COLLISION_GROUP_DEBRIS_TRIGGER or g==COLLISION_GROUP_INTERACTIVE_DEBRIS then ent:SetCollisionGroup(COLLISION_GROUP_WEAPON) end
  end
 end
 p.nextAt=0 R.Publish(p)
end
-- Others are told whose she is now (docs of the handshake: ADR 0531).
function Life.Tell(ent,owned)
 Life.ForgetOwners()
 if Life.Trace then Life.Trace(ent,'owner','handoff',owned and 'acquired' or 'released','revision',Life.ownerRevision) end
 if Life.quiet then return end
 local ok,err=pcall(hook.Run,'MMDHLLifeOwns',ent,owned)
 if not ok then ErrorNoHalt('[Model Hotloader] MMDHLLifeOwns: '..tostring(err)..'\n') end
end
-- Declining voluntary responses is independent of death. Until a mortal injury, stage 3
-- has no deadline here. After one, it shares the plan's existing end. No old reach, cry
-- or twitch can play again after the switch. A saved ragdoll remembers which mode it is in.
local function passive(p,now,quiet)
 local m=p.m
 if m.passive or m.state=='dead' or p.rest=='lifeless' and not quiet then return end
 local plan=m.plan
 if plan then R.LetGo(plan,now)
 else
  p.rest='passive'
  if not quiet then store(p) end
 end
 m.passive,m.awake,m.fading=true,0,.7
 m.water,m.underFor=nil,0
 if Life.swimmers then Life.swimmers[p]=nil end
 K.Drop(m) K.LookAway(m,now,1e6) K.SetState(m,now,'going')
 -- Release existing hand targets even if the triggering event is too small to move a limb.
 K.Do(m,now,{hands={'limp','limp'},tag='passive'})
 p.neckOn,p.lifts,p.try,p.bout=nil,nil,nil,nil
 if p.b.head then p.b.head[4]=0 end
 B.ReleaseIntent(p.b,now)
 p.nextAt,p.nextStep=0,0
 if Life.Trace then Life.Trace(p.ent,'motion','passive','threshold','damage',p.processed or 0,'mortalDamage',m.harm or 0,'hasClock',plan~=nil) end
end
-- Awake, asleep or lifeless: a ragdoll's own state, chosen by the player who made it.
function Life.SetRest(p,rest,quiet)
 if not quiet then
  if rest=='asleep' then return R.Change(p,'sleep',CurTime()) end
  if rest=='wake' or rest=='faint' or rest=='passive' or rest=='kill' then return R.Change(p,rest,CurTime()) end
  if rest=='awake' and (p.m.manualSleep or p.m.manualPassive or p.m.faint) then return R.Change(p,'wake',CurTime()) end
  if not R.SettleChoice(p,CurTime()) then return false end
 end
 if not R.Independent(p) then return false end
 if rest=='passive' then passive(p,CurTime(),quiet) return true end
 if rest~='awake' and rest~='asleep' and rest~='lifeless' and rest~='dead' then return false end
 local lifeless=p.rest=='lifeless'
 p.rest=rest
 if rest~='awake' then p.neckOn=nil if p.b.head then p.b.head[4]=0 end end
 local now=CurTime()
 -- (Killed before it was saved or copied: still so. Brought to life: whatever was, is over.)
 if rest=='dead' then B.Rest(p.b) p.m.plan=nil K.SetState(p.m,now,'dead') p.m.awake=0 K.Drop(p.m) K.LookAway(p.m,now,1e6)
 elseif rest=='lifeless' then
  if R.Cancel then R.Cancel(p) end
  p.episode=(p.episode or 0)+1
  B.Rest(p.b) K.Drop(p.m) K.LookAway(p.m,now,0)
  p.m.manualSleep,p.m.manualPassive,p.m.terminal,p.m.passive=nil,nil,nil,nil
  p.m.plan,p.m.faint,p.m.outTill,p.m.water=nil,nil,nil,nil
  if Life.swimmers then Life.swimmers[p]=nil end
 elseif p.m.state=='dead' or p.m.state=='dying' or p.m.state=='going' or lifeless then
  if R.Cancel then R.Cancel(p) end
  p.episode=(p.episode or 0)+1
  -- Restart with empty targets. The last jerk and delayed sounds belonged to the previous body.
  p.b,p.neckOn,p.lifts=B.New(),nil,nil
  p.processed,p.m.passive,p.directUntil,p.place,p.over,p.waitingTill=nil,nil,nil,nil,nil,nil
  p.nextStep=0
  K.Revive(p.m,now,.6)
  if rest=='awake' and not quiet then
   local active=mmdhl.active
   if not p.driven and active and active.ResetHealth then active.ResetHealth(p.ent) end
   -- A revive can follow an impact before the last packed state reached the client.
   K.Do(p.m,now,{tag='resume'})
   -- Let the restored state reach the client before playing its first breath.
   local act=K.Happen(p.m,now,'sigh',.4)
   if act then act.tag='relief' K.Do(p.m,now+.18,act) end
  end
 end
 if rest=='asleep' and p.m.state=='awake' then K.SetState(p.m,now,'asleep') p.m.drowsy=1 K.Drop(p.m) K.LookAway(p.m,now,0) if quiet then p.m.awake=0 end
 elseif rest=='awake' and (p.m.state=='asleep' or p.m.state=='out') then Life.Happen(p.ent,'wake',p.m.state=='out' and .6 or .5) end
 p.nextAt=0 p.sentWho=nil
 if not quiet then R.Publish(p) store(p) end
 return true
end

local sight={mask=MASK_SOLID_BRUSHONLY}
local function clear(from,to) sight.start,sight.endpos=from,to return not util.TraceLine(sight).Hit end
-- Showing it -------------------------------------------------------------------------------------------------------------
local SECONDS={hurt1=.6,hurt2=.8,hurt3=1,hurt4=.9,strain=.9,fear=.7,sigh=.9,yawn=1.4,laugh=.7,drop=.7,cough=.8,last=1}
-- Which take of a sound: lane sound's bag, where every take has its turn before one comes again; else any.
local function diceFor(p,moment)
 local v=mmdhl.lifeVoices
 return v and v.Dice and p.voice and p.voice~='none' and v.Dice(p.voice,moment,p) or L.CueSeed(p.m,'take')*16+L.CueSeed(p.m,'take')%16
end
local function clipSeconds(p,moment,dice)
 local v=mmdhl.lifeVoices
 local clip=v and v.Clip and p.voice and p.voice~='none' and v.Clip(p.voice,moment,dice)
 if clip and clip.seconds then return clip.seconds*100/K.Pitch(dice,clip) end
 -- Without an adapter the model can still schedule gestures in a soundless installation.
 if not mmdhl.bodySound then return SECONDS[moment] or .5 end
end
local function look(p,l,seconds,now)
 local m=p.m
 if l.ent and not IsValid(l.ent) and l.ent~=nil and not l.pos then return end
 if l.kind=='wound' and not l.bone then return end
 return K.LookAt(m,now,seconds,{ent=l.ent,pos=l.pos,bone=l.bone,kind=l.kind,interest=l.interest,key=l.key})
end
-- Count the nearby company once per second. Explicit interactions take precedence
-- over idle cooldowns. The host can adjust the crowd limit or remove it entirely.
Life.FEW,Life.ROOM=3,520
local company,hushed,countAt=setmetatable({},{__mode='k'}),setmetatable({},{__mode='k'}),0
local function count(now)
 if now<countAt then return end countAt=now+1
 for _,ply in ipairs(player.GetHumans()) do
  local at,n=ply:EyePos(),0
  for ent,p in pairs(cast) do if ent~=ply and p.head and p.rest~='lifeless' and p.m.state=='awake' and p.head:DistToSqr(at)<Life.ROOM*Life.ROOM then n=n+1 end end
  company[ply]=n
 end
end
Life.Company=company
local function voiceFrequency(name,old,value)
 local idle=name=='mmdhl_life_idle_frequency'
 local before,after=(tonumber(old) or 100)/100,(tonumber(value) or 100)/100
 if before==after then return end
 local now=CurTime()
 if idle then
  for ply,at in pairs(hushed) do hushed[ply]=K.RetimeVoice(at,now,before,after) end
 end
 for _,p in pairs(cast) do K.VoiceChanged(p.m,now,idle,before,after) end
end
cvars.AddChangeCallback('mmdhl_life_idle_frequency',voiceFrequency,'MMDHL.LifeVoice')
cvars.AddChangeCallback('mmdhl_life_reaction_frequency',voiceFrequency,'MMDHL.LifeVoice')
function Life.Asks(p) p.askedTill=CurTime()+4 end
local function heardWell(p,own,now)
 local near=p.near if not IsValid(near) then return not own,'no_listener' end
 local n=company[near] or 0
 if own then
  local limit=number('idle_crowd')
  if limit>0 and n>limit then return false,'crowd' end
  if now<(hushed[near] or 0) then return false,'listener_gap',hushed[near] end
  return true
 end
 return n<=1 or now<(p.askedTill or 0),'bystander'
end
local function bones(p) if not p.boneOf then p.boneOf=Life.BonesOf(p.ent) end return p.boneOf end
Life.HAND_BODY={handL=7,handR=11} -- physics bodies
Life.BODY_OF={chest=2,head=3,armL=5,foreL=6,handL=7,armR=9,foreR=10,handR=11}
-- Whether a hand of hers may go somewhere: one who stands, with empty hands, and whom nothing else moves.
local function handFree(p) return (p.kind=='npc' or p.kind=='player') and (p.grips or 0)==0 and not p.posed and not p.dancing and not p.driven and p.m.state=='awake' end
-- The nearest player's eyes, for what should be done where one sees it; nil: nobody is near enough to see a hand move.
Life.SEES=L.VIEW
local function watcher(p,at)
 local best,bestD,who=nil,Life.SEES*Life.SEES,nil
 at=at or p.ent:WorldSpaceCenter()
 for _,ply in ipairs(player.GetHumans()) do if ply~=p.ent then local eye=ply:EyePos() local d=eye:DistToSqr(at) if d<bestD then best,bestD,who=eye,d,ply end end end
 return best,bestD,who
end
Life.Watcher=watcher
-- Of somebody's two hands (bodies 7, 11) or feet (14, 17) the one nearer to a place: true for the left one.
local function nearer(ent,limb,eye)
 local l,r=ent:GetPhysicsObjectNum(limb=='foot' and 14 or 7),ent:GetPhysicsObjectNum(limb=='foot' and 17 or 11)
 return IsValid(l) and IsValid(r) and l:GetPos():DistToSqr(eye)<=r:GetPos():DistToSqr(eye)
end
-- Somebody who is going looks for a friend, or for the sky.
local up=Vector(0,0,1)
local function finds(p,what,now)
 local head=p.head or p.ent:WorldSpaceCenter()
 if what=='friend' then
  local best,bestD=nil,420
  for ent,q in pairs(cast) do if q~=p and q.head and q.m.state=='awake' and q.rest~='lifeless' then local d=q.head:Distance(head) if d<bestD and clear(head,q.head) then best,bestD=ent,d end end end
  if best then return {ent=best,kind='friend',interest=.7,key=best} end
 end
 return {pos=head+Vector(math.Rand(-90,90),math.Rand(-90,90),220),kind='place',interest=.5,key='sky'}
end
-- A look round: some way off to a side, level.
local function round_(p) local a=math.Rand(0,2*math.pi) return {pos=(p.head or p.ent:WorldSpaceCenter())+Vector(math.cos(a)*220,math.sin(a)*220,10),kind='place',interest=.6,key='round'} end
local BUBBLE={} for i,name in ipairs(Life.BUBBLES) do BUBBLE[name]=i end
local SHOWS={hand={'handL','handR'},fore={'foreL','foreR'},head={'head','head'}}
-- Whether nothing more important holds her eyes, for a glance that can wait.
local function eyesFree(p,now)
 local m,f,l,ent=p.m,p.facts,p.m.look,p.ent
 if m.state~='awake' or m.fear>.35 or (f.threat or 0)>.05 or f.held or f.swims or p.dancing or p.driven then return false end
 if l and now<l.untill and (l.strong or (l.interest or 0)>=.5) then return false end
 return not (ent:IsNPC() and ent.GetEnemy and IsValid(ent:GetEnemy()))
end
local function carried(p) return IsValid(p.heldBy) or IsValid(p.movedBy) end
-- Most turns finish in arrival order without a single priority comparison. Only a
-- full list can displace an older event. Keep the survivors in their original order.
local Delivery={}
function Delivery.priority(e)
 local ev,v,h=e.ev,e.v,e.hands
 if ev=='death' or ev=='wake' or ev=='faint' or ev=='release' or e.phase and not ev then return 8 end
 if h then
  for i=1,2 do
   local hand=h[i]
   if hand=='limp' or hand=='leave' or h[1]=='auto' and h[2]=='auto' then return 7 end
  end
 end
 if v=='words' or ev=='hit' or ev=='press' or ev=='land' then return 6 end
 if h or ev=='lift' or ev=='drop' or ev=='reach' or ev=='hold' or ev=='hint' then return 5 end
 if v then return (K.RANK[v] or 0)>=3 and 5 or (K.RANK[v] or 0)>=1 and 4 or 3 end
 if ev=='blink' or ev=='wink' or ev=='nod' or ev=='shake' or ev=='tilt' then return 0 end
 if ev=='nerve' or ev=='stiff' or ev=='bubbles' then return 1 end
 return 2
end
function Delivery.slot(list,e)
 local lowest=Delivery.priority(e)
 if lowest==0 then return end
 local slot,duplicate
 for i=1,#list do
  local old=list[i]
  local rank=old.rank
  if rank==nil then rank=Delivery.priority(old) old.rank=rank end
  if rank<lowest then
   slot,lowest=i,rank
   if rank==0 then break end
  elseif not duplicate and rank==lowest and rank>=6 and old.ent==e.ent and old.ev==e.ev and old.bone==e.bone then
   -- Keep a fresh update of an already represented limb when all slots are direct.
   duplicate=i
  end
 end
 if slot or duplicate then return slot or duplicate end
 if lowest==6 and K.TOUCHES[e.ev] then
  -- A volley on one limb must not claim the last slot from a different limb or
  -- actor. Only an all-direct tie needs this bounded table. Never replace a line.
  local seen,oldest={}
  for i=1,#list do
   local old=list[i]
   if old.rank==6 and K.TOUCHES[old.ev] then
    if not IsValid(old.ent) then return i end
    oldest=oldest or i
    local bone=old.bone
    if not bone or bone<0 or bone>63 then bone=64 end
    local key=(old.ent:EntIndex()*64+Life.EVENT_AT[old.ev])*65+bone
    if seen[key] then return seen[key] end
    seen[key]=i
   end
  end
  return oldest
 end
end
-- Preserve the immediate one-voice reservation within a turn. If capacity drops
-- that cue for every listener, undo only its changes, leaving a newer line intact.
function Delivery.cancel(e,why)
 local p=e.speaker
 if not p then return end
 local m=p.m
 if m==e.mind then
  local key='v:'..e.v
  if m.last[key]==e.booked then m.last[key]=e.priorLast end
  if m.spokeAt==e.booked and m.spokeMoment==e.v and m.spokeTill==e.bookedTill and p.lastVoiceDice==e.dice then
   m.spokeAt,m.spokeTill,m.spokeRank,m.spokeMoment=e.priorAt,e.priorTill,e.priorRank,e.priorMoment
   p.lastVoiceDice=e.priorDice
  end
  if e.newQuiet and m.quietTill==e.newQuiet then m.quietTill=e.priorQuiet end
  if e.newOwn and m.ownTill==e.newOwn then m.ownTill,m.ownScaled=e.priorOwn,e.priorScaled end
 end
 if e.listener and hushed[e.listener]==e.newHush then hushed[e.listener]=e.priorHush end
 if Life.Trace then Life.Trace(e.ent,'voice',e.v,why or 'capacity_unheard') end
 e.speaker=nil
end
function Delivery.full(list,e,recipient)
 local slot=Delivery.slot(list,e)
 local dropped=e
 if slot then dropped=table.remove(list,slot) list[#list+1]=e end
 if recipient then dropped.capped=true else Delivery.cancel(dropped) end
 if Life.Trace then
  local outcome=recipient and (slot and 'recipient_displaced' or 'recipient_full') or (slot and 'server_displaced' or 'server_full')
  Life.Trace(dropped.ent,'queue',dropped.ev or dropped.v or 'state',outcome,'limit',#list,'kept',slot and (e.ev or e.v or 'state') or nil)
 end
 return slot~=nil
end
function Delivery.queue(e,p)
 -- A single engine entity can have a new model or binding by flush time.
 -- Keep the original owner even if the state number is still being settled.
 e.origin,e.generation,e.mind=p,p.generation,p.m
 if #out>=Life.MOST_EVENTS*2 then return Delivery.full(out,e,false) end
 out[#out+1]=e
 return true
end
local function show(p,act,now)
 if act.tag=='back' or act.tag=='rescue' or act.tag=='air' then
  if p.m.lungs and p.m.lungs.covered or p.facts.mouth then return end
  if act.tag=='rescue' and (p.facts.held or p.facts.blocked or not D.Willing(p.m)) then return end
 end
 if act.puff and number('reactions')<=0 then return end
 -- A hand can pick the body up between two beats. Discard the pending one without replaying it on release.
 if act.autoPulse and (carried(p) or number('twitch')<=0) then return end
 if act.pose=='wound' and number('guard_wound')==0 then act.pose=nil end
 if act.hands and number('grip')==0 and (act.tag=='dying' or act.tag=='faint' or act.tag=='lets') then
  -- A release is still needed if the player switched grips off halfway through a gesture.
  for i=1,2 do if act.hands[i]=='fist' or act.hands[i]=='spread' then act.hands[i]='auto' end end
 end
 if act.tag=='balance' and (carried(p) or p.pins and p.pins>0 or p.m.state~='dying') then return end
 if (act.pose=='roll' or act.pose=='releasepose' or act.pose=='cheek') and carried(p) then return end
 local m,e=p.m,nil
 -- (It waits for its moment some seconds, then it is forgotten.)
 if act.mild and not eyesFree(p,now) then act.tries=(act.tries or 0)+1 if act.tries<=5 and m.state=='awake' then K.Do(m,now+1.1,act) end return end
 if act.finds then act.look=act.finds=='round' and round_(p) or finds(p,act.finds,now) end
 if act.near then
  local eye=watcher(p) if eye then act.left=nearer(p.ent,act.near,eye) end
  -- (Unless she lies on that one.)
  local top=L.Upper(m) if top then act.left=top=='L' end
  local stuck,limb=m.plan and m.plan.stuck,act.near=='foot' and 'leg' or 'arm'
  if stuck and stuck[limb..(act.left==false and 'R' or 'L')] and not stuck[limb..(act.left==false and 'L' or 'R')] then act.left=act.left==false end
 end
 if not L.Allowed(m,act,now) then return end
 if act.shows then act.bone=SHOWS[act.shows][act.left==false and 2 or 1] end
 -- A delayed nod belongs to the exchange the client could see.
 if act.answer and not act.answer.published then return end
 if act.look then
  if act.mate or act.tag=='idle' and act.look.kind=='place' then
   local held=m.look
   local claimed=held and held.untill>now and (held.kind=='said' or held.kind=='threat' or held.strong)
   local unavailable=p.still or p.dancing or p.posedEyes or p.posedFace or m.state~='awake'
   local missing=act.mate and (not IsValid(act.mate) or cast[act.mate]~=act.look.key)
   if claimed or unavailable or missing then
    if Life.Trace then Life.Trace(p.ent,'gaze',act.look.kind,claimed and 'claimed' or missing and 'gone' or 'unavailable') end
    return
   end
  end
  local chosen=look(p,act.look,act.seconds or 1.5,now)
  if chosen and act.mate then chosen.reply=act.look end
 end
 local v,ev=act.v,act.ev
 -- One who stands puts a hand on the place that hurts (the natives reach for it); a ragdoll's muscles do it (Life.Pose).
 local reach=act.pose=='wound' and act.bone~=nil and p.kind=='npc' and handFree(p) and (act.s or 0)>=.28
 if ev=='hold' and not handFree(p) then ev=nil end
 -- Quiet reactions to other characters are a listening choice. Do not let
 -- ordinary breathing bypass the separate short-range breath controller.
 local can,reason,again,quiet,own,scaled
 if v and p.kind=='player' and (K.RANK[v] or 0)<2 and not K.PLAYER_REACTIONS[v] and m.distress<.3 then v,reason=nil,'quiet_player' end
 -- (A sound an older set of voices does not have.)
 if v and act.instead then local w=mmdhl.lifeVoices if not (w and w.Clip and p.voice and p.voice~='none' and w.Clip(p.voice,v,0)) then v=act.instead end end
 if v and (act.own or K.RANK[v]==0) then
  local heard,why,untilAt=heardWell(p,act.own,now)
  if not heard then v,reason,again=nil,why,untilAt end
 end
 if v then
  if p.voice=='none' then reason='silent'
  elseif mmdhl.bodySound and not p.voice then reason='no_voice'
  elseif #out>=Life.MOST_EVENTS*2 and not Delivery.slot(out,{ent=p.ent,ev=ev,v=v,hands=act.hands,bone=act.bone}) then
   reason='event_limit'
   if Life.Trace and not ev and not act.hands then Life.Trace(p.ent,'queue',v,'server_full','limit',#out) end
  else
   quiet,own,scaled=m.quietTill,m.ownTill,m.ownScaled
   can,reason,again=K.MaySpeak(m,now,v,act.own)
  end
 end
 if can then
  local dice=diceFor(p,v)
  local seconds=clipSeconds(p,v,dice)
  if seconds then
   e={ev=ev or reach and 'reach' or nil,v=v,vs=act.vs,dice=dice,
    speaker=p,mind=m,booked=now,priorLast=m.last['v:'..v],priorDice=p.lastVoiceDice,
    priorAt=m.spokeAt,priorTill=m.spokeTill,priorRank=m.spokeRank,priorMoment=m.spokeMoment}
   if quiet~=m.quietTill then e.priorQuiet,e.newQuiet=quiet,m.quietTill end
   if own~=m.ownTill then e.priorOwn,e.priorScaled,e.newOwn=own,scaled,m.ownTill end
   if act.own and p.near then
    e.listener,e.priorHush=p.near,hushed[p.near]
    e.newHush=now+K.Rand(L.VoiceDice(m),18,35)/max(.01,K.VoiceRate('idle'))
    hushed[p.near]=e.newHush
   end
   K.Spoke(m,now,v,seconds)
   e.bookedTill,p.lastVoiceDice=m.spokeTill,dice
   reason='scheduled'
  else
   -- MaySpeak reserves social quiet before the adapter checks availability.
   m.quietTill,m.ownTill,m.ownScaled=quiet,own,scaled
   reason='missing_take'
  end
 end
 if Life.Trace and act.v then
  Life.Trace(p.ent,'voice',act.v,reason or 'suppressed','state',m.state,'strength',act.vs or .5,'untilAt',again or m.spokeTill,
    'nearby',company[p.near] or 0,'repeated',act.ongoing and m.ongoingN or 0,'dice',e and e.dice or -1)
 end
 local queued=false
 if not e and (ev or act.hands or reach or act.tag=='resume') then e={ev=ev or reach and 'reach' or nil} end
 if e then
  local bone=act.bone if isstring(bone) then bone=bones(p)[Life.BODY_OF[bone]] end
  local dir=act.dir if act.way then dir=Vector(act.way[1],act.way[2],act.way[3]):GetNormalized() end
  e.ent,e.s,e.dir,e.bone,e.hands,e.air,e.seed=p.ent,act.s,dir,bone,act.hands,act.air,L.CueSeed(m,e.ev or act.hands and 'hands')
  if Life.STATE_EVENTS[e.ev] or act.tag=='resume' or act.tag=='passive' then
   e.phase=m.state=='out' and L.Stage(m)==3 and 'going' or m.state
  end
  queued=Delivery.queue(e,p)
 end
 -- Air she lets go of, water she coughs up; and, once, how to help her.
 if act.bubbles then Delivery.queue({ent=p.ent,ev='bubbles',s=act.s or .5,bone=BUBBLE[act.bubbles],seed=math.random(0,255)},p) end
 if act.spit and act.spit>0 then Delivery.queue({ent=p.ent,ev='spit',s=act.spit,seed=math.random(0,255)},p) end
 if act.pose then Life.Pose(p,act,now) end
 if act.gesture then Life.Gesture(p,act.gesture) end
 return queued and e.v~=nil
end
Life.Show=show
-- A gesture of the game's own animations over whatever an NPC does: a wave, the arms before the face. Only for one who stands
-- about with empty hands.
Life.GESTURES={wave={near='Wave_close',far='Wave'},guard={near='Fear_Reaction_gesture'}}
function Life.Gesture(p,name)
 local ent,g=p.ent,Life.GESTURES[name]
 if not g or p.kind~='npc' or p.driven or p.dancing or p.posed or (p.grips or 0)~=0 or p.heldBy or not ent.AddGestureSequence or ent:IsMoving() or ent:GetVelocity():Length()>25 then return false end
 local id=ent:LookupSequence(g.far and (p.nearest or 0)>260 and g.far or g.near)
 if not id or id<1 then return false end
 local layer=ent:AddGestureSequence(id,true)
 if layer and layer>=0 then ent:SetLayerBlendIn(layer,.22) ent:SetLayerBlendOut(layer,.35) end
 return true
end
-- Somebody she looks at for a while stands at her side: she turns round to them, with the game's own steps for a turn. Only an
-- NPC that stands about with nothing to do and may do small things by itself; where the AI is switched off nobody turns.
Life.ASIDE=50 -- degrees off her way before she does
local turning,noAI={},GetConVar('ai_disabled')
local TOWARD={player=true,speaks=true,threat=true,lens=true,dance=true,hurt=true,sound=true,said=true}
local function free(p)
 local ent=p.ent
 if p.kind~='npc' or p.driven or p.dancing or p.posed or p.heldBy or p.m.state~='awake' or not IsValid(ent) or not ent.SetIdealYawAndUpdate or noAI and noAI:GetBool() then return false end
 local s=ent:GetNPCState() if s~=NPC_STATE_IDLE and s~=NPC_STATE_ALERT then return false end
 return not IsValid(ent:GetEnemy()) and not ent:IsMoving() and ent:GetVelocity():LengthSqr()<25
end
local function turnRound()
 local now,any=CurTime(),false
 for p,t in pairs(turning) do
  if cast[p.ent]==p and free(p) then
   local k=clamp((now-t.from)/t.takes,0,1)
   p.ent:SetIdealYawAndUpdate(t.yaw+t.way*k*k*(3-2*k),360)
   if k<1 then any=true else turning[p]=nil end
  else turning[p]=nil end
 end
 if not any then hook.Remove('Tick','MMDHL.LifeTurn') end
end
function Life.Face(p,now)
 local l,m=p.m.look,p.m
 if p.kind~='npc' or turning[p] then return end
 local at=l and now<l.untill and l.interest>.4 and TOWARD[l.kind] and (IsValid(l.ent) and l.ent:GetPos() or l.pos) or nil
 local dt=min(now-(p.facedAt or now),1) p.facedAt=now
 local to=at and at-p.ent:GetPos() if to then to.z=0 end
 local way=to and to:LengthSqr()>100 and math.AngleDifference(to:Angle().y,p.ent:GetAngles().y) or 0
 -- (First the eyes and the head go; the feet follow when it lasts, or when she looks there again and again.)
 if number('lively')<=0 or math.abs(way)<Life.ASIDE then p.aside=max(0,(p.aside or 0)-dt*(at and 1 or .35)) return end
 -- Nobody turns the back on somebody who stands right before them, but for something that frightens.
 if l.kind~='threat' and p.near and l.ent~=p.near and p.nearest and p.nearest<170 then
  local mine=p.near:GetPos()-p.ent:GetPos()
  if math.abs(math.AngleDifference(mine:Angle().y,p.ent:GetAngles().y))<60 then return end
 end
 p.aside=(p.aside or 0)+dt
 if p.aside<.5+1.1*(1-m.tempo) or not free(p) then return end
 p.aside=0
 -- Not to the last degree: nobody squares up to somebody like a soldier.
 way=way-(way>0 and 1 or -1)*math.Rand(4,16)
 turning[p]={from=now,takes=.5+math.abs(way)/(120+60*m.tempo),yaw=p.ent:GetAngles().y,way=way}
 hook.Add('Tick','MMDHL.LifeTurn',turnRound)
 return true
end
function Delivery.bound(e)
 local p=e.origin
 return p.ent==e.ent and p.m==e.mind and p.generation==e.generation and R.Bound(p)
end
function Delivery.send(out)
 local n=#out if n==0 then return end
 -- Stamp the accepted turn once, before selecting recipients. A contact
 -- can be flushed before the periodic mood sample runs.
 local kept=0
 for i=1,n do
  local e=out[i]
  if Delivery.bound(e) then
   local p=e.origin
   if p.selection then
    R.Publish(p)
    e.episode=floor(p.selection/256)
   end
   kept=kept+1
   out[kept]=e
  else
   Delivery.cancel(e,'superseded')
  end
 end
 for i=kept+1,n do out[i]=nil end
 n=kept
 if n==0 then return end
 for _,ply in ipairs(player.GetHumans()) do
  local mine={}
  for i=1,n do
   local e=out[i]
   if IsValid(e.ent) and (e.only==nil or e.only==ply) and (e.ent==ply or ply:TestPVS(e.ent)) then
    if #mine<Life.MOST_EVENTS then mine[#mine+1]=e else Delivery.full(mine,e,true) end
   end
  end
  if #mine>0 then
   local tagged=R.listeners[ply] and R.listeners[ply]==(ply.GetCreationID and ply:GetCreationID() or true)
   net.Start(tagged and Life.NET_EPISODE or Life.NET) net.WriteUInt(#mine,5)
   for i=1,#mine do
    local e=mine[i]
    if n>Life.MOST_EVENTS and e.speaker then e.sent=true end
    Life.WriteEvent(e)
    if tagged then net.WriteUInt(e.episode or 0,23) end
   end
   net.Send(ply)
  end
 end
 for i=n,1,-1 do
  local e=out[i]
  if e.capped and not e.sent and e.speaker then Delivery.cancel(e) end
  out[i]=nil
 end
end
local function flush() Delivery.send(out) end
Life.Flush=flush
-- Deliver the accepted contact before changing the selection. Leave
-- unrelated actors and cancellable gestures in their ordinary queue.
function Delivery.injury(p)
 if #out==0 then return end
 local batch,kept={},0
 for i=1,#out do
  local e=out[i]
  if e.origin==p and (e.ev=='hit' or e.ev=='land') then batch[#batch+1]=e
  else kept=kept+1 out[kept]=e end
 end
 for i=#out,kept+1,-1 do out[i]=nil end
 Delivery.send(batch)
end
function R.Cancel(p,trigger)
 R.ClearContacts(p)
 turning[p]=nil
 for i=#out,1,-1 do
  local e=out[i]
  if trigger=='head' and e.origin==p and e.ev=='hit' and not e.v and Delivery.bound(e) then
   -- Retain the current physical contact. Its independent hand and voice
   -- plans have already lost eligibility in the new episode.
   e.phase='out' trigger=nil
  elseif e.ent==p.ent or e.speaker==p then
   Delivery.cancel(e,'superseded')
   table.remove(out,i)
  end
 end
end
-- What moves her, for the natives.
local function moves(p)
 if p.dancing or p.kind=='dancer' then return 'dance' end
 if p.m.state=='dead' then return 'dead' end
 if p.m.state=='going' or p.m.state=='out' and p.m.faint and p.m.faint.settled then return p.driven and 'driven' or 'out' end
 if p.said and p.said.kind then return p.said.kind end
 if p.driven then return 'driven' end
 if p.kind=='npc' or p.kind=='player' then return p.posed and 'posed' or 'living' end
 return p.posed and 'posed' or 'limp'
end
local motionChanged
local function publish(p,now)
 local ent,m=p.ent,p.m
 Life.strain.Check(p,now)
 R.Publish(p)
 local stage=p.rest=='lifeless' and 1 or L.Stage(m)
 if stage~=(p.stage or 1) then
  local before=p.stage or 1 p.stage=stage
  if stage>=2 and p.b.on then motionChanged(p,now,stage) end
  Life.Told('MMDHLLifeStage',ent,stage,before)
  if Life.Trace then Life.Trace(ent,'motion','stage',m.state,'was',before,'stage',stage,'passive',m.passive==true,'posed',p.still==true) end
 end
 local faceOnly=p.still and Life.strain.PosedFace(p)
 local alive=p.rest~='lifeless' and (not p.still or faceOnly or p.m.state=='dead' or p.m.state=='going')
 Life.water.Publish(p,alive)
 local who=alive and p.who or 0
 if who~=p.sentWho then ent:SetNW2Int(Life.WHO,who) p.sentWho=who end
 if not alive then if p.sentA~=0 or p.sentB~=0 or p.sentLook~=0 then ent:SetNW2Int(Life.A,0) ent:SetNW2Int(Life.B,0) ent:SetNW2Int(Life.LOOK,0) p.sentA,p.sentB,p.sentLook=0,0,0 end return end
 local kind=faceOnly and 'posed' or moves(p)
 local reserveFace=p.posedFace or kind=='posed' and not faceOnly and ent:IsRagdoll()
 local a,b=K.Pack(m,faceOnly and Life.strain.PosedMoods(p) or K.Moods(m,p.moods),
  kind,reserveFace,p.posedEyes or faceOnly)
 a=a+Life.STATE_MARK
 if a~=p.sentA then ent:SetNW2Int(Life.A,a) p.sentA=a end
 if b~=p.sentB then ent:SetNW2Int(Life.B,b) p.sentB=b end
 local l,v=not faceOnly and m.look,0
 if m.lookChanged then p.lookCount=p.lookCount+1 m.lookChanged=nil end
 if l and now<l.untill then
  if l.ent then if IsValid(l.ent) then v=K.PackLook(1,l.ent:EntIndex(),l.interest,p.lookCount) end
  elseif l.bone then v=K.PackLook(2,Life.HAND_BODY[l.bone] and bones(p)[Life.HAND_BODY[l.bone]] or l.bone,l.interest,p.lookCount)
  elseif l.pos then
   if p.sentAt~=l.pos then ent:SetNW2Vector(Life.AT,l.pos) p.sentAt=l.pos end
   v=K.PackLook(3,0,l.interest,p.lookCount)
  end
 end
 if v~=p.sentLook then ent:SetNW2Int(Life.LOOK,v) p.sentLook=v end
 -- Several actions can be due in one turn. Only acknowledge the reply
 -- that survived to the outgoing look, never a superseded selection.
 if l and l.reply and v~=0 and p.mates and cast[l.ent]==l.key then
  l.reply.published=true l.reply=nil
  p.mates[l.ent]=true p.pairAt=now+K.Span(m,26,.5)
  m.nextIdle=max(m.nextIdle,l.untill+.3)
  if Life.Trace then Life.Trace(p.ent,'gaze','friend','published') end
 end
end

-- The facts ----------------------------------------------------------------------------------------------------------------
-- Whether she can see a thing: asked again after 0.6 to 1 s.
local function sees(p,key,from,to,now)
 local v=p.vis[key]
 if not v or now>=v.till then v=v or {} p.vis[key]=v v.ok=clear(from,to) v.till=now+math.Rand(.55,.95) end
 return v.ok
end
-- Where her eyes are and which way her head points. The 'eyes' attachment is asked for once: it makes the game set up all her
-- bones. After that a ragdoll's come from the body of her head, and an NPC's from where the game says it looks from (on the
-- server its head only follows the animation; the natives turn it on each screen).
local function headOf(p)
 local ent=p.ent
 if ent:IsPlayer() then return ent:EyePos(),ent:GetAimVector(),up end
 if not ent:IsRagdoll() then return ent:EyePos(),ent:GetForward(),up end
 local body=ent:GetPhysicsObjectNum(3)
 if not IsValid(body) then return ent:WorldSpaceCenter(),ent:GetForward(),up end
 local at,turned=body:GetPos(),body:GetAngles()
 if p.eyesOn~=ent then
  p.eyesOn,p.eyesAt,p.eyesTo=ent,nil,nil
  local id=ent:LookupAttachment('eyes') or 0 local a=id>0 and ent:GetAttachment(id)
  -- (Its bones may be a tick older than its bodies: near enough while she does not fly, else asked again.)
  if a and a.Pos:DistToSqr(at)<60*60 then p.eyesAt,p.eyesTo=WorldToLocal(a.Pos,a.Ang,at,turned) else p.eyesOn=nil return at,ent:GetForward(),up end
 end
 local eyes,way=LocalToWorld(p.eyesAt,p.eyesTo,at,turned)
 return eyes,way:Forward(),way:Up()
end
-- How a weapon is held (Life.GripOf): round its handle with the right hand, the left under it, or beside.
local HOLD={pistol='long',revolver='long',smg='long',ar2='long',shotgun='long',rpg='long',crossbow='long',physgun='long',camera='both',duel='both',melee='one',melee2='both',knife='one',grenade='one',slam='both',passive='long'}
function Life.GripOf(ent)
 local w=ent.GetActiveWeapon and ent:GetActiveWeapon() or nil
 if not IsValid(w) then return 0 end
 return K.GRIP[HOLD[w.GetHoldType and w:GetHoldType() or ''] or 'none']
end
-- What a weapon in somebody's hands is to her: 'gun', 'camera' or nil.
local HARMLESS={weapon_physgun=true,weapon_physcannon=true,gmod_tool=true,weapon_medkit=true,weapon_fists=true,none=true,weapon_empty_hands=true,weapon_mmdhl=true,weapon_crowbar=true,weapon_stunstick=true,weapon_bugbait=true}
local GUNS={pistol=true,revolver=true,smg=true,ar2=true,shotgun=true,rpg=true,crossbow=true,duel=true}
function Life.Points(ply)
 local w=ply:GetActiveWeapon() if not IsValid(w) then return nil end
 local class=w:GetClass()
 if class=='gmod_camera' then return 'camera' end
 if HARMLESS[class] then return nil end
 local hold=w.GetHoldType and w:GetHoldType() or ''
 if GUNS[hold] or w:GetPrimaryAmmoType()>=0 then return 'gun' end
 return nil
end
-- Two characters see each other or do not: one question for both, and not as often as for a player.
local function meets(p,q,from,to,now)
 local v=p.vis[q]
 if not v or now>=v.till then
  local w=q.vis[p] if w and now<w.till then return w.ok end
  v=v or {} p.vis[q]=v v.ok=clear(from,to) v.till=now+math.Rand(1.4,2.2)
 end
 return v.ok
end
-- Things that draw the eye for a moment: {ent=|pos=, kind=, till=, by=}. Few, and old ones go.
local things={}
function Life.Notice(thing,seconds)
 thing.till=CurTime()+(seconds or 3)
 if #things>=12 then table.remove(things,1) end
 things[#things+1]=thing
end
local function rootOf(p) local ph=p.ent:GetPhysicsObject() return IsValid(ph) and ph or nil end
local down={mask=MASK_SOLID_BRUSHONLY}
local function heightOver(pos) down.start,down.endpos=pos,pos-Vector(0,0,420) local t=util.TraceLine(down) return t.Hit and pos.z-t.HitPos.z or 420 end
-- Whether a tool, a saved pose or another add-on holds her face (any weight of it on the server: the layer never writes
-- one), her eyes, or her bones. Looked at once a second.
local FACE={'困る','怒り','上','下','真面目','にこり','まばたき','笑い','ウィンク','ウィンク右','ウィンク２','ｳｨﾝｸ２右','ウィンク２右','なごみ','はぅ','びっくり','じと目','ｷﾘｯ','キリッ','あ','い','う','え','お','ん','ワ','ω','∧','▲','口角上げ','口角下げ','口横広げ','にやり','にやり２','ぺろっ','てへぺろ','痛み','痛み1','痛み2','痛み１','痛み２','mouth_pain','mouth_pain_open','fcl_mth_sorrow'}
for i=1,#FACE do FACE[FACE[i]]=true end
local faceOf=setmetatable({},{__mode='k'})
local function faceSlots(ent)
 local rig=mmdhl.GetRig(ent) if not rig then return {} end
 local list=faceOf[rig]
 if not list then list={} for i,m in ipairs(rig.morphs or {}) do if FACE[string.lower(m.original or '')] then list[#list+1]=i-1 end end faceOf[rig]=list end
 return list
end
-- Whether somebody has turned or moved an eye. (MMDHLEyeDriver says 'bones' for good once anybody wrote one, with nothing too:
-- a dance does at its start and its end.)
local function eyesMoved(ent)
 for _,name in ipairs({'Eye_L','Eye_R'}) do
  local b=ent:LookupBone(name)
  if b and (ent:GetManipulateBoneAngles(b)~=angle_zero or ent:GetManipulateBonePosition(b)~=vector_origin) then return true end
 end
 return false
end
-- Whether somebody has bent a finger of that hand (the Finger Poser, a saved pose): then the hand is theirs.
local FINGERS={'0','1','11','2','21','3','31','4','41'}
local function fingersPosed(ent,side)
 for _,n in ipairs(FINGERS) do local b=ent:LookupBone('ValveBiped.Bip01_'..side..'_Finger'..n) if b and ent:GetManipulateBoneAngles(b)~=angle_zero then return true end end
 return false
end
local function tools(p,now)
 if now<(p.toolsAt or 0) then return end
 p.toolsAt=now+1
 local ent=p.ent
 -- (Who hates a player, the Dynamic Active Ragdoll says, for its bodies and for NPCs of its own.)
 local active=mmdhl.active p.hostile=active and active.Hostile and active.Hostile(ent)==true or nil
 local face=false
 if not p.dancing then for _,i in ipairs(faceSlots(ent)) do local w=mmdhl.GetMorphWeight(ent,i) if w and math.abs(w)>.04 then face=true break end end end
 p.posedFace=face
 local target=ent.MMDEyeTarget
 p.posedEyes=ent.MMDHLEyeDriver=='bones' and eyesMoved(ent) or ent.MMDHLEyeDriver=='target' and isvector(target) and not target:IsZero() or false
 -- What she holds, if anything, is what her fingers close round.
 local grips=(p.kind=='npc' or p.kind=='player') and Life.GripOf(ent) or 0
 if (p.kind=='npc' or p.kind=='player') and not p.dancing then
  if now>=(p.fingersAt or 0) then p.fingersAt=now+3 p.poseL,p.poseR=fingersPosed(ent,'L'),fingersPosed(ent,'R') end
  if p.poseL or p.poseR then grips=(p.poseL and p.poseR or grips~=0) and K.GRIP.leave or p.poseL and K.GRIP.leaveL or K.GRIP.leaveR end
 end
 if grips~=p.grips then p.grips=grips p.who=K.PackWho(p.m.seed,p.m.temper,Life.VoiceIndex(p.voice),grips) end
 -- Frozen by hand, all of her: a picture somebody made, and nothing in it moves by itself. A hand or two frozen: she hangs.
 local frozen=0
 if ent:IsRagdoll() and not Life.water.Placed(ent) then
  for i=0,ent:GetPhysicsObjectCount()-1 do local ph=ent:GetPhysicsObjectNum(i) if IsValid(ph) and not ph:IsMotionEnabled() then frozen=frozen+1 p.pinned=i end end
 end
 p.frozen=frozen>=12 p.hangs=frozen==1 p.pins=frozen
 p.posed=next(ent.MMDHLManual or {})~=nil
 p.still=ent:IsRagdoll() and not p.driven and not p.dancing and (p.frozen or p.posed or p.posedFace and p.kind=='ragdoll' and not ent.MMDHLBeforeFace or ent:GetNWBool('IsStatue',false))
end
local people=player.GetAll
-- Attention settings belong to the host. A scan already has the player's distance,
-- field angle and line of sight. Reuse these, including for the retained target.
local attentionAt,attentionRange,attentionArc,attentionHold,attentionIdle
local function attention(now)
 if now~=attentionAt then
  local get=mmdhl.active and mmdhl.active.Setting
  attentionAt=now
  attentionRange=get and get('eye_range',900) or 900
  attentionArc=get and get('attention_arc',110) or 110
  attentionHold=get and get('eye_hold',1.5) or 1.5
  attentionIdle=not get or get('idle',1)~=0
 end
 return attentionRange,attentionArc,attentionHold,attentionIdle
end
-- What there is to see, one entry each; the tables are used again at her next turn (K.ChooseLook copies what it takes).
local function note(p,key,kind,d,off,ent,pos,gazes)
 local list,pool=p.list,p.pool
 local n=#list+1
 local e=pool[n] if not e then e={} pool[n]=e end
 e.key,e.kind,e.d,e.off,e.ent,e.pos,e.gazes=key,kind,d,off,ent,pos,gazes
 list[n]=e
end
local function tidy(p,now)
 p.tidyAt=now+20
 for k,v in pairs(p.vis) do if now>v.till+5 then p.vis[k]=nil end end
 for _,t in ipairs({p.m.trust,p.m.seen,p.met or K.NOTHING,p.stare or K.NOTHING,p.went or K.NOTHING,p.spoke or K.NOTHING,p.mates or K.NOTHING}) do
  for k in pairs(t) do if (isentity(k) or istable(k)) and k.IsValid and not k:IsValid() then t[k]=nil end end
 end
end
local function gather(p,now,dt)
 if now>=(p.tidyAt or 0) then tidy(p,now) end
 local ent,m,f=p.ent,p.m,p.facts
 for k in pairs(f) do f[k]=nil end
 f.twitch=number('twitch')/100
 if m.plan then
  f.guardWound,f.grip,f.organic=number('guard_wound')~=0,number('grip')~=0,number('organic')~=0
 end
 for i=#p.list,1,-1 do p.list[i]=nil end
 local head,front,way=headOf(p)
 p.head,p.front=head,front
 local own=ent:IsPlayer() and ent or nil
 local ragdoll=ent:IsRagdoll()
 f.ragdoll=ragdoll
 local load=ragdoll and Life.burdens and Life.burdens[ent]
 if load then f.pinned,f.blocked=load.pinned,load.blocked end
 f.resting=ragdoll and p.said and p.said.kind=='limp' or false
 -- What another system says of her.
 if next(p.feel) then local felt=p.felt or {} p.felt=felt for k in pairs(felt) do felt[k]=nil end for _,said in pairs(p.feel) do for k,v in pairs(said) do if v>(felt[k] or 0) then felt[k]=v end end end f.feel=felt end
 -- Water and fire.
 local mid=ent:WorldSpaceCenter()
 local lies=ragdoll and (p.kind=='ragdoll' or p.kind=='body') or p.kind=='npc' and m.water~=nil
 if lies then
  f.mouth=Life.water.Airway(p,head,front,way)
  f.under=f.mouth f.drown,f.hold,f.back=number('drown')~=0,number('drown_hold'),number('drown_back')
 else f.under=Life.water.Wet(head) end
 local before=p.wetSince
 local inWater
 if ragdoll then inWater=Life.water.Observe(p,now,mid) else inWater=Life.water.Wet(mid) end
 f.water=f.under and 3 or inWater and 2 or ragdoll and p.wetSince and 1 or 0
 local swims=Life.swimmers[p]
 f.swims=ragdoll and not f.mouth and (swims and (swims.sits and .3 or 1) or p.driven and inWater and p.surface and head.z-p.surface<24 and 1) or nil
 f.fire=ent:IsOnFire()
 if inWater or f.under then
  if not ragdoll then p.wetSince=before or now end
  if not before and not m.manualSleep then Life.Happen(ent,'cold',f.under and .85 or .5) end
 elseif not ragdoll then p.wetSince=nil end
 if p.wasUnder and not f.under and not lies then Life.Happen(ent,'air',clamp(p.wasUnder/9,.2,1)) end
 p.wasUnder=f.under and (p.wasUnder or 0)+dt or nil
 -- Her body.
 local v=ent:GetVelocity()
 local root=ragdoll and rootOf(p)
 if root then v=root:GetVelocity() end
 local speed=v:Length()
 -- (The game says 0 of an NPC that walks: where was she a moment ago?)
 if p.kind=='npc' and not ragdoll then
  local at=ent:GetPos()
  if p.stood and now>p.stoodAt and now-p.stoodAt<1.2 then speed=max(speed,min(400,at:Distance(p.stood)/(now-p.stoodAt))) end
  p.stood,p.stoodAt=at,now
 end
 f.speed=speed
 local healthOwner=(p.kind=='npc' or own) and ent or p.kind=='body' and R.NPC(p)
 if healthOwner then local h,full=healthOwner:Health(),healthOwner:GetMaxHealth() f.health=full>0 and clamp(h/full,0,1) or 1
  if p.lastHealth and h-p.lastHealth>=max(4,full*.04) and h<=full+1 and now-p.born>2 then Life.Happen(ent,'heal',clamp((h-p.lastHealth)/max(1,full*.5),.2,1),{by=p.healedBy}) end
  p.lastHealth=h
 end
 if own then f.running=own:OnGround() and own:IsSprinting() and speed>120 and 1 or speed>150 and .3 or 0 elseif p.kind=='npc' then f.running=clamp((speed-90)/140,0,1)*.7 end
 local held=p.heldBy
 if held and (not IsValid(held) or p.frozen) then p.heldBy=nil held=nil end
 local onBeam=carried(p)
 if onBeam then f.gripped=B.LIMB[p.heldBody]
 elseif p.movedBy or p.heldBody then endGrip(p) end
 f.lying=ragdoll and not p.driven and not onBeam and (p.pins or 0)==0 and not inWater and speed<25
 -- (Which way up somebody lies who is dying: life_last.lua.)
 if ragdoll and (m.state=='dying' or m.state=='going' or m.faint) and not p.driven then local A=mmdhl.anatomy local st=A and A.Tracked and A.Tracked()[ent] local fz,lz if st then fz,lz=B.Lies(A,st) end f.prone,f.upper=fz~=nil and fz<-.35,lz end
 if ragdoll and not p.driven then
  -- (A ragdoll that sleeps lies where it lay.)
  local moving=root and not root:IsAsleep()
  p.moving=moving and speed>30
  if p.kind=='ragdoll' and p.moving and root then mmdhl.Landing.Travel(nil,p,v,now,root:GetPos(),not p.moving) end
  if held or moving and speed>90 then
   local h=heightOver(mid)
   f.height=h f.lifted=h>24 or v.z>60
   if not held and f.lifted and v.z<-230 then
    if not p.falling then p.falling=now Life.Happen(ent,'drop',clamp((h-30)/220,.25,1)) end
    f.threat=max(f.threat or 0,.5)
   elseif not f.lifted then p.falling=nil end
  else p.falling=nil end
 end
 -- (One who stands is taken off her feet as well.)
 if held and not ragdoll then local h=heightOver(mid)-36 f.height=h f.lifted=h>12 end
 f.held=onBeam or p.hangs or p.said and p.said.held or false
 local active=mmdhl.active
 if p.driven and active and active.RestHeld and active.RestHeld(ent) then f.held=true end
 -- Only a free character resting against the ground tries to turn onto a cheek.
 f.faceDown=f.lying and f.prone and front and front.z<-.54 and not p.posedFace and not p.posedEyes
 if p.hangs then f.lifted=f.lifted or heightOver(mid)>24 end
 if held then note(p,held,'holder',100,0,held) end
 -- People. A range of zero disables social tracking only. A threat or a
 -- physical interaction still reaches the mind, including when gaze is off.
 local range,arc,hold,idle=attention(now)
 local current=m.look
 local tracked=current and (current.kind=='player' or current.kind=='speaks') and current.ent
 local best,bestD,retained
 for _,ply in ipairs(people()) do
  if ply~=own and ply:Alive() then
   local eye=ply:EyePos() local d=eye:Distance(head)
   if d<Life.NEAR and (not best or d<bestD) then best,bestD=ply,d end
   if d>=Life.NEAR and idle and d<=range then
    -- A deliberately larger eye range does not expand the expensive near,
    -- weapon, sound or physics checks. Reuse the existing visibility cache.
    local off=math.deg(math.acos(clamp(front:Dot((eye-head)/max(d,1)),-1,1)))
    if off<=arc+(ply==tracked and 18 or 0) and sees(p,ply,head,eye,now) then
     if ply==tracked then retained=true end
     note(p,ply,'player',d,off,ply)
    end
   elseif d<Life.NEAR then
    local to=(eye-head)/max(d,1)
    local off=math.deg(math.acos(clamp(front:Dot(to),-1,1)))
    local seen=sees(p,ply,head,eye,now)
    -- Where the player looks, and what is in their hands.
    local aim=ply:GetAimVector()
    local miss=math.deg(math.acos(clamp(-aim:Dot(to),-1,1)))
    local s=p.stare or {} p.stare=s
    if seen and miss<max(4,math.deg(math.atan(9/d))) then s[ply]=(s[ply] or 0)+dt else s[ply]=nil end
    local points=seen and d<700 and miss<max(3,math.deg(math.atan(17/d))) and Life.Points(ply)
    if points=='gun' and number('guns')~=0 then
     f.threat=max(f.threat or 0,(.55+.35*(1-d/700))*(1-.35*max(0,K.Trust(m,ply)-.35))) m.by=m.by or ply
     note(p,ply,'threat',d,off,ply)
    elseif points=='camera' and now>=(p.photoAt or 0) then p.photoAt=now+math.Rand(9,16) Life.Asks(p) Life.Happen(ent,'photo',.8,{by=ply})
    elseif points~='camera' and seen and idle and d<=range and off<=arc+(ply==tracked and 18 or 0) and ply~=held then
     if ply==tracked then retained=true end
     note(p,ply,now-(p.spoke and p.spoke[ply] or -100)<2 and 'speaks' or 'player',d,off,ply,nil,s[ply])
    end
    -- Somebody walks into her; a light in her eyes.
    if d<52 and now>=(p.bumpAt or 0) and ply:GetVelocity():Dot(to)<-110 then p.bumpAt=now+1.4 Life.Asks(p) Life.Happen(ent,'bump',.6,{by=ply,dir=-to})
    elseif seen and d<420 and miss<6 and off<60 and now>=(p.lightAt or 0) and ply.FlashlightIsOn and ply:FlashlightIsOn() then p.lightAt=now+1.6 Life.Happen(ent,'dazzle',1-d/560,{by=ply}) end
    -- Somebody who begins to walk near her catches her eye.
    if seen and d<380 then
     local went=p.went or {} p.went=went
     local v=ply:GetVelocity():LengthSqr()
     if v>70*70 and not went[ply] then
      went[ply]=true K.Freshen(m,ply,.45)
      if m.look and (m.look.kind=='place' or m.look.kind=='own') then K.LookAway(m,now,math.Rand(.1,.45)) end
     elseif v<30*30 then went[ply]=nil end
    end
    if seen then
     -- Somebody new, or back after a while.
     local met=p.met or {} p.met=met
     if idle and d<420 and d<=range and off<=arc then
      if now-(met[ply] or -100)>25 and now-p.born>1.5 then Life.Happen(ent,'notice',clamp(1-d/520,.2,1),{by=ply}) end
      met[ply]=now
     elseif met[ply] and d<650 then met[ply]=max(met[ply],now-12) end
    end
   end
  end
 end
 -- A player leaving the view does not pin the old target. A threat or a
 -- deliberately requested look still takes priority over a social glance.
 if tracked and current==m.look then
  if not retained then K.LookAway(m,now,0)
  elseif current.since then current.untill=max(current.untill,current.since+hold) end
 end
 if own then f.near,f.friend,f.gazed=300,true,0
 elseif best and sees(p,best,head,best:EyePos(),now) then f.near,f.friend,f.gazed=bestD,K.Trust(m,best)>.1,p.stare and p.stare[best] or 0 K.SeenFor(m,best,now,dt*.25)
 elseif best then f.near=bestD<300 and bestD or nil end
 p.nearest,p.near=best and bestD or nil,best
 -- Others like her, and what else there is to see.
 if m.distress<.6 then
  for other,q in pairs(cast) do
   if q~=p and q.rest~='lifeless' then
    local at=q.head
    if at then
     local d=at:Distance(head)
     if d<(q.dancing and 700 or 420) then
      local to=(at-head)/max(d,1) local off=math.deg(math.acos(clamp(front:Dot(to),-1,1)))
      if off<110 and meets(p,q,head,at,now) then note(p,q,q.dancing and 'dance' or q.m.pain>.4 and 'hurt' or 'friend',d,off,other) end
     end
    end
   end
   if #p.list>=8 then break end
  end
  for i=#things,1,-1 do
   local t=things[i]
   if now>=t.till or t.ent~=nil and not IsValid(t.ent) then table.remove(things,i)
   elseif t.ent~=ent and #p.list<10 then
    local at=t.ent and t.ent:WorldSpaceCenter() or t.pos local d=at:Distance(head)
    if d<620 then
     local off=math.deg(math.acos(clamp(front:Dot((at-head)/max(d,1)),-1,1)))
     if off<120 and sees(p,t,head,at,now) then note(p,t.ent or t,t.kind,d,off,t.ent,not t.ent and at or nil) end
    end
   end
  end
 end
 if p.kind=='npc' and ent.GetEnemy then
  local enemy=ent:GetEnemy()
  if IsValid(enemy) and ent.GetNPCState and ent:GetNPCState()==NPC_STATE_COMBAT then
   local eye=enemy:EyePos()
   note(p,enemy,'threat',eye:Distance(head),0,enemy)
   f.feel=f.feel or {} f.feel.anger=max(f.feel.anger or 0,.2+.3*m.tough) f.feel.effort=max(f.feel.effort or 0,.34) f.threat=max(f.threat or 0,.22)
   m.anger=max(m.anger,.2+.3*m.tough)
  end
 end
 f.sleeps=p.kind=='ragdoll' and p.rest~='lifeless' and not p.frozen
 f.bed=p.rest=='asleep' f.who=best
 f.scale=number('lasting')/100 f.hostile=p.hostile
 f.composure=p.hostile and number('composure')/100 or nil
 local burden=Life.burdens and Life.burdens[ent]
 if burden and burden.by then f.pressure=min(1,(burden.mass or 0)/130) end
 if m.state=='out' and m.faint then
  f.blocked=f.blocked or p.still or (p.pins or 0)>0 or speed>70 or Life.Blocked and Life.Blocked(ent)
  if not f.blocked and root and not f.under then
   local at=root:GetPos()
   local t=util.TraceLine({start=at,endpos=at-Vector(0,0,32),filter=ent,mask=MASK_SOLID})
   f.blocked=not t.Hit and not root:IsAsleep()
  end
  -- Quiet placement can have no collision callback or nearby witness.
  -- Check a clear result again at the recovery decision. Established
  -- obstructions keep their ordinary maintenance interval.
  if ragdoll and now>=(m.outTill or 0) and not (f.blocked or f.held or f.lifted or f.under or m.water) then
   local current=Life.Burden(ent,true)
   if current then
    f.blocked=current.blocked or next(current.pinned)~=nil
    f.pressure=min(1,current.mass/130)
   end
  end
 end
 if ragdoll then Life.water.Facts(p,now)
 elseif m.swim or m.water then
  f.supported=ent.OnGround and ent:OnGround() and not f.held
  f.linked=p.kind=='npc'
 end
 return f
end
-- A place some way off to look at: side and up in degrees from the way she faces.
local function placeFor(p)
 return function(m,side,up)
  local a=p.front:Angle()
  if not p.ent:IsRagdoll() then a.p=0 end
  return p.head+Angle(clamp(a.p>180 and a.p-360 or a.p,-60,60)-up,a.y+side,0):Forward()*600
 end
end
-- Two who stand together and have nothing to do look at each other now and then, the first time some seconds after they came to
-- stand together. Side by side and facing the same way is how people put two: so a friend may be up to Life.BESIDE degrees off her
-- front. There her head is at its limit and her eyes are in their corners (the natives turn a head no further for it), so it is a
-- short glance.
Life.BESIDE=105
local function offFront(q,at)
 if not (q.head and q.front) then return 0 end
 local to=at-q.head
 return math.deg(math.acos(clamp(q.front:Dot(to/max(to:Length(),1)),-1,1)))
end
local function pair(p,now)
 if Life.Pairs.of[p.ent] then return end
 local m,mates,with=p.m,p.mates,nil
 for _,c in ipairs(p.list) do
  if c.kind=='friend' and c.d<210 and c.off<=Life.BESIDE then
   if not mates then mates=setmetatable({},{__mode='k'}) p.mates=mates end
   -- (Somebody new beside her: soon.)
   if mates[c.ent]==nil then mates[c.ent]=false p.pairAt=min(p.pairAt or math.huge,max(now,p.born+2.5)+K.Span(m,2.6,.35)) end
   if not with or mates[with.ent] and not mates[c.ent] then with=c end
  end
 end
 if now<(p.pairAt or 0) or m.state~='awake' or m.distress>.2 or m.look and m.look.untill>now or #m.queue>0 then return end
 local new=with~=nil and not mates[with.ent]
 p.pairAt=now+(new and K.Span(m,2.5,.4) or K.Span(m,24*(1.5-m.lively*.8),.5))
 local q=with and cast[with.ent]
 if not (q and q.m.state=='awake' and q.m.distress<.25 and not q.dancing and (new or now>=(q.pairAt or 0)-8)) then return end
 mates[with.ent]=true p.pairAt=now+K.Span(m,24*(1.5-m.lively*.8),.5)
 local look=K.LookAt(m,now,K.Span(m,with.off>80 and 1.4 or 2.4),{ent=q.ent,kind='friend',interest=.68,key=q})
 -- (And no small act of her own takes the glance away again in the same moment.)
 m.nextIdle=max(m.nextIdle,look.untill+.3)
 m.joyUp=min(1,m.joyUp+.12+.22*m.warm)
 local t=now+math.Rand(.45,1)
 if m.warm>.4 then K.Do(m,t+math.Rand(.3,.7),{ev=math.random()<.6 and 'nod' or 'tilt',s=.4,v=math.random()<.45 and 'hum' or nil,vs=.25,own=true,tag='idle'}) end
 -- She looks back, unless the other stands behind her. (If something comes between, she thinks of it herself a little later.)
 local off=offFront(q,p.head) if off>Life.BESIDE then return end
 -- A hand may already be moving. Let its brief downward glance finish
 -- before looking back, including when both would land on the same tick.
 for _,act in ipairs(q.m.queue) do
  if act.tag=='idle' and act.look and act.look.kind=='place' then
   t=max(t,act.at+(act.seconds or 1.5))
  end
 end
 local reply={ent=p.ent,kind='friend',interest=.68,key=p}
 if not K.Do(q.m,t,{look=reply,seconds=K.Span(q.m,off>80 and 1.3 or 2),mate=p.ent,tag='idle'}) then return end
 if not q.mates then q.mates=setmetatable({},{__mode='k'}) end
 q.mates[p.ent]=q.mates[p.ent] or false q.pairAt=now+4
 q.m.joyUp=min(1,q.m.joyUp+.12+.22*q.m.warm)
 if q.m.warm>.4 then K.Do(q.m,t+math.Rand(.7,1.3),{ev=math.random()<.5 and 'nod' or 'tilt',s=.4,v=math.random()<.4 and 'yes' or nil,vs=.25,own=true,tag='idle',answer=reply}) end
end
local function busy(p)
 local m=p.m
 return m.distress>.08 or p.heldBy or p.moving or p.facts.under or p.b.on and not p.b.stands or m.effort>.3
end
-- Those who stand by somebody who is dying keep an eye on her, and nobody hums there.
function Life.StandBy(p,now)
 if not p.head then return end
 for _,q in pairs(cast) do local m=q.m
  if q~=p and m.state=='awake' and not m.hostile and q.head and not q.dancing and not q.still and q.rest~='lifeless' and q.head:Distance(p.head)<350 and clear(q.head,p.head) then
   m.sad=max(m.sad,.25+.25*m.warm) m.joyUp=0 m.nextIdle=max(m.nextIdle,now+3.5)
   if m.pain<.4 then K.LookAt(m,now,K.Span(m,2.8),{ent=p.ent,kind='hurt',interest=.9,key=p.ent}) end
  end
 end
end
-- One character's turn. Returns true when her mind was worked out (that costs; showing an act that is due does not).
local function serve(p,now)
 local ent,m=p.ent,p.m
 if not IsValid(ent) then leave(ent) Life.CheckCast() return false end
 if p.restoreCarrier and now>=(p.restoreAt or 0) then
  p.restoreAt=now+.5
  if R.Hold(p,'restore') then p.restoreCarrier=nil end
 end
 if p.b.deferred or p.b.releasing then B.Expire(p.b,now,m) end
 if p.resumeCarrier and m.state=='awake' and not (m.water or p.still or Life.Blocked and Life.Blocked(ent)) then R.Resume(p) end
 if ent:IsPlayer() and not ent:Alive() then p.nextAt=now+.5 return false end
 local worked=false
 if p.rest=='lifeless' then p.nextAt=now+3 Life.water.Passive(p,now,headOf) publish(p,now) return false end
 -- Resolve tool ownership before sampling water or starting a pose.
 -- Partially fixed actors keep an airway clock. A fully frozen picture
 -- preserves its previous exposure without accruing a debt on release.
 if p.still or m.state=='dead' and m.plan and m.plan.stage=='nerves' or
    now>=p.nextStep and m.state~='dead' and not (m.passive and not m.plan) then tools(p,now) end
 if p.still then
  if m.plan then
   if m.state=='dead' then L.Nerves(m,now,true)
   elseif m.state=='dying' or m.state=='going' then L.Step(m,now) end
  end
  local every=Life.water.Posed(p,now,headOf)
  K.Drop(m) m.puff=nil
  if Life.water.Fatal(p) then p.nextAt,p.nextStep=0,0 return true end
  if m.state=='dead' and p.kind=='ragdoll' and p.rest~='dead' then p.rest='dead' store(p) end
  if p.b.on then B.Rest(p.b) end
  Life.strain.Update(p,now)
  publish(p,now) p.nextAt=now+every return p.jointRead~=nil
 end
 if p.waterPicture then Life.water.Resume(p,now) end
 if m.state=='dead' or m.passive and not m.plan then
  -- (Nothing is worked out for her any more: only when a nerve is due, and what was done to her.)
  if m.state=='dead' and p.rest~='dead' and ent:IsRagdoll() then p.rest='dead' store(p) end
  if p.was~=m.state then p.was=m.state p.neckOn,p.lifts=nil,nil if p.b.head then p.b.head[4]=0 end end
  if m.plan and m.plan.next and now>=m.plan.next then local A=mmdhl.anatomy local st=A and A.Tracked and A.Tracked()[p.ent] if st then local _,lz=B.Lies(A,st) m.upper=lz end end
  local due=L.Nerves(m,now,carried(p) or number('twitch')<=0)
  while true do local act=K.Due(m,now) if not act then break end show(p,act,now) end
  local act=K.NextAct(m)
  local root=not p.driven and rootOf(p) local moves=root and not root:IsAsleep()
  p.nextAt=min(act or math.huge,due or math.huge,moves and now+.6 or now+5)
  Life.water.Passive(p,now,headOf)
  publish(p,now)
  return false
 end
 if now>=p.nextStep then
  worked=true
  local dt=min(now-(p.stepAt or now),1) p.stepAt=now
  local f=gather(p,now,dt)
  local faint=m.faint
  Life.strain.Update(p,now)
  K.Step(m,now,f)
  if Life.water.Fatal(p) then p.nextAt,p.nextStep=0,0 return true end
  if faint and not m.faint and m.state~='dead' or p.carrierHold and m.state=='awake' and not m.water then
   if m.state=='awake' then R.Resume(p) end
   store(p)
  end
  local ongoing,loud,move,audible if not p.dancing then ongoing,loud,move,audible=K.Ongoing(m,now) end
  if ongoing then
   if Life.Trace and not audible then
    Life.Trace(p.ent,'voice',ongoing,'reaction_rate','rate',K.VoiceRate('reaction'),'untilAt',m.soundAgain or 0)
   end
   local pulls=move and ongoing=='strain'
   show(p,{ev=pulls and 'effort' or nil,s=pulls and clamp(.35+.6*m.strain-.4*m.tired,.2,1) or .7,
    v=audible and ongoing or nil,ongoing=true,vs=(.3+.5*m.distress)*loud,
    pose=pulls and 'pull' or move and ongoing=='shiver' and not p.heldBy and 'hug' or nil},now)
  end
  if not p.dancing and not p.posedFace then
   pair(p,now)
   local c=p.ctx
   c.near,c.hands,c.stands,c.lies=f.near,not p.posed and (p.grips or 0)==0,not ent:IsRagdoll() and (f.speed or 0)<15,f.lying and f.near and f.near<450 and not p.b.on and number('organic')~=0
   if not c.place then c.place=placeFor(p) end
   K.Idle(m,now,c,number('lively')/100*(p.nearest and 1 or .3))
  end
  -- (Whom somebody looks at who is dying, her last moments say.)
  if m.state=='awake' then if not p.dancing then K.ChooseLook(m,now,p.list) end
  elseif m.state=='under' then if not (m.look and now<m.look.untill) and p.head then K.LookAt(m,now,1.4,{pos=p.head+Vector(math.Rand(-20,20),math.Rand(-20,20),90),kind='place',interest=.7,key='surface'}) end
  elseif m.look and m.state~='dying' and not m.faint then K.LookAway(m,now,0) end
  -- She has gone under, or fallen asleep: what her muscles wanted ends with her will.
   if p.was~=m.state then
    p.was=m.state
    if m.state=='out' or m.state=='asleep' then
     if not p.b.releasing then B.Let(p.b,now,nil,.35) end
     p.neckOn=nil if p.b.head then p.b.head[4]=0 end
    end
   end
  if (m.state=='dying' or m.state=='going') and p.b.on and Life.Crowded(p) then B.Let(p.b,now,nil,.3) if p.b.head then p.b.head[4]=0 end end
  if m.state=='dying' and not p.driven and now>=(p.watchedAt or 0) then p.watchedAt=now+K.Span(m,5) Life.StandBy(p,now) end
  Life.Water(p,now) Life.Carry(p,now) Life.Under(p,now) Life.Neck(p,now) Life.Face(p,now)
  if p.kind=='ragdoll' and number('reflex')~=0 then Life.RestingReflex(p,now)
  elseif p.reflexAt then p.reflexAt=nil end
  local far=not p.nearest and not (p.heldBy or p.moving or Life.swimmers[p])
  p.nextStep=now+(far and Life.WAIT or busy(p) and Life.BUSY or Life.EASY)*math.Rand(.9,1.1)
  if m.water or p.wetSince or (m.lungs and m.lungs.covered) then p.nextStep=min(p.nextStep,now+.12) end
  Life.strain.Finish(p,now)
 end
 while true do local act=K.Due(m,now) if not act then break end show(p,act,now) end
 publish(p,now)
 local act=K.NextAct(m)
 p.nextAt=act and min(act,p.nextStep) or p.nextStep
 return worked
end
-- Whoever is due, the longest waiting first when they are more than one turn can take: in a crowd everybody has a turn.
-- And no turn takes longer than Life.SLICE seconds: the rest have theirs in the next one, a twentieth of a second later.
Life.SLICE=.001
local due={}
local function longer(a,b) return a.nextAt<b.nextAt end
-- Whether somebody stands on one of them (life_burden.lua has the answer; here the question is kept going): who a player stands
-- on, and whoever had something on her a moment ago.
local bearingAt=0
-- (The game lets everybody walk through a corpse: whose foot is at her body treads on her all the same.)
Life.TREADS=11
local function treads(ply,now)
 local foot=ply:GetPos()
 for ent,p in pairs(cast) do
  if p.kind=='corpse' and (p.m.state=='dead' or p.m.state=='dying' or p.m.state=='going') and now>=(p.treadAt or 0) and ent:GetPos():DistToSqr(foot)<70*70 then
   local body,bestD=nil,Life.TREADS*Life.TREADS
   for i=0,17 do local ph=ent:GetPhysicsObjectNum(i) if IsValid(ph) then local at=ph:GetPos() local x,y=at.x-foot.x,at.y-foot.y local d=x*x+y*y if d<bestD and at.z-foot.z<18 and at.z-foot.z>-6 then body,bestD=i,d end end end
   -- (Each time a foot comes there or moves there, not for as long as somebody stands and looks.)
   local stands=body~=nil and p.trod==body and ply:GetVelocity():LengthSqr()<30*30
   p.trod=body
   if body and not stands then p.treadAt=now+1.7 Life.Happen(ent,'press',.55,{by=ply,bone=bones(p)[body],part=B.PART[body]}) end
  end
 end
end
Life.LAID=600
local function wake(ent) for i=0,ent:GetPhysicsObjectCount()-1 do local ph=ent:GetPhysicsObjectNum(i) if IsValid(ph) and ph:IsMotionEnabled() then ph:Wake() end end end
local movers={} Life.movers=movers
local function capacity()
 L.Limits(movers,number('moving_budget'),number('passive_budget'),number('nerve_budget'))
 Life.BODIES,Life.NERVES=movers.limit,movers.nerves
end
local function inSight(p,ply,eye,now)
 -- Use the existing line-of-sight cache and the engine's visibility set. Do not add a
 -- trace per body every time the crowd is ranked. A second viewer can see around a wall.
 if not ply or not eye then return nil end
 local v=p.vis[ply]
 local known=v and now<v.till
 if known and v.ok then return true end
 if not known then
  if (movers.moving or 0)<(movers.nerves or L.DEADS) and (movers.pressure or 0)<=.5 then return nil end
  if not ply.TestPVS or ply:TestPVS(p.ent) then return true end
 end
 local at
 for _,other in ipairs(player.GetHumans()) do
  if other~=ply then
   at=at or p.ent:GetPos()
   if other:EyePos():DistToSqr(at)<Life.SEES*Life.SEES then
    local seen=p.vis[other]
    if seen and now<seen.till then
     if seen.ok then return true end
    elseif not other.TestPVS or other:TestPVS(p.ent) then return true end
   end
  end
 end
 return false
end
local function bearing(now)
 if now<bearingAt then return end bearingAt=now+.1
 Life.Pairs.Tick(now)
 -- Who of the dying and the dead may move now.
 local n=0
 for ent,p in pairs(cast) do
  if p.b.deferred or p.b.releasing then B.Expire(p.b,now,p.m) end
  local state=p.m.state
  if not IsValid(ent) then leave(ent) Life.CheckCast()
  elseif p.b.on and (state=='dying' or state=='going' or state=='dead') then
   n=n+1 local x=movers[n] if not x then x={} movers[n]=x end
   local eye,far,ply=watcher(p,ent:GetPos())
   x.who,x.far,x.dead,x.id=p,eye and far or math.huge,state~='dying',ent:EntIndex()
   x.direct=now<(p.directUntil or 0)
   x.visible=eye and inSight(p,ply,eye,now)
   if not eye then x.visible=false end
  elseif p.over or p.place then p.over,p.place=nil,nil end
 end
 if n>0 then capacity() end
 -- A smaller live cap may leave several direct reactions competing for
 -- one place. Sample the current aim only when places actually disappear.
 local trim=n>1 and ((movers.moving or 0)>movers.limit or (movers.dead or 0)>movers.passive)
 L.Rank(movers,n,trim and Life.MotionTargets(movers,true))
 for i=1,n do
  local x=movers[i] local p=x.who
  if x.ready then wake(p.ent)
  elseif p.over and p.place==0 and now>=(p.waitingTill or 0) then
   B.Rest(p.b) p.neckOn=nil
   if Life.Trace then Life.Trace(p.ent,'motion','slot','expired','distance2',x.far,'visible',x.visible==true) end
  end
 end
 for _,ply in ipairs(people()) do
  local on=ply:GetGroundEntity()
  if IsValid(on) and cast[on] and on:IsRagdoll() then Life.Burden(on) elseif ply:Alive() and ply:OnGround() then treads(ply,now) end
 end
 -- (Whoever stands there moves; a thing that has lain there for some seconds is asked for once a second.)
 for ent,load in pairs(Life.burdens) do
  local p=cast[ent]
  if load.by~=nil and p and (load.player or now-(load.since or now)<3 or now>=(load.again or 0)) then
   -- (The dead of a heap that has come to rest: every five.)
   local root=p.m.state=='dead' and rootOf(p) load.again=now+(root and root:IsAsleep() and 5 or 1) Life.Burden(ent)
  end
 end
 -- Who has been struck by something it may lie on now; and, near a player, once in a while everybody: a crate laid down softly tells nobody.
 for ent,p in pairs(cast) do
  -- Retained NPC bodies keep the driven flag while Source alone moves
  -- them. This also applies while the active controller is switched off.
  local active=mmdhl.active
  local loose=(p.driven or p.kind=='body') and active and active.LooseLife and active.LooseLife(ent)
  if not loose and (p.driven or p.kind~='ragdoll' and p.kind~='corpse') then p.leans=nil
  elseif p.leans and p.leans>now then Life.Burden(ent)
  elseif now>=(p.loadAt or 0) then
   p.leans=nil p.loadAt=now+1.1+.05*(p.m.seed%9)
   local load=Life.burdens[ent]
   if not (load and load.by) then
    local near=(p.nearest or 1e9)<Life.LAID
    -- Passive bodies skip gather, so their last viewer may be absent or
    -- stale. Only an awake physical carrier needs a new proximity check.
    if p.m.state=='dead' or p.m.passive and not p.m.plan then
     local root=rootOf(p)
     if root and not root:IsAsleep() then
      local eye,distance2=watcher(p,root:GetPos())
      near=eye and distance2<Life.LAID^2
     else
      near=false
      if p.m.state=='dead' then p.loadAt=now+5 end
     end
    end
    if near then Life.Burden(ent) end
   end
  end
 end
end
local function turn()
 local now,n,left=CurTime(),0,Life.STEPS
 count(now) bearing(now)
 for _,p in pairs(cast) do if now>=p.nextAt then n=n+1 due[n]=p end end
 for i=#due,n+1,-1 do due[i]=nil end
 if n>2 then table.sort(due,longer) end
 local began=SysTime() local late=false
 for i=1,n do
  local p=due[i]
  local ok,worked=pcall(serve,p,now)
  if not ok then
   -- A mind that fails is left alone for a while, and laid down for good when it fails again and again: a few messages, not
   -- one a turn.
   ErrorNoHalt('[Model Hotloader life] '..tostring(worked)..'\n')
   -- (Three within a few minutes: one now and then is forgotten.)
   if now-(p.failedAt or -999)>120 then p.failed=0 end p.failedAt=now
   p.failed=(p.failed or 0)+1 p.nextAt=now+5*p.failed
   if p.failed>=3 then p.rest='lifeless' undress(p.ent,p) end
  elseif worked then
   left=left-1 late=SysTime()-began>Life.SLICE
   if left<=0 or late then break end
  end
 end
 if late or (movers.pressure or 0)>0 then L.Pressure(movers,late) end
 flush()
end

-- What other files of the add-on, and other lanes, say (docs: life_server.lua.md) ----------------------------------------------
local function person(ent) return ent~=nil and (cast[ent] or away[ent]) or nil end
Life.Person=person
-- Something happened to her: kind is one of life_model.lua's K.HAPPEN. ent=nil with 'bang': a noise at o.pos for all near.
function Life.Happen(ent,kind,s,o)
 if ent==nil then if kind=='bang' and o and isvector(o.pos) then Life.Bang(o.pos,s,o.by) return true end return false end
 s=tonumber(s)
 local p=person(ent) if not p or p.rest=='lifeless' then return false end
 local now=CurTime()
 if p.m.manualSleep and not (K.TOUCHES[kind] or kind=='pump' or kind=='death' or kind=='faint') then return false end
 if kind=='death' then local npc=R.NPC(p) if npc and npc:Health()>0 or p.kind=='body' and not npc then return false end end
 if kind=='faint' and (p.kind=='npc' or p.kind=='body' or p.kind=='ragdoll') then
  return R.Change(p,'faint',now)
 end
 -- A sleeping body is no longer polled for tools. Check it on the next real contact.
 if K.TOUCHES[kind] and (p.m.state=='dead' or p.m.passive) and IsValid(p.ent) then tools(p,now) end
 if p.still and kind~='death' then
  if Life.Trace then Life.Trace(ent,'motion',kind,'posed','frozen',p.frozen==true) end
  return false
 end
 if p.dancing and kind~='hit' then return false end
 if K.Absent(p.m) then
  -- Manipulation is not an impact. Keep receiving independent shots and real falls after release.
  if kind=='lift' or kind=='release' or kind=='drop' then return false end
  if (kind=='land' or kind=='press') and IsValid(p.movedBy) and (not o or not IsValid(o.by) or o.by==p.movedBy) then return false end
 end
 if p.m.state=='dead' or p.m.state=='going' and kind~='death' then
  if not K.TOUCHES[kind] then return false end
  p.touchedAt=now
  if number('reactions')<=0 then
   if Life.Trace then Life.Trace(ent,'motion',kind,'disabled','reactions',0) end
   return false
  end
 end
 if p.b.twitch and p.b.twitch.rest and (K.TOUCHES[kind] or kind=='lift') then
  -- A physical event interrupts an idle contraction. Keep the head target.
  for i=#p.b.layers,1,-1 do if p.b.layers[i]==p.b.twitch then table.remove(p.b.layers,i) break end end
  p.b.twitch=nil
 end
 local fainted=p.m.faint
 local act=K.Happen(p.m,now,kind,s,o)
 if not fainted and p.m.faint then
  R.Hold(p,'faint')
  store(p)
 end
 if act and p.m.plan and p.m.plan.motion and ((kind=='land' and (s or 0)>.1) or kind=='hit' and now-p.m.plan.at>.12) then
  K.Drop(p.m,'balance') B.Let(p.b,now,'stumble',.14) B.Let(p.b,now,'tone',.14) p.m.plan.motion=nil
 end
 if act and K.Absent(p.m) and K.TOUCHES[kind] then
  local part=o and o.part or act.bone and Life.PartOf(bones(p),act.bone) or nil
  if kind=='hit' and not act.pose and B.JERK[part] then act.pose='jerk' act.part=part end
  local wet=p.facts.under or p.facts.mouth
  if p.m.state=='dead' or p.m.passive then
   -- Water may have changed since the final ordinary update.
   local ph=IsValid(p.ent) and p.ent:GetPhysicsObjectNum(3)
   if IsValid(ph) then
    local eye,front,upward=headOf(p)
    wet=Life.water.Airway(p,eye,front,upward)
   end
  end
  -- A real fall already moves the body. One small yielding motion of the struck joints
  -- can follow it, never a cascade of rebounds from the same fall or a fresh recoil.
  if kind=='land' and part and (s or 0)>.16 and now>=(p.yieldAt or 0) and
     now-(p.m.last.hit or -10)>1 and not carried(p) then
   act.pose,act.k,act.part='jerk',(.16+.22*s)*(.4+.6*L.Reflex(p.m,now)),part
   p.yieldAt=now+1.2
  end
  -- Send the release with the first contact. A separate later limp cue would
  -- erase the fresh hand reflex, especially on a limb hit with no displaced air.
  if p.m.passive then
   for _,pending in ipairs(p.m.queue) do
    if pending.tag=='passive' then act.hands=pending.hands K.Drop(p.m,'passive') break end
   end
  end
  local stage,left=Life.Struck(p.m,act,kind,part,now,wet)
  if Life.Trace then Life.Trace(p.ent,'motion',kind,'received','stage',stage,'part',part,'request',s,
   'event',act.s,'response',act.response,'motor',act.k,'air',act.air or 0,'reserve',left,'wet',wet==true) end
  if stage>=3 then Life.Told('MMDHLLifeBlow',p.ent,stage,kind,part,act.s,act.dir,act.air or 0,left) end
 elseif act and K.TOUCHES[kind] and p.ent:IsRagdoll() then
  local part=o and o.part or act.bone and Life.PartOf(bones(p),act.bone)
  if part=='chest' or part=='belly' or kind=='press' and not part then
   D.Cover(p.m,now,p.facts.mouth)
   local air=K.Pressed(p.m,now,kind,part,act.s or .5,o and o.contact)
   if air>0 then
    act.air=air
    if p.m.lungs.covered then act.bubbles='mouth' end
   end
  end
 end
 if act then
  if (kind=='release' or kind=='drop') and o then act.except=o.releasedChain end
  show(p,act,now)
 end
 -- (How it goes from here is decided by what is known of the hit, not by how loudly it is told.)
 if kind=='death' then dying(p,now) end
 p.nextAt,p.nextStep=0,min(p.nextStep,now+.05)
 local strong=(kind=='hit' and (s or 0)>.25 and 'pain') or (kind=='drop' and 'fear') or ((kind=='startle' or kind=='miss') and 'startle') or ((kind=='release' or kind=='sigh') and 'relief') or
  (kind=='greet' and 'joy') or ((kind=='faint' or kind=='wake' or kind=='death') and kind) or nil
 -- A post-consciousness hit is a physical response. Notify listeners through LifeBlow
 -- above without also announcing a new emotion or authorizing a second pain voice.
 if strong=='pain' and (K.Absent(p.m) or p.m.manualSleep) then strong=nil end
 if strong and now>=(p.toldAt or 0) then
  p.toldAt=now+1
  local previous=p.notifyingHit
  if strong=='pain' and o and istable(o.injury) then p.notifyingHit=o.injury end
  Life.Told('MMDHLLifeFeeling',p.ent,strong,s or .5)
  p.notifyingHit=previous
 end
 return true
end
-- 1 living, 2 down: struck deadly, still herself, 3 out: only breath and nerves, 4 dead; nil: nobody the layer has, or a picture of somebody.
function Life.Stage(ent)
 local p=person(ent) if not p or p.rest=='lifeless' then return nil end
 local stage=L.Stage(p.m) return (stage>1 or not p.still) and stage or nil
end
-- Silent interactions still reset the cleanup timer, even when only a limb moved and the root sleeps.
function Life.Touched(ent,faceChanged)
 local p=person(ent) if not p then return end
 local now=CurTime()
 p.touchedAt=now
 if faceChanged and p.ent==ent and IsValid(ent) then
  -- Capture and Resume are complete transactions. Read the restored base once,
  -- including on a sleeping body. Do not clear a genuine, pre-existing pose.
  p.toolsAt=0 tools(p,now)
  publish(p,now)
  p.nextAt,p.nextStep=0,0
  if Life.Trace then Life.Trace(ent,'face','tool',ent.MMDHLBeforeFace and 'capture' or 'resume','manual',p.posedFace==true) end
 end
end
function Life.Held(ent)
 local p=person(ent) return p~=nil and IsValid(p.movedBy)
end
-- How long nothing has moved or touched her, seconds: 0 while she lives or her nerves still twitch, nil for whom the layer does not
-- have. (For whoever takes bodies away after a while.)
function Life.Still(ent)
 local p=person(ent) if not p or not isentity(ent) then return nil end
 local plan=p.m.plan
 if p.rest=='lifeless' then return CurTime()-p.born end
 if p.m.state~='dead' or plan and plan.stage~='still' or IsValid(p.movedBy) then return 0 end
 -- (Dragged, or rolling down a slope: something moves her.)
 local root=isentity(p.ent) and IsValid(p.ent) and p.ent:GetPhysicsObject() if IsValid(root) and not root:IsAsleep() then p.touchedAt=CurTime() return 0 end
 return max(0,CurTime()-max(plan and plan.stillAt or p.m.stateAt,p.touchedAt or 0))
end
local FEELS={pain=true,fear=true,strain=true,tired=true,effort=true,cold=true,calm=true,anger=true}
function Life.Feel(ent,by,...)
 local p=person(ent) if not p or by==nil then return false end
 local n=select('#',...)
 if n==0 then p.feel[by]=nil return true end
 local said=p.feel[by] if not said then said={} p.feel[by]=said end
 local a={...}
 for i=1,n-1,2 do if FEELS[a[i]] then said[a[i]]=clamp(tonumber(a[i+1]) or 0,0,1) end end
 return true
end
function Life.Body(ent,by,kind,held)
 local p=person(ent) if not p then return false end
 p.said=(kind~=nil or held~=nil) and {by=by,kind=K.KIND[kind or ''] and kind or nil,held=held==true} or nil
 p.nextAt=0
 return true
end
function Life.Look(ent,by,target,interest,seconds)
 local p=person(ent) if not p then return false end
 if target and (p.m.manualSleep or p.m.passive or p.m.terminal or p.m.state=='out') then return false end
 local now,m=CurTime(),p.m
 if target==nil then if m.look and m.look.said==by then K.LookAway(m,now,0) p.nextAt=0 end return true end
 local l={kind='said',interest=clamp(tonumber(interest) or .7,-1,1),said=by}
 if isvector(target) then l.pos=target l.key='said' elseif istable(target) and target.bone then l.bone=clamp(floor(target.bone),0,63) l.key='own' elseif isentity(target) and IsValid(target) then l.ent=target l.key=target else return false end
 K.LookAt(m,now,clamp(tonumber(seconds) or 2,.1,10),l)
 p.nextAt=0
 return true
end
function Life.LooksAt(ent)
 local p=person(ent) local l=p and p.m.look
 if not l or CurTime()>=l.untill then return nil end
 return l.ent or l.pos or l.bone and {bone=l.bone},l.interest
end
function Life.Say(ent,moment,s,own)
 local p=person(ent) if not p or not Life.MOMENT_AT[moment or ''] or p.rest=='lifeless' then return false end
 -- (Asked once, in show: for a quiet sound the asking counts as having spoken.)
 local now=CurTime()
 return show(p,{v=moment,vs=s or .5,own=own},now)==true
end
function Life.Hands(ent,by,left,right)
 local p=person(ent) if not p then return false end
 if left~=false and not Life.HAND_AT[left or 'auto'] or right~=false and not Life.HAND_AT[right or 'auto'] then return false end
 -- (false: that hand is somebody else's, such as the active ragdoll's; the layer leaves it alone.)
 show(p,{hands={left==false and 'leave' or left or 'auto',right==false and 'leave' or right or 'auto'}},CurTime())
 return true
end
local read={}
function Life.Mind(ent)
 local p=person(ent) if not p then return nil end
 local m=p.m
 for _,k in ipairs({'pain','fear','strain','tired','effort','joy','curious','sad','anger','calm','cold','awake','state','timid','lively','tempo','warm','tough','by','distress','drowsy',
  'discomfort','ache','vigour','hitBone','manualSleep','manualPassive','terminal','outTill'}) do read[k]=m[k] end
 return read
end

-- Muscles of a plain ragdoll ----------------------------------------------------------------------------------------------
-- The joints' driver asks every tick (anatomy.lua): the wish of her muscles, or nil when nothing pulls and she may rest.
local function strong(p)
 local active=mmdhl.active
 local loose=p.driven and active and active.LooseLife and active.LooseLife(p.ent)
 if number('muscles')==0 or p.driven and not loose or p.still or p.kind~='ragdoll' and p.kind~='corpse' and not loose or p.rest=='lifeless' then return 0 end
 -- (The Dynamic Active Ragdoll has her, also while she lies as the game's own ragdoll: then its muscles move her, not these.)
 if not loose and active and active.Has and active.Has(p.ent) then return 0 end
 local m=p.m
 -- (Who has no will any more has nerves: Life.Pose lets only theirs through.)
 if m.state=='dead' then return number('reactions')~=0 and .95 or p.m.plan and p.m.plan.stage~='still' and .95 or 0 end
 if m.state=='going' then return .95 end
 if m.state=='out' or m.state=='asleep' then return .85 end
 return min(1,(m.state=='dying' and .45+.4*m.awake or (.35+.65*m.vigour)*(1-.45*m.tired))*min(1.25,number('feeling')/100))
end
-- How many ragdolls move by their own muscles now, with nothing but their own idea behind it: Life.NECKS at most. (Only whom the
-- joints have: one that somebody brings to life is asked no more. And one whose wish stands until her body sleeps as well, which
-- takes some three seconds; who is awake longer than Life.SETTLES is kept awake by something else, afloat or on a lift.)
Life.SETTLES=5
local function stirring()
 local A,n,now=mmdhl.anatomy,0,CurTime() local joints=A and A.Tracked and A.Tracked() or K.NOTHING
 for _,q in pairs(cast) do
  if q.b.on and q.m.state~='dead' and not q.heldBy and not q.hangs and joints[q.ent] then local root=rootOf(q) if not q.b.stands or now-(q.b.changedAt or 0)<Life.SETTLES and root and not root:IsAsleep() then n=n+1 end end
 end
 return n
end
-- Optional EEER-style idle contractions are independent of the post-injury pulse train.
-- Use the same turn and the existing idle movement budget. A held or sleeping character
-- never accumulates missed contractions to play on release.
function Life.RestingReflex(p,now)
 local m,f=p.m,p.facts
 if p.driven or m.state~='awake' or p.still or not f.lying or f.held or
    not f.near or f.near>450 or m.distress>.2 or (p.pins or 0)>0 then p.reflexAt=nil return end
 if not p.reflexAt then p.reflexAt=now+K.Rand(m,4,9) return end
 if now<p.reflexAt then return end
 p.reflexAt=now+K.Rand(m,7,16)
 if #p.b.layers>0 or not p.b.on and stirring()>=Life.NECKS or number('muscles')==0 then return end
 local chain=K.Rand(m)<.5 and 'fore' or 'calf'
 local left=K.Rand(m)<.5
 -- This is a slow, held contraction. The shorter post-injury pulses have a separate clock.
 local deg=K.Rand(m,6,15)
 Life.Pose(p,{pose='nerve',rest=true,pair=K.Rand(m)<.28,chain=chain,left=left,deg=deg,
  rise=K.Rand(m,.7,1.1),hold=K.Rand(m,1.8,2.4),fall=K.Rand(m,2.5,3)},now)
end
local OWN_IDEA={knee=true,lay=true,settle=true,hug=true}
-- What needs no will; and how many of the dead may move by it at a time (a fight leaves three or four at once, and one looks at all).
local NERVES={releasepose=true,roll=true,nerve=true,stiff=true,fence=true,shocked=true,sinks=true,stretch=true,jerk=true,pressed=true,slack=true,cough=true,pumped=true}
Life.NERVES=L.DEADS
-- Movements on purpose are led (life_body.lua, lead): how much harder the muscles pull for each degree. The quiet ones of somebody at
-- ease gently: without it a knee that should be drawn up went half a unit.
local LED={comes_up=7,gather=L.LED,heave=L.LED,press_up=7,paddle=L.LED,surface=L.LED,wipe=L.LED,cough=L.LED,cough_front=7,knee=3,lay=3,hug=3}
-- How many times the usual most a muscle may give: whoever lifts her trunk off the ground needs her whole back for it.
local OVER={press_up=2.4,cough_front=2.4,comes_up=2.4,claw=2}
-- Movements that lift her own chest off the ground. Somebody weak needs all she has for them and does them all the same: with two fifths of
-- her strength, just after drowning, all of them were played and nothing was to be seen. Never more than somebody has who is well.
Life.RISES={press_up=true,cough_front=true,comes_up=true}
Life.BODIES=L.BODIES
local function crowded(p)
 return p.over or not p.b.on and (movers.moving or 0)>=(movers.limit or L.BODIES)
end
Life.Crowded=crowded
function Life.Muscles(ent)
 local p=cast[ent]
 if not p or not p.b.on then return nil end
 local b,now=p.b,CurTime()
 local place=(p.over or p.place and p.place<1) and L.Place(p,engine.TickInterval()) or 1
 if place<=0 then
  if now>=(p.waitingTill or 0) then B.Rest(b) p.neckOn=nil end
  return nil
 end
 -- The quality hook also records stock pickups made while another
 -- controller owned the body. Sample that binding before the still cache.
 local body=carried(p) and p.heldBody or ent.MMDHLGrabbed
 if body or b.gripped then B.Grip(b,body) end
 if b.deferred then B.Deferred(b,now,p.m,ent) end
 local load=Life.burdens and Life.burdens[ent]
 b.pinned=load and load.pinned
 local joint=p.m.posture
 local limb=joint and B.LIMB[joint.child]
 b.restingLimb=limb and not B.Free(p.m,limb) and limb or nil
 -- A still request is evaluated eight times a second unless it is being faded out.
 if not b.restingLimb and not b.pinned and place==1 and b.stands and now<(b.again or 0) then return b end
 b.again=now+.12
 local k=strong(p)
 if k<=0 then B.Rest(b) return nil end
 b.strength=k*place
 if B.Step(b,now) then return b end
 if Life.Trace then Life.Trace(ent,'motion','muscles','settled','stage',L.Stage(p.m)) end
end
local function refuse(p,name,reason)
 if Life.Trace then Life.Trace(p.ent,'motion',name,reason,'state',p.m.state,'posed',p.still==true,'driven',p.driven==true) end
end
local function admit(p,now,name,direct)
 local eye,far,ply=watcher(p)
 if not direct and not eye then refuse(p,name,'distance') return false end
 if p.b.on and not p.over then
  if direct then p.directUntil=now+1.4 L.Contact(movers,p) end
  return true
 end
 local brief=name=='nerve'
 if not direct and not brief and p.over and p.b.on then refuse(p,name,'waiting') return false end
 capacity()
 local visible=eye and inSight(p,ply,eye,now)
 local dead=p.m.state~='dying'
 local targets=direct and Life.MotionTargets(movers,dead)
 local ok,lost=L.Takes(movers,p,dead,direct,now,eye and far or math.huge,visible,brief,targets)
 if ok and direct then p.directUntil=now+1.4 end
 if Life.Trace then
  Life.Trace(p.ent,'motion',name,ok and (p.over and 'waiting' or 'admitted') or 'budget',
   'direct',direct,'visible',visible==true,'distance2',far,'moving',movers.moving or 0,
   'passive',movers.dead or 0,'automatic',movers.pulses or 0,'pressure',movers.pressure or 0,
   'focused',targets and targets[p.ent]==true,'watched',eye~=nil)
  if lost then Life.Trace(lost.ent,'motion','slot',direct and 'yielded_to_contact' or 'yielded_to_nearer_pulse') end
 end
 return ok
end
-- A stage can change between rankings. Transfer an occupied slot immediately, before
-- this tick's joint step can turn six conscious movements into six passive ones.
motionChanged=function(p,now,stage)
 local dead=stage>=3
 if dead then
  B.ReleaseIntent(p.b,now,p.b.on and not p.b.releasing and B.ResolvedPose(p.ent),p.m)
  p.neckOn=nil
 end
 for i=1,#movers do
  local x=movers[i]
  if x.who==p and x.taken and x.dead==dead then return end
 end
 capacity()
 local eye,far,ply=watcher(p)
 local direct=now<(p.directUntil or 0)
 local ok=L.Takes(movers,p,dead,direct,now,eye and far or math.huge,eye and inSight(p,ply,eye,now),false,
  direct and Life.MotionTargets(movers,dead))
 if not ok then
  B.Rest(p.b) p.place,p.over,p.neckOn=0,true,nil
  if Life.Trace then Life.Trace(p.ent,'motion','class','budget','stage',stage) end
 end
end
-- Starts a pose that an act asks for, by what is so with her.
function Life.Pose(p,act,now)
 if p.kind~='ragdoll' and p.kind~='corpse' and p.kind~='body' then return end
 local name=act.pose
 local k=strong(p) if k<=0 then return refuse(p,name,'inactive') end
 local A=mmdhl.anatomy
 local st=A and A.active and A.Tracked and A.Tracked()[p.ent] if not st then return refuse(p,name,'no_joints') end
 local direct=name=='jerk' or name=='flinch' or name=='shocked' or name=='pressed'
 if p.m.terminal and not direct then return refuse(p,name,'terminal') end
 if act.response and number('reactions')<=0 then return refuse(p,name,'disabled') end
 if (name=='wound' or name=='press') and number('guard_wound')==0 then return refuse(p,name,'disabled') end
 if (name=='knee' or name=='lay' or name=='small') and number('organic')==0 then return refuse(p,name,'disabled') end
 if (p.pins or 0)>1 and name~='flinch' and name~='jerk' then return refuse(p,name,'pinned') end
 local state=p.m.state
 if state~='awake' and state~='dying' and state~='under' and not NERVES[name] then return refuse(p,name,'stage') end
 if name~='slack' and (state=='dying' or state=='going' or state=='dead') and not admit(p,now,name,direct) then return end
 if (state=='out' or state=='asleep') and not direct and not watcher(p) then return refuse(p,name,'distance') end
 -- (On her front, where the ground is in the way of a bend, some movements go another way.)
 if name=='cough' or name=='raise' then local fz=B.Lies(A,st) if fz and fz<-.35 then name=name=='cough' and 'cough_front' or 'press_up' act.pose=name end end
 -- Her last moments, and what nerves do (life_last.lua).
 if name=='jerk' or name=='flinch' then
  act.part=act.part or Life.PartOf(bones(p),act.bone)
  act.s=act.k or act.s
  if act.dir and isvector(act.dir) then
   local fx,fy,fz,ux,uy,uz=B.Chest(A,st)
   if fx then
    local d=act.dir
    act.lateral=d.x*(uy*fz-uz*fy)+d.y*(uz*fx-ux*fz)+d.z*(ux*fy-uy*fx)
   end
  end
 end
 local layer=L.Pose(p.b,now,act,function() return B.Angles(A,st,name=='releasepose' or act.releasing) end,p.m,function(joint) return B.Lifts(A,st,joint) end)
 if layer~=nil then
  if layer and not p.over then wake(p.ent) end
  if Life.Trace then
   local joint,travel
   if layer then
    for key,v in pairs(layer.angles) do
     local d=layer.lead and layer.base and v-(layer.base[B.AT[key]] or 0) or v
     if not travel or math.abs(d)>math.abs(travel) then joint,travel=key,d end
    end
   end
   Life.Trace(p.ent,'motion',name,layer and 'motor' or 'no_target','part',act.part,
    'strength',act.s,'slot',p.place or 1,'chain',act.chain,'joint',joint,'degrees',travel,
    'rise',layer and layer.rise,'hold',layer and layer.hold,'fall',layer and layer.fall,
    'lateral',act.lateral,'limited',layer and layer.limited)
  end
  return
 end
 if OWN_IDEA[name] and not p.b.on and stirring()>=Life.NECKS then return end
 local o={give=clamp(.45+.65*(act.s or .5),.3,1),mirror=act.mirror or act.left==false,except=act.except}
 -- (Who comes to on her front has her face to whoever is beside her, and lies on her cheek then.)
 if act.turn and name=='press_up' then
  local l,r,eye=p.ent:GetPhysicsObjectNum(5),p.ent:GetPhysicsObjectNum(9),IsValid(p.near) and p.near:EyePos()
  if eye and IsValid(l) and IsValid(r) then o.mirror=l:GetPos():DistToSqr(eye)>r:GetPos():DistToSqr(eye) end
  name='comes_up' B.Play(p.b,now,'cheek',{give=1,mirror=o.mirror,base=B.Angles(A,st),lead=true,stiff=3,over=1.3})
 end
 if name=='limp' then B.Let(p.b,now,nil,.4) return end
 if name=='pull' then
  -- She tries less and less.
  if not p.facts.lifted then return end
  o.give=.9*math.exp(-p.m.heldFor/14) o.mirror=math.random()<.5
  if o.give<.15 then return end
 end
 if name=='flinch' or name=='wound' then
  o.part=Life.PartOf(bones(p),act.bone) or 'chest'
  if name=='flinch' then o.base=B.Angles(A,st) else o.hold=1.6+2.4*p.m.pain+.9*p.m.discomfort o.give=.55+.35*p.m.pain end
  if name=='wound' and p.m.pain>.42 and not p.heldBy then B.Play(p.b,now,'curl',{give=.35+.5*p.m.pain,hold=2+4*p.m.pain}) end
 elseif LED[name] then o.base=B.Angles(A,st) o.lead=o.base~=nil o.stiff=LED[name] o.over=OVER[name] or LED[name]>3 and 1.3 or nil o.give=max(o.give,.7)
  if Life.RISES[name] and state=='awake' and k<.85 then local more=min(2.4,.85/k) o.over,o.stiff=o.over*more,o.stiff*more end
 elseif name=='brace' then if not p.falling and not p.facts.lifted then return end
 elseif name=='duck' and p.m.timid>.6 and (act.s or 0)>.6 then name='guard' end
 B.Play(p.b,now,name,o)
 if not p.over then wake(p.ent) end
end
-- How many ragdolls move by muscle at a time without anything having happened to them (a head turned to somebody, a knee drawn
-- up): a body that moves costs its physics. The rest look with their eyes. (One that is held, threatened or sees somebody
-- hurt always may; and a wish that stands moves nobody.)
Life.NECKS=3
-- Held up by somebody's gun or hands, or hanging where a hand of hers was frozen: she draws in and reaches for what holds her,
-- less and less as she tires, and not for somebody who takes hold of her again and again to pose her.
-- It goes in tries: at once she does something about it (the free hand goes to the one that is held, the legs draw up and look
-- for the ground, a look at the hand, down, at who holds her), for a few seconds; then she hangs and breathes, her head still
-- up, and tries again after a while, each time with less.
function Life.Carry(p,now)
 local m,f=p.m,p.facts
 if p.kind~='ragdoll' or p.driven or not (p.heldBy or p.hangs and p.nearest) or not f.lifted or (p.pins or 0)>1 or m.state~='awake' or strong(p)<=0 then p.try=nil return end
 local A=mmdhl.anatomy
 if not (A and A.active and A.Tracked and A.Tracked()[p.ent]) then return end
 local body=p.heldBy and p.heldBody or p.pinned
 local side=B.LIMB[body]==1 and 'L' or B.LIMB[body]==2 and 'R' or nil
 local t=p.try
 if not t or t.body~=body then
  -- (Taken hold of elsewhere: she begins anew, not as strongly.)
  t={n=t and 1 or 0,body=body,till=now+math.Rand(3.4,5)} p.try=t
  Life.LooksAbout(p,now,side,true)
 elseif not t.rest and now>=t.till then t.rest=now+math.Rand(4.5,8)*(1+m.tired)*(1.3-.6*m.lively)
 elseif t.rest and now>=t.rest and t.n<5 then t.n=t.n+1 t.rest=nil t.kick=nil t.till=now+math.Rand(2.2,3.6) Life.LooksAbout(p,now,side,false) end
 local fresh=m.fresh or 1
 local give=(t.rest and .34 or max(.42,1-.17*t.n))*fresh*(1-.4*m.tired)
 if give<.12 then return end
 local mirror=m.seed%2==0
 if side then if t.rest then B.Play(p.b,now,'carry',{give=give*.7,mirror=side=='R'}) else B.Play(p.b,now,'reach',{give=give,mirror=side=='R'}) end
 elseif body and body>=12 then B.Play(p.b,now,'upside',{give=give,mirror=mirror})
 else B.Play(p.b,now,'carry',{give=give,mirror=mirror}) end
 -- The legs look for the ground: one, then the other, not fast; in the first tries only.
 if not t.rest and t.n<3 and not (body and body>=12) and now>=(t.kick or 0) then
  t.left=not t.left t.kick=now+math.Rand(.75,1.25)*(1.35-.6*m.tempo)
  B.Play(p.b,now,t.left and 'search' or 'search2',{give=give*(.75+.5*m.lively),mirror=not t.left})
 end
end
-- The active controller drives its own hands. Plain bodies can offer a
-- free hand or adjust it briefly using only the existing joint motors.
function Life.Under(p,now)
 if p.kind~='ragdoll' or p.driven then return end
 local l=Life.burdens[p.ent]
 if p.bout or Life.Pairs.of[p.ent] or l and l.by then Life.Pairs.Plain(p,now,strong(p)) end
end
-- In the water (life_drown.lua has the mind of it). A plain ragdoll that is awake gets her face out by herself: she strokes and
-- kicks, and the water pushes back, which is the one place in this layer where a force comes from outside: a lift at her chest, in
-- strokes, up to a little more than she weighs there, so that she comes to float upright with her mouth out; and slowly toward the
-- nearest shore. Weaker as she tires. Where her knees touch the ground she crawls on, until the water is a hand deep. One tick hook
-- while anybody swims.
local swimmers={}
Life.swimmers=swimmers
local ground={mask=MASK_SOLID_BRUSHONLY}
local function floorUnder(pos,far) ground.start,ground.endpos=pos,pos-Vector(0,0,far) local t=util.TraceLine(ground) return t.Hit and t.HitPos.z or nil end
-- How far it is to where the ground comes up to the water, that way; nil: a wall, or water as far as one looks.
local FAR,CLOSE={90,220,420},{45,90,150,220,420}
local function land(at,z,way,near)
 for _,d in ipairs(near and CLOSE or FAR) do
  local p=Vector(at.x+way.x*d,at.y+way.y*d,z+5)
  sight.start,sight.endpos=Vector(at.x,at.y,z+5),p
  local t=util.TraceLine(sight)
  -- (A beach that rises, or a wall.)
  if t.Hit then return t.HitNormal and t.HitNormal.z>.5 and d*(t.Fraction or 1) or nil end
  local g=floorUnder(p,60) if g and g>z-(near and 3 or 22) then return d end
 end
end
-- The way to the nearest shore, of eight; whoever is on her way keeps to it, unless another one is much shorter. nil: none near.
local function shoreFrom(at,z,near,keep)
 local best,bestD=keep,keep and land(at,z,keep,near)
 if not bestD then best=nil end
 for i=0,7 do
  local way=Vector(math.cos(i*math.pi/4),math.sin(i*math.pi/4),0)
  local d=land(at,z,way,near)
  if d and (not bestD or d<bestD*(best==keep and .6 or 1)) then best,bestD=way,d end
 end
 return best
end
local function swim()
 local dt,g,now=engine.TickInterval(),physenv.GetGravity().z,CurTime() g=g<0 and -g or 0
 for p,s in pairs(swimmers) do
  local ent=p.ent
  if not IsValid(ent) or cast[ent]~=p or now-s.seen>1 then swimmers[p]=nil
  else Life.water.Stroke(p,s,now,dt,g) end
 end
 if next(swimmers)==nil then hook.Remove('Tick','MMDHL.LifeSwim') end
end
local function tellsDrowning(p,stage,x)
 local ok,err=pcall(hook.Run,'MMDHLDrown',p.ent,stage,x or 0)
 if not ok then ErrorNoHalt('[Model Hotloader] MMDHLDrown: '..tostring(err)..'\n') end
end
function Life.Water(p,now)
 local m,f,ent=p.m,p.facts,p.ent
 if not ent:IsRagdoll() then return end
 -- Whoever else moves her is told how it goes: hold, struggle, gulp, out, back, gone; nil when it is over.
 local stage,x=D.Stage(m)
 if stage~=p.drowns then
  if stage=='out' and (p.drowns=='struggle' or p.drowns=='hold') then tellsDrowning(p,'gulp',1) end
  p.drowns=stage tellsDrowning(p,stage,x)
  if p.wetSince then Life.Float(ent) end
  -- (Those near her see it; and whoever could help is told how, once in a game.)
  if stage=='struggle' then Life.Care(p,.7,nil) end
 elseif stage=='struggle' and (x or 0)>.5 and not p.told then p.told=true tellsDrowning(p,stage,x) elseif (x or 0)<=.5 then p.told=nil end
  if stage=='out' and m.water.dry and f.supported and not f.held and IsValid(p.near) and (p.nearest or 1e9)<130 and not p.hinted then p.hinted=Delivery.queue({ent=ent,ev='hint',s=0,only=p.near},p) end
 local active=mmdhl.active
 local able=p.kind=='ragdoll' and not p.driven and (p.pins or 0)==0 and number('drown')~=0 and (stage=='hold' or stage=='struggle' or stage==nil and m.state=='awake' and p.wetSince~=nil and p.surface~=nil and not f.lying)
  and D.Willing(m) and not (m.swim and m.swim.empty or f.pinned or f.held or f.blocked)
  and not (active and active.Has and active.Has(ent)) and strong(p)>0
 local s=swimmers[p]
 if not able then if s then swimmers[p]=nil end return end
 if not s then
  s={seen=now,power=0,phase=(m.seed or 0)%63*.1,mass=0,stroke=0,over=0} swimmers[p]=s

  timer.Simple(0,function() if next(swimmers)~=nil then hook.Add('Tick','MMDHL.LifeSwim',swim) end end)
 end
 s.seen=now s.z=p.surface
 s.mass=ent.MMDHLLifeFloat and ent.MMDHLLifeFloat.mass or Life.Float(ent)
 if not (s.mass and s.mass>0) then swimmers[p]=nil return end
 -- Her eyes: to the shore she is after, or to whoever stands there.
 s.eyesAt=s.eyesAt or now+1.2
 if stage==nil and now>=s.eyesAt then
  local who=IsValid(p.near) and (p.nearest or 1e9)<700 and p.near or nil
  if who and (not s.shore or math.random()<.45) then K.LookAt(m,now,K.Span(m,2.2),{ent=who,kind='player',interest=.8,key=who})
  elseif s.shore then K.LookAt(m,now,K.Span(m,2.4),{pos=ent:WorldSpaceCenter()+s.shore*220+Vector(0,0,42),kind='way',interest=.7,key='shore'}) end
  s.eyesAt=now+math.Rand(2.4,4.5)
 end
 local head,chest=ent:GetPhysicsObjectNum(3),ent:GetPhysicsObjectNum(2)
 if not (s.z and p.mouth and IsValid(head) and IsValid(chest)) then s.power=0 return end
 s.over=head:GetPos().z-p.mouth.z+3.5
 if now>=(s.look or 0) then
  s.look=now+.6
  local at=chest:GetPos() local floor=floorUnder(at+Vector(0,0,8),98)
  s.deep=floor and s.z-floor or nil s.near=s.deep~=nil and s.deep<D.KNEELS and f.supported==true
  if now>=(s.shoreAt or 0) then s.shoreAt=now+(s.near and 2 or 5) s.shore=shoreFrom(at,s.z,s.near,s.shore) end
  -- (Where she could kneel and has got no farther for ten seconds, in a basin or at a wall, she stays: her face out, no strokes, no
  -- push at the wall, until her mouth is under again or she is somewhere else.)
  if stage~=nil or not s.near or not s.stuck or s.stuck:DistToSqr(at)>24*24 then s.stuck,s.stuckAt,s.sits=at,now,nil elseif now-s.stuckAt>10 then s.sits=true end
  if s.sits then s.shore=nil end
  -- (Then she lies there, and is a ragdoll on a shore.)
  if D.Landed(s.deep,stage) then s.power=0 swimmers[p]=nil return end
 end
 local held=p.heldBy~=nil
 if m.swim then m.swim.steer=s.shore~=nil end
 local power,tires=D.Power(m,0,s.deep,stage,x)
 s.power=(held or (p.pins or 0)>0) and 0 or power
 s.cadence=s.sits and 0 or .45+.55*tires
 if s.power>0 and now>=s.stroke and not s.sits then
  s.left=not s.left
  local give=clamp((stage=='struggle' and .75+.5*(x or 0) or .9)*tires*(.6+.4*m.vigour),0,1)
  -- (One arm pushes, the other goes forward.)
  local wild=stage=='struggle' and (x or 0)>.3
  local name=s.near and not held and s.left and 'press_up' or wild and (math.random()<.25 and 'surface' or 'claw') or 'paddle'
  -- (Led, like every movement on purpose: life_body.lua.)
  local A=mmdhl.anatomy local st=A and A.Tracked and A.Tracked()[ent] local base=st and B.Angles(A,st)
  if st then B.Play(p.b,now,name,{give=give,mirror=not s.left,base=base,lead=base~=nil,stiff=LED[name] or L.LED,over=OVER[name] or 1.3}) wake(ent) end
  s.stroke=now+(name=='claw' and math.Rand(.34,.5) or s.near and math.Rand(.62,.9) or math.Rand(.46,.66))*(stage==nil and 1.35 or 1)/s.cadence
 end
end
-- How it goes with somebody under water: 'hold', 'struggle', 'out', 'back', 'gone' or nil; the strength of this wave (0 to 1); the way to the
-- surface or to the shore (one long); the water's height there.
function Life.Drowning(ent)
 local p=person(ent) if not p then return nil end
 local stage,x=D.Stage(p.m) if not stage then return nil end
 local s=swimmers[p]
 return stage,x,s and s.shore and (s.shore*.5+Vector(0,0,1)):GetNormalized() or Vector(0,0,1),p.surface
end
-- Where her eyes go meanwhile.
function Life.LooksAbout(p,now,side,first)
 local m=p.m
 if (m.fresh or 1)<.35 then return end
 local t=now+math.Rand(.15,.4)
 local who=IsValid(p.heldBy) and p.heldBy or p.near
 -- (Taken by a hand she looks at that hand, then down, then at whoever it is.)
 if side then if first then K.Drop(m,'lift') end K.Do(m,t,{look={bone=side=='L' and 'handL' or 'handR',kind='own',interest=.8,key='hand'},seconds=K.Span(m,1),tag='lift'}) t=t+math.Rand(1,1.6)
 elseif IsValid(who) then K.Do(m,t,{look={ent=who,kind='holder',interest=.85,key=who},seconds=K.Span(m,1.3),tag='lift'}) t=t+math.Rand(1.2,1.8) end
 -- (Down, past her feet.)
 K.Do(m,t,{look={pos=p.head and p.head+Vector(p.front.x,p.front.y,0)*26-Vector(0,0,90) or nil,kind='own',interest=.6,key='down'},seconds=K.Span(m,.9),tag='lift'}) t=t+math.Rand(.9,1.4)
 if IsValid(who) and (first or math.random()<.6) then K.Do(m,t,{look={ent=who,kind='holder',interest=.88,key=who},seconds=K.Span(m,2),tag='lift'}) end
end
-- How far her neck is bent, from her own bodies: the joints' plan is shared by all ragdolls of one model, and the angles in it are
-- those of whoever was worked out last.
local function neckOf(st)
 local A,chest,head=mmdhl.anatomy,st.bodies[2],st.bodies[3]
 if not (A.JointAngle and IsValid(chest) and IsValid(head)) then return nil end
 local a,b=chest:GetAngles(),head:GetAngles()
 return A.JointAngle(st.plan,3,{A.AngleQuat(a.p,a.y,a.r)},{A.AngleQuat(b.p,b.y,b.r)},'flex')
end
-- Her head has weight and a muscle gives like a spring: sitting or upright she lifts it until it is where she wants it, instead
-- of a hand's breadth lower. (Not while her body sleeps: then it is as it is.)
local function raised(p,st,flex)
 local is=neckOf(st)
 if not is then return flex end
 local off,root=flex-is,rootOf(p)
 if math.abs(off)>4 and root and not root:IsAsleep() then p.lifts=clamp((p.lifts or 0)+clamp(off*.3,-6,6),-30,30) end
 return clamp(flex+(p.lifts or 0),-44,44)
end
-- Whether she sits: both thighs bent as one who sits has them, and something under her. (Upright is also who was just made, falls,
-- or hangs on a rope, and there bent legs would keep themselves bent: the wish to sit holds them, and they say that she sits.)
local under={mask=MASK_SOLID}
local function supported(p,st,now)
 if now<(p.seatAt or 0) then return p.seat end
 p.seatAt=now+.5
 -- (No further down than four fifths of her thigh: some 14 units for somebody of 64.)
 local at,hip,knee=st.bodies[0]:GetPos(),st.bodies[12],st.bodies[13]
 local thigh=IsValid(hip) and IsValid(knee) and hip:GetPos():Distance(knee:GetPos()) or 0
 under.start,under.endpos,under.filter=at,at-Vector(0,0,thigh>1 and thigh*.8 or 14),p.ent
 p.seat=util.TraceLine(under).Hit==true
 return p.seat
end
local function seated(p,st,now)
 local A,pelvis=mmdhl.anatomy,st.bodies[0]
 if not (A.JointAngle and IsValid(pelvis)) then return false end
 local a=pelvis:GetAngles() local from={A.AngleQuat(a.p,a.y,a.r)}
 for i=12,15,3 do
  local thigh=st.bodies[i] if not IsValid(thigh) then return false end
  local b=thigh:GetAngles() if (A.JointAngle(st.plan,i,from,{A.AngleQuat(b.p,b.y,b.r)},'flex') or 0)<40 then return false end
 end
 return supported(p,st,now)
end
-- A ragdoll's head goes after her eyes: the neck's muscles turn it toward what she looks at. Only when it is worth waking the
-- body for.
function Life.Neck(p,now)
 if p.kind~='ragdoll' and p.kind~='corpse' or p.driven then return end
 local m,b,l=p.m,p.b,p.m.look
 local A=mmdhl.anatomy
 local st=(m.state=='awake' or m.state=='dying' and not crowded(p)) and strong(p)>0 and A and A.active and A.Tracked and A.Tracked()[p.ent]
 if st and (p.pins or 0)<2 then
  local looks=l and now<l.untill and l.interest>.45 and l.bone==nil
  local urgent=p.heldBy~=nil or looks and (l.kind=='threat' or l.kind=='hurt')
  local held=(p.heldBy or p.hangs and p.nearest) and p.facts.lifted
  local fx,fy,fz,ux,uy,uz=B.Chest(A,st)
  -- Sitting, against a wall or a friend, while somebody is about and she is not drowsy: her back stays straight.
  local sits=not held and fx and uz>.5 and p.kind=='ragdoll' and m.state=='awake' and p.nearest and p.nearest<420 and m.drowsy<.75 and seated(p,st,now)
  -- Others move now and nothing has happened to her: she stays as she is, and looks with her eyes.
  if not (urgent or held or b.on and not b.stands or stirring()<Life.NECKS) then
   if sits then B.Renew(b,now,'sit') end
   return
  end
  if sits then B.Play(b,now,'sit',{give=floor(10-8*m.drowsy+.5)/10}) end
  local give,flex,side,turn,reach=0
  if looks then
   local at=l.ent and IsValid(l.ent) and (l.ent.EyePos and l.ent:EyePos() or l.ent:WorldSpaceCenter()) or l.pos
   local d=at and at:Distance(p.head) or 0
   if at and d>8 and (urgent or d<330) then
    local dir=(at-p.head)/d
    flex,side,turn,reach=B.HeadAngles(A,st,dir.x,dir.y,dir.z)
    if flex then give=clamp(l.interest*1.05,0,1)*reach*(p.heldBy and .9 or .8) end
   end
  end
  -- Held up or sitting, and looking at nobody, she holds her head up: along the ground the way she faces, or, lying in the air,
  -- the way her head points.
  if give<=.1 and fx and (held or sits) and m.state=='awake' and p.kind=='ragdoll' then
   if fz<-.7 then fx,fy=ux,uy end
   local flat=(fx*fx+fy*fy)^.5
   if flat>.15 then
    flex,side,turn,reach=B.HeadAngles(A,st,fx/flat,fy/flat,0)
    if flex then give=(held and (.3+.4*math.exp(-m.heldFor/20))*(m.fresh or 1) or .6*(1-m.drowsy))*reach end
   end
  end
  if give>.1 then
   if (held or sits) and uz and uz>.35 then flex=raised(p,st,flex) else p.lifts=nil end
   -- (In steps, so that a wish can stand: life_body.lua.)
   if m.state=='dying' and not b.on and not admit(p,now,'neck',false) then return end
   B.Head(b,flex,side,turn,floor(give*10+.5)/10)
   if not p.neckOn then p.neckOn=true wake(p.ent) end
   return
  end
 end
 if b.head and b.head[4]>0 then local h=b.head h[4]=h[4]*.55 if h[4]<.03 then h[4]=0 p.neckOn,p.lifts=nil end end
end

-- What the game says ---------------------------------------------------------------------------------------------------------
local HURT={blast=DMG_BLAST+DMG_BLAST_SURFACE,shot=DMG_BULLET+DMG_BUCKSHOT+(DMG_SNIPER or 0)+DMG_AIRBOAT,shock=DMG_SHOCK+DMG_ENERGYBEAM,blow=DMG_CLUB+DMG_SLASH,fire=DMG_BURN+DMG_SLOWBURN+DMG_PLASMA,crush=DMG_CRUSH+DMG_VEHICLE,fall=DMG_FALL}
local function kindOf(bits) for _,k in ipairs({'blast','shot','shock','blow','fire','crush','fall'}) do if bit.band(bits,HURT[k])~=0 then return k end end end
-- Which part a bullet or a blow struck. First the game's own answer: one short trace along its way through the place it struck, against her alone: a
-- ragdoll's body, an NPC's hitbox. Where that says nothing (she has just been exchanged for her body, a blast, no direction): the nearest limb,
-- from joint to joint and as thick as she is there. Never the nearest joint: that called a hit in the chest an arm in eight of ten (the collarbone
-- was an arm's), one in the side of the belly a leg, and no air was pressed out of her by it.
local way={mask=MASK_SHOT,ignoreworld=true} way.filter=function(e) return e==way.only end
local TRUNK={[4]=2,[8]=2} -- (a collarbone is the chest's)
Life.LIMBS={ -- from which joint, to which (nil: on by so much, away from that one), how far of the way, how thick
 {2,3,.5,7},{0,1,1,6.8},{1,2,1,7},{3,2,-7.5,5},{5,6,1,1.6},{6,7,1,1.3},{7,6,-5,1.3},{9,10,1,1.6},{10,11,1,1.3},{11,10,-5,1.3},{12,13,1,3.4},{13,14,1,2.45},{14,14,1,2.45},{15,16,1,3.4},{16,17,1,2.45},{17,17,1,2.45},
}
-- (Measured with 3,300 shots at the surface of a body, standing, on her back and on her side: the trunk is called the trunk in 98 of 100, a head a
-- head in 93 to 98; by the nearest joint a chest was called so in 12 of 100, a belly in 26.)
local joints={}
local function limbOf(ent,t,pos)
 for i=0,17 do joints[i]=ent:GetBonePosition(t[i]) if not joints[i] then return nil end end
 local best,bestD=nil,math.huge
 for _,l in ipairs(Life.LIMBS) do
  local a,b=joints[l[1]],joints[l[2]] local d=b-a
  if l[3]<0 then local n=d:Length() d=n>.01 and d*(l[3]/n) or d*0 else d=d*l[3] end
  local n=d:LengthSqr() local far=pos-a local k=n>.0001 and clamp(far:Dot(d)/n,0,1) or 0
  far=(far-d*k):Length()-l[4] if far<bestD then best,bestD=l[1],far end
 end
 return best
end
-- (Whoever is far from everybody costs no trace.)
local function somebodyBy(pos) for _,ply in ipairs(people()) do if ply:EyePos():DistToSqr(pos)<2500*2500 then return true end end return false end
local function struckBone(p,ent,pos,dir)
 local t,at=bones(p),nil
 if dir and (ent:IsRagdoll() or ent:IsNPC()) then
  way.only,way.start,way.endpos=ent,pos-dir*16,pos+dir*16 local met=util.TraceLine(way) way.only=nil
  if met and met.Hit and met.Entity==ent then
   local bone if ent:IsRagdoll() then bone=met.PhysicsBone and ent:TranslatePhysBoneToBone(met.PhysicsBone)
   elseif met.HitBox and met.HitBox>=0 and ent.GetHitBoxBone then bone=ent:GetHitBoxBone(met.HitBox,ent.GetHitboxSet and ent:GetHitboxSet() or 0) end
   -- (A bone between two of hers, a finger, a spine's: the next one toward the hips that she has.)
   local mine=ent==p.ent and t or Life.BonesOf(ent)
   for _=1,4 do if not bone or bone<0 then break end for i=0,17 do if mine[i]==bone then at=i break end end if at then break end bone=ent.GetBoneParent and ent:GetBoneParent(bone) end
  end
 end
 -- (Her body is made in the very tick of the hit, in the pose its model is spawned in: then it is the NPC's own limbs that count.)
 local whose=p.ent if ent~=whose and ent:IsNPC() and whose.GetCreationTime and CurTime()-whose:GetCreationTime()<.03 then whose=ent end
 local confirmed=at~=nil
 at=at or limbOf(whose,whose==p.ent and t or Life.BonesOf(whose),pos) if not at then return nil end
 return t[TRUNK[at] or at],confirmed
end
-- A volley shares one presentation cue. Damage, hit group, the processed
-- cap and the head roll belong to each accepted hit, never to that cue.
local hurting={}
-- A transfer keeps this mind and episode and can change the carrier.
-- Replacing a binding on the same entity invalidates its earlier contacts.
function R.Contact(p,row)
 row.body,row.generation,row.mind,row.episode=p.ent,p.generation,p.m,p.episode
 return row
end
function R.SameContact(p,row)
 return row.mind==p.m and row.episode==p.episode and (row.body~=p.ent or row.generation==p.generation)
end
function R.Bound(p)
 local ent=p.ent
 if not (IsValid(ent) and cast[ent]==p) then return false end
 -- The controller can already have changed in the engine. Resolve an
 -- accepted hit against the old owner during that live handoff.
 if p.generation and ent:GetNW2Int('MMDHLGeneration',p.generation)~=p.generation then return false end
 local asset=ent.MMDHLLocalAsset or ent.GetNW2String and ent:GetNW2String('MMDHLAsset','')
 return not (asset and asset~='' and asset~=p.asset)
end
function R.CurrentContact(p,row)
 return R.Bound(p) and R.SameContact(p,row)
end
R.groups=setmetatable({},{__mode='k'})
R.observed=setmetatable({},{__mode='kv'})
function R.HitGroup(ent,group,dmg)
 local p=person(ent)
 if not (dmg and isnumber(group) and p) then return end
 local pos=dmg:GetDamagePosition()
 local g={ent=ent,at=CurTime(),group=group,x=pos.x,y=pos.y,z=pos.z,
  attacker=dmg:GetAttacker(),inflictor=dmg.GetInflictor and dmg:GetInflictor(),
  kind=dmg:GetDamageType(),ammo=dmg.GetAmmoType and dmg:GetAmmoType()}
 p.hitGroup=g
 R.groups[dmg]=g
end
-- Source can supply a different Lua wrapper at each callback. Match a
-- copied hit by its physical sample and source, never by the damage value
-- (a game mode may already have scaled it). Only one offer can consume it.
function R.Matches(g,ent,dmg)
 if g.ent~=ent or g.at~=CurTime() or g.attacker~=dmg:GetAttacker() or g.kind~=dmg:GetDamageType() then return false end
 if g.inflictor and g.inflictor~=dmg:GetInflictor() or g.ammo and g.ammo~=dmg:GetAmmoType() then return false end
 local pos=dmg:GetDamagePosition()
 return pos.x==g.x and pos.y==g.y and pos.z==g.z and (R.groups[dmg]==g or not pos:IsZero())
end
function R.Offer(ent,dmg)
 if not dmg then return end
 if R.observed[dmg] then R.observed[dmg]=nil end
 local p=person(ent)
 local g=p and p.hitGroup
 if not g then return end
 -- A veto can suppress PostEntityTakeDamage entirely. An old group may
 -- accompany only its first matching offer, even within the same tick.
 if g.offered or not R.Matches(g,ent,dmg) then
  p.hitGroup=nil
  R.groups[dmg]=nil
 else g.offered=true end
end
local blastAt=0
function R.RollHeads(p,now,amounts)
 for _,accepted in ipairs(amounts) do if Life.HeadFaint(p,now,accepted) then break end end
end
-- A report during recoil may still belong to the original landing.
-- Keep only the strongest provisional cue on the existing group timer.
local function landResponse(p,h,s)
 if s<=.1 then return end
 local report=h.landing
 if report then
  if report.settled or report.responded then return end
  local pending=report.pendingReturn
  if pending then
   if not pending.deferred or pending.deferred.s<s then pending.deferred={p=p,contact=h,s=s} end
   return
  end
  report.responded=true
 end
 Life.Happen(p.ent,'land',s,{dir=h.dir,bone=h.bone,by=h.kind=='crush' and h.from or nil})
 if s>.16 and p.m==h.mind and R.Bound(p) and p.m.state~='dead' then Life.Care(p,s,h.from) end
 return true
end
-- increased: no return came, and what was held back raised a landing that had been settled without a word.
function R.ReturnResponse(hit,increased)
 local d=hit.deferred
 hit.deferred=nil
 if not (d and (hit.closed or increased)) then return end
 local p,h=d.p,d.contact
 local report=h.landing
 if not (report and report.actual>0 and R.CurrentContact(p,h) and R.Selectable(p.ent))
    or p.rest=='lifeless' or carried(p) or report.pendingReturn and report.pendingReturn~=hit then return end
 report.pendingReturn=nil
 if not landResponse(p,h,d.s) then return false end
 Delivery.injury(p)
 return true
end
function R.ResolveHits(p,now,deferHeads,stopping)
 local h=hurting[p]
 if h then
  hurting[p]=nil
  if R.CurrentContact(p,h) and p.rest~='lifeless' then
   local amount=0 for _,v in pairs(h.by) do amount=max(amount,v) end
   -- A pain listener can immediately request a different rest state or a
   -- copy. The old owner must have paid for this hit before that callback.
   if p.kind=='ragdoll' and not p.driven and not p.still and h.harm then
    local mortal=number('mortal')
    if mortal>0 and (p.m.passive and not p.m.plan and p.m.state=='going' or
       p.m.state~='dead' and p.m.state~='dying' and p.m.state~='going') then
     local sum=K.Harm(p.m,now,h.harm)
     h.lethal=sum>=mortal or number('headshot')~=0 and h.critical
    end
   end
   -- Whoever hears of this hit from here on, of the stage it brings too, finds the verdict open (R.Deciding).
   -- A hit that a listener adds meanwhile leaves one that is still to be decided in its place.
   local previous=p.notifyingHit
   if not R.Deciding(p) then p.notifyingHit,p.notifyingAt=h,CurTime() end
   -- Processed damage has no decay and counts each pellet up to the EEER-compatible
   -- per-hit cap. It does not inherit the mortality model's body-part multipliers.
   local threshold=number('passive_after')
   if threshold>0 and h.processed and not p.driven and not p.still and p.m.state~='dead' and not p.m.passive
      and (p.kind=='ragdoll' or p.kind=='corpse') and not p.m.water then
    p.processed=(p.processed or 0)+h.processed
    if p.processed>=threshold and not p.m.manualSleep then passive(p,now) publish(p,now) end
   end
   local full=h.full
   local share=full>0 and amount/full or amount/110
   local s=clamp(max(share*2.2,min(1,amount/45)*.72),.06,1)
   if h.kind=='fire' then s=min(s,.42) elseif h.kind=='shock' then s=max(s,.4) end
   -- A stronger report can increase the injury after the first response.
   -- A quiet or refused report leaves room for the first real contact.
   if not stopping then
    if h.kind=='crush' or h.kind=='fall' then landResponse(p,h,s)
    else
     if h.kind~='fire' or now>=(p.burnAt or 0) and not K.Absent(p.m) then
      if h.kind=='fire' then p.burnAt=now+math.Rand(1.1,1.9) end
      Life.Happen(p.ent,'hit',s,{injury=h,dir=h.dir,bone=h.bone,by=h.from,kind=h.kind,blow=h.kind=='fire' and .1 or clamp(.27+amount/60,.25,1)})
     end
     if s>.16 and p.m==h.mind and R.Bound(p) and p.m.state~='dead' then Life.Care(p,s,h.from) end
    end
   end
   p.notifyingHit=previous
   if not R.CurrentContact(p,h) then return true end
   -- (Not the hit that struck her down itself, which is worked out here a moment after it: it would take its own share, and a shotgun all.)
   local goes=(p.m.state=='dying' or p.m.state=='going') and not p.still and p.m.plan and now-p.m.plan.at>.12
   -- (A second deadly hit ends it, any other takes its share of what is left.)
   if goes and (amount>=70 or h.kind=='blast' and amount>=40 or number('headshot')~=0 and h.kind=='shot' and amount>=5 and Life.PartOf(bones(p),h.bone)=='head') then
    -- (One of the same burst, or of the same moment, is no second death.)
    if now-p.m.plan.at<L.BURST and number('out')>0 then L.Fells(p.m,now,number('out')) else L.End(p.m,now) end p.nextAt,p.nextStep=0,0
   elseif goes and not h.own then L.Hurry(p.m,now,amount/60) end
   if h.lethal then Life.Kill(p) end
   if h.heads and not p.m.plan and not stopping then
    -- If the engine has already taken the body, its new binding must
    -- own an eligible faint. The damage still belongs to the old one.
    if deferHeads then return true,h.heads end
    if mmdhl.SettleCharacters then mmdhl.SettleCharacters() end
    R.RollHeads(p,now,h.heads)
   end
   return true
  end
 end
end
-- At a save or handoff settle both sources of accepted injury. A normal
-- per-tick volley must leave the landing window open for the next limb.
function R.ResolveDamage(p,now,deferHeads,stopping)
 -- A damage permission callback can itself take a snapshot. The outer
 -- verdict still owns the corresponding fall report and its feedback.
 if p.landing and p.landing.settling then return end
 local landed,landings
 if p.landing then landed,landings=mmdhl.Landing.SettleAccepted(p) end
 local resolved,heads=R.ResolveHits(p,now,deferHeads,stopping)
 if landings and not stopping and not p.m.plan and p.m.state=='awake' then
  if deferHeads then
   heads=heads or {}
   for _,amount in ipairs(landings) do heads[#heads+1]=amount end
  else R.RollHeads(p,now,landings) end
 end
 return landed or resolved,heads
end
-- Accepted harm that has not been worked out yet, a shot or a blow as well as a landing.
function R.PendingDamage(p)
 return hurting[p]~=nil or p.landing~=nil and p.landing.pending~=nil
end
-- A callback must not start a controller or discard an accepted fatal
-- injury while its outcome or an eligible head decision is still pending.
function R.Deciding(p)
 if p.landing and p.landing.settling then return true end
 local hit=p.notifyingHit
 if not hit or p.notifyingAt~=CurTime() or not R.CurrentContact(p,hit) then return false end
 -- A player, or anybody with the chance at zero, has no faint to wait for.
 return hit.lethal==true or hit.heads~=nil and p.kind~='player' and number('head_faint')>0
end
-- A direct rest change and a menu choice must both respect a faint or
-- fatal decision made while finishing the outgoing actor's injuries.
function R.SettleChoice(p,now,head)
 if R.Deciding(p) then return false end
 -- A synchronous listener can request rest before the outer call resumes.
 -- Send the accepted hit while its original selection is still current.
 local hit=p.notifyingHit
 if hit and R.CurrentContact(p,hit) then Delivery.injury(p) end
 if not (hurting[p] or p.landing and p.landing.pending) then return R.Selectable(p.ent) end
 local ent,mind,gen,token=p.ent,p.m,p.generation,p.selection
 -- The first successful head roll ends the sequence. A second flight
 -- may already have paid for more damage, but cannot cause another faint.
 if R.ResolveDamage(p,now,head) and not head then Delivery.injury(p) end
 return p.ent==ent and p.m==mind and p.generation==gen and R.Current(p,token)
end
local function feelHits()
 local now=CurTime()
 for p in pairs(hurting) do R.ResolveHits(p,now) end
 flush()
end
-- How fast somebody goes along the ground.
local function pace(ent)
 local v=ent:GetVelocity() local s=Vector(v.x,v.y,0):Length()
 if ent.GetMoveVelocity then v=ent:GetMoveVelocity() if isvector(v) then s=max(s,Vector(v.x,v.y,0):Length()) end end
 return s
end
local function hurt(ent,dmg,took)
 -- Consume even rejected, zeroed or unrecognized damage. Some weapons
 -- reuse a single DamageInfo for multiple unrelated contacts.
 local p=person(ent)
 local group=p and p.hitGroup
 if group then
  p.hitGroup=nil
  if not (group.offered or R.groups[dmg]==group) or not R.Matches(group,ent,dmg) then group=nil end
 end
 R.groups[dmg]=nil
 if mmdhl.Landing.Observed(ent,dmg,took,nil,p) then return end
 if took~=true then return end
 local amount=dmg:GetDamage() if not (amount>0 and amount<math.huge) then return end
 local kind=kindOf(dmg:GetDamageType()) if not kind then return end
 -- An explosion makes no sound on a server: it is heard by whatever it hurts.
 if kind=='blast' then local now=CurTime() if now>=blastAt then blastAt=now+.15 local at=dmg:GetReportedPosition() if at:IsZero() then at=ent:WorldSpaceCenter() end Life.Bang(at,.95,nil) end end
 if not p then
  -- Somebody who is none of ours is hurt before their eyes: a person they know.
  if ent:IsPlayer() and amount>=5 and CurTime()>=(ent.MMDHLLifeCared or 0) then
   ent.MMDHLLifeCared=CurTime()+1.5
   local who=dmg:GetAttacker()
   Life.Care({ent=ent,head=ent:EyePos()},clamp(amount/60,.25,1)*.8,IsValid(who) and who~=ent and who or nil)
  end
  return
 end
 local active=mmdhl.active
 local mapped,forwarded,activeHit
 if active and active.DamageSource then mapped,forwarded,activeHit=active.DamageSource(ent,dmg) end
 if forwarded or ent:IsRagdoll() and (p.kind=='body' or ent.MMDHLStandsIn) then return end
 -- The first physical hit may arrive before the character registry has
 -- caught up. The controller owns that injury even across Lua wrappers.
 local driven=p.driven or activeHit or p.kind=='ragdoll' and ent:GetNW2Bool('MMDHLActiveDriven',false)
 local by=dmg:GetAttacker()
 if IsValid(by) and by:IsPlayer() and ent.CPPICanDamage and ent:CPPICanDamage(by)==false then return end
 local now=CurTime()
 if R.observed[dmg]==p.m then return end
 R.observed[dmg]=p.m
 if group and (group.at~=now or group.ent~=ent) then group=nil end
 local force=dmg:GetDamageForce()
 local dir=not force:IsZero() and force:GetNormalized() or nil
 local pos=dmg:GetDamagePosition()
 if pos:IsZero() then pos=dmg:GetReportedPosition() end
 local aimed=kind=='shot' or kind=='blow'
 local bone,confirmed
 if mapped then bone,confirmed=bones(p)[TRUNK[mapped] or mapped],true
 elseif not pos:IsZero() then
  local decision=p.rest~='lifeless' and (p.kind=='npc' or p.kind=='body' or p.kind=='ragdoll') and not p.m.plan and p.m.state~='dead'
  bone,confirmed=struckBone(p,ent,pos,aimed and (decision or somebodyBy(pos)) and dir or nil)
 end
 local part=bone~=nil and Life.PartOf(bones(p),bone)
 local head=confirmed and part=='head'
 -- On a temporary body ScaleNPCDamage can be a scaled approximation.
 -- Only an actual game hit group or a traced physics body may authorize a roll.
 if mapped==false then head=false
 elseif mapped==nil and group and group.group>0 then
  head=group.group==(HITGROUP_HEAD or 1)
  if head then bone,part=bones(p)[3],'head' end
 end
 local h=hurting[p]
 if h and not R.SameContact(p,h) then hurting[p]=nil h=nil end
 if not h then
  if next(hurting)==nil then timer.Simple(0,feelHits) end
  h=R.Contact(p,{by={},full=0}) hurting[p]=h
 end
 h.by[ent]=(h.by[ent] or 0)+amount
 if aimed and head and p.m.state=='awake' and not (p.still or p.dancing) and R.HeadAmount(p,amount) then
  h.heads=h.heads or {}
  h.heads[#h.heads+1]=amount
 end
 if ent==p.ent and p.kind=='ragdoll' and not driven and not p.still and kind~='fall' and kind~='crush' then
  local weight=aimed and part=='head' and 3 or aimed and part and part:find('^[al][re][mg]') and .5 or 1
  h.harm=(h.harm or 0)+amount*weight
  if kind=='shot' and part=='head' and amount>=5 then h.critical=true end
 end
 -- Only an independent hit on this body counts. An NPC's lethal hit can be reported
 -- after its rig has changed into a corpse. Its fall is not another player action.
 if ent==p.ent and (p.kind=='ragdoll' or p.kind=='corpse') and not driven and
    not p.still and not p.m.passive and p.m.state~='dead' and kind~='fall' and kind~='crush' and
    number('passive_after')>0 then
  h.processed=(h.processed or 0)+min(amount,max(.1,number('passive_cap')))
 end
 if not (h.worst and h.worst>=amount) then
  h.worst=amount h.kind=kind
  -- If an approved physical landing is settled at an earlier boundary,
  -- its zero-timer report must not start a new response afterwards.
  h.landing=kind=='fall' and p.landing and p.landing.report or nil
  local who=dmg:GetAttacker() h.from=IsValid(who) and who~=ent and who~=p.ent and (who:IsPlayer() or who:IsNPC()) and who or nil
  local thing=dmg.GetInflictor and dmg:GetInflictor() h.own=(kind=='crush' or kind=='fall') and not (IsValid(thing) and not thing:IsWorld() and thing~=ent) or nil
  h.dir,h.bone=dir,bone
 end
 if ent:IsNPC() or ent:IsPlayer() then h.full=max(h.full,ent:GetMaxHealth()) end
 -- (Kept at once: a character that dies of it is asked before the hit is worked out.)
 p.lastBone,p.lastBy,p.lastKind=h.bone,h.from,h.kind if not ent:IsRagdoll() then p.ran,p.ranAt=max(pace(ent),ent:IsNPC() and ent:IsMoving() and p.facts and p.facts.speed or 0),CurTime() end
 p.lastAmount=h.by[ent]
 p.lastAt,p.lastShare,p.lastHead,p.lastBlast=CurTime(),h.full>0 and h.by[ent]/h.full or h.by[ent]/110,h.kind=='shot' and h.bone~=nil and h.bone==bones(p)[3],h.kind=='blast' and h.by[ent]>.5*max(1,h.full)
end
-- The nearest witnesses notice first. Rotate the other places by last
-- reaction time, then distance. Table iteration order must not decide who
-- ever responds to a friend. Reuse the rows and trace only until full.
local witnesses,spare={},{}
local function closeWitness(a,b)
 if a.d==b.d then return a.id<b.id end
 return a.d<b.d
end
local function waitingWitness(a,b)
 if a.last==b.last then return closeWitness(a,b) end
 return a.last<b.last
end
function Life.Care(p,s,from)
 local at=p.head or p.ent:WorldSpaceCenter() local now,n=CurTime(),0
 local trace=Life.Trace
 local recent=false
 for ent,q in pairs(cast) do
  if q~=p and IsValid(ent) and q.rest~='lifeless' and not q.dancing and not q.still and K.CanCare(q.m)
     and (not ent:IsPlayer() or ent:Alive()) and now>=(q.caredAt or 0) then
   local head=ent:IsRagdoll() and headOf(q) or ent:EyePos()
   local d=head:Distance(at)
   if d<650 then
    n=n+1
    local x=spare[n] or {} spare[n]=x
    x.q,x.head,x.d,x.id,x.last=q,head,d,ent:EntIndex(),q.m.last.friend or -math.huge
    if q.m.last.friend then recent=true end
    witnesses[n]=x
   elseif trace then trace(ent,'crowd','friend','distance','distance',d) end
  elseif trace and q~=p and IsValid(ent) then
   local reason=q.still and 'posed' or q.dancing and 'animation' or q.rest=='lifeless' and 'lifeless' or
    not K.CanCare(q.m) and (q.m.state=='awake' and 'pain' or 'stage') or now<(q.caredAt or 0) and 'cooldown' or 'inactive'
   trace(ent,'crowd','friend',reason,'until',q.caredAt)
  end
 end
 if n>5 then table.sort(witnesses,closeWitness) end
 local taken=0
 for i=1,n do
  local x=witnesses[i]
  local q,head,d=x.q,x.head,x.d
  x.q,x.head=nil,nil
  if taken>=5 then
   if trace then trace(q.ent,'crowd','friend','budget','distance',d) end
  elseif s>.6 and d<350 or clear(head,at) then
   if Life.Happen(q.ent,'friend',s*clamp(1.15-d/800,.3,1),{by=p.ent,from=IsValid(from) and from or nil,dir=(head-at):GetNormalized()}) then
    taken=taken+1 q.caredAt=now+math.Rand(1.6,2.8)
    if trace then trace(q.ent,'crowd','friend','admitted','distance',d,'order',taken) end
    if taken==2 and recent and n-i>3 then
     -- The already considered prefix sorts ahead of every untried row.
     for j=1,i do witnesses[j].last=-math.huge end
     table.sort(witnesses,waitingWitness)
    end
   end
  elseif trace then trace(q.ent,'crowd','friend','occluded','distance',d) end
 end
 for i=n,1,-1 do witnesses[i]=nil end
end
-- A noise at a place, for all who hear it.
function Life.Bang(pos,s,by)
 for _,p in pairs(cast) do
  local head=headOf(p) local d=head:Distance(pos)
  local reach=500+1500*s
  if d<reach and by~=p.ent then
   Life.Happen(p.ent,'bang',s*(1-d/reach)^.7,{pos=pos,by=IsValid(by) and by:IsPlayer() and by or nil,dir=(head-pos):GetNormalized()})
  end
 end
end
-- Something heavy comes down beside somebody: into the water (the engine says when it rises on an entity, whose velocity is still on it) or
-- on the floor (the sound of a hard blow: heard). She starts, then she looks there. One look at those near for each; the nearest few; and a
-- pause for each of them: a pile that comes down, or a fight, makes nobody twitch. Whoever is dying, dead, asleep, dancing, posed or moved
-- by the active ragdoll is left alone. Both signs come out of the physics' own callbacks, where nothing may be moved: what follows waits
-- until they are done. Returns whether it was one.
Life.CRASH={least=.35,most=4,pause=4.5,near=150,far=420}
local crashAt,beside=0,{}
local function crashed(at,s,thing,wet)
 local C,now=Life.CRASH,CurTime()
 local reach,n=C.near+C.far*s,0
 for ent,p in pairs(cast) do
  if ent~=thing and IsValid(ent) and p.m.state=='awake' and p.kind~='player' and p.rest~='lifeless' and not (p.driven or p.dancing or p.still) and now>=(p.crashAt or 0) then
   local d=(p.head or ent:WorldSpaceCenter()):Distance(at)
   if d<reach and (n<C.most or d<beside[n].d) then
    if n<C.most then n=n+1 beside[n]=beside[n] or {} end
    local i=n while i>1 and beside[i-1].d>d do beside[i].p,beside[i].d=beside[i-1].p,beside[i-1].d i=i-1 end
    beside[i].p,beside[i].d=p,d
   end
  end
 end
 for i=1,n do
  local p,d=beside[i].p,beside[i].d beside[i].p=nil
  local head=p.head or p.ent:WorldSpaceCenter()
  p.crashAt=now+C.pause*math.Rand(.8,1.5)
  Life.Happen(p.ent,'bang',s*(1-d/reach)^.5*(clear(head,at+Vector(0,0,30)) and 1 or .6),{pos=at,crash=true,dir=(head-at):GetNormalized()})
  -- (And drops in her face.)
  if wet and d<170 then K.Do(p.m,now+math.Rand(.28,.5),{ev='blink',s=1,tag='start'}) end
 end
 if n>0 then flush() end
end
function Life.Crash(at,mass,fast,thing,wet)
 local now=CurTime()
 if fast<140 or now<crashAt or number('feeling')==0 then return false end
 -- By its momentum: a crate from a man's height .45, a fridge from two metres .75, a tin never.
 local s=clamp((math.log10(max(1,mass*fast))-3.5)/1.3,0,1)*clamp((fast-90)/150,0,1)
 if s<Life.CRASH.least then return false end
 crashAt=now+.25
 timer.Simple(0,function() if Life.going then crashed(at,s,thing,wet) end end)
 return true
end
local function splashes(ent,old,new)
 local p=cast[ent]
 if p and old~=new then p.nextStep,p.nextAt=0,0 end
 if old~=0 or new==0 or not IsValid(ent) then return end
 local ph=ent:GetPhysicsObject()
 local body=ent:IsPlayer() or ent:IsNPC() or ent:IsRagdoll()
 local v=not body and IsValid(ph) and ph:GetVelocity() or ent:GetVelocity()
 Life.Crash(ent:WorldSpaceCenter(),body and 75 or IsValid(ph) and ph:GetMass() or 0,max(-v.z,.5*v:Length()),ent,true)
end
-- A shot: a start for whoever it passes close by, a noise for the rest.
local function shot(shooter,data)
 local tr=istable(data) and data.Trace if not tr then return end
 local now=CurTime()
 local from,to=tr.StartPos,tr.HitPos
 local way=to-from local length=way:Length() if length<1 then return end
 way=way/length
 for ent,p in pairs(cast) do
  if ent~=shooter and tr.Entity~=ent and person(tr.Entity)~=p and now>=(p.shotAt or 0) and p.rest~='lifeless' then
   local head=p.head or ent:WorldSpaceCenter()
   local along=(head-from):Dot(way)
   local off=head-(from+way*clamp(along,0,length)) local d=off:Length()
   if along>0 and along<length+30 and d<52 then
    p.shotAt=now+.13
    Life.Happen(ent,'miss',clamp(1.05-d/70,.35,1),{by=IsValid(shooter) and (shooter:IsPlayer() or shooter:IsNPC()) and shooter or nil,dir=off:GetNormalized()})
   else
    local near=head:Distance(from)
    if near<620 then
     p.shotAt=now+.16
     Life.Happen(ent,'startle',(1-near/620)*.62,{pos=from,by=IsValid(shooter) and shooter:IsPlayer() and shooter or nil,dir=(head-from):GetNormalized()})
    end
   end
  end
 end
end
-- What a body meets: strength from the speed. The hardest of a tick counts, told when the physics are done.
local struck={}
Life.FALLS=80
-- Somebody who does not feel it comes down with a leg or a hand first: her trunk still falls then, and what it strikes with may be too soft to be a
-- blow of its own. When it has come to rest on the ground it has landed, by the speed it had. One for each fall.
local coming={}
function R.ClearContacts(p)
 p.hitGroup=nil
 struck[p],hurting[p],p.releasePending=nil,nil,nil
 if coming[p] then
  coming[p]=nil
  if next(coming)==nil then hook.Remove('Tick','MMDHL.LifeFalls') end
 end
end
local function arrives()
 local now=CurTime()
 for p,c in pairs(coming) do
  local ph=R.CurrentContact(p,c) and p.ent:IsRagdoll() and p.ent:GetPhysicsObjectNum(2)
  if not IsValid(ph) or not K.Absent(p.m) or p.heldBy or now>c.till or (p.trunkAt or 0)>=c.at then coming[p]=nil
  else
   local v=-ph:GetVelocity().z c.v=max(c.v,v)
   if v<.4*c.v then coming[p]=nil if heightOver(ph:GetPos())<18 then p.trunkAt=now Life.Happen(p.ent,'land',clamp(.06+(c.v-Life.FALLS)/520,.06,1),{part='chest',bone=bones(p)[2]}) flush() end end
  end
 end
 if next(coming)==nil then hook.Remove('Tick','MMDHL.LifeFalls') end
end
local function land()
 for p,hit in pairs(struck) do
  struck[p]=nil
  if hit.s>=.05 and R.CurrentContact(p,hit) then
   -- Carry the body index across a real handoff, never an old physics handle.
   local bone=hit.index and bones(p)[hit.index]
   p.falling=nil
   local part,at=Life.PartOf(bones(p),bone) if at==4 or at==8 then part='chest' end
   if K.Absent(p.m) then
    if part=='chest' or part=='belly' then p.trunkAt=CurTime()
    elseif not p.heldBy and not coming[p] then
     local ph=p.ent:IsRagdoll() and p.ent:GetPhysicsObjectNum(2) local v=IsValid(ph) and -ph:GetVelocity().z or 0
     if v>100 then if next(coming)==nil then hook.Add('Tick','MMDHL.LifeFalls',arrives) end coming[p]=R.Contact(p,{v=v,at=CurTime(),till=CurTime()+.9}) end
    end
   end
   -- Sustained loads have their own onset in the burden layer.
   Life.Happen(p.ent,'land',hit.s,{bone=bone,part=part,by=IsValid(hit.by) and not hit.by:IsWorld() and hit.by or nil})
   if hit.s>.45 then Life.Care(p,hit.s*.7,nil) end
  end
 end
 flush()
end
function Life.Impact(ent,phys,speed,other,data)
 local p=cast[ent]
 if not p or other==ent or phys~=nil and not IsValid(phys) then return end
 -- (Something has come against her that may stay and lie on her: that is asked for the next two seconds; bearing.)
 if IsValid(other) and not other:IsWorld() and not other:IsPlayer() then p.leans=CurTime()+2 end
 if data and speed>=150 and mmdhl.Landing.Plain(p,data) then return end
 -- (It hurts somebody from 150 units a second on, a fall of a hand's length more than knee height. Out of somebody who does not feel it air is
 -- pressed by less: from the height of a foot. What her own limb strikes when a shot jerks it is none.)
 local absent=K.Absent(p.m)
 if absent and (IsValid(p.movedBy) and (not IsValid(other) or other:IsWorld() or other==p.movedBy)
     or speed<150 and CurTime()<(p.setDown or 0)) then return end
 if speed<(absent and Life.FALLS or 150) or absent and speed<150 and CurTime()-(p.m.last.hit or -9)<.7 then return end
 local s=absent and clamp(.06+(speed-Life.FALLS)/520,0,1) or clamp((speed-150)/650,0,1)
 local hit=struck[p]
 if not hit or not R.SameContact(p,hit) then
  if next(struck)==nil then timer.Simple(0,land) end
  hit=R.Contact(p,{s=-1}) struck[p]=hit
 end
 if s>hit.s then
  hit.s,hit.by,hit.index=s,other,ent:IsRagdoll() and mmdhl.Landing.Index(ent,phys) or nil
 end
end
function Life.Collided(ent,data)
 local other=data.HitEntity
 if other==ent then return end
 if (not IsValid(other) or other:IsWorld()) and mmdhl.Landing.Quiet(data) then return end
 local into=mmdhl.Landing.Speed(data)
 if into>=Life.FALLS then Life.Impact(ent,data.PhysObject,into,other,data) end
end
local function liveGrip(p,ply)
 if not R.Selectable(ply) then return false end
 if p.kind=='body' then return R.Current(p) end
 return R.Selectable(p.ent)
end
local function grab(ply,ent)
 local p=cast[ent]
 if not p then Life.Notice({ent=ent,kind='thing',by=ply},2.5) return end
 local active=mmdhl.active
 if p.driven and not (active and active.LooseLife and active.LooseLife(ent)) then return end
 if not liveGrip(p,ply) then return end
 local tr=ply:GetEyeTrace()
 local body=tr and tr.Entity==ent and ent:IsRagdoll() and tr.PhysicsBone or nil
 if not B.Chain(body) then body=nil end
 if p.heldBy==ply and p.movedBy==ply and p.heldBody==body and p.touchedAt==CurTime() then return end
 local flight=p.landing
 if not p.driven and R.PendingDamage(p) then
  if flight and flight.settling then return end
  local mind,gen,serial=p.m,p.generation,p.gripSerial
  R.ResolveDamage(p,CurTime())
  -- A faint or death still permits a physical hold. A callback that
  -- rebound the actor or installed a newer grip owns the result instead.
  if not R.Selectable(ply) or p.ent~=ent or p.m~=mind or p.generation~=gen or p.driven
     or p.gripSerial~=serial or flight and p.landing~=flight or not R.Current(p) then return end
 end
 if p.heldBy or p.movedBy or p.b.gripped then endGrip(p) end
 p.gripSerial=(p.gripSerial or 0)+1
 p.heldBody,p.facts.gripped=body,B.LIMB[body]
 B.Grip(p.b,body)
 p.releasePending=nil
 p.heldBy,p.movedBy=ply,ply p.falling=nil p.touchedAt=CurTime()
 if K.Absent(p.m) then
  -- Do not deliver an earlier, queued landing as a consequence of picking the body up.
  coming[p],struck[p]=nil,nil
  if next(coming)==nil then hook.Remove('Tick','MMDHL.LifeFalls') end
  if p.b.on then B.Rest(p.b) end
  p.directUntil,p.waitingTill=nil,nil
  return
 end
 Life.Happen(ent,'lift',.45,{by=ply})
end
local function letGo(ply,ent)
 local p=cast[ent]
 if not p then
  -- Something that flies past them.
  local ph=IsValid(ent) and ent:GetPhysicsObject()
  if IsValid(ph) and ph:GetVelocity():Length()>380 then Life.Watch(ent,ply) end
  return
 end
 if p.movedBy==ply then
  -- A retired holder or NPC cannot start a flight, nor a landing that is
  -- just being decided. Clear only the chain that belonged to this drop,
  -- including after a damage callback.
  if not liveGrip(p,ply) then endGrip(p) return end
  local serial=p.gripSerial
  if mmdhl.Landing.Release(nil,p,ply)==false then
   if p.gripSerial==serial and p.movedBy==ply then endGrip(p) end
   return
  end
  p.touchedAt=CurTime() p.setDown=p.touchedAt+.12 p.toolsAt=0
 elseif p.heldBy~=ply then return end
 local silent,chain=p.heldBy~=ply or K.Absent(p.m),B.Chain(p.heldBody)
 endGrip(p)
 if silent then return end
 local release=R.Contact(p,{serial=p.gripSerial})
 p.releasePending=release
 timer.Simple(0,function()
  if p.releasePending~=release then return end
  p.releasePending=nil
  if p.gripSerial~=release.serial or not R.CurrentContact(p,release) or p.ent~=ent or p.driven or carried(p) or K.Absent(p.m) then return end
  p.toolsAt=0 tools(p,CurTime())
  if p.frozen then Life.Happen(ent,'release',.25,{by=ply,quiet=true,releasedChain=chain}) return end
  local mid=ent:WorldSpaceCenter() local h=heightOver(mid)-(ent:IsRagdoll() and 0 or 26)
  local root=rootOf(p) local speed=root and root:GetVelocity():Length() or 0
  if h<42 and speed<170 then Life.Happen(ent,'release',clamp(p.m.strain+.3,.3,1),{by=ply,releasedChain=chain})
  else p.falling=CurTime() Life.Happen(ent,'drop',clamp((h-20)/200+speed/900,.25,1),{by=ply,releasedChain=chain}) end
  flush()
 end)
end
-- A thing thrown: whoever it comes close to starts.
local flying={}
function Life.Watch(ent,by) if #flying<6 then flying[#flying+1]={ent=ent,by=by,till=CurTime()+2.5,met={}} Life.Notice({ent=ent,kind='thing',by=by},2) end end
local function fly()
 local now=CurTime()
 for i=#flying,1,-1 do
  local f=flying[i]
  local ph=IsValid(f.ent) and f.ent:GetPhysicsObject()
  if now>f.till or not IsValid(ph) then table.remove(flying,i)
  else
   local v,at=ph:GetVelocity(),f.ent:WorldSpaceCenter() local speed=v:Length()
   if speed>260 then
    for ent,p in pairs(cast) do
     if not f.met[p] and ent~=f.ent then
      local head=p.head or ent:WorldSpaceCenter()
      if head:Distance(at+v*.08)<115 then f.met[p]=true Life.Happen(ent,'miss',clamp(speed/1100,.35,1),{by=IsValid(f.by) and f.by or nil,dir=(head-at):GetNormalized()}) end
     end
    end
   end
  end
 end
end
-- What a player's own gesture is to them.
local TAUNT={}
for how,names in pairs({wave={'ACT_GMOD_GESTURE_WAVE','ACT_GMOD_GESTURE_BECON'},laugh={'ACT_GMOD_TAUNT_LAUGH'},dance={'ACT_GMOD_TAUNT_DANCE','ACT_GMOD_TAUNT_MUSCLE','ACT_GMOD_TAUNT_ROBOT'}}) do
 for _,name in ipairs(names) do if _G[name] then TAUNT[_G[name]]=how end end
end
local greeted={}
local function greets(ply,s,range,how,kind)
 local eye,aim=ply:EyePos(),ply:GetAimVector()
 local n,meant,best=0,nil,nil
 for ent,p in pairs(cast) do
  if ent~=ply then
   local head=headOf(p) local to=head-eye local d=to:Length() local off=aim:Dot(to/max(d,1))
   if d<range and (kind=='dance' or off>.5) and clear(eye,head) then
    n=n+1 greeted[n]=ent
    -- Meant is who stands nearest to the middle of the view, of two alike the nearer one.
    local score=off-d/range*.12 if not best or score>best then best,meant=score,p end
   end
  end
 end
 if meant and kind~='dance' then Life.Asks(meant) end
 for i=1,n do local ent=greeted[i] greeted[i]=nil if cast[ent] then Life.Happen(ent,kind or 'greet',s,{by=ply,how=how}) end end
end
-- Use at arm's length reaches only the person under the crosshair. A temporary faint can end early.
-- Someone still conscious after a fatal hit can acknowledge a visitor without moving either deadline.
local function checkOn(p,ply,now)
 local m=p.m
 if p.rest=='lifeless' or p.still or p.dancing or p.driven or p.heldBy or p.movedBy and IsValid(p.movedBy)
    or p.ent.MMDHLBeforeFace or not p.ent:IsRagdoll() or m.water or p.facts.under or p.facts.mouth
    or ply.KeyDown and ply:KeyDown(IN_ATTACK) or not Life.MayAsk(ply,p.ent) then return end
 local hand=L.Upper(m)
 local left=hand=='L' or not hand and nearer(p.ent,'hand',ply:EyePos())
 if m.state=='out' and m.faint and m.faint.settled and not m.faint.helper and now<m.outTill then
  m.faint.helper=ply
  m.outTill=min(m.outTill,now+1.3)
  if number('twitch')>0 then K.Do(m,now+.17,{ev='nerve',shows='hand',left=left,s=.32,tag='faint'}) end
 elseif m.state=='dying' and m.plan and m.plan.stage=='holds' and not m.plan.release and m.plan.t3-now>3.6 then
  -- A short return of eye contact and a squeeze of the free hand. No healing, and no extra time.
  local seconds=min(2.1,m.plan.t3-now-1.5)
  look(p,{ent=ply,kind='visitor',interest=.75,key=ply},seconds,now)
  m.plan.look=max(m.plan.look or 0,now+seconds)
  K.Do(m,now+.23,{ev='blink',s=.38,tag='dying'})
  K.Do(m,now+.64,{ev='nerve',shows='hand',left=left,s=.30,tag='dying'})
 else return end
 p.nextAt,p.nextStep,p.usedAt=0,0,now+3.5
end
local function used(ply,key)
 if key~=IN_USE then return end
 local tr=util.TraceLine({start=ply:EyePos(),endpos=ply:EyePos()+ply:GetAimVector()*96,filter=ply,mask=MASK_SHOT})
 local p=IsValid(tr.Entity) and cast[tr.Entity]
 -- (Somebody drowned: a hand on her chest.)
 if p and p.m.water and p.m.water.gone then
  if p.still or p.dancing or p.m.terminal or p.heldBy or not p.facts.supported or p.facts.mouth or p.facts.blocked
    or tr.PhysicsBone~=nil and tr.PhysicsBone~=1 and tr.PhysicsBone~=2
    or ply.KeyDown and ply:KeyDown(IN_ATTACK) or not Life.MayAsk(ply,tr.Entity) then return end
  local eyes,front,upward=headOf(p)
  if CurTime()>=(p.usedAt or 0) and not Life.water.Airway(p,eyes,front,upward) then
   p.usedAt=CurTime()+.3 Life.Happen(tr.Entity,'pump',1,{by=ply}) flush()
  end
  return
 end
 if p and (p.m.state=='dying' or p.m.state=='out') then
  if CurTime()>=(p.usedAt or 0) then checkOn(p,ply,CurTime()) end
  return
 end
 if p and CurTime()>=(p.usedAt or 0) then p.usedAt=CurTime()+1.2 Life.Asks(p) Life.Happen(tr.Entity,p.m.state=='asleep' and 'touch' or 'greet',.7,{by=ply}) flush() end
end
local loudAt=0
-- This is the only stock voice decision. Preserve unknown lines, alerts, custom NPCs
-- and player chat. Body contact eligibility says nothing about voice availability.
local function stockCry(d)
 local ent=d.Entity
 local p=IsValid(ent) and person(ent)
 local body=mmdhl.bodySound
 if not p or p.rest=='lifeless' or not body or not body.MatchStock then return false end
 local row,prefix,width,value=body.MatchStock(d)
 if not row then
  if Life.Trace and ((tonumber(d.SentenceIndex) or -1)>=0 or (d.SoundName or ''):find('vo/',1,true)) then
   Life.Trace(ent,'voice','stock','unknown_kept')
  end
  return false
 end
 local mode=number(row.pain and 'stock_injury' or 'stock_speech')
 local m,now=p.m,CurTime()
 if m.manualSleep or m.manualPassive or m.terminal then return true end
 -- A reliable stock offer can precede this tick's ordinary hit message. Match
 -- the exact reservation, also when another actor uses the same take.
 local pending,slot
 if row.pain and mode~=2 and K.PAIN[m.spokeMoment] then
  for i=#out,1,-1 do
   local e=out[i]
   if e.speaker==p and e.mind==m and e.booked==m.spokeAt and e.bookedTill==m.spokeTill
    and e.v==m.spokeMoment and e.dice==p.lastVoiceDice then pending,slot=e,i break end
  end
 end
 local function decide(replaced,reason)
  if Life.Trace then Life.Trace(ent,'voice',row.moment,reason,'stock',row.code,'mode',mode,'suppress',replaced) end
  if row.pain and mode~=2 then
   -- Stock pain can precede or follow PostEntityTakeDamage. Keep one voice for this
   -- hit, including when a guest without the package needs the original.
   if pending and reason~='stock_special' then
    -- Preserve the booking when the reliable message now owns the cue.
    -- Otherwise the game kept its own sound. No duplicate in either case.
    if not replaced then Delivery.cancel(pending,'stock_kept') end
    pending.speaker,pending.v,pending.vs,pending.dice,pending.rank=nil,nil,nil,nil,nil
    if not (pending.ev or pending.hands or pending.air or pending.phase or pending.dir or pending.bone) then table.remove(out,slot) end
   end
   K.Drop(m,'cry')
   m.stockPainUntil=now+.32
  end
  return replaced
 end
 if mode==0 then return decide(false,'stock_selected') end
 if mode==2 then return decide(true,'stock_muted') end
 if not p.voice or p.voice=='none' or Life.VoiceIndex(p.voice)==0 then return decide(false,'stock_unassigned') end
 if p.dancing or p.posed or m.lungs and m.lungs.covered or m.state~='awake' and not (row.pain and m.state=='dying') then return decide(false,'stock_stage') end
 if not body.EveryVoice(row.sentence) then return decide(false,'stock_guest') end
 if bit.band(d.Flags or 0,7)~=0 or (d.SoundTime or 0)>now or (d.Volume or 1)<=0 then return decide(false,'stock_special') end
 local v,vs=row.moment,row.pain and .65 or .4
 local reuse=row.pain and K.PAIN[m.spokeMoment] and now<m.spokeTill or false
 if reuse then
  v=m.spokeMoment
  if pending then vs=pending.vs or .5 end
 elseif row.pain then
  -- Preserve the actual cue and its strength where the damage handler ran first.
  for _,act in ipairs(m.queue) do if act.tag=='cry' and K.PAIN[act.v] then v,vs=act.v,act.vs or vs break end end
 end
 local voices=mmdhl.lifeVoices
 -- A denied request must not draw a take. Only a successful offer can
 -- retain the social cooldowns reserved by MaySpeak.
 local quiet,own,scaled=m.quietTill,m.ownTill,m.ownScaled
 if not reuse then
  local allowed,why=K.MaySpeak(m,now,v)
  if not allowed then return decide(false,'stock_'..why) end
 end
 local dice=reuse and p.lastVoiceDice or diceFor(p,v)
 local clip=voices and voices.Clip and voices.Clip(p.voice,v,dice)
 local valid=clip and clip.path and clip.seconds and clip.seconds>0
 local ok,offered
 if valid then ok,offered=pcall(body.Offer,d,p.ent,row,prefix,width,value,v,dice,vs,reuse) end
 if not ok or not offered then
  if not reuse then m.quietTill,m.ownTill,m.ownScaled=quiet,own,scaled end
  return decide(false,valid and 'stock_send_failed' or 'stock_no_take')
 end
 if not reuse then
  p.lastVoiceDice=dice
  K.Spoke(m,now,v,clip.seconds*100/K.Pitch(dice,clip))
 end
 return decide(true,reuse and 'stock_already_playing' or 'stock_offered')
end
Life.StockCry=stockCry
-- Explicit requests from an add-on still pass the same class and availability checks.
function Life.Line(ent,name) return stockCry({Entity=ent,SoundName=name}) end
local function words(d)
 local ent=d.Entity local p=IsValid(ent) and person(ent)
 if not p or p.rest=='lifeless' or p.m.state~='awake' then return end
 local name=(d.SoundName or ''):gsub('^[^%w]+','')
 local path=name:lower()
 if not path:find('^vo/') and not path:find('^npc/[%w_]+/vo/') then return end
 local seconds=SoundDuration and tonumber(SoundDuration(name)) or 0
 if seconds<.15 or seconds>30 then return end
 seconds=seconds*100/clamp(d.Pitch or 100,50,200)
 local now=CurTime()
 K.Words(p.m,now,seconds)
 -- The engine is already speaking. Only its mouth cue competes for a packet.
 Delivery.queue({ent=p.ent,v='words',vs=clamp(d.Volume or 1,0,1),dice=min(4095,floor(seconds*50+.5)),seed=L.CueSeed(p.m,'words')},p)
end
Life.Words=words
local function heard(d)
 if stockCry(d) then return false end
 words(d)
 -- Loud sounds of the world: an explosion makes them start, a crash or a door makes them look.
 local now=CurTime()
 if now<loudAt or (d.SoundLevel or 0)<75 or (d.Volume or 1)<.35 then return end
 local name=d.SoundName or ''
 local ent=d.Entity
 local at=d.Pos or IsValid(ent) and ent:WorldSpaceCenter()
 if not at then return end
 if name:find('explo',1,true) then loudAt=now+.12 Life.Bang(at,.95,nil) return end
 if IsValid(ent) and (cast[ent] or ent:IsPlayer() or ent:IsWeapon()) then return end
 -- (A hard blow is as loud as its speed: full at 320 units a second. Not a bullet's, not what slides.)
 if IsValid(ent) and name:find('physics/',1,true) and name:find('impact',1,true) and not name:find('bullet',1,true) then
  local ph=ent:GetPhysicsObject()
  if IsValid(ph) and Life.Crash(at,ph:GetMass(),320*math.sqrt(clamp(d.Volume or 0,0,1)),ent) then loudAt=now+.35 end
 end
 if d.SoundLevel>=80 then loudAt=now+.35 Life.Notice({pos=at,kind='sound'},1.6) end
end
local hooks={
 MMDHLCharacterAppeared=function(ent,who) Life.Come(ent,who) end,
 MMDHLCharacterChanged=function(ent,who,was)
  Life.Come(ent,who)
  -- One of them begins to dance: those near her turn to look.
  if who.dancing and not (was and was.dancing) and cast[ent] then
   local at=headOf(cast[ent])
   for other,q in pairs(cast) do if other~=ent and not q.dancing then local head=headOf(q) if head:Distance(at)<700 and clear(head,at) then Life.Happen(other,'dance',.8,{by=ent}) end end end
  end
 end,
 MMDHLCharacterGone=function(ent,who) if cast[ent] then leave(ent) end away[ent]=nil Life.CheckCast() end,
}
-- Who has somebody or something on her feels it (life_burden.lua).
local function burdened(ent,load)
 local p=cast[ent] if not p or not load or load.fresh==false then return end
 local body=load.pressBody or load.body or 0
 Life.Happen(ent,'press',clamp(load.mass/130,.3,1),{by=load.kind~='thing' and IsValid(load.by) and load.by or nil,
  bone=bones(p)[body],part=B.PART[body]})
 flush()
end
local events={
 MMDHLBurden=burdened,ScaleNPCDamage=R.HitGroup,PostEntityTakeDamage=hurt,PostEntityFireBullets=shot,
 -- A weapon is free to reuse its damage object for a genuinely new offer.
 EntityTakeDamage=R.Offer,
 OnPhysgunPickup=grab,PhysgunDrop=letGo,GravGunOnPickedUp=grab,GravGunOnDropped=letGo,OnPlayerPhysicsPickup=grab,OnPlayerPhysicsDrop=function(ply,ent) letGo(ply,ent) end,
 GravGunPunt=function(ply,ent) local p=cast[ent] if p then Life.Happen(ent,'drop',.6,{by=ply}) else Life.Watch(ent,ply) end end,
 KeyPress=used,EntityEmitSound=heard,OnEntityWaterLevelChanged=splashes,
 PlayerStartTaunt=function(ply,act,seconds)
  local how=TAUNT[act]
  if how=='dance' then greets(ply,.8,700,nil,'dance') Life.Notice({ent=ply,kind='dance',by=ply},clamp(tonumber(seconds) or 6,2,20)) else greets(ply,.8,520,how) end
  flush()
 end,
 OnNPCKilled=function(npc) local p=person(npc) if p then for _,q in pairs(cast) do if q~=p and q.m.state=='awake' then local head=headOf(q) if head:Distance(npc:WorldSpaceCenter())<700 and clear(head,npc:WorldSpaceCenter()+Vector(0,0,20)) then Life.Happen(q.ent,'loss',.8,{by=p.ent}) end end end end end,
 PlayerSay=function(ply) for _,p in pairs(cast) do p.spoke=p.spoke or {} p.spoke[ply]=CurTime() end end,
}
-- Anybody here: the timer and the game's hooks run. Nobody: nothing does.
function Life.Go()
 if Life.going then return end
 Life.going=true
 timer.Create('MMDHL.Life',Life.EVERY,0,function() turn() if flying[1] then fly() flush() end end)
 -- (From a zero timer: who comes may come inside one of these very events, and a hook added to an event while the game calls
 -- it can make the game leave another one out.)
 timer.Simple(0,function() if Life.going then for event,f in pairs(events) do hook.Add(event,'MMDHL.Life',f) end end end)
end
function Life.Rest()
 if not Life.going then return end
 Life.going=nil
 L.Rank(movers,0) movers.pressure=nil
 for i=#due,1,-1 do due[i]=nil end
 timer.Remove('MMDHL.Life')
 for event in pairs(events) do hook.Remove(event,'MMDHL.Life') end
 hook.Remove('Tick','MMDHL.LifeTurn') for p in pairs(turning) do turning[p]=nil end
 hook.Remove('Tick','MMDHL.LifeSwim') for p in pairs(swimmers) do swimmers[p]=nil end
 hook.Remove('Tick','MMDHL.LifeFalls') for p in pairs(coming) do coming[p]=nil end
 for i=#things,1,-1 do things[i]=nil end for i=#flying,1,-1 do flying[i]=nil end for i=#out,1,-1 do out[i]=nil end
 for k in pairs(hurting) do hurting[k]=nil end for k in pairs(struck) do struck[k]=nil end
end
-- Only the served cast needs timers and hit hooks. A hidden NPC and its stand-in
-- may exchange places in this tick. Let the exchange finish before draining events.
local function checkRest()
 Life.restPending=nil
 if not next(cast) then Life.Rest() end
end
function Life.CheckCast()
 if next(cast) then Life.Go()
 elseif Life.going and not Life.restPending then
  if not mmdhl.AnyCharacter() then Life.Rest()
  else Life.restPending=true timer.Simple(0,checkRest) end
 end
end
function Life.Come(ent,who) settle(ent,who) Life.CheckCast() end
function Life.Recast()
 if not Life.active then return end
 for ent,who in pairs(mmdhl.Characters()) do settle(ent,who) end
 Life.CheckCast()
end
Life.parts[#Life.parts+1]={
 on=function()
  for event,f in pairs(hooks) do hook.Add(event,'MMDHL.Life',f) end
  if mmdhl.AnyCharacter() then Life.Recast() end
 end,
 off=function()
  for event in pairs(hooks) do hook.Remove(event,'MMDHL.Life') end
  -- Resolve accepted injuries before Rest discards the pending batch.
  -- Do not start a hit reaction or a new carrier while shutting down.
  for _,p in pairs(cast) do
   if hurting[p] or p.landing and p.landing.pending then R.ResolveDamage(p,CurTime(),false,true) end
  end
  Life.Rest()
  for ent,p in pairs(cast) do
   if p.kind=='ragdoll' or p.kind=='npc' or p.kind=='body' then store(p) end
   leave(ent) if IsValid(ent) then Life.Tell(ent,false) end
  end
  for ent in pairs(away) do away[ent]=nil end
 end}

-- The page and the right-click menu ask: the host, an admin, or whoever may touch the character -----------------------------------
local asks=setmetatable({},{__mode='k'})
function Life.MayAsk(ply,ent)
 if not IsValid(ply) or not IsValid(ent) or not cast[ent] then return false end
 if ent==ply or ply:IsListenServerHost() or ply:IsAdmin() then return true end
 if ent:IsPlayer() or ply:EyePos():Distance(ent:WorldSpaceCenter())>1600 then return false end
 return gamemode.Call('CanProperty',ply,'mmdhl_life',ent)~=false and (not ent.CPPICanTool or ent:CPPICanTool(ply,'mmdhl_life')~=false)
end
local function allowedNow(p,ply,ent,token)
 -- The first property check can already have handed this carrier to a
 -- different NPC. Never authorize that replacement with the old request.
 local selection=p.selection
 return p.ent==ent and R.Current(p,token) and Life.MayAsk(ply,ent)
    and p.ent==ent and p.selection==selection and R.Selectable(ent) and (ent:IsPlayer() or R.MayChange(p,ply))
end
local function asked(ply,ent,what,value,token)
 local p=cast[ent]
 if not (p and Life.ASK_AT[what] and allowedNow(p,ply,ent,token)) then return false end
 if hurting[p] or p.landing and p.landing.pending then
  -- Damage callbacks can change ownership or tool permission without
  -- changing the selection. Keep the injury, then check the request anew.
  if not R.SettleChoice(p,CurTime()) or not allowedNow(p,ply,ent,token) then return false end
 end
 local now=CurTime()
 local by=ent~=ply and ply or nil
 if what=='startle' then Life.Happen(ent,'startle',.8,{by=by,dir=by and (ent:GetPos()-ply:GetPos()):GetNormalized() or nil})
 elseif what=='greet' then Life.Asks(p) Life.Happen(ent,'greet',.8,{by=by})
 elseif what=='photo' then Life.Asks(p) Life.Happen(ent,'photo',.8,{by=by})
 elseif what=='hurt' then
  local bone=bones(p)[math.random(0,1)==0 and 5 or 9]
  Life.Happen(ent,'hit',.32,{bone=bone,dir=ply:GetAimVector()}) Life.Care(p,.4,nil)
 elseif what=='calm' then
  local m=p.m
  if m.state~='awake' or p.rest=='lifeless' then return false end
  m.fear,m.wary,m.sad,m.anger,m.tearful,m.peak=0,0,0,0,0,0
  Life.Happen(ent,'sigh',.5)
 elseif what=='temper' or what=='voice' then
  value=value~='' and value or nil
  -- The host and admins choose for the model, for good; anybody else for this one character.
  if ply:IsListenServerHost() or ply:IsAdmin() then Life.Choose(p.asset,what,value,ply)
  elseif value==nil or what=='temper' and K.TemperIndex(value) or what=='voice' and (value=='none' or Life.VoiceIndex(value)>0) then p.want[what]=value Life.Dress(p) store(p) end
 else
  if ent:IsPlayer() then return false end
  if what=='awake' or what=='lifeless' then
   if not R.Independent(p) or p.driven then return false end
   if what=='lifeless' and (p.m.state=='dead' or p.rest=='lifeless') then return false end
   if what=='awake' and token and not (p.rest=='lifeless' or p.m.plan or p.m.state=='dead') then return false end
   if not Life.SetRest(p,what) then return false end
  elseif not R.Change(p,what,now) then return false end
  publish(p,now)
 end
 flush()
 return true
end
Life.Asked=asked
net.Receive(Life.NET_ASK,function(bits,ply)
 -- Zero isn't a verb. The version advertisement carries no entity or
 -- player-supplied state and only selects this connection's output format.
 if bits==8 then
  if net.ReadUInt(4)==0 and net.ReadUInt(4)==1 and IsValid(ply) and ply:IsPlayer() then
   R.listeners[ply]=ply.GetCreationID and ply:GetCreationID() or true
  end
  return
 end
 if bits and bits<25 then return end
 local a=asks[ply] local now=CurTime()
 if not a then a={n=8,at=now} asks[ply]=a end
 a.n=min(8,a.n+(now-a.at)*4) a.at=now
 if a.n<1 then return end a.n=a.n-1
 local id,ent,value=net.ReadUInt(4),net.ReadEntity(),net.ReadString()
 if not Life.active or #value>32 or not IsValid(ent) or ent:IsPlayer() and ent~=ply then return end
 local what,token
 if id==Life.BOUND then
  if net.BytesLeft then local _,bits=net.BytesLeft() if bits and bits<35 then return end end
  what,token=Life.ASKS[net.ReadUInt(4)],net.ReadUInt(31)
  if not what or token<=0 then return end
 else
  -- A legacy preview still works. No unbound request can impose a state,
  -- change a profile or turn a stale prop index into someone's new character.
  what=Life.ASKS[id]
  if what~='greet' and what~='startle' and what~='photo' then return end
 end
 if not Life.MayAsk(ply,ent) then return end
 asked(ply,ent,what,value,token)
end)
