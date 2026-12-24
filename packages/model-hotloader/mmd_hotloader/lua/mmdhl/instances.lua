-- A native handle belongs to this client; it is never an entity network ID.
local native=mmdhl.native
local L=mmdhl.L
local mounted,attached={},setmetatable({},{__mode='k'})
function mmdhl.ShadowKey(ent,instance) return ent:EntIndex()>=0 and ent:EntIndex() or 1048576+instance end
local function removeFallback(ent) if IsValid(ent.MMDHLFallback) then ent.MMDHLFallback:Remove() end ent.MMDHLFallback=nil end
local function fallback(ent)
 if mmdhl.PresentationSuppressed(ent) then removeFallback(ent) return end
 -- A copy is drawn by its own addon, often at the camera: no placeholder there.
 if ent==LocalPlayer() or ent.MMDHLCopyOf then return end
 if not IsValid(ent.MMDHLFallback) then
  local model=ClientsideModel('models/player/kleiner.mdl',RENDERGROUP_TRANSLUCENT)
  if not IsValid(model) then return end
  model:SetMaterial('models/wireframe') model:SetColor(Color(80,170,255,160)) model:SetRenderMode(RENDERMODE_TRANSCOLOR)
  ent.MMDHLFallback=model ent:CallOnRemove('MMDHL.Fallback',removeFallback)
 end
 ent.MMDHLFallback:SetPos(ent:GetPos()) ent.MMDHLFallback:SetAngles(ent:GetAngles())
end
local function release(ent)
 local handle=ent.MMDHLClientInstance
 if handle then native.RemoveSourceShadow(ent.MMDHLShadowIndex or math.max(0,ent:EntIndex())) native.DestroyInstance(handle) end
 ent.MMDHLClientInstance=nil ent.MMDHLAttachmentKey=nil ent.MMDShadowAlpha=nil ent.MMDVisibilitySent=nil ent.MMDHLManualApplied=nil ent.MMDHLManualRaw=nil
 ent.MMDRenderPose=nil ent.MMDPresentationFrame=nil ent.MMDPresentationStopped=nil ent.MMDPhysicsLOD=nil ent.MMDHLClientCollisionFlags=nil
 ent.MMDNamesSent=nil ent.MMDOverrideFrame=nil ent.MMDOverrideNext=nil ent.MMDOverrideJson=nil ent.MMDShadowSequence=nil ent.MMDHLClientMorphs=nil ent.MMDHLMorphBuffer=nil
 ent.MMDColorNamesSent=nil ent.MMDNamesVersion=nil ent.MMDNamesRetry=nil ent.MMDShadowVersion=nil ent.MMDShadowRetry=nil
 ent.MMDVisibilityNext=nil ent.MMDHLBoundsSequence=nil ent.MMDHLBatchEntry=nil
 ent.MMDHLCaptureMatrices=nil ent.MMDHLVisibilityCache=nil
 ent.MMDHLLightFrame=nil ent.MMDHLLightOrigin=nil ent.MMDHLLightBone=nil
 if IsValid(ent.MMDHLVisual) then
  local proxy=ent.MMDHLVisual ent.MMDHLVisual=nil
  proxy:SetNoDraw(true)
  timer.Simple(0,function() if IsValid(proxy) then proxy:Remove() end end)
 end
 removeFallback(ent)
 attached[ent]=nil
