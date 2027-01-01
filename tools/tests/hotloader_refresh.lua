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
-- The entities that draw, in the order they were made. An orphan is one that lives on without being anybody's.
local proxies,createClientside={},ents.CreateClientside
function ents.CreateClientside(class) local p=createClientside(class) proxies[#proxies+1]=p return p end
local function orphans()
 local left=0
 for _,p in ipairs(proxies) do
  local owner=p.MMDOwner
  if IsValid(p) and not (IsValid(owner) and owner.MMDHLVisual==p and live[owner.MMDHLClientInstance or 0]) then left=left+1 end
 end
 return left
end
-- The server beside this client: the add-on's own server half (carrier.lua, actors.lua) in an environment of its own. Under
-- an entity number a guest keeps what it was told last. What the server leaves unsaid of whoever has the number now still
-- holds from the one before.
local function server()
 local S=setmetatable({SERVER=true,CLIENT=false,FCVAR_NONE=0},{__index=function(_,name) return name:sub(1,6)=='CLASS_' and name or _G[name] end}) S._G=S
 local listeners,due,told,everybody,born={},{},{},{},3000
 S.hook={Add=function(name,id,fn) listeners[name]=listeners[name] or {} listeners[name][id]=fn end,Remove=noop,GetTable=function() return listeners end,
  Run=function(name,...) for _,fn in pairs(listeners[name] or {}) do fn(...) end end}
 S.timer={Simple=function(_,fn) due[#due+1]=fn end,Create=noop,Remove=noop}
 S.ents={GetAll=function() return everybody end,FindByClass=function() return {} end}
 game={SinglePlayer=function() return false end}
 function util.CRC() return '3450391041' end
 function table.Copy(from) local to={} for k,v in pairs(from or {}) do to[k]=v end return to end
 function E:GetNoDraw() return self.nodraw==true end
 E.GetPhysicsObjectCount=function(self) return self.class=='prop_ragdoll' and 18 or 1 end
 E.GetMaterial,E.SetColor,E.SetMaterial,E.SetFlexScale=noop,noop,noop,noop
 local key,asset=string.rep('b',32),string.rep('a',64)
 local person={key=key,asset=asset,model='models/mmd/'..key:sub(1,16)..'/body.mdl',materialGma='asset.gma',gma='carrier.gma',version=1,generator=1,morphs={},bones=rig.bones}
 mmdhl.rigs[key]=person mmdhl.sourceBlendMaterials[asset]={} mmdhl.shadowMaterials[asset]={}
 local function yes() return true end
 S.mmdhl={L=mmdhl.L,Localize=mmdhl.Localize,Decode=mmdhl.Decode,rigs={[key]=person},InCache=yes,MountPackage=yes,ClearAssetState=noop,ValidCollisionFlags=noop,
  CaptureMaterialState=noop,ApplyMaterialState=noop,native={GetCapabilities=function() return {rigVersion=1,rigGenerator=1} end}}
 for _,file in ipairs({'carrier','actors'}) do setfenv(assert(loadstring(glua(folder..'/'..file..'.lua'),'@server '..file)),S)() end
 -- Its entities: a networked value is heard of before it changes, and written down as it is sent.
 local T=setmetatable({},{__index=E}) T.__index=T
 local function says(ent,name,value)
  S.hook.Run('EntityNetworkedVarChanged',ent,name,ent.nw2[name],value)
  ent.nw2[name]=value ent.said[name]=(ent.said[name] or 0)+1
 end
 T.SetNW2String,T.SetNW2Bool,T.SetNW2Int,T.SetNW2Float,T.SetNW2Entity=says,says,says,says,says
 local function make(class,index)
  born=born+1
  local s=setmetatable({class=class,index=index,created=born,model=person.model,nw2={},said={},valid=true},T)
  everybody[#everybody+1]=s S.hook.Run('OnEntityCreated',s) return s
 end
 local W={}
 function W.npc(index)
  local s=make('npc_citizen',index)
  check(S.mmdhl.AttachNative(s,asset,{rigManifest=person}),'the server could not attach') s:SetNW2String('MMDHLRole','citizen')
  return s
 end
 -- CreateEntityRagdoll of whoever it is.
 function W.corpse(source,index) local s=make('prop_ragdoll',index) S.hook.Run('CreateEntityRagdoll',source,s) return s end
 function W.nodraw(s,on) s:SetNW2Bool('MMDHLNoDraw',on) s.nodraw=on end -- (persistence.lua)
 -- What sv_active.lua says of the two when a body stands in for an NPC, and when the NPC is itself again.
 function W.take(npc,index)
  local s=make('prop_ragdoll',index) s.MMDHLStandsIn=true
  S.mmdhl.InheritCorpse(npc,s) s:SetNW2Int('MMDHLNativeBodyCount',18)
  s:SetNW2Bool('MMDHLActiveDriven',true) s:SetNW2String('MMDHLActiveKind','npc') npc:SetNW2Bool('MMDHLActiveTaken',true)
  return s
 end
 function W.giveBack(npc,s)
  W.nodraw(npc,false) npc:SetNW2Bool('MMDHLActiveTaken',false)
  s:SetNW2Entity('MMDHLFormerActor',NULL) W.nodraw(s,true)
  npc:SetNW2Entity('MMDHLFormerActor',s) npc:SetNW2Int('MMDHLFormerGeneration',s.nw2.MMDHLGeneration)
  s:SetNW2Bool('MMDHLActiveDriven',false) s:SetNW2String('MMDHLActiveKind','')
 end
 function W.settle() while due[1] do local list=due due={} for _,fn in ipairs(list) do fn() end end end
 function W.remove(s)
  S.hook.Run('EntityRemoved',s,false) s.valid=false
  for i,o in ipairs(everybody) do if o==s then table.remove(everybody,i) break end end
  local g=s.guest event(g,false,true) g.valid=false
  for i,o in ipairs(all) do if o==g then table.remove(all,i) break end end
  passTime()
 end
 -- The guest's next packet.
 function W.send()
  for _,s in ipairs(everybody) do
   local g=s.guest
   if not g then
    g=spawn({class=s.class,index=s.index,created=s.created,model=s.model,nw2=table.Copy(told[s.index])}) s.guest=g
   end
   g.nodraw=s.nodraw
   for name,value in pairs(s.nw2) do
    if type(value)=='table' then value=value.guest or NULL end
    if g.nw2[name]~=value then networked(g,name,value) end
   end
   told[s.index]=g.nw2
  end
 end
 function W.frames(n) for _=1,n or 1 do picture() passTime() end end
 function W.world(s) local handle=s.guest.MMDHLClientInstance return handle and live[handle] and not mmdhl.PresentationSuppressed(s.guest) and handle or nil end
 return W
end
local e=actor(170,2914,7,(scenario=='handoff' or scenario=='transferred_proxy') and 'npc_citizen' or 'prop_ragdoll')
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
elseif scenario=='think_first' or scenario=='draw_first' then
 -- The game runs Think before PreRender, and a view can be drawn outside that order. Somebody else may be in the slot by
 -- then: the old world and its proxy go first, with and without the Lua field of the proxy, which a refresh can take too.
 local thinks=scenario=='think_first'
 mmdhl.rigs.id3={key='id3',asset='other',model=model,materialGma='asset.gma',bones=rig.bones}
 mmdhl.sourceBlendMaterials.other={} mmdhl.shadowMaterials.other={}
 for _,cache in ipairs({mmdhl.sourceMaterials,mmdhl.depthMaterials}) do cache.actor={} cache.other={} end
 render={SuppressEngineLighting=noop,SetLightingOrigin=noop,ResetModelLighting=noop,SetLocalModelLights=noop,RenderFlashlights=noop,
  GetColorModulation=function() return 1,1,1 end,GetBlend=function() return 1 end,SetColorModulation=noop,SetBlend=noop}
 function E:GetColor() return {r=255,g=255,b=255,a=255} end
 function E:GetMaterial() return '' end
 mmdhl.LightingOrigin=Vector
 local assetOf,wrong,draws,old={[h]='actor'},{},0
 local create,bounds,register=n.CreateInstance,n.GetBoundsValues,n.RegisterSourceShadow
 n.CreateInstance=function(id) local world=create(id) assetOf[world]=id return world end
 local function asked(world,what) if world==old then wrong[#wrong+1]=what..' the old world of '..assetOf[world]..' for '..mmdhl.GetAsset(e) end end
 n.GetBoundsValues=function(world) asked(world,'measured') return bounds(world) end
 n.RegisterSourceShadow=function(i,world,...) asked(world,'registered') return register(i,world,...) end
 n.SetupSourceLighting=function() return true end
 n.SetInstanceMaterials=function(world) asked(world,'dressed') return true end
 n.DrawInstance=function(world) asked(world,'drew') draws=draws+1 end
 local function first() if thinks then mmdhl.UpdateNativeVisuals(true) else mmdhl.DrawCarrier(e,false,0) end end
 -- The same character goes on with all it had, whichever comes first.
 event(e,true,true) e.MMDHLVisual=nil returnToView(e) step() first()
 check(e.MMDHLClientInstance==h and live[h] and not proxy.invisible and draws==(thinks and 0 or 1),'an unchanged character lost its world')
 picture() passTime()
 check(e.MMDHLClientInstance==h and made==1 and e.MMDHLVisual==proxy and IsValid(proxy) and shadow[170]==h and orphans()==0,'an unchanged character was made anew')
 for round,kind in ipairs({'asset','rig','generation','creation','model'}) do
  local stale=e.MMDHLVisual old=e.MMDHLClientInstance
  check(live[old] and IsValid(stale),kind..': nobody to replace')
  event(e,true,round%2==0)
  if round%2==0 then e.MMDHLVisual=nil end
  if kind=='asset' then networked(e,'MMDHLAsset','other') networked(e,'MMDHLRig','id3')
  elseif kind=='rig' then networked(e,'MMDHLAsset','actor') networked(e,'MMDHLRig','id2')
  elseif kind=='generation' then networked(e,'MMDHLGeneration',8)
  elseif kind=='creation' then e.created=2915
  else e.model='models/changed.mdl' end
  returnToView(e) step() draws=0 first()
  check(#wrong==0,kind..': '..table.concat(wrong,', '))
  check(not live[old] and stale.invisible and not e.MMDHLVisual and not e.MMDHLClientInstance and draws==0,kind..': the old world or its proxy is still there')
  passTime() check(not IsValid(stale),kind..': the old proxy stays')
  picture() passTime()
  if kind~='model' then
   local world=e.MMDHLClientInstance
   check(world and world~=old and live[world] and shadow[170]==world and IsValid(e.MMDHLVisual),kind..': the new occupant has no world')
  end
  check(#wrong==0 and orphans()==0,kind..': afterwards '..table.concat(wrong,', ')..' '..orphans()..' orphans')
 end
elseif scenario=='readopted_proxy' then
 -- Read again while the game runs, the add-on has no record of the worlds there are. They go on, each with its one proxy.
 run(folder..'/instances.lua')
 picture() passTime()
 check(e.MMDHLClientInstance==h and made==1 and e.MMDHLVisual==proxy and orphans()==0,'a world or its proxy did not go on')
 event(e,true,true) e.MMDHLVisual=nil returnToView(e) picture() passTime()
 check(orphans()==0,orphans()..' orphans after a record was made anew')
 check(IsValid(proxy) and e.MMDHLVisual==proxy and proxy.MMDOwner==e and not proxy.invisible and #proxies==1,'the proxy in use did not survive')
 -- Another one takes its place, told of or found at the entity when its record is made anew: the one before goes.
 local function second() local p=ents.CreateClientside('mmdhl_native_visual') p.MMDOwner=e e.MMDHLVisual=p return p end
 run(folder..'/instances.lua')
 picture()
 local other=second()
 check(mmdhl.OwnPresentationProxy(e,other),'a new proxy was refused')
 passTime()
 check(orphans()==0,orphans()..' orphans after another proxy was adopted')
 check(IsValid(other) and e.MMDHLVisual==other and not IsValid(proxy),'the wrong proxy went')
 local own
 for i=1,60 do local name,value=debug.getupvalue(mmdhl.AttachPresentation,i) if name=='own' then own=value end end
 local third=second()
 own(e,h,'actor',rig)
 passTime()
 check(orphans()==0,orphans()..' orphans after a record was made with another proxy')
 check(IsValid(third) and e.MMDHLVisual==third and not IsValid(other),'the wrong proxy went with the record')
 clean(e)
 check(orphans()==0 and not IsValid(third) and not next(live),'something is left')
elseif scenario=='transferred_proxy' then
 -- An NPC gives its world to a body. Of the proxies the two have the world keeps one: the NPC's, wherever it is known, else
 -- the next Think makes it. Nobody's are left.
 for round,case in ipairs({
  {'both have a world and a proxy',world=true},
  {'the field of the NPC is lost',world=true,lost=true},
  {'a leftover at the body',leftover=true},
  {'a leftover at the body, the field of the NPC is lost',leftover=true,lost=true},
  {'a leftover at the body, the NPC has none yet',leftover=true,none=true}}) do
  local why=case[1]
  local npc=round==1 and e or actor(170+10*round,2914+round,100+round,'npc_citizen')
  if case.none then step() mmdhl.UpdateClientInstances() else picture() end
  local world,drawing=npc.MMDHLClientInstance,npc.MMDHLVisual
  check(live[world] and IsValid(drawing)==not case.none,why..': fixture')
  local body=actor(171+10*round,3000+round,200+round)
  if case.world then picture() check(live[body.MMDHLClientInstance] and IsValid(body.MMDHLVisual),why..': fixture') end
  if case.leftover then local p=ents.CreateClientside('mmdhl_native_visual') p.MMDOwner=body body.MMDHLVisual=p end
  local before=body.MMDHLVisual
  npc.nw2.MMDHLActiveTaken=true
  body.nw2.MMDHLActiveKind='npc' body.nw2.MMDHLFormerActor=npc body.nw2.MMDHLFormerGeneration=npc.nw2.MMDHLGeneration
  if case.lost then npc.MMDHLVisual=nil end
  check(mmdhl.TransferPresentation(npc,body),why..': no transfer')
  passTime()
  check(orphans()==0,why..': '..orphans()..' orphans')
  check(body.MMDHLClientInstance==world and live[world] and not npc.MMDHLClientInstance and not IsValid(before),why..': the wrong world or proxy')
  if drawing then check(IsValid(drawing) and body.MMDHLVisual==drawing and drawing.MMDOwner==body and not drawing.invisible,why..': the proxy in use did not survive') end
  picture() passTime()
  check(orphans()==0 and IsValid(body.MMDHLVisual) and body.MMDHLVisual.MMDOwner==body,why..': no proxy afterwards')
  clean(body) npc.nw2.MMDHLNoDraw=true clean(npc)
  check(orphans()==0 and not next(live),why..': something is left')
 end
elseif scenario=='reused_npc' then
 -- Something makes a ragdoll of a living citizen and takes it away again. A new citizen of the same model gets its entity
 -- number: under that the guest still has the living one as whose model this is, with the right life.
 clean(e)
 local W=server()
 for round,when in ipairs({'with all that is said of it','a packet before the server has settled who it is'}) do
  local living=W.npc(80*round) W.settle() W.send() W.frames()
  check(W.world(living),'fixture: a citizen')
  local doll=W.corpse(living,80*round+1) W.settle() W.send() W.frames()
  check(W.world(doll) and not W.world(living),'fixture: its ragdoll shows it')
  W.remove(doll) W.frames(30)
  local own=W.world(living) check(own,'fixture: drawn by itself again')
  local fresh=W.npc(80*round+1)
  if round==2 then
   W.send() check(fresh.guest.nw2.MMDHLFormerActor==living.guest and fresh.guest.nw2.MMDHLFormerGeneration==living.nw2.MMDHLGeneration,'fixture: what the slot says')
   W.frames(3) check(W.world(living)==own,when..': the new citizen took the world of the living one')
  end
  W.settle() W.send() W.frames(3)
  check(W.world(living)==own,when..': the new citizen took the world of the living one')
  check(W.world(fresh) and W.world(fresh)~=own,when..': the new citizen is not drawn')
  for name,value in pairs({MMDHLActiveDriven=false,MMDHLActiveKind='',MMDHLFormerActor=NULL,MMDHLFormerGeneration=0,MMDHLActiveTaken=false}) do
   check(fresh.nw2[name]==value and fresh.guest.nw2[name]==value and fresh.said[name]==1,when..': the new citizen left '..name..' unsaid')
  end
  -- Taken over and given back it names its body, and nothing neutral is said over that.
  local body=W.take(fresh,80*round+2) W.settle() W.send() W.frames(3)
  check(W.world(body) and not W.world(fresh),when..': its body does not show it')
  W.giveBack(fresh,body) W.settle() W.send() W.frames(3)
  check(W.world(fresh) and fresh.nw2.MMDHLFormerActor==body and fresh.nw2.MMDHLFormerGeneration==body.nw2.MMDHLGeneration,when..': it lost the body its model comes back from')
  W.remove(body) W.frames(30) check(W.world(fresh) and W.world(living)==own,when..': somebody is not drawn in the end')
 end
elseif scenario=='reused_body' then
 -- A body that gave its NPC back goes hidden. Whoever gets its entity number without AttachNative, the next body and a
 -- corpse, has to say that it is shown.
 clean(e)
 local W=server()
 local npc=W.npc(80) W.settle() W.send() W.frames()
 local first=W.take(npc,91) W.settle() W.send() W.frames(3)
 check(W.world(first),'fixture: the first body')
 for _,what in ipairs({'body','corpse'}) do
  W.giveBack(npc,first) W.settle() W.send() W.frames(3)
  check(W.world(npc) and first.guest.nw2.MMDHLNoDraw==true,'fixture: itself again, and its body hidden')
  W.remove(first) W.frames(30)
  local nextOne=what=='body' and W.take(npc,91) or W.corpse(npc,91)
  W.settle() W.send()
  check(nextOne.nw2.MMDHLNoDraw==false and nextOne.guest.nw2.MMDHLNoDraw==false,'the new '..what..' is not said to be shown')
  W.frames(3)
  check(W.world(nextOne) and not W.world(npc),'the new '..what..' is not drawn')
  local corpse=what=='corpse'
  check(nextOne.nw2.MMDHLFormerActor==npc and nextOne.nw2.MMDHLFormerGeneration==npc.nw2.MMDHLGeneration,'the new '..what..' lost whom it comes from')
  check(nextOne.nw2.MMDHLActiveDriven==not corpse and nextOne.nw2.MMDHLActiveKind==(corpse and '' or 'npc'),'the new '..what..' has the wrong controller')
  first=nextOne
 end
end
print('PASS '..scenario)
