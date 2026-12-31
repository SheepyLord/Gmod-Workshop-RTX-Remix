-- Life and feelings of imported characters: what Enhanced Entity Animation and Expression Response (EEER, the same
-- author's Workshop add-on) does for the game's models, built into the Model Hotloader for its own characters alone and
-- written anew for them. A character breathes, blinks and looks at things; what happens to her becomes a feeling that
-- shows in her face, her voice, her hands and, with the dynamic joints on, in a ragdoll's body, and that fades again.
--
-- Who does what:
--  life_model.lua   the mind: arithmetic only (both realms)
--  life_body.lua    what a ragdoll's muscles want: arithmetic only (both realms; anatomy.lua's joints ask it)
--  life.lua         this file: settings, who is served, whose a character is (Life.Owns), what goes over the net
--  life_last.lua    the last moments and what is left of her afterwards: arithmetic only (both realms)
--  life_drown.lua   under water: air, waves of fighting for it, the last gulp, coming back: arithmetic only (both realms)
--  life_burden.lua  what bears on a ragdoll: somebody who stands on her, a crate (server)
--  life_strain.lua  sustained resistance of the actual joint pose (server)
--  life_pairs.lua   one free hand after a physical contact (server)
--  life_server.lua  the facts: hits, noises, hands, water, people; keeps the minds and tells the clients
--  life_client.lua  gives each character's feelings, looks and events to the natives (life.hpp), which make the motion:
--                   nothing of it runs once a frame in Lua
--  life_voice.lua   whose voice says what, and the lips
--  life_eeer.lua    peace with the Workshop's EEER
--  life_ui.lua      the settings: a sub-tab of the library's Physics & Performance tab, and the Utilities page
-- While the switch (mmdhl_life) is off, or while there is no character, no hook, timer or message of it exists.
mmdhl=mmdhl or {}
mmdhl.life=mmdhl.life or {}
local Life=mmdhl.life
Life.VERSION=1
Life.AIR='MMDHLLifeAir'
include('mmdhl/life_model.lua')
if not mmdhl.Landing then include('mmdhl/life_landing.lua') end
include('mmdhl/life_body.lua')
include('mmdhl/life_last.lua')
include('mmdhl/life_drown.lua')
local K=Life.model
-- The host's settings (replicated): {console variable, default, min, max, help}.
Life.SETTINGS={
 {'mmdhl_life','1',0,1,'Life and feelings: 1 lets Model Hotloader characters breathe, look, feel and speak'},
 {'mmdhl_life_npcs','1',0,1,'Life and feelings: NPCs'},
 {'mmdhl_life_ragdolls','1',0,1,'Life and feelings: ragdolls'},
 {'mmdhl_life_players','1',0,1,'Life and feelings: players who wear a Model Hotloader character'},
 {'mmdhl_life_corpses','1',0,1,'Life and feelings: what a killed character leaves'},
 {'mmdhl_life_ragdoll_state','2',0,2,'Life and feelings: a ragdoll that is spawned is 0 awake, 1 asleep, 2 lifeless'},
 {'mmdhl_life_feeling','100',0,150,'Life and feelings: how strongly pain, fear and strain show, percent'},
 {'mmdhl_life_lasting','100',25,300,'Life and feelings: how long pain and fear last, percent'},
 {'mmdhl_life_lively','100',0,150,'Life and feelings: how much a character does by herself when nothing happens, percent'},
 {'mmdhl_life_muscles','1',0,1,'Life and feelings: ragdolls use their muscles (they flinch, hold their head, guard a wound); needs the dynamic ragdoll joints'},
 {'mmdhl_life_guns','1',0,1,'Life and feelings: characters are afraid of a weapon pointed at them'},
 {'mmdhl_life_dying','45',0,180,'Life and feelings: how long a character still holds on after a deadly hit, about so many seconds (0: not at all)'},
 {'mmdhl_life_out','35',0,120,'Life and feelings: how long she then lies there without a will of her own before she is dead, about so many seconds'},
 {'mmdhl_life_twitch','100',0,150,'Life and feelings: strength and frequency of twitches while unconscious or after death, percent (0 disables them)'},
 {'mmdhl_life_reactions','100',0,200,'Life and feelings: how much the dead still answer to what strikes them, percent (0: not at all)'},
 {'mmdhl_life_run_on','1',0,1,'Life and feelings: 1 lets whoever is killed while running make some steps more'},
 {'mmdhl_life_headshot','1',0,1,'Life and feelings: 1 lets a shot in the head end it at once, with stiff arms'},
 {'mmdhl_life_head_faint','15',0,100,'Chance to faint after a nonfatal head hit, percent (0 disables this)'},
 {'mmdhl_life_mortal','100',0,300,'Life and feelings: how much damage kills a ragdoll from the library (0: nothing does)'},
 {'mmdhl_life_drown','1',0,1,'Life and feelings: 1 lets a ragdoll drown whose face stays under water'},
 {'mmdhl_life_drown_hold','15',5,60,'Life and feelings: how long somebody under water can hold her breath, about so many seconds'},
 {'mmdhl_life_drown_back','30',0,120,'Life and feelings: how long somebody drowned can still be brought back, seconds (0: she only faints)'},
 {'mmdhl_life_float','100',0,200,'Life and feelings: how well ragdolls float, percent'},
 {'mmdhl_life_weight','100',50,300,'Life and feelings: what ragdolls weigh, percent of a body of their size'},
 {'mmdhl_life_passive_after','0',0,10000,'Ragdoll damage before voluntary reactions stop, independent of mortality (0 keeps the normal stages)'},
 {'mmdhl_life_passive_cap','10',.1,1000,'Damage counted from each hit toward the passive threshold, at most'},
 {'mmdhl_life_quiet_chance','20',0,100,'Chance of a quieter sequence after a fatal injury, percent'},
 {'mmdhl_life_quiet_strength','75',0,100,'Movement in quieter sequences relative to other sequences, percent'},
 {'mmdhl_life_seed','0',0,65535,'Seed for newly created reaction sequences (0 random, saved characters keep their seed)'},
 {'mmdhl_life_moving_budget','6',1,20,'Maximum bodies moving under muscle control at once in stages 2-4'},
 {'mmdhl_life_passive_budget','4',1,20,'Maximum passive bodies within the moving body limit'},
 {'mmdhl_life_nerve_budget','4',1,20,'Maximum automatic nerve responses within the passive limit'},
 {'mmdhl_life_guard_wound','1',0,1,'Let injured characters reach toward a wound'},
 {'mmdhl_life_grip','1',0,1,'Finger reactions to injury, independent of weapon grips and manual poses'},
 {'mmdhl_life_organic','1',0,1,'Subtle motion of a body at rest'},
 {'mmdhl_life_death_stiff','1',0,1,'Brief tension before a normal fall after a fatal hit, separate from headshot reactions'},
 {'mmdhl_life_death_motion','1',0,1,'Allow an upright ragdoll to stumble as it falls'},
 {'mmdhl_life_reflex','1',0,1,'Occasional involuntary muscle contractions at rest'},
 {'mmdhl_life_composure','50',0,100,'How much hostile NPCs mask pain, sadness and fear with anger. Zero keeps the full response. 100 restores the previous combat expression.'},
 {'mmdhl_life_hit_refresh','600',0,1500,'Refresh the same hit expression within this many milliseconds (0 allows a new expression on each hit)'},
 {'mmdhl_life_hit_extend','1500',0,3000,'Maximum extension from repeated hits in milliseconds'},
 {'mmdhl_life_passive_face','1',0,1,'Facial response to contact during involuntary and passive stages'},
 {'mmdhl_life_passive_eyes','1',0,6,'Final gaze after death (0 off, 1 natural, 2 up, 3 freeze, 4 neutral, 5 random, 6 closed)'},
 {'mmdhl_life_passive_open','0',0,100,'Minimum final eyelid opening, percent of travel'},
 {'mmdhl_life_passive_up','35',0,100,'Final upward gaze, percent of upward travel'},
 {'mmdhl_life_passive_settle','2500',50,8000,'Time for the final gaze to settle in milliseconds'},
 {'mmdhl_life_passive_roll','65',0,100,'Eye displacement from physical contact, percent'},
 {'mmdhl_life_passive_hold','2000',0,5000,'Eye displacement hold after contact in milliseconds'},
 {'mmdhl_life_passive_mouth_min','50',0,100,'Jaw displacement on weak passive contact, percent'},
 {'mmdhl_life_passive_mouth_max','95',0,100,'Jaw displacement on strong passive contact, percent'},
 {'mmdhl_life_stock_speech','0',0,2,'Game speech (0 original, 1 replace eligible lines, 2 mute recognized speech)'},
 {'mmdhl_life_stock_injury','1',0,2,'Game pain sounds (0 original, 1 replace when available, 2 mute recognized pain)'},
 {'mmdhl_life_idle_crowd','3',0,32,'Maximum nearby awake characters for idle sounds (0 removes this limit)'},
 {'mmdhl_life_idle_frequency','100',0,200,'Frequency of unprompted vocalizations, percent'},
 {'mmdhl_life_reaction_frequency','100',0,200,'Frequency of sustained vocal reactions, percent'},
 {'mmdhl_life_body_sounds','1',0,1,'Life and feelings: falls, sliding and steps sound by body part, clothing and ground (0: the game\'s own thud)'},
}
-- Each player's own.
Life.CLIENT_SETTINGS={
 {'mmdhl_life_show','1',0,1,'Life and feelings: 1 shows them on this computer'},
 {'mmdhl_life_breath','100',0,200,'Life and feelings: how much one sees of the breath, percent (0: none)'},
 {'mmdhl_life_gaze','1',0,1,'Life and feelings: 1 lets eyes and heads follow what a character looks at'},
 {'mmdhl_life_hands','1',0,1,'Life and feelings: 1 lets hands curl, grip and spread'},
 {'mmdhl_life_lips','1',0,1,'Life and feelings: 1 lets lips follow a voice'},
 {'mmdhl_life_voice','80',0,100,'Life and feelings: how loud characters\' voices are, percent (0: none)'},
 {'mmdhl_life_breath_sound','45',0,100,'Life and feelings: how loud breaths are, percent (0: none)'},
 {'mmdhl_life_breath_idle','100',0,200,'Resting breath relative to the breath volume, percent'},
 {'mmdhl_life_breath_effort','100',0,200,'Breath after effort relative to the breath volume, percent'},
 {'mmdhl_life_pain_volume','100',0,200,'Pain sounds relative to voice volume, percent'},
 {'mmdhl_life_fear_volume','100',0,200,'Fear and surprise relative to voice volume, percent'},
 {'mmdhl_life_exertion_volume','100',0,200,'Effort and strain relative to voice volume, percent'},
 {'mmdhl_life_player_reactions','1',0,3,'Quiet player reactions (0 none, 1 others, 2 self, 3 everyone)'},
 {'mmdhl_life_social_volume','100',0,200,'Social sounds relative to voice volume, percent'},
 {'mmdhl_life_passive_volume','100',0,200,'Displaced air relative to voice volume, percent'},
 {'mmdhl_life_voiced_tired','1',0,1,'Include voiced exertion among tired breaths'},
 {'mmdhl_life_voice_mix','1',0,1,'Use the earlier expressive voice levels while keeping breathing quiet'},
 {'mmdhl_life_voice_count','5',1,12,'Maximum simultaneous character voices'},
 {'mmdhl_life_body_volume','100',0,150,'Life and feelings: how loud falls, sliding and steps are, percent (0: none)'},
 {'mmdhl_life_resting','8',0,32,'Life and feelings: how many characters that lie still breathe at a time, the nearest first'},
}
local defaults={}
for _,d in ipairs(Life.SETTINGS) do defaults[d[1]]=d[2] CreateConVar(d[1],d[2],FCVAR_REPLICATED,d[5],d[3],d[4]) end
if CLIENT then for _,d in ipairs(Life.CLIENT_SETTINGS) do defaults[d[1]]=d[2] CreateClientConVar(d[1],d[2],false,false,d[5],d[3],d[4]) end end
Life.DEFAULTS=defaults
-- None is archived: the game would keep every value, changed or not, and a better default would never reach anybody.
-- What somebody changed is kept in a small file for each realm until it is back at its default (as damage.lua does).
Life.FILES={server='mmd_hotloader/life_server.json',client='mmd_hotloader/life_client.json'}
-- Old files stored two switches before they became percentages. Only unversioned input can mean that.
-- No migration writes on load. A subsequent edit stores the schema beside the non-default values.
Life.SETTINGS_VERSION=2
Life.Explicit={}
-- A write can fail at open, or end early when the disk is full. Report the failure to the
-- listener editing a local value or to the requesting administrator, never to other players.
local warned=setmetatable({},{__mode='k'})
function Life.SaveProblem(path,requester)
 if Life.Trace then Life.Trace(nil,'settings','write','failed','file',path:match('life_(%a+)')) end
 if SERVER and not IsValid(requester) then
  for _,p in ipairs(player.GetHumans()) do
   if IsValid(p) and (game.SinglePlayer() or p:IsListenServerHost()) then requester=p break end
  end
 end
 local key=IsValid(requester) and requester or Life
 local now=RealTime and RealTime() or CurTime()
 if now>=(warned[key] or 0) then
  warned[key]=now+5
  MsgN('[Model Hotloader] Could not save '..path..'. Check disk space and write access.')
  if mmdhl.L then
   local text=mmdhl.L('life.save.failed')
   if CLIENT and notification then notification.AddLegacy(text,NOTIFY_ERROR,6)
   elseif SERVER and mmdhl.ChatPrint and IsValid(requester) then mmdhl.ChatPrint(requester,text) end
  end
 end
 return false,'save_failed'
