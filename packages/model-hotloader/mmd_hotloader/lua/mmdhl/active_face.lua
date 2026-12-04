-- Active ragdoll faces and gaze. The server owns reactions and eye targets. Each client
-- applies the replicated expression slots to the PMX instance that actually draws the body.
-- Copy expressive changes from the hidden NPC onto the visible body. An optional mood
-- corrects a few morphs while the underlying face is idle. EEER's lease and any direct
-- edits to the ragdoll take effect immediately. Release only values this module still owns.
-- Source eye targets on a ragdoll are relative to its eyes attachment.
local M=mmdhl.active if not M then return end
local F=M.Face or {} M.Face=F
if CLIENT then
 -- Native presentation samples Source flexes and sometimes replaces its whole PMX weight
 -- buffer. Apply just the networked reaction slots to the visible instance after that sample.
 local installed
 local function draw(layer,ent)
  local payload=ent:GetNW2String('MMDHLActiveFace','')
  local rec=layer.rendered[ent]
  local handle=mmdhl.GetInstance(ent)
  if rec and (rec.data~=payload or rec.handle~=handle) then
   ent.MMDHLClientMorphs={} layer.rendered[ent]=nil rec=nil
  end
  layer.base(ent)
  if payload=='' or #payload>384 or handle<1 then return end
  if not rec then
   local slots={} local n=#mmdhl.GetMorphs(ent)
   for raw,weight in payload:gmatch('(%d+)=(%d+)') do
    local index,value=tonumber(raw),tonumber(weight)
    if index<n and value<=255 then slots[index]=value/255 end
   end
   rec={data=payload,handle=handle,slots=slots,base=false} layer.rendered[ent]=rec
  end
  local base=ent.MMDHLClientMorphs
  if base~=rec.base then
   for index,value in pairs(rec.slots) do mmdhl.native.SetMorph(handle,index,math.max(value,base and base[index+1] or 0)) end
   rec.base=base
  end
 end
 function F.SetActive(on)
  if on and not installed and mmdhl.SyncActorMorphs then
   local layer={base=mmdhl.SyncActorMorphs,rendered=setmetatable({},{__mode='k'})}
   layer.draw=function(ent) if installed==layer then return draw(layer,ent) end return layer.base(ent) end
   installed=layer mmdhl.SyncActorMorphs=layer.draw
  elseif not on and installed then
   local layer=installed installed=nil
   if mmdhl.SyncActorMorphs==layer.draw then mmdhl.SyncActorMorphs=layer.base end
   for ent in pairs(layer.rendered) do
    if IsValid(ent) then ent.MMDHLClientMorphs={} if mmdhl.GetInstance(ent)>0 then layer.base(ent) end end
    layer.rendered[ent]=nil
   end
  end
 end
 return F
end

-- The model's morph for each key of M.FACE_MORPHS (0-based, as mmdhl.SetMorphWeight takes it), by the rig (a model
-- imported again has a rig of its own); false for one with none of them.
local keysByRig=setmetatable({},{__mode='k'})
local function keysOf(rag)
 local rig=mmdhl.GetRig and mmdhl.GetRig(rag)
 if not istable(rig) then return nil end
 local k=keysByRig[rig]
 if k~=nil then return k or nil end
 local byName={}
 local fields={'name','original','mmd','displayName'}
 for i,m in ipairs(mmdhl.GetMorphs(rag)) do
  for _,f in ipairs(fields) do
   local n=m[f]
   if isstring(n) and byName[n:lower()]==nil then byName[n:lower()]=i-1 end
  end
 end
 k={}
 local any=false
 for key,names in pairs(M.FACE_MORPHS) do
  for _,n in ipairs(names) do
   local i=byName[n:lower()]
   if i then k[key]=i any=true break end
  end
 end
 keysByRig[rig]=any and k or false
 return any and k or nil
end
F.KeysOf=keysOf

