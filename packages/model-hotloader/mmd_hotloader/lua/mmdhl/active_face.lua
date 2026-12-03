-- The face and the eyes of a body the Dynamic Active Ragdoll's engine moves (ADR 0329). The server's, and only while
-- the switch is on: active.lua includes this file and calls it for each body it drives, every tick (F.Tick, F.Eyes).
--
-- A living character's waiting NPC is the one the game, its scenes and other add-ons give expressions to (Enhanced
-- Entity Animation and Expression Response, EEER, among them: the pain of a hit), and the body that stands in for it
-- is the one that is seen. The body gets the NPC's face, and on top of it a face of its own for as long as the engine
-- has it: pain while it staggers, lingers and lies hurt, strain in the physics gun's hold and fear when carried off
-- its feet, effort while it gets up, a dying face (active_model.lua's M.FaceMood and M.FaceTargets, on the model's
-- own expression morphs, M.FACE_MORPHS). Until the sixth round the body had only what changed on the NPC's face, so a
-- hit's face came and went with EEER's own reaction and nothing was left of it while the character lingered or hung
-- in the physics gun (the user's report of 2026-12-03).
--
-- Its eyes look where active.lua says (whoever holds it in the physics gun, the place a hit made it look at, the one
-- EEER's eye tracking picks for its NPC, someone in front of it), through the Model Hotloader's own eye adapter
-- (native_tools.lua: SetEyeTarget on a carrier turns its eye bones), as EEER's eye tracking aims its NPCs' eyes.
-- EEER's code is not changed and not needed: without it the body has its own face and eyes alone.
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

local targets,settled={},{}
-- One tick of a body's face. mood, p: M.FaceMood's (mood nil: the NPC's face alone); fade: how much of the body's own
-- face shows (1, less while its picture goes back to the animation, so the NPC's own face is there when it is shown).
-- The body shows, for each morph, the larger of the NPC's weight as it is (for a body with no NPC: the face it had
-- when the engine took it) and its own, which goes to what its mood asks at M.FACE_EASE; a morph is written when it
-- changes by more than M.FACE_CHANGE, M.FACE_EVERY seconds apart at most.
function F.Tick(st,now,mood,p,fade)
 local rag=st.ent
 if not (IsValid(rag) and mmdhl.GetMorphs) or now<(st.faceNext or 0) then return end
 local dt=math.min(now-(st.faceAt or now),.25)
 st.faceNext,st.faceAt=now+M.FACE_EVERY,now
 local n=#mmdhl.GetMorphs(rag)
 if n==0 then return end
 -- (What the body has is what it was given at the takeover: the NPC's face then.)
 local from=st.faceFrom
 if not from then
  from={} st.faceFrom=from
  for i=1,n do from[i]=mmdhl.GetMorphWeight(rag,i-1) or 0 end
 end
 local shown=st.faceShown
 if not shown then shown={} st.faceShown=shown for i=1,n do shown[i]=from[i] end end
 local want=st.faceWant or {} st.faceWant=want
 local npc=st.npc
 local live=npc and IsValid(npc) and #mmdhl.GetMorphs(npc)==n
 for i=1,n do want[i]=live and (mmdhl.GetMorphWeight(npc,i-1) or 0) or from[i] end
 local keys=keysOf(rag)
 if keys then
  local own=st.faceOwn or {} st.faceOwn=own
  st.faceSeed=st.faceSeed or math.Rand(0,1)
  M.FaceTargets((fade or 0)>0 and mood or nil,p,now,st.faceSeed,targets)
  local k=dt>0 and 1-math.exp(-M.FACE_EASE*dt) or 1
  for key,i in pairs(keys) do
   local was=own[key] or 0
   local to=(targets[key] or 0)*(fade or 0)
   local v=was+(to-was)*k
   -- (Gone, it is gone: the last of it is not left on the face.)
   if to==0 and v<M.FACE_CHANGE then v=0 end
   settled[i+1]=v==0 and was~=0 or nil
   own[key]=v
   if v>want[i+1] then want[i+1]=v end
  end
 end
 for i=1,n do
  local v,was=want[i],shown[i] or 0
  if math.abs(v-was)>M.FACE_CHANGE or (settled[i] and was~=v) then shown[i]=v mmdhl.SetMorphWeight(rag,i-1,v) end
  settled[i]=nil
 end
end

-- The body's eyes aimed at `at` (a place in the world, or nil: straight ahead), every M.EYES_EVERY seconds, through
-- the eyes attachment as Source and EEER aim a ragdoll's (its place in the attachment's frame).
function F.Eyes(st,now,at)
 local rag=st.ent
 if not IsValid(rag) or now<(st.eyesNext or 0) then return end
 st.eyesNext=now+M.EYES_EVERY
 local id=rag:LookupAttachment('eyes')
 local att=id and id>0 and rag:GetAttachment(id)
 if not att then return end
 local aim=at and WorldToLocal(at,angle_zero,att.Pos,att.Ang) or vector_origin
 if st.eyesAt and st.eyesAt:DistToSqr(aim)<.25 then return end
 st.eyesAt=aim
 rag:SetEyeTarget(aim)
end

-- Someone in front of the body to look at, when nothing else asks for its eyes: the nearest living player within
-- M.EYE_RANGE units whose eyes are within the cone of M.EYE_COS of where its face points.
function F.Someone(st)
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
   if l>1 and l<M.EYE_RANGE and fwd:Dot(d/l)>=M.EYE_COS and (not bestD or l<bestD) then best,bestD=e,l end
  end
 end
 return best
end