end
local function persist(path,record,pretty)
 if not record then
  return file.Delete(path)~=false and file.Read(path,'DATA')==nil
 end
 local text=util.TableToJSON(record,pretty)
 if not text then return false end
 file.CreateDir('mmd_hotloader')
 local before=file.Read(path,'DATA')
 if before==text then return true end
 if before==nil and file.Exists and file.Exists(path,'DATA') then return false end
 if file.Write(path,text)==false then return false end
 -- The engine's file.Write returns true once opened, even on an incomplete write.
 if isstring(text) then
  local saved=file.Read(path,'DATA')
  if saved~=text then
   -- Restore only a truncated prefix of our own write. Leave unrelated external edits alone.
   if isstring(saved) and #saved<#text and text:sub(1,#saved)==saved then
    if before then file.Write(path,before) else file.Delete(path) end
   end
   return false
  end
 end
 return true
end
function Life.SavePreference(path,record,pretty,requester)
 if not isstring(path) or not path:match('^mmd_hotloader/life_%a+%.json$') then return false end
 local ok,written=pcall(persist,path,record,pretty)
 if ok and written then return true end
 return Life.SaveProblem(path,requester)
end
-- Only repeating a continuous slider can defer a write. Commit a pending edit before a Lua refresh.
if Life.FlushSlider then Life.FlushSlider() end
local modes={mmdhl_life_ragdoll_state=true,mmdhl_life_stock_speech=true,mmdhl_life_stock_injury=true,
 mmdhl_life_passive_eyes=true,mmdhl_life_player_reactions=true}
