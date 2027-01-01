-- Use the idle fixture's normal simulated client and actual render hooks.
-- Source's DoDieFunction has only the entity, even on a full update.
local function die(e)
 for _,f in pairs(e.removes or {}) do f(e) end
end
function E:CallOnRemove(name,fn) self.removes=self.removes or {} self.removes[name]=fn end
function ClientsideModel() return NULL end
function E:GetCreationID() return self.created end
function E:GetTable() return self end
function Entity(index)
 for _,entry in ipairs(all) do if IsValid(entry) and entry.index==index then return entry end end
 return NULL
end
function E:IsDormant() return self.dormant==true end
function E:LookupBone() return 0 end
function E:GetColor() return {a=255} end
function E:Remove() self.valid=false self.removed=(self.removed or 0)+1 end
function E:SetNoDraw(value) self.invisible=value end
function E:CreateShadow() self.shadows=(self.shadows or 0)+1 end
E.SetPos,E.Spawn,E.SetRenderBoundsWS,E.MarkShadowAsDirty,E.InvalidateBoneCache=noop,noop,noop,noop,noop
function V:Length() return math.sqrt(self.x*self.x+self.y*self.y+self.z*self.z) end
local model='models/mmd/0000000000000001/actor.mdl'
local rig={key='id1',asset='actor',model=model,materialGma='asset.gma',bones={{name='hip'}}}
local function actor(index,created,generation,class)
 return spawn({class=class or 'prop_ragdoll',index=index,created=created,model=model,
  nw2={MMDHLAsset='actor',MMDHLRig='id1',MMDHLGeneration=generation,MMDHLLifeChoice=4874}})
end
local n=mmdhl.native
local made,freed,live,shadow,changed,gone=0,0,{},{},0,0
n.AssetInfo=function() return {materials={}} end
n.RequestAsset=noop
n.RequestRig=function() return true end
n.CreateInstance=function() made=made+1 live[made]=true return made end
n.DestroyInstance=function(h) check(live[h],'double destroy') live[h]=nil freed=freed+1 end
n.RebindSourceEntity=function(h) return live[h] or false end
n.RemoveSourceShadow=function(i) shadow[i]=nil end
n.RegisterSourceShadow=function(i,h)
 check(not shadow[i] or shadow[i]==h,'registered over a different live renderable')
 shadow[i]=h return true
end
n.GetBoundsValues=function() return -1,-1,-1,1,1,1,4 end
CreateClientConVar('r_shadows','1')
mmdhl.GetGlobalSettings=function() return {collisionFlags=7} end
mmdhl.RenderAvailable=function() return true end
mmdhl.MountPackage=function() return true end
mmdhl.MarkTeleport=noop
mmdhl.rigs.id1=rig
mmdhl.rigs.id2={key='id2',asset='actor',model=model,materialGma='asset.gma',bones=rig.bones}
mmdhl.sourceBlendMaterials.actor={}
mmdhl.shadowMaterials.actor={}
run(folder..'/instances.lua')
hook.Add('MMDHLCharacterChanged','test',function() changed=changed+1 end)
hook.Add('MMDHLCharacterGone','test',function() gone=gone+1 end)
local function picture()
 step()
 mmdhl.UpdateClientInstances()
 for _,e in ipairs(mmdhl.Entities()) do e.MMDPresentationFrame=frame end
 mmdhl.shadowMaterials.actor={}
 mmdhl.UpdateNativeVisuals(true)
end
local function event(e,full,engineFirst)
 if engineFirst then die(e) end
 hook.Run('EntityRemoved',e,full)
 if not engineFirst then die(e) end
end
local function returnToView(e)
 e.dormant=true
 hook.Run('NotifyShouldTransmit',e,true)
 e.dormant=false
end
local function clean(e)
 event(e,false,true)
 e.valid=false
 passTime() picture()