end
mmdhl.ReleasePresentation=release
-- Whether this client holds the world of any model (native_render.lua's idle check, ADR 0273).
function mmdhl.HasClientInstances() return next(attached)~=nil end
local function mount(path)
 if mounted[path] then return true end
 if not mmdhl.MountPackage(path) then return false end mounted[path]=true return true
end
-- A rig is some 100 KB as text, and so is what the natives tell of a model. Neither ever changes, so a rig's text is made
-- once, or kept where it was read, and a model's description is decoded again only when its text is another one. Every
-- further character of the same model, and every one that came back into view, had both done again in its first frame.
local rigTexts=setmetatable({},{__mode='k'})
function mmdhl.RigText(rig,text)
 text=rigTexts[rig] or text or util.TableToJSON(rig)
 rigTexts[rig]=text
 return text
end
mmdhl.assetTexts=mmdhl.assetTexts or {}
function mmdhl.DescribeAsset(id)
 local text,err=native.AssetInfo(id)
 if text==nil then return nil,err end
 local info=mmdhl.assetTexts[id]==text and mmdhl.assets[id]
 if not info then info=mmdhl.Decode(text) mmdhl.assets[id]=info mmdhl.assetTexts[id]=info and text or nil end
 return info
end
function mmdhl.AttachPresentation(ent)
 if mmdhl.PresentationReleased(ent) then
  if ent.MMDHLClientInstance or IsValid(ent.MMDHLFallback) then release(ent) end
  return true
 end
 -- A world is created only for a model that is currently shown; hidden
 -- controllers never get one. An existing world survives brief local hides.
 if not ent.MMDHLClientInstance and mmdhl.PresentationSuppressed(ent) then removeFallback(ent) return true end
 local available,renderError=mmdhl.RenderAvailable()
 if not available then return false,renderError end
 local id=mmdhl.GetAsset(ent) local rig=mmdhl.GetRig(ent)
 if not rig then if mmdhl.RequestSharedRig then mmdhl.RequestSharedRig(ent:GetNW2String('MMDHLRig','')) end return false,L'instances.waiting_metadata',true end
 if rig.role=='arms' or ent:GetClass()=='gmod_hands' or ent:GetClass()=='viewmodel' then
  ent.MMDHLHands=true if ent.MMDHLClientInstance then release(ent) end
  return true
 end
 local key=rig.key..':'..ent:GetNW2Int('MMDHLGeneration',0)
 if ent.MMDHLTransferredGeneration==key then
  if ent:IsPlayer() and ent:Alive() then ent.MMDHLTransferredGeneration=nil else return true end
 end
 if ent.MMDHLClientInstance and ent.MMDHLAttachmentKey==key then attached[ent]=true return true end
 if ent.MMDHLClientInstance then release(ent) end
 if not mount(rig.materialGma) or not mount('data/mmd_hotloader/rigs/'..rig.key..'/carrier.gma') then if mmdhl.RequestSharedRig then mmdhl.RequestSharedRig(rig.key) end return false,L'instances.waiting_files',true end
 native.RequestAsset(id)
 local info,err=mmdhl.DescribeAsset(id) if not info then if err and mmdhl.RequestSharedRig then mmdhl.RequestSharedRig(rig.key) end return false,err or L'instances.loading',true end
 -- The natives take the carrier from the cache by its key, once for both realms and all characters of the model. One they
 -- do not have yet they read beside the game: a frame or two later it is there. Without its file they get the text.
 local known=native.RequestRig and native.RequestRig(rig.key)
 if known==false then return false,nil,'soon' end
 local settings=mmdhl.GetGlobalSettings()
 settings.backend='source' settings.presentationDriven=true
 settings.sourceEntity=math.max(0,ent:EntIndex())
 local handle,createError=native.CreateInstance(id,(known and '{"rigKey":"'..rig.key..'"' or '{"rigManifest":'..mmdhl.RigText(rig))..','..util.TableToJSON(settings):sub(2))
 if not handle then return false,createError end
 ent.MMDHLClientInstance=handle ent.MMDHLAttachmentKey=key ent.MMDHLClientMorphs={} ent.MMDHLShadowIndex=mmdhl.ShadowKey(ent,handle)
 ent.MMDHLClientCollisionFlags=settings.collisionFlags
 mmdhl.assets[id]=info attached[ent]=true
 if ent:GetModel()~=rig.model then
  -- Only repair the missing-asset placeholder. Another addon/gamemode may
  -- deliberately select a different player model; never fight that choice.
  if ent:GetModel()=='models/error.mdl' then ent:SetModel(rig.model)
  else release(ent) return false,L'instances.waiting_selection',true end
 end
 -- A network entity can arrive before its approved files. Source has already
 -- cached an error-model binding under that model index; rebind it only after
 -- the authoritative carrier is mounted, without changing server state.
 if not ent:LookupBone('ValveBiped.Bip01_Pelvis') then
  ent:SetModel('models/error.mdl') ent:SetModel(rig.model)
 end
 ent:InvalidateBoneCache()
 removeFallback(ent)
 ent:CallOnRemove('MMDHL.ClientInstance',release)
 return true
end
function mmdhl.TransferPresentation(source,corpse)
 -- A retained corpse may first enter a client's PVS after its player has
 -- respawned. Never take the new life's world for that old corpse.
 if source:IsPlayer() and source:Alive() then return false end
 local generation=corpse.MMDHLFormerGeneration or corpse:GetNW2Int('MMDHLFormerGeneration',0)
 if generation>0 and generation~=source:GetNW2Int('MMDHLGeneration',0) then return false end
 local handle=source.MMDHLClientInstance if not handle then return false end
 local sourceRig,corpseRig=mmdhl.GetRig(source),mmdhl.GetRig(corpse)
 if not sourceRig or not corpseRig or not sourceRig.key or not sourceRig.asset or sourceRig.key~=corpseRig.key or sourceRig.asset~=corpseRig.asset then return false end
 if corpse.MMDHLClientInstance then release(corpse) end
 local ok=native.RebindSourceEntity(handle,math.max(0,corpse:EntIndex())) if not ok then return false end
 native.RemoveSourceShadow(source.MMDHLShadowIndex or math.max(0,source:EntIndex()))
 local collisionFlags=source.MMDHLClientCollisionFlags
 local proxy=source.MMDHLVisual source.MMDHLVisual=nil
 local away=source.MMDHLAwaySince~=nil
 source.MMDHLTransferredGeneration=source.MMDHLAttachmentKey source.MMDHLClientInstance=nil
 release(source) -- Clear per-instance render caches without destroying the transferred world.
 local rig=mmdhl.GetRig(corpse)
 corpse.MMDHLClientInstance=handle corpse.MMDHLAttachmentKey=rig.key..':'..corpse:GetNW2Int('MMDHLGeneration',0)
 corpse.MMDHLClientMorphs={} corpse.MMDHLShadowIndex=mmdhl.ShadowKey(corpse,handle) attached[corpse]=true
 corpse.MMDHLClientCollisionFlags=collisionFlags
 -- An entity that gave its world away and gets one back (a living NPC whose body stood in for it, active.lua) is
 -- no longer one that gave it away: should it lose this one, it may make its own again.
 corpse.MMDHLTransferredGeneration=nil
 if IsValid(proxy) then
  corpse.MMDHLVisual=proxy proxy.MMDOwner=corpse corpse.MMDHLBoundsSequence=nil
  corpse:CallOnRemove('MMDHL.NativeVisualRemove',function(owner) if IsValid(proxy) and proxy.MMDOwner==owner then proxy:Remove() end end)
 end
 corpse:CallOnRemove('MMDHL.ClientInstance',release)
 -- He did not see it fall: the body lies where the world has never been.
 if away then mmdhl.MarkTeleport(corpse) end
 return true
end
function mmdhl.SyncActorMorphs(ent)
 -- Two buffers alternate: nothing is allocated unless a weight changed.
 local previous=ent.MMDHLClientMorphs or {} local weights=ent.MMDHLMorphBuffer or {} local changed=false
 -- Another addon's copy of a player model shows that player's expressions and poses.
 local owner=ent.MMDHLCopyOf local source=IsValid(owner) and owner or ent
 local scale=source:GetFlexScale() local localMorphs=source.MMDHLLocalMorphs
 -- Resolving an entity method passes through its metatable. Do it once per pose,
 -- then read every live weight, including changes that came without a Lua setter.
 local morphs=mmdhl.GetMorphs(ent)
 local flex,netFloat=source.GetFlexWeight,source.GetNW2Float
 for i,m in ipairs(morphs) do
  local value
  if m.native>=0 then value=flex(source,m.native)
  elseif localMorphs then value=localMorphs[i] or 0
  else
   if not m.networkKey then m.networkKey='MMDHLMorph'..m.mmd end
   value=netFloat(source,m.networkKey,0)
  end
  weights[i]=value*scale changed=changed or weights[i]~=previous[i]
 end
 for i=#morphs+1,#weights do weights[i]=nil changed=true end
 if #previous~=#weights then changed=true end
 if changed then mmdhl.SendMorphs(mmdhl.GetInstance(ent),weights) ent.MMDHLClientMorphs=weights ent.MMDHLMorphBuffer=previous end
 -- The PMX bones' poses (bone_pose.lua, ADR 0376): only the ones that changed, a cleared one back at rest.
 if mmdhl.bonePose then mmdhl.bonePose.Apply(ent,source,mmdhl.GetInstance(ent),mmdhl.assets[mmdhl.GetAsset(ent)].bones or 0) end
end
-- Memory: of the characters that have been out of sight for longer than AwayAll seconds only the AwayMost he saw last keep
-- their world. The others lose theirs one a frame.
local function lastSeen(a,b) return a.MMDHLAwaySince>b.MMDHLAwaySince end
local function releaseAway()
 local now,list=RealTime()
 for ent in pairs(attached) do
  local since=ent.MMDHLAwaySince
  if since and now-since>=mmdhl.AwayAll then list=list or {} list[#list+1]=ent end
 end
 if not list or #list<=mmdhl.AwayMost then return end
 table.sort(list,lastSeen)
 release(list[#list])
end
function mmdhl.UpdateClientInstances()
 -- Network creation/no-draw can arrive after the last Think hook. Refresh the
 -- entity list at the render boundary, and hand off before destroying the
 -- former actor's world. Otherwise a death produces several empty frames.
 mmdhl.InvalidateEntityList()
 local entities=mmdhl.Entities()
 for _,ent in ipairs(entities) do
  if not ent.MMDHLClientInstance and not mmdhl.PresentationSuppressed(ent) then
   local former=ent.MMDHLFormerActor or ent:GetNW2Entity('MMDHLFormerActor')
   if IsValid(former) then mmdhl.TransferPresentation(former,ent) end
  end
 end
 for ent in pairs(attached) do if not IsValid(ent) or not mmdhl.IsMMD(ent) or mmdhl.PresentationReleased(ent) then release(ent) end end
 releaseAway()
 for _,ent in ipairs(entities) do
  if not ent.MMDHLEditorPreview and not ent.MMDHLHands and (not ent:IsPlayer() or ent:Alive()) and RealTime()>=(ent.MMDHLAttachAfter or 0) then
   local former=ent.MMDHLFormerActor or ent:GetNW2Entity('MMDHLFormerActor')
   if IsValid(former) and not ent.MMDHLClientInstance then mmdhl.TransferPresentation(former,ent) end
   -- One that a spawn has just made has its world made in the next frame: in a hosted game the server made it in this one.
   -- The server marks these alone (server.lua). Whatever follows one on the screen gets its world at once: a corpse, a
   -- player, the ragdoll that the physics editor puts in the place of another.
   local new=not ent.MMDHLClientInstance and not ent.MMDHLSeen and math.abs(CurTime()-ent:GetNW2Float('MMDHLFresh',-9))<1 ent.MMDHLSeen=true
   local ok,err,waiting if new then ok,waiting=false,'soon' else ok,err,waiting=mmdhl.AttachPresentation(ent) end
   -- For a frame or two nothing stands in for a character. A disk that takes longer is waited for like everything else.
   if waiting=='soon' then
    ent.MMDHLSoonSince=ent.MMDHLSoonSince or RealTime()
    if RealTime()-ent.MMDHLSoonSince>.5 then waiting=true end
   else ent.MMDHLSoonSince=nil end
   if not ok and waiting~='soon' and not ent.MMDHLFallbackPending then
    ent.MMDHLFallbackPending=true
    timer.Simple(0,function()
     if not IsValid(ent) then return end ent.MMDHLFallbackPending=nil
     if not ent.MMDHLClientInstance then fallback(ent) end
    end)
   end
   ent.MMDHLAttachError=not ok and err or nil ent.MMDHLAttachAfter=RealTime()+((ok or waiting=='soon') and 0 or waiting and .05 or .5)
  end
 end
end
hook.Remove('Think','MMDHL.ClientInstances')
hook.Add('NotifyShouldTransmit','MMDHL.ClientVisibility',function(ent,transmitting)
 ent.MMDHLNotTransmitting=not transmitting
 if not transmitting then return end
 ent.MMDHLAttachAfter=nil
 -- A world that was kept meanwhile (carrier.lua) goes on where the character is now: a pose in this frame, not when an unseen
 -- one's turn comes (native_render.lua), and its hair and clothing are carried along instead of flung after it.
 if ent.MMDHLClientInstance then ent.MMDHLPoseFrame=nil mmdhl.MarkTeleport(ent) end
end)
hook.Add('HUDPaint','MMDHL.MissingAssetLabels',function()
 for _,ent in ipairs(mmdhl.Entities()) do if IsValid(ent.MMDHLFallback) then
  local p=(ent:GetPos()+Vector(0,0,80)):ToScreen()
  if p.visible then draw.SimpleText(ent.MMDHLAttachError or L'instances.loading_label','DermaDefault',p.x,p.y,Color(125,200,255),TEXT_ALIGN_CENTER) end
 end end
end)
hook.Add('PostCleanupMap','MMDHL.ClientInstances',function() for ent in pairs(attached) do release(ent) end end)
hook.Add('ShutDown','MMDHL.ClientInstances',function() for ent in pairs(attached) do release(ent) end end)
