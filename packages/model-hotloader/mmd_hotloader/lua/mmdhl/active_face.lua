-- Active ragdoll faces and gaze. The server owns reactions and eye targets. Each client
-- applies the replicated expression slots to the PMX instance that actually draws the body.
-- Copy expressive changes from the hidden NPC onto the visible body. An optional mood
-- corrects a few morphs while the underlying face is idle. EEER's lease and any direct
-- edits to the ragdoll take effect immediately. Release only values this module still owns.
-- Source eye targets on a ragdoll are relative to its eyes attachment.
local M=mmdhl.active if not M then return end
local F=M.Face or {} M.Face=F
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
   if isstring(n) then
    n=n:lower()
    if byName[n]==nil then byName[n]=i-1 end
    -- Some imported rigs retain the game's numbered prefix and Blender's numeric suffix.
    local bare=n:gsub('%.%d+$','')
     local corner=bare:match('_morph%d+_(m_ennui_[lr])$') or bare:match('_morph%d+_(m_smile_[lr])$')
    if corner and byName[corner]==nil then byName[corner]=i-1 end
   end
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
 -- Some MMD ports name the two halves as numbered smirks: the first raises
 -- the right lip corner, the second the left. Other ports rename only the left.
 if not k.smile then
  local right=byName['にやり'] or byName.mouth_smug
  local left=byName['にやり２'] or byName.mouth_smug_2
  if (right or k.smileR) and (left or k.smileL) then
   k.smileR=k.smileR or right k.smileL=k.smileL or left
  elseif not k.smileR and not k.smileL then k.smile=right or left end
 end
 if not k.frown and not (k.frownL and k.frownR) then
  local down=byName.mouth_down
  local m=down and mmdhl.GetMorphs(rag)[down+1]
  -- Some converters use the same English label for a vertical translation of the whole mouth.
  if m and (not m.original or m.original=='' or m.original:lower()=='mouth_down') then k.frown=down any=true end
 end
 keysByRig[rig]=any and k or false
 return any and k or nil
end
F.KeysOf=keysOf

local channels={worry='brow',angry='brow',raised='brow',open='mouth',tight='mouth',round='mouth',grit='mouth',winceMouth='mouth',shoutOpen='mouth',
 sad='eye',surprised='eye',blink='eye',squeeze='eye',frown='corner',frownL='corner',frownR='corner',sadMouth='mouth',smile='corner',smileL='corner',smileR='corner'}
-- Lower both corners once. Paired controls also allow a small sideways grimace under
-- strain; a full closed sad mouth is a fallback on rigs without independent corners.
local function corners(keys,targets,bias)
 if targets.smile and not keys.smile then
  if keys.smileL then targets.smileL=targets.smile end
  if keys.smileR then targets.smileR=targets.smile end
  targets.smile=nil
 end
 local weight=targets.frown
 if not weight then return end
 if keys.frown and (bias==0 or not (keys.frownL and keys.frownR)) then return end
 targets.frown=nil
 if keys.frownL and keys.frownR then
  targets.frownL=weight*(1-math.max(-bias,0))
  targets.frownR=weight*(1-math.max(bias,0))
 elseif keys.sadMouth then
  local open=math.max(targets.open or 0,targets.round or 0,targets.shoutOpen or 0)
  targets.sadMouth=weight*(1-math.min(open,1))
 elseif keys.frownL then targets.frownL=weight
 elseif keys.frownR then targets.frownR=weight end
end
local function slot(keys,key)
 if keys[key] then return keys[key] end
 local region=channels[key]
 if region=='brow' then return keys.worry or keys.angry end
 if region=='mouth' then return keys.open or keys.tight end
