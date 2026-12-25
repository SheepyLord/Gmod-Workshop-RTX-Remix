-- Face Poser in two independent Lua environments. The stock-tool stand-in selects on the server, writes
-- native sliders on its owner and starts playing those sliders back a second later.
local path,scenario=...
local function close(v,w,reason)
 assert(type(v)=='number' and math.abs(v-w)<1e-5,(reason or 'weight')..': '..tostring(v)..' expected '..w)
end
local function valid(x) return type(x)=='table' and not x.gone end
local null={gone=true}
local function morph(i,name,native) return {mmd=i-1,native=native,name=name,original=name} end
local function character(class)
 local e={class=class or 'npc_citizen',values={.12,.19,.36,.72},scale=1.5,shown={[2]=.6,[3]=.75},
  data={MMDHLLifeWho=37,MMDHLRig='rig1',MMDHLGeneration=11},rig={morphs={
  morph(1,'other',1),morph(2,'brow',0),morph(3,'lid',-1),morph(4,'coat',-1)}}}
 function e:GetNW2Int(key,v) return self.data[key] or v end
 e.GetNW2String=e.GetNW2Int e.GetNW2Bool=e.GetNW2Int
 function e:SetNW2String(key,v) self.data[key]=v end
 function e:SetNW2Bool(key,v) self.data[key]=v end
 function e:GetClass() return self.class end
 function e:GetFlexBounds(i) if i==0 then return -1,1 end return 0,1 end
 function e:GetFlexScale() return self.scale end
 function e:GetFlexNum() return 2 end
 function e:HasFlexManipulatior() return true end
 function e:GetFlexWeight(i) return self.values[2-i] end
 function e:SetFlexWeight(i,v) self.values[2-i]=v end
 function e:SetFlexScale(v) self.scale=v end
 return e
end

local function panel()
 local p={buttons={}}
 function p:GetChildren() return {} end
 function p:Help() end
 function p:AddItem(i) if i.DoClick then self.buttons[i.text]=i.DoClick end end
 function p:TextEntry() return {SetUpdateOnType=function() end} end
 return p
end
local function widget()
 local function noop() end
 return {SetText=function(self,v) self.text=v end,SetEnabled=function(self,v) self.enabled=v end,SetPlaceholderText=noop,SetMinMax=noop,SetTooltip=noop,SetDecimals=noop,
  SetValue=function(self,v) self.value=v if self.OnValueChanged then self:OnValueChanged(v) end end,
  GetValue=function() return 'my-face' end}
end

