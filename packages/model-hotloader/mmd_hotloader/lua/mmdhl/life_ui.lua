-- Life and feelings: the settings (life.lua), a sub-tab of the Model Hotloader library's Physics & Performance tab and a section
-- of the Utilities Characters page, the same rows on both through physics_settings.lua's mmdhl.SettingsTab and
-- mmdhl.SettingsForm; and the right-click menu of a character. First what one wants to play with: the character in front of
-- you with her voice, her temper and buttons to try. Then how they feel and how loud they are. The rest is folded away.
-- What the server decides only its host changes; everyone else sees it greyed. Nothing here runs while the page is closed.
local L=mmdhl.L
local Life=mmdhl.life
if not Life then return end
local K=Life.model
local function host() return game.SinglePlayer() or (IsValid(LocalPlayer()) and LocalPlayer():IsListenServerHost()) end
local function enable(p,on)
 p:SetEnabled(on)
 for _,child in ipairs(p.GetChildren and p:GetChildren() or {}) do enable(child,on) end
end
local function serverRow(p)
 p.MMDHLServer=true
 local think=p.Think
 p.Think=function(self)
  if think then think(self) end
  local on=host()
  if self.MMDHLHost~=on then self.MMDHLHost=on enable(self,on) self:SetAlpha(on and 255 or 120) end
 end
 return p
end
local function slider(ui,name,label,min,max,hint,decimals)
 local p=ui.number(label,min,max,decimals or 0,hint) p:SetConVar(name) p:SetDefaultValue(tonumber(Life.DEFAULTS[name])) return p
end
-- A list of choices: {label, value}; get() gives the value it stands at (nil and a text: nothing to choose), set(value) is
-- called when somebody picks one.
local function choice(ui,label,hint,choices,get,set)
 local box=ui.combo(label,hint)
 for _,c in ipairs(choices) do box:AddChoice(c[1],c[2]) end
 box.OnSelect=function(self,_,_,value)
  if not self.MMDHLFilling and (not self.MMDHLServer or host()) then
   set(value)
   -- Read back the accepted choice even if a failed save leaves the previous value active.
   self.MMDHLShown=nil
  end
 end
 local think=box.Think
 box.Think=function(self)
  if think then think(self) end
  if (self.nextUpdate or 0)>RealTime() or self:IsMenuOpen() then return end self.nextUpdate=RealTime()+.2
  local value,empty=get()
  if self.MMDHLShown~=value or self.MMDHLEmpty~=empty then
   self.MMDHLShown,self.MMDHLEmpty=value,empty
   local text=empty or ''
   for _,c in ipairs(choices) do if c[2]==value then text=c[1] end end
   self.MMDHLFilling=true self:SetValue(text) self.MMDHLFilling=nil
   local on=empty==nil and (not self.MMDHLServer or host())
   enable(self,on) self:SetAlpha(on and 255 or 130)
  end
 end
 return box