end
local function channel(m)
 local n=(m.name or ''):lower()
 local original=m.original or ''
 if (isstring(original) and original:find('口角',1,true)) or n:find('mouth_corner',1,true)
  or n=='mouth_up_left' or n=='mouth_up_right' or n=='mouth_down_left' or n=='mouth_down_right' then return 'corner' end
 if n:find('^brow') then return 'brow' end
 if n:find('^mouth') or n:find('^jaw') then return 'mouth' end
 if n:find('^eye') or n=='blink' then return 'eye' end
 if n:find('^emote_') then return 'all' end
end
local regions={brow=1,mouth=2,corner=2,eye=4,all=7}
local regionsByRig=setmetatable({},{__mode='k'})
local function faceRegions(ent)
 local rig=mmdhl.GetRig(ent)
 if not rig then return {} end
 local groups=regionsByRig[rig]
 if groups then return groups end
 groups={}
 for i,m in ipairs(mmdhl.GetMorphs(ent)) do
  local n=(m.name or ''):lower()
  local group=channel(m)
  -- Lip/brow/lid expressions can take over briefly. The gaze and cosmetic controls
  -- are independent, even on a character that exposes them all as Source flexes.
  if group=='eye' then
   local lids=n:find('blink',1,true) or n:find('lid',1,true) or n:find('wink',1,true)
    or n:find('surpris',1,true) or n:find('sad',1,true) or n:find('droop',1,true)
    or n:find('stare',1,true) or n:find('smile',1,true) or n:find('anger',1,true) or n:find('sharp',1,true)
   if not lids then group=nil end
  end
  if group then groups[i-1]=regions[group] end
 end
 for key,index in pairs(keysOf(ent) or {}) do groups[index]=regions[channels[key]] end
 regionsByRig[rig]=groups
 return groups
end
-- Flat PMX irises can pass behind the sclera when a bone rotates. Complete authored
-- direction sets carry the artist's depth correction for each eye. Other rigs use the bone adapter.
local gazeByRig=setmetatable({},{__mode='k'})
local function gazeKeys(ent)
 local rig=mmdhl.GetRig(ent) if not rig then return end
 local found=gazeByRig[rig] if found~=nil then return found or nil end
 found={}
 for i,m in ipairs(mmdhl.GetMorphs(ent)) do
  local name=(m.name or ''):lower()
  local original=(m.original or ''):lower()
  local axis=name:match('^eyes_look_(%a+)$') or original
  if axis=='left' or axis=='right' or axis=='up' or axis=='down' then found[axis]=found[axis] or i-1 end
 end
 if not (found.left and found.right and found.up and found.down) then found=false end
 gazeByRig[rig]=found
 return found or nil
