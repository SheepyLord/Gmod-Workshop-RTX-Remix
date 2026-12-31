-- Life and feelings, this screen's half (life.lua says how the parts fit together): what the server says of a character goes to
-- the natives (life.hpp), which make breath, blinks, looks, faces, hands and lips of it on their own threads. Ten times a
-- second the networked numbers of the characters whose world is here are compared with what the natives were told; only a
-- change costs a call. What happens (Life.NET) goes through at once. The finger controllers sample only their own cues.
--
-- A corpse that only this game has (its index is below zero) the server cannot speak for: it keeps a mind of its own here
-- for its last seconds.
local Life=mmdhl.life
local K,B,L,Voice=Life.model,Life.body,Life.last,Life.voice
local native=mmdhl.native
local number=Life.Number
local min,max,clamp=math.min,math.max,math.Clamp
Life.WATCH=.1
local here={}  -- entity -> {ent=, instance=, on=, who=, a=, b=, look=, kind=, ...}
Life.here=here
function Life.Available() return native~=nil and native.SetLife~=nil end
-- (What newer natives know: how far somebody is who dies, a breath that is held. Asked by trying, once: one name they do not know
-- makes them refuse a whole call, and she would have no feelings at all.)
local NEWER,knows={fading=true,held=true},nil
local function newer(r) if knows==nil then knows=native.LifeMood(r.instance,'fading',0)==true and native.LifeMood(r.instance,'held',0)==true end return knows end
function Life.Showing() return Life.active==true and Life.Available() and number('show')~=0 end

-- The host controls the performance. These local, optional preferences follow a model by its
-- complete asset id. A rig's ambiguous display label never redirects a choice to a different model.
-- A bridge may register the version getter late. Keep a valid answer for
-- that getter only. Never call a missing field, or compare an absent reply.
local checkedVersion={}
local function lifeVersion()
 local query=native and native.LifeVersion
 if type(query)~='function' then return 0 end
 if checkedVersion.query==query then return checkedVersion.value end
 local ok,value=pcall(query)
 local n=ok and tonumber(value)
 if not (n and n>=0 and n<math.huge and n%1==0) then return 0 end
 checkedVersion.query,checkedVersion.value=query,n
 return n
end
local capable=native and type(native.LifeProfile)=='function' and lifeVersion()>=6
function Life.FaceControlsAvailable() return capable==true end
local profilesPath='mmd_hotloader/life_faces.json'
local profiles,eeer,shareEEER
local styleNames={'default','dynamic','wince','grit','gasp','shout','subtle','expressive'}
local styles={default={-1,100},dynamic={0,100},wince={1,100},grit={2,100},gasp={3,100},shout={4,100},subtle={-1,70},expressive={-1,130}}
local channels={'mouth_a','mouth_i','mouth_u','mouth_e','mouth_o','mouth_clench','mouth_pain','mouth_pain_open','mouth_pain_cry'}
local function assetOf(r)
 local id=r.asset or mmdhl.GetAsset and mmdhl.GetAsset(r.ent)
 if type(id)=='string' and #id==64 and not id:find('[^a-f0-9]') then return id end
end
local function preferences(r)
 local id=assetOf(r)
 if not id then return end
 if profiles==false then return end
 if not profiles then
  local source=file.Read(profilesPath,'DATA')
  local raw=source and util.JSONToTable(source)
  if source and source~='' and type(raw)~='table' then profiles=false return end
  profiles=type(raw)=='table' and raw or {version=1,characters={}}
  if profiles.version~=1 or type(profiles.characters)~='table' then profiles=false return end
 end
 local saved=profiles.characters[id]
 return type(saved)=='table' and saved or nil,id
end
local faceEffects={'tears','sweat','blush'}
local modes={auto=0,off=1,fitted=2}
local function effect(p,key)
 local value=p and type(p.effects)=='table' and p.effects[key]
 if value and modes[value] then return value end
 return p and p.graphics and 'fitted' or 'auto'
end
local function effectMask(p)
 if not p then return 0 end
 return modes[effect(p,'tears')]+4*modes[effect(p,'sweat')]+16*modes[effect(p,'blush')]
end
local function applyProfile(r)
 if not (capable and r.on) then return end
 local p=preferences(r)
 local style=p and styles[p.style] and p.style or 'default'
 local f=styles[style]
 local mask=effectMask(p)
 native.LifeProfile(r.instance,f[1],f[2],r.stage or 1,mask==42,mask)
 if Life.Trace then Life.Trace(r.ent,'face','profile',style,'strength',f[2],'stage',r.stage or 1,'effects',mask) end
end
-- EEER's own response curves belong to its animator. Read only matching, explicitly
-- assigned mouth slots, at most once per map or when the setting is enabled again.
local function inherited(r)
 if not (shareEEER and r.ent.GetModel and mmdhl.IsCarrierModel) then return end
 local model=r.ent:GetModel()
 if not mmdhl.IsCarrierModel(model) then return end
 if not eeer then
  eeer={}
  local saved=util.JSONToTable(file.Read('rpe_transition/model_profiles.json','DATA') or '')
  if type(saved)=='table' and type(saved.profiles)=='table' then
   for _,p in pairs(saved.profiles) do
    if type(p)=='table' and type(p.mapping)=='table' and type(p.assigned_models)=='table' then
     for _,path in ipairs(p.assigned_models) do
      if type(path)=='string' and mmdhl.IsCarrierModel(path) then
       local key=path:lower()
       if eeer[key]==nil then eeer[key]=p.mapping else eeer[key]=false end
      end
     end
    end
   end
  end
 end
 return eeer[model:lower()]