end
local e=actor(170,2914,7,scenario=='handoff' and 'npc_citizen' or 'prop_ragdoll')
picture()
local h,proxy,who=e.MMDHLClientInstance,e.MMDHLVisual,mmdhl.Characters()[e]
check(h and IsValid(proxy) and who and who.instance==h and shadow[170]==h,'initial presentation')
if scenario=='refresh' then
 local morphs=e.MMDHLClientMorphs
 nlengineguard={SourceShadersV1=noop}
 local remix=false
 n.RenderStats=function() return {fixedFunctionRemix=remix} end
 for i=1,4 do
  local shadowCallback=e.removes['MMDHL.NativeShadowRemove']
  remix=i%2==0
  local useShadow=not remix or i==4
  GetConVar('r_shadows'):SetBool(useShadow)
  if not remix then hook.Run('NativeLoaderRendererChanged',false) end
  hook.Run('NativeLoaderShaderChanged',not remix)
  if remix then hook.Run('NativeLoaderRendererChanged',true) end
  mmdhl.sourceBlendMaterials.actor={} mmdhl.shadowMaterials.actor={}
  event(e,true,i%2==1)
  if i>1 then e.MMDHLVisual=nil end
  if i==3 then mmdhl.UpdateNativeVisuals(true) end
  returnToView(e) picture() passTime()
  shadowCallback(e)
  check(e.MMDHLClientInstance==h and live[h] and made==1 and freed==0,'a full update replaced the world')
  check(e.MMDHLVisual==proxy and IsValid(proxy) and proxy.MMDOwner==e,'a full update replaced the proxy')
  check(mmdhl.Characters()[e]==who and who.instance==h and changed==0 and gone==0,'false character transition')
  check(e.MMDHLClientMorphs==morphs and shadow[170]==(useShadow and h or nil),'missed morph or shadow registration')
 end
 clean(e)
 check(freed==1 and not next(live) and not next(shadow) and not mmdhl.HasClientInstances() and not IsValid(proxy),'true removal')
elseif scenario=='removed' then
 event(e,true,false)
 check(live[h] and IsValid(proxy),'premature destruction')
 e.valid=false
 passTime() passTime()
 check(freed==1 and not next(live) and not IsValid(proxy),'lost entity retained without a render')
 check(not mmdhl.Characters()[e] and gone==1 and not mmdhl.HasClientInstances(),'idle client retained the old character')
 local again=actor(170,2915,8)
 picture()
 local current=again.MMDHLClientInstance
 event(again,true,true)
 hook.Run('PostCleanupMap') hook.Run('ShutDown') passTime() passTime()
 check(not next(live) and freed==2 and not live[current] and not mmdhl.HasClientInstances(),'cleanup left an instance')
elseif scenario=='invalid_return' or scenario=='expired_return' then
 local teleports,bounds=0,0
 mmdhl.MarkTeleport=function(ent)
  if not live[ent.MMDHLClientInstance] then teleports=teleports+1 end
 end
 local get=n.GetBoundsValues
 n.GetBoundsValues=function(handle)
  if not live[handle] then bounds=bounds+1 end
  return get(handle)
 end
 if scenario=='invalid_return' then
  e.valid=false hook.Run('EntityRemoved',e,true)
 else
  event(e,true,true) e.valid=false passTime() passTime()
 end
 check(freed==1 and not live[h],'invalid owner retained the native resource')
 -- The same Lua storage can return before a new network notification.
 e.valid=true
 mmdhl.UpdateNativeVisuals(true)
 returnToView(e) picture() passTime()
 check(teleports==0 and bounds==0,'used a destroyed handle on return')
 check(made==2 and e.MMDHLClientInstance~=h and live[e.MMDHLClientInstance],'adopted a stale handle')
 check(not IsValid(proxy) and IsValid(e.MMDHLVisual),'reused a retired proxy')
 clean(e)
 check(freed==2 and not next(live) and not next(shadow),'late return cleanup')
elseif scenario=='replacement_fields' then
 -- The old entity's captured storage may have been reassigned already.
 local replacement=actor(171,2917,8)
 picture()
 local fresh,drawn=replacement.MMDHLClientInstance,replacement.MMDHLVisual
 e.MMDHLClientInstance,e.MMDHLAttachmentKey,e.MMDHLVisual=fresh,'id1:8',drawn
 e.valid=false hook.Run('EntityRemoved',e,true)
 passTime() passTime()
 check(freed==1 and not live[h] and live[fresh] and not IsValid(proxy),'old attachment survived')
 check(e.MMDHLClientInstance==fresh and e.MMDHLAttachmentKey=='id1:8' and e.MMDHLVisual==drawn and IsValid(drawn),'retirement erased a replacement')
 clean(replacement)
elseif scenario=='replaced' then
 local stale=e.removes['MMDHL.NativeShadowRemove']
 event(e,true,true)
 e.valid=false
 local other=actor(170,2915,8)
 check(mmdhl.AttachPresentation(other),'new occupant')
 mmdhl.UpdateNativeVisuals(true)
 local newer=other.MMDHLClientInstance
 check(newer and newer~=h and shadow[170]==newer,'replacement shadow not registered')
 passTime() passTime()
 stale(e)
 check(not live[h] and shadow[170]==newer and live[newer] and IsValid(other.MMDHLVisual),'old cleanup affected the new occupant')
 check(not IsValid(proxy) and not mmdhl.Characters()[e],'old owner survived')
 clean(other)