local function keepChanges(settings,path)
 local raw=file.Read(path,'DATA')
 local changed=util.JSONToTable(raw or '')
 local readable=not raw or raw=='' or istable(changed)
 if not istable(changed) then changed={} end
 local version=tonumber(changed.version) or 0
 changed.version=nil
 local function store(values)
  if not readable or version>Life.SETTINGS_VERSION then return Life.SaveProblem(path) end
  values.version=nil
  if next(values)==nil then return Life.SavePreference(path,nil) end
  values.version=Life.SETTINGS_VERSION
  return Life.SavePreference(path,values)
 end
 local slot,last,untilAt,clock='MMDHL.LifeSlider',nil,0,RealTime or CurTime
 local function commit()
  if Life.FlushSlider then
   Life.FlushSlider=nil
   timer.Remove(slot)
   hook.Remove('ShutDown',slot)
  end
  untilAt=clock()+.08
  store(changed)
 end
 local function edit(name,slider)
  local now=clock()
  if not slider or last~=name or now>=untilAt then last=name commit() return end
  -- The first value is already durable. Coalesce only the remainder of this drag.
  if not Life.FlushSlider then
   Life.FlushSlider=commit
   timer.Create(slot,math.max(.001,untilAt-now),1,commit)
   hook.Add('ShutDown',slot,commit)
  end
 end
 if SERVER then
  -- Save all eligible transfers as one record before changing the convars or advancing the journal.
  function Life.SaveTransfer(plan)
   if not next(plan) then return true end
   local values={}
   for k,v in pairs(changed) do values[k]=v end
   for k,v in pairs(plan) do values[k]=v end
   if not store(values) then return false end
   for k,v in pairs(plan) do changed[k]=v end
   return true
  end
 end
 for _,d in ipairs(settings) do
  local name,default,value=d[1],tonumber(d[2]),tonumber(changed[d[1]])
  -- A Lua refresh can leave the previous callback installed while loading the new file.
  if cvars.RemoveChangeCallback then cvars.RemoveChangeCallback(name,'MMDHL.LifeKept') end
  if value and value==value then
   Life.Explicit[name]=true
   if version<2 and value==1 and (name=='mmdhl_life_breath' or name=='mmdhl_life_reactions') then value=100 end
   value=math.Clamp(value,d[3],d[4])
   GetConVar(name):SetString(tostring(value))
  else value=nil end
  changed[name]=value and value~=default and value or nil
  cvars.AddChangeCallback(name,function(_,_,new)
   new=tonumber(new)
   if not new or new~=new then return end
   Life.Explicit[name]=true
   if new==default then
    if SERVER and Life.eeer and Life.eeer.KeepDefault then Life.eeer.KeepDefault(name) end
    new=nil
   end
   if changed[name]==new then return end
   changed[name]=new
   edit(name,d[4]>1 and not modes[name])
  end,'MMDHL.LifeKept')
 end
 return changed