end
local function applyMap(r,p,strict)
 if not (capable and type(native.LifeMouthMap)=='function' and r.on) then return false end
 local own=p and type(p.mapping)=='table' and p.mapping
 local old=inherited(r)
 if not own and not old then
  -- A rapid off/on can reclaim an instance while its old layer is still
  -- fading. Reconcile its previous mapping even though the Lua owner is new.
  if r.mapped or not r.profiled then native.LifeMouthMap(r.instance) r.mapped=nil end
  r.mouthChoices=nil
  return true
 end
 local morphs=mmdhl.GetMorphs(r.ent)
 if type(morphs)~='table' then return false end
 local names={}
 for i,m in ipairs(morphs) do
  if type(m.name)=='string' then names[m.name:lower()]=i-1 end
 end
 -- Use a unique original name only as a fallback. The numbered controller always wins.
 local original={}
 for i,m in ipairs(morphs) do
  if type(m.original)=='string' then
   local label=m.original:lower()
   if original[label]==nil then original[label]=i-1 else original[label]=false end
  end
 end
 local args={} local localArgs=old and {} or args
 for _,slot in ipairs(channels) do
  local selected=own and own[slot]
  local name=selected or old and old[slot]
  if type(name)=='string' then
   local id=name=='' and -1 or names[name:lower()] or original[name:lower()]
   if id then
    args[#args+1]=slot args[#args+1]=id
    if selected and localArgs~=args then localArgs[#localArgs+1]=slot localArgs[#localArgs+1]=id end
   elseif strict and selected then return false
   elseif Life.Trace then Life.Trace(r.ent,'face','mapping','missing','slot',slot) end
  end
 end
 local ok,bad=native.LifeMouthMap(r.instance,unpack(args))
 -- An incompatible old bundle must not silence a newer explicit selection.
 -- Retry the complete local set on its own. Owner-authored edits remain atomic.
 if not ok and old and #localArgs<#args then
  if Life.Trace then Life.Trace(r.ent,'face','mapping','eeer_incompatible','key',bad) end
  args=localArgs
  ok,bad=native.LifeMouthMap(r.instance,unpack(args))
 end
 if ok then
  r.mapped=#args>0 or nil
  -- The editor reports only slots accepted by the native writer. In particular
  -- a rejected inherited bundle leaves no phantom choices in the dropdowns.
  local accepted=r.mapped and {} or nil
  for i=1,#args,2 do
   local slot=args[i]
   local value=own and own[slot]
   accepted[slot]={name=value or old and old[slot],inherited=not value}
  end
  r.mouthChoices=accepted
 elseif not strict then native.LifeMouthMap(r.instance) r.mapped,r.mouthChoices=nil,nil end
 if Life.Trace then Life.Trace(r.ent,'face','mapping',ok and 'accepted' or 'incompatible','count',#args/2,'key',bad) end
 return ok==true
end
local function sameSlots(a,b)
 if a==b then return true end
 if type(a)~='table' or type(b)~='table' then return false end
 for k,v in pairs(a) do if b[k]~=v then return false end end
 for k,v in pairs(b) do if a[k]~=v then return false end end
 return true
end
local function save(r,p,remap)
 local before,id=preferences(r)
 if not id then return false end
 if (not before and not next(p)) or (before and before.style==p.style and before.graphics==p.graphics
  and sameSlots(before.mapping,p.mapping) and sameSlots(before.effects,p.effects)) then return true end
 if remap and not applyMap(r,p,true) then return false end
 profiles.characters[id]=next(p) and p or nil
 local ok
 if Life.SavePreference then ok=Life.SavePreference(profilesPath,profiles,true)
 else
  file.CreateDir('mmd_hotloader')
  local data=util.TableToJSON(profiles,true)
  ok=data and file.Write(profilesPath,data)~=false
 end
 if not ok then
  profiles.characters[id]=before
  if remap then applyMap(r,before) end
  if Life.Trace then Life.Trace(r.ent,'face','profile','save_failed') end
  return false,'save_failed'
 end
 for e,v in pairs(here) do if v.on and IsValid(e) and assetOf(v)==id then
  applyProfile(v)
  if remap and v~=r then applyMap(v,p) end
 end end
 return true
end
function Life.FaceProfiles()
 local list={}
 for _,id in ipairs(styleNames) do
  list[#list+1]={mmdhl.L('life.profile.'..id),id} -- i18n-keys: life.profile.default life.profile.dynamic life.profile.wince life.profile.grit life.profile.gasp life.profile.shout life.profile.subtle life.profile.expressive
 end
 return list
end
function Life.FaceProfile(ent,id)
 local r=here[ent] if not (r and capable) then return end
 local p,key=preferences(r)
 if not key then return end
 if not id then return p and styles[p.style] and p.style or 'default' end
 if not styles[id] then return false end
 local nextProfile={}
 for k,v in pairs(p or {}) do nextProfile[k]=v end
 nextProfile.style=id~='default' and id or nil
 return save(r,nextProfile)
end
-- Mapping never writes a model, the server's flexes, or EEER's file. Exposed to
-- the editor and to test tools as one atomic operation per selected slot.
function Life.FaceMap(ent,slot,name)
 local r=here[ent]
 if not (r and capable and r.on) then return false end
 local current,key=preferences(r)
 if not key then return false end
 local p={}
 for k,v in pairs(current or {}) do p[k]=v end
 if slot=='graphics' then p.graphics=name==true or nil p.effects=nil
 elseif slot=='reset' then p.mapping,p.graphics,p.effects=nil,nil,nil
 elseif slot=='tears' or slot=='sweat' or slot=='blush' then
  if not modes[name] then return false end
  local chosen={}
  for _,k in ipairs(faceEffects) do
   local v=slot==k and name or effect(p,k)
   if v~='auto' then chosen[k]=v end
  end
  p.effects=next(chosen) and chosen or nil p.graphics=nil
  return save(r,p)

 else
  local found=false
  for _,k in ipairs(channels) do if slot==k then found=true break end end
  if not found or name~=nil and type(name)~='string' then return false end
  local map={}
  if type(p.mapping)=='table' then for k,v in pairs(p.mapping) do map[k]=v end end
  map[slot]=name p.mapping=next(map) and map or nil
 end
 return save(r,p,slot~='graphics')
end
function Life.FaceEditor(ent)
 local r=here[ent]
 if not (IsValid(ent) and r and capable and r.on and type(native.LifeMouthMap)=='function') then return end
 local _,id=preferences(r) if not id then return end
 local morphs=mmdhl.GetMorphs(ent)
 if not morphs or #morphs==0 then return end
 local L,ui=mmdhl.L,mmdhl.UI
 local s,fonts
 if ui then s,fonts=ui.metrics()
 else s=function(v) return v end fonts={Body='DermaDefault',Strong='DermaDefaultBold',Small='DermaDefault'} end
 local width,height=ScrW(),ScrH()
 local edge=min(s(16),math.floor(width/40),math.floor(height/32))
 local w=min(width-2*edge,clamp(math.floor(width*.36),s(348),s(474)))
 local h=min(height-2*edge,s(717)+26)
 local narrow,compact=w<s(395),h<s(701)
 local lineH,gap=s(compact and 28 or 32),s(4)
 local instance,generation=r.instance,ent:GetNW2Int('MMDHLGeneration',0)
 if IsValid(Life.FaceWindow) then Life.FaceWindow:Close() end
 local frame=vgui.Create('DFrame')
 frame:SetTitle(L'life.profile.map') frame:SetSize(w,h)
 frame:SetPos(width-edge-w,math.floor((height-h)/2)) frame:SetScreenLock(true)
 frame:SetDeleteOnClose(true)
 -- Own only a library window which was visible when this editor opened.
 -- Close and deferred removal can both run, even after a new editor opens.
 local library,suspended,ended=mmdhl.window,false,false
 local function release()
  if ended then return end
  ended=true
  if Life.FaceWindow~=frame then return end
  Life.FaceWindow=nil
  if suspended and library==mmdhl.window and IsValid(library) then
   library:SetVisible(true) library:MakePopup()
  end
 end
 local onClose,onRemove=frame.OnClose,frame.OnRemove
 frame.OnClose=function(self,...) release() if onClose then onClose(self,...) end end
 frame.OnRemove=function(self,...) release() if onRemove then onRemove(self,...) end end
 local function valid()
  return not ended and Life.FaceWindow==frame and IsValid(frame) and IsValid(ent) and Life.Showing() and r==here[ent] and r.on and not r.failed
   and r.instance==instance and assetOf(r)==id and ent:GetNW2Int('MMDHLGeneration',0)==generation
 end
 local function active()
  if valid() then return true end
  if not ended and IsValid(frame) then frame:Close() end
  return false
 end
 local function mayTry()
  return ent:EntIndex()>0 and not (r.locked or r.face or r.kind=='dance' or r.kind=='posed' or ent:GetNW2Bool('MMDHLFaceHeld',false))
 end

 local ink,muted,accent=Color(31,43,58),Color(77,94,113),Color(34,109,185)
 local paper=Color(246,248,251)
 local panel=frame:Add('DPanel') panel:Dock(FILL)
 panel.Paint=function(_,pw,ph) draw.RoundedBox(0,0,0,pw,ph,paper) end
 panel:DockPadding(s(12),s(9),s(12),s(11))
 local function row(parent,class,tall,space)
  local p=parent:Add(class) p:Dock(TOP) p:SetTall(tall)
  p:DockMargin(0,0,parent==panel and 0 or s(5),space or gap)
  return p
 end
 local function button(parent,text,click,primary)
  if ui then return ui.button(parent,text,click,lineH,fonts.Body,primary) end
  local p=parent:Add('DButton') p:SetText(text) p:SetFont(fonts.Body) p.DoClick=click return p
 end
 -- The closed selector shows the full name on hover. Trim only the displayed
 -- label, never the value passed to the native map or the names in the menu.
 local function show(box,text,hint)
  box:SetTooltip(hint or text)
  if surface and utf8 and utf8.sub and utf8.len and box:GetWide()>s(60) then
   surface.SetFont(fonts.Body)
   local room=box:GetWide()-s(34)
   if surface.GetTextSize(text)>room then
    local left,right=0,utf8.len(text) or 0
    while left<right do
     local n=math.ceil((left+right)/2)
     if surface.GetTextSize(utf8.sub(text,1,n)..'…')<=room then left=n else right=n-1 end
    end
    text=utf8.sub(text,1,left)..'…'
   end
  end
  box:SetValue(text)
 end
 local function selector(parent,text)
  local line=row(parent,'DPanel',lineH+(narrow and s(20) or 0))
  line:SetPaintBackground(false)
  local label=line:Add('DLabel') label:SetText(text) label:SetFont(fonts.Body) label:SetTextColor(ink)
  if narrow then label:Dock(TOP) label:SetTall(s(20))
  else
   label:Dock(LEFT) label:SetWide(s(134))
   if surface then
    surface.SetFont(fonts.Body)
    if surface.GetTextSize(text)>s(128) then label:SetFont(fonts.Small) end
   end
  end
  local box=line:Add('DComboBox') box:Dock(FILL)
  if ui then ui.styleChoices(box,s,fonts.Body) else box:SetFont(fonts.Body) box:SetSortItems(false) end
  return box
 end
 local function description(parent,text)
  local p=row(parent,'DLabel',s(36),s(6))
  p:SetFont(fonts.Small) p:SetTextColor(muted) p:SetText(text) p:SetWrap(true) p:SetAutoStretchVertical(true)
 end
 -- Keep the target and trial actions at hand while the player scrolls through
 -- the mouth shapes. A trial always names this actor, never a later aim trace.
 local entry=mmdhl.library and mmdhl.library.Row and mmdhl.library.Row(id)
 local name=entry and entry.name
 local who=row(panel,'DLabel',s(26),s(6))
 who:SetFont(fonts.Strong) who:SetTextColor(accent) who:SetWrap(true)
 who:SetText(name or L'life.this') who:SetTooltip(name or L'life.this')
 local styles=Life.FaceProfiles()
 local pick=selector(panel,L'life.profile')
 local titles={}
 for _,choice in ipairs(styles) do pick:AddChoice(choice[1],choice[2]) titles[choice[2]]=choice[1] end
 local actions=row(panel,'DPanel',narrow and s(40) or s(34),s(10)) actions:SetPaintBackground(false)
 local trials={}
 for i,choice in ipairs({{L'life.try.hurt','hurt'},{L'life.try.startle','startle'},{L'life.try.calm','calm'}}) do
  local verb=choice[2]
  local p=button(actions,choice[1],function()
   if active() and mayTry() then Life.Ask(ent,verb) end
  end,i==1)
  p:SetTooltip(L'life.try.tooltip') p:SetEnabled(mayTry())
  if narrow then p:SetWrap(true) end
  trials[i]=p
 end
 actions.PerformLayout=function(_,aw,ah)
  local size=math.floor((aw-2*gap)/3)
  for i,p in ipairs(trials) do
   local x=(i-1)*(size+gap)
   p:SetPos(x,0) p:SetSize(i==3 and aw-x or size,ah)
  end
 end
 local footer=panel:Add('DPanel') footer:Dock(BOTTOM) footer:SetTall(s(narrow and 44 or 34))
 footer:DockMargin(0,s(9),0,0) footer:SetPaintBackground(false)
 local close=button(footer,L'common.close',function() frame:Close() end,true)
 close:Dock(RIGHT) close:SetWide(s(narrow and 76 or 92)) close:DockMargin(gap,0,0,0)
 local reset=button(footer,L'life.profile.clear',function()
  if not active() then return end
  Life.FaceMap(ent,'reset')
  frame:Close()
 end)
 reset:Dock(FILL) if narrow then reset:SetWrap(true) end

 local scroll=panel:Add('DScrollPanel') scroll:Dock(FILL)
 description(scroll,L'life.profile.graphics')
 local names={L'life.profile.tears',L'life.profile.sweat',L'life.profile.blush'}
 local values={auto=L'life.profile.automatic',off=L'life.profile.off',fitted=L'life.profile.fitted'}
 local boxes,artwork={},{}
 local dependent={mouth_clench='teeth',mouth_pain='ache',mouth_pain_open='acheOpen',mouth_pain_cry='acheCry'}
 -- Store changing selections on a table. This callback runs both while
 -- the editor is being built and after the enclosing function has returned.
 local displayed={}
 local function refresh()
  local profile=preferences(r)
  local seen=r.mouthChoices
  displayed.profile,displayed.choices=profile,seen
  -- Recheck only when the editor opens or a selection changes. A disabled
  -- opening must never leave a dependent shape looking active in this menu.
  local detail=type(native.LifeInfo)=='function' and native.LifeInfo(instance,true)
  local omitted=detail and detail.omitted
  show(pick,titles[Life.FaceProfile(ent)] or L'life.profile.unavailable',L'life.profile.tooltip')
  for key,box in pairs(artwork) do show(box,values[effect(profile,key)]) end
  for slot,box in pairs(boxes) do
   local choice=seen and seen[slot]
   local text=choice and (choice.name=='' and values.off or choice.name) or values.auto
   if choice and choice.inherited then text='EEER · '..text end
   if omitted and omitted[dependent[slot]]=='closing shape needs an opening vowel' then
    text=L'life.profile.needs_vowel'..' · '..text
   end
   show(box,text)
  end
 end
 pick.OnSelect=function(_,_,_,style)
  if not active() then return end
  Life.FaceProfile(ent,style) refresh()
 end
 for i,k in ipairs(faceEffects) do
  local key=k
  local box=selector(scroll,names[i]) artwork[key]=box
  for _,mode in ipairs({'auto','off','fitted'}) do box:AddChoice(values[mode],mode) end
  box.OnSelect=function(_,_,_,mode)
   if not active() then return end
   Life.FaceMap(ent,key,mode) refresh()
  end
 end
 description(scroll,L'life.profile.help')
 local labels={'A','I','U','E','O',L'active.hit_grit',L'active.face_pain'..' 1',L'active.face_pain'..' 2',L'active.face_pain'..' 3'}
 for i,key in ipairs(channels) do
  local slot=key
  local box=selector(scroll,labels[i]) boxes[slot]=box
  local open=box.OpenMenu
  box.OpenMenu=function(self,...)
   if not active() then return end
   if not self.filled then
    self.filled=true self:AddChoice(values.auto,false) self:AddChoice(values.off,'')
    for _,m in ipairs(morphs) do
     if type(m.name)=='string' then
      local original=m.original
      local name=original and original~='' and original~=m.name and (original..'  ·  '..m.name) or m.name
      self:AddChoice(name,m.name)
     end
    end
   end
   return open(self,...)
  end
  box.OnSelect=function(_,_,_,name)
   if not active() then return end
   local ok,why=Life.FaceMap(ent,slot,name or nil)
   if not ok and why~='save_failed' then notification.AddLegacy(L'life.profile.missing',NOTIFY_ERROR,4) end
   refresh()
  end
 end
 local think,check,allowed=frame.Think,0,mayTry()
 frame.Think=function(self,...)
  if ended then return end
  if think then think(self,...) end
  local now=RealTime() if now<check then return end check=now+.15
  if not active() then return end
  if width~=ScrW() or height~=ScrH() then self:Close() Life.FaceEditor(ent) return end
  local enabled=mayTry()
  if enabled~=allowed then for _,p in ipairs(trials) do p:SetEnabled(enabled) end allowed=enabled end
  if displayed.choices~=r.mouthChoices or displayed.profile~=preferences(r) or self.choiceWidth~=pick:GetWide() then
   self.choiceWidth=pick:GetWide() refresh()
  end
 end
 if ui then ui.ownScale(frame) end
 Life.FaceWindow=frame
 refresh()
 frame:MakePopup()
 if IsValid(library) and library:IsVisible() then library:SetVisible(false) suspended=true end
end


if not capable then Life.FaceProfiles=nil end
if not capable or type(native.LifeMouthMap)~='function' then Life.FaceEditor=nil end

-- What the layer may use of each kind of body when a tool holds nothing (posed by one: nothing moves by itself), as sums of
-- native.LifeParts.
local MOOD,LIDS,EYES,HEAD,CHEST,BREATH,HANDS,MOUTH,SHIVER=1,2,4,8,16,32,64,128,256
local involuntary=MOOD+LIDS+EYES+BREATH+HANDS+MOUTH
local PARTS={living=511,limp=511-CHEST,driven=511-CHEST,dead=involuntary,out=involuntary,dance=BREATH,posed=0}
local function has(sum,part) return math.floor(sum/part)%2==1 end
local function partsFor(kind,face,eyes,own,locked)
 local p=PARTS[kind] or 511
 if locked then
  -- A snapshot owns even the closed eyelids and a resting jaw. Breathing and hands can carry on.
  for _,bit in ipairs({MOOD,LIDS,EYES,MOUTH}) do if has(p,bit) then p=p-bit end end
 end
 -- A player's head goes where the player looks.
 if own and has(p,HEAD) then p=p-HEAD end
 -- A face somebody posed stays as it is: she blinks, and her lips still speak.
 if face and has(p,MOOD) then p=p-MOOD end
 if eyes then if has(p,EYES) then p=p-EYES end if has(p,HEAD) then p=p-HEAD end end
 return p
end
local function body(r,kind,face,eyes,locked)
 local mask=partsFor(kind,face,eyes,r.ent.IsPlayer and r.ent:IsPlayer(),locked)
 -- A posed ragdoll with the eyes reserved and the face free carries
 -- posture only. No head, gaze, hands, breath, chest or shiver (ADR 0755).
 if kind=='posed' and eyes and not face and not locked and r.ent:IsRagdoll() then mask=MOOD+LIDS+MOUTH end
 -- Held breath animates the alert face. A submerged sleeper and a
 -- fully restricted chest have no free-running inhalation underneath.
 if r.stillChest and has(mask,BREATH) then mask=mask-BREATH end
 local defaults=kind=='dead' and not face and not eyes and not locked and not r.stillChest
 native.LifeBody(r.instance,kind,not defaults and mask or nil)
 if Life.Trace then
  Life.Trace(r.ent,'face','owner',locked and 'snapshot' or kind=='dance' and 'dance' or kind=='posed' and 'posed' or face and 'manual' or 'life',
   'kind',kind,'mask',mask,'eyesHeld',eyes==true,'locked',locked==true)
 end
end
local moods,args={},{}
-- The feelings that changed, in one call.
local function feel(r,all)
 local n,told=0,r.moods or {} r.moods=told
 newer(r)
 for i=1,#K.MOODS do
  local name=K.MOODS[i] local v=moods[name] or 0
  if (all or told[name]~=v) and (knows or not NEWER[name]) then told[name]=v args[n+1],args[n+2]=name,v n=n+2 end
 end
 if n>0 then native.LifeMood(r.instance,unpack(args,1,n)) end
end
local function gaze(r,ent)
 local v=ent:GetNW2Int(Life.LOOK,0)
 if v==r.look then return end
 r.look=v
 local what,index,interest=K.UnpackLook(v)
 if what==1 then
  local target=Entity(index)
  local offset=IsValid(target) and target.EyePos and not mmdhl.IsMMD(target) and target:EyePos()-target:GetPos() or nil
  native.LifeGaze(r.instance,index,interest,0,offset)
 elseif what==2 then native.LifeGazeSelf(r.instance,index,interest,0)
 elseif what==3 then native.LifeGaze(r.instance,ent:GetNW2Vector(Life.AT,ent:GetPos()),interest,0)
 else native.LifeGaze(r.instance,nil,0,0) end
end
local function stop(r)
 if r.on and native.SetLife then native.SetLife(r.instance,false) end
 r.on=nil r.a,r.b,r.look,r.kind,r.moods,r.grips=nil,nil,nil,nil,nil,nil
 r.ahead,r.aheadUntil,r.resumed,r.firstContacts=nil,nil,nil,nil
 r.profiled,r.woundUntil,r.holdTill=nil,nil,nil
 r.cues,r.left,r.right=nil,nil,nil
 if r.breathes and IsValid(r.ent) and istable(RTXWater) and RTXWater.OwnBreath then RTXWater.OwnBreath(r.ent,false) end r.breathes=nil
 if Voice then Voice.Hush(r) end
end
local traits={}
local function begin(r,seed,temper,voice)
 if r.seed and r.seed~=seed and Voice then Voice.Hush(r) end
 r.has=native.SetLife(r.instance,true,seed)
 if not r.has then r.failed=true return false end
 r.on=true r.seed,r.temper,r.voiceAt=seed,temper,voice
 r.cues,r.left,r.right=nil,nil,nil
 K.Traits(temper,seed,traits)
 native.LifeTemper(r.instance,'lively',traits.lively,'timid',traits.timid,'tempo',traits.tempo)
 if Voice then Voice.Dress(r,voice) end
 r.profiled=nil
 return true
end
-- Her hands: what is asked of them, and where nothing is, what she holds. ('leave': that hand is another's; the natives take
-- false for it.)
local function hold(r,left,right)
 local own=K.GRIPS[r.grips or 0] or K.GRIPS[0]
 if number('grip')==0 then
  if left=='spread' or left=='fist' then left='auto' end
  if right=='spread' or right=='fist' then right='auto' end
 end
 if left==nil or left=='auto' then left=own[1] end if right==nil or right=='auto' then right=own[2] end
 r.left,r.right=left,right
 native.LifeHands(r.instance,left~='leave' and left,right~='leave' and right)
end
-- A rig's fingers have exactly one writer. When a Lua hand controller owns them, its bone angles
-- quite rightly look like a manual pose to the native layer. Give that controller the same event as
-- a change of target, before its joint stops and contact checks. No extra Think hook or net message.
local curves={
 -- seconds to curl, hold and relax, then the strength of a smaller return movement.
 hit={.09,.06,.54,.34},land={.09,.07,.52,-.26},press={.16,.13,.55,0},
 nerve={.08,.03,.37,.36},stiff={.19,.4,1.2,0},faint={.26,.18,1.14,-.50},death={.27,.24,1.58,-.48},
 fist={.28,.86,.62,0},spread={.23,.74,.57,0},limp={.34,.22,1.2,0}
}
local function cueHand(r,side,kind,at,seed,gain,one)
 local cues=r.cues or {} r.cues=cues
 local c=cues[side]
 -- A volley reinforces one motion. Restarting it every bullet would hold it at the first frame.
 if c and (kind=='hit' or kind=='land') and (c.kind=='hit' or c.kind=='land') and at-c.at<.13 then
  c.gain=max(c.gain,gain) return
 end
 local curve=curves[kind]
 local speed=.83+.36*(seed%17)/16
 local echo=seed%3~=0 and curve[4] or 0
 if kind=='faint' or kind=='death' then echo=curve[4] end
 c=c or {} cues[side]=c
 c.kind,c.at,c.gain,c.rate,c.age=kind,at,gain,speed,nil
 c.first=one and 1+math.floor(seed/5)%4 or nil
 c.adjacent=seed%4~=1
 c.order=math.floor(seed/3)%2==0 and 1 or -1
 c.lag=(kind=='nerve' and .016 or .028)+.008*(seed%4)
 c.echo,c.again=echo,(curve[1]+curve[2]+curve[3]*(.44+.08*(seed%4)))
 c.ends=curve[1]+curve[2]+curve[3]+(echo~=0 and c.again or 0)+.28
end
local function cue(r,ev,bone,s,seed,hands,now)
 if ev=='wake' or number('grip')==0 then r.cues=nil return end
 if not (curves[ev] or hands) or not r.ent:IsRagdoll() or r.kind=='dance' or r.kind=='posed' or number('hands')==0 then return end
 if mmdhl.hands and mmdhl.hands.Holds and mmdhl.hands.Holds(r.ent) then return end
 local dice=((seed or 0)*37+(r.seed or 0)*17)%251
 local lead=dice%2==0 and 1 or -1
 if hands then
  for i=1,2 do
   local hand,side=hands[i],i==1 and 1 or -1
   if hand=='fist' or hand=='spread' then
    cueHand(r,side,hand,now,dice+i,hand=='fist' and .9 or -.95)
   elseif hand=='limp' and ev~='faint' and ev~='death' then
    local c=r.cues and r.cues[side]
    if not c or c.kind~='faint' or now-c.at>2 then cueHand(r,side,'limp',now,dice+i,-.53) end
   elseif hand=='auto' then
    local c=r.cues and r.cues[side]
    if c and (c.kind=='fist' or c.kind=='spread') then c.at=min(c.at,now-(curves[c.kind][1]+curves[c.kind][2])*c.rate) end
   end
  end
 end
 if not curves[ev] then return end
 s=clamp(s or .5,0,1)
 if ev=='nerve' or ev=='stiff' then
  if number('twitch')==0 then return end
 elseif (ev=='hit' or ev=='land' or ev=='press') and (s<=0 or ((r.stage or 1)>=3 or r.state=='out') and number('reactions')==0) then return end
 local part,body
 if bone then r.bones=r.bones or Life.BonesOf(r.ent) part,body=Life.PartOf(r.bones,bone) end
 local arm=part=='armL' and 1 or part=='armR' and -1
 if ev=='nerve' then
  if arm then cueHand(r,arm,ev,now,dice,.38+.62*s,body==7 or body==11) end
 elseif ev=='faint' or ev=='death' or ev=='stiff' then
  local k=ev=='stiff' and .9 or ev=='death' and .48 or .55
  cueHand(r,lead,ev,now,dice,k) cueHand(r,-lead,ev,now+.1+.035*(dice%6),dice+13,k*.65)
 elseif arm then
  cueHand(r,arm,ev,now,dice,.34+.66*s)
 else
  local leg=part=='legL' or part=='legR'
  if leg then lead=part=='legL' and 1 or -1 end
  local k=(.22+.62*s)*(leg and .35 or ev=='press' and .52 or 1)
  cueHand(r,lead,ev,now+.04,dice,k)
  if not leg and s>.35 then cueHand(r,-lead,ev,now+.13+.04*(dice%4),dice+9,k*.53) end
 end
end
-- Queried only by the current owner of this hand. A held grip, a posed hand and a suspended layer
-- never bank a gesture for later. A body the active controller holds delegates both hands to it.
function Life.FingerCue(ent,side,active)
 local r=here[ent] local c=r and r.cues and r.cues[side]
 if not c then return end
 local age=(CurTime()-c.at)/c.rate
 local hand=r.left if side~=1 then hand=r.right end
 if age>c.ends or not r.on or r.failed or r.kind=='posed' or r.kind=='dance' or number('hands')==0 or number('grip')==0 or hand=='grip' or hand=='support' or hand=='leave' and not active then
  r.cues[side]=nil return
 end
 if age<0 then return end
 c.age=age
 return c
end
local function ease(t) if t<=0 then return 0 elseif t>=1 then return 1 end return t*t*(3-2*t) end
local function pulse(c,t)
 if t<=0 then return 0 elseif t<c[1] then return ease(t/c[1]) end
 return 1-ease((t-c[1]-c[2])/c[3])
end
-- A small delay along the hand, then from the knuckle to the tip. On a hand nerve, one finger
-- and sometimes its neighbour answer. The thumb opposes the fingers with a smaller excursion.
function Life.FingerDelta(c,index,k)
 local gain=c.gain
 if c.first and index~=c.first then
  if not c.adjacent or index~=(c.first==4 and 3 or c.first+1) then return 0 end
  gain=gain*.59
 end
 local rank=index==0 and 3 or c.order>0 and index-1 or 4-index
 local t=c.age-rank*c.lag-(k-1)*.016
 local curve=curves[c.kind]
 local value=pulse(curve,t)+c.echo*pulse(curve,t-c.again)
 local degrees=index==0 and 10 or k==1 and 26 or k==2 and 34 or 21
 return degrees*gain*value
end

-- One character against what the server says now.
local STAGE={dying=2,going=3,dead=4}
function Life.KnowsOut() return lifeVersion()>=4 end
local function staged(r,first)
 -- A temporary faint changes state but stays at public stage 1.
 if Voice and Voice.State then Voice.State(r) end
 local stage=STAGE[r.state or ''] or 1
 if stage==r.stage and r.profiled then return end
 local before=r.stage r.stage=stage
 if capable then
  applyProfile(r)
  if not r.profiled then applyMap(r,(preferences(r))) end
 end
 r.profiled=true
 if before==stage then return end
 if stage==1 and before and before>1 then
  -- A revival can arrive without a wake event. Let the springs release the last gesture.
  -- Keep explicit tool/weapon claims and read the usual grips again for the other hand.
  r.cues=nil
  local function keep(v) if v=='leave' or v=='grip' or v=='support' then return v end end
  hold(r,keep(r.left),keep(r.right))
 end
 if not (first and stage==1) then Life.Told('MMDHLLifeStage',r.ent,stage,before) end
end
-- 1 living, 2 down: struck deadly, still herself, 3 out: only breath and nerves, 4 dead; nil: nobody the layer shows.
function Life.Stage(ent) local r=here[ent] return r and r.on and (r.stage or 1) or nil end
-- Reliable event messages and replicated entity fields can arrive in either order.
-- Advance only the actor whose event is being dispatched. Retire this bridge when
-- the full snapshot catches up, another event supersedes it or ownership changes.
-- The normal poll also bounds recovery if a very short state was never replicated.
local function follow(r,phase)
 local ent=r.ent
 if not IsValid(ent) then return end
 if r.mind then return Life.Alone(r) end
 if r.solo then return end
 local who=ent:GetNW2Int(Life.WHO,0)
 if who~=r.who then
  r.who=who r.failed=nil
  if who==0 then stop(r)
  else
   local seed,temper,voice,grips=K.UnpackWho(who)
   if r.on and seed~=r.seed then r.ahead,r.aheadUntil,r.resumed,r.firstContacts=nil,nil,nil,nil end
   -- (Only what she holds is another: the rest goes on.)
   if not (r.on and seed==r.seed and temper==r.temper and voice==r.voiceAt) then if begin(r,seed,temper,voice) then r.a,r.b,r.look,r.kind,r.grips=nil,nil,nil,nil,nil end end
   if r.on and grips~=(r.grips or 0) then r.grips=grips hold(r) end
  end
 end
 if not r.on then return end
 local a,b=ent:GetNW2Int(Life.A,0),ent:GetNW2Int(Life.B,0)
 local token=ent:GetNW2Int(Life.CHOICE,0)
 local changed=token~=r.selection
 if changed then
  r.selection=token
  r.manualSleep,r.manualPassive,r.terminal=token%16>=8,token%32>=16,token%64>=32
  if token>0 then r.ahead,r.aheadUntil,r.resumed=nil,nil,nil end
  if r.terminal or r.manualPassive or r.manualSleep then
   r.cues=nil
   if r.holdTill and native.LifeReach then native.LifeReach(r.instance) r.holdTill=nil end
  end
 end
 -- An accepted rest choice owns presentation even when a reliable event
 -- overtakes the last pair of mood fields or an older peer sends a late hit.
 local fixed=(r.terminal or r.manualPassive or r.manualSleep) and K.STATES[token%8]
 if fixed then phase=nil end
 local locked=ent:GetNW2Bool('MMDHLFaceHeld',false)
 local air=ent:GetNW2Int(Life.AIR,0)
 if changed or a~=r.a or b~=r.b or air~=r.air or r.locked~=locked or phase and (phase~=r.state or r.ahead)
    or r.ahead and CurTime()>=r.aheadUntil then
  local fresh=r.a==nil
  r.a,r.b=a,b
  local _,kind,face,eyes,state=K.Unpack(a,b,moods)
  if fixed and fixed~=state then
   state=fixed
   if kind~='dance' and kind~='posed' and kind~='driven' then
    kind=r.terminal and 'dead' or fixed=='asleep' and 'limp' or 'out'
   end
   moods.awake=0
   if r.terminal then moods.breath=0 end
  end
  if phase then
   -- A rapid revival can overtake both snapshots. Reject an older passive snapshot
   -- in that gap unless a subsequent authoritative event announces a new decline.
   if phase=='awake' and (r.stage or 1)>1 then r.resumed=CurTime()+1
   elseif phase~='awake' then r.resumed=nil end
   r.ahead,r.aheadUntil=phase,CurTime()+1
  elseif r.resumed and CurTime()<r.resumed and (state=='going' or state=='dead') then
   r.ahead,r.aheadUntil='awake',r.resumed
  end
  if r.ahead then
   local wanted=r.ahead
   local passive=wanted=='going' or wanted=='dead'
   -- K.Moods packs a remaining breath into B alongside the state during a
   -- gradual release. A hard passive transition has zero breath there, even
   -- when A still contains the previous live awake value. The stage-aware
   -- native can use the physical response throughout the real release curve.
   local fading=capable and state=='going' and moods.breath>0
   local ready=state==wanted and (not passive or moods.awake<.2 or fading) and (state~='awake' or moods.awake>.2)
   if ready or CurTime()>=r.aheadUntil or not phase and state=='dead' and wanted=='going' then
    r.ahead,r.aheadUntil=nil,nil
   else
    state=wanted
    -- Preserve manual locks and other pose owners, including the active engine.
    if kind~='dance' and kind~='posed' and kind~='driven' then
     kind=state=='dead' and 'dead' or (state=='going' or state=='out') and 'out' or ent:IsRagdoll() and 'limp' or 'living'
    end
    for i=1,#K.MOODS do moods[K.MOODS[i]]=0 end
    moods.awake=(passive or state=='out' or state=='asleep') and 0 or 1
    moods.fading=state=='going' and .7 or state=='dying' and .1 or 0
    if Life.Trace and phase then Life.Trace(ent,'face','contact','ahead','state',state,'kind',kind) end
   end
  end
  -- A clear mouth can coexist with a pending rescue.
  r.air,r.covered,r.restriction=air,air%32>=16,(air%16)/15
  local hold=r.covered and (state~='under' or not newer(r)) or r.restriction>=.93
  local chestChanged=hold~=r.stillChest
  r.stillChest=hold
  if r.covered and state=='under' then moods.held=max(.14,moods.held or 0) end
  moods.breath=moods.breath*(1-.82*r.restriction)
  r.state=state r.effort,r.shaky=moods.breath,max(moods.fear,moods.shiver,moods.pain*.8) r.awake=moods.awake
  staged(r,fresh)
  -- (Natives of before this know no body without a will.)
  if kind=='out' and not Life.KnowsOut() then kind='limp' end
  if chestChanged or kind~=r.kind or face~=r.face or eyes~=r.eyes or r.locked~=locked then
   -- LifeBody can reset the native awake target. Reapply the packed value even if the last two samples matched.
   if kind=='out' and kind~=r.kind then fresh=true end
   r.locked=locked
   r.kind,r.face,r.eyes=kind,face,eyes
   -- (Of the dead everything may still move, by a push or a nerve; the natives let nothing of them move by itself.)
   body(r,kind,face,eyes,locked)
  end
  feel(r,fresh)
 end
 if not r.ahead and (r.stage or 1)<3 then gaze(r,ent)
 elseif r.look and r.look~=0 then r.look=0 native.LifeGaze(r.instance,nil,0,0) end
end
-- The muscles of such a corpse, in the joints it has here (anatomy.lua asks each step): what she still does while she goes, and
-- what her nerves do afterwards.
local function strength(r)
 local m=r.mind
 if number('muscles')==0 or not m then return 0 end
 if m.state=='dead' then return (number('reactions')~=0 or m.plan and m.plan.stage~='still') and .95 or 0 end
 if m.state=='going' then return .95 end
 return m.state=='dying' and (.45+.4*m.awake)*min(1.25,number('feeling')/100) or 0
end
-- (The same limit as on a server, for the corpses of this game alone: life_last.lua, L.Rank.)
local movers={}
local function capacity()
 L.Limits(movers,number('moving_budget'),number('passive_budget'),number('nerve_budget'))
end
local function rank()
 local n,eye=0,EyePos()
 for e,q in pairs(here) do
  if q.body and q.body.on and q.mind and IsValid(e) then
   n=n+1 local x=movers[n] if not x then x={} movers[n]=x end
   x.who,x.far,x.dead,x.id=q,e:GetPos():DistToSqr(eye),q.mind.state~='dying',e:EntIndex()
   x.direct=CurTime()<(q.directUntil or 0)
   x.visible=not (e.IsDormant and e:IsDormant())
  elseif q.over or q.place then q.over,q.place=nil,nil end
 end
 if n>0 then capacity() end
 -- A smaller live cap may leave several direct reactions competing for
 -- one place. Sample the current aim only when places actually disappear.
 local trim=n>1 and ((movers.moving or 0)>movers.limit or (movers.dead or 0)>movers.passive)
 L.Rank(movers,n,trim and Life.MotionTargets(movers,true))
 for i=1,n do
  local q=movers[i].who
  if q.over and q.place==0 and CurTime()>=(q.waitingTill or 0) then B.Rest(q.body) end
 end
end
local function pose(r,act,now)
 if strength(r)<=0 then return end
 local name=act.pose
 if (name=='press' or name=='wound') and number('guard_wound')==0 then return end
 local direct=name=='jerk' or name=='flinch' or name=='shocked' or name=='pressed'
 if name~='slack' and name~='limp' and (not r.body or not r.body.on or r.over) then
  local far=r.ent:GetPos():DistToSqr(EyePos())
  if not direct and (r.over and r.body and r.body.on or far>L.VIEW*L.VIEW) then return end
  capacity()
  local dead=r.mind.state~='dying'
  local visible=not (r.ent.IsDormant and r.ent:IsDormant())
  if not L.Takes(movers,r,dead,direct,now,far,visible,name=='nerve',direct and Life.MotionTargets(movers,dead)) then return end
 elseif direct then L.Contact(movers,r) end
 if direct then r.directUntil=now+1.4 end
 local b=r.body if not b then b=B.New() r.body=b end
 if act.pose=='limp' then B.Let(b,now,nil,.4) return end
 local A=mmdhl.anatomy local st=A and A.Tracked and A.Tracked()[r.ent]
 if act.pose=='jerk' then act.part=Life.PartOf(r.bones,act.bone) act.s=act.k or act.s end
 if L.Pose(b,now,act,function() return st and B.Angles(A,st,name=='releasepose' or act.releasing) end,r.mind,st and function(joint) return B.Lifts(A,st,joint) end or nil)~=nil then return end
 B.Play(b,now,act.pose,{give=clamp(.45+.65*(act.s or .5),.3,1),mirror=act.mirror,part=Life.PartOf(r.bones,act.bone) or 'chest'})
end
function Life.Muscles(ent)
 local r=here[ent] local b=r and r.body
 if not b or not b.on then return nil end
 local place=(r.over or r.place and r.place<1) and L.Place(r,engine.TickInterval()) or 1
 if place<=0 then
  if CurTime()>=(r.waitingTill or 0) then B.Rest(b) end
  return nil
 end
 b.strength=strength(r)*place
 if b.strength<=0 then B.Rest(b) return nil end
 return B.Step(b,CurTime()) and b or nil
end
-- Where she looks: at whoever did it, at a friend, at the sky.
local function looks(r,act)
 local l,seconds,ent=act.look,act.seconds or 2,r.ent
 if act.finds=='friend' then
  local at,best,bestD=ent:WorldSpaceCenter(),nil,420
  for e,q in pairs(here) do if q~=r and q.on and IsValid(e) and e:EntIndex()>0 and q.state=='awake' then local d=e:WorldSpaceCenter():Distance(at) if d<bestD then best,bestD=e,d end end end
  if best then native.LifeGaze(r.instance,best:EntIndex(),.7,seconds,best:EyePos()-best:GetPos()) return end
 end
 local who=l and IsValid(l.ent) and l.ent
 if who then native.LifeGaze(r.instance,who:EntIndex(),l.interest or .6,seconds,who:EyePos()-who:GetPos())
 else native.LifeGaze(r.instance,ent:WorldSpaceCenter()+Vector(math.Rand(-90,90),math.Rand(-90,90),220),.5,seconds) end
end
local SHOWS={hand={7,11},fore={6,10},head={3,3}}
local function play(r,act,now)
 if act.puff and number('reactions')<=0 then return end
 local m=r.mind
 if act.near then
  local ent,foot=r.ent,act.near=='foot' local a,b=ent:GetPhysicsObjectNum(foot and 14 or 7),ent:GetPhysicsObjectNum(foot and 17 or 11)
  if IsValid(a) and IsValid(b) then act.left=a:GetPos():DistToSqr(EyePos())<=b:GetPos():DistToSqr(EyePos()) end
 end
 if not L.Allowed(m,act,now) then return end
 if act.shows then act.bone=r.bones[SHOWS[act.shows][act.left==false and 2 or 1]] end
 if act.look or act.finds then looks(r,act) end
 local seconds
 if act.v and r.voice and Voice and K.MaySpeak(m,now,act.v) then
  seconds=Voice.Play(r,act.v,act.vs or .5,Voice.Dice(r.voice,act.v,r))
  if seconds and seconds>0 then K.Spoke(m,now,act.v,seconds) end
 end
 local seed=L.CueSeed(m,act.ev or act.hands and 'hands')
 if act.ev then native.LifeEvent(r.instance,act.ev,act.s or .5,act.dir,act.bone,seed,act.air,act.air and (seconds or .35) or nil) end
 if act.hands then hold(r,act.hands[1],act.hands[2]) end
 cue(r,act.ev,act.bone,act.s,seed,act.hands,now)
 if act.pose then pose(r,act,now) end
end
-- Something struck her: the server does not know this body, but its parts have been jolted out of their rest. Which part, how hard.
local function jolted(r,held)
 local ent=r.ent
 -- Picking up a sleeping client-only corpse also creates a large velocity. Re-arm this
 -- heuristic only after another true rest, so releasing the tool does not count as a blow.
 if held then r.slept=nil return end
 local root=ent:GetPhysicsObject()
 if not IsValid(root) then return end
 if root:IsAsleep() then r.slept=true return end
 if not r.slept or r.body and r.body.on then return end
 r.slept=nil
 local best,most=nil,45
 for i=0,min(17,ent:GetPhysicsObjectCount()-1) do local ph=ent:GetPhysicsObjectNum(i) local v=IsValid(ph) and ph:GetVelocity():Length() or 0 if v>most then best,most=i,v end end
 return best,clamp(most/420,.15,1)
end
-- Install the current body and expression profile before dispatching a contact
-- or a due gesture, including the very first event after a stage change.
local function soloState(r,m)
 local locked=r.ent.GetNW2Bool and r.ent:GetNW2Bool('MMDHLFaceHeld',false) or false
 if m.state=='dead' and r.kind=='dead' and locked==r.locked then return end
 K.Moods(m,moods)
 r.state,r.effort,r.shaky,r.awake=m.state,moods.breath,max(moods.fear,moods.shiver,moods.pain*.8),moods.awake staged(r)
 local kind=m.state=='dead' and 'dead' or m.state=='going' and Life.KnowsOut() and 'out' or 'limp'
 local changed=kind~=r.kind
 if changed or locked~=r.locked then
  r.kind,r.locked=kind,locked
  body(r,kind,false,false,locked)
 end
 feel(r,changed and kind=='out')
end
-- A corpse of this game alone: her last moments from what was known of her, and what is left of her afterwards.
function Life.Alone(r)
 local m,now=r.mind,CurTime()
 r.bones=r.bones or Life.BonesOf(r.ent)
 local held=(r.ent.IsPlayerHolding and r.ent:IsPlayerHolding()) or r.ent:GetNW2Bool('MMDHLPhysgunHeld',false)
 if K.Absent(m) and number('reactions')~=0 then
  local part,s=jolted(r,held)
  if part then
   soloState(r,m)
   local act=K.Happen(m,now,'hit',s,{bone=r.bones[part]})
   if act then local stage,left=Life.Struck(m,act,'hit',B.PART[part],now,r.ent:WaterLevel()>2) Life.Told('MMDHLLifeBlow',r.ent,stage,'hit',B.PART[part],act.s,act.dir,act.air or 0,left) play(r,act,now) end
  end
 end
 if m.state=='dead' then L.Nerves(m,now,held or number('twitch')<=0) else
  local f=r.facts or {} r.facts=f
  f.speed=0 f.under=false f.water=r.ent:WaterLevel() f.ragdoll=true f.held=held
  f.twitch=number('twitch')/100
  f.guardWound,f.grip,f.organic=number('guard_wound')~=0,number('grip')~=0,number('organic')~=0
  if m.state=='dying' or m.state=='going' then
   local A=mmdhl.anatomy local st=A and A.Tracked and A.Tracked()[r.ent]
   local fz,lz if st then fz,lz=B.Lies(A,st) end
   f.prone,f.upper=fz~=nil and fz<-.35,lz
   f.faceDown=false
   if m.state=='dying' and f.prone and not held and f.water==0 and native.LifeMouth then
    local root=r.ent:GetPhysicsObject()
    if IsValid(root) and root:GetVelocity():Length()<25 then
     local _,_,_,_,_,z=native.LifeMouth(r.instance)
     f.faceDown=z and z<-.54
    end
   end
  end
  K.Step(m,now,f)
 end
 if r.state~=m.state and (m.state=='going' or m.state=='dead') and r.body and r.body.on then
  B.ReleaseIntent(r.body,now,not r.body.releasing and B.ResolvedPose(r.ent),m)
 end
 soloState(r,m)
 while true do
  local act=K.Due(m,now) if not act then break end
  local skip=held and (act.pose=='roll' or act.pose=='releasepose' or act.pose=='cheek' or act.tag=='balance')
  if act.hands and number('grip')==0 then
   for i=1,2 do if act.hands[i]=='fist' or act.hands[i]=='spread' then act.hands[i]='auto' end end
  end
  if not skip and (not act.autoPulse or not held and number('twitch')>0) then play(r,act,now) end
 end
end
local function lonely(r,old,at)
 at=at or CurTime()
 local fixed=math.floor(number('seed'))
 local seed,temper=r.seed or fixed>0 and fixed or math.random(1,65535),r.temper or 1
 local m=K.New(seed,temper,at)
 local said=old and old.moods
 if said then m.felt,m.wound,m.fear,m.effort=said.pain or 0,said.pain or 0,said.fear or 0,said.breath or 0 end
 r.mind=m
 -- The previous owner's weapon cannot hold a client-only corpse's hands.
 if (r.grips or 0)~=0 or r.left or r.right then r.grips=0 hold(r) end
 local hit=old and old.hit
 r.bones=Life.BonesOf(r.ent)
 local part=hit and Life.PartOf(r.bones,hit.bone) or nil
 local fresh=hit and CurTime()-hit.at<1.5
 local head=fresh and part=='head' and hit.s>.55 and number('headshot')~=0
 local v=r.ent:GetVelocity() local me=LocalPlayer()
 local motion=number('death_motion')~=0 and not head and math.abs(v.z)<110
 local support=false
 if motion then
  for foot=14,17,3 do
   local ph=r.ent:GetPhysicsObjectNum(foot)
   if IsValid(ph) then
    local at=ph:GetPos()
    local t=util.TraceLine({start=at,endpos=at-Vector(0,0,11),filter=r.ent,mask=MASK_SOLID})
    if t.Hit and (not t.HitNormal or t.HitNormal.z>.45) and not t.StartSolid then support=true break end
   end
  end
 end
 K.Die(m,at,fresh and clamp((hit.s-.55)*1.6,0,.9) or .3,number('dying'),{part=part,bone=hit and hit.bone or nil,head=head,by=IsValid(me) and me:GetPos():Distance(r.ent:GetPos())<900 and me or nil,
  quietChance=number('quiet_chance')/100,quietStrength=number('quiet_strength')/100,
  guardWound=number('guard_wound')~=0,grip=number('grip')~=0,organic=number('organic')~=0,
  deathStiff=number('death_stiff')~=0,motion=motion,support=support,amount=fresh and hit.s*45 or 0,
  speed=Vector(v.x,v.y,0):Length(),up=true,runs=number('run_on')~=0,twitch=number('twitch')/100,out=number('out')})
 r.locked=r.ent.GetNW2Bool and r.ent:GetNW2Bool('MMDHLFaceHeld',false) or false
 body(r,'limp',false,false,r.locked) r.kind='limp'
end

-- Only client-created bodies lack an authoritative server clock. Keep their
-- last timeline under a weak entity key while the viewer or host opts out.
-- There is no observer on an inactive layer and no simulation while hidden.
local timelines=setmetatable({},{__mode='k'})
local function remember(ent,asset)
 local h=timelines[ent]
 if not h or h.asset~=asset then h={at=CurTime(),asset=asset} timelines[ent]=h end
 return h
end
local function rememberSolo(r)
 local h=remember(r.ent,r.asset)
 if r.mind then
  K.Drop(r.mind)
  h.mind,h.stage=r.mind,r.stage
 end
 if r.seed then h.seed,h.temper,h.voiceAt=r.seed,r.temper,r.voiceAt end
end
local function suspend(r)
 rememberSolo(r)
 if r.body then B.Rest(r.body) end
 r.mind,r.body,r.slept,r.place,r.over,r.directUntil,r.waitingTill=nil,nil,nil,nil,nil,nil,nil
 r.hit,r.state,r.facts,r.stage,r.has=nil,nil,nil,nil,nil
 if r.on then stop(r) end
end
local function elapsed(m,now)
 local plan=m.plan
 if not plan then return end
 -- Advance at most once. Enter the passive timeline at its original date,
 -- including elapsed air recovery and time spent at rest. Never replay a
 -- missed reflex, utterance or fall when coming back into view.
 if m.state~='dead' then
  if now>=plan.t4 then L.Die(m,plan.t4)
  else K.Step(m,now,{held=true,ragdoll=true,speed=0,twitch=0,water=0}) end
 end
 if m.state=='dead' then L.Nerves(m,now,true) end
 K.Drop(m)
end
local function resume(r,old)
 local h=timelines[r.ent]
 if h and h.asset~=r.asset then h=nil end
 local fixed=math.floor(number('seed'))
 local seed=h and h.seed or r.seed or fixed>0 and fixed or math.random(1,65535)
 r.failed=nil
 if not r.on and not begin(r,seed,h and h.temper or r.temper or 1,h and h.voiceAt or r.voiceAt or 0) then return end
 if h and h.mind then r.mind,r.stage=h.mind,h.stage end
 if r.mind then r.kind,r.moods=nil,nil
 else lonely(r,old,h and h.at) end
 if h then elapsed(r.mind,CurTime()) timelines[r.ent]=nil end
end

-- Settings: what the natives take for all characters. Compared twice a second: a server's setting runs no callback here.
local told={}
local SETTINGS={{'feeling','feeling'},{'idle','lively'},{'breath','breath'},{'gaze','gaze'},{'hands','hands'},{'lips','lips'},{'resting','resting'}}
local ACTIVE={{'face',1},{'face_strength',100},{'face_pain',100},{'face_strain',100},{'face_fear',100},{'face_effort',100},
 {'face_dying',100},{'face_hit_style',0},{'hit_hold',1.4},{'pain_time',28},{'eyes',1},{'eye_horizontal',.6},
 {'eye_vertical',.6},{'eye_moveback',.06},{'eye_speed',55},{'head_yaw',62},{'head_pitch',30},{'look_speed',85},
 {'body_follow',35},{'attentive',1,'idle'}}
local RESPONSE={'hit_refresh','hit_extend','grip','passive_face','passive_eyes','passive_open','passive_up','passive_settle',
 'passive_roll','passive_hold','passive_mouth_min','passive_mouth_max'}
local function changed(r,guard,grip)
 if not guard and r.woundUntil then
  if CurTime()<r.woundUntil and native.LifeReach then native.LifeReach(r.instance) end
  r.woundUntil=nil
 end
 if not grip then
  r.cues=nil
  if r.left=='fist' or r.right=='fist' or r.left=='spread' or r.right=='spread' then hold(r) end
 end
end
local function settings(all)
 local n=0
 for _,s in ipairs(SETTINGS) do local v=number(s[2]) if all or told[s[1]]~=v then told[s[1]]=v args[n+1],args[n+2]=s[1],v n=n+2 end end
 if n>0 then native.LifeSettings(unpack(args,1,n)) end
 local guard,grip=number('guard_wound')~=0,number('grip')~=0
 if told.guard~=guard or told.clench~=grip then
  told.guard,told.clench=guard,grip
  if not guard or not grip then for _,r in pairs(here) do if r.on then changed(r,guard,grip) end end end
 end
 local corpses=number('corpses')~=0
 if told.corpses~=corpses then
  told.corpses=corpses Life.ForgetOwners()
  for ent,r in pairs(here) do
   if r.solo and IsValid(ent) then
    if corpses and not r.on and not r.failed then resume(r)
    elseif not corpses and r.on then suspend(r) end
   end
  end
 end
 if Voice and Voice.Settings then Voice.Settings() end
 -- Old natives reject the entire call on an unknown key, including shared settings.
 if not capable then return end
 local get=mmdhl.active and mmdhl.active.Setting
 n=0
 for _,s in ipairs(ACTIVE) do
  local name=s[1] local v=get and get(s[3] or name,s[2]) or s[2]
  if all or told[name]~=v then told[name]=v args[n+1],args[n+2]=name,v n=n+2 end
 end
 if n>0 then native.LifeSettings(unpack(args,1,n)) end
 n=0
 for _,name in ipairs(RESPONSE) do
  local v=number(name)
  if all or told[name]~=v then told[name]=v args[n+1],args[n+2]=name,v n=n+2 end
 end
 if n>0 then native.LifeSettings(unpack(args,1,n)) end
 local use=get and get('face_eeer',0)~=0 or false
 if use~=shareEEER then
  shareEEER=use eeer=nil
  for _,r in pairs(here) do if r.on and r.profiled and IsValid(r.ent) then applyMap(r,(preferences(r))) end end
 end
end
-- A valid carrier can receive a contact before it has a native instance. Store
-- by entity, never by numerical index. Check stronger identity data as it arrives.
-- No scan on the normal path. Expiry is checked at admission, handoff and delivery.
local arriving
local function ordinal(ent) return math.floor(ent:GetNW2Int(Life.CHOICE,0)/256) end
-- The nonzero serial wraps. A different binding that is already older can
-- never acquire the current presentation, including a reused entity index.
local function future(expected,live)
 return live==0 or (expected-live)%Life.EPISODES<=Life.EPISODES/2
end
local function rememberField(batch,key,value)
 if not value or value=='' or value==0 and key~='created' and key~='born' then return true end
 if batch[key]~=nil then return batch[key]==value end
 batch[key]=value
 return true
end
local function sameOwner(batch,ent,r,who)
 if not IsValid(ent) or CurTime()>=batch.expires or ent:EntIndex()<=0 then return false end
 who=who or mmdhl.Characters and mmdhl.Characters()[ent]
 if who and (who.hidden or who.kind=='copy' or not Life.Serves(who.kind)) then return false end
 local model=ent:GetModel()
 if not model or model=='' then return false end
 local asset=ent.GetNW2String and ent:GetNW2String('MMDHLAsset','')
 if (not asset or asset=='') and mmdhl.GetAsset then asset=mmdhl.GetAsset(ent) end
 local seed=K.UnpackWho(ent:GetNW2Int(Life.WHO,0))
 local created=ent.GetCreationID and ent:GetCreationID()
 return rememberField(batch,'model',model)
  and rememberField(batch,'created',created)
  and rememberField(batch,'born',not created and ent.GetCreationTime and ent:GetCreationTime())
  and rememberField(batch,'generation',ent:GetNW2Int('MMDHLGeneration',0))
  and rememberField(batch,'generation',who and who.generation)
  and (batch.episode or rememberField(batch,'selection',ent:GetNW2Int(Life.CHOICE,0)))
  and rememberField(batch,'asset',asset)
  and rememberField(batch,'asset',who and who.asset)
  and rememberField(batch,'asset',r and r.asset)
  and rememberField(batch,'seed',seed)
  and rememberField(batch,'instance',who and who.instance)
  and rememberField(batch,'instance',r and r.instance)
end
local function awaitContact(ent,r,e)
 local now=CurTime()
 if not r then
  if not mmdhl.IsCarrierModel or not mmdhl.IsCarrierModel(ent:GetModel()) or ent.MMDHLHands
     or ent.MMDHLPreviewRig or ent.MMDHLCopyOf or ent:EntIndex()<=0 then return end
  local kind=mmdhl.CharacterKind and mmdhl.CharacterKind(ent)
  if not kind then
   if ent:IsPlayer() then kind='player'
   elseif ent:IsNPC() or ent:IsNextBot() then kind='npc'
   elseif not ent:IsRagdoll() or not Life.Owns(ent) then return end
  end
  if kind and (kind=='copy' or not Life.Serves(kind)) then return end
  if not arriving then arriving=setmetatable({},{__mode='k'}) end
  local n=0
  for actor,q in pairs(arriving) do
   if not IsValid(actor) or now>=q.expires then arriving[actor]=nil else n=n+#q end
  end
  if n>=Life.MOST_EVENTS*2 then
   if Life.Trace then Life.Trace(ent,'queue',e.ev or 'state','awaiting_owner_full') end
   return
  end
 end
 local pending
 if r then pending=r.firstContacts else pending=arriving[ent] end
 if pending and (pending.episode~=e.episode or not sameOwner(pending,ent,r)) then pending=nil end
 if not pending then
  pending={expires=now+1,episode=e.episode}
  if not sameOwner(pending,ent,r) then return end
  if r then r.firstContacts=pending else arriving[ent]=pending end
 end
 if #pending<Life.MOST_EVENTS then
  pending[#pending+1]=e
  if Life.Trace then Life.Trace(ent,'queue',e.ev or 'state',r and 'awaiting_snapshot' or 'awaiting_owner') end
 elseif Life.Trace then Life.Trace(ent,'queue',e.ev or 'state','awaiting_snapshot_full') end
end
local event
local function firstContacts(r)
 local pending=r.firstContacts
 if not pending then return end
 if not IsValid(r.ent) or CurTime()>=pending.expires then r.firstContacts=nil return end
 if pending.episode then
  local live=ordinal(r.ent)
  if live~=pending.episode then
   if not future(pending.episode,live) then r.firstContacts=nil end
   return
  end
 end
 if not r.on or r.a==0 and r.b==0 then return end
 r.firstContacts=nil
 if not sameOwner(pending,r.ent,r) then
  if Life.Trace then Life.Trace(r.ent,'queue','contact','changed_owner') end
  return
 end
 -- A revive supersedes an earlier unrendered passive impact. Keep any newer
 -- awake hit, even when it was sent before the explicit release in this batch.
 local first,last=1,nil
 for i,e in ipairs(pending) do
  local state=Life.EventState(e,r.a)
  if state=='awake' and last then first=last+1 elseif state and state~='awake' then last=i end
 end
 for i=first,#pending do
  local e=pending[i]
  -- A listener for the previous item can itself rebind this entity.
  if here[r.ent]~=r or Entity(e.index)~=r.ent or i>first and not sameOwner(pending,r.ent,r) then return end
  event(e,true)
 end
end
local settingsAt=0
local function watch()
 local now=RealTime()
 if now>=settingsAt then settingsAt=now+.5 settings(false) end
 for _,r in pairs(here) do
  if not r.failed then
   follow(r)
   if r.firstContacts then firstContacts(r) end
   if Voice and Voice.Check and (r.clip or r.lipTill) then Voice.Check(r) end
  end
 end
 rank()
end
local function come(ent,who)
 if not who.instance or who.kind=='preview' or who.kind=='copy' then return end
 local solo=ent:EntIndex()<0
 if not Life.Showing() then
  if solo then remember(ent,who.asset) end
  return
 end
 if not solo and not Life.episodeRequested and Life.NET_EPISODE and util.NetworkStringToID and
    util.NetworkStringToID(Life.NET_EPISODE)>0 and IsValid(LocalPlayer()) then
  Life.episodeRequested=true
  net.Start(Life.NET_ASK) net.WriteUInt(0,4) net.WriteUInt(1,4) net.SendToServer()
 end
 if solo and here[ent] and here[ent].asset~=who.asset then
  local prior=here[ent]
  if prior.on then stop(prior) end
  here[ent],timelines[ent]=nil,nil
 end
 -- The first poll can clear a waiting record while WHO is still zero. Retain
 -- the batch across that poll only on this exact entity and native instance.
 local pending=not solo and (here[ent] and here[ent].firstContacts or arriving and arriving[ent])
 if arriving then arriving[ent]=nil end
 local old=here[ent] or who.from and here[who.from]
 -- Whoever takes over another's instance takes its layer with it: only what differs is said.
 local r=here[ent] or {ent=ent}
 local same=old and old.instance==who.instance
 if same and old~=r then
  for _,k in ipairs({'on','seed','temper','voiceAt','voice','moods','has','hit','clip','clipTill','lipMoment','lipTill','voiceState','voiceCovered','voicePassive','voiceTerminal','grips','left','right','mapped','woundUntil','holdTill'}) do r[k]=old[k] end
  r.cues,old.cues=old.cues,nil
 elseif not same and r.instance~=who.instance then
  if r.instance and Voice then Voice.Hush(r) end
  r.on,r.moods,r.grips,r.mapped,r.woundUntil,r.holdTill=nil,nil,nil,nil,nil,nil
  r.lipTill,r.lipMoment,r.voiceState=nil,nil,nil
 end
 -- (Wet clothes, drips and breath go from one body of hers to the next.)
 if same and old~=r and IsValid(old.ent) and istable(RTXWater) and RTXWater.SameBody then RTXWater.SameBody(old.ent,ent) r.breathes=old.breathes end
 r.asset=who.asset or same and old.asset or nil
 r.profiled=nil
 r.instance=who.instance r.who,r.a,r.b,r.look,r.kind=nil,nil,nil,nil,nil r.failed=nil
 r.ahead,r.aheadUntil,r.resumed,r.firstContacts=nil,nil,nil,nil
 here[ent]=r
 if solo then
  r.solo=true
  if number('corpses')~=0 then resume(r,old) else suspend(r) end
 end
 if not timer.Exists('MMDHL.LifeWatch') then settings(true) timer.Create('MMDHL.LifeWatch',Life.WATCH,0,watch) if Voice then Voice.Go() end end
 follow(r)
 if pending and here[ent]==r and not r.failed and sameOwner(pending,ent,r,who) then
  r.firstContacts=pending
  firstContacts(r)
 end
end
local function gone(ent,who)
 if arriving then arriving[ent]=nil end
 local r=here[ent]
 -- An add-on can hide a local body long enough to release its native
 -- presentation. Keep the deadline on the same live entity only.
 if IsValid(ent) and ent:EntIndex()<0 and mmdhl.PresentationReleased and mmdhl.PresentationReleased(ent) then
  if r and r.solo and r.mind then rememberSolo(r) end
 else timelines[ent]=nil end
 if not r then return end
 here[ent]=nil
 -- (An instance that went on to somebody else keeps its layer.)
 local passed=false for _,o in pairs(here) do if o.instance==r.instance then passed=true break end end
 if not passed and Voice then Voice.Hush(r) end
 if next(here)==nil then timer.Remove('MMDHL.LifeWatch') if Voice then Voice.Rest() end end
end
-- Air she lets go of under water, and water she coughs up: RTX Water draws them where it is there, else the game's own bubbles.
-- (From the first of them on that part leaves this body's breath to us: it has bubbles of its own for everybody under water.)
local function mouthOf(r)
 -- (Where it is now and the way it faces; nil once she is gone.)
 return function()
  if not (IsValid(r.ent) and here[r.ent]==r) then return end
  if native.LifeMouth then local x,y,z,dx,dy,dz=native.LifeMouth(r.instance) if x then return Vector(x,y,z),dx and Vector(dx,dy,dz) or nil end end
  return Voice and Voice.Mouth(r) or r.ent:EyePos(),r.ent:GetForward()
 end
end
local function ownsBreath(r,on)
 local W=RTXWater
 if (r.breathes==true)==on or not (istable(W) and W.OwnBreath) then return end
 r.breathes=on or nil W.OwnBreath(r.ent,on)
end
local WATER={}
function WATER.bubbles(r,e)
 local kind,W=Life.BUBBLES[e.bone or 1] or 'few',RTXWater
 ownsBreath(r,true)
 if istable(W) and W.Bubbles and W.Bubbles(mouthOf(r),kind,e.s) then return end
 local at=mouthOf(r)() if at and effects and effects.Bubbles then effects.Bubbles(at-Vector(1,1,0),at+Vector(1,1,3),kind=='burst' and 14 or kind=='few' and 3 or 7,60,0) end
end
function WATER.spit(r,e)
 local W=RTXWater if not (istable(W) and W.Spit) then return end
 local mouth=mouthOf(r) local _,way=mouth()
 W.Spit(mouth,way or r.ent:GetForward(),e.s,r.ent)
end
-- How to help somebody drowned: said once on a computer.
function WATER.hint()
 if cookie.GetNumber('mmdhl_life_drown_hint',0)==1 then return end
 cookie.Set('mmdhl_life_drown_hint','1')
 notification.AddLegacy(mmdhl.L'life.drown.hint',NOTIFY_HINT,8)
end
local LETGO={hit=true,startle=true,miss=true,lift=true,land=true,drop=true,death=true,faint=true}
event=function(e,replay)
 local ent=Entity(e.index)
 if not IsValid(ent) then return end
 local r=here[ent]
 if e.episode then
  local live=ordinal(ent)
  if live~=e.episode then
   if not replay and future(e.episode,live) then awaitContact(ent,r,e) end
   return
  end
 end
 if not r then
  if not replay and (Life.STATE_EVENTS[e.ev] or not e.ev and e.phase) then awaitContact(ent,nil,e) end
  return
 end
 if r.failed then return end
 if Life.STATE_EVENTS[e.ev] or e.phase then
  -- Never interpret the visual seed of a legacy server as a state.
  local a=ent:GetNW2Int(Life.A,0)
  if not replay and (r.firstContacts or not r.on and ent:GetNW2Int(Life.WHO,0)==0 or
    a==0 and ent:GetNW2Int(Life.B,0)==0) then
   awaitContact(ent,r,e)
   return
  end
  local phase=Life.EventState(e,a)
  follow(r,phase)
  if phase and phase~=r.state and (r.terminal or r.manualSleep or r.manualPassive) then return end
  -- An older untagged sender can still identify involuntary contact by expelled air.
  if not phase and e.air~=nil and K.TOUCHES[e.ev] and (r.stage or 1)<3 and r.state~='out' then follow(r,'going') end
 end
 if not r.on then return end
 if r.terminal and e.ev and not K.TOUCHES[e.ev] and e.ev~='bubbles' then return end
 if (r.terminal or r.manualPassive or r.manualSleep) and (e.ev=='hold' or e.ev=='reach') then return end
 if WATER[e.ev or ''] then WATER[e.ev](r,e)
 elseif e.ev=='reach' then
  -- (An older native build has no such hand.)
  if native.LifeReach and e.bone and number('guard_wound')~=0 then
   local duration=1.8+3.6*e.s
   if native.LifeReach(r.instance,nil,e.bone,duration,.45+.5*e.s) then r.woundUntil=CurTime()+duration end
  end
 elseif e.ev=='hold' then
  -- (A place with a side of its own, such as her hair, needs natives that know the way there.)
  if native.LifeReach and e.bone and (not e.dir or native.LifeReachWay) then r.holdTill=CurTime()+K.HoldFor(e.s) native.LifeReach(r.instance,nil,e.bone,K.HoldFor(e.s),.25,e.dir) end
 elseif e.ev then
  if e.ev=='hit' then r.hit={at=CurTime(),s=e.s,bone=e.bone} end
  local clip=e.air and e.v and r.voice and mmdhl.lifeVoices and mmdhl.lifeVoices.Clip and mmdhl.lifeVoices.Clip(r.voice,e.v,e.dice or 0)
  if (r.stage or 1)>=3 and K.TOUCHES[e.ev] then r.bones=r.bones or Life.BonesOf(ent) Life.Told('MMDHLLifeBlow',ent,r.stage,e.ev,Life.PartOf(r.bones,e.bone),e.s,e.dir,e.air or 0) end
  -- What startles or hurts her takes the hand away from her hair.
  if r.holdTill and LETGO[e.ev] then if CurTime()<r.holdTill then native.LifeReach(r.instance) end r.holdTill=nil end
  local ok,reason=native.LifeEvent(r.instance,e.ev,e.s,e.dir,e.bone,e.seed,e.air,e.air and (clip and clip.seconds*100/K.Pitch(e.dice,clip) or .35) or nil)
  if Life.Trace then Life.Trace(ent,'face',e.ev,ok and 'delivered' or 'unavailable','strength',e.s,'stage',r.stage,'held',r.locked,'nativeError',reason) end
 end
 if e.hands then hold(r,e.hands[1],e.hands[2]) end
 cue(r,e.ev,e.bone,e.s,e.seed,e.hands,CurTime())
 if e.v=='words' then if Voice then Voice.Words(r,e.dice,e.seed) end
 elseif e.v and Voice then Voice.Play(r,e.v,e.vs,e.dice) end
end
local function receive(tagged)
 local n=min(net.ReadUInt(5),Life.MOST_EVENTS)
 local showing=Life.Showing()
 for _=1,n do
  local e=Life.ReadEvent()
  if tagged then e.episode=net.ReadUInt(23) end
  if showing and e.episode~=0 then event(e) end
 end
end
net.Receive(Life.NET,function() receive(false) end)
if Life.NET_EPISODE then net.Receive(Life.NET_EPISODE,function() receive(true) end) end
local function all() for ent,who in pairs(mmdhl.Characters()) do come(ent,who) end end
local function none()
 arriving=nil
 for ent,r in pairs(here) do
  if r.solo then suspend(r) else stop(r) end
  here[ent]=nil
 end
 timer.Remove('MMDHL.LifeWatch') if Voice then Voice.Rest() end
end
Life.parts[#Life.parts+1]={
 on=function()
  if not Life.Available() then return end
  hook.Add('MMDHLCharacterAppeared','MMDHL.Life',come) hook.Add('MMDHLCharacterChanged','MMDHL.Life',come) hook.Add('MMDHLCharacterGone','MMDHL.Life',gone)
  all()
 end,
 off=function()
  hook.Remove('MMDHLCharacterAppeared','MMDHL.Life') hook.Remove('MMDHLCharacterChanged','MMDHL.Life') hook.Remove('MMDHLCharacterGone','MMDHL.Life')
  none()
 end}
cvars.AddChangeCallback('mmdhl_life_show',function(_,_,value) if tonumber(value)==0 then none() elseif Life.active and Life.Available() then all() end end,'MMDHL.Life')

-- For the page and the menus -----------------------------------------------------------------------------------------------
function Life.Ask(ent,what,value,token)
 local id=Life.ASK_AT[what]
 if not id or not IsValid(ent) or ent:EntIndex()<0 then return false end
 local current=ent:GetNW2Int(Life.CHOICE,0)
 if token and token~=current or current==0 and id>11 then return false end
 net.Start(Life.NET_ASK)
 net.WriteUInt(current>0 and Life.BOUND or id,4)
 net.WriteEntity(ent) net.WriteString(value or '')
 if current>0 then net.WriteUInt(id,4) net.WriteUInt(current,31) end
 net.SendToServer()
 return true
end
-- The character in front of this player: the one looked at, else the nearest in view.
function Life.Aimed()
 local me=LocalPlayer() if not IsValid(me) then return nil end
 local best,score
 local eye,aim=me:EyePos(),me:GetAimVector()
 for ent,r in pairs(here) do
  if IsValid(ent) and ent~=me and ent:EntIndex()>0 and r.who and r.who~=0 then
   local to=ent:WorldSpaceCenter()-eye local d=to:Length()
   local off=math.deg(math.acos(clamp(aim:Dot(to/max(d,1)),-1,1)))
   if d<1500 and off<60 then local s=off+d/60 if not score or s<score then best,score=ent,s end end
  end
 end
 -- Nobody there: themselves, when they wear one.
 return best or here[me] and (here[me].who or 0)~=0 and me or nil
end
-- {alive=, resting=, ms=}: how many characters live here now and what that costs a frame.
function Life.Count()
 local n=0 for _,r in pairs(here) do if r.on then n=n+1 end end
 local t=native and native.LifeInfo and native.LifeInfo()
 return {alive=n,resting=t and t.resting or 0,ms=t and t.ms or 0}
end
