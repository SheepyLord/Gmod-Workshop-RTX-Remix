-- GitHub issue 47 (ADR 0438): a Model Hotloader player model's parts under LuaJIT, with the game's API stubbed. The
-- server realm loads materials.lua and actors.lua; the client realm loads bodygroups.lua, actors.lua and the library
-- panel's Place (a slice of ui.lua, which this harness cannot load whole: it uses Garry's Mod's `continue`).
-- One scenario per run; prints PASS <scenario>.
-- usage: luajit hotloader_player_parts_harness.lua <scenario> <lua/mmdhl folder> <slices file>
local scenario,folder,slices=arg[1],arg[2],arg[3]
local function check(ok,why) if not ok then error('FAIL '..scenario..': '..why,2) end end
local function noop() end
SERVER=scenario~='client' and scenario~='panel' CLIENT=not SERVER
function istable(v) return type(v)=='table' end function isstring(v) return type(v)=='string' end
function isnumber(v) return type(v)=='number' end function isfunction(v) return type(v)=='function' end
function IsValid(v) return type(v)=='table' and v.valid~=false end
function table.Copy(t) if type(t)~='table' then return t end local c={} for k,v in pairs(t) do c[k]=table.Copy(v) end return c end
function table.GetKeys(t) local out={} for k in pairs(t) do out[#out+1]=k end return out end
function string.Explode(sep,s) local out={} for part in (s..sep):gmatch('(.-)'..sep:gsub('%p','%%%0')) do out[#out+1]=part end return out end
local clock=100
function RealTime() return clock end CurTime=RealTime
engine={TickCount=function() return 1 end}
-- Hooks, timers (timer.Simple's run with run()), net messages written and read.
local hooks,simple,receivers,written,reads,started={}, {}, {}, {}, {}, nil
hook={Add=function(event,id,fn) hooks[event]=hooks[event] or {} hooks[event][id]=fn end,Remove=function(event,id) if hooks[event] then hooks[event][id]=nil end end,
 Run=function(event,...) for _,fn in pairs(hooks[event] or {}) do local r=fn(...) if r~=nil then return r end end end}
timer={Simple=function(_,fn) simple[#simple+1]=fn end,Create=noop,Remove=noop,Exists=function() return false end}
local function run() local queue=simple simple={} for _,fn in ipairs(queue) do fn() end return #queue end
local pooled={}
util={AddNetworkString=function(name) pooled[name]=true end,NetworkStringToID=function(name) return pooled[name] and 1 or 0 end,
 TableToJSON=function() return '{}' end,JSONToTable=function() return nil end,PrecacheModel=noop,IsValidModel=function() return true end}
local function read(default) if #reads>0 then return table.remove(reads,1) end return default end
net={Receive=function(name,fn) receivers[name]=fn end,
 Start=function(name) started={name=name,values={}} end,
 Send=function(ply) started.to=ply written[#written+1]=started end,SendToServer=function() started.to='server' written[#written+1]=started end,Broadcast=noop,
 ReadString=function() return read('') end,ReadBool=function() return read(false) end,ReadUInt=function() return read(0) end,ReadEntity=function() return read(nil) end}
for _,name in ipairs({'WriteString','WriteBool','WriteUInt','WriteEntity','WriteFloat'}) do net[name]=function(v) started.values[#started.values+1]=v end end
local function receive(name,ply,...) reads={...} receivers[name](0,ply) reads={} end
for i,name in ipairs({'CLASS_COMBINE','CLASS_COMBINE_GUNSHIP','CLASS_COMBINE_HUNTER','CLASS_METROPOLICE','CLASS_MANHACK','CLASS_SCANNER',
 'CLASS_STALKER','CLASS_PROTOSNIPER','CLASS_MILITARY','CLASS_PLAYER_ALLY','CLASS_PLAYER_ALLY_VITAL','CLASS_CITIZEN_PASSIVE','CLASS_CITIZEN_REBEL',
 'CLASS_VORTIGAUNT','CLASS_HACKED_ROLLERMINE'}) do _G[name]=i end
D_LI,D_HT=3,1
player={GetAll=function() return {} end}
list={Get=function() return {} end,Set=noop,GetForEdit=function() return {} end}
player_manager={AddValidModel=noop,AddValidHands=noop,RemoveValidModel=noop,TranslateToPlayerModelName=function(m) return m end,AllValidModels=function() return {} end}
file={Exists=function() return false end,Read=function() return nil end,Write=noop,CreateDir=noop}
concommand={Add=noop}
local function convar() return {GetString=function() return '' end,GetBool=function() return false end,GetInt=function() return -1 end,GetFloat=function() return 0 end} end
function GetConVar() return convar() end
function CreateConVar() return convar() end
function CreateClientConVar() return convar() end
FCVAR_NONE,FCVAR_ARCHIVE,FCVAR_REPLICATED=0,128,8192
cvars={AddChangeCallback=noop}
os.time=os.time or function() return 0 end
-- The engine's own entity methods; materials.lua wraps them on this table, as on Garry's Mod's Entity metatable.
local EntityMeta={}
function FindMetaTable(name) return name=='Entity' and EntityMeta or {} end
function EntityMeta:GetBodygroup(i) return self.body[i] or 0 end
function EntityMeta:SetBodygroup(i,v) self.engineSets=(self.engineSets or 0)+1 self.body[i]=v end
function EntityMeta:GetNumBodyGroups() return 1 end
function EntityMeta:GetBodyGroups() return {} end
function EntityMeta:GetBodygroupCount() return 1 end
function EntityMeta:GetBodygroupName() return '' end
function EntityMeta:FindBodygroupByName() return -1 end
function EntityMeta:SetBodyGroups() end
function EntityMeta:GetMaterials() return {} end
function EntityMeta:GetSubMaterial() return '' end
function EntityMeta:SetSubMaterial() end
function EntityMeta:SetNW2Int(k,v) self.nw[k]=v end function EntityMeta:GetNW2Int(k,d) local v=self.nw[k] if v==nil then return d end return v end
function EntityMeta:SetNW2String(k,v) self.nw[k]=v end function EntityMeta:GetNW2String(k,d) local v=self.nw[k] if v==nil then return d end return v end
function EntityMeta:IsPlayer() return self.player==true end
function EntityMeta:GetModel() return self.model end
function EntityMeta:SetModel(m) self.model=m end
function EntityMeta:GetInfo(name) return self.info[name] or '' end
function EntityMeta:SetupHands() end
function EntityMeta:Alive() return true end
function EntityMeta:EntIndex() return 1 end
local function entity(fields) fields.body,fields.nw,fields.info=fields.body or {},fields.nw or {},fields.info or {} return setmetatable(fields,{__index=EntityMeta}) end
-- A character with 40 parts (the engine holds 31 of them, the rest are networked by index): part 3 is authored hidden.
local MATERIALS={}
for i=1,40 do MATERIALS[i]={name='part'..i,defaultHidden=i==3} end
local ASSET=string.rep('ab',32)
local RIG={key=string.rep('c',32),asset=ASSET,model='models/mmd/cccccccccccccccc/x.mdl',role='player',materials=MATERIALS,generator=1,version=1,
 scale=3,animation={profile='player_female'}}
local ARMS={key=string.rep('d',32),asset=ASSET,model='models/mmd/dddddddddddddddd/arms.mdl',role='arms',generator=1,version=1}
mmdhl={native={GetCapabilities=function() return '{}' end},L=function(key) return key end,Localize=function(s) return s end,
 Decode=function() return {} end,actorRegistrations={},CanUseAsset=function() return true end,NoteActorUse=noop,
 IsClientOnly=function() return false end,InvalidateEntityList=noop,
 CompleteRig=function(rig) return rig end,BriefRig=function(rig) return rig end}
mmdhl.IsMMD=function(e) return IsValid(e) and e.nw.MMDHLAsset~=nil and e.nw.MMDHLAsset~='' end
mmdhl.GetAsset=function(e) return e.nw.MMDHLAsset or '' end
mmdhl.GetRig=function(e) return mmdhl.IsMMD(e) and e.boundRig or nil end
mmdhl.AttachNative=function(e,id,options) e.nw.MMDHLAsset=id e.boundRig=options.rigManifest or RIG e.attached=(e.attached or 0)+1 return e.boundRig end
dofile(folder..'/materials.lua')
-- The parts a player shows now: true where a part is visible.
local function shown(e) local out={} for i=1,#MATERIALS do out[i]=mmdhl.IsMaterialVisible(e,i-1) end return out end
local function same(a,b) for i=1,#MATERIALS do if a[i]~=b[i] then return false,i end end return true end
-- What a preset hides: parts 2 and 35 hidden, the authored-hidden part 3 shown, the rest shown.
local PRESET={} for i=1,#MATERIALS do PRESET[i]=i~=2 and i~=35 end
local AUTHORED={} for i=1,#MATERIALS do AUTHORED[i]=i~=3 end
-- Sandbox's player class at each spawn and Enhanced PlayerModel Selector: every bodygroup from cl_playerbodygroups.
local function sweep(p)
 local groups=string.Explode(' ',p:GetInfo('cl_playerbodygroups'))
 for k=0,p:GetNumBodyGroups()-1 do p:SetBodygroup(k,tonumber(groups[k+1]) or 0) end
end
local function reply(p,asset,visible)
 local values={asset,visible and #visible or 0}
 for _,v in ipairs(visible or {}) do values[#values+1]=v end
 clock=clock+1
 receive('mmdhl_player_parts',p,unpack(values))
end

if scenario=='sweep' then
 dofile(folder..'/actors.lua')
 local p=entity({player=true,model=RIG.model,info={cl_playerbodygroups='0',cl_playermodel='mmd_cccccccccccccccc'}})
 mmdhl.actorRegistrations[RIG.model]={rig=RIG,arms=ARMS}
 -- A character chosen with a player model selector: the server attaches it and asks the player's client.
 check(mmdhl.AttachRegisteredPlayer(p)==true,'the registered player model is attached')
 local ask=written[#written]
 check(ask and ask.name=='mmdhl_player_parts' and ask.to==p and ask.values[1]==ASSET,'the server asks the client for the parts')
 check(same(shown(p),AUTHORED),'before the answer: the authored look')
 -- An answer for another character, or one with nothing, changes nothing.
 reply(p,string.rep('ef',32),PRESET)
 check(same(shown(p),AUTHORED),'an answer for another character is ignored')
 reply(p,ASSET,PRESET)
 check(same(shown(p),PRESET),'the answer is applied')
 check(p.MMDHLPlayerSelection.options.bodygroups and p.MMDHLPlayerSelection.options.bodygroups[2]==false,'and kept for respawns')
 -- The gamemode's pass over every bodygroup puts back cl_playerbodygroups ("0": the authored look) ...
 sweep(p)
 check(same(shown(p),AUTHORED),'the pass set the authored look')
 -- ... and the preset goes back on the next tick.
 check(run()==1,'one tick scheduled after the pass')
 check(same(shown(p),PRESET),'the preset is back after the pass')
 -- A second pass in the same tick schedules nothing more.
 sweep(p) sweep(p)
 check(run()==1,'a pass already pending schedules no second tick')
 check(same(shown(p),PRESET),'the preset is back after two passes')
 -- A tool that sets one part (not a pass from group 0) keeps it.
 p:SetBodygroup(6,1)
 check(run()==0,'a single part changes nothing else')
 check(shown(p)[6]==false,'the tool\'s part stays hidden')
 mmdhl.ApplyBodygroupState(p,PRESET)
 -- A pass that sets other parts than cl_playerbodygroups (a tool setting the whole model) keeps them.
 for k=0,p:GetNumBodyGroups()-1 do p:SetBodygroup(k,k==7 and 1 or 0) end
 check(run()==1,'the tool\'s pass schedules a check')
 check(shown(p)[7]==false and shown(p)[2]==true,'the tool\'s own parts stay')
 -- A respawn: the gamemode's pass, then the selection's restore and the check.
 mmdhl.ApplyBodygroupState(p,PRESET)
 hooks.PlayerSpawn['MMDHL.RestorePlayerChoice'](p)
 sweep(p)
 run()
 check(same(shown(p),PRESET),'after a respawn: the preset')
 -- Another player model (the selector's next choice): no answer for the old character is taken.
 p.MMDHLPlayerSelection=nil p.model='models/player/kleiner.mdl'
 reply(p,ASSET,AUTHORED)
 check(p.MMDHLPlayerSelection==nil,'no selection: an answer is ignored')
 -- A player model without a chosen preset keeps what the gamemode set.
 p.model=RIG.model
 check(mmdhl.AttachRegisteredPlayer(p)==true,'attached again')
 reply(p,ASSET,nil)
 check(p.MMDHLPlayerSelection.options.bodygroups==nil,'no preset: nothing kept')
 p.info.cl_playerbodygroups='0 0 1'
 sweep(p)
 check(run()==0,'no preset: no check after a pass')
 check(shown(p)[2]==false,'no preset: cl_playerbodygroups applies')
elseif scenario=='pace' then
 dofile(folder..'/actors.lua')
 local p=entity({player=true,model=RIG.model,info={cl_playerbodygroups='0'}})
 mmdhl.actorRegistrations[RIG.model]={rig=RIG,arms=ARMS}
 mmdhl.AttachRegisteredPlayer(p)
 reply(p,ASSET,PRESET)
 -- Within a tenth of a second of the last, a message is dropped.
 receive('mmdhl_player_parts',p,ASSET,#AUTHORED,unpack(AUTHORED))
 check(same(shown(p),PRESET),'a message right after another is dropped')
 clock=clock+1
 -- More than 512 parts are not read past 512, and a model changed since is not touched.
 local long={} for i=1,1023 do long[i]=true end
 receive('mmdhl_player_parts',p,ASSET,1023,unpack(long))
 check(#p.MMDHLPlayerSelection.options.bodygroups==512,'at most 512 parts are kept')
 clock=clock+1
 p.model='models/other.mdl'
 receive('mmdhl_player_parts',p,ASSET,#PRESET,unpack(PRESET))
 check(#p.MMDHLPlayerSelection.options.bodygroups==512,'another model: the message is ignored')
elseif scenario=='client' then
 local presets={Default={visible={true,false,true}},New={visible={false,true,true}},['2024']={visible={true,true,false}}}
 local entry={id=ASSET,settings={bodygroups={presets=presets,default='Default'}}}
 mmdhl.library={Row=function(id) return id==ASSET and entry or nil end,Update=noop}
 mmdhl.UI=nil
 dofile(folder..'/bodygroups.lua')
 dofile(folder..'/actors.lua')
 local function preset() return mmdhl.PlayerBodygroupPreset(ASSET) end
 check(preset()=='Default','nothing chosen: the default preset')
 entry.settings.playerBodygroups='New' check(preset()=='New','a preset chosen on the panel')
 entry.settings.playerBodygroups='' check(preset()=='','the authored look chosen on the panel')
 entry.settings.playerBodygroups=false check(preset()=='Default','false follows the default')
 entry.settings.playerBodygroups='Gone' check(preset()=='Default','a chosen preset deleted since: the default')
 entry.settings.playerBodygroups=2024 check(preset()=='2024','a numeric name read back as a number')
 entry.settings.bodygroups.default=nil entry.settings.playerBodygroups=nil
 check(preset()=='' and mmdhl.PlayerModelParts(ASSET)==nil,'no default and nothing chosen: the authored look')
 entry.settings.bodygroups.default='Default' entry.settings.playerBodygroups='New'
 -- The server's question is answered with the chosen preset's parts.
 pooled.mmdhl_player_parts=true
 receivers.mmdhl_player_parts(0)
 check(#written==0,'a question with no character sends nothing')
 reads={ASSET} receivers.mmdhl_player_parts(0) reads={}
 local answer=written[#written]
 check(answer and answer.name=='mmdhl_player_parts' and answer.to=='server','the client answers')
 check(answer.values[1]==ASSET and answer.values[2]==3 and answer.values[3]==false and answer.values[4]==true and answer.values[5]==true,'with New\'s parts')
 -- A change in the editor reaches the server only while the character is this player's player model.
 local me=entity({player=true,nw={MMDHLAsset=ASSET,MMDHLRole='ragdoll'}})
 function LocalPlayer() return me end
 local before=#written
 mmdhl.PlayerPartsChanged(ASSET)
 check(#written==before,'not this player\'s player model: nothing sent')
 me.nw.MMDHLRole='player'
 mmdhl.PlayerPartsChanged(string.rep('ef',32))
 check(#written==before,'another character: nothing sent')
 mmdhl.PlayerPartsChanged(ASSET)
 check(#written==before+1 and written[#written].values[1]==ASSET,'the player model\'s character: sent')
 -- A server without the Model Hotloader is told nothing.
 pooled.mmdhl_player_parts=nil
 mmdhl.PlayerPartsChanged(ASSET)
 check(#written==before+1,'a server that does not pool the message gets nothing')
elseif scenario=='panel' then
 -- The library panel's Use as player model keeps the preset chosen on it (false: the default's own choice).
 local updates={}
 local presets={Default={visible={true,false}},New={visible={false,true}}}
 local row={id=ASSET,settings={bodygroups={presets=presets,default='Default'}}}
 mmdhl.library={Row=function(id) return id==ASSET and row or nil end,
  Update=function(id,changes) updates[#updates+1]={id=id,changes=changes} return true end}
 dofile(folder..'/bodygroups.lua')
 local text=assert(io.open(slices,'rb')):read('*a')
 local PANEL={}
 local chunk=assert(loadstring('local PANEL,library=...\nlocal L=mmdhl.L\n'..text:match('%-%- slice place\r?\n(.-)%-%- end place')))
 chunk(PANEL,mmdhl.library)
 local requested
 mmdhl.GetGlobalSettings=function() return {} end mmdhl.GetArmsParts=function() return {} end
 mmdhl.RequestSpawn=function(id,options) requested=options return true end
 mmdhl.CloseLibrary=noop
 local panel={selected=ASSET,mode='library',actorGender='female',ScaleMultiplier={GetValue=function() return 1 end},
  SetStatus=noop,EnableActions=noop}
 local function place(role,choice) panel.bodygroupPreset=choice updates={} PANEL.Place(panel,role) return updates[1] and updates[1].changes end
 local changes=place('player','New')
 check(changes and changes.playerBodygroups=='New','a preset chosen for the player model is kept')
 check(requested.bodygroups and requested.bodygroups[1]==false,'and sent with the request')
 changes=place('player','Default')
 check(changes.playerBodygroups==false,'the default preset: false, which follows the default')
 changes=place('player','')
 check(changes.playerBodygroups=='','the authored look chosen while a default exists')
 changes=place('citizen','New')
 check(changes.playerBodygroups==nil,'an NPC spawn keeps no player choice')
 check(changes.spawn and changes.spawn.scaleMultiplier==1,'the size is still kept')
else
 error('unknown scenario '..tostring(scenario))
end
print('PASS '..scenario)