elseif scenario=='late_shadow' then
 local stale=e.removes['MMDHL.NativeShadowRemove']
 e.valid=false
 for i,old in ipairs(all) do if old==e then table.remove(all,i) break end end
 local other=actor(170,2916,7)
 step() check(mmdhl.AttachPresentation(other),'direct replacement')
 other.MMDPresentationFrame=frame
 mmdhl.UpdateNativeVisuals(true)
 local newer=other.MMDHLClientInstance
 hook.Run('EntityRemoved',e,false) stale(e) passTime()
 check(not live[h] and shadow[170]==newer and newer~=h,'late shadow cleanup removed the new registration')
 clean(other)
elseif scenario=='lost_table' then
 for i,obj in ipairs(all) do if obj==e then table.remove(all,i) break end end
 spawn({index=170,created=2915,class='prop_physics'})
 for field in pairs(e) do e[field]=nil end
 e.valid=false
 setmetatable(e,{__index=function(_,k) error('retired entity read '..k) end})
 hook.Run('EntityRemoved',e,false)
 passTime() passTime() picture()
 check(not next(live) and not IsValid(proxy) and not shadow[170] and not mmdhl.Characters()[e],'retired resources survived')
elseif scenario=='away' then
 event(e,true,true)
 hook.Run('NotifyShouldTransmit',e,false) e.dormant=true
 passTime() passTime()
 check(live[h] and IsValid(proxy) and mmdhl.Characters()[e]==who,'a valid dormant carrier lost its world')
 returnToView(e) picture()
 check(e.MMDHLClientInstance==h and e.MMDHLVisual==proxy and changed==0 and gone==0,'re-entry changed the owner')
 hook.Run('NotifyShouldTransmit',e,false) e.dormant=true
 picture() step(61) picture() passTime()
 check(not live[h] and not IsValid(proxy) and gone==1,'normal out-of-view limit did not apply')
elseif scenario=='same_frame' then
 check(mmdhl.GetRig(e)==rig and mmdhl.GetAsset(e)=='actor','warm identity')
 event(e,true,true) networked(e,'MMDHLRig','id2') returnToView(e)
 mmdhl.UpdateClientInstances()
 check(e.MMDHLAttachmentKey=='id2:7' and not live[h],'old rig used in the same frame')
 local current=e.MMDHLClientInstance
 event(e,true,false) networked(e,'MMDHLAsset','different') returnToView(e)
 local other=actor(171,2916,8)
 other.nw2.MMDHLFormerActor=e other.nw2.MMDHLFormerGeneration=7
 check(not mmdhl.TransferPresentation(e,other),'changed asset gave away the previous world')
 mmdhl.UpdateClientInstances()
 check(not live[current] and not e.MMDHLClientInstance and other.MMDHLClientInstance~=current,'inconsistent asset reused its old rig')
 picture() passTime()
 check(not e.MMDHLClientInstance and not mmdhl.Characters()[e],'inconsistent asset was attached on retry')
elseif scenario=='binding' then
 for _,kind in ipairs({'generation','creation','rig','model'}) do
  local old=e.MMDHLClientInstance
  event(e,true,true)
  if kind=='generation' then e.nw2.MMDHLGeneration=8
  elseif kind=='creation' then e.created=2915
  elseif kind=='rig' then e.nw2.MMDHLRig='id2'
  else e.model='models/changed.mdl' end
  returnToView(e) picture() passTime()
  check(not live[old],'reused a different '..kind)
 end
elseif scenario=='handoff' then
 event(e,true,true)
 local body=actor(171,2916,8)
 e.nw2.MMDHLActiveTaken=true
 body.nw2.MMDHLActiveKind='npc' body.nw2.MMDHLFormerActor=e body.nw2.MMDHLFormerGeneration=7
 picture() passTime()
 check(body.MMDHLClientInstance==h and proxy.MMDOwner==body and IsValid(proxy),'NPC to carrier')
 event(body,true,false) body.MMDHLVisual=nil returnToView(body) picture() passTime()
 check(body.MMDHLClientInstance==h and proxy.MMDOwner==body and IsValid(proxy),'refreshed carrier')
 e.nw2.MMDHLActiveTaken=false e.nw2.MMDHLFormerActor=body e.nw2.MMDHLFormerGeneration=8
 body.nw2.MMDHLNoDraw=true body.nw2.MMDHLFormerActor=nil body.nw2.MMDHLActiveKind=''
 picture() clean(body)
 check(e.MMDHLClientInstance==h and live[h] and IsValid(proxy) and proxy.MMDOwner==e,'handback lost its proxy')
 clean(e)
 check(freed==1 and not next(live) and not IsValid(proxy),'final owner did not release')
end
print('PASS '..scenario)