end
if SERVER then Life.kept=keepChanges(Life.SETTINGS,Life.FILES.server) end
if CLIENT then Life.keptHere=keepChanges(Life.CLIENT_SETTINGS,Life.FILES.client) end
-- A setting by its name without the prefix, as a number.
local vars={}
function Life.Number(name)
 local full=name=='' and 'mmdhl_life' or 'mmdhl_life_'..name
 local c=vars[full] if not c then c=GetConVar(full) vars[full]=c end
 return c and tonumber(c:GetString()) or tonumber(defaults[full]) or 0
end
local number=Life.Number

-- Who is served ----------------------------------------------------------------------------------------------------
-- The setting each kind of character (mmdhl.CharacterKind) goes by. A prop that wears a character is a thing: nobody.
Life.GROUP={npc='npcs',body='npcs',player='players',dancer='players',copy='players',ragdoll='ragdolls',corpse='corpses'}
function Life.Serves(kind)
 local group=Life.GROUP[kind]
 return group~=nil and Life.active==true and number(group)~=0
end
-- Whose is this entity: true while the layer has it, and then nobody else moves its face, its eyes or its body, the
-- Workshop's EEER first of all (reports in docs/decisions, ADR 0531). For any value, in both realms, at any time: a ragdoll
-- with a carrier's model counts from the moment it has the model, before the game has told anybody whose it is.
-- Asked many times a tick by others: the answer is kept for the tick.
local asked,askedAt=setmetatable({},{__mode='k'}),-1
local function decide(ent)
 if not isentity(ent) or not IsValid(ent) then return false end
 local kind=mmdhl.CharacterKind and mmdhl.CharacterKind(ent)
 if kind then return Life.Serves(kind) end
 if (ent:IsRagdoll() or ent.MMDHLCorpse) and mmdhl.IsCarrierModel and mmdhl.IsCarrierModel(ent:GetModel()) then
  -- The model and generation may arrive without the asset or rig strings. Follow
  -- carrier.lua's stronger signals in the same order. Persistence rewrites Role.
  local active=ent.GetNW2String and ent:GetNW2String('MMDHLActiveKind','')
  if active=='npc' then return Life.Serves('body') end
  if active=='dummy' then return Life.Serves('ragdoll') end
  if ent.MMDHLCorpse or ent:EntIndex()<0 then return Life.Serves('corpse') end
  local generation=ent:GetNW2Int('MMDHLGeneration',0)
  local known=mmdhl.Characters and mmdhl.Characters()[ent]
  if known and known.generation~=generation then known=nil end
  if ent:GetNW2Int('MMDHLFormerGeneration',0)>0 then
   if known and known.kind=='body' and (ent:GetNW2Bool('MMDHLNoDraw',false) or ent:GetNW2Bool('MMDHLActiveTaken',false)) then
    return Life.Serves('body')
   end
   return Life.Serves('corpse')
  end
  if known and known.kind then return Life.Serves(known.kind) end
  if generation>0 then return Life.Serves('ragdoll') end
  -- With no identity yet, preserve the short handover before the first announcement.
  return number('ragdolls')~=0 or number('corpses')~=0
 end
 return false