end
-- The label is displayed in the current language. Only the numeric mode goes into a save.
local function modes(ui,name,label,labels,shared,hint)
 local values={} for i,text in ipairs(labels) do values[i]={text,i-1} end
 local key=name:sub(#'mmdhl_life_'+1)
 local box=choice(ui,label,hint,values,function() return math.floor(Life.Number(key)) end,
  function(value) RunConsoleCommand(name,tostring(value)) end)
 box.MMDHLConVar=name
 if shared then serverRow(box) end
 return box
end
-- Is the add-on "Sound Muffler Extended" here? (The sounds' part moves its hook to the end once a map: then it is in no list of hooks.)
local function muffler()
 if not GetConVar('nlsounds_muffler_last') then return false end
 for name in pairs(hook.GetTable().EntityEmitSound or {}) do if isstring(name) and name:find('SMEMuffler$') then return true end end
 for _,addon in ipairs(engine.GetAddons() or {}) do if tostring(addon.wsid)=='3529402381' and addon.mounted then return true end end
 return false
end
-- Several small buttons in one row: a button's own row, with its face taken off.
local function buttons(ui,list)
 local row=ui.action('',function() end)
 row:SetText('') row.Paint=function() end row:SetCursor('arrow')
 local made={}
 for i,b in ipairs(list) do
  local p=row:Add('DButton') p:SetText(b[1]) p:SetFont(row:GetFont() or 'DermaDefault') p:SetTooltip(b[3] or '') p.DoClick=b[2] made[i]=p
  -- (On the library's tab as flat as its other buttons.)
  if not ui.form then
   p:SetTextColor(Color(31,43,58))
   p.Paint=function(self,w,h) draw.RoundedBox(4,0,0,w,h,self:IsDown() and Color(178,205,232) or self:IsHovered() and Color(207,223,240) or Color(225,234,243)) end
  end
 end
 row.PerformLayout=function(_,w,h)
  local gap=math.max(4,math.floor(h*.16)) local each=(w-gap*(#made-1))/#made
  for i,p in ipairs(made) do p:SetPos(math.floor((i-1)*(each+gap)),0) p:SetSize(math.floor(each),h) end
 end
 return row,made
end
local function temperName(id) return L('life.temper.'..id) end -- i18n-keys: life.temper.balanced life.temper.cheerful life.temper.gentle life.temper.shy life.temper.brave life.temper.cool life.temper.sleepy
local function tempers() local list={} for _,t in ipairs(K.TEMPERS) do list[#list+1]={temperName(t.id),t.id} end return list end
local function voices()
 local list={{L'life.voice.none','none'}}
 for _,v in ipairs(Life.voice and Life.voice.Names() or {}) do 
  -- (A voice's description says more than a list can show: its first words.)
  local style=isstring(v.style) and v.style:match('^[^:]+') or ''
  list[#list+1]={style~='' and (v.name..'  ·  '..style) or v.name,v.id}
 end
 return list
end
-- What the character in front of the player is now: her entity, temper and voice by their ids.
local aimFrame,selection=nil,setmetatable({},{__mode='v'})
local function before()
 -- The voice, temper, profile and preview all refer to the same selection during a frame.
 local now=FrameNumber and FrameNumber()
 if not now or now~=aimFrame then aimFrame,selection[1]=now,Life.Aimed and Life.Aimed() end
 local ent=selection[1]
 local r=IsValid(ent) and Life.here[ent]
 if not r then return nil end
 local v=Life.voice and Life.voice.Names()[r.voiceAt or 0]
 return ent,K.TEMPERS[r.temper or 1] and K.TEMPERS[r.temper or 1].id,v and v.id or 'none'
end
local function nameOf(ent)
 local asset=mmdhl.GetAsset(ent)
 local entry=mmdhl.library and mmdhl.library.Row and mmdhl.library.Row(asset)
 return entry and (mmdhl.names and mmdhl.names.EntryName('character',entry) or entry.name) or L'life.this.unnamed'
end
local function ask(what,value) local ent=before() if ent then Life.Ask(ent,what,value) end end
local function chooseVoice(ent,id,token)
 if Life.Ask(ent,'voice',id,token)==false then return end
 if Life.voice and Life.voice.Sample then Life.voice.Sample(ent,id) end
end
local function reset(d)
 local c=GetConVar(d[1])
 if c and tonumber(c:GetString())~=tonumber(d[2]) then RunConsoleCommand(d[1],d[2]) end
end
local function restore()
 for _,d in ipairs(Life.CLIENT_SETTINGS) do reset(d) end
 if host() then
  for _,d in ipairs(Life.SETTINGS) do if d[1]~='mmdhl_life' then reset(d) end end
  -- (The Dynamic Active Ragdoll's, shown on this page.)
  local push=GetConVar('mmdhl_active_ragdoll_push') if push then RunConsoleCommand(push:GetName(),push:GetDefault()) end
  if muffler() then RunConsoleCommand('nlsounds_muffler_last',GetConVar('nlsounds_muffler_last'):GetDefault()) end
 end
end
-- Copy the current EEER damage cutoff only on request. Server variables on guests are read-only.
local function importPassive(ui)
 local on,at,cap=GetConVar('sv_rpe_totaldmg_disable_enable'),GetConVar('sv_rpe_totaldmg_disable_threshold'),GetConVar('sv_rpe_damage_scale')
 if not (on and at and cap) then ui.text(L'life.passive.missing') return end
 local function values()
  return on:GetBool() and math.Clamp(at:GetFloat(),0,10000) or 0,math.Clamp(cap:GetFloat(),.1,1000)
 end
 local button=serverRow(ui.action(L'life.passive.import',function()
  if not host() then return end
  local damage,limit=values()
  RunConsoleCommand('mmdhl_life_passive_cap',tostring(limit))
  RunConsoleCommand('mmdhl_life_passive_after',tostring(damage))
 end))
 local think=button.Think
 button.Think=function(self)
  if think then think(self) end
  if (self.nextUpdate or 0)>RealTime() then return end self.nextUpdate=RealTime()+.5
  local damage,limit=values()
  if self.damage~=damage or self.limit~=limit then
   self.damage,self.limit=damage,limit
   self:SetTooltip(L('life.passive.import.tooltip',{damage=damage,cap=limit}))
  end
 end
end

local function faceRows(ui)
 ui.advanced(L'life.face.settings')
 ui.text(L'life.face.controls')
 if Life.FaceControlsAvailable and not Life.FaceControlsAvailable() then ui.text(L'life.face.older') end
 serverRow(slider(ui,'mmdhl_life_composure',L'life.composure',0,100,L'life.composure.tooltip'))
 serverRow(slider(ui,'mmdhl_life_hit_refresh',L'life.hit_refresh',0,1500,L'life.hit_refresh.tooltip'))
 serverRow(slider(ui,'mmdhl_life_hit_extend',L'life.hit_extend',0,3000,L'life.hit_extend.tooltip'))
 serverRow(ui.check('mmdhl_life_passive_face',L'life.passive_face',L'life.passive_face.tooltip'))
 modes(ui,'mmdhl_life_passive_eyes',L'life.passive_eyes',
  {L'life.eyes.off',L'life.eyes.natural',L'life.eyes.up',L'life.eyes.freeze',L'life.eyes.rest',L'life.eyes.random',L'life.eyes.closed'},true)
 ui.text(L'life.eyes.help')
 serverRow(slider(ui,'mmdhl_life_passive_open',L'life.passive_open',0,100))
 serverRow(slider(ui,'mmdhl_life_passive_up',L'life.passive_up',0,100))
 serverRow(slider(ui,'mmdhl_life_passive_settle',L'life.passive_settle',50,8000))
 serverRow(slider(ui,'mmdhl_life_passive_roll',L'life.passive_roll',0,100))
 serverRow(slider(ui,'mmdhl_life_passive_hold',L'life.passive_hold',0,5000))
 serverRow(slider(ui,'mmdhl_life_passive_mouth_min',L'life.passive_mouth_min',0,100))
 serverRow(slider(ui,'mmdhl_life_passive_mouth_max',L'life.passive_mouth_max',0,100))
 ui.main()
end

local function movementRows(ui)
 ui.advanced(L'life.movement')
 serverRow(ui.check('mmdhl_life_guard_wound',L'life.guard_wound'))
 serverRow(ui.check('mmdhl_life_grip',L'life.grip'))
 serverRow(ui.check('mmdhl_life_organic',L'life.organic'))
 serverRow(ui.check('mmdhl_life_reflex',L'life.reflex'))
 serverRow(ui.check('mmdhl_life_death_stiff',L'life.death_stiff'))
 serverRow(ui.check('mmdhl_life_death_motion',L'life.death_motion'))
 serverRow(slider(ui,'mmdhl_life_quiet_chance',L'life.quiet_chance',0,100,L'life.quiet_chance.tooltip'))
 serverRow(slider(ui,'mmdhl_life_quiet_strength',L'life.quiet_strength',0,100,L'life.quiet_strength.tooltip'))
 ui.text(L'life.passive.help')
 serverRow(slider(ui,'mmdhl_life_passive_after',L'life.passive_after',0,10000,L'life.passive.help',1))
 serverRow(slider(ui,'mmdhl_life_passive_cap',L'life.passive_cap',.1,1000,L'life.passive_cap.tooltip',1))
 importPassive(ui)
 ui.main()
end

local function budgetRows(ui)
 ui.advanced(L'life.performance')
 ui.text(L'life.performance.help')
 serverRow(slider(ui,'mmdhl_life_moving_budget',L'life.moving_budget',1,20))
 serverRow(slider(ui,'mmdhl_life_passive_budget',L'life.passive_budget',1,20))
 serverRow(slider(ui,'mmdhl_life_nerve_budget',L'life.nerve_budget',1,20))
 local status,limits=ui.status(),{}
 status.Think=function(self)
  if (self.nextUpdate or 0)>RealTime() then return end self.nextUpdate=RealTime()+.5
  Life.last.Limits(limits,Life.Number('moving_budget'),Life.Number('passive_budget'),Life.Number('nerve_budget'))
  if self.total~=limits.limit or self.passive~=limits.passive or self.nerves~=limits.nerves then
   self.total,self.passive,self.nerves=limits.limit,limits.passive,limits.nerves
   self:SetText(L('life.performance.effective',limits))
  end
 end
 serverRow(slider(ui,'mmdhl_life_seed',L'life.seed',0,65535,L'life.seed.tooltip'))
 ui.main()
end

local function preview(ui)
 local status,moment=nil,'hurt4'
 choice(ui,L'life.preview.kind',nil,{
  {L'life.preview.light','hurt1'},{L'life.preview.medium','hurt2'},{L'life.preview.heavy','hurt3'},{L'life.preview.weak','hurt4'},
  {L'life.preview.fear','fear'},{L'life.preview.strain','strain'},{L'life.preview.tired','tired'},
  {L'life.preview.winded','winded'},{L'life.preview.laugh','laugh'}},
  function() return moment end,function(id) moment=id end)
 local errors={muted=L'life.preview.muted',missing=L'life.preview.missing',unmatched=L'life.preview.unmatched',failed=L'life.preview.failed'}
 ui.action(L'life.preview.listen',function()
  status.expires=RealTime()+5
  local ent,_,voice=before()
  if not ent then status:SetText(L'life.this.nobody') return end
  local v=Life.voice
  if not v or not v.Sample then status:SetText(errors.missing) return end
  if voice=='none' then status:SetText(L'life.voice.none') return end
  local ok,reason=v.Sample(ent,voice,moment)
  status:SetText(ok and L'life.preview.played' or errors[reason] or errors.failed)
 end)
 status=ui.status()
 local hint=L'life.preview.relative'
 status:SetText(hint)
 local think=status.Think
 status.Think=function(self)
  if think then think(self) end
  if self.expires and RealTime()>=self.expires then self:SetText(hint) self.expires=nil end
 end
end

local function audioRows(ui)
 ui.advanced(L'life.mix')
 ui.text(L'life.mix.help')
 ui.check('mmdhl_life_voice_mix',L'life.voice_mix',L'life.voice_mix.tooltip')
 slider(ui,'mmdhl_life_pain_volume',L'life.pain_volume',0,200)
 slider(ui,'mmdhl_life_fear_volume',L'life.fear_volume',0,200)
 slider(ui,'mmdhl_life_exertion_volume',L'life.exertion_volume',0,200)
 modes(ui,'mmdhl_life_player_reactions',L'life.player_reactions',
  {L'life.player_reactions.off',L'life.player_reactions.others',L'life.player_reactions.self',L'life.player_reactions.all'},false,L'life.player_reactions.help')
 slider(ui,'mmdhl_life_social_volume',L'life.social_volume',0,200)
 slider(ui,'mmdhl_life_passive_volume',L'life.passive_volume',0,200)
 slider(ui,'mmdhl_life_breath_idle',L'life.breath_idle',0,200)
 slider(ui,'mmdhl_life_breath_effort',L'life.breath_effort',0,200)
 ui.check('mmdhl_life_voiced_tired',L'life.voiced_tired')
 preview(ui)
 slider(ui,'mmdhl_life_voice_count',L'life.voice_count',1,12)
 serverRow(slider(ui,'mmdhl_life_idle_frequency',L'life.idle_frequency',0,200))
 serverRow(slider(ui,'mmdhl_life_idle_crowd',L'life.idle_crowd',0,32,L'life.idle_crowd.tooltip'))
 serverRow(slider(ui,'mmdhl_life_reaction_frequency',L'life.reaction_frequency',0,200))
 ui.main()
 ui.advanced(L'life.speech')
 local options={L'life.stock.game',L'life.stock.replace',L'life.stock.mute'}
 modes(ui,'mmdhl_life_stock_speech',L'life.stock_speech',options,true,L'life.stock.help')
 modes(ui,'mmdhl_life_stock_injury',L'life.stock_injury',options,true,L'life.stock.help')
 ui.text(L'life.stock.help')
 ui.main()
end

local function rows(ui)
 if not ui.form then ui.text(L'life.title',true) end
 ui.text(L'life.intro')
 local status=ui.status()
 status.Think=function(p)
  if (p.nextUpdate or 0)>RealTime() then return end p.nextUpdate=RealTime()+.5
  local text,good
  if not Life.active then text=L'life.status.off'
  elseif not Life.Available() then text=L'life.status.unavailable'
  else local c=Life.Count() good=true text=c.alive>0 and L('life.status.alive',{count=c.alive,ms=string.format('%.2f',c.ms)}) or L'life.status.none' end
  if not host() then text=text..'  ·  '..L'physics_editor.anatomy.host_only' end
  if p:GetText()~=text then p:SetText(text) end
  p:SetTextColor(good and Color(36,120,64) or ui.muted)
 end
 serverRow(ui.check('mmdhl_life',L'life.enable',L'life.enable.tooltip'))
 -- The character in front of you.
 ui.text(L'life.this',true)
 local who=ui.status()
 who.Think=function(p)
  if (p.nextUpdate or 0)>RealTime() then return end p.nextUpdate=RealTime()+.3
  local ent=before() local text=ent and (ent==LocalPlayer() and L('life.this.you',{name=nameOf(ent)}) or nameOf(ent)) or L'life.this.nobody'
  if p:GetText()~=text then p:SetText(text) end p:SetTextColor(ent and Color(31,80,140) or ui.muted)
 end
 choice(ui,L'life.voice',L'life.voice.tooltip',voices(),function() local ent,_,v=before() if not ent then return nil,'' end return v end,function(id) local ent=before() if ent then chooseVoice(ent,id) end end)
 choice(ui,L'life.temper',L'life.temper.tooltip',tempers(),function() local ent,t=before() if not ent then return nil,'' end return t end,function(id) ask('temper',id) end)
 if Life.FaceProfiles and Life.FaceProfile then
  choice(ui,L'life.profile',L'life.profile.tooltip',Life.FaceProfiles(),function()
   local ent=before() if not ent then return nil,'' end
   local profile=Life.FaceProfile(ent)
   if not profile then return nil,L'life.profile.unavailable' end
   return profile
  end,function(id) local ent=before() if ent then Life.FaceProfile(ent,id) end end)
  if Life.FaceEditor then
   local editor=ui.action(L'life.profile.map',function() local ent=before() if ent then Life.FaceEditor(ent) end end)
   editor:SetTooltip(L'life.profile.help')
   local think=editor.Think
   editor.Think=function(self)
    if think then think(self) end
    if (self.nextUpdate or 0)>RealTime() then return end self.nextUpdate=RealTime()+.3
    local ent=before()
    local available=ent and Life.FaceProfile(ent)~=nil or false
    if self.MMDHLAvailable~=available then
     self.MMDHLAvailable=available enable(self,available) self:SetAlpha(available and 255 or 130)
    end
   end
  end
 end
 local try=buttons(ui,{{L'life.try.greet',function() ask'greet' end},{L'life.try.startle',function() ask'startle' end},{L'life.try.hurt',function() ask'hurt' end},{L'life.try.calm',function() ask'calm' end},{L'life.try.photo',function() ask'photo' end}})
 try:SetTooltip(L'life.try.tooltip')
 -- How they feel.
 ui.text(L'life.feel',true)
 serverRow(slider(ui,'mmdhl_life_feeling',L'life.feeling',0,150,L'life.feeling.tooltip'))
 serverRow(slider(ui,'mmdhl_life_lasting',L'life.lasting',25,300,L'life.lasting.tooltip'))
 serverRow(slider(ui,'mmdhl_life_lively',L'life.lively',0,150,L'life.lively.tooltip'))
 slider(ui,'mmdhl_life_breath',L'life.breath',0,200,L'life.breath.tooltip')
 serverRow(ui.check('mmdhl_life_muscles',L'life.muscles',L'life.muscles.tooltip'))
 -- A hostile character's ground attacks use the same setting as the Active page.
 local push=GetConVar('mmdhl_active_ragdoll_push')
 if push then
  local p=ui.number(L'life.push',0,push:GetMax() or 100,0,L'life.push.tooltip') p:SetConVar('mmdhl_active_ragdoll_push') p:SetDefaultValue(tonumber(push:GetDefault()) or 100) serverRow(p)
 end
 serverRow(ui.check('mmdhl_life_guns',L'life.guns',L'life.guns.tooltip'))
 if Life.DEFAULTS.mmdhl_life_head_faint then
  serverRow(slider(ui,'mmdhl_life_head_faint',L'life.head_faint',0,100,L'life.head_faint.tooltip'))
 end
 serverRow(choice(ui,L'life.ragdoll_state',L'life.ragdoll_state.tooltip',{{L'life.state.awake',0},{L'life.state.asleep',1},{L'life.state.lifeless',2}},
  function() return math.floor(Life.Number('ragdoll_state')) end,function(v) RunConsoleCommand('mmdhl_life_ragdoll_state',tostring(v)) end))
 -- Whoever is killed, in the order it happens: they hold on, lie there without a will, and the dead answer what is done to them.
 ui.text(L'life.after',true)
 serverRow(slider(ui,'mmdhl_life_dying',L'life.dying',0,180,L'life.dying.tooltip'))
 serverRow(slider(ui,'mmdhl_life_out',L'life.out',0,120,L'life.out.tooltip'))
 serverRow(slider(ui,'mmdhl_life_twitch',L'life.twitch',0,150,L'life.twitch.tooltip'))
 serverRow(slider(ui,'mmdhl_life_reactions',L'life.reactions',0,200,L'life.reactions.tooltip'))
 serverRow(ui.check('mmdhl_life_run_on',L'life.run_on'))
 serverRow(ui.check('mmdhl_life_headshot',L'life.headshot',L'life.headshot.tooltip'))
 serverRow(slider(ui,'mmdhl_life_mortal',L'life.mortal',0,300,L'life.mortal.tooltip'))
 faceRows(ui)
 movementRows(ui)
 -- Whose face is under water.
 ui.text(L'life.water',true)
 serverRow(ui.check('mmdhl_life_drown',L'life.drown',L'life.drown.tooltip'))
 serverRow(slider(ui,'mmdhl_life_drown_hold',L'life.drown_hold',5,60,L'life.drown_hold.tooltip'))
 serverRow(slider(ui,'mmdhl_life_drown_back',L'life.drown_back',0,120,L'life.drown_back.tooltip'))
 -- How loud they are.
 ui.text(L'life.sound',true)
 slider(ui,'mmdhl_life_voice',L'life.voice_volume',0,100,L'life.voice_volume.tooltip')
 slider(ui,'mmdhl_life_breath_sound',L'life.breath_volume',0,100,L'life.breath_volume.tooltip')
 slider(ui,'mmdhl_life_body_volume',L'life.body_volume',0,150,L'life.body_volume.tooltip')
 if muffler() then serverRow(ui.check('nlsounds_muffler_last',L'life.muffler',L'life.muffler.tooltip')) end
 audioRows(ui)
 budgetRows(ui)
 ui.advanced(L'life.more')
 ui.text(L'life.who')
 serverRow(ui.check('mmdhl_life_npcs',L'life.npcs',L'life.who.tooltip')) serverRow(ui.check('mmdhl_life_ragdolls',L'life.ragdolls',L'life.who.tooltip'))
 serverRow(ui.check('mmdhl_life_players',L'life.players',L'life.who.tooltip')) serverRow(ui.check('mmdhl_life_corpses',L'life.corpses',L'life.corpses.tooltip'))
 serverRow(ui.check('mmdhl_life_body_sounds',L'life.body_sounds',L'life.body_sounds.tooltip'))
 serverRow(slider(ui,'mmdhl_life_weight',L'life.weight',50,300,L'life.weight.tooltip'))
 serverRow(slider(ui,'mmdhl_life_float',L'life.float',0,200,L'life.float.tooltip'))
 ui.text(L'life.here')
 ui.check('mmdhl_life_show',L'life.show',L'life.show.tooltip') ui.check('mmdhl_life_gaze',L'life.gaze') ui.check('mmdhl_life_hands',L'life.hands') ui.check('mmdhl_life_lips',L'life.lips')
 slider(ui,'mmdhl_life_resting',L'life.resting',0,32,L'life.resting.tooltip')
 ui.main()
 ui.action(L'life.restore',restore)
 ui.text(L'life.restore.help')
end
function mmdhl.BuildLifeSettings(parent,s,fonts,styleChoices)
 local ui=mmdhl.SettingsTab(parent,s,fonts,styleChoices)
 rows(ui)
 return ui.root
end
function mmdhl.BuildLifeSettingsForm(form) rows(mmdhl.SettingsForm(form)) end

-- The right-click menu. One snapshot for the whole tree, including local edits.
local Active=mmdhl.active
if not (Active and Active.MenuTarget) then return end
Active.HasCharacterMenu=true
local function inspect(ent,ply)
 local kind=Active.MenuTarget(ent,ply)
 if not kind then return end
 local s=Life.active and Life.Selection and Life.Selection(ent) or nil
 if s and not Active.MenuAllowed(ent,ply,'mmdhl_life') then return end
 local operation,why=Active.ControllerOption(ent,ply)
 if not s and not operation and why~='existing' then return end
 local role=ent:GetNW2String('MMDHLActiveKind','')
 local npc=kind=='body' or kind=='npc' or role=='npc' or s and s.npc
 local driven=ent:GetNW2Bool('MMDHLActiveDriven',false)
 local denied=(npc or driven) and not Active.MenuAllowed(ent,ply,'mmdhl_active')
 local npcBlock=npc and (not Active.MenuRunning() and 'off' or kind=='npc' and
  (Active.BeforeActivation(ent) and 'existing' or Active.Setting('npcs',2)~=2 and 'npcs'))
 local independent=kind=='ragdoll' and not npc and (role=='' or role=='dummy') and ent:GetNW2Int('MMDHLFormerGeneration',0)==0
 if not s and not independent then return end
 -- A depleted airway can outlast submersion. The lower five bits only
 -- describe coverage and compression and must not invalidate an open menu.
 local depleted=Life.AIR and ent:GetNW2Int(Life.AIR,0)%64>=32 or false
 return {ent=ent,kind=kind,role=role,npc=npc,npcBlock=npcBlock,independent=independent,
  generation=ent:GetNW2Int('MMDHLGeneration',0),created=ent:GetCreationID(),asset=mmdhl.GetAsset(ent),
  driven=driven,denied=denied,depleted=depleted,record=Life.here[ent],selection=s,token=s and s.token or 0,
  state=s and s.state,operation=operation,why=why}
end
local function current(binding)
 local now=inspect(binding.ent,LocalPlayer())
 return now and now.created==binding.created and now.generation==binding.generation and now.asset==binding.asset
  and now.kind==binding.kind and now.npc==binding.npc and now.role==binding.role and now.driven==binding.driven
  and now.independent==binding.independent and now.denied==binding.denied and now.depleted==binding.depleted
  and now.npcBlock==binding.npcBlock and now.why==binding.why
  and now.record==binding.record and now.token==binding.token and now.state==binding.state and now.operation==binding.operation
end

-- DMenuOption reserves only 30 px beyond the text. Its inset alone is 32.
-- Allow room for the arrow and scrollbar, including when the font is enlarged.
local function fit(menu,option,label,hint)
 surface.SetFont(option:GetFont() or 'DermaDefault')
 local maxWidth=math.max(100,math.floor(ScrW()*.56))
 local width,height=surface.GetTextSize(label)
 if width+70>maxWidth then
  hint=hint and label..'\n'..hint or label
  local lo,hi=0,utf8.len(label) or 0
  local function prefix(n) return label:sub(1,(utf8.offset(label,n+1) or #label+1)-1)..'…' end
  while lo<hi do
   local n=math.ceil((lo+hi)*.5)
   if surface.GetTextSize(prefix(n))+70<=maxWidth then lo=n else hi=n-1 end
  end
  label=prefix(lo) width=surface.GetTextSize(label)
 end
 option:SetText(label)
 if hint then option:SetTooltip(hint) end
 menu:SetMinimumWidth(math.max(menu:GetMinimumWidth(),width+70))
 if height>16 then
  local layout=option.PerformLayout
  option.PerformLayout=function(self,w,h)
   layout(self,w,h) self:SetTall(height+6)
   if IsValid(self.SubMenuArrow) then self.SubMenuArrow:CenterVertical() end
  end
 end
end
local function limit(menu)
 menu:SetMaxHeight(math.floor(ScrH()*.68))
 local open=menu.Open
 menu.Open=function(self,x,y,skip,owner)
  if x and IsValid(owner) then
   self:InvalidateLayout(true)
   local left=owner:LocalToScreen(0,0)
   if x+self:GetWide()>ScrW() and left>ScrW()-x then x=math.max(1,left-self:GetWide()+3) end
  end
  return open(self,x,y,skip,owner)
 end
 return menu
end
local function group(menu,label,icon,hint)
 local sub,parent=menu:AddSubMenu(label)
 parent:SetIcon('icon16/'..icon..'.png')
 fit(menu,parent,label,hint)
 return limit(sub)
end
local function item(menu,b,label,action,checked,hint,blocked)
 local option=menu:AddOption(label,function()
  if blocked then return end
  if not current(b) then chat.AddText(L'life.menu.stale') return end
  action()
 end)
 -- A check represents the last accepted value. Never toggle one locally.
 if checked then option:SetChecked(true) end
 if blocked then option:SetEnabled(false) end
 fit(menu,option,label,blocked or hint)
 return option
end
local function stateName(b)
 local state,s=b.state,b.selection
 if state=='passive' and s.manualPassive==false then return L'life.state.threshold' end
 if state=='out' and s.declining then return L'life.state.fatal' end
 if state=='out' and s.sleep then return L'life.state.sleep_faint' end
 local names={awake=L'life.state.awake',asleep=L'life.state.asleep',out=L'life.state.out',passive=L'life.state.passive',
  lifeless=L'life.state.lifeless',dead=L'life.state.dead',terminal=L'life.state.terminal',under=L'life.state.under',
  going=L'life.state.going',dying=L'life.state.dying'}
 return names[state] or L'life.status.off'
end
local function request(b,what,value) return function() Life.Ask(b.ent,what,value,b.token) end end
local function needsLife(b)
 return b.selection and (b.selection.declining or b.state=='lifeless' or b.state=='dead' or b.state=='terminal' or b.state=='dying')
end
local function states(menu,b)
 local title=stateName(b)
 local sub=group(menu,L'life.menu.state'..'  ·  '..title,'heart')
 if b.kind=='corpse' or b.npc and b.token==0 then
  item(sub,b,title,nil,true,nil,b.kind=='corpse' and L'life.menu.corpse' or L'life.menu.legacy')
  return
 end
 local s,state=b.selection,b.state
 local denied=b.denied and L'life.menu.denied'
 local inactive=b.npcBlock=='off' and L'life.menu.off' or b.npcBlock=='npcs' and L'life.menu.npcs'
  or b.npcBlock=='existing' and L'life.menu.existing'
 local final=state=='lifeless' or state=='dead' or state=='terminal'
 local unavailable=needsLife(b) and (b.npc and L'life.menu.corpse' or L'life.menu.revive_first')
 local wake=state=='out' or state=='asleep' or state=='passive' or s.sleep or s.passive
 local manual=state=='passive' and s.manualPassive~=false
 if state=='under' or state=='dead' or state=='dying' or state=='going'
  or state=='out' and (s.declining or b.token==0) or state=='passive' and not manual then
  item(sub,b,title,nil,true,nil,L'life.menu.automatic')
  sub:AddSpacer()
 end
 item(sub,b,L'life.menu.wake',request(b,'wake'),state=='awake',L'life.menu.wake.help',
  denied or unavailable or (state=='under' or b.depleted) and L'life.menu.air' or not wake and L'life.menu.already')
 item(sub,b,L'life.menu.sleep',request(b,'sleep'),state=='asleep',L'life.menu.sleep.help',
  denied or unavailable or inactive or state=='asleep' and L'life.menu.already')
 if b.token~=0 then
  item(sub,b,L'life.menu.faint',request(b,'faint'),state=='out' and not s.declining,L'life.menu.faint.help',
   denied or unavailable or inactive or state=='passive' and L'life.menu.wake_first' or state=='out' and L'life.menu.already')
  item(sub,b,L'life.menu.passive',request(b,'passive'),manual,L'life.menu.passive.help',
   denied or final and unavailable or inactive or manual and L'life.menu.already')
  if b.independent then
   item(sub,b,L'life.menu.kill',request(b,'kill'),state=='terminal',L'life.menu.kill.help',
    denied or state=='terminal' and L'life.menu.already' or final and unavailable)
  end
 end
 if b.independent then
  sub:AddSpacer()
  item(sub,b,L'life.menu.lifeless',request(b,'lifeless'),state=='lifeless',L'life.menu.lifeless.help',
   b.driven and L'life.menu.release_first' or state=='lifeless' and L'life.menu.already' or unavailable)
 end
end
local function physics(menu,b)
 local sub=group(menu,L'life.menu.physics','user_go')
 if needsLife(b) then
  item(sub,b,L'life.menu.alive',request(b,'awake'),nil,L'life.menu.alive.help',b.driven and L'life.menu.release_first')
  if not b.driven then return end
 end
 local reasons={off=L'life.menu.off',rig=L'life.menu.rig',wait=L'life.menu.stale',denied=L'life.menu.denied',
  wake=L'life.menu.wake_first',existing=L'life.menu.existing'}
 local label=b.driven and L'active.property.rest' or b.selection and L'life.menu.stand' or L'active.property.wake'
 local hint=b.driven and L'life.menu.rest.help' or L'life.menu.stand.help'
 item(sub,b,label,function() Active.RequestController(b.ent,b.operation,b.generation,b.token) end,nil,hint,
  not b.operation and (reasons[b.why] or L'life.menu.off'))
end
local function behaviour(menu,b)
 local sub=group(menu,L'life.menu.behaviour','user_comment')
 local r,ent=b.record,b.ent
 if r and not b.denied then
  local v=group(sub,L'life.voice','sound',L'life.voice.tooltip')
  local now=Life.voice and Life.voice.Names()[r.voiceAt or 0]
  for _,c in ipairs(voices()) do
   item(v,b,c[1],function() chooseVoice(ent,c[2],b.token) end,c[2]==(now and now.id or 'none'))
  end
  local t=group(sub,L'life.menu.temper','user_comment',L'life.temper.tooltip')
  for i,c in ipairs(tempers()) do item(t,b,c[1],request(b,'temper',c[2]),i==(r.temper or 1)) end
 else
  local reason=b.denied and L'life.menu.denied' or L'life.menu.hidden'
  item(sub,b,L'life.voice',nil,nil,nil,reason)
  item(sub,b,L'life.menu.temper',nil,nil,nil,reason)
 end
 local body=mmdhl.bodySound
 if body and body.SkinOf and body.SetSkin and b.asset then
  local skin=body.SkinOf(ent)
  local sound=group(sub,L'life.menu.falls','user_suit')
  for _,c in ipairs({{L'life.menu.clothed','clothed'},{L'life.menu.bare','bare'}}) do
   item(sound,b,c[1],function() body.SetSkin(b.asset,c[2]) end,c[2]==skin)
  end
 end
 local available=r and r.on and Life.FaceEditor and Life.FaceProfile and Life.FaceProfile(ent)~=nil
 if available and mmdhl.GetMorphs then
  local morphs=mmdhl.GetMorphs(ent)
  available=morphs and #morphs>0
 end
 item(sub,b,L'life.profile.map',function() Life.FaceEditor(ent) end,nil,L'life.profile.help',not available and L'life.profile.unavailable')
 sub:AddSpacer()
 local blocked=b.kind=='corpse' and L'life.menu.corpse' or needsLife(b) and L'life.menu.revive_first'
  or b.state~='awake' and L'life.menu.wake_first'
 item(sub,b,L'life.try.greet',request(b,'greet'),nil,nil,blocked)
 item(sub,b,L'life.try.startle',request(b,'startle'),nil,nil,blocked)
 item(sub,b,L'life.try.calm',request(b,'calm'),nil,L'life.try.tooltip',blocked)
end

-- Clipboard writes are synchronous and local only. An optional joint report
-- may arrive later, but only for the latest request on this same binding.
local function developer()
 local c=GetConVar('developer')
 return c and c:GetBool() or Active.Setting('debug',0)~=0 or Life.Trace~=nil
end
local function summary(b)
 local control=b.driven and L'physics.subtab.active' or b.kind=='npc' and L'life.menu.animation' or L'life.menu.free'
 return L('life.menu.summary',{index=b.ent:EntIndex(),generation=b.generation,state=stateName(b),
  control=control,stage=Life.Stage(b.ent) or '–'})
end
local pending,serial=nil,0
local function show(b)
 if not developer() then return end
 chat.AddText(summary(b))
 if b.token==0 or not (host() or LocalPlayer():IsAdmin()) or util.NetworkStringToID(Active.MENU_REPORT)==0 then return end
 serial=(serial+1)%65536
 pending=b
 timer.Simple(3,function() if pending==b then pending=nil end end)
 net.Start(Active.MENU_REPORT) net.WriteEntity(b.ent) net.WriteUInt(b.generation,32) net.WriteUInt(b.token,32)
 net.WriteUInt(serial,16) net.SendToServer()
end
net.Receive(Active.MENU_REPORT,function()
 local b=pending
 if not b or net.ReadUInt(16)~=serial then return end
 pending=nil
 if not developer() or not current(b) then return end
 local report=net.ReadString()
 if #report>0 and #report<=220 and not report:find('%c') then chat.AddText(L('life.menu.joints',{data=report})) end
end)
local function diagnostics(menu,b)
 local sub=group(menu,L'life.menu.diagnostics','information')
 item(sub,b,L'life.menu.show',function() show(b) end)
 item(sub,b,L'life.menu.copy',function()
  if developer() then SetClipboardText(summary(b)) chat.AddText(L'life.menu.copied') end
 end)
end
properties.Add('mmdhl_life',{
 MenuLabel='#mmdhl.life.menu',Order=605,MenuIcon='icon16/heart.png',
 Filter=function(_,ent,ply) return inspect(ent,ply)~=nil end,
 MenuOpen=function(_,option,ent)
  pending=nil
  local b=inspect(ent,LocalPlayer())
  if not b then option:SetEnabled(false) return end
  local menu=limit(option:AddSubMenu())
  fit(option.ParentMenu,option,L'life.menu')
  if b.selection then states(menu,b) end
  if b.independent then physics(menu,b) end
  if b.selection then behaviour(menu,b) end
  if developer() then diagnostics(menu,b) end
  local think,at=option.Think,0
  option.Think=function(self)
   if think then think(self) end
   if RealTime()<at then return end
   at=RealTime()+.25
   if not current(b) then
    self.Think=think self:SetEnabled(false) self:SetTooltip(L'life.menu.stale')
    menu:Hide() self.SubMenu=nil
   end
  end
 end,
 Action=function() end
})
