-- The server sends a reaction and a take number. Each listener plays the matching
-- nonverbal recording. Original game speech and player chat retain their lip motion.
--
-- Breaths one can hear come with the chest: the natives say when the next one begins (LifeBreath). Whose and when is decided
-- here, one at a time and only near by; how it sounds in life_sound.lua. Without a character nothing here runs.
local Life=mmdhl.life
local Voice=Life.voice or {} Life.voice=Voice
local native=mmdhl.native
local number=Life.Number
local min,max,clamp=math.min,math.max,math.Clamp
Voice.MOST=5          -- default for the listener's voice_count slider
Voice.AT_EASE=24      -- units from her mouth: so near one hears somebody who is at rest (60 cm)
Voice.BREATH_RANGE=100 -- units: the furthest a breath is heard, in the moment after an effort (2.5 m)
Voice.WIND_FADES,Voice.WIND_ENDS=3.5,10 -- seconds: how fast that goes, and when it is over
local playing={}      -- record that emitted a clip -> its moment
local stopClip
local function table_() return mmdhl.lifeVoices end
local fallback=2903
local function draw()
 if NLSounds and NLSounds.Variation then return NLSounds.Variation() end
 fallback=fallback*16807%2147483647
 return fallback/2147483647
end
local function stopBreath(r)
 local v=table_()
 if v and v.StopBreath then v.StopBreath(r) end
end
function Voice.Names() local v=table_() return v and v.List and v.List() or {} end
-- Lips for a line of the game's, whose sound only the engine has: syllables by a seed, as long as the line. One byte is
-- how far the mouth is open (bits 0-3) and its shape (4-6: 1 a, 2 i, 3 u, 4 e, 5 o, 6 lips shut), 50 a second.
function Voice.Babble(steps,seed)
 local rng=seed%2147483646+1
 local function dice(a,b) rng=rng*16807%2147483647 return a+(b-a)*(rng/2147483647) end
 local track,n,left={},0,math.floor(dice(3,8))
 while n<steps do
  if left<=0 then
   for _=1,math.floor(dice(7,17)) do n=n+1 track[n]=string.char(96) end left=math.floor(dice(4,10))
  else
   -- A consonant that shuts the lips now and then, then a vowel that opens quickly and closes slowly.
   if dice(0,1)<.24 then for _=1,math.floor(dice(2,4)) do n=n+1 track[n]=string.char(96) end end
   local shape,wide,long=math.floor(dice(1,5.999)),dice(4,11),math.floor(dice(6,12))
   for i=1,long do
    local open=wide*(i<=2 and i/2 or 1-((i-2)/(long-2))^1.6*.72)
    n=n+1 track[n]=string.char(shape*16+math.floor(open+.5))
   end
   left=left-1
  end
 end
 return table.concat(track,'',1,steps)
end
-- A native call may reject a track with false, nil and a reason, or an error.
-- Keep valid audio playing, but never report a deadline for a rejected track.
local function lips(r,moment,env,rate,seed,kind,now)
 local ok,accepted,why=pcall(native.LifeSpeak,r.instance,env,rate,seed,kind)
 if not ok or accepted==false or accepted==nil and why~=nil then
  r.lipMoment,r.lipTill=nil,nil
  if Life.Trace then Life.Trace(r.ent,'voice',moment,'lip_error') end
  return
 end
 r.lipMoment,r.lipTill=moment,now+#env/rate
end
function Voice.Words(r,steps,seed)
 if not r.on or r.state~='awake' or r.kind=='posed' then return end
 stopBreath(r)
 if r.clip then stopClip(r) end
 if number('lips')==0 or steps<5 or not native.LifeSpeak or r.locked then return end
 lips(r,'words',Voice.Babble(min(steps,2000),seed or 0),50,seed or 0,'lips',CurTime())
