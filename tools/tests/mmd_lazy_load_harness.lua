-- R13-A: the shipped readiness, registration, persistence and sharing Lua under LuaJIT, with
-- disk, mounts, precache and entities instrumented. One scenario per run; prints PASS <scenario>.
local selected,source,scenario=unpack(arg)
local realm=scenario:match('^client') and 'client' or 'server'
SERVER,CLIENT=realm=='server',realm=='client'
local function noop() end
local function eq(a,b,why) assert(a==b,(why or '')..' '..tostring(a)..' ~= '..tostring(b)) end
for i,name in ipairs({'CLASS_COMBINE','CLASS_COMBINE_GUNSHIP','CLASS_COMBINE_HUNTER','CLASS_METROPOLICE','CLASS_MANHACK','CLASS_SCANNER','CLASS_STALKER','CLASS_PROTOSNIPER','CLASS_MILITARY','CLASS_PLAYER_ALLY','CLASS_PLAYER_ALLY_VITAL','CLASS_CITIZEN_PASSIVE','CLASS_CITIZEN_REBEL','CLASS_VORTIGAUNT','CLASS_HACKED_ROLLERMINE'}) do _G[name]=i end
function istable(v) return type(v)=='table' end
function isstring(v) return type(v)=='string' end
function isnumber(v) return type(v)=='number' end
function isbool(v) return type(v)=='boolean' end
function isfunction(v) return type(v)=='function' end
function isvector() return false end function isangle() return false end
function IsValid(v) return istable(v) and not v.removed and v.valid~=false end
function Vector(...) return {...} end
function Angle(...) return {...} end
function Color(...) return {...} end
FCVAR_NONE,FCVAR_ARCHIVE=0,128
local clock=1000
function RealTime() return clock end function CurTime() return clock end function SysTime() return clock end
local now=1800000000
os.time=function() return now end
function ErrorNoHalt(text) error(text) end
local printed={}
function MsgN(...) printed[#printed+1]=table.concat({...}) end
function table.Copy(value)
 if not istable(value) then return value end
 local copy={} for k,v in pairs(value) do copy[k]=table.Copy(v) end return copy
end
function table.GetKeys(t) local out={} for k in pairs(t) do out[#out+1]=k end return out end
function table.Count(t) local n=0 for _ in pairs(t) do n=n+1 end return n end
function math.Clamp(v,a,b) return math.max(a,math.min(v,b)) end
local hooks,timers,named={}, {}, {}
hook={Add=function(event,key,fn) hooks[event]=hooks[event] or {} hooks[event][key]=fn end,
 Run=function(event,...) for _,fn in pairs(hooks[event] or {}) do fn(...) end end,Remove=noop}
timer={Simple=function(_,fn) timers[#timers+1]=fn end,
 Create=function(name,_,_,fn) named[name]=fn end,Remove=function(name) named[name]=nil end,
 Exists=function(name) return named[name]~=nil end}
local function tick()
 local pending=timers timers={} for _,fn in ipairs(pending) do fn() end
 local due=named named={} for _,fn in pairs(due) do fn() end
end
-- Disk: JSON files hold tables (util.JSONToTable copies them), other files true.
local disk,times,sizes={}, {}, {}
local visible,mountedArchives,precache,mounts,precaches={}, {}, {}, {}, {}
local carrierModels={} -- carrier archive -> the model it provides
local function writes() local n=0 for _ in pairs(disk) do n=n+1 end return n end
file={Read=function(p) return disk[p] end,
 Exists=function(p,where) if where=='GAME' then return visible[p]==true end return disk[p]~=nil end,
 Write=function(p,v) disk[p]=v end,CreateDir=noop,Delete=function(p) disk[p]=nil end,
 Rename=function(a,b) disk[b]=disk[a] disk[a]=nil end,
 Time=function(p) return times[p] or 0 end,Size=function(p) return disk[p]~=nil and (sizes[p] or 0) or -1 end,
 Find=function(pattern,where)
  local folder=pattern:match('^(.*/)%*%.mdl$') local out={}
  for model in pairs(visible) do if folder and model:sub(1,#folder)==folder then out[#out+1]=model:sub(#folder+1) end end
  return out
 end}
util={JSONToTable=function(v) return istable(v) and table.Copy(v) or nil end,
 TableToJSON=function(v) return table.Copy(v) end,AddNetworkString=noop,
 PrecacheModel=function(p) assert(visible[p],'precache before mount: '..tostring(p)) precache[p]=true precaches[#precaches+1]=p end,
 IsValidModel=function(p) return precache[p]==true end,NetworkStringToID=function() return 1 end}
game={SinglePlayer=function() return true end,IsDedicated=function() return false end,
 MountGMA=function(path)
  mounts[#mounts+1]=path
  local model=carrierModels[path]
  if model then visible[model]=true return true,{model} end
  local asset=path:match('assets/(%x+)/materials%-v5%.gma$')
  if asset then mountedArchives[asset]=true visible['materials/mmd/'..asset:sub(1,16)..'/a.vmt']=true return true,{'materials/mmd/'..asset:sub(1,16)..'/a.vmt'} end
  return false
 end}
local lists,players,hands={}, {}, {}
list={GetForEdit=function(kind) lists[kind]=lists[kind] or {} return lists[kind] end,Get=function() return {} end}
function list.Set(kind,key,value) list.GetForEdit(kind)[key]=value end
local function npcEntry(r) return list.GetForEdit('NPC')['mmd_'..r.key:sub(1,16)] end
function ClientsideModel(model) return {model=model} end
function ClientsideRagdoll(model) return {model=model} end
player_manager={AddValidModel=function(key,model) players[key]=model end,AddValidHands=function(key,model) hands[key]=model end,
 RemoveValidModel=function(key) players[key]=nil end,AllValidModels=function() return players end}
local received={}
local reads={}
net={Receive=function(name,fn) received[name]=fn end,Start=noop,WriteString=noop,WriteUInt=noop,WriteBool=noop,
 WriteData=noop,SendToServer=noop,Send=noop,Broadcast=noop,ReadString=function() return table.remove(reads,1) end}
duplicator={CopyEntTable=noop,CreateEntityFromTable=function(_,data)
 local ent=ents.Create(data.Class) ent:SetModel(data.Model) return ent
end,DoGeneric=noop,RegisterEntityModifier=noop,
 StoreEntityModifier=noop,ClearEntityModifier=noop}
undo={Create=noop,AddEntity=noop,SetPlayer=noop,Finish=noop}
gamemode={Call=noop} player={GetAll=function() return {} end}
local convars={}
function CreateConVar(name,value) local c={name=name,value=tonumber(value)} function c:GetInt() return self.value end convars[name]=c return c end
local changes={}
cvars={AddChangeCallback=function(name,fn) changes[name]=fn end}
local function setConVar(name,value) convars[name].value=value if changes[name] then changes[name]() end end
local host=true
function LocalPlayer() return {valid=true,IsListenServerHost=function() return host end} end
local E={} E.__index=E
function FindMetaTable() return E end
function E:SetModel(p) self.model=p end
function E:GetModel() return self.model end
function E:GetClass() return self.class end
function E:IsRagdoll() return self.class=='prop_ragdoll' end
function E:IsPlayer() return self.class=='player' end
function E:EntIndex() return 1 end
function E:GetNW2String(k,d) return self[k] or d end function E:SetNW2String(k,v) self[k]=v end
function E:GetNW2Int(k,d) return self[k] or d end function E:SetNW2Int(k,v) self[k]=v end
function E:SetNW2Bool() end function E:GetNoDraw() return false end
function E:Remove() self.removed=true end
local created={}
ents={Create=function(class) local e=setmetatable({class=class},E) created[#created+1]=e return e end,GetAll=function() return created end}
-- Fixture library: four characters; the second also has a player model with arms.
local function hex(c,n) return string.rep(c,n) end
local assets={hex('1',64),hex('2',64),hex('3',64),hex('4',64)}
local rigs={}
local function rig(asset,keyChar,role)
 local key=hex(keyChar,32)
 local r={version=3,generator=31,key=key,asset=asset,role=role,name='Character '..keyChar,model='models/mmd/'..key:sub(1,16)..'/c.mdl',
  scale=40,mass=60,morphs={},materials={},animation={profile=role..'_female'},materialGma='data/mmd_hotloader/assets/'..asset..'/materials-v5.gma'}
 disk['mmd_hotloader/rigs/'..key..'/rig.json']=table.Copy(r)
 disk['mmd_hotloader/rigs/'..key..'/carrier.gma']=true
 disk['mmd_hotloader/names/rigs/'..key:sub(1,16)..'.json']={id=key}
 carrierModels['data/mmd_hotloader/rigs/'..key..'/carrier.gma']=r.model
 rigs[keyChar]=r
 return r
end
local approved={version=1,assets={},rigs={},props={}}
for i,asset in ipairs(assets) do
 disk['mmd_hotloader/assets/'..asset..'/manifest.json']={name='Character '..i}
 disk['mmd_hotloader/assets/'..asset..'/materials-v5.gma']=true
 sizes['mmd_hotloader/assets/'..asset..'/materials-v5.gma']=({500,700,4000,300})[i]*1048576
 approved.assets[asset]={name='Character '..i,approvedBy='singleplayer'}
end
local npcs={rig(assets[1],'a','citizen'),rig(assets[2],'b','citizen'),rig(assets[3],'c','citizen'),rig(assets[4],'d','combine')}
local player=rig(assets[2],'e','player') local arms=rig(assets[2],'f','arms')
for _,r in ipairs(npcs) do approved.rigs[r.key]={asset=r.asset,role=r.role} end
approved.rigs[player.key]={asset=player.asset,role='player',arms=arms.key}
approved.rigs[arms.key]={asset=arms.asset,role='arms'}
disk['mmd_hotloader/approved.json']=approved
-- Last uses: asset 3 newest (but its archive is large), then 2, then 1; 4 never.
disk['mmd_hotloader/recent.json']={version=1,uses={{assets[3],now-10},{assets[2],now-20},{assets[1],now-30}}}
mmdhl={native={GetCapabilities=function() return {rigGenerator=31,rigGeneratorMin=30,rigVersion=3} end,
 GetMountablePackage=function(relative) if disk['mmd_hotloader/'..relative] then return 'data/mmd_hotloader/'..relative end return nil,'missing' end},
 L=function(v) return v end,Localize=function(v) return v end,
 Decode=function(v,err) if v==nil then return nil,err end return v end,
 I18n={Token=function(v) return v end}}
dofile(selected) -- the MountPackage, RememberRig/ForgetAssetRigs and GetRigForModel production slices
local function load(path) dofile(source..'/'..path) end
local engine={SetModel=E.SetModel,PrecacheModel=util.PrecacheModel,IsValidModel=util.IsValidModel}
local function loadRealm()
 load('actors.lua') -- with the ready set (mmdhl.readiness)
 load('persistence.lua')
 if SERVER then load('sharing.lua') end
 -- Binding (native attachment, appearance) is covered elsewhere; readiness is the boundary here.
 mmdhl.BindEntity=function() return true end
end
loadRealm()
-- Another start of the game or another map: every Lua file from nothing, the engine's own functions back, on this disk.
local function restart()
 for k in pairs(precache) do precache[k]=nil end for k in pairs(visible) do visible[k]=nil end
 for k in pairs(hooks) do hooks[k]=nil end for k in pairs(named) do named[k]=nil end
 lists={} players={} hands={} created={}
 E.SetModel,util.PrecacheModel,util.IsValidModel=engine.SetModel,engine.PrecacheModel,engine.IsValidModel
 mmdhl={native=mmdhl.native,L=mmdhl.L,Localize=mmdhl.Localize,Decode=mmdhl.Decode,I18n=mmdhl.I18n}
 mmdhl.CacheSize=function(p) return file.Size('mmd_hotloader/'..p) end -- (newer natives tell a file's size)
 dofile(selected) loadRealm()
end
-- Each rig.json decoded, and how many whole manifests the Hotloader holds on to.
local decodes=0
do local decode=util.JSONToTable util.JSONToTable=function(v) if istable(v) and v.key and v.generator then decodes=decodes+1 end return decode(v) end end
local function held() collectgarbage() collectgarbage() return table.Count(mmdhl.rigs),table.Count(mmdhl.rigsByModel) end
local RigIndex='mmd_hotloader/rig_index.json'
local function precached(model) return precache[model]==true end
local function mounted(model) return visible[model]==true end
local function restore() hooks.InitPostEntity['MMDHL.RestorePublishedActors']() end
local function entry(r) return mmdhl.actorRegistrations[r.model] end
-- A dedicated server makes the chosen characters ready at the map's start; a game a player hosts (the harness's
-- default, single-player) makes none ready ahead and each loads at its first use (ADR 0326).
local function dedicated() game.IsDedicated=function() return true end end
local function status(memory) disk['native-loader/status.json']={activation={outcome='active',memory=memory}} end
if scenario=='server_none' then
 -- No status.json: every entry is published, none is mounted or precached.
 restore()
 for _,r in ipairs(npcs) do assert(npcEntry(r),'npc entry missing') assert(entry(r).lazy) assert(not mounted(r.model)) assert(not precached(r.model)) end
 eq(players['mmd_'..player.key:sub(1,16)],player.model,'player model entry') eq(hands['mmd_'..player.key:sub(1,16)],arms.model,'hands entry')
 eq(#mounts,0,'mounts at map start') eq(#precaches,0,'precaches at map start')
 local d=mmdhl.readiness.Describe() eq(d.readyEntries,0) eq(d.lazyEntries,5) eq(d.budget.source,'none')
 assert(printed[1] and printed[1]:find('none made ready ahead in a game this computer hosts (memory profile absent), 5 load when first used',1,true),printed[1])
elseif scenario=='server_budget' then
 -- A dedicated server, two characters and 2000 MiB: asset 3 (4000 MiB) is passed over, 2 and 1 are made ready now.
 dedicated()
 status({profile='recommended',warm_characters=2,warm_mib=2000})
 restore()
 for _,r in ipairs({npcs[1],npcs[2],player}) do assert(not entry(r).lazy,'chosen entry not ready') assert(precached(r.model)) end
 assert(precached(arms.model),'arms of a ready player model')
 for _,r in ipairs({npcs[3],npcs[4]}) do assert(entry(r).lazy) assert(not mounted(r.model)) end
 local chosen={} for _,id in ipairs(mmdhl.readiness.state.chosen) do chosen[id]=true end
 assert(chosen[assets[1]] and chosen[assets[2]] and not chosen[assets[3]],'chosen set')
 eq(mmdhl.readiness.state.archiveBytes,1200*1048576,'archive bytes')
 -- No warm_mib: no cap; 1 character: the newest, however large.
 status({profile='high',warm_characters=1})
 local picked=mmdhl.readiness.Choose({{rig=npcs[3]},{rig=npcs[1]}},mmdhl.readiness.Budget())
 assert(picked[assets[3]] and not picked[assets[1]],'newest first without a cap')
elseif scenario=='server_convar' then
 status({profile='minimum',warm_characters=0})
 restore()
 eq(#precaches,0,'minimum profile keeps none')
 setConVar('mmdhl_warm_characters',1)
 eq(mmdhl.readiness.Budget().source,'status+convar')
 -- In a game a player hosts the override makes nothing ready ahead either (ADR 0326).
 eq(#precaches,0,'the override readied a character in a hosted game')
 -- On a dedicated server it applies at once: the newest character that fits (asset 3, no cap) is readied.
 dedicated()
 setConVar('mmdhl_warm_characters',1)
 assert(not entry(npcs[3]).lazy and precached(npcs[3].model),'override did not ready the newest')
 assert(entry(npcs[1]).lazy,'override readied too many')
 setConVar('mmdhl_warm_characters',-1) setConVar('mmdhl_warm_mib',100)
 eq(mmdhl.readiness.Budget().characters,0)
elseif scenario=='server_workshop_update' then
 local old,new=assets[2],hex('5',64)
 local build=hex('1',32)
 local function record(id) return {installed=true,owner='addon:fixture',modelKey='source:gym.pmx',package=id} end
 local records={['character:'..old]=record(hex('0',32)),['character:'..new]=record(build)}
 records['character:'..old].replacement=new -- the host has committed the new install on the shared disk
 disk['mmd_hotloader/workshop/state.json']={version=1,assets=records}
 disk['mmd_hotloader/assets/'..new..'/manifest.json']={name='Revised'}
 disk['mmd_hotloader/assets/'..new..'/materials-v5.gma']=true
 -- The generated carriers keep their role, size, voice and hands, built against the new asset.
 local oldScale=1.15
 for _,r in ipairs({npcs[2],player,arms}) do
  local saved=disk['mmd_hotloader/rigs/'..r.key..'/rig.json']
  saved.scaleMultiplier=oldScale
  if r==arms then saved.armsParts={left=true} end
 end
 restore()
 local built={}
 mmdhl.SavedBoneMap=function() return {head=5} end
 mmdhl.ActorOptions=function(opts) return opts end
 mmdhl.LoadAsset=function(id,cb) eq(id,new) cb({}) end
 local fitting={}
 mmdhl.native.RequestCarrierFit=function(_,opts)
  if fitting[opts.role] then return true end
  fitting[opts.role]=true return false
 end
 mmdhl.native.PrepareCarrier=function(id,opts)
  eq(id,new) eq(opts.scaleMultiplier,oldScale) eq(opts.gender,'female') eq(opts.boneMap.head,5)
  if opts.role=='arms' then assert(opts.armsParts.left) end
  local r=rig(id,({citizen='6',player='7',arms='8'})[opts.role],opts.role) built[opts.role]=r
  return r
 end
 local choice='mmd_'..player.key:sub(1,16)
 local who={GetInfo=function() return choice end,Alive=function() return false end}
 _G.player.GetAll=function() return {who} end
 local messages,current={},nil
 net.Start=function(name) current={name=name} end
 net.WriteString=function(s) current[#current+1]=s end
 net.Send=function(to) messages[#messages+1]=current end
 function include(path) return load(path:match('([^/]+)$')) end
 load('workshop.lua') local W=mmdhl.workshop
 W.packages[build]={title='Pack',install='workshop',id=build,items={{asset=new,kind='character',terms={file='Gym.pmx'}}}}
 W.provided[W.Key('character',new)]={build} W.origins[build]={owner='addon:fixture'}
 W.Reconcile() for i=1,12 do tick() end
 local saved=disk['mmd_hotloader/approved.json']
 eq(saved.rigs[npcs[2].key],nil) eq(saved.rigs[player.key],nil) eq(saved.rigs[arms.key],nil)
 eq(saved.rigs[built.citizen.key].asset,new) eq(saved.rigs[built.player.key].arms,built.arms.key)
 eq(npcEntry(npcs[2]),nil) eq(npcEntry(built.citizen).MMDHLAsset,new)
 assert(saved.rigs[built.player.key].previousChoices[choice],'persisted player choice')
 assert(npcEntry(npcs[1]) and saved.rigs[npcs[1].key],'unrelated rig changed')
 local matched=false for _,msg in ipairs(messages) do
  if msg.name=='mmdhl_workshop_selection' and msg[1]==choice and msg[2]==built.player.key then matched=true end
 end
 assert(matched,'selected player model not moved')
 local uses={} for _,pair in ipairs(disk['mmd_hotloader/recent.json'].uses) do uses[pair[1]]=pair[2] end
 eq(uses[new],now-20) eq(uses[old],nil) eq(uses[assets[1]],now-30)
 -- The new NPC list entry spawns the revised model, but an actual duplicator load of the old
 -- saved model takes the old carrier and its matching materials. Recording the use keeps one history.
 local npc=ents.Create('npc_citizen') npc:SetModel(npcEntry(built.citizen).Model)
 eq(mmdhl.EnsureModel(npc:GetModel()).asset,new)
 local pasted=duplicator.CreateEntityFromTable(nil,{Class='npc_citizen',Model=npcs[2].model,EntityMods={MMDHLNative={asset=old,rigKey=npcs[2].key}}})
 eq(mmdhl.EnsureModel(pasted:GetModel()).asset,old) assert(mounted(npcs[2].model) and mountedArchives[old])
 tick() for _,pair in ipairs(disk['mmd_hotloader/recent.json'].uses) do assert(pair[1]~=old) end
 -- A server that withdrew the old approval restores the save with the revised, approved NPC.
 game.SinglePlayer=function() return false end
 mmdhl.ForgetPublishedAssets({old})
 local copy=duplicator.CreateEntityFromTable(nil,{Class='npc_citizen',Model=npcs[2].model})
 eq(mmdhl.EnsureModel(copy:GetModel()).asset,new) eq(mmdhl.CanUseAsset(nil,old),false)
 mmdhl.ForgetPublishedAssets({new}) eq(mmdhl.EnsureModel(npcs[2].model),nil,'restored an unapproved character')
elseif scenario=='client_workshop_choice' then
 local old='mmd_'..npcs[1].key:sub(1,16) local choice=old
 function GetConVar() return {GetString=function() return choice end} end
 function RunConsoleCommand(name,value) eq(name,'cl_playermodel') choice=value end
 reads={old,player.key} received.mmdhl_workshop_selection()
 hooks.Think['MMDHL.SelectRegisteredPlayer']() eq(choice,old,'selected before registration')
 reads={player.key,arms.key} received.mmdhl_actor_registration()
 hooks.Think['MMDHL.SelectRegisteredPlayer']() eq(choice,'mmd_'..player.key:sub(1,16))
 choice=old reads={old,player.key} received.mmdhl_workshop_selection()
 choice='kleiner' hooks.Think['MMDHL.SelectRegisteredPlayer']() eq(choice,'kleiner','overwrote a later choice')
elseif scenario=='server_first_use' then
 restore()
 local r=npcs[2]
 -- The NPC tab: Sandbox creates the class and sets the entry's model before Spawn.
 local npc=ents.Create('npc_citizen') npc:SetModel(r.model)
 assert(mounted(r.model) and precached(r.model),'first use did not mount and precache')
 eq(npc:GetModel(),r.model) assert(not entry(r).lazy,'entry stays lazy after use')
 local before=#mounts npc=ents.Create('npc_citizen') npc:SetModel(r.model) eq(#mounts,before,'second use remounted')
 -- The player's own model: the gamemode precaches before SetModel; arms with it.
 util.PrecacheModel(player.model)
 assert(mounted(player.model) and precached(player.model),'precache of a published player model')
 local ply=ents.Create('player') ply:SetModel(player.model)
 assert(precached(arms.model),'player model prepared without its arms')
 -- Use is recorded (debounced), newest first.
 tick()
 local saved=disk['mmd_hotloader/recent.json'] eq(saved.version,1)
 eq(saved.uses[1][1],assets[2],'latest use first') eq(saved.uses[1][2],now)
 -- IsValidModel of a published, unused entry mounts it (addons validate before SetModel).
 local other=npcs[4] assert(not mounted(other.model)) util.IsValidModel(other.model) assert(mounted(other.model))
elseif scenario=='server_fallback' then
 -- No recent.json: the native module's per-carrier name records date the last use.
 disk['mmd_hotloader/recent.json']=nil
 times['mmd_hotloader/names/rigs/'..npcs[4].key:sub(1,16)..'.json']=now-5
 times['mmd_hotloader/names/rigs/'..npcs[1].key:sub(1,16)..'.json']=now-50
 dedicated()
 status({warm_characters=1,warm_mib=100000})
 restore()
 assert(not entry(npcs[4]).lazy,'fallback recency ignored') assert(entry(npcs[1]).lazy)
 assert(entry(npcs[2]).lazy and entry(npcs[3]).lazy,'never-used characters kept ready')
elseif scenario=='server_map_change' then
 dedicated()
 status({warm_characters=1,warm_mib=100000})
 restore()
 assert(not entry(npcs[3]).lazy)
 ents.Create('npc_combine_s'):SetModel(npcs[4].model) tick()
 -- A new map: a new Lua state with the engine's own functions, the precache table and mounts
 -- gone; the use is on disk.
 clock=clock+30
 for k in pairs(precache) do precache[k]=nil end for k in pairs(visible) do visible[k]=nil end
 lists={} players={} hands={}
 local saved=disk['mmd_hotloader/recent.json']
 E.SetModel,util.PrecacheModel,util.IsValidModel=engine.SetModel,engine.PrecacheModel,engine.IsValidModel
 mmdhl.actorRegistrations={} mmdhl.rigs={} mmdhl.rigsByModel={} mmdhl.readiness=nil mmdhl.PersistentSetModel=nil mmdhl.PersistentModelChecks=nil
 loadRealm()
 eq(disk['mmd_hotloader/recent.json'],saved)
 eq(saved.uses[1][1],assets[4],'last use not first on disk')
 restore()
 for _,r in ipairs(npcs) do assert(npcEntry(r),'entry missing after the map change') end
 assert(not entry(npcs[4]).lazy and precached(npcs[4].model),'last used character not ready on the next map')
 assert(entry(npcs[3]).lazy,'budget of one exceeded')
 -- And a published entry still spawns on the new map.
 local npc=ents.Create('npc_citizen') npc:SetModel(npcs[1].model) assert(precached(npcs[1].model))
elseif scenario=='server_one_look' then
 -- One look a frame for what is mounted, and never at an old answer.
 local looks,look=0,file.Exists file.Exists=function(path,where) if where=='GAME' then looks=looks+1 end return look(path,where) end
 local path,model='data/mmd_hotloader/rigs/'..npcs[1].key..'/carrier.gma',npcs[1].model
 assert(mmdhl.MountPackage(path,model)) eq(#mounts,1,'not mounted') looks=0
 for _=1,9 do assert(mmdhl.MountPackage(path,model) and mmdhl.MountPackage(path)) end eq(looks,0,'looked again in one frame')
 clock=clock+.015 for _=1,9 do assert(mmdhl.MountPackage(path,model)) end eq(looks,1,'looks in the next frame') eq(#mounts,1)
 visible[model]=nil clock=clock+.015 assert(mmdhl.MountPackage(path,model)) eq(#mounts,2,'a mount that went is not made again')
 -- What was not there is looked for again: it can come in the same frame.
 local other=npcs[2] local gma='data/mmd_hotloader/rigs/'..other.key..'/carrier.gma' carrierModels[gma]='models/other.mdl'
 eq(mmdhl.MountPackage(gma,other.model),false,'an archive without the model') carrierModels[gma]=other.model
 assert(mmdhl.MountPackage(gma,other.model),'a missing file was remembered') file.Exists=look
elseif scenario=='server_held_manifest' then
 -- The natives give a manifest as text. One that this realm holds is not decoded again; any other is, by the game.
 local r=npcs[1] local decoded=0 local decode=util.JSONToTable util.JSONToTable=function(text) decoded=decoded+1 return {key=text:match('"key":"(%x+)"'),text=text} end
 local function text(key) return '{"asset":"'..r.asset..'","key":"'..key..'","mass":70.5}' end
 local first=mmdhl.DecodeRig(text(r.key)) eq(decoded,1,'not decoded') eq(first.key,r.key)
 assert(mmdhl.RememberRig(r)) local held=mmdhl.DecodeRig(text(r.key)) eq(decoded,1,'decoded though it is held') assert(held==mmdhl.rigs[r.key],'another table') eq(held.gma,'data/mmd_hotloader/rigs/'..r.key..'/carrier.gma','its archive')
 local other=mmdhl.DecodeRig(text(npcs[2].key)) eq(decoded,2,'another one') eq(other.key,npcs[2].key)
 -- Under a wrong key, no text at all, a table of older natives.
 mmdhl.rigs[npcs[3].key]=r mmdhl.DecodeRig(text(npcs[3].key)) eq(decoded,3,'the manifest of another key') mmdhl.rigs[npcs[3].key]=nil
 local none,why=mmdhl.DecodeRig(nil,'no fit') assert(none==nil and why=='no fit') local made={} assert(mmdhl.DecodeRig(made)==made)
 util.JSONToTable=decode
elseif scenario=='server_forget' then
 restore()
 ents.Create('npc_citizen'):SetModel(npcs[1].model) tick()
 mmdhl.UnregisterAsset(assets[1]) tick()
 eq(entry(npcs[1]),nil,'deleted character still listed')
 for _,pair in ipairs(disk['mmd_hotloader/recent.json'].uses) do assert(pair[1]~=assets[1],'deleted character still recorded') end
 -- A carrier whose archive went: not published.
 disk['mmd_hotloader/rigs/'..npcs[2].key..'/carrier.gma']=nil
 mmdhl.actorRegistrations={} restore()
 eq(entry(npcs[2]),nil,'entry without a carrier published')
elseif scenario=='server_dedicated' then
 -- A dedicated server has nobody waiting at its map's start: the chosen are ready at once, as before.
 game.IsDedicated=function() return true end
 status({profile='recommended',warm_characters=2,warm_mib=2000})
 restore()
 for _,r in ipairs({npcs[1],npcs[2],player}) do assert(not entry(r).lazy,'chosen entry not ready') assert(precached(r.model)) end
 assert(precached(arms.model),'arms of a ready player model')
 for _,r in ipairs({npcs[3],npcs[4]}) do assert(entry(r).lazy) end
 eq(mmdhl.readiness.pending,nil,'a dedicated server queued characters')
 assert(printed[1] and printed[1]:find('3 entries ready (2 characters',1,true),printed[1])
elseif scenario=='server_hosted' then
 -- A game a player hosts makes no saved character ready ahead (ADR 0326; ADR 0238 made the chosen ready one every
 -- 3 s once the map ran, each a freeze): every entry is published from metadata, nothing is mounted or precached, no
 -- timer is started, and nothing is made ready while the map runs. A use makes a character ready, as before.
 status({profile='recommended',warm_characters=2,warm_mib=2000})
 local timersBefore=#timers
 restore()
 eq(#mounts,0,'mounts at map start') eq(#precaches,0,'precaches at map start')
 for _,r in ipairs({npcs[1],npcs[2],npcs[3],npcs[4],player}) do assert(entry(r).lazy,'entry ready at the map start') end
 eq(#mmdhl.readiness.state.chosen,0,'characters chosen in a hosted game') eq(mmdhl.readiness.state.hosted,true)
 eq(mmdhl.readiness.state.archiveBytes,0,'archive bytes counted in a hosted game')
 assert(printed[1] and printed[1]:find('none made ready ahead in a game this computer hosts (memory profile recommended), 5 load when first used',1,true),printed[1])
 eq(#timers,timersBefore,'a timer started at the map start') eq(named['MMDHL.WarmCharacters'],nil,'the warm timer')
 eq(mmdhl.readiness.HostReady,nil,'the warm queue is gone') eq(mmdhl.readiness.WarmNext,nil,'the warm queue is gone')
 for _=1,8 do tick() end eq(#precaches,0,'a character made ready while the map runs')
 eq(mmdhl.readiness.Describe().hosted,true)
 -- First use still makes a character ready: the NPC tab's, and a player model with its arms.
 local npc=ents.Create('npc_citizen') npc:SetModel(npcs[2].model)
 assert(not entry(npcs[2]).lazy and precached(npcs[2].model),'first use did not make it ready')
 util.PrecacheModel(player.model) local ply=ents.Create('player') ply:SetModel(player.model)
 assert(precached(player.model) and precached(arms.model),'a player model or its arms at first use')
 assert(entry(npcs[1]).lazy and not precached(npcs[1].model),'an unused character made ready')
elseif scenario=='client_host' then
 -- Single player: the registration message publishes from metadata and mounts nothing.
 reads={npcs[1].key,''} received['mmdhl_actor_registration']()
 assert(entry(npcs[1]) and entry(npcs[1]).lazy,'host entry') eq(#mounts,0,'host client mounted at registration')
 reads={player.key,arms.key} received['mmdhl_actor_registration']()
 assert(entry(player).lazy) eq(players['mmd_'..player.key:sub(1,16)],player.model)
 -- Language and translated names renew entries without mounting.
 hook.Run('MMDHL.LanguageChanged') hook.Run('MMDHL.NamesTranslated') eq(#mounts,0,'renewed names mounted carriers')
 -- Menu icons: a character's is its name, or a real cached image; the engine's empty icon of an
 -- invisible carrier (215 bytes) counts as none. Any other model keeps the engine's icon.
 local cached='materials/spawnicons/'..npcs[1].model:gsub('%.mdl$','')..'.png'
 eq(mmdhl.readiness.IconMode(npcs[1].model),'name')
 disk[cached]=true sizes[cached]=215 eq(mmdhl.readiness.IconMode(npcs[1].model),'name','blank cached icon')
 sizes[cached]=6100 eq(mmdhl.readiness.IconMode(npcs[1].model),'image')
 mmdhl.assets={[npcs[2].asset]={}}
 eq(mmdhl.readiness.IconMode(npcs[2].model),'name','a shown character still loads its model for an icon')
 eq(mmdhl.readiness.IconMode('models/player/kleiner.mdl'),'model')
 -- A SpawnIcon of a character not shown never gives ModelImage its model.
 local modelImage={}
 local icon={Icon={SetModel=function(_,m) modelImage[#modelImage+1]=m end},SetModelName=function(self,m) self.name=m end,
  SetSkinID=noop,SetTooltip=noop,IsValid=function() return true end}
 vgui={GetControlTable=function() return spawnIcon end,Create=function() return {Dock=noop,SetMouseInputEnabled=noop,SetKeyboardInputEnabled=noop,
  SetImage=noop,SetText=noop,SetWrap=noop,SetContentAlignment=noop,SetFont=noop,SetTextColor=noop,Remove=noop} end}
 spawnIcon={SetModel=function(self,m) self.Icon:SetModel(m) end}
 mmdhl.readiness.InstallIcons()
 spawnIcon.SetModel(icon,npcs[3].model) eq(#modelImage,0,'lazy icon loaded its model') eq(icon.name,npcs[3].model)
 spawnIcon.SetModel(icon,npcs[2].model) eq(#modelImage,0,'character icon loaded its model')
 spawnIcon.SetModel(icon,'models/player/kleiner.mdl') eq(#modelImage,1,'stock model icon')
 -- A model panel's preview is a real use: ClientsideModel mounts the carrier first.
 local before=#mounts
 local made=ClientsideModel(npcs[4].model) eq(made.model,npcs[4].model)
 assert(mounted(npcs[4].model),'preview did not mount its carrier') assert(#mounts>before)
 before=#mounts ClientsideModel('models/player/kleiner.mdl') eq(#mounts,before,'a stock model mounted something')
elseif scenario=='client_remote' then
 -- Another server's player mounts the carrier at registration, as before (ready entry).
 host=false game.SinglePlayer=function() return false end
 reads={npcs[1].key,''} received['mmdhl_actor_registration']()
 assert(entry(npcs[1]) and not entry(npcs[1]).lazy,'remote entry not ready') assert(mounted(npcs[1].model),'remote client did not mount')
elseif scenario=='server_briefs' then
 -- ADR 0515: the map's start keeps briefs of the saved carriers and writes them down, so the next start decodes none.
 decodes=0 restore()
 eq(decodes,6,'each saved carrier decoded once') eq(held(),0,'whole manifests held after the map start')
 for _,r in ipairs({npcs[1],npcs[2],npcs[3],npcs[4],player}) do local e=entry(r) assert(e.rig.brief and not e.rig.morphs,'a whole manifest published') eq(e.rig.name,r.name) end
 assert(entry(player).arms.brief) eq(entry(player).arms.key,arms.key)
 eq(#disk[RigIndex].rows,6,'rows written') eq(disk['mmd_hotloader/rig_index_new.json'],nil,'the staged file left behind')
 local function menus() local out={} for key,e in pairs(list.GetForEdit('NPC')) do out[#out+1]=key..e.Name..e.Model..e.MMDHLRig..e.Class end for key,m in pairs(players) do out[#out+1]=key..m..tostring(hands[key]) end table.sort(out) return table.concat(out,'\n') end
 local before=menus() local index=disk[RigIndex]
 restart() decodes=0 restore() eq(decodes,0,'the next start decoded carriers') eq(menus(),before,'the menus from the index') eq(disk[RigIndex],index,'an unchanged index written again')
 -- The first use decodes that carrier alone, whole, and mounts what its own manifest names; the second nothing.
 local bound mmdhl.AttachNative=function(ent,id,options) bound=options.rigManifest return bound end mmdhl.NPCHealth=noop
 E.AddEntityRelationship=noop
 local npc=ents.Create('npc_citizen') npc:SetModel(npcs[2].model) eq(decodes,1,'the first use') assert(mounted(npcs[2].model) and mountedArchives[assets[2]])
 hooks.PlayerSpawnedNPC['MMDHL.AttachMenuNPC']({valid=true},npc) eq(decodes,1,'the menu decoded it again') assert(bound and bound.morphs and not bound.brief,'attached with a brief')
 eq(mmdhl.GetRigForModel(npcs[2].model),bound,'one table for one carrier') eq(held(),1)
 -- A carrier written again, one that is new and one that is gone are the only ones looked at.
 disk['mmd_hotloader/rigs/'..npcs[1].key..'/rig.json'].name='Renamed' times['mmd_hotloader/rigs/'..npcs[1].key..'/rig.json']=5
 disk['mmd_hotloader/rigs/'..npcs[3].key..'/rig.json']=nil
 local new=rig(assets[4],'9','citizen') approved=disk['mmd_hotloader/approved.json'] approved.rigs[new.key]={asset=new.asset,role=new.role}
 restart() decodes=0 restore() eq(decodes,2,'changed carriers') eq(entry(npcs[1]).rig.name,'Renamed') assert(entry(new)) eq(entry(npcs[3]),nil,'a removed carrier is still listed')
 eq(disk['mmd_hotloader/approved.json'].rigs[npcs[3].key],nil,'a removed carrier is still saved')
 -- Removed while its entry is listed: the use is refused, nothing half made stays, and the others work.
 disk['mmd_hotloader/rigs/'..new.key..'/rig.json']=nil
 eq(mmdhl.PrepareRegisteredActor(new.model),false,'a carrier without a manifest was made ready') eq(mmdhl.GetRigForModel(new.model),nil)
 assert(mmdhl.PrepareRegisteredActor(npcs[1].model))
elseif scenario=='server_old_rig' then
 -- A save game, a duplicate or an add-on names a carrier that no menu lists: read whole when it is needed.
 local old=rig(assets[1],'8','ragdoll') restore() eq(entry(old),nil) decodes=0
 local pasted=duplicator.CreateEntityFromTable(nil,{Class='prop_ragdoll',Model=old.model}) eq(pasted:GetModel(),old.model)
 local whole=mmdhl.GetRigForModel(old.model) assert(whole.morphs and not whole.brief) eq(whole.asset,assets[1]) eq(decodes,1,'one decode for the paste')
 eq(mmdhl.EnsureModel(old.model),whole)
 -- PrimeRig decodes ahead of a spawn, by key or for an asset's published entries.
 decodes=0 eq(mmdhl.PrimeRig(npcs[4].key).key,npcs[4].key) mmdhl.PrimeRig(nil,assets[2]) eq(decodes,4,'one, then an NPC, a player model and its arms')
 for _,r in ipairs({npcs[4],npcs[2],player,arms}) do assert(mmdhl.CompleteRig(mmdhl.BriefRig(r)).morphs) end eq(decodes,4,'decoded twice') eq(mmdhl.PrimeRig(string.rep('0',32)),nil)
 -- A brief never stands for another carrier.
 local other=mmdhl.BriefRig(npcs[4]) other.asset=assets[1] eq(mmdhl.CompleteRig(other),nil) eq(mmdhl.RememberRig(mmdhl.BriefRig(npcs[4])),false)
 -- A model outside the carriers' folder is never taken for one, whatever a rig.json says.
 local odd=rig(assets[1],'7','ragdoll') disk['mmd_hotloader/rigs/'..odd.key..'/rig.json'].model='models/kleiner.mdl'
 mmdhl.LoadRig(odd.key) eq(mmdhl.GetRigForModel('models/kleiner.mdl'),nil)
elseif scenario=='server_missing_carrier' then
 -- A save game, a duplicate or an add-on names a carrier that is not here (any more): refused with the words it always had,
 -- the entity made for it is gone, and nothing is listed, kept or written for it.
 local said={} function ErrorNoHalt(text) said[#said+1]=text end
 -- (The rest of the duplicator and the game: an entity of this tick, its state in the file.)
 function E:GetCreationTime() return clock end function E:SetAngles() end
 restore() local function files() local n=0 for p in pairs(disk) do n=n+1 end return n end
 local before,listed=files(),table.Count(mmdhl.actorRegistrations)
 local function outcome(model,asset,key)
  local out={} local data={Class='prop_ragdoll',Model=model,EntityMods={MMDHLNative={asset=asset,rigKey=key}}}
  local ok,why=pcall(duplicator.CreateEntityFromTable,nil,data) out[#out+1]='paste '..(ok and 'made' or tostring(why):gsub('^.-: ',''))
  local ent=ents.Create('prop_ragdoll') ok,why=pcall(duplicator.DoGeneric,ent,data) out[#out+1]='restore '..(ok and 'made' or tostring(why):gsub('^.-: ',''))..(ent.removed and ', removed' or ', left')
  said={} ent=ents.Create('prop_ragdoll') ent:SetModel(model) out[#out+1]='SetModel '..ent:GetModel():match('[^/]+$')..(said[1] and ', said '..said[1]:gsub('\n','') or ', silent')
  said={} ent=ents.Create('npc_citizen') ent:SetModel(model) out[#out+1]='NPC '..ent:GetModel():match('[^/]+$')..(said[1] and ', said '..said[1]:gsub('\n','') or ', silent')
  out[#out+1]='EnsureModel '..tostring(select(2,mmdhl.EnsureModel(model)))
  return table.concat(out,' | ')
 end
 local never=outcome('models/mmd/0123456789abcdef/gone.mdl',assets[1],string.rep('0123456789abcdef',2))
 local r=npcs[1] for p in pairs(disk) do if p:find(r.key,1,true) then disk[p]=nil end end before=files()
 mmdhl.UnregisterAsset(r.asset) listed=table.Count(mmdhl.actorRegistrations) local deleted=outcome(r.model,r.asset,r.key)
 -- Deleted by hand while the map runs, listed but not used yet: refused at its first use.
 local h=npcs[2] for p in pairs(disk) do if p:find(h.key,1,true) then disk[p]=nil end end assert(entry(h)) local byHand=outcome(h.model,h.asset,h.key)
 restart() function ErrorNoHalt(text) said[#said+1]=text end restore() local later=outcome(r.model,r.asset,r.key)
 local refused="paste persistence.error.carrier_outdated | restore persistence.error.carrier_outdated, removed | SetModel %s, said [Model Hotloader restore] persistence.error.carrier_outdated | NPC %s, said [Model Hotloader restore] persistence.error.carrier_outdated | EnsureModel persistence.error.carrier_outdated"
 eq(never,refused:format('gone.mdl','gone.mdl'),'a carrier that never was here') eq(deleted,refused:format('c.mdl','c.mdl'),'a deleted character') eq(later,refused:format('c.mdl','c.mdl'),'a deleted character on a later map') eq(byHand,refused:format('c.mdl','c.mdl'),'files deleted by hand')
 eq(entry(r),nil,'a missing carrier is listed') eq(#mounts,0,'something was mounted for it') assert(files()<=before+1,'files were written for it') eq(mmdhl.rigsByModel[r.model],nil)
elseif scenario=='server_index_damaged' then
 local function lists() local out={} for model,e in pairs(mmdhl.actorRegistrations) do out[#out+1]=model..e.rig.key..e.rig.name..e.rig.asset..tostring(e.rig.role)..tostring(e.rig.animation.profile)..tostring(e.rig.materialGma)..tostring(e.arms and e.arms.key) end table.sort(out) return table.concat(out,'\n') end
 restore() local want,good=lists(),table.Copy(disk[RigIndex])
 local function rows(change) local data=table.Copy(good) for _,r in ipairs(data.rows) do change(r) end return data end
 local cases={missing=false,text='x',empty={},version=(function() local d=table.Copy(good) d.version=1 return d end)(),rows={version=2,rows='x'},
  sizes=rows(function(r) r[2]=r[2]+1 end),times=rows(function(r) r[3]='0' end),keys=rows(function(r) r[1]='../'..r[1]:sub(4) end),short=rows(function(r) r[4]=nil end),
  assets=rows(function(r) r[4].asset=5 end),models=rows(function(r) r[4].model='models/kleiner.mdl' end),names=rows(function(r) r[4].name={} end),
  roles=rows(function(r) r[4].role=nil end),generators=rows(function(r) r[4].generator='31' end),archives=rows(function(r) r[4].materialGma=1 end),profiles=rows(function(r) r[4].profile=1 end),
  scales=rows(function(r) r[4].scale='40' end)}
 for name,data in pairs(cases) do
  disk[RigIndex]=data or nil restart() decodes=0 restore() eq(lists(),want,name) eq(decodes,6,name..': carriers read')
  restart() decodes=0 restore() eq(decodes,0,name..': the index was not made again')
 end
 -- An index that lies about an archive or a name shows it in a menu; what is mounted is what the carrier says.
 disk[RigIndex]=rows(function(r) r[4].name='Planted' r[4].materialGma='data/mmd_hotloader/assets/'..assets[4]..'/materials-v5.gma' end)
 restart() restore() eq(entry(npcs[1]).rig.name,'Planted') assert(mmdhl.PrepareRegisteredActor(npcs[1].model)) assert(mountedArchives[assets[1]] and not mountedArchives[assets[4]],'mounted what the index named')
elseif scenario=='client_briefs' then
 -- The host's own client: its menus come from briefs, and from the index the server has just written.
 local function register() for _,r in ipairs({npcs[1],npcs[2],npcs[3],npcs[4]}) do reads={r.key,''} received.mmdhl_actor_registration() end reads={player.key,arms.key} received.mmdhl_actor_registration() end
 decodes=0 register() eq(decodes,6,'each carrier once') eq(held(),0,'whole manifests held for menus')
 tick() eq(disk[RigIndex],nil,'written while the player plays') hooks.ShutDown['MMDHL.RigIndex']() eq(#disk[RigIndex].rows,6,'the client writes what it had to read')
 restart() decodes=0 register() eq(decodes,0,'the index was not used') for _,r in ipairs({npcs[1],npcs[2],npcs[3],npcs[4],player}) do eq(entry(r).rig.name,r.name) end
 -- An icon's name needs no manifest either, of a listed character or of another.
 local text vgui={GetControlTable=noop,Create=function() return {Dock=noop,SetMouseInputEnabled=noop,SetKeyboardInputEnabled=noop,SetText=function(_,v) text=v end,SetWrap=noop,SetContentAlignment=noop,SetFont=noop,SetTextColor=noop} end}
 mmdhl.readiness.Placeholder({},npcs[3].model,'name') eq(text,npcs[3].name) local old=rig(assets[1],'8','ragdoll') mmdhl.readiness.Placeholder({},old.model,'name') eq(text,old.name)
 eq(decodes,1,'only the unlisted one was read') mmdhl.readiness.Placeholder({},'models/mmd/0123456789abcdef/gone.mdl','name') eq(text,'gone')
 -- Rows only one realm knows stay when the other writes.
 disk[RigIndex].rows[#disk[RigIndex].rows+1]={string.rep('5',32),0,0,{asset=assets[1],model='models/mmd/5555555555555555/x.mdl',role='citizen',version=3,generator=31}} times[RigIndex]=9
 disk['mmd_hotloader/rigs/'..string.rep('5',32)..'/rig.json']={} mmdhl.SaveRigIndex()
 local found for _,row in ipairs(disk[RigIndex].rows) do if row[1]==string.rep('5',32) then found=true end end assert(found,'another realm\'s row was lost')
elseif scenario=='server_one_of_a_size' or scenario=='client_one_of_a_size' then
 -- A character used again after its ragdoll's physics changed (the joint ranges switched on) has a second carrier of the same
 -- name. The menus show the one prepared last; another size, role or voice stays, and the server keeps every one.
 local function prepared(r,at) times['mmd_hotloader/names/rigs/'..r.key:sub(1,16)..'.json']=at end
 local function saved(keyChar,role,change) local r=rig(assets[1],keyChar,role) for k,v in pairs(change or {}) do r[k]=v disk['mmd_hotloader/rigs/'..r.key..'/rig.json'][k]=v end
  disk['mmd_hotloader/approved.json'].rigs[r.key]={asset=r.asset,role=role} return r end
 local first,ranged=npcs[1],saved('7','citizen') local tall,man,foe=saved('6','citizen',{scale=45}),saved('5','citizen',{animation={profile='citizen_male'}}),saved('4','combine')
 prepared(first,100) prepared(ranged,200) prepared(tall,50) prepared(man,40) prepared(foe,30)
 if SERVER then
  local function newer(r) local e=mmdhl.NewerActor(entry(r).rig) return e and e.rig.key end
  local function told() local out={} mmdhl.SendActorRegistration=function(r) out[r.key]=true end mmdhl.SendSharedCatalog({valid=true}) return out end
  for _=1,2 do -- from the carriers, then from the index
   restart() restore() for _,r in ipairs({first,ranged,tall,man,foe}) do assert(entry(r),'the server dropped one that a save may name') end
   eq(newer(first),ranged.key) for _,r in ipairs({ranged,tall,man,foe}) do eq(newer(r),nil,'replaced') end
   local sent=told() assert(not sent[first.key],'both carriers sent') for _,r in ipairs({ranged,tall,man,foe,npcs[2],player}) do assert(sent[r.key],'one is missing in the menus') end
   -- The setting switched back: her first carrier is prepared again and shown instead.
   prepared(first,300) eq(newer(ranged),first.key) eq(newer(first),nil) sent=told() assert(sent[first.key] and not sent[ranged.key]) prepared(first,100)
  end
 else
  local function register(r) reads={r.key,''} received.mmdhl_actor_registration() end
  local function listed(...) local want={...} for _,r in ipairs(want) do assert(npcEntry(r),'not listed') end eq(table.Count(list.GetForEdit('NPC')),#want,'entries in the NPC tab') end
  for _,r in ipairs({first,tall,man,foe}) do register(r) end listed(first,tall,man,foe)
  register(ranged) listed(ranged,tall,man,foe) register(first) listed(ranged,tall,man,foe) -- (an older one sent late changes nothing)
  prepared(first,300) register(first) listed(first,tall,man,foe) mmdhl.RepublishActors() listed(first,tall,man,foe)
  -- A guest's computer prepares none: the one the server has just sent is shown.
  prepared(first,nil) prepared(ranged,nil) register(ranged) listed(ranged,tall,man,foe) register(first) listed(first,tall,man,foe)
 end
elseif scenario=='client_joining' then
 -- A player on another server: every carrier it sends is mounted at once, as before, and none stays whole for its menu.
 host=false game.SinglePlayer=function() return false end
 local many={} for i=0,39 do local key=string.format('%02x',i):rep(16) local r=rig(assets[1+i%4],'z','citizen') r.key=key r.model='models/mmd/'..key:sub(1,16)..'/c.mdl' many[#many+1]=r
  disk['mmd_hotloader/rigs/'..key..'/rig.json']=table.Copy(r) disk['mmd_hotloader/rigs/'..key..'/carrier.gma']=true carrierModels['data/mmd_hotloader/rigs/'..key..'/carrier.gma']=r.model end
 for _,r in ipairs(many) do reads={r.key,''} received.mmdhl_actor_registration() assert(entry(r) and not entry(r).lazy,'not ready') assert(mounted(r.model)) assert(entry(r).rig.brief) end
 local rigsHeld,models=held() assert(rigsHeld<=16 and models<=16,'whole manifests held: '..rigsHeld)
 -- One in use stays whole for as long as its entity does, however many others come after it; the last sixteen are not read again.
 local ent=ents.Create('npc_citizen') ent.MMDHLRig=many[1].key local own=mmdhl.GetRig(ent) for i=2,40 do mmdhl.LoadRig(many[i].key) end
 decodes=0 clock=clock+1 eq(mmdhl.GetRig(ent),own,'the manifest of a character in use') for i=25,40 do assert(mmdhl.LoadRig(many[i].key)) end eq(decodes,0,'one of the last sixteen was read again')
 rigsHeld,models=held() eq(rigsHeld,16) eq(models,16) for key,r in pairs(mmdhl.rigs) do eq(mmdhl.rigsByModel[r.model],r,'the two tables differ') end
 eq(mmdhl.LoadRig(many[2].key).key,many[2].key) eq(decodes,1,'an older one is read when it is asked for') eq(table.Count(mmdhl.rigs),16)
elseif scenario=='server_tells_a_guest' then
 -- The registration as it is sent (ADR 0584): with a brief for a guest, that a guest's client takes; without one for the host's own client.
 restore() local wrote={} net.WriteString=function(v) wrote[#wrote+1]=v end
 local function told(p) wrote={} mmdhl.SendActorRegistration(entry(player).rig,entry(player).arms,p) return wrote[3] end
 local function who(is) return {valid=true,IsPlayer=function() return true end,IsListenServerHost=function() return is end} end
 eq(told(who(false)),'','single player') game.SinglePlayer=function() return false end
 eq(told(who(true)),'','the host\'s own client') local n=told(who(false)) eq(wrote[1],player.key) eq(wrote[2],arms.key)
 for k,v in pairs({asset=player.asset,model=player.model,name=player.name,role='player',version=3,generator=31,scale=40,profile='player_female',hands=arms.model,handsGenerator=31}) do eq(n[k],v,k) end
 assert(istable(told(nil)),'for everybody')
elseif scenario=='client_missing_carrier' then
 -- A player on another server is told of characters whose files are not on this computer (ADR 0584): they stand in the menus by name, and
 -- nothing is fetched or mounted for that, however many there are. Every guest had fetched every character the server had saved.
 host=false game.SinglePlayer=function() return false end
 local asked={} mmdhl.RequestSharedRig=function(key,_,ent) asked[#asked+1]=key end
 local notes,decode={},util.JSONToTable util.JSONToTable=function(v) if notes[v]~=nil then return istable(notes[v]) and table.Copy(notes[v]) or nil end return decode(v) end
 local function note(r,a,change) local n={asset=r.asset,model=r.model,name=r.name,role=r.role,version=r.version,generator=r.generator,scale=r.scale,profile=r.animation.profile,hands=a and a.model,handsGenerator=a and a.generator}
  for k,v in pairs(change or {}) do if v=='nothing' then n[k]=nil else n[k]=v end end return n end
 local function told(r,a,change) notes.said=change=='no note' and 1 or note(r,a,change) reads={r.key,a and a.key or '','said'} received.mmdhl_actor_registration() end
 local r=npcs[1] local folder='mmd_hotloader/rigs/'..r.key local rigFile,archive=disk[folder..'/rig.json'],true
 local function put(there) disk[folder..'/rig.json']=there and rigFile or nil disk[folder..'/carrier.gma']=there and archive or nil end
 local looked,read=0,file.Read file.Read=function(p,...) if p==folder..'/rig.json' then looked=looked+1 end return read(p,...) end
 local function frame() clock=clock+1/60 looked=0 end
 put(false) told(r) eq(#asked,0,'fetched before anybody has met it') assert(entry(r) and entry(r).lazy and entry(r).rig.absent,'not listed') eq(npcEntry(r).Model,r.model) eq(#mounts,0,'mounted')
 local function somebody(i) local key=string.format('%016x%016x',1000+i,i) return {key=key,asset=string.format('%064x',i),model='models/mmd/'..key:sub(1,16)..'/c.mdl',name='Somebody '..i,role=i%2==0 and 'citizen' or 'combine',version=3,generator=31,scale=40,animation={profile='citizen_female'}} end
 for i=1,100 do told(somebody(i)) end
 eq(#asked,0,'fetched at the registration') eq(#mounts,0) eq(table.Count(list.GetForEdit('NPC')),101,'listed by name') eq(npcEntry(somebody(7)).Name:find('actors.npc',1,true)~=nil,true)
 -- A player model with hands is one entry of its own; what is no brief of a carrier that this module loads is none.
 for _,x in ipairs({player,arms}) do for _,f in ipairs({'rig.json','carrier.gma'}) do disk['mmd_hotloader/rigs/'..x.key..'/'..f]=nil end end
 told(player,arms) eq(players['mmd_'..player.key:sub(1,16)],player.model) eq(hands['mmd_'..player.key:sub(1,16)],arms.model) eq(#asked,0)
 local before=table.Count(mmdhl.actorRegistrations)
 for _,bad in ipairs({'no note',{asset='x'},{asset=5},{model='models/mmd/'..string.rep('0',16)..'/c.mdl'},{model='models/player/kleiner.mdl'},{role='arms'},{role='nothing'},{generator=99},{generator='nothing'},{version=2}}) do told(somebody(200),nil,bad) end
 told(somebody(201),arms,{hands='models/player/kleiner.mdl'}) told(somebody(202),nil,{name=string.rep('n',2000)}) eq(npcEntry(somebody(202))~=nil,true)
 eq(table.Count(mmdhl.actorRegistrations),before+1,'an entry from a note that is none')
 -- A menu that shows one asks for it.
 ClientsideModel(r.model) eq(table.concat(asked,','),r.key,'the character a menu shows') eq(#mounts,0)
 -- One that stands there is looked for once a frame, and ready as soon as its files have come.
 local ent=ents.Create('npc_citizen') ent.MMDHLRig=r.key
 for _=1,3 do frame() for _=1,5 do eq(mmdhl.GetRig(ent),nil) end eq(looked,1,'reads in one frame') end
 put(true) hook.Run('MMDHL.CharacterFetched',r.key) assert(entry(r) and not entry(r).lazy and not entry(r).rig.absent,'not ready') assert(mounted(r.model)) frame() eq(mmdhl.GetRig(ent).key,r.key,'the carrier that arrived')
 eq(table.Count(list.GetForEdit('NPC')),102,'listed twice')
 -- One in use needs its file no more; for one nobody uses it is looked again.
 put(false) for i=0,19 do local key=string.format('%02x',i):rep(16) disk['mmd_hotloader/rigs/'..key..'/rig.json']={key=key,asset=assets[1],model='models/mmd/'..key:sub(1,16)..'/c.mdl',role='citizen',version=3,generator=31} mmdhl.LoadRig(key) end
 held() frame() eq(mmdhl.GetRig(ent).key,r.key) ent.MMDHLBoundRig=nil ent=nil created={} held()
 local other=ents.Create('npc_citizen') other.MMDHLRig=r.key frame() eq(mmdhl.GetRig(other),nil)
else
 error('unknown scenario '..scenario)
end
print('PASS '..scenario)
