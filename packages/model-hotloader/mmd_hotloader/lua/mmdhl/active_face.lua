-- The face and the eyes of a body the Dynamic Active Ragdoll's engine moves (ADR 0330). The server's, and only while
-- the switch is on: active.lua includes this file and calls it for each body it drives, every tick (F.Tick, F.Eyes).
--
-- Copy expressive changes from the hidden NPC onto the visible body. An optional mood
-- corrects a few morphs while the underlying face is idle. EEER's lease and any direct
-- edits to the ragdoll take effect immediately. Release only values this module still owns.
-- Source eye targets on a ragdoll are relative to its eyes attachment.
local M=mmdhl.active if not (M and SERVER) then return end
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
   if isstring(n) and byName[n]==nil then byName[n]=i-1 end
  end
 end
 k={}
 local any=false
 for key,names in pairs(M.FACE_MORPHS) do
  for _,n in ipairs(names) do
   local i=byName[n]
   if i then k[key]=i any=true break end
  end
 end
 keysByRig[rig]=any and k or false
 return any and k or nil
end
F.KeysOf=keysOf

local targets={}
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
  F.ReleaseEyes(st)
 end
 st.faceOwn=nil st.faceYield=nil
end
local function expression(m)
 local n=m.name or ''
 return n:find('^brows_') or n:find('^mouth_') or n:find('^eyes_') or n:find('^eye_') or n:find('^jaw_') or n:find('^emote_') or n=='blink'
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
 local busy=bodyBusy or (priority and M.EEER.FaceBusy(npc))
 local npcFlex,ragFlex=M.EEER.Written(npc),M.EEER.Written(rag)
 local keys=keysOf(rag) or {}
 local used=st.faceKeys
 if not used then used={} for _,i in pairs(keys) do used[i]=true end st.faceKeys=used end
 -- Mirror changes on the waiting NPC, including the release of its last expression. A ragdoll
 -- without an NPC keeps its actual weights as its baseline, including edits made during a reaction.
 for index,m in ipairs(morphs) do
  local i=index-1
  local known=used[i] or expression(m)
  local mirror=known or (npcFlex and npcFlex[m.native]) or (ragFlex and ragFlex[m.native])
  local expressive=mirror and not (m.name or ''):find('look_',1,true)
  local r=own[i]
  local external
  if r or (priority and expressive) then
   external=mmdhl.GetMorphWeight(rag,i) or 0
   if r and r.last~=nil and math.abs(external-r.last)>.001 then
    own[i]=nil yielded[i]=external r=nil
   end
  end
  if live and mirror and not bodyBusy then
   local v=mmdhl.GetMorphWeight(npc,i) or 0
   local previous=source[i]
   if previous==nil or different(v,previous) then
    source[i]=v
    if r then r.base=v
    elseif not yielded[i] and different(v,external or mmdhl.GetMorphWeight(rag,i) or 0) then
     mmdhl.SetMorphWeight(rag,i,v) external=v
    end
   end
   if priority and expressive and math.abs(v)>M.FACE_CHANGE then busy=true end
  end
  if priority and expressive and math.abs(r and r.base or external or 0)>M.FACE_CHANGE then busy=true end
  if yielded[i]~=nil and (not mood or math.abs(mmdhl.GetMorphWeight(rag,i) or 0)<.001) then yielded[i]=nil end
 end
 st.faceSeed=st.faceSeed or math.Rand(0,1)
 local strength=(fade or 0)*M.Setting('face_strength',100)/100
 if mood then strength=strength*M.Setting('face_'..mood,100)/100 end
 M.FaceTargets(mood,p,now,st.faceSeed,targets)
 local wanted=st.faceWanted or {} st.faceWanted=wanted
 for i in pairs(wanted) do wanted[i]=nil end
 if not busy and strength>0 then
  for key,value in pairs(targets) do
   local i=keys[key]
   if i and yielded[i]==nil then wanted[i]=math.max(wanted[i] or 0,value*strength) end
  end
 end
 for i,r in pairs(own) do if not wanted[i] then restore(rag,i,r) own[i]=nil end end
 local ease=dt>0 and 1-math.exp(-M.FACE_EASE*dt) or 1
 for i,to in pairs(wanted) do
  local r=own[i]
  if not r then r={base=live and source[i] or mmdhl.GetMorphWeight(rag,i) or 0,weight=0} own[i]=r end
  r.weight=r.weight+(to-r.weight)*ease
  local value=math.max(r.base,r.weight)
  if different(value,r.last or r.base) then mmdhl.SetMorphWeight(rag,i,value) r.last=value end
 end
end

function F.ReleaseEyes(st)
 st.eyesYield=nil
 if not st.eyesAt then return end
 local rag=st.ent
 if IsValid(rag) and (not rag.MMDEyeTarget or rag.MMDEyeTarget:DistToSqr(st.eyesAt)<.01) then
  rag:SetEyeTarget(st.eyesFrom or vector_origin)
 end
 st.eyesAt=nil st.eyesFrom=nil
end
-- The body's eyes aimed at `at` (a place in the world, or nil: straight ahead), every M.EYES_EVERY seconds, through
-- the eyes attachment as Source and EEER aim a ragdoll's (its place in the attachment's frame).
function F.Eyes(st,now,at)
 local rag=st.ent
 if not IsValid(rag) or now<(st.eyesNext or 0) then return end
 st.eyesNext=now+M.EYES_EVERY
 local current=rag.MMDEyeTarget
 if current and st.eyesAt and current:DistToSqr(st.eyesAt)>.01 then
  st.eyesAt=nil st.eyesFrom=nil st.eyesYield=true
 end
 if st.eyesYield and current and not current:IsZero() then return end
 st.eyesYield=nil
 local id=rag:LookupAttachment('eyes')
 local att=id and id>0 and rag:GetAttachment(id)
 if not att then return end
 local aim=at and WorldToLocal(at,angle_zero,att.Pos,att.Ang) or vector_origin
 if st.eyesAt and st.eyesAt:DistToSqr(aim)<.25 then return end
 if not st.eyesAt then st.eyesFrom=rag.MMDEyeTarget and Vector(rag.MMDEyeTarget) or vector_origin end
 st.eyesAt=aim
 rag:SetEyeTarget(aim)
end

-- Someone in front of the body to look at, when nothing else asks for its eyes: the nearest living player within
-- M.EYE_RANGE units whose eyes are within the cone of M.EYE_COS of where its face points.
function F.Someone(st,range)
 local rag=st.ent
 local id=IsValid(rag) and rag:LookupAttachment('eyes')
 local att=id and id>0 and rag:GetAttachment(id)
 if not att then return nil end
 local fwd=att.Ang:Forward()
 local best,bestD
 for _,ply in ipairs(player.GetAll()) do
  if ply:Alive() then
   local e=ply:EyePos()
   local d=e-att.Pos
   local l=d:Length()
   if l>1 and l<(range or M.EYE_RANGE) and fwd:Dot(d/l)>=M.EYE_COS and (not bestD or l<bestD) then best,bestD=e,l end
  end
 end
 return best
end