end
F.GazeKeys=gazeKeys
if CLIENT then
 -- Native presentation samples Source flexes and sometimes replaces its whole PMX weight
 -- buffer. Apply just the networked reaction slots to the visible instance after that sample.
 local installed
 local function unpackWeights(text,count)
  local slots={}
  for raw,weight in text:gmatch('(%d+)=(%d+)') do
   local i,v=tonumber(raw),tonumber(weight)
   if i<count and v<=255 then slots[i]=v/255 end
  end
  return slots
 end
 local function draw(layer,ent)
  local data=ent:GetNW2String('MMDHLActiveFace','')
  local gaze=ent:GetNW2Int('MMDHLActiveGaze',0)
  local rec=layer.rendered[ent]
  if data=='' and gaze==0 and not rec then return layer.base(ent) end
  local handle=mmdhl.GetInstance(ent) local rig=mmdhl.GetRig(ent)
  if rec and (rec.handle~=handle or rec.rig~=rig) then
   ent.MMDHLClientMorphs={} layer.rendered[ent]=nil rec=nil
  end
  layer.base(ent)
  if handle<1 then return end
  local base=ent.MMDHLClientMorphs or {}
  if rec and rec.data==data and rec.gaze==gaze and rec.base==base then return end
  if not rec then rec={handle=handle,rig=rig,applied={}} layer.rendered[ent]=rec end
  if rec.data~=data then
   local body,mask,blend,cue
   local weights,sore=data:match('^(.-)~(%d+)$')
   weights=weights or data
   rec.sore=math.min(255,tonumber(sore) or 0)/255
   if #weights<=384 then body,mask,blend,cue=weights:match('^(.-)|([1-7]):(%d+)|(.*)$') end
   local count=#mmdhl.GetMorphs(ent)
   rec.floor=unpackWeights(body or (#weights<=384 and weights or ''),count)
   rec.cue=unpackWeights(cue or '',count) rec.mask=tonumber(mask) or 0
   rec.blend=math.min(255,tonumber(blend) or 0)/255 rec.data=data
  end
  local shown={}
  for i,v in pairs(rec.floor) do shown[i]=math.max(base[i+1] or 0,v) end
  if rec.sore>0 then
   -- Soften an opposing smile by its current value; speech and blinks keep playing.
   local keys=keysOf(ent) or {}
   for _,key in ipairs({'smile','smileL','smileR'}) do
    local i=keys[key]
    if i and (shown[i] or base[i+1] or 0)>0 then shown[i]=(shown[i] or base[i+1])*(1-rec.sore) end
   end
  end
  if rec.blend>0 then
   local groups=faceRegions(ent)
   for i in pairs(rec.floor) do
    -- A named facial flex explicitly written by EEER can be custom to a single rig.
    if not groups[i] then shown[i]=shown[i]*(1-rec.blend) end
   end
   for i,region in pairs(groups) do
    if bit.band(region,rec.mask)~=0 then
     local underneath=shown[i] or base[i+1] or 0
     local target=rec.cue[i] or 0
     if underneath~=0 or target~=0 then shown[i]=underneath+(target-underneath)*rec.blend end
    end
   end
  end
  if gaze>0 and gaze<=255*255 then
   local keys=gazeKeys(ent)
   if keys then
    local y=((gaze-1)%255-127)/127 local u=(math.floor((gaze-1)/255)-127)/127
    shown[keys.left],shown[keys.right]=math.max(y,0),math.max(-y,0)
    shown[keys.up],shown[keys.down]=math.max(u,0),math.max(-u,0)
   end
  end
  -- Write the final presentation values only. EEER and the face poser keep updating
  -- the underlying expression, which is sampled again on every change and restored on release.
  for i in pairs(rec.applied) do
   if shown[i]==nil then mmdhl.native.SetMorph(handle,i,base[i+1] or 0) end
  end
  for i,v in pairs(shown) do
   if rec.base~=base or rec.applied[i]~=v then mmdhl.native.SetMorph(handle,i,v) end
  end
  rec.applied=shown rec.base=base rec.gaze=gaze
  if data=='' and gaze==0 then layer.rendered[ent]=nil end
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

local targets={}
local function packWeights(slots)
 local keys={}
 for i,v in pairs(slots or {}) do if v>=1/255 then keys[#keys+1]=i end end
 -- Keep the snapshot within one NW2 string even on rigs with many simultaneously active flexes.
 if #keys>24 then
  table.sort(keys,function(a,b) if slots[a]==slots[b] then return a<b end return slots[a]>slots[b] end)
  for i=#keys,25,-1 do keys[i]=nil end
 end
 table.sort(keys)
 local text={}
 for _,i in ipairs(keys) do text[#text+1]=i..'='..math.floor(math.min(1,slots[i])*255+.5) end
 return table.concat(text,',')
end
local function publish(st,slots,mask,alpha,hit,soreness)
 local payload=packWeights(slots)
 local blend=math.floor(math.Clamp(alpha or 0,0,1)*255+.5)
 if mask and mask~=0 and blend>0 then payload=payload..'|'..mask..':'..blend..'|'..packWeights(hit) end
 if soreness and soreness>=1/255 then payload=payload..'~'..math.floor(math.Clamp(soreness,0,1)*255+.5) end
 if payload~=(st.facePublished or '') then
  st.ent:SetNW2String('MMDHLActiveFace',payload) st.facePublished=payload
 end
end
function F.Hit(st,now,amount,kind)
 if amount<=0 or st.dead or st.kind=='corpse' then return end
 local owner=st.char or st
 local who=IsValid(st.npc) and st.npc or st.ent
 local health=st.full or (IsValid(who) and who:GetMaxHealth()) or 0
 local severity=math.Clamp(amount/(.4*(health>0 and health or 100)),0,1)
 local forced=M.Setting('face_hit_style',0)
 local cue=st.faceCue
 owner.soreness=M.RememberPain(owner.soreness,now,severity,kind,M.Setting('pain_time',14))
 st.faceHitAt=now st.faceHitAmount=amount st.faceNext=0
 -- A volley accents one performance. A later blow gets a fresh choice after the crest.
 if cue and cue.forced==forced and now-cue.last<=.24 and now-cue.at<.42*cue.pace then
  cue.last=now cue.severity=math.min(1,math.max(cue.severity,severity)+.1)
  return
 end
 local style=M.ChooseHitFace(severity,kind,owner.lastHitFace,math.Rand(0,1),forced,owner.timid)
 owner.lastHitFace=style
 st.faceCue={style=style,at=now,last=now,severity=severity,pace=math.Rand(.89,1.11)*(.9+.22*severity),forced=forced}
 owner.lastCue=st.faceCue
 st.faceHitReport=true
end
function F.Impact(st,now) return M.HitFaceEnvelope(st.faceCue,now) end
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
 st.faceOwn=nil st.faceYield=nil st.faceCue=nil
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
 local enabled=M.Setting('face',1)~=0
 local alpha=enabled and mood~='dying' and F.Impact(st,now) or 0
 local occupied={}
 local npcFlex,ragFlex=M.EEER.Written(npc),M.EEER.Written(rag)
 local keys=keysOf(rag) or {}
 local used=st.faceKeys
 if not used then
  used={} for key,i in pairs(keys) do used[i]=channels[key] end
  for _,key in ipairs({'frown','frownL','frownR','smile','smileL','smileR'}) do if keys[key] then used[keys[key]]='corner' end end
  st.faceKeys=used
 end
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
    if group=='mouth' or group=='corner' or group=='brow' or group=='all' then visible[i]=v end
   end
  end
  local base=r and r.base or external or 0
  if priority and expressive and base>.04 then
   occupied[group]=true
   if group=='all' and managed then visible[i]=math.max(visible[i] or 0,base) end
  end
  if yielded[i]~=nil and ((not mood and alpha==0) or math.abs(mmdhl.GetMorphWeight(rag,i) or 0)<.001) then yielded[i]=nil end
 end
 local owner=st.char or st
 owner.faceSeed=owner.faceSeed or math.Rand(0,1)
 st.faceSeed=owner.faceSeed
 local overall=enabled and (fade or 0)*M.Setting('face_strength',100)/100 or 0
 local soreness=M.Soreness(owner.soreness,now)
 if owner.soreness and soreness==0 then owner.soreness=nil end
 if soreness>0 and (not mood or mood=='pain') then mood,p='pain',math.max(p or 0,soreness) end
 local background=mood and M.Setting('face_'..mood,100)/100 or 0
 M.FaceTargets(mood,p,now,st.faceSeed,targets,nil,st.fatigue)
 if st.idleFace and M.Setting('idle',1)~=0 and (not mood or (mood=='pain' and (p or 0)<.35 and alpha==0)) then
  local idle=st.idleTargets or {} st.idleTargets=idle
  for k in pairs(idle) do idle[k]=nil end
  M.IdleFace(now,st.faceSeed,st.noticedAt,idle)
  -- Blink through recovery. A conversational smile returns only after the pain recedes.
  local quiet=1-math.min(1,(p or 0)*2.5)
  for k,v in pairs(idle) do
   local share=k=='blink' and (1-.55*alpha) or quiet
   targets[k]=math.max(targets[k] or 0,v*share)
  end
  if not mood then background=1 end
 end
 local lean=mood=='strain' and (2*st.faceSeed-1)*.35*(1-(st.fatigue or 0)) or 0
 corners(keys,targets,lean)
 local hit=st.hitTargets or {} st.hitTargets=hit
 for key in pairs(hit) do hit[key]=nil end
 local pain=M.Setting('face_pain',100)/100
 if alpha>0 and pain>0 then
  M.HitFaceTargets(st.faceCue,now,hit)
  corners(keys,hit,st.faceCue.style==2 and (2*st.faceSeed-1)*.22 or 0)
 else alpha=0 end
 local wanted=st.faceWanted or {} st.faceWanted=wanted
 for i in pairs(wanted) do wanted[i]=nil end
 if not occupied.all and overall>0 then
  for key,v in pairs(targets) do
   local i=slot(keys,key) local region=channels[key]
   if i and not occupied[region] and yielded[i]==nil then
    local base=v*background*overall
    if base>0 then wanted[i]=math.max(wanted[i] or 0,base) end
   end
  end
 end
 for i,r in pairs(own) do
  if not wanted[i] then
   local region=used[i]
   if overall>0 and background>0 and not occupied.all and not occupied[region] and not yielded[i] and r.weight>r.base+.012 then
    wanted[i]=0
   else restore(rag,i,r) own[i]=nil end
  end
 end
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
 local cueSlots,mask={},0
 if overall>0 and alpha>0 then
  for key,v in pairs(hit) do
   local i=slot(keys,key)
   if i and v>0 then cueSlots[i]=math.max(cueSlots[i] or 0,v) mask=bit.bor(mask,regions[channels[key]]) end
  end
 end
 -- A bullet leaves an ache beneath EEER even when it leases the whole face. Add a
 -- floor only to the worried brow and the downturn. Keep the live jaw, voice and lids.
 local residual=mood~='dying' and soreness*overall*pain or 0
 if residual>=1/255 then
  local recovery=st.recoveryTargets or {} st.recoveryTargets=recovery
  for k in pairs(recovery) do recovery[k]=nil end
  recovery.worry=.72*residual recovery.frown=math.min(.9,1.22*residual)
  corners(keys,recovery,0)
  for key,weight in pairs(recovery) do
   local i=keys[key]
   if i and yielded[i]==nil and (key~='sadMouth' or not occupied.mouth) then
    visible[i]=math.max(visible[i] or 0,weight)
   end
  end
 end
 publish(st,visible,mask,alpha*overall*pain,cueSlots,math.min(.85,residual*1.55))
 if st.faceHitReport then
  M.server.say(st,'hit face %s, PMX weights %s',st.faceCue and M.HIT_FACES[st.faceCue.style].name or tostring(mood),st.facePublished or '')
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
    local old=Vector(rag:GetManipulateBonePosition(index))
    local previous=st.eeerOffset and old:DistToSqr(st.eeerOffset)<.000001
    eyes[#eyes+1]={index=index,back=Vector(M.QRot(-q[1],-q[2],-q[3],q[4],fx,fy,fz)),
     base=old,neutral=previous and vector_origin or old,angle=rag:GetManipulateBoneAngles(index)}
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
local function releaseGaze(st)
 if st.gazeCode and IsValid(st.ent) then st.ent:SetNW2Int('MMDHLActiveGaze',0) end
 st.gazeCode=nil st.previousTarget=nil
end
function F.ReleaseEyes(st)
 releaseGaze(st)
 local rag=st.ent
 if IsValid(rag) then
  restoreEyeBones(st)
  if st.eyeSent and (not rag.MMDEyeTarget or rag.MMDEyeTarget:DistToSqr(st.eyeSent)<.01) then
   rag:SetEyeTarget(st.eyesFrom or vector_origin)
  end
 end
 st.eyesAt=nil st.eyeSent=nil st.eyesFrom=nil st.eyeYaw=nil st.eyeUp=nil st.eyeTime=nil st.eyePlayer=nil st.eyeYield=nil st.externalGaze=nil st.externalSeen=nil st.externalSwitch=nil
end
local function writeEyes(st,rag,aim,target,retreat)
 local bones=eyeBones(st,rag)
 if not st.eyesAt then st.eyesFrom=rag.MMDEyeTarget and Vector(rag.MMDEyeTarget) or vector_origin end
 rag:SetEyeTarget(target) st.eyesAt=aim st.eyeSent=target
 if not bones or not rag.MMDHLManagedEyes then
  if bones and #bones>0 then st.eyeRetreat=nil end
  return
 end
 local moved=false
 for _,b in ipairs(bones) do
  -- The Hotloader's adapter just aimed both eyes. Its position setter releases these angles.
  b.current=rag.MMDHLManagedEyes[b.index] and rag:GetManipulateBoneAngles(b.index) or nil
 end
 for _,b in ipairs(bones) do
  if b.current then
   local pos=b.neutral+b.back*retreat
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
local function writeMorphGaze(st,rag,yaw,up)
 if not st.gazeCode then
  st.previousTarget=rag.MMDEyeTarget and Vector(rag.MMDEyeTarget) or vector_origin
  local bones=eyeBones(st,rag)
  -- Release the old target rotation and EEER's own position offsets only. Preserve
  -- bone-poser edits and remember prior values for the handback.
  if rag.MMDHLManagedEyes then
   st.eyesFrom=rag.MMDEyeTarget and Vector(rag.MMDEyeTarget) or vector_origin
   rag:SetEyeTarget(vector_origin) st.eyeSent=vector_origin
  end
  for _,b in ipairs(bones or {}) do
   if b.neutral:DistToSqr(b.base)>.000001 then rag:ManipulateBonePosition(b.index,b.neutral) b.last=b.neutral end
  end
  st.eyeWriteTick=engine.TickCount and engine.TickCount() or nil
 end
 local y,u=yaw/20,up/15
 local magnitude=math.sqrt(y*y+u*u)
 if magnitude>1 then y=y/magnitude u=u/magnitude end
 local code=1+math.floor(y*127+127.5)+255*math.floor(u*127+127.5)
 if st.gazeCode~=code then rag:SetNW2Int('MMDHLActiveGaze',code) st.gazeCode=code end
end
function F.Eyes(st,now,at)
 local rag=st.ent
 if not IsValid(rag) or now<(st.eyesNext or 0) then return end
 st.eyesNext=now+M.EYES_EVERY
 local current=rag.MMDEyeTarget
 local expected=st.eyeSent or st.previousTarget
 if (st.eyesAt or st.gazeCode) and ((expected and current and current:DistToSqr(expected)>.01) or
  (rag.MMDHLExternalEyeTick and st.eyeWriteTick and rag.MMDHLExternalEyeTick>st.eyeWriteTick)) then
  releaseGaze(st) restoreEyeBones(st)
  st.eyesAt=nil st.eyeSent=nil st.eyesFrom=nil st.eyeYield=true
 end
 if st.eyeYield and ((current and not current:IsZero()) or rag.MMDHLEyeDriver=='bones') then return end
 st.eyeYield=nil
 if not at and not st.eyesAt and not st.gazeCode then return end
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
 if gazeKeys(rag) then writeMorphGaze(st,rag,yaw,up) return end
 local y,u=math.rad(yaw),math.rad(up)
 local aim=Vector(128,128*math.tan(y),128*math.tan(u)/math.cos(y))
 local retreat=math.min(math.abs(yaw)/20+math.abs(up)/15,1)*M.Setting('eye_moveback',.06)
 -- The Source adapter takes attachment-local targets on ragdolls and world targets on living NPCs.
 local target=st.livingEyes and LocalToWorld(aim,angle_zero,att.Pos,att.Ang) or aim
 if st.eyeSent and st.eyeSent:DistToSqr(target)<.0001 and st.eyeRetreat==retreat then return end
 st.eyeRetreat=retreat
 writeEyes(st,rag,aim,target,retreat)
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

function F.Attention(st,now)
 if now<(st.attentionNext or 0) then return st.observer end
 st.attentionNext=now+.30
 local previous=st.observer
 local range=math.min(600,M.Setting('eye_range',900))
 local at=range>0 and F.Someone(st,range,now,true)
 local ply=at and st.eyePlayer
 st.observer=ply
 if ply~=previous then st.noticedAt=ply and now or nil end
 return ply
end

-- A quiet character looks with its eyes first; the head follows within the comfortable
-- part of its range. World targets for Delirium's text messages use its scaled metres.
function F.EndBodyIdle(st,native)
 if st.id and st.idleLook then native.Send(st.id,'headLook start=false') end
 if st.id and st.idleBreath then native.Send(st.id,'breathe start=false') end
 st.idleLook=nil st.idleBreath=nil st.idleYaw=nil st.idlePitch=nil st.idleBodyNext=nil
end
function F.BodyIdle(st,native,now)
 local quiet=st.phase=='react' and st.kind~='corpse' and not st.dead and not st.held and not st.drag
  and not st.aiming and not st.look and not st.braceUntil and not st.swim and not st.rolling and not st.burning
  and st.onFeet==true and (st.speed or 0)<36 and now-(st.faceHitAt or -100)>1.5 and M.Setting('idle',1)~=0
 if not quiet then
  if st.idleBreath or st.idleLook then F.EndBodyIdle(st,native) end
  return
 end
 if now<(st.idleBodyNext or 0) then return end
 st.idleBodyNext=now+.16
 local seed=st.faceSeed or .5
 if not st.idleBreath then
  -- Delirium's breath replaces the spine and neck stiffness on every step.
  -- Keep standing support through the inhale; modulate only a small ribcage bend.
  st.idleBreath=native.Send(st.id,string.format('breathe start=true effectorMask=us stiffness=12 breathingScale=%.2f',.22+.08*seed))
 end
 local head,hip=st.bodies[3],st.bodies[0]
 if not IsValid(head) or not IsValid(hip) then return end
 local origin=head:GetPos() local a=hip:GetAngles()
 local forward=M.Facing(st.bind,a.p,a.y,a.r) or st.ent:GetAngles().y
 local ply=F.Attention(st,now)
 local sway=math.sin(now*.57+seed*11)
 local yaw,pitch=7*sway,2*math.sin(now*.86+seed*5)
 if IsValid(ply) then
  local dir=(ply:EyePos()-origin):Angle()
  yaw=math.Clamp(math.AngleDifference(dir.y,forward),-38,38)
  pitch=math.Clamp(math.AngleDifference(dir.p,0),-18,18)
 end
 st.idleYaw,st.idlePitch=M.MoveGaze(st.idleYaw or 0,st.idlePitch or 0,yaw,pitch,5)
 local to=(origin+Angle(st.idlePitch,forward+st.idleYaw,0):Forward()*90)*(.0254/(st.bind.scale or 1))
 st.idleLook=native.Send(st.id,string.format('headLook start=true pos=%.4f,%.4f,%.4f stiffness=6 damping=1 alwaysLook=true',to.x,to.y,to.z))
end

-- Leave the NPC's idle sequence and navigation running. Its animation model exposes
-- head_yaw/head_pitch when it accepts a head turn on top of the sequence.
local function freeHead(st)
 local ent=st.ent
 if IsValid(ent) then
  for name,axis in pairs(st.headPose or {}) do
   if math.abs(ent:GetPoseParameter(name)-axis.last)<.75 then ent:SetPoseParameter(name,axis.base) end
  end
 end
 st.headPose=nil st.headAt=nil
end
local function livingHead(st,ply,now)
 local npc=st.ent
 if not IsValid(ply) or not npc.LookupPoseParameter or next(npc.MMDHLManual or {}) then
  if st.headPose then freeHead(st) end
  return
 end
 local dir=(ply:EyePos()-npc:EyePos()):Angle()
 local step=30*math.Clamp(now-(st.headAt or now-.065),.01,.15)
 st.headAt=now st.headPose=st.headPose or {}
 local function turn(name,target)
  local index=npc:LookupPoseParameter(name) if not index or index<0 then return end
  local current=npc:GetPoseParameter(name)
  local axis=st.headPose[name]
  if not axis then axis={base=current,last=current} st.headPose[name]=axis
  elseif math.abs(current-axis.last)>.75 then axis.base=current end
  axis.last=axis.last+math.Clamp(target-axis.last,-step,step)
  npc:SetPoseParameter(name,axis.last)
 end
 turn('head_yaw',math.Clamp(math.AngleDifference(dir.y,npc:GetAngles().y),-34,34))
 turn('head_pitch',math.Clamp(math.AngleDifference(dir.p,0),-15,15))
end
function F.ReleaseLiving(c)
 if c.hitFace then freeHead(c.hitFace) F.Release(c.hitFace) c.hitFace=nil end
end
function F.Living(c,npc,now,eligible)
 local idle=M.Setting('idle',1)~=0
 local soreness=M.Soreness(c.soreness,now)
 local acute=M.HitFaceEnvelope(c.lastCue,now)>0
 local show=M.Setting('face',1)~=0
 if not eligible or (not idle and (not show or (not acute and soreness==0))) then
  F.ReleaseLiving(c) c.nextIdleCheck=now+.35 return
 end
 if now>=(c.observerCheck or 0) then
  c.observerCheck=now+.65 c.nearViewer=false
  for _,ply in ipairs(player.GetAll()) do
   if ply:Alive() and ply:EyePos():DistToSqr(npc:WorldSpaceCenter())<900*900 then c.nearViewer=true break end
  end
 end
 if not c.nearViewer and not acute and soreness==0 then F.ReleaseLiving(c) c.nextIdleCheck=now+.65 return end
 local face=c.hitFace or {ent=npc,char=c}
 c.hitFace=face face.faceCue=c.lastCue face.livingEyes=true
 local enemy=npc.GetEnemy and npc:GetEnemy()
 face.idleFace=idle and not IsValid(enemy) and npc:GetVelocity():LengthSqr()<30*30
 c.nextIdleCheck=now+(acute and M.FACE_EVERY or .065)
 local ply=face.idleFace and F.Attention(face,now)
 livingHead(face,not acute and ply or nil,now)
 if not show then
  if face.faceOwn or face.facePublished then F.Release(face) face.facePublished=nil end
  return
 end
 F.Tick(face,now,nil,0,1)
 -- A free NPC keeps Source's own animation and head tracking. Its eyes can follow
 -- the same visitor with or without EEER, using one writer on the visible instance.
 if face.idleFace and M.Setting('eyes',1)~=0 then
  local eyes=c.eyeControl
  if eyes and now-(eyes.externalAt or -100)<.35 then return end
  if IsValid(ply) or eyes then
   eyes=eyes or {ent=npc,livingEyes=true} c.eyeControl=eyes eyes.updated=now
   F.Eyes(eyes,now,IsValid(ply) and ply:EyePos() or nil)
  end
 end
end

-- Keep a visible player through small distance ties and head motion. A substantially closer
-- player may take over after the hold time. Brief losses of the cone do not reset the eyes.
function F.Someone(st,range,now,visible)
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
   if l>1 and l<=range and (not visible or not util.TraceLine({start=att.Pos,endpos=pos,filter=rag,mask=MASK_SOLID_BRUSHONLY}).Hit) then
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