local targets={}
local function publish(st,slots)
 local keys={}
 for i,v in pairs(slots or {}) do if v>=1/255 then keys[#keys+1]=i end end
 table.sort(keys)
 local text={}
 for _,i in ipairs(keys) do text[#text+1]=i..'='..math.floor(math.min(1,slots[i])*255+.5) end
 local payload=table.concat(text,',')
 if payload~=(st.facePublished or '') then
  st.ent:SetNW2String('MMDHLActiveFace',payload) st.facePublished=payload
 end
end
function F.Hit(st,now,amount)
 if amount<=0 then return end
 st.faceHitAt=now st.faceHitAmount=amount st.faceNext=0 st.faceHitReport=true
end
function F.Impact(st,now)
 local age=now-(st.faceHitAt or -math.huge)
 if age>=1.1 then return 0 end
 return math.Clamp(.73+(st.faceHitAmount or 0)/80,0,1)*math.Clamp((1.1-age)/.8,0,1)
end
local function different(a,b) return math.abs(a-b)>M.FACE_CHANGE or (a==0 and b~=0) end

-- Restore only a correction we still own. A face poser or EEER may have written this morph since.
local function restore(rag,i,r)
 if r.last~=nil and math.abs((mmdhl.GetMorphWeight(rag,i) or 0)-r.last)<.001 then
  mmdhl.SetMorphWeight(rag,i,r.base)
 end
end
function F.Release(st)
 if IsValid(st.ent) then
  for i,r in pairs(st.faceOwn or {}) do restore(st.ent,i,r) end
  publish(st) F.ReleaseEyes(st)
 end
 st.faceOwn=nil st.faceYield=nil
end
local channels={worry='brow',angry='brow',open='mouth',tight='mouth',sad='eye',surprised='eye',blink='eye'}
local function channel(m)
 local n=(m.name or ''):lower()
 if n:find('^brow') then return 'brow' end
 if n:find('^mouth') or n:find('^jaw') then return 'mouth' end
 if n:find('^eye') or n=='blink' then return 'eye' end
 if n:find('^emote_') then return 'all' end
end
function F.Tick(st,now,mood,p,fade)
 local rag,npc=st.ent,st.npc
 if not IsValid(rag) or now<(st.faceNext or 0) then return end
 local dt=math.min(now-(st.faceAt or now),.25)
 st.faceAt,st.faceNext=now,now+M.FACE_EVERY
 local morphs=mmdhl.GetMorphs(rag)
 local live=IsValid(npc) and #mmdhl.GetMorphs(npc)==#morphs
 local own=st.faceOwn or {} st.faceOwn=own
 local source=st.faceSource or {} st.faceSource=source
 local yielded=st.faceYield or {} st.faceYield=yielded
 local priority=M.Setting('face_eeer',1)~=0 and M.EEER.Present()
 local bodyBusy=priority and M.EEER.FaceBusy(rag)
 local npcBusy=priority and M.EEER.FaceBusy(npc)
 local occupied={}
 local npcFlex,ragFlex=M.EEER.Written(npc),M.EEER.Written(rag)
 local keys=keysOf(rag) or {}
 local used=st.faceKeys
 if not used then used={} for key,i in pairs(keys) do used[i]=channels[key] end st.faceKeys=used end
 local visible=st.faceVisible or {} st.faceVisible=visible
 for i in pairs(visible) do visible[i]=nil end
 -- Mirror changes on the waiting NPC, including the release of its last expression. A ragdoll
 -- without an NPC keeps its actual weights as its baseline, including edits made during a reaction.
 for index,m in ipairs(morphs) do
  local i=index-1
  local known=used[i] or channel(m)
  local npcWrite=npcFlex and npcFlex[m.native]
  local ragWrite=ragFlex and ragFlex[m.native]
  local mirror=known or npcWrite or ragWrite or source[i]~=nil
  local managed=(npcWrite and (npcBusy or now-npcWrite<.5)) or (ragWrite and (bodyBusy or now-ragWrite<.5))
  local group=known or (managed and 'all')
  local expressive=group and not (m.name or ''):find('look_',1,true)
  local r=own[i]
  local external
  if r or (priority and expressive) then
   external=mmdhl.GetMorphWeight(rag,i) or 0
   if r and r.last~=nil and math.abs(external-r.last)>.008 then
    own[i]=nil yielded[i]=external r=nil
   end
  end
  if live and mirror and not (bodyBusy and ragWrite and math.abs(external or 0)>.04) then
   local v=mmdhl.GetMorphWeight(npc,i) or 0
   local previous=source[i]
   if previous==nil or different(v,previous) then
    source[i]=v
    if r then r.base=v
    elseif not yielded[i] and different(v,external or mmdhl.GetMorphWeight(rag,i) or 0) then
     mmdhl.SetMorphWeight(rag,i,v) external=v
    end
   end
   if priority and expressive and v>.04 then
    occupied[group]=true
    if group=='mouth' or group=='brow' or group=='all' then visible[i]=v end
   end
  end
  local base=r and r.base or external or 0
  if priority and expressive and base>.04 then occupied[group]=true end
  if yielded[i]~=nil and (not mood or math.abs(mmdhl.GetMorphWeight(rag,i) or 0)<.001) then yielded[i]=nil end
 end
 st.faceSeed=st.faceSeed or math.Rand(0,1)
 local strength=(fade or 0)*M.Setting('face_strength',100)/100
 if mood then strength=strength*M.Setting('face_'..mood,100)/100 end
 M.FaceTargets(mood,p,now,st.faceSeed,targets,F.Impact(st,now))
 local wanted=st.faceWanted or {} st.faceWanted=wanted
 for i in pairs(wanted) do wanted[i]=nil end
 if not occupied.all and strength>0 then
  for key,value in pairs(targets) do
   local i=keys[key]
   if not i then
    if key=='open' then i=keys.tight elseif key=='tight' then i=keys.open
    elseif key=='worry' then i=keys.angry elseif key=='angry' then i=keys.worry end
   end
   if i and not occupied[channels[key]] and yielded[i]==nil then wanted[i]=math.max(wanted[i] or 0,value*strength) end
  end
 end
 for i,r in pairs(own) do if not wanted[i] then restore(rag,i,r) own[i]=nil end end
 local ease=st.faceHitReport and 1 or (dt>0 and 1-math.exp(-M.FACE_EASE*dt) or 1)
 for i,to in pairs(wanted) do
  local r=own[i]
  if not r then r={base=live and source[i] or mmdhl.GetMorphWeight(rag,i) or 0,weight=0} own[i]=r end
  r.weight=r.weight+(to-r.weight)*ease
  local value=math.max(r.base,r.weight)
  if different(value,r.last or r.base) then
   mmdhl.SetMorphWeight(rag,i,value)
   r.last=mmdhl.GetMorphWeight(rag,i) or value
  end
  visible[i]=value
 end
 publish(st,visible)
 if st.faceHitReport then
  M.server.say(st,'hit face: %s; visible PMX weights %s',tostring(mood),st.facePublished or '')
  st.faceHitReport=nil
 end
end

-- Position offsets are in the eye parent's axes. Derive "back" from this carrier's eyes
-- attachment, so a turned or mirrored PMX head moves the pupils into the face.
local function eyeBones(st,rag)
 if st.eyeBones then return st.eyeBones end
 local rig=mmdhl.GetRig(rag)
 if not (rig and rig.bones and rig.eyesAttachment and rag.GetManipulateBonePosition) then return end
 local eyes={}
 local head=rig.bones[7]
 if not (head and head.rotation and rig.eyesAttachment.rotation) then return end
 local h=head.rotation
 local x,y,z,w=M.QMul(h[1],h[2],h[3],h[4],unpack(rig.eyesAttachment.rotation))
 local fx,fy,fz=M.QRot(x,y,z,w,-1,0,0)
 for _,b in ipairs(rig.bones) do
  if b.name=='Eye_L' or b.name=='Eye_R' then
   local index=rag:LookupBone(b.name)
   local parent=rig.bones[b.parent+1]
   if index and parent then local q=parent.rotation
    eyes[#eyes+1]={index=index,back=Vector(M.QRot(-q[1],-q[2],-q[3],q[4],fx,fy,fz)),
     base=Vector(rag:GetManipulateBonePosition(index)),angle=rag:GetManipulateBoneAngles(index)}
   end
  end
 end
 st.eyeBones=eyes
 return eyes
end
local function sameAngle(a,b)
 return math.abs(math.AngleDifference(a.p,b.p))<.05 and math.abs(math.AngleDifference(a.y,b.y))<.05 and math.abs(math.AngleDifference(a.r,b.r))<.05
end
local function restoreEyeBones(st)
 local rag=st.ent
 local bones=st.eyeBones or {}
 -- Releasing one position can reset both eyes in the adapter. Snapshot both rotations
 -- first, including any new eye-poser rotation that we must preserve.
 for _,b in ipairs(bones) do
  local current=rag:GetManipulateBoneAngles(b.index)
  b.restoreAngle=b.turn and sameAngle(current,b.turn) and b.angle or current
 end
 for _,b in ipairs(bones) do
  if b.last and rag:GetManipulateBonePosition(b.index):DistToSqr(b.last)<.000001 then rag:ManipulateBonePosition(b.index,b.base) end
 end
 for _,b in ipairs(bones) do
  if not sameAngle(rag:GetManipulateBoneAngles(b.index),b.restoreAngle) then rag:ManipulateBoneAngles(b.index,b.restoreAngle) end
 end
 st.eyeBones=nil
end
function F.ReleaseEyes(st)
 local rag=st.ent
 if IsValid(rag) then
  restoreEyeBones(st)
  if st.eyesAt and (not rag.MMDEyeTarget or rag.MMDEyeTarget:DistToSqr(st.eyesAt)<.01) then
   rag:SetEyeTarget(st.eyesFrom or vector_origin)
  end
 end
 st.eyesAt=nil st.eyesFrom=nil st.eyeYaw=nil st.eyeUp=nil st.eyeTime=nil st.eyePlayer=nil st.eyeYield=nil st.externalGaze=nil st.externalSeen=nil st.externalSwitch=nil
end
local function writeEyes(st,rag,aim,retreat)
 local bones=eyeBones(st,rag)
 if not st.eyesAt then st.eyesFrom=rag.MMDEyeTarget and Vector(rag.MMDEyeTarget) or vector_origin end
 rag:SetEyeTarget(aim) st.eyesAt=aim
 if not bones or not rag.MMDHLManagedEyes then return end
 local moved=false
 for _,b in ipairs(bones) do
  -- The Hotloader's adapter just aimed both eyes. Its position setter releases these angles.
  b.current=rag.MMDHLManagedEyes[b.index] and rag:GetManipulateBoneAngles(b.index) or nil
 end
 for _,b in ipairs(bones) do
  if b.current then
   local pos=b.base+b.back*retreat
   if pos:DistToSqr(rag:GetManipulateBonePosition(b.index))>.0000001 then
    rag:ManipulateBonePosition(b.index,pos) b.last=pos moved=true
   end
  end
 end
 for _,b in ipairs(bones) do
  if b.current then
   if moved then rag:ManipulateBoneAngles(b.index,b.current) end
   b.turn=b.current
  end
 end
 st.eyeWriteTick=engine.TickCount and engine.TickCount() or nil
end
function F.Eyes(st,now,at)
 local rag=st.ent
 if not IsValid(rag) or now<(st.eyesNext or 0) then return end
 st.eyesNext=now+M.EYES_EVERY
 local current=rag.MMDEyeTarget
 if st.eyesAt and ((current and current:DistToSqr(st.eyesAt)>.01) or
  (rag.MMDHLExternalEyeTick and st.eyeWriteTick and rag.MMDHLExternalEyeTick>st.eyeWriteTick)) then
  restoreEyeBones(st)
  st.eyesAt=nil st.eyesFrom=nil st.eyeYield=true
 end
 if st.eyeYield and ((current and not current:IsZero()) or rag.MMDHLEyeDriver=='bones') then return end
 st.eyeYield=nil
 if not at and not st.eyesAt then return end
 local id=rag:LookupAttachment('eyes')
 local att=id and id>0 and rag:GetAttachment(id)
 if not att then F.ReleaseEyes(st) return end
 local yaw,up=0,0
 if at then
  local v=WorldToLocal(at,angle_zero,att.Pos,att.Ang)
  yaw,up=M.EyeAngles(v.x,v.y,v.z,M.Setting('eye_horizontal',.6),M.Setting('eye_vertical',.6))
 end
 local dt=math.Clamp(now-(st.eyeTime or now-M.EYES_EVERY),0,.1)
 st.eyeTime=now
 yaw,up=M.MoveGaze(st.eyeYaw or 0,st.eyeUp or 0,yaw,up,M.Setting('eye_speed',55)*dt)
 st.eyeYaw,st.eyeUp=yaw,up
 if not at and yaw==0 and up==0 then F.ReleaseEyes(st) return end
 local y,u=math.rad(yaw),math.rad(up)
 local aim=Vector(128,128*math.tan(y),128*math.tan(u)/math.cos(y))
 local retreat=math.min(math.abs(yaw)/20+math.abs(up)/15,1)*M.Setting('eye_moveback',.06)
 if st.eyesAt and st.eyesAt:DistToSqr(aim)<.0001 and st.eyeRetreat==retreat then return end
 st.eyeRetreat=retreat
 writeEyes(st,rag,aim,retreat)
end

-- EEER reports a point for its NPC rather than a target entity. Track a moving point,
-- but hold the last accepted direction through alternating distant targets or a brief loss.
function F.ExternalTarget(st,now,at,origin)
 local last=st.externalGaze
 if not at then
  if last and now-(st.externalSeen or 0)<.3 then return last end
  st.externalGaze=nil return
 end
 local changed=false
 if last then
  local from,to=last-origin,at-origin
  local product=from:Length()*to:Length()
  changed=product>1 and from:Dot(to)<.82*product
  if changed and now<(st.externalSwitch or 0) then return last end
 end
 if not last or changed then st.externalSwitch=now+M.Setting('eye_hold',1.5) end
 st.externalGaze=Vector(at) st.externalSeen=now
 return at
end

-- Keep a visible player through small distance ties and head motion. A substantially closer
-- player may take over after the hold time. Brief losses of the cone do not reset the eyes.
function F.Someone(st,range,now)
 local rag=st.ent
 local id=IsValid(rag) and rag:LookupAttachment('eyes')
 local att=id and id>0 and rag:GetAttachment(id)
 if not att then return nil end
 local fwd=att.Ang:Forward()
 local current=st.eyePlayer
 local best,bestD,keep,keepD
 for _,ply in ipairs(player.GetAll()) do
  if ply:Alive() then
   local pos=ply:EyePos() local d=pos-att.Pos local l=d:Length()
   if l>1 and l<=range then
    local facing=fwd:Dot(d/l)
    if ply==current then
     if facing>=M.EYE_COS-.2 then st.eyeSeen=now end
     if now-(st.eyeSeen or -math.huge)<.35 then keep,keepD=ply,l end
    end
    if facing>=M.EYE_COS and (not bestD or l<bestD) then best,bestD=ply,l end
   end
  end
 end
 if keep and (not best or best==keep or now<(st.eyeSwitch or 0) or bestD>keepD*.75) then best=keep end
 if best~=current then st.eyePlayer=best st.eyeSeen=now st.eyeSwitch=now+M.Setting('eye_hold',1.5) end
 return best and best:EyePos() or nil
end