local function world(multiplayer)
 local w={now=10,access=true,clientWrites=0,serverWrites=0,reads=0,packets={},timers={},convars={},panel=panel(),files={}}
 function w:time(dt)
  self.now=self.now+dt
  local timers=self.timers self.timers={}
  for _,t in ipairs(timers) do if t.at<=self.now then t.fn() else table.insert(self.timers,t) end end
 end
 local function realm(server)
  local env=setmetatable({SERVER=server,CLIENT=not server,NULL=null,MAX_EDICT_BITS=13},{__index=_G})
  local user,gun,tool={},{},{FaceTimer=0}
  env.user,env.gun,env.hooks=user,gun,{}
  function user:GetTool(mode) assert(mode=='faceposer') return self.tool end
  function user:ConCommand(cmd) local key,v=cmd:match('(%S+) (.+)') w.convars[key]=tonumber(v) end
  function env.LocalPlayer() return user end
  function env.RunConsoleCommand(key,v) w.convars[key]=tonumber(v) end
  function env.IsFirstTimePredicted() return not w.replay end
  function env.CurTime() return w.now end
  env.RealTime=env.CurTime
  env.IsValid=valid
  function env.isnumber(v) return type(v)=='number' end
  function env.istable(v) return type(v)=='table' end
  env.math=setmetatable({Clamp=function(v,l,h) return math.max(l,math.min(h,v)) end},{__index=math})
  env.vgui={Create=widget}
  env.player={GetAll=function() return {user} end}
  env.controlpanel={Get=function(mode) assert(mode=='faceposer') return w.panel end}
  env.hook={Add=function(name,id,fn) env.hooks[name]=fn end}
  env.timer={Simple=function(delay,fn) table.insert(w.timers,{at=w.now+delay,fn=fn}) end}
  env.util={AddNetworkString=function() end,TableToJSON=function(x) return x end,JSONToTable=function(x) return x end}
  env.file={CreateDir=function() end,Write=function(k,v) w.files[k]=v end,Read=function(k) return w.files[k] end}
  env.weapons={GetStored=function(id) assert(id=='gmod_tool') return {Tool={faceposer=tool}} end}
  local m={L=function(k) return k end,life={Touched=function(e) w.touch=e end}}
  env.mmdhl=m
  local instances={}
  function m.GetInstance(e)
   if not e.instance then e.instance=#instances+1 instances[e.instance]=e end
   return e.instance
  end
  function m.IsMMD(e) return valid(e) and not e.ordinary end
  function m.GetRig(e) return e.rig end
  function m.GetMorphs(e) return e.rig.morphs end
  function m.GetMorphWeight(e,i) return e.values[i+1] end
  function m.SetMorphWeight(e,i,v)
   if server then w.serverWrites=w.serverWrites+1 else w.clientWrites=w.clientWrites+1 end
   e.values[i+1]=v
  end
  function m.SetMorphWeights(e,values)
   for i=1,#e.rig.morphs do m.SetMorphWeight(e,i-1,values[i]) end
   return true
  end
  function m.CanEdit(p,e,prop) assert(server and p==user and prop=='faceposer') return w.access end
  m.native={LifePose=function(id) assert(not server) w.reads=w.reads+1 return instances[id].shown end}

  local net,writing,reading={},nil,nil
  env.net=net
  function net.Receive(name,fn) assert(name=='mmdhl_face_read') env.receiver=fn end
  function net.Start(name) assert(name=='mmdhl_face_read') writing={fields={},bits=0,fromServer=server} end
  function net.WriteUInt(v,bits)
   writing.bits=writing.bits+bits table.insert(writing.fields,{v,bits})
  end
  function net.WriteFloat(v) net.WriteUInt(v,32) end
  function net.WriteEntity(e) net.WriteUInt(e,env.MAX_EDICT_BITS) end
  local function send() table.insert(w.packets,writing) writing=nil end
  function net.Send(p) assert(server and p==user) send() end
  function net.SendToServer() assert(not server) send() end
  function net.ReadUInt(bits)
   local pair=assert(reading.fields[reading.next],'read beyond packet')
   assert(pair[2]==bits,'wrong wire width') reading.next=reading.next+1 return pair[1]
  end
  function net.ReadFloat() return net.ReadUInt(32) end
  function net.ReadEntity() return net.ReadUInt(env.MAX_EDICT_BITS) end
  function env.receive(message)
   assert(message.fromServer~=server,'wrong realm') reading=message reading.next=1
   env.receiver(message.bits,server and user or nil)
   reading=nil
  end

  function tool:GetOwner() return self.wrongOwner or user end
  function tool:GetWeapon() return gun end
  function tool:RebuildControlPanel(ent) w:build(ent) end
  function tool:FacePoserEntity() return server and w.selected or w.netTarget or w.selected end
  function tool:SetFacePoserEntity(e) w.selected=e end
  function tool:GetClientNumber(k) return w.convars['faceposer_'..k] or 0 end
  function tool:RightClick(tr)
   w.right=(w.right or 0)+1
   local e=tr.Entity.AttachedEntity or tr.Entity
   if server then self:SetFacePoserEntity(e) self.FaceTimer=w.now+1 end
   if valid(e) and not (server and multiplayer) then
    for i=0,1 do
     local lo,hi=e:GetFlexBounds(i)
     w.convars['faceposer_flex'..i]=lo+(hi-lo)*e:GetFlexWeight(i)
    end
    w.convars.faceposer_scale=e.scale
   end
   return true
  end
  function tool:LeftClick(tr) self:SetFacePoserEntity(tr.Entity) self.FaceTimer=0 return true end
  function tool:Think()
   if self.FaceTimer>w.now or not valid(w.selected) then return end
   for i=0,1 do
    local lo,hi=w.selected:GetFlexBounds(i)
    w.selected:SetFlexWeight(i,(self:GetClientNumber('flex'..i)-lo)/(hi-lo))
   end
   w.selected:SetFlexScale(self:GetClientNumber('scale'))
  end
  function tool.BuildCPanel(p,e) p.built=e end
  local copy={}
  for k,v in pairs(tool) do copy[k]=v end
  env.tool=copy user.tool=copy env.stored=tool
  setfenv(assert(loadfile(path)),env)()
  env.hooks.InitPostEntity()
  return env
 end
 w.server=realm(true) w.client=realm(false) w:time(0)
 function w:rightClick(ent)
  if multiplayer then self.client.tool:RightClick({Entity=ent}) end
  return self.server.tool:RightClick({Entity=ent})
 end
 function w:packet() return assert(table.remove(self.packets,1),'expected a packet') end
 function w:deliver()
  local p=self:packet()
  if p.fromServer then self.client.receive(p) else self.server.receive(p) end
 end
 function w:finish()
  local n=0
  while #self.packets>0 do self:deliver() n=n+1 assert(n<=4,'network loop') end
  self:time(.01)
 end
 function w:build(e) self.panel=panel() self.client.tool.BuildCPanel(self.panel,e) return self.panel end
 return w