end
-- Somebody talks to the others (voice chat): the lips open with the loudness, a new vowel five times a second or so.
local talking=setmetatable({},{__mode='k'})
local function talk()
 local any,now=false,CurTime()
 for ply in pairs(talking) do
  local r=IsValid(ply) and Life.here[ply]
  if not IsValid(ply) then talking[ply]=nil
  elseif r and r.on and number('lips')~=0 and native.LifeSpeak then
   any=true
   if not r.locked and r.kind~='posed' and r.state=='awake' then
    local open=math.floor(clamp(ply:VoiceVolume()*1.7,0,1)^.7*13+.5)
    if now>=(r.vowelAt or 0) then r.vowel=1+math.floor(draw()*5) r.vowelAt=now+.11+.13*draw() end
    -- (A little longer than the timer's turn: the next piece takes over before this one ends.)
    lips(r,'chat',string.rep(string.char((open>0 and r.vowel or 6)*16+open),9),50,0,'lips',now)
   end
  end
 end
 if not any then timer.Remove('MMDHL.LifeTalk') end
end
function Voice.Talks(ply,on)
 talking[ply]=on and true or nil
 if on and Life.here[ply] then stopBreath(Life.here[ply]) end
 if on and Life.here[ply] and Life.here[ply].clip then Voice.Hush(Life.here[ply]) end
 if on and Life.here[ply] and native.LifeSpeak and number('lips')~=0 and not timer.Exists('MMDHL.LifeTalk') then
  timer.Create('MMDHL.LifeTalk',.1,0,talk)
 end
end
-- A player may already be speaking when a model is assigned or shown again.
-- Check at those transitions and on a lip setting change, never in the idle watch.
local function resumeChat(r)
 local ply=r.ent
 if not r.on or not IsValid(ply) or not ply.IsPlayer or not ply:IsPlayer() then return end
 local on=talking[ply]
 if ply.IsSpeaking then on=ply:IsSpeaking() end
 Voice.Talks(ply,on)
end
cvars.AddChangeCallback('mmdhl_life_lips',function(_,_,value)
 if not Voice.going then return end
 if tonumber(value)==0 then
  timer.Remove('MMDHL.LifeTalk')
  for ply in pairs(talking) do
   local r=Life.here[ply]
   if r and r.lipMoment=='chat' then
    r.lipMoment,r.lipTill=nil,nil
    if r.on and native.LifeSpeak then pcall(native.LifeSpeak,r.instance) end
   end
  end
 else
  for _,r in pairs(Life.here) do resumeChat(r) end
 end
end,'MMDHL.LifeChat')
-- r: a record of life_client.lua. at: the voice's place in the list, 0 for none.
local function forgetBreath(r)
 r.wind,r.windPeak,r.windLow,r.windFell=nil,nil,nil,nil
 r.heardAt,r.inAt,r.outAt,r.accent=nil,nil,nil,nil
end
function Voice.Dress(r,at)
 local v=Voice.Names()[at or 0]
 local id=v and v.id or nil
 if id~=r.voice then
  r.pendingAir=nil
  stopBreath(r)
  if r.clip or r.patch then stopClip(r) end
  if r.lipMoment and r.lipMoment~='words' and r.lipMoment~='chat' then
   r.lipMoment,r.lipTill=nil,nil
   if r.on and native and native.LifeSpeak then pcall(native.LifeSpeak,r.instance) end
  end
 end
 forgetBreath(r)
 r.voice=id
 if r.voice and table_().Ready then table_().Ready(r.voice) end
 resumeChat(r)
end
-- The emitter can be the NPC that just handed its life to this ragdoll. Match the inherited
-- instance, file and deadline together. A second character may be playing the same file.
local function speaker(r)
 if r.clip and not playing[r] then
  for o in pairs(playing) do
   if o.instance==r.instance and o.clip==r.clip and o.clipTill==r.clipTill then return o end
  end
 end
 return r
end
-- A patch has to outlive its fade. One short, shared timer owns interrupted
-- tails and releases them, including on map shutdown. Reusing a path takes
-- the old handle out of the queue before it can stop a new utterance.
local tails={}
local FADE='MMDHL.LifeFade'
local function finish(all,ent,path)
 local now=CurTime()
 for patch,tail in pairs(tails) do
  if all or now>=tail.till or not IsValid(tail.ent) or tail.ent==ent and tail.path==path then
   pcall(patch.Stop,patch)
   tails[patch]=nil
  end
 end
 if not next(tails) then timer.Remove(FADE) end
end
local function fade(o)
 local patch=o.patch
 if not (patch.FadeOut and IsValid(o.ent) and pcall(patch.FadeOut,patch,.07)) then
  pcall(patch.Stop,patch)
  return
 end
 tails[patch]={ent=o.ent,path=o.clip,till=CurTime()+.08}
 if not timer.Exists(FADE) then timer.Create(FADE,.04,0,finish) end
end
stopClip=function(r,started,patch)
 local o=speaker(r)
 if o.patch then
  if o.patch~=patch and (o.ent~=r.ent or o.clip~=started) then fade(o) end
  o.patch=nil
 elseif o.clip and IsValid(o.ent) and CurTime()<(o.clipTill or 0) and (o.ent~=r.ent or o.clip~=started) then o.ent:StopSound(o.clip) end
 o.clip,o.clipTill,o.clipLevel,o.clipGain,playing[o]=nil,nil,nil,nil,nil
 r.clip,r.clipTill=nil,nil
end
function Voice.Hush(r)
 local clip,till=playing[r] and r.clip,r.clipTill
 r.lipMoment,r.lipTill,r.pendingAir=nil,nil,nil
 stopBreath(r)
 stopClip(r)
 forgetBreath(r)
 if r.on and native and native.LifeSpeak then pcall(native.LifeSpeak,r.instance) end
 -- The record that emitted a clip can be that of an NPC whose life went on to a body (see speaker).
 -- The clip and its lips end for the body as well, or it waits for them without a sound.
 if not clip then return end
 for _,o in pairs(Life.here) do
  if o~=r and o.instance==r.instance and o.clip==clip and o.clipTill==till then
   o.clip,o.clipTill,o.lipMoment,o.lipTill=nil,nil,nil,nil
   if o.on and native and native.LifeSpeak then pcall(native.LifeSpeak,o.instance) end
  end
 end
end
-- Which take of a sound: every take has its turn before one comes again (lane sound's bag), else any.
function Voice.Dice(id,moment,actor) local v=table_() return id and v and v.Dice and v.Dice(id,moment,actor) or math.floor(draw()*4096) end
-- A restored mix changes only voiced responses. The release coefficients are still in
-- the recording table. Rest, exertion breaths, displaced air and the last breath retain them.
local STROKE={in1=true,out1=true,in2=true,out2=true,in3=true,out3=true}
local BREATH={tired=true,last=true,press=true,rattle=true} for moment in pairs(STROKE) do BREATH[moment]=true end
Voice.AIR={puff1=true,puff2=true,puff3=true,sink1=true,sink2=true,sink3=true,slump1=true,slump2=true,slump3=true}
local restored={
 hurt4={.74,75},fear={.70,68},effort={.70,72},strain={.88,74},land={.79,74},cold={.88,74},
 air={.88,74},cough={.70,72},shiver={.69,66},sigh={.70,68},winded={.70,68},yawn={.55,66},
 hum={.55,66},yes={.55,66},laugh={.56,68},oh={.56,68},
}
local groups={
 hurt1='pain',hurt2='pain',hurt3='pain',hurt4='pain',
 fear='fear',startle='fear',cold='fear',shiver='fear',oh='fear',
 effort='exertion',strain='exertion',land='exertion',drop='exertion',air='exertion',cough='exertion',winded='exertion',
 sigh='social',yawn='social',hum='social',yes='social',laugh='social',
}
function Voice.Volume(moment)
 if BREATH[moment] then
  local scale=moment=='tired' and number('breath_effort')/100 or 1
  return number('breath_sound')/100*scale
 end
 local group=Voice.AIR[moment] and 'passive' or groups[moment]
 return number('voice')/100*(group and number(group..'_volume')/100 or 1)
end
local function mix(moment,clip)
 local both=restored[moment]
 if both and number('voice_mix')~=0 then return both[1],both[2] end
 if moment=='winded' then return .32,62 end
 return clip.gain or 1,clip.level or 75
end

-- Audition a recording through the same mix and per-category controls as gameplay.
function Voice.Sample(ent,id,moment)
 local v=table_()
 if not v or not IsValid(ent) or not id then return false,'unmatched' end
 if number('voice')<=0 and not BREATH[moment] then return false,'muted' end
 local clip
 if moment then
  clip=v.Clip(id,moment,Voice.Dice(id,moment,Life.here[ent]))
  if clip and moment=='winded' and clip.path:find('/tired_',1,true) then return false,'unmatched' end
 else
  for _,cue in ipairs({'oh','yes','hum','hurt1'}) do
   clip=v.Clip(id,cue,Voice.Dice(id,cue,Life.here[ent]))
   if clip then moment=cue break end
  end
 end
 if not clip then return false,'unmatched' end
 local gain,level=mix(moment,clip)
 local volume=min(1,Voice.Volume(moment)*gain)
 if volume<=.005 then return false,'muted' end
 if v.Available and not v.Available(clip) then return false,'missing' end
 local ok,issued=pcall(ent.EmitSound,ent,clip.path,level,clip.pitch or 100,volume,CHAN_VOICE)
 if not ok or issued==false then return false,'failed' end
 return true
end
-- A voice crosses the network separately from the stage. A late cry must not sound from a still body.
-- The last release of air and air displaced by a real impact are unvoiced. Coughing up water is its own act.
local function allowed(r,moment,state)
 if r.kind=='posed' or not r.on or r.failed then return false end
 if r.covered or state=='under' then return not r.terminal and moment=='gulp' end
 if r.stillChest and (STROKE[moment] or moment=='tired' or moment=='winded' or moment=='air') then return false end
 if r.terminal then return Voice.AIR[moment] end
 if r.manualPassive or r.manualSleep or state=='asleep' then
  return Voice.AIR[moment] or Life.model.COMES[moment] or moment=='press'
 end
 if moment=='winded' then return state=='awake' and r.kind~='dance' end
 if state=='dead' or r.kind=='dead' then return Voice.AIR[moment] or moment=='last' end
 if state=='going' or state=='out' then
  return Life.model.WITHOUT[moment] or Life.model.COMES[moment] or state=='out' and moment=='in3' and native.LifeBreath~=nil
 end
 return true
end
local function clearMouth(r)
 return IsValid(r.ent) and bit.band(util.PointContents(Voice.Mouth(r)),CONTENTS_WATER)==0
end
-- Normally the last vocal cue ends before the release. A second hit may advance the clock
-- all at once. Check only the current speaker, and keep any air event that arrived first.
function Voice.State(r)
 local prior,state=r.voiceState,r.state
 local passive=r.manualPassive or r.manualSleep or r.terminal
 local changed=prior~=state or r.voiceCovered~=r.covered or r.voicePassive~=passive or r.voiceTerminal~=r.terminal or r.voiceHeld~=r.stillChest
 if not changed then return end
 r.voiceState,r.voiceCovered,r.voicePassive,r.voiceTerminal=state,r.covered,passive,r.terminal
 r.voiceHeld=r.stillChest
 if not r.on then return end
 local back=state=='awake' and (prior=='dead' or prior=='going' or prior=='dying' or prior=='out' or prior=='asleep')
 if r.covered or r.stillChest or state=='under' or state=='dead' or r.terminal then stopBreath(r) forgetBreath(r) end
 r.accent=nil
 local function stale(moment)
  if not moment then return false end
  if back and (Voice.AIR[moment] or moment=='last') then return true end
  if moment=='gulp' and not r.covered and state~='under' then return true end
  if moment=='words' or moment=='chat' then return state~='awake' or passive end
  return not allowed(r,moment,state)
 end
 local now=CurTime()
 if now<(r.clipTill or 0) and stale(playing[speaker(r)]) then stopClip(r) end
 -- Lip motion can be enabled even when sound is muted or another speaker took the channel.
 if now<(r.lipTill or 0) and stale(r.lipMoment) then
  if native.LifeSpeak then native.LifeSpeak(r.instance) end
  r.lipMoment,r.lipTill=nil,nil
 end
 if back then forgetBreath(r) end
 -- The reliable gasp may arrive while the state and airway fields still
 -- describe the last submerged sample. Confirm both on this exact binding.
 local held=r.pendingAir
 if held then
  if passive or r.failed or Life.here[r.ent]~=r or held.instance~=r.instance or held.seed~=r.seed or held.voice~=r.voice or
     now<held.at or now-held.at>.2 or state~='under' and state~='awake' or not clearMouth(r) then
   r.pendingAir=nil
  elseif state=='awake' and not r.covered then
   r.pendingAir=nil
   if not r.stillChest then Voice.Play(r,'air',held.strength,held.dice) end
  end
 end
end
-- A hand catching the floor is quieter than a hard landing. During a long decline the soft vocal cues
-- lose projection with the effort behind them. A fresh cry and the involuntary puffs keep their own mix.
local SOFT={fear=true,sigh=true,shiver=true,strain=true,cough=true,tired=true,hurt4=true}
local function projection(r,moment,state,s)
 if Voice.AIR[moment] then return .12+.88*s end
 if moment=='land' then return .28+.72*s end
 if state=='dying' and SOFT[moment] then return (.42+.58*s)*(.6+.4*(r.awake or 1)) end
 if BREATH[moment] then return .55+.45*s end
 return .72+.28*s
end
-- Calculate priority only on a full budget or a reduction. The player's own character and the one being
-- addressed take precedence. Between other actors, urgency buys some distance.
local function rank(moment)
 return moment=='winded' and 1 or Life.model.RANK[moment] or 0
end
local function score(r,moment,me,focus,eye,level,gain)
 local d=eye:Distance(r.ent:GetPos())
 local aimed=r.ent==me or r.ent==focus
 -- An audible response on the actor being addressed has its own priority.
 -- Use the sound bank's existing range estimate only to rank a full room.
 -- A faint cue can still play in an open channel. Never boost its gain.
 local estimate
 if aimed and r.ent~=me and NLSounds and type(NLSounds.Loss)=='function' and
    type(NLSounds.FAINT)=='number' and level and gain then
  estimate=NLSounds.Loss(level,d)+20*math.log10(gain)
  aimed=estimate>=NLSounds.FAINT
 end
 return max(0,rank(moment))*95-d,aimed,estimate
end
local function live(patch) return patch:IsPlaying() end
local function heldPatch(o)
 local ok,active=pcall(live,o.patch)
 return ok and active
end
-- Called by the existing client watch for an actual cue only. Releasing a
-- stolen channel must also release its lip track on the current carrier.
function Voice.Check(r)
 local now=CurTime()
 local o=speaker(r)
 local moment=playing[o]
 if now>=(o.clipTill or 0) then
  o.clip,o.clipTill,o.patch,o.clipLevel,o.clipGain,playing[o]=nil,nil,nil,nil,nil,nil
  r.clip,r.clipTill=nil,nil
 elseif moment and (not IsValid(o.ent) or o.patch and not heldPatch(o)) then
  if Life.Trace then Life.Trace(r.ent,'voice',moment,'interrupted') end
  Voice.Hush(r)
 elseif moment and Voice.Volume(moment)<=0 then
  -- Intentional silence still allows the already timed mouth envelope.
  stopClip(r)
 end
 if r.lipTill and now>=r.lipTill then r.lipMoment,r.lipTill=nil,nil end
end
local function limit(value)
 return clamp(math.floor(tonumber(value) or number('voice_count')),1,12)
end
local function listener()
 local me=LocalPlayer()
 local sight=IsValid(me) and me.GetEyeTrace and me:GetEyeTrace()
 return me,sight and sight.Entity,EyePos()
end
local function weakest(skip,threshold,aimed,me,focus,eye)
 local choice
 for o,cue in pairs(playing) do
  if o~=skip then
   local value,protected=score(o,cue,me,focus,eye,o.clipLevel,o.clipGain)
   if aimed and not protected or aimed==protected and
      (value<threshold or choice and value==threshold and o.ent:EntIndex()>choice.ent:EntIndex()) then
    choice,threshold,aimed=o,value,protected
   end
  end
 end
 return choice
end
-- Count active reservations on demand. A checked patch may have stopped early.
function Voice.Budget()
 local n,now=0,CurTime()
 for o in pairs(playing) do
  if now<(o.clipTill or 0) and IsValid(o.ent) and (not o.patch or heldPatch(o)) then n=n+1 end
 end
 return n,limit()
end
local function prune(now,verify)
 local n=0
 for o in pairs(playing) do
  if now>=(o.clipTill or 0) then playing[o]=nil o.patch=nil
  elseif not IsValid(o.ent) or verify and o.patch and not heldPatch(o) then Voice.Hush(o)
  else n=n+1 end
 end
 return n
end
-- Only shrinking a full budget needs to compare existing channels. Do it on
-- the setting change itself so no new sound is required to enforce the cap.
local function trim(cap,now)
 local n=prune(now,true)
 if n<=cap then return n end
 local me,focus,eye=listener()
 while n>cap do
  local o=weakest(nil,math.huge,true,me,focus,eye)
  if not o then break end
  if Life.Trace then Life.Trace(o.ent,'voice',playing[o],'budget_trim','active',n-1,'limit',cap) end
  Voice.Hush(o)
  n=n-1
 end
 return n
end
cvars.AddChangeCallback('mmdhl_life_voice_count',function(_,old,new)
 if next(playing) and (not tonumber(old) or limit(new)<limit(old)) then trim(limit(new),CurTime()) end
end,'MMDHL.LifeBudget')
local function room(r,moment,now,level,gain)
 local n,old,cap=prune(now,false),speaker(r),limit()
 -- At capacity a stopped high-priority patch cannot reserve a silent slot.
 if n>=cap then n=trim(cap,now) end
 if playing[old] then n=n-1 end
 if n<cap then return true,n end
 local me,focus,eye=listener()
 local threshold,aimed,estimate=score(r,moment,me,focus,eye,level,gain)
 local replace=weakest(old,threshold,aimed,me,focus,eye)
 if Life.Trace then
  Life.Trace(r.ent,'crowd','voice',replace and 'eligible' or 'budget','focused',r.ent==focus,'self',r.ent==me,
   'protected',aimed,'estimated_db',estimate,'active',n,'limit',cap,'cue',moment)
 end
 return replace~=nil,n,replace
end
local function reject(r,moment,why)
 if Life.Trace then Life.Trace(r.ent,'voice',moment,why,'state',r.state,'locked',r.locked==true) end
 return nil,why
end
-- Entity:EmitSound gives no status. For a displaced original, require a live sound
-- patch. A missing take, an exception or a denied channel returns control to the original.
local function beginPatch(patch,level,pitch,gain)
 patch:SetSoundLevel(level)
 patch:PlayEx(gain,pitch)
 return patch:IsPlaying()
end
-- CreateSound on a plain file uses the automatic channel and the centre
-- of an NPC. A voice script lets Source attach the patch at the head. Keep
-- game dialogue on its own channel. Register lazily, once per actual take.
local function script(clip)
 if clip.patchName then return clip.patchName end
 if not (sound and sound.Add and CHAN_VOICE2) then return clip.path end
 local actor,take=clip.path:match('^nlsounds/v2/([%w_]+)/([%w_]+)%.wav$')
 if not actor then return clip.path end
 local name='MMDHL.LifeVoice.'..actor..'.'..take
 local prior=sound.GetProperties and sound.GetProperties(name)
 if prior then
  if prior.channel~=CHAN_VOICE2 or prior.sound~=clip.path then return clip.path end
 elseif not pcall(sound.Add,{name=name,channel=CHAN_VOICE2,level=clip.level or 75,volume=1,pitch=100,sound=clip.path}) then
  return clip.path
 end
 clip.patchName=name
 return name
end
local function start(r,clip,level,pitch,volume,confirm)
 local ok,issued
 if next(tails) then finish(false,r.ent,clip.path) end
 if confirm then
  local created,patch=pcall(CreateSound,r.ent,script(clip))
  if not created or not patch then return false end
  ok,issued=pcall(beginPatch,patch,level,pitch,volume)
  if not ok or not issued then
   if patch~=r.patch then pcall(patch.Stop,patch) end
   return false
  end
  return true,patch
 else
  ok,issued=pcall(r.ent.EmitSound,r.ent,clip.path,level,pitch,volume,CHAN_VOICE)
  if not ok or issued==false then return false end
 end
 return true
end
local function variation(r,moment,dice,state,v)
 if state=='awake' and not r.locked and r.kind~='dance' and not talking[r.ent] then
  -- Never turn a resting inhale, unconscious breath or casual sigh into voiced panting.
  local m=r.moods or {}
  if number('voiced_tired')~=0 and
    (moment=='tired' and ((m.strain or 0)>.25 or (r.wind or 0)>.35) or
     moment=='strain' and (m.tired or 0)>.35 and dice%2==0) then
   -- The transmitted dice describe the base cue. Rotate the optional pool separately.
   local take=(v.Alternate or v.Clip)(r.voice,'winded',dice)
   if take and not take.path:find('/tired_',1,true) and (not v.Available or v.Available(take)) then return take,'winded' end
  end
 end
 return nil,moment
end
local function quietPlayer(ent,moment,mode)
 if not Life.model.PLAYER_REACTIONS[moment] or not ent:IsPlayer() then return false end
 mode=math.floor(tonumber(mode) or number('player_reactions'))
 if ent==LocalPlayer() then return mode<2 end
 return mode%2==0
end
cvars.AddChangeCallback('mmdhl_life_player_reactions',function(_,_,mode)
 for r,cue in pairs(playing) do
  if IsValid(r.ent) and quietPlayer(r.ent,cue,mode) then
   if Life.Trace then Life.Trace(r.ent,'voice',cue,'player_mix') end
   Voice.Hush(r)
  end
 end
end,'MMDHL.LifePlayerReactions')
-- Returns the audible duration (or the independent muted lip duration), or nil and a
-- diagnostic reason. A stock substitution must actually start to count as successful.
function Voice.Play(r,moment,strength,dice,stock,reuse)
 local v=table_()
 local state=r.mind and r.mind.state or r.state
 if not v then return reject(r,moment,'no_bank') end
 if not r.voice then return reject(r,moment,'no_voice') end
 if moment=='air' and (state=='under' or state=='awake' and r.covered) and not stock and not r.mind and r.on and not r.failed and
    not r.manualSleep and not r.manualPassive and not r.terminal and r.kind~='posed' and
    Life.here[r.ent]==r and clearMouth(r) then
  r.pendingAir={at=CurTime(),strength=strength,dice=dice,instance=r.instance,seed=r.seed,voice=r.voice}
  return reject(r,moment,'awaiting_airway')
 end
 if not IsValid(r.ent) or not allowed(r,moment,state) then return reject(r,moment,'stage') end
 if talking[r.ent] and state=='awake' then return reject(r,moment,'voice_chat') end
 if quietPlayer(r.ent,moment) then return reject(r,moment,'player_mix') end
 r.pendingAir=nil
 if (Voice.AIR[moment] or moment=='last') and bit.band(util.PointContents(Voice.Mouth(r)),CONTENTS_WATER)~=0 then return reject(r,moment,'water') end
 local now=CurTime()
 local prior=speaker(r)
 if now<(prior.clipTill or 0) then
  local old=playing[prior]
  -- Damage and an NPC sound can describe the same hit. A deadline does not prove
  -- playback. A lost patch or a legacy EmitSound must make room for a checked retry.
  local retry=reuse and Life.model.PAIN[old]
  if prior.patch or retry then
   if prior.patch and heldPatch(prior) and IsValid(prior.ent) then
    if retry then
     if Life.Trace then Life.Trace(r.ent,'voice',old,'reused','remaining',prior.clipTill-now) end
     return prior.clipTill-now
    end
   else
    if Life.Trace then Life.Trace(r.ent,'voice',old or moment,prior.patch and 'lost_patch' or 'unconfirmed') end
    Voice.Hush(r)
    old=nil
   end
  end
  -- An exertion variation can outlast the original cue. A stronger event may interrupt.
  if old and not STROKE[moment] and not Voice.AIR[moment] and moment~='last' and rank(moment)<=rank(old) then return reject(r,moment,'occupied') end
 end
 dice=dice or 0
 local clip,cue=variation(r,moment,dice,state,v)
 if not clip then clip=v.Clip(r.voice,moment,dice) end
 if not clip or not clip.path or not clip.seconds or clip.seconds<=0 then return reject(r,moment,'missing_take') end
 if v.Available and not v.Available(clip) then return reject(r,moment,'missing_file') end
 local s=clamp(strength or .5,0,1)
 local gain,level=mix(cue,clip)
 local requested=Voice.Volume(cue)*gain*projection(r,cue,state,s)
 local volume=min(1,requested)
 -- A breath through the teeth belongs to the next actual stroke. No second inhale.
 if STROKE[cue] and v.Breathe and native.LifeBreath then
  if volume>.005 then r.accent,r.accentTill,r.accentStrength=cue,now+1.6,s end
  return clip.seconds
 end
 local count,why,replace
 if volume>.005 then
  local open
  open,count,replace=room(r,cue,now,level,volume)
  if not open then volume,why=0,'budget' end
 else why='muted' end
 if why and (stock or now<(prior.clipTill or 0)) then return reject(r,moment,why) end
 local pitch=Life.model.Pitch(dice,clip)
 local seconds=clip.seconds*100/pitch
 if volume>.005 then
  local started,patch
  if STROKE[cue] and v.Breathe then
   if not v.Breathe(r.ent,r.voice,cue:sub(1,-2),.35+.3*s,cue:sub(-1)=='3' and 1 or 0,s,seconds) then return reject(r,moment,'breath_skipped') end
  else
   local ok
   -- Prefer a cancellable channel. An ordinary new cue may still use the
   -- older emitter. A stock offer needs proof before replacing the original.
   local confirm=stock or CreateSound~=nil
   ok,patch=start(r,clip,level,pitch,volume,confirm)
   if not ok and confirm and not stock then ok,patch=start(r,clip,level,pitch,volume,false) end
   if not ok then return reject(r,moment,'start_failed') end
   started=clip.path
  end
  -- A muted request or failed start must not steal this or anybody else's channel.
  if not STROKE[cue] then stopBreath(r) end
  stopClip(r,started,patch)
  if replace then
   if Life.Trace then Life.Trace(replace.ent,'voice',playing[replace],'preempted','active',count,'limit',number('voice_count')) end
   Voice.Hush(replace)
  end
  r.clip,r.patch,r.clipTill,playing[r]=started,patch,now+seconds,cue
  r.clipLevel,r.clipGain=level,volume
 else stopClip(r) end
 r.accent=nil
 local rate=clip.env and #clip.env/seconds
 if rate and rate>=5 and rate<=120 and not r.locked and native.LifeSpeak and number('lips')~=0 then
  lips(r,cue,clip.env,rate,dice%256,clip.kind or 'cry',now)
 end
 if Life.Trace then
  local active,cap=Voice.Budget()
  Life.Trace(r.ent,'voice',moment,why or (stock and 'playing' or 'issued'),
   'cue',cue,'path',clip.path,'state',state,'strength',s,'gain',volume,'level',level,'pitch',pitch,
   'seconds',seconds,'active',active,'limit',cap,'requested',requested,'clamped',requested>1,'confirmed',r.patch~=nil,'distance',EyePos():Distance(r.ent:GetPos()))
 end
 return seconds
end

-- Breaths ------------------------------------------------------------------------------------------------------------------
-- A breath is something one hears when one is close, or when somebody has just run: the one nearest person's, never two in
-- chorus. At rest it takes an ear at her face; while she strains it is a third of what it will be; when the effort ends she
-- gets her breath back, a few breaths one notices, fainter each time and gone in ten seconds, whatever her chest still does.
Voice.TURN=.05
Voice.LOOKS=.25
-- How much of an effort one hears, 0..1. r.effort: how far out of breath she is (the feeling `breath`), which rises with an
-- effort and takes half a minute to go.
function Voice.Wind(r,now)
 local e=r.effort or 0
 if r.windFell then
  if e<=r.windLow+.14 then
   if e<r.windLow then r.windLow=e end
   local t=now-r.windFell
   return t<Voice.WIND_ENDS and r.windPeak*math.exp(-t/Voice.WIND_FADES) or 0
  end
  r.windFell,r.windPeak=nil,e -- (a new effort)
 end
 if e>=(r.windPeak or 0) then r.windPeak=e
 elseif e<r.windPeak-.1 then r.windFell,r.windLow=now,e return r.windPeak end
 return .35*e
end
-- Where her mouth is.
function Voice.Mouth(r)
 local ent=r.ent
 if native.LifeMouth then local x,y,z=native.LifeMouth(r.instance) if x then return Vector(x,y,z) end end
 if r.headBone==nil then r.headBone=ent:LookupBone('ValveBiped.Bip01_Head1') or false end
 return r.headBone and ent:GetBonePosition(r.headBone) or ent:EyePos()
end
local whose,looksAt
local function breathing(r)
 return r.on and not r.failed and r.voice and r.moods and IsValid(r.ent) and Life.here[r.ent]==r and
  not r.covered and not r.stillChest and not r.terminal and r.kind~='dead' and r.kind~='posed' and r.state~='dead' and r.state~='under' and
  -- Leave the last wire step to the final exhale on the voice channel.
  not (r.state=='going' and (r.moods.fading or 0)>=.999)
end
local function wounded(r)
 return r.state=='awake' and (r.kind=='limp' or r.kind=='driven') and (r.moods.pain or 0)>.15
end
-- Wind, hurt (2 selects the shallow takes), gain and reach. The breath of someone on the floor has
-- to reach a standing listener at first. It recedes to the face as she loses strength. A temporary
-- faint can still recover; a final decline loses even the sound between the longer pauses.
local function condition(r,now)
 local m,state=r.moods,r.state
 local awake=r.awake or 0
 if r.manualSleep or state=='asleep' then return 0,0,.68,0 end
 if state=='going' then
  local left=clamp((1-(m.fading or 0))/.3,0,1)
  return 0,2,.27+.59*left,.12+.31*left
 end
 if state=='out' then return 0,awake>.5 and 1 or 2,.76+.24*awake,.35+.22*awake end
 if state=='dying' then
  local urge=max(m.breath or 0,(m.pain or 0)*.82,(m.strain or 0)*.55)
  local force=urge*(.5+.5*awake)
  return .68*force,.68+.32*force,.85+.15*awake,.32+.63*force
 end
 local wind,hurt=r.wind or 0,r.shaky or 0
 local reach=wind
 if wounded(r) then
  local force=max(m.pain,(m.breath or 0)*.84)
  wind,hurt=.59*force,max(hurt,m.pain)
  reach=.87*force
 end
 if r.accent and now<r.accentTill then reach=max(reach,.58) end
 return wind,hurt,1,reach
end
local function tone(r,now,playingStroke)
 local wind,hurt,gain,reach=condition(r,now)
 -- The simulation already accounts for the restricted expansion. Let the
 -- air sound die away as the chest fills less, without advancing its phase.
 local limit=clamp(r.restriction or 0,0,1)
 -- A sleeper already has the quietest, shortest-range mix. A linear
 -- reduction lost every stroke on a partly loaded chest in Source.
 -- Keep the same endpoints and make most of the fade near full closure.
 -- Only change playback. While choosing the nearest speaker the depth is
 -- unknown, and the original estimate lets audible effort keep its turn.
 -- Only where nobody passes that does playback decide (see nearest).
 if playingStroke and (r.manualSleep or r.state=='asleep') then
  limit=limit*limit
  limit=limit*limit
 end
 return wind,hurt,gain*(1-.75*limit),reach
end
-- Whose breath is heard now: the nearest who is near enough for hers. One's own character is heard after an effort only, and
-- only while one sees it: with the ear in her own head she would be the nearest for ever, and nobody else would be heard.
local function nearest(now,air,master)
 local eye,me=EyePos(),LocalPlayer()
 local idle,effort=number('breath_idle')/100,number('breath_effort')/100
 local seen=IsValid(me) and me:ShouldDrawLocalPlayer()
 local best,bestD,soft,softD
 for ent,r in pairs(Life.here) do
  if breathing(r) then
   local down=r.state=='dying' or r.state=='going' or r.state=='out' or r.manualSleep or r.manualPassive
   -- The injury has its own recovery curve. Treating its fall as the end of a run made it peak twice.
   if down or wounded(r) then r.wind,r.windFell,r.windPeak=0,nil,nil else r.wind=Voice.Wind(r,now) end
   local speaking=now<(r.clipTill or 0) or talking[ent] or r.lipMoment=='words' and now<(r.lipTill or 0)
   if not speaking and (ent~=me or seen and (r.wind>.12 or down)) then
    local d=eye:Distance(ent:GetPos())
    if d<Voice.BREATH_RANGE+70 then
     d=eye:Distance(Voice.Mouth(r))
     if ent==me then d=max(d,Voice.AT_EASE) end
     local wind,hurt,gain,reach=tone(r,now)
     if d<Voice.AT_EASE+(Voice.BREATH_RANGE-Voice.AT_EASE)*reach and (not best or d<bestD) then
      -- Compare with the real mix's floor at full depth. Do not ask the native
      -- breath clock for every actor. Only the nearest audible one gets that call.
      if r.accent and now<r.accentTill and r.state=='awake' then
       wind=max(wind,.35+.3*r.accentStrength)
       if r.accent:sub(-1)=='3' then hurt=1 end
      end
      local loud=air and air.Loud and air.Loud(wind,hurt>1.5 and .8 or hurt,d,idle,effort)
      if not loud or loud*gain*master/(air.DELIVERED or 45)>.004 then
       best,bestD=r,d
      elseif not soft or d<softD then
       -- A lone sleeper whose stroke would be heard as it is played is not passed over.
       local _,_,played=tone(r,now,true)
       if loud*played*master/(air.DELIVERED or 45)>.004 then soft,softD=r,d end
      end
     end
    end
   end
  end
 end
 return best or soft
end
local SIDES={'in','out'}
-- At low frame rates a whole start can pass between two visits. If that happened on this visit,
-- use the length of the stroke that just began. Never play a backlog after a hitch or a voice line.
local function due(wait,previous,elapsed)
 if not wait or wait<0 or wait>=29 then return false end
 if wait<=.035 then return true end
 if elapsed>0 and elapsed<.19 and previous and previous>.035 and previous<=elapsed+.02 and wait>previous+.1 then return true,true end
end
local function breaths()
 local v,master=table_(),number('breath_sound')
 if master<=0 or not v or not v.Breathe then return end
 local now=CurTime()
 if now>=(looksAt or 0) or looksAt>now+1 then looksAt=now+Voice.LOOKS whose=nearest(now,v.AIR,master) end
 local r=whose
 if not r or not breathing(r) or now<(r.clipTill or 0) or talking[r.ent] or r.lipMoment=='words' and now<(r.lipTill or 0) then return end
 local rate,depth,inhale,exhale,inSeconds,outSeconds=native.LifeBreath(r.instance)
 if not rate or rate<=0 or depth<=.05 or not inhale or not exhale then r.heardAt=nil return end
 local elapsed=r.heardAt and now-r.heardAt or 0
 for k=1,2 do
  local wait,other=k==1 and inhale or exhale,k==1 and exhale or inhale
  local play,late=due(wait,k==1 and r.untilIn or r.untilOut,elapsed)
  if play and now>=(k==1 and r.inAt or k==2 and r.outAt or 0) then
   if k==1 then r.inAt=now+.28 else r.outAt=now+.28 end
   local seconds=k==1 and inSeconds or outSeconds
   if late then seconds=k==1 and r.inSeconds or r.outSeconds end
   if not seconds or seconds<=0 then seconds=not late and other>wait and other-wait or 30/rate end
   -- A local corpse has the precise time as well as the quantized cue used by guests.
   local p=r.mind and r.mind.plan
   if r.state=='going' and p and p.t4 and seconds+.1>=p.t4-now then break end
   local wind,hurt,gain=tone(r,now,true)
   -- Fear accents the intake. In a sadder pose the quieter intake leaves the sigh more distinct.
   if r.state=='dying' or wounded(r) then
    gain=gain*(1-(k==1 and .19*(r.moods.sad or 0) or .15*(r.moods.fear or 0)))
   end
   if r.accent and r.accent:sub(1,-2)==SIDES[k] and now<r.accentTill and r.state=='awake' then
    wind=max(wind,.35+.3*r.accentStrength)
    if r.accent:sub(-1)=='3' then hurt=1 end
    r.accent=nil
   end
   v.Breathe(r.ent,r.voice,SIDES[k],wind,hurt,depth,seconds,Voice.Mouth(r),gain)
   break
  end
 end
 r.heardAt,r.untilIn,r.untilOut,r.inSeconds,r.outSeconds=now,inhale,exhale,inSeconds,outSeconds
end
Voice.Breaths=breaths
-- (With the breath's volume at 0 nobody listens for one.)
local function listens()
 if number('breath_sound')<=0 or not (native and native.LifeBreath) then
  stopBreath()
  if whose then whose.heardAt,whose.accent=nil,nil end
  whose,looksAt=nil,nil
  timer.Remove('MMDHL.LifeBreaths')
 elseif not timer.Exists('MMDHL.LifeBreaths') then timer.Create('MMDHL.LifeBreaths',Voice.TURN,0,breaths) end
end
cvars.AddChangeCallback('mmdhl_life_breath_sound',function() if Voice.going then listens() end end,'MMDHL.Life')
-- A replicated host variable may change without a client cvar callback.
-- Share the Life client's existing settings check for client-only bodies.
local priorRate
function Voice.Settings()
 local K=Life.model
 local rate=K.VoiceRate('reaction')
 if priorRate and rate~=priorRate then
  local now=CurTime()
  for _,r in pairs(Life.here) do if r.mind then K.VoiceChanged(r.mind,now,false,priorRate,rate) end end
 end
 priorRate=rate
end
function Voice.Go()
 Voice.going=true listens()
 hook.Add('PlayerStartVoice','MMDHL.Life',function(ply) Voice.Talks(ply,true) end) hook.Add('PlayerEndVoice','MMDHL.Life',function(ply) Voice.Talks(ply,false) end)
end
function Voice.Rest()
 Voice.going,whose,looksAt,priorRate=nil,nil,nil,nil
 stopBreath()
 timer.Remove('MMDHL.LifeBreaths') timer.Remove('MMDHL.LifeTalk')
 hook.Remove('PlayerStartVoice','MMDHL.Life') hook.Remove('PlayerEndVoice','MMDHL.Life')
 for ply in pairs(talking) do talking[ply]=nil end
 for r in pairs(playing) do stopClip(r) playing[r]=nil end
 if next(tails) then finish(true) end
end