end
function Life.Owns(ent)
 if Life.active~=true or ent==nil then return false end
 local now=CurTime()
 if now~=askedAt then askedAt=now for k in pairs(asked) do asked[k]=nil end end
 local answer=asked[ent]
 if answer==nil then
  answer=decide(ent)
  -- (A "no" for one that is being made just now is not kept: its model may come a moment later.)
  if answer or not (isentity(ent) and ent.GetCreationTime and now-ent:GetCreationTime()<.05) then asked[ent]=answer end
 end
 return answer
end
function Life.ForgetOwners() askedAt=-1 Life.ownerRevision=(Life.ownerRevision or 0)+1 end

-- Aiming matters when direct contacts compete for motors. This never runs
-- on an idle tick. The host checks every viewer, a local body only its owner.
local targets=setmetatable({},{__mode='k'})
local function aiming(ply)
 local tr=IsValid(ply) and ply.GetEyeTrace and ply:GetEyeTrace()
 if tr and IsValid(tr.Entity) then targets[tr.Entity]=true end
end
function Life.MotionTargets(list,dead)
 if (list.moving or 0)<list.limit and (not dead or (list.dead or 0)<list.passive) then return end
 for e in pairs(targets) do targets[e]=nil end
 if SERVER then
  for _,ply in ipairs(player.GetHumans()) do aiming(ply) end
 else aiming(LocalPlayer()) end
 return targets
end

-- The bones of a carrier for its bodies 0..17, and which part of her a bone is (life_body.lua, B.PART).
local BODY_BONE={[0]='Pelvis','Spine1','Spine4','Head1','L_Clavicle','L_UpperArm','L_Forearm','L_Hand','R_Clavicle','R_UpperArm','R_Forearm','R_Hand','L_Thigh','L_Calf','L_Foot','R_Thigh','R_Calf','R_Foot'}
function Life.BonesOf(ent) local t={} for i=0,17 do t[i]=ent:LookupBone('ValveBiped.Bip01_'..BODY_BONE[i]) or 0 end return t end
function Life.PartOf(bones,bone)
 if not bone then return nil end
 for i=0,17 do if bones[i]==bone then return Life.body.PART[i],i end end
end