end

local cases={}
function cases.snapshot()
 for _,mp in ipairs({false,true}) do
  for _,class in ipairs({'npc_citizen','prop_ragdoll'}) do
   local w,e=world(mp),character(class)
   local s,c=w.server,w.client
   assert(s.tool.MMDHLOverflow and s.stored.MMDHLOverflow and c.tool.MMDHLOverflow and c.stored.MMDHLOverflow)
   local p=w:build(e)
   assert(p.MMDHLResume.enabled==false,'awaiting snapshot')
   assert(w:rightClick(e))
   if mp then e.shown={[2]=.2,[3]=.1} end -- the expression changed after the predicted click
   w.netTarget=null w:finish()
   assert(e.data.MMDHLFaceHeld and e.MMDHLBeforeFace and not c.mmdhl.faceClipboard)
   w.netTarget=nil w:time(.05)
   assert(p.MMDHLResume.enabled,'resume is available')
   close(w.convars.faceposer_flex0,-.2,'remapped controller')
   close(w.convars.faceposer_flex1,.12,'unmapped original')
   close(p.MMDOverflowControls[2].value,.5,'overflow slider')
   close(c.mmdhl.faceClipboard.brow,.4,'native snapshot')
   close(c.mmdhl.faceClipboard.lid,.5,'overflow snapshot')
   close(c.mmdhl.faceClipboard.coat,.72,'preserved input')
   close(s.user.MMDHLFaceCopy.lid,.5,'server copy')
   close(e.MMDHLBeforeFace.values[2],.19,'saved face')
   assert(e.MMDHLBeforeFace.values[4]==nil and w.clientWrites==0 and w.reads==1,'one read, no slider echo')
   w:time(1.25) s.tool:Think()
   close(e.values[2]*e.scale,.6,'persistent native weight')
   close(e.values[3]*e.scale,.75,'persistent overflow weight')
   p.buttons['faceposer.copy']() p.buttons['faceposer.save']()
   p.buttons['faceposer.reset']()
   assert(e.values[3]==0 and e.data.MMDHLFaceHeld,'blank stays editable')
   p.buttons['faceposer.paste']() close(e.values[3],.5,'panel paste')
   p.buttons['faceposer.reset']() p.buttons['faceposer.load']() close(e.values[2],.4,'loaded snapshot')
   e.values[4]=.31
   p.buttons['faceposer.resume']() w:finish() s.tool:Think()
   assert(w.selected==null and not e.data.MMDHLFaceHeld and not e.MMDHLBeforeFace)
   close(e.values[2],.19,'native restored') close(e.values[3],.36,'overflow restored') close(e.values[4],.31,'unrelated edit preserved')
  end
 end
end

