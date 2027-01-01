-- Exercise the real context property, controller receiver and localized labels.
local folder,scenario=...
local function noop() end
local function valid(o) return type(o)=='table' and not o.removed end
local function variable(v)
 return {value=tostring(v),GetMax=noop,GetString=function(s) return s.value end,GetInt=function(s) return tonumber(s.value) or 0 end,
  GetBool=function(s) return s:GetInt()~=0 end,GetDefault=function() return tostring(v) end}
end
local function utfLen(s) local _,n=s:gsub('[^\128-\191]','') return n end
local function utfOffset(s,n)
 local i=0
 for at in s:gmatch('()[^\128-\191]') do i=i+1 if i==n then return at end end
 return #s+1
end
local function panel()
 local p={enabled=true,checked=false,children={},min=100,SetIcon=noop,PerformLayout=noop,InvalidateLayout=noop,SetAlpha=noop,
  SetTextColor=noop,SetFont=noop,SetCursor=noop,AddChoice=noop,CenterVertical=noop,Add=panel}
 function p:AddOption(label,cb)
  local child=panel() child.label=label child.DoClick=cb child.ParentMenu=self
  self.children[#self.children+1]=child
  return child
 end
 function p:AddSubMenu(label)
  if label then local opt=self:AddOption(label) return opt:AddSubMenu(),opt end
  self.SubMenu=panel()
  return self.SubMenu
 end
 function p:GetChildren() return self.children end
 function p:GetFont() return 'DermaDefault' end
 function p:SetText(value) self.label=value end
 function p:SetChecked(value) self.checked=value end
 function p:SetEnabled(value) self.enabled=value end
 function p:SetTooltip(value) self.hint=value end
 function p:GetMinimumWidth() return self.min end
 function p:SetMinimumWidth(w) self.min=w end
 function p:SetMaxHeight(h) self.max=h end
 function p:SetTall(h) self.height=h end
 function p:AddSpacer() end
 function p:Open(x) self.x=x end
 function p:GetWide() return self.min end
 function p:LocalToScreen() return self.left or 0,0 end
 function p:Hide() self.hidden=true end
 function p:SetConVar(value) self.cvar=value end
 function p:SetDefaultValue(value) self.default=value end
 function p:find(text,optional)
  for _,opt in ipairs(self.children) do
   if opt.label==text or opt.label:sub(1,#text+6)==text..'  ·  ' then return opt end
  end
  if not optional then error('missing option '..text,2) end
 end
 function p:group(text) return assert(self:find(text).SubMenu,text) end
 return p
end
local function actor(kind,state)
 local ent={kind=kind,state=state or 'awake',index=10,gen=7,created=83,token=255,asset='model-a',role=kind=='body' and 'npc' or ''}
 function ent:IsPlayer() return self.kind=='player' end
 function ent:IsRagdoll() return self.kind=='ragdoll' or self.kind=='body' or self.kind=='corpse' end
 function ent:EntIndex() return self.index end
 function ent:GetCreationID() return self.created end
 function ent:GetNW2Int(k,d) if k=='MMDHLGeneration' then return self.gen end return self[k] or d end
 function ent:GetNW2Bool(k,d) if k=='MMDHLActiveDriven' then return self.role~='' end return self[k] or d end
 function ent:GetNW2String(k,d) if k=='MMDHLActiveKind' then return self.role end return d end
 function ent:GetClass() return self:IsRagdoll() and 'prop_ragdoll' or self.kind end
 function ent:GetPhysicsObjectCount() return self.count or 18 end
 function ent:CPPICanTool(ply,key) return self.denied~=key end
 return ent
end
local function realm(server)
 local a={host=true,admin=false}
 function a:IsListenServerHost() return self.host end
 function a:IsAdmin() return self.admin end
 local props,receive={},{}
 local vars={developer=variable(0)}
 local env=setmetatable({SERVER=server,CLIENT=not server,MAX_EDICT_BITS=13,FCVAR_ARCHIVE=1,FCVAR_REPLICATED=2,
  now=1,events={},timers={},props=props,player=a,vars=vars,scale=1,width=1280,height=720,IsValid=valid,isstring=function(s) return type(s)=='string' end,
  utf8={len=utfLen,offset=utfOffset},LocalPlayer=function() return a end,AddCSLuaFile=noop,include=noop,Color=noop,
  game={SinglePlayer=function() return false end},hook={Add=noop,Run=noop},cvars={AddChangeCallback=noop},GetGlobal2Bool=function() return false end,
  GetConVar=function(k) return vars[k] end,RunConsoleCommand=function(k,v) vars[k].value=tostring(v) end,
  properties={CanBeTargeted=function(e) return not e.far end},util={AddNetworkString=noop,NetworkStringToID=function() return 1 end},
  gamemode={Call=function(_,_,key,e) return e.protected~=key end},
  file={Read=function(name) local f=assert(io.open(folder..'/../../'..name,'rb')) local data=f:read('*a') f:close() return data end}}, {__index=_G})
 env.CurTime=function() return env.now end env.RealTime=env.CurTime
 env.ScrW=function() return env.width end env.ScrH=function() return env.height end
 env.surface={SetFont=noop,GetTextSize=function(s) return utfLen(s)*7*env.scale,15*env.scale end}
 env.GetGlobal2String=function() return env.off and 'off' or 'on' end
 env.CreateConVar=function(k,v) vars[k]=variable(k=='mmdhl_active_ragdoll_defaults' and '5' or v) return vars[k] end
 env.CreateClientConVar=env.CreateConVar
 env.timer={Simple=function(_,f) env.timers[#env.timers+1]=f end,Create=noop}
 env.chat={AddText=function(text) env.chatLine=text end}
 env.SetClipboardText=function(text) env.clipboard=text end
 local function put(v,n) local p=env.packet p.n=p.n+n p[#p+1]=v end
 local function get() env.offset=env.offset+1 return env.input[env.offset] end
 env.net={Receive=function(k,f) receive[k]=f end,Start=function(k) env.packet={id=k,n=0} end,
  WriteUInt=put,WriteEntity=function(e) put(e,env.MAX_EDICT_BITS) end,WriteString=function(s) put(s,(#s+1)*8) end,
  ReadEntity=get,ReadString=get,ReadUInt=get,SendToServer=noop,Send=noop}
 env.properties.Add=function(k,v)
  props[k]=v
  function v:MsgStart() env.net.Start(k) env.packet.n=(#k+1)*8 end
  function v:MsgEnd() end
 end
 function env.send(packet)
  env.input,env.offset=packet,0
  if props[packet.id] then props[packet.id]:Receive(packet.n,a) else receive[packet.id](packet.n,a) end
 end
 local M={}
 local life={active=true,model={TEMPERS={{id='balanced'},{id='cheerful'}}},here={},DEFAULTS={mmdhl_life_head_faint='15'},
  SETTINGS={{'mmdhl_life_head_faint','15',0,100}},CLIENT_SETTINGS={},Stage=function() return 1 end}
 env.mmdhl={active=M,life=life,IsMMD=function(e) return not e.stock end,CharacterKind=function(e) return e.kind end,
  CarrierBodyCount=function(e) return e:GetPhysicsObjectCount() end,GetAsset=function(e) return e.asset end,
  OwnsEntity=function(_,e) return not e.foreign end,CanEdit=server and function(_,e,k) return not e.veto and e.protected~=k end or nil}
 local function note(...) env.events[#env.events+1]={...} end
 life.Ask=note
 life.Selection=function(e)
  if e.noLife then return end
  return {state=e.state,token=e.token,npc=e.npc or e.kind=='body' or e.kind=='npc',sleep=e.sleep or e.state=='asleep',
    passive=e.state=='passive',manualPassive=e.manualPassive,
    terminal=e.state=='terminal',declining=e.declining}
 end
 life.Serves=function() return life.active end
 life.MayAsk=function(_,e) return not e.refused end
 life.cast=setmetatable({},{__index=function(_,ent) return ent end})
 life.rest={Current=function(e,token) return not e.obsolete and token==e.token end,
  Independent=function(e) return e.kind=='ragdoll' and not e.linked end,
  MayChange=function(e) return not e.foreign and not e.veto and e.denied~='mmdhl_life' and e.protected~='mmdhl_life' end}
 life.StrainReport=function(e) note(e,'report') return 'L hip M=6Nm' end
 life.FaceProfile=function() return 'default' end
 life.FaceEditor=function(e) note(e,'editor') end
 life.voice={Names=function() return {{name='A',id='a'},{name=env.voice or 'B',id='b'}} end,Sample=function(e,id) note(e,'sample',id) end}
 env.mmdhl.bodySound={SkinOf=function() return 'clothed' end,SetSkin=function(id,k) note(id,'skin',k) end}
 local function load(name) setfenv(assert(loadfile(folder..'/'..name..'.lua')),env)() end
 load('i18n') load('active')
 M.active=true M.RegisterProperties()
 if server then M.Existing=function(e) return e.existing end end
 M.Wake=function(e) note(e,'controller') end
 M.Rest=function(e) note(e,'rest') end
 if not server then load('life_ui') end
 function env.open(ent)
  local p=props.mmdhl_life
  if not p:Filter(ent,a) then return end
  if not ent.hidden then life.here[ent]=life.here[ent] or {on=true,voiceAt=1,temper=1} end
  local root=panel():AddOption('')
  p:MenuOpen(root,ent)
  return root.SubMenu,root
 end
 return env
end
local cases={}

function cases.tree()
 local c=realm(false)
 for _,kind in ipairs({'prop','player','preview','copy','dancer'}) do assert(not c.open(actor(kind))) end
 for _,flag in ipairs({'stock','far','MMDHLPhysicsTestCopy','MMDHLPhysicsModelPreview','MMDHLNoDraw','MMDHLActiveTaken','MMDVMDNPCDancing'}) do
  local e=actor('ragdoll') e[flag]=true assert(not c.open(e),flag)
 end
 for _,kind in ipairs({'npc','body','corpse'}) do
  local menu=assert(c.open(actor(kind)))
  assert(not menu:find('Physics',true))
  assert(not menu:group('State'):find('Fully kill now',true))
  assert(menu:group('Behaviour'):group('Voice'))
 end
 local e=actor('ragdoll')
 local m,p=c.open(e)
 assert(p.label=='Character' and #m.children==3 and not m:find('Diagnostics',true))
 for _,role in ipairs({'','dummy'}) do
  e.role=role
  for _,id in ipairs({'mmdhl_active_wake','mmdhl_active_rest'}) do
   local old=c.props[id] assert(not old:Filter(e,c.player),id)
  end
 end
 e.role='npc' assert(not c.open(e):group('State'):find('Fully kill now',true))
 e.role='' e.npc=true assert(not c.open(e):group('State'):find('Fully kill now',true))
 e.protected='mmdhl_life' assert(not c.open(e))
 assert(not c.packet and #c.events==0 and #c.timers==0)
end

function cases.states()
 local c=realm(false)
 local e=actor('ragdoll')
 local expected={
  awake='Sleep,Faint now,Passive now,Fully kill now,Make lifeless',
  asleep='Wake,Faint now,Passive now,Fully kill now,Make lifeless',
  out='Wake,Sleep,Passive now,Fully kill now,Make lifeless',
  passive='Wake,Sleep,Fully kill now,Make lifeless',
  under='Sleep,Faint now,Passive now,Fully kill now,Make lifeless',
  dead='',terminal='',lifeless='',dying='Passive now,Fully kill now',going='Passive now,Fully kill now'
 }
 for state,want in pairs(expected) do
  e.state=state e.declining=state=='dying' or state=='going'
  local menu=c.open(e)
  local choices,ticked={},0
  for _,opt in ipairs(menu:group('State').children) do
   if opt.checked then ticked=ticked+1 end
   if opt.enabled then choices[#choices+1]=opt.label else
    assert(opt.hint and #opt.hint>1)
    opt:DoClick()
   end
  end
  assert(table.concat(choices,',')==want,state..': '..table.concat(choices,','))
  assert(ticked==1,state..': one accepted state')
  if want=='' or e.declining then assert(menu:group('Physics'):find('Bring to life').enabled) end
 end
 assert(#c.events==0,'disabled actions never send')
 -- A rescue may remain in progress after the mouth clears. Only the
 -- depleted-airway bit changes whether Wake is available.
 local air='MMDHLLifeAir'
 local flooded=actor('ragdoll','out')
 assert(c.open(flooded):group('State'):find('Wake').enabled,'older client without an air key')
 c.mmdhl.life.AIR=air
 local open,top=c.open(flooded)
 local wake=open:group('State'):find('Wake')
 assert(wake.enabled,'server without the air field')
 flooded[air]=31 top:Think()
 assert(top.enabled,'older compression and coverage bits leave the menu open')
 flooded[air]=32 wake:DoClick()
 assert(#c.events==0 and c.chatLine==c.mmdhl.L'life.menu.stale','previously available Wake became stale')
 for _,value in ipairs({32,47,48,63,96}) do
  for _,target in ipairs({flooded,actor('body','asleep')}) do
   target[air]=value
   local button=c.open(target):group('State'):find('Wake')
   assert(not button.enabled and button.hint==c.mmdhl.L'life.menu.air','depleted airway '..value)
   button:DoClick()
  end
 end
 assert(#c.events==0,'blocked Wake never sends')
 local _,blocked=c.open(flooded)
 flooded[air]=64 blocked:Think()
 assert(not blocked.enabled and c.open(flooded):group('State'):find('Wake').enabled,'air recovered')
 flooded[air]=nil flooded.token=0
 assert(c.open(flooded):group('State'):find('Wake').enabled,'legacy unbound server')
 e.state='out' e.declining=true
 local dying=c.open(e)
 assert(not dying:group('State'):find('Wake').enabled and dying:group('State'):find('Passive now').enabled)
 assert(dying:group('State'):find('Unconscious after fatal injury').checked)
 dying:group('Physics'):find('Bring to life'):DoClick() assert(c.events[1][2]=='awake')
 local threshold=actor('ragdoll','passive') threshold.manualPassive=false
 local automatic=c.open(threshold):group('State')
 assert(automatic:find('Passive from damage').checked and automatic:find('Passive now').enabled)
 local sleeping=actor('ragdoll','out') sleeping.sleep=true
 assert(c.open(sleeping):find('State  ·  Fainted during sleep'))
 local npc=actor('body','asleep') npc.denied='mmdhl_active'
 assert(not c.open(npc):group('State'):find('Wake').enabled)
 assert(not c.open(npc):group('Behaviour'):find('Voice').enabled)
 e.state='awake' e.declining=false e.role='dummy'
 local driven=c.open(e)
 assert(driven:group('Physics'):find('Put down').enabled and not driven:group('State'):find('Make lifeless').enabled)
 e.state='terminal'
 local terminal=c.open(e):group('Physics')
 assert(not terminal:find('Bring to life').enabled and terminal:find('Put down').enabled)
 e.role='' e.state='awake' e.count=12
 assert(not c.open(e):group('Physics'):find('Stand up').enabled)
 e.count=18 c.off=true
 assert(not c.open(e):group('Physics'):find('Stand up').enabled)
 assert(c.open(e):group('State'):find('Sleep').enabled)
 assert(not c.open(actor('npc')):group('State'):find('Sleep').enabled)
 assert(c.open(actor('body','asleep')):group('State'):find('Wake').enabled)
 c.off=false c.vars.mmdhl_active_ragdoll_npcs.value='1'
 assert(not c.open(actor('npc')):group('State'):find('Passive now').enabled)
 assert(c.open(actor('body')):group('State'):find('Sleep').enabled)
 e.token=0
 local old=c.open(e):group('State')
 assert(not old:find('Faint now',true) and not old:find('Passive now',true) and not old:find('Fully kill now',true))
 assert(old:find('Sleep').enabled)
 c.mmdhl.life.active=false
 local controller=c.open(e)
 assert(#controller.children==1 and controller:group('Physics'):find('Bring to life').enabled)
 c.off=true assert(not c.open(e))
end

function cases.activation()
 local c=realm(false)
 local key=c.mmdhl.active.MENU_EXISTING
 local reason=c.mmdhl.L'life.menu.existing'
 local e=actor('ragdoll')
 local previous=c.open(e):group('Physics'):find('Stand up')
 e[key]=e.created
 previous:DoClick()
 assert(not c.packet and c.chatLine==c.mmdhl.L'life.menu.stale','activation changed under an open menu')
 local m=c.open(e)
 local stand=m:group('Physics'):find('Stand up')
 assert(not stand.enabled and stand.hint==reason)
 assert(m:group('State'):find('Sleep').enabled,'independent Life actions remain available')
 e.state='lifeless'
 assert(c.open(e):group('Physics'):find('Bring to life').enabled,'revival does not start the controller')
 c.mmdhl.life.active=false
 local fallback=c.open(e):group('Physics'):find('Bring to life')
 assert(not fallback.enabled and fallback.hint==reason)
 c.mmdhl.life.active=true e.state='awake'
 e.gen=e.gen+1
 assert(not c.open(e):group('Physics'):find('Stand up').enabled,'new model on the same entity')
 e.created=e.created+1
 assert(c.open(e):group('Physics'):find('Stand up').enabled,'old marker cannot affect a reused entity index')
 local npc=actor('npc')
 local old=c.open(npc):group('State'):find('Sleep')
 npc[key]=npc.created
 old:DoClick()
 assert(#c.events==0,'stale NPC request')
 local state=c.open(npc):group('State')
 for _,label in ipairs({'Sleep','Faint now','Passive now'}) do
  local button=state:find(label)
  assert(not button.enabled and button.hint==reason,label)
  button:DoClick()
 end
 npc.kind='body' npc.role='npc' npc.state='asleep'
 assert(c.open(npc):group('State'):find('Wake').enabled,'retained carrier')
 assert(#c.events==0)
end

function cases.behaviour()
 local c=realm(false)
 local e=actor('ragdoll')
 local b=c.open(e):group('Behaviour')
 local v=b:group('Voice')
 assert(v:find('A').checked)
 v:find('B'):DoClick()
 assert(c.events[1][1]==e and c.events[1][2]=='voice' and c.events[1][3]=='b' and c.events[1][4]==e.token)
 assert(c.events[2][2]=='sample')
 local t=b:group('Temperament')
 t:find(c.mmdhl.L'life.temper.cheerful'):DoClick()
 assert(c.events[3][2]=='temper' and c.events[3][3]=='cheerful' and c.events[3][4]==e.token)
 b:group('Contact sound'):find('Bare skin'):DoClick()
 assert(c.events[4][1]=='model-a' and c.events[4][2]=='skin' and c.events[4][3]=='bare')
 b:find('Model expressions…'):DoClick() assert(c.events[5][2]=='editor')
 for _,name in ipairs({'Greet','Startle','Comfort'}) do b:find(name):DoClick() end
 assert(c.events[6][2]=='greet' and c.events[7][2]=='startle' and c.events[8][2]=='calm')
 e.asset='model-b'
 b:group('Contact sound'):find('Bare skin'):DoClick() b:find('Model expressions…'):DoClick() v:find('A'):DoClick()
 assert(#c.events==8 and c.chatLine==c.mmdhl.L'life.menu.stale')
 local hidden=actor('ragdoll') hidden.hidden=true
 assert(not c.open(hidden):group('Behaviour'):find('Voice').enabled)
 assert(c.open(hidden):group('State'):find('Sleep').enabled)
end

function cases.selection()
 local c=realm(false)
 local e=actor('ragdoll')
 local m,option=c.open(e)
 local state=m:group('State')
 assert(state:find('Wake').checked)
 for i,pair in ipairs({{'Sleep','sleep'},{'Faint now','faint'},{'Passive now','passive'},{'Fully kill now','kill'},{'Make lifeless','lifeless'}}) do
  state:find(pair[1]):DoClick()
  assert(c.events[i][2]==pair[2] and c.events[i][4]==e.token)
  assert(not state:find(pair[1]).checked and state:find('Wake').checked,'no optimistic check')
 end
 e.state='asleep' e.token=e.token+1
 state:find('Fully kill now'):DoClick() assert(#c.events==5,'previous episode')
 option:Think() assert(not option.enabled and m.hidden and option.SubMenu==nil)
 local after=c.open(e):group('State')
 assert(after:find('Sleep').checked and not after:find('Wake').checked)
 after:find('Wake'):DoClick() assert(c.events[6][2]=='wake' and c.events[6][4]==e.token)
 for key,bad in pairs({gen=e.gen+1,created=e.created+1,removed=true,kind='body',role='npc',token=e.token+1,protected='mmdhl_life'}) do
  local previous=e[key] e[key]=bad
  after:find('Fully kill now'):DoClick()
  assert(#c.events==6,key)
  e[key]=previous
 end
 c.mmdhl.life.here[e]={on=true} after:find('Fully kill now'):DoClick()
 assert(#c.events==6,'new local binding')
end

function cases.transport()
 local c,s=realm(false),realm(true)
 local e=actor('ragdoll')
 c.open(e):group('Physics'):find('Stand up'):DoClick()
 local wake=c.packet
 assert(wake.id=='mmdhl_active_wake' and wake[1]==e and wake[2]==e.gen and wake[3]==e.token)
 local function reject(key,bad)
  local previous=e[key] e[key]=bad
  s.now=s.now+1 s.send(wake)
  assert(#s.events==0,key)
  e[key]=previous
 end
 for key,bad in pairs({foreign=true,veto=true,removed=true,far=true,count=5,refused=true,kind='body',obsolete=true,linked=true,existing=true,
  state='asleep',role='npc',npc=true,denied='mmdhl_active',protected='mmdhl_active',token=8,gen=10}) do reject(key,bad) end
 reject('denied','mmdhl_life') reject('protected','mmdhl_life')
 s.now=s.now+1 s.send({id=wake.id,n=wake.n-64,e})
 assert(#s.events==0,'unbound legacy request')
 s.mmdhl.active.active=false s.send(wake) assert(#s.events==0)
 s.mmdhl.active.active=true s.now=s.now+1 s.send(wake) s.send(wake)
 assert(#s.events==1 and s.events[1][2]=='controller','rate-limited')
 e.role='dummy' s.now=s.now+1 s.send(wake) assert(#s.events==1,'already driven')
 c.open(e):group('Physics'):find('Put down'):DoClick()
 local rest=c.packet assert(rest.id=='mmdhl_active_rest')
 e.role='npc' s.now=s.now+1 s.send(rest) assert(#s.events==1,'linked carrier')
 e.role='dummy' s.now=s.now+1 s.send(rest) assert(#s.events==2 and s.events[2][2]=='rest')
 c.mmdhl.life.active=false s.mmdhl.life.active=false e.role=''
 c.open(e):group('Physics'):find('Bring to life'):DoClick()
 s.now=s.now+1 s.send(c.packet) assert(#s.events==3 and c.packet[3]==0)
end

function cases.diagnostics()
 local c,s=realm(false),realm(true)
 local e=actor('ragdoll')
 c.vars.developer.value='1'
 local function diagnostic() return c.open(e):group('Diagnostics') end
 local function show()
  diagnostic():find('Show state and control'):DoClick()
  return c.packet
 end
 diagnostic():find('Copy local summary'):DoClick()
 local summary=assert(c.clipboard)
 assert(summary:find('Awake') and not summary:find(e.asset) and not c.packet)
 c.player.host=false show() assert(not c.packet,'no joint request from guest') c.player.host=true
 local request=show()
 s.player.host=false s.send(request) assert(not s.packet)
 s.player.host=true e.foreign=true s.now=s.now+1 s.send(request) assert(not s.packet)
 e.foreign=false e.token=9 s.now=s.now+1 s.send(request) assert(not s.packet)
 e.token=request[3] s.now=s.now+1 s.send(request)
 local stale=assert(s.packet)
 request=show()
 c.send(stale) assert(c.chatLine==summary,'late report')
 s.now=s.now+1 s.send(request)
 c.send(s.packet) assert(c.chatLine:find('L hip M=6Nm',1,true) and c.clipboard==summary)
 request=show() s.now=s.now+1 s.send(request)
 e.gen=e.gen+1 c.send(s.packet) assert(c.chatLine==summary,'reused entity')
 request=show() s.now=s.now+1 s.send(request)
 c.timers[#c.timers]() c.chatLine=nil c.send(s.packet)
 assert(not c.chatLine and c.clipboard==summary,'expired report')
end

function cases.layout()
 local c=realm(false)
 local e=actor('ragdoll')
 c.voice=('長い声の名前'):rep(30)
 for _,language in ipairs({'en','fr','ja','ko','ru','zh-cn','zh-tw'}) do
  c.vars.mmdhl_language.value=language c.mmdhl.I18n.Check()
  assert(c.mmdhl.I18n.current==language)
  for _,scale in ipairs({1,2}) do
   c.scale=scale c.width=scale==1 and 1280 or 640 c.height=c.width*.6
   local m,p=c.open(e)
   assert(p.label==c.mmdhl.L'life.menu')
   local function check(menu)
    assert(menu.min<=c.width*.56 and menu.max<=c.height*.7)
    for _,opt in ipairs(menu.children) do
     assert(not opt.label:find('mmdhl%.') and c.surface.GetTextSize(opt.label)+70<=menu.min)
     opt:PerformLayout()
     if scale==2 then assert(opt.height>30) end
     if opt.SubMenu then check(opt.SubMenu) end
    end
   end
   check(m)
   local b=m:group(c.mmdhl.L'life.menu.behaviour')
   local voice=b:find(c.mmdhl.L'life.voice')
   local last=voice.SubMenu.children[3]
   assert(last.hint==c.voice and last.label:sub(-3)=='…')
   assert(last.label==c.voice:sub(1,#last.label-3)..'…')
   voice.left=c.width-80
   voice.SubMenu:Open(c.width-10,0,false,voice)
   assert(voice.SubMenu.x+voice.SubMenu:GetWide()<=c.width,'right edge')
  end
 end
 assert(not c.packet and #c.events==0)
end

function cases.settings()
 local c=realm(false)
 local m=c.mmdhl
 local rows={}
 local function control(label,min,max,decimals)
  local p=panel() p.low,p.high,p.precision=min,max,decimals
  if label then rows[label]=p end
  return p
 end
 local ui={advanced=noop,main=noop,text=noop,status=control,combo=control,number=control,check=control,action=control}
 m.SettingsForm=function() ui.form=true return ui end
 m.SettingsTab=function() ui.form=false return ui end
 for _,build in ipairs({m.BuildLifeSettings,m.BuildLifeSettingsForm}) do
  rows={} build()
  local p=assert(rows[m.L'life.head_faint'])
  assert(p.cvar=='mmdhl_life_head_faint' and p.default==15 and p.low==0 and p.high==100 and p.precision==0)
  c.player.host=false p:Think() assert(not p.enabled and p.MMDHLServer)
  c.player.host=true p:Think() assert(p.enabled)
 end
end

assert(cases[scenario],scenario)()
print('PASS '..scenario)