-- Over the net -----------------------------------------------------------------------------------------------------
-- ('reach' and 'hold' are no events of the natives: a hand goes to that bone, native LifeReach. 'bubbles' (bone: which of
-- Life.BUBBLES), 'spit' and 'hint' are the water's, life_client.lua.)
Life.BUBBLES={'few','string','burst','last'}
-- What lasts is networked on the character (life_model.lua K.Pack): A and B her feelings and what moves her, LOOK whom she
-- looks at (AT a place), WHO her seed, temper and voice. What happens is one message for all of a tick: EVENTS.
Life.A,Life.B,Life.LOOK,Life.AT,Life.WHO='MMDHLLifeA','MMDHLLifeB','MMDHLLifeLook','MMDHLLifeAt','MMDHLLifeWho'
Life.NET,Life.NET_STATE,Life.NET_ASK='MMDHL.Life','MMDHL.LifeState','MMDHL.LifeAsk'
-- Only clients that announce this version receive the additional binding
-- counter. ReadEvent and WriteEvent stay compatible with earlier listeners.
Life.NET_EPISODE='MMDHL.LifeEpisode1'
Life.EPISODES=8388607
Life.EVENTS={'hit','startle','miss','land','lift','release','cold','air','cough','gasp','sigh','yawn','sob','laugh','swallow','nod','shake','tilt','blink','wink','faint','wake','death','effort','drop','press','nerve','stiff','gulp','reach','hold','bubbles','spit','hint'}
Life.MOMENTS={'hurt1','hurt2','hurt3','hurt4','startle','fear','effort','strain','drop','land','cold','air','cough','shiver','sigh','tired','yawn','hum','yes','laugh','oh','last',
 'in1','out1','in2','out2','in3','out3','press','gulp','rattle','words','puff1','puff2','puff3','sink1','sink2','sink3','slump1','slump2','slump3'}
Life.HANDS={'auto','grip','support','fist','spread','rest','limp','leave'}
local function places(list) local at={} for i,name in ipairs(list) do at[name]=i end return at end
Life.EVENT_AT,Life.MOMENT_AT,Life.HAND_AT=places(Life.EVENTS),places(Life.MOMENTS),places(Life.HANDS)
Life.MOST_EVENTS=24 -- in one message
-- One event: {ent=, ev=, s=, dir=, bone=, seed=, v=, vs=, dice=, hands=}. At most 15 bytes.
-- What strikes somebody who does not feel it any more: how much of it shows (by the blow and the slider; not by what her weight lets through), the
-- air it presses out of her, and the sound of that; under water bubbles. act: what K.Happen gave. Returns her stage and what was in her lungs.
-- (A shot covers what begins with it: a puff at the same moment lies twelve decibels under a pistol; begun a quarter of a second later one
-- hears it for a third of a second. So the face and the body answer at once, and the air is heard after the last hit of a volley, one breath for all of it.)
Life.PUFF={after=.25,hard=.3,most=.6}
local PUFFS={press='foot',land='drop'}
-- Pressure has a minimum even on a light hit. Fade that floor too below the player's normal setting.
local function pressed(m,now,kind,part,s,level)
 -- Strength already includes the slider. Apply the quieter level once to the whole curve.
 local base=level<1 and math.min(1,s/level) or s
 local air,left=K.Pressed(m,now,kind,part,base)
 if air>0 and level<1 then air=air*level m.lungs.v=left-air end
 return air,left
end
function Life.Struck(m,act,kind,part,now,wet)
 local K,stage=Life.model,Life.last.Stage(m)
 -- A second observer of the same contact does not get another breath.
 if act.displaced then return stage,K.Lungs(m,now) end
 act.displaced=true
 Life.drown.Cover(m,now,wet)
 wet=m.lungs.covered
 local more=stage>=3 and Life.Number('reactions')/100 or 1
 -- The joints take the full response. The facial input and the amount of air are normalized.
 act.response=more
 local input=act.s or .5
 local level=math.min(more,1)
 act.s=math.Clamp(input*more,0,1)
 if Life.Trace then Life.Trace(nil,'motion','response','scaled','stage',stage,'input',input,'factor',more,'output',act.s,'wire',act.s>0 and math.max(1,math.floor(act.s*31+.5)) or 0) end
 if act.k then act.k=act.k*more end
 act.v=nil
 local V=mmdhl.lifeVoices local puff=V and V.Puff
 local q=m.puff
 if q and now>=q.at then q,m.puff=nil,nil end
 if q and (wet or more==0) then K.Drop(m,q) q,m.puff=nil,nil end
 if more==0 then return stage,K.Lungs(m,now) end
 if kind=='hit' then
  local chest=part=='chest' or part=='belly'
  -- A limb does not compress the chest or restart the clock of an earlier shot.
  if not chest and part~='head' then return stage,K.Lungs(m,now) end
  local air,left
  if q then
   -- A chest hit moves more air than a head hit. Re-evaluate this volley against its original reserve.
   if chest and q.part=='head' or chest==(q.part~='head') and act.s>q.s then q.s,q.part=act.s,part end
   local remaining=K.Lungs(m,now)
   m.lungs.v=math.min(q.left,m.lungs.full)
   air,left=pressed(m,now,kind,q.part,q.s,level)
   -- A separate landing or load may already have compressed the chest between two shots.
   m.lungs.v=math.min(remaining,m.lungs.v)
   -- The public blow describes the whole volley. The reserve above charges
   -- only the added compression, even when another cause intervened.
  else air,left=pressed(m,now,kind,part,act.s,level) end
  if air>0 then
   act.air=air
   if wet then act.bubbles='mouth' return stage,left end
   if not q then q={first=now,s=act.s,part=part,left=left} m.puff=q end
  end
  if q and puff then
   q.at=math.min(q.first+Life.PUFF.most,now+(q.s>=.8 and Life.PUFF.hard or Life.PUFF.after))
   -- Tag by volley identity. A first shot just after the deadline can precede the next server tick.
   if q.waits then K.Drop(m,q) end
   local v,vs=puff('hit',q.part=='head' and q.s*.4 or q.s,q.left,level)
   q.waits=v and K.Do(m,q.at,{v=v,vs=vs,tag=q,puff=true})~=nil
  elseif q then q.at=now end
  return stage,left
 end
 -- A foot or landing spends its own air immediately, even during a volley.
 local air,left=pressed(m,now,kind,part,act.s,level)
 if air>0 then
  if q then q.left=math.max(0,q.left-air) end
  act.air=air
  if wet then act.bubbles='mouth' elseif puff and PUFFS[kind] then act.v,act.vs=puff(PUFFS[kind],act.s,left,level) end
 end
 return stage,left
end
-- Others are told of it: MMDHLLifeBlow(ent, stage, kind, part, s, dir, air, left), and of each new stage: MMDHLLifeStage(ent, stage, before).
function Life.Told(name,...)
 local ok,err=pcall(hook.Run,name,...)
 if not ok then ErrorNoHalt('[Model Hotloader] '..name..': '..tostring(err)..'\n') end
end
-- Contacts can overtake NW2. Keep the event id and the widths of every field intact.
-- An unused moment id carries the state only when there is no voice payload. Older
-- readers skip the unknown moment and still play the original event. With a real
-- voice the visual seed carries three state bits, leaving all twelve take bits alone.
-- A's 30 low bits are the existing mood fields. Bit 30 advertises the new seed format.
Life.STATE_MARK=1073741824
Life.STATE_EVENTS={hit=true,land=true,press=true,nerve=true,stiff=true,death=true,faint=true,wake=true}
local STATE_BASE=56
do
 local bits=0 for _,f in ipairs(K.WIRE_A) do bits=bits+f[2] end
 assert(bits<=30 and #Life.MOMENTS<=STATE_BASE and #K.STATES<=7,'Life event format needs a new state encoding')
end
function Life.EventState(e,a)
 if e.phase then return e.phase end
 if e.v and Life.STATE_EVENTS[e.ev] and a and a>=Life.STATE_MARK then
  local state=K.STATES[math.floor(e.seed/32)]
  if state then
   -- Recover visual variation from the low five bits and independent take dice.
   e.seed=e.seed%32+32*((e.dice or 0)%8)
   e.phase=state
   return state
  end
 end
end
function Life.WriteEvent(e)
 net.WriteUInt(e.ent:EntIndex(),13)
 net.WriteUInt(Life.EVENT_AT[e.ev or ''] or 0,6)
 -- Reserve zero for zero. Even a one-percent response reaches the first of the existing 31 steps.
 local s=e.s or 0
 net.WriteUInt(math.Clamp(math.floor(s*31+.5),s>0 and 1 or 0,31),5)
 local v=Life.MOMENT_AT[e.v or ''] or 0
 local state=K.STATE[e.phase or '']
 local seed=(e.seed or 0)%256
 if v>0 and state and Life.STATE_EVENTS[e.ev] then seed=seed%32+32*state end
 net.WriteUInt(seed,8)
 local dir=e.dir net.WriteBool(dir~=nil) if dir then net.WriteNormal(dir) end
 local bone=e.bone if bone and (bone<0 or bone>63) then bone=nil end
 net.WriteBool(bone~=nil) if bone then net.WriteUInt(bone,6) end
 net.WriteUInt(v==0 and state and STATE_BASE+state or v,6)
 if v>0 then net.WriteUInt(math.Clamp(math.floor((e.vs or .5)*15+.5),0,15),4) net.WriteUInt((e.dice or 0)%4096,12) end
 net.WriteBool(e.hands~=nil)
 if e.hands then net.WriteUInt((Life.HAND_AT[e.hands[1]] or 1)-1,3) net.WriteUInt((Life.HAND_AT[e.hands[2]] or 1)-1,3) end
 -- (Air that is pushed out of somebody who does not breathe by her own will.)
 net.WriteBool(e.air~=nil) if e.air then net.WriteUInt(math.Clamp(math.floor(e.air*15+.5),0,15),4) end
end
function Life.ReadEvent()
 local e={index=net.ReadUInt(13),ev=Life.EVENTS[net.ReadUInt(6)],s=net.ReadUInt(5)/31,seed=net.ReadUInt(8)}
 if net.ReadBool() then e.dir=net.ReadNormal() end
 if net.ReadBool() then e.bone=net.ReadUInt(6) end
 local v=net.ReadUInt(6)
 if v>STATE_BASE then e.phase=K.STATES[v-STATE_BASE] else e.v=Life.MOMENTS[v] end
 if e.v then e.vs=net.ReadUInt(4)/15 e.dice=net.ReadUInt(12) end
 if net.ReadBool() then e.hands={Life.HANDS[net.ReadUInt(3)+1] or 'auto',Life.HANDS[net.ReadUInt(3)+1] or 'auto'} end
 if net.ReadBool() then e.air=net.ReadUInt(4)/15 end
 return e
end
-- What the page and the right-click menu may ask of the server: a number each.
Life.ASKS={'startle','greet','hurt','calm','sleep','wake','lifeless','awake','photo','temper','voice','faint','passive','kill'}
Life.ASK_AT=places(Life.ASKS)
-- 15 wraps a verb and the exact accepted selection. Previous servers never
-- advertise the selection field. The seven presentation states stay unchanged.
Life.BOUND=15
assert(#Life.ASKS<Life.BOUND)
Life.CHOICE='MMDHLLifeChoice'
function Life.Selection(ent)
 if not IsValid(ent) or ent:EntIndex()<0 then return end
 local token=ent:GetNW2Int(Life.CHOICE,0)
 if token<=0 then
  -- An older server only knows the presentation state. A viewer who disabled
  -- presentation can still use current servers, which publish the choice directly.
  local r=CLIENT and Life.here and Life.here[ent]
  if not r then return end
  local kind=mmdhl.CharacterKind and mmdhl.CharacterKind(ent)
  return {token=0,state=(not r.who or r.who==0) and 'lifeless' or r.state or 'awake',
   npc=kind=='npc' or kind=='body',declining=r.state=='dying' or r.state=='going'}
 end
 local sleep,manual,terminal=token%16>=8,token%32>=16,token%64>=32
 local state=K.STATES[token%8] or 'lifeless'
 local passive=manual or state=='going' and token%256<128
 return {token=token,state=terminal and 'terminal' or passive and 'passive' or state,
  sleep=sleep,passive=passive,manualPassive=manual,terminal=terminal,npc=token%128>=64,declining=token%256>=128}
end

-- A switch that others follow: on or off for everything of the layer in this realm. The parts hang themselves in here:
-- {on=function() end,off=function() end}.
Life.parts=Life.parts or {}
function Life.SetActive(on)
 on=on==true
 if on==(Life.active==true) then return end
 Life.active=on Life.ForgetOwners()
 -- (switching: in the middle of a game, with characters about, not while the files load.)
 Life.switching=Life.loaded==true
 for _,part in ipairs(Life.parts) do local f=on and part.on or not on and part.off if f then local ok,err=pcall(f) if not ok then ErrorNoHalt('[Model Hotloader life] '..tostring(err)..'\n') end end end
 Life.switching=nil
end
for i=#Life.parts,1,-1 do Life.parts[i]=nil end
if SERVER then
 util.AddNetworkString(Life.NET) util.AddNetworkString(Life.NET_STATE) util.AddNetworkString(Life.NET_ASK)
 util.AddNetworkString(Life.NET_EPISODE)
 include('mmdhl/life_burden.lua') include('mmdhl/life_pairs.lua')
 include('mmdhl/life_rest.lua') include('mmdhl/life_strain.lua')
 include('mmdhl/life_water.lua')
 include('mmdhl/life_server.lua') include('mmdhl/life_eeer.lua')
 -- (A replicated value runs no change callback on a client: the server tells them.)
 cvars.AddChangeCallback('mmdhl_life',function(_,_,value)
  local on=(tonumber(value) or 0)~=0
  if on==(Life.active==true) then return end
  Life.SetActive(on)
  net.Start(Life.NET_STATE) net.WriteBool(on) net.Broadcast()
 end,'MMDHL.Life')
 cvars.AddChangeCallback('mmdhl_life_float',function() if Life.Float then for ent,p in pairs(Life.cast) do if IsValid(ent) and ent:IsRagdoll() and p.wetSince then Life.Float(ent) end end end end,'MMDHL.Life')
 for _,group in ipairs({'npcs','ragdolls','players','corpses'}) do
  cvars.AddChangeCallback('mmdhl_life_'..group,function() Life.ForgetOwners() if Life.Recast then Life.switching=true Life.Recast() Life.switching=nil end end,'MMDHL.Life')
 end
 Life.active,Life.loaded=nil,nil
 Life.SetActive(number('')~=0)
 Life.loaded=true
else
 include('mmdhl/life_voice.lua') include('mmdhl/life_client.lua')
 net.Receive(Life.NET_STATE,function() Life.SetActive(net.ReadBool()) end)
 Life.active=nil
 hook.Add('InitPostEntity','MMDHL.Life',function() hook.Remove('InitPostEntity','MMDHL.Life') Life.SetActive(number('')~=0) end)
 if IsValid(LocalPlayer()) then Life.SetActive(number('')~=0) end
end