-- Load the real client watcher against the same entity. A held flag can change even when the packed
-- moods have not changed, and it must reserve the face without turning off the rest of the character.
function cases.mask()
 local folder=assert(path:match('^(.*[/\\])'))
 for _,kind in ipairs({'living','limp','driven','out','dead'}) do
  local w,e=world(false),character(kind=='living' and 'npc_citizen' or 'prop_ragdoll')
  local env=w.client local m,native=env.mmdhl,env.mmdhl.native
  function e:IsPlayer() return false end
  function e:EntIndex() return 1 end
  local function noop() end
  local function yes() return true end
  local watch,parts,calls=nil,nil,0
  native.SetLife,native.LifeMood,native.LifeTemper=yes,yes,yes
  native.LifeGaze,native.LifeSettings=noop,noop
  native.LifeVersion=function() return 5 end
  native.LifeBody=function(id,name,mask) assert(id==1 and name==kind) parts=mask calls=calls+1 end
  env.timer.Exists=function() return false end
  env.timer.Create=function(name,period,reps,fn) assert(name=='MMDHL.LifeWatch') watch=fn end
  env.cvars={AddChangeCallback=noop} env.EyePos=noop
  env.net.Receive=noop
  m.Characters=function() return {[e]={instance=1,kind=kind=='living' and 'npc' or 'ragdoll'}} end
  local L={active=true,parts={},Number=function() return 1 end,Told=noop,
   A='A',B='B',WHO='MMDHLLifeWho',LOOK='look',last={Rank=noop}}
  m.life=L
  local K=setfenv(assert(loadfile(folder..'life_model.lua')),env)()
  local mind=K.New(4,1,0)
  mind.state=kind=='dead' and 'dead' or kind=='out' and 'going' or 'awake'
  local moods={} for _,name in ipairs(K.MOODS) do moods[name]=0 end
  e.data.A,e.data.B=K.Pack(mind,moods,kind,false,false)
  e.data.MMDHLLifeWho=K.PackWho(4,1,0)
  setfenv(assert(loadfile(folder..'life_client.lua')),env)()
  L.parts[1].on()
  assert(watch and calls==1)
  local normal=parts
  local p=w:build(e) w:rightClick(e) w:finish() watch() watch()
  assert(calls==2 and bit.band(parts,1+2+4+128)==0 and bit.band(parts,32+64)==96,kind..' face alone')
  p.buttons['faceposer.resume']() w:finish() watch()
  assert(calls==3 and parts==normal,kind..' live again')
 end
end

function cases.copy()
 local w,e,to=world(false),character(),character('prop_ragdoll')
 local c,s=w.client,w.server
 to.rig.morphs[3].name='coat' to.rig.morphs[4].name='lid'
 close(c.mmdhl.CaptureMorphPose(e).brow,.4,'named copy uses visible values')
 w:rightClick({class='prop_effect',AttachedEntity=e,GetClass=function(self) return self.class end})
 w:finish()
 s.tool:LeftClick({Entity=to}) s.tool:Think()
 close(to.values[4],.5,'overflow pasted by name') close(to.values[3],.72,'other overflow by name')
 local v=character() v.ordinary=true w:rightClick(v)
 assert(w.selected==v and w.right==2 and #w.packets==0 and s.user.MMDHLFaceCopy==nil,'ordinary tool')
 to.values[4]=.22 s.tool:LeftClick({Entity=to}) close(to.values[4],.22,'old overflow forgotten')
 assert(w:build(v).buttons['faceposer.resume']==nil and w.panel.built==v)
 c.mmdhl.ApplyMorphPose(to,{lid=0/0,coat=math.huge,brow='bad',foreign=1})
 for i=1,4 do assert(to.values[i]==0,'malformed preset') end
end

function cases.invalid()
 local function reject(change)
  local w,e=world(false),character()
  w:rightClick(e) w:deliver()
  local reply=w:packet()
  change(w,e,reply)
  w.server.receive(reply)
  assert(w.serverWrites==0 and not e.data.MMDHLFaceHeld and not e.MMDHLBeforeFace and not w.client.mmdhl.faceClipboard)
 end
 reject(function(w,e,p) p.bits=18 end)
 reject(function(w,e,p) p.bits=p.bits-1 end)
 reject(function(w,e,p) p.bits=p.bits+1 end)
 reject(function(w,e,p) p.fields[2][1]=65 end)
 reject(function(w,e,p) p.fields[2][1]=0 end)
 reject(function(w,e,p) p.fields[5][1]=p.fields[3][1] p.fields[4][1]=0 end)
 for _,bad in ipairs({0/0,math.huge,-math.huge,2.1,-2.1}) do reject(function(w,e,p) p.fields[6][1]=bad end) end
 for _,bad in ipairs({0,5,65535}) do reject(function(w,e,p) p.fields[5][1]=bad end) end
 reject(function(w,e,p) p.fields[1][1]=513 end)
 reject(function(w,e,p) w.access=false end)
 reject(function(w,e,p) w.server.tool.wrongOwner={} end)
 reject(function(w,e,p) w.server.gun.gone=true end)
 reject(function(w,e,p) w:time(2) end)
 reject(function(w,e,p) e.gone=true end)
 reject(function(w,e,p) e.data.MMDHLGeneration=12 end)
 reject(function(w,e,p) e.data.MMDHLRig='different' end)
 reject(function(w,e,p) e.data.MMDHLLifeWho=0 end)
 reject(function(w,e,p) w.selected=character() end)
 reject(function(w,e,p) w.server.tool:LeftClick({Entity=character()}) w.serverWrites=0 end)
 local w,e=world(false),character()
 w.access=false
 assert(not w:rightClick(e) and not w.server.tool:LeftClick({Entity=e}) and not w.selected and #w.packets==0)
end

function cases.stale()
 local w,e,other=world(true),character(),character()
 w:rightClick(e) w:deliver() local first=w:packet()
 w:rightClick(other) w.server.receive(first)
 assert(w.serverWrites==0,'superseded request')
 w:deliver() local reply=w:packet()
 w.server.receive(reply) w.server.receive(reply)
 assert(w.serverWrites==2 and #w.packets==1,'one shot')
 w:deliver() w.selected=e w:time(.01) w:time(2)
 assert(not w.client.mmdhl.faceClipboard and not e.data.MMDHLFaceHeld,'late acknowledgment')
 local p=w:build(other) p.buttons['faceposer.resume']() w:finish()
 assert(other.data.MMDHLFaceHeld and w.selected==e,'stale panel did not release another selection')
 w.selected=other w.access=false p.buttons['faceposer.resume']() w:finish()
 assert(other.data.MMDHLFaceHeld,'permission rechecked')
 w.access=true other.data.MMDHLGeneration=12
 p.buttons['faceposer.resume']() assert(#w.packets==0,'stale controls')
 w.server.hooks.MMDHLCharacterChanged(other)
 assert(not other.data.MMDHLFaceHeld and not other.MMDHLBeforeFace,'new rig is free')
 close(other.values[3],.5,'no stale write')
end

function cases.replay()
 local w,e=world(true),character()
 e.data.MMDHLLifeWho=0
 local old=w:build(e)
 assert(not old.MMDHLResume)
 w:rightClick(e)
 e.data.MMDHLLifeWho=22
 w:rightClick(e)
 local function replay()
  w.replay=true w.client.tool:RightClick({Entity=e}) w.replay=false
 end
 replay() w:deliver() replay() w:finish()
 assert(w.panel~=old and w.panel.MMDHLResume.enabled and w.touch==e,'same target regains live controls')
 -- During prediction the local carrier can still have the old unanimated values.
 e.values[2]=.19 replay() replay()
 close(w.convars.faceposer_flex0,-.2,'stale prediction cannot replay old sliders')
 w:time(1.25) w.server.tool:Think()
 close(e.values[2],.4,'server reads the snapshot after a replay')
 w.touch=nil w.panel.buttons['faceposer.resume']() w:finish()
 assert(w.touch==e and not e.data.MMDHLFaceHeld,'released')
 e.data.MMDHLGeneration=23
 local old=w.panel w:rightClick(e) w:finish()
 assert(w.panel~=old and w.panel.MMDHLGeneration==23,'new generation on same target')
end

local function actorCode(env)
 local folder=assert(path:match('^(.*[/\\])'))
 local m=env.mmdhl
 local function noop() end
 local function empty() return {} end
 env.hook.Remove=noop env.net.Receive=noop env.timer.Create=noop
 env.cvars={AddChangeCallback=noop} env.CreateConVar=empty
 env.isfunction=function(v) return type(v)=='function' end
 env.table=setmetatable({Copy=function(v) return v end},{__index=table})
 for name in ('COMBINE COMBINE_GUNSHIP COMBINE_HUNTER METROPOLICE MANHACK SCANNER STALKER PROTOSNIPER MILITARY PLAYER_ALLY PLAYER_ALLY_VITAL CITIZEN_PASSIVE CITIZEN_REBEL VORTIGAUNT HACKED_ROLLERMINE'):gmatch('%S+') do env['CLASS_'..name]=name end
 m.Decode,m.native.GetCapabilities=empty,empty
 m.GetAsset=function() return 'asset' end
 m.CaptureMaterialState,m.ApplyMaterialState,m.NoteCarrier=noop,noop,noop
 m.NewGeneration=function() return 72 end
 setfenv(assert(loadfile(folder..'actors.lua')),env)()
 if env.CLIENT then
  setfenv(assert(loadfile(folder..'instances.lua')),env)()
  m.TransferPresentation=noop
  m.SendMorphs=function(id,weights) env.rendered=weights end
 end
end
local function actor()
 local e=character()
 local function noop() end
 e.GetColor,e.GetMaterial,e.SetMaterial,e.SetColor=noop,noop,noop,noop
 e.SetNW2Int,e.SetNW2Entity=e.SetNW2String,e.SetNW2String
 function e:GetNW2Float(k,v) return self.values[tonumber(k:match('(%d+)$'))+1] or v end
 return e
end
function cases.transfer()
 for _,scale in ipairs({0,.1,.25,.35,1,1.5,-.25}) do
  local w,e=world(false),actor()
  local s,c=w.server,w.client
  actorCode(s) actorCode(c)
  e.scale=scale
  local p=w:build(e)
  w:rightClick(e) w:finish() w:time(1.25) s.tool:Think()
  assert(e.data.MMDHLFaceHeld and e.MMDHLBeforeFace)
  c.mmdhl.SyncActorMorphs(e)
  close(c.rendered[1],.12*scale,'unrelated native channel')
  close(c.rendered[2],.6,'scaled native expression')
  close(c.rendered[3],.75,'scaled overflow expression')
  close(c.rendered[4],.72*scale,'unrelated overflow channel')
  -- A guest joining after capture has only the entity's networked values.
  local view=actor()
  view.data,view.values,view.scale=e.data,e.values,e.scale
  c.hooks.MMDHLCharacterAppeared(view)
  c.mmdhl.SyncActorMorphs(view)
  close(c.rendered[4],.72*scale,'late guest sees old scale elsewhere')
  close(c.rendered[2],.6,'late guest sees new expression')
  e.values[4]=.28
  -- Stock slider edits still reach the selected face.
  w.convars.faceposer_flex0=.44 w.convars.faceposer_scale=1.5
  s.tool:Think() c.mmdhl.SyncActorMorphs(e)
  close(c.rendered[2],.72*1.5,'subsequent slider edits')
  local rag,localRag=actor(),actor()
  s.mmdhl.InheritCorpse(e,rag)
  c.hooks.CreateClientsideRagdoll(view,localRag)
  close(rag.scale,scale,'takeover restores original scale')
  close(rag.values[2],.19,'takeover restores native baseline')
  close(rag.values[3],.36,'takeover restores overflow baseline')
  close(rag.values[4],.28,'takeover keeps unrelated edits')
  close(localRag.scale,scale,'client corpse scale')
  close(localRag.values[2],.19,'client corpse native')
  close(localRag.MMDHLLocalMorphs[3],.36,'client corpse overflow')
  close(localRag.MMDHLLocalMorphs[4],.28,'client corpse unrelated edit')
  assert(not rag.data.MMDHLFaceHeld and e.data.MMDHLFaceHeld)
  close(c.mmdhl.faceClipboard.brow,.6/math.max(1,scale),'clipboard retained')
  p.buttons['faceposer.resume']() w:finish()
  c.hooks.EntityNetworkedVarChanged(e,'MMDHLFaceHeld') w:time(.01)
  close(e.scale,scale,'resume restores original scale')
  close(e.values[4],.28,'resume preserves unrelated edits')
  assert(not e.MMDHLFaceScale and not c.mmdhl.BeforeFace(e))
  c.mmdhl.SyncActorMorphs(e) close(c.rendered[2],.19*scale,'normal scaling restored')
  local plain=actor()
  s.mmdhl.InheritCorpse(e,plain)
  close(plain.values[4],.28,'normal handoff')
 end
end

function cases.limits()
 local w,e=world(false),character()
 e.shown={} e.rig.morphs={}
 for i=1,64 do
  e.rig.morphs[i]=morph(i,'m'..i,-1)
  e.values[i]=-1.01234567e-11*i e.shown[i]=i/64
 end
 w:rightClick(e) w:finish()
 local m=w.client.mmdhl
 local saved=assert(m.BeforeFace(e))
 assert(e.data.MMDHLFaceBase3,'the fixture exercises three bounded strings')
 for i=1,3 do assert(#e.data['MMDHLFaceBase'..i]<=510) end
 for i=1,64 do
  assert(math.abs(saved.values[i]-e.MMDHLBeforeFace.values[i])<1e-16,'baseline round-trip')
 end
 e.data.MMDHLFaceBase3=''
 assert(not m.BeforeFace(e),'incomplete baseline')
 e.data.MMDHLFaceBase2=''
 for _,bad in ipairs({'11 1 1 0','11 1 1 2=.4 3=.1','11 1 65 1','11 1 1 2=nan','11 1 1 2=xx','10 1 1 3=1','11 1 1 4=9'}) do
  e.data.MMDHLFaceBase1=bad
  assert(not m.BeforeFace(e),'bad baseline '..bad)
 end
 local v=world(false)
 e.data.MMDHLFaceHeld=false e.MMDHLBeforeFace=nil
 e.rig.morphs[65]=morph(65,'too_many',-1) e.values[65]=0 e.shown[65]=1
 v:rightClick(e) v:finish()
 assert(not e.data.MMDHLFaceHeld and v.serverWrites==0,'reject excess channels')
end

-- Part of the initial stock slider batch can arrive last within one frame. A subsequent
-- drag or a different selection is never permission to replay the captured pose.
function cases.lateSliders()
 for _,mode in ipairs({'raced','delayed','ordinary','drag','later','mouse','typing','another','resume','rig','reset','expired','next'}) do
  local w,e=world(true),character('prop_ragdoll')
  local c=w.client
  local listeners={}
  c.MOUSE_LEFT=107
  c.input={IsMouseDown=function(key) return mode=='mouse' and key==107 end}
  c.vgui.GetKeyboardFocus=function() if mode=='typing' then return w.panel end end
  c.cvars={
   AddChangeCallback=function(key,fn,id) assert(id=='MMDHL.LiveSlider' and not listeners[key]) listeners[key]=fn end,
   RemoveChangeCallback=function(key,id) assert(id=='MMDHL.LiveSlider') listeners[key]=nil end
  }
  c.GetConVar=function(key) return {GetFloat=function() return w.convars[key] end} end
  local writes=0
  local function set(key,value)
   local old=w.convars[key]
   w.convars[key]=value
   if listeners[key] then listeners[key](key,tostring(old),tostring(value)) end
  end
  c.RunConsoleCommand=function(key,v)
   writes=writes+1 set(key,tonumber(v))
   if mode~='ordinary' and writes==1 then
    if mode=='later' or mode=='delayed' then
     c.timer.Simple(mode=='later' and .34 or .075,function() set(key,-.62) end)
    else set(key,-.62) end
   end
  end
  local panel=w:build(e)
  w:rightClick(e) w:finish()
  if mode=='drag' then set('faceposer_flex0',.27)
  elseif mode=='another' then w.selected=character()
  elseif mode=='resume' then panel.buttons['faceposer.resume']() w:finish()
  elseif mode=='reset' then panel.buttons['faceposer.reset']()
  elseif mode=='rig' then e.data.MMDHLGeneration=12
  elseif mode=='next' then c.tool:LeftClick({Entity=character()}) end
  w:time(.11)
  local initial=w.convars.faceposer_flex0
  w:time(mode=='expired' and 1.15 or .18)
  assert(next(listeners)==nil,'no listeners left behind')
  if mode=='raced' or mode=='delayed' then
   close(w.convars.faceposer_flex0,-.2,'the slider must retain its captured value')
   w:time(1) w.server.tool:Think()
   close(e.values[2],.4,'the stock tool must retain the same expression')
   assert(writes==2,'bounded one-shot repair')
  elseif mode=='later' then
   w:time(.1)
   close(w.convars.faceposer_flex0,-.62,'later user change')
  else
   close(w.convars.faceposer_flex0,initial,mode..' is not a late write')
  end
 end
end

function cases.fallback()
 for _,how in ipairs({'old','removed','empty','invalid','zero','lifeless'}) do
  local w,e=world(false),character()
  local m=w.client.mmdhl
  if how=='old' then m.native.LifePose=nil
  elseif how=='removed' then m.native.LifePose=function() error('gone') end
  elseif how=='empty' then e.shown={}
  elseif how=='invalid' then e.shown={[2]=.22,[3]=0/0}
  elseif how=='zero' then m.GetInstance=function() return 0 end
  else e.data.MMDHLLifeWho=0 e.shown=nil end
  if how=='lifeless' or how=='old' then assert(not w:build(e).MMDHLResume) end
  assert(w:rightClick(e) and w.selected==e)
  w:finish() w:time(2) w.server.tool:Think()
  assert(w.serverWrites==0 and not e.data.MMDHLFaceHeld)
  close(e.values[2],.19,'ordinary weight')
  close(m.CaptureMorphPose(e).lid,.36,'ordinary overflow')
 end
end

assert(cases[scenario],scenario)()
print('PASS '..scenario)
