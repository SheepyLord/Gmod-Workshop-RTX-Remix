-- ADR 0514: the Model Hotloader's library keeps a brief of each character's manifest instead of the manifest, and the
-- briefs in an index file between sessions. The shipped library.lua is loaded whole in the client realm, as often as a
-- scenario starts the game, on a disk of JSON text with a small JSON reader and writer; the characters, their settings
-- and the index are files, and each decode of a manifest is counted. One scenario per run; prints PASS <scenario>.
local source,scenario=unpack(arg)
SERVER,CLIENT=false,true
local function noop() end
local function eq(a,b,why) if a~=b then error((why or '')..': '..tostring(a)..' ~= '..tostring(b),2) end end
function istable(v) return type(v)=='table' end
function isstring(v) return type(v)=='string' end
function isnumber(v) return type(v)=='number' end
function isbool(v) return type(v)=='boolean' end
function isfunction(v) return type(v)=='function' end
function IsValid(v) return istable(v) and v.valid~=false end
function Color(...) return {...} end
function ErrorNoHalt(text) error(text) end
function MsgN() end
function string.Trim(s) return (tostring(s):gsub('^%s+',''):gsub('%s+$','')) end
function table.Copy(value)
 if not istable(value) then return value end
 local copy={} for k,v in pairs(value) do copy[k]=table.Copy(v) end return copy
end
function table.GetKeys(t) local out={} for k in pairs(t) do out[#out+1]=k end return out end
function table.Count(t) local n=0 for _ in pairs(t) do n=n+1 end return n end
utf8=utf8 or {len=function(s) return #s end}
FCVAR_ARCHIVE,NOTIFY_GENERIC,NOTIFY_ERROR=128,0,1
-- JSON, objects with their keys in order as the importer writes them. Like GMod's reader: nil for text that is not JSON.
local asGMod=false
local function encode(v,pretty)
 if istable(v) then
  if #v>0 or next(v)==nil and v.array then local out={} for i,x in ipairs(v) do out[i]=encode(x,pretty) end return '['..table.concat(out,',')..']' end
  local keys,out={},{} for k in pairs(v) do if k~='array' then keys[#keys+1]=tostring(k) end end table.sort(keys)
  for i,k in ipairs(keys) do out[i]=string.format('%q',k)..(pretty and ': ' or ':')..encode(v[k]==nil and v[tonumber(k)] or v[k],pretty) end
  return '{'..table.concat(out,pretty and ',\n ' or ',')..'}'
 end
 if isstring(v) then return '"'..v:gsub('[\\"]','\\%0'):gsub('\n','\\n')..'"' end
 if isnumber(v) then
  -- GMod's writer is a unit off in the seventeenth digit now and then (seen in the game, 2026-12-23); here at each number that needs one.
  if asGMod and tonumber(string.format('%.16g',v))~=v then v=v*(1+2^-52) end
  local short=string.format('%.14g',v) return tonumber(short)==v and short or (string.format('%.17g',v))
 end
 return tostring(v)
end
local function decode(s)
 local at=1
 local function skip() at=s:find('[^ \t\r\n]',at) or #s+1 end
 local value
 local function text()
  local out,from={},at+1
  while true do
   local stop=s:find('["\\]',from) if not stop then error('text') end
   out[#out+1]=s:sub(from,stop-1)
   if s:byte(stop)==34 then at=stop+1 return table.concat(out) end
   local c=s:sub(stop+1,stop+1) out[#out+1]=c=='n' and '\n' or c from=stop+2
  end
 end
 function value()
  skip() local c=s:sub(at,at)
  if c=='{' then
   local t={} at=at+1 skip() if s:sub(at,at)=='}' then at=at+1 return t end
   while true do
    skip() if s:sub(at,at)~='"' then error('key') end
    local k=text() skip() if s:sub(at,at)~=':' then error('colon') end at=at+1
    t[tonumber(k) or k]=value() skip() local e=s:sub(at,at) at=at+1
    if e=='}' then return t elseif e~=',' then error('object') end
   end
  elseif c=='[' then
   local t={} at=at+1 skip() if s:sub(at,at)==']' then at=at+1 return t end
   while true do t[#t+1]=value() skip() local e=s:sub(at,at) at=at+1 if e==']' then return t elseif e~=',' then error('array') end end
  elseif c=='"' then return text() end
  for word,v in pairs({['true']=true,['false']=false}) do if s:sub(at,at+#word-1)==word then at=at+#word return v end end
  local n=s:match('^-?[%d%.eE+-]+',at) if not n then error('value') end at=at+#n return tonumber(n)
 end
 local ok,v=pcall(function() local v=value() skip() if at<=#s then error('more') end return v end)
 return ok and v or nil
end
local function same(a,b,where)
 if type(a)~=type(b) then error(where..': '..tostring(a)..' ~= '..tostring(b),0) end
 if not istable(a) then if a~=b then error(where..': '..tostring(a)..' ~= '..tostring(b),0) end return end
 if getmetatable(a) or getmetatable(b) then error(where..': not a plain table',0) end
 for k,v in pairs(a) do same(v,b[k],where..'.'..tostring(k)) end
 for k in pairs(b) do if a[k]==nil then error(where..'.'..tostring(k)..': only in the second',0) end end
end
-- The disk.
local disk,times={}, {}
local shorten -- a write that a full disk cuts short
local opened={} -- settings files read
file={Read=function(p) if disk[p] and p:find('^mmd_hotloader/library/%x') then opened[#opened+1]=p end return disk[p] end,Exists=function(p) return disk[p]~=nil end,CreateDir=noop,
 Write=function(p,v) disk[p]=shorten and v:sub(1,shorten) or v times[p]=(times[p] or 0)+1 end,
 Delete=function(p) disk[p]=nil end,
 Rename=function(a,b) assert(disk[a]~=nil and disk[b]==nil,'rename over a file') disk[b],disk[a]=disk[a],nil return true end,
 Time=function(p) return disk[p] and (times[p] or 1) or 0 end,Size=function(p) return disk[p] and #disk[p] or -1 end,
 Find=function(pattern)
  local dirs,seen={},{}
  if pattern=='mmd_hotloader/assets/*' then
   for p in pairs(disk) do local id=p:match('^mmd_hotloader/assets/(%x+)/') if id and not seen[id] then seen[id]=true dirs[#dirs+1]=id end end
  end
  table.sort(dirs) return {},dirs
 end}
local decodes,decoded=0,0
util={JSONToTable=function(v)
  local t=isstring(v) and decode(v) or nil
  if t and t.sourceHash then decodes=decodes+1 end decoded=decoded+(isstring(v) and #v or 0) return t
 end,TableToJSON=function(v) asGMod=true local text=encode(v) asGMod=false return text end,AddNetworkString=noop}
game={SinglePlayer=function() return true end,IsDedicated=function() return false end}
net={Receive=noop,Start=noop,WriteString=noop,WriteUInt=noop,SendToServer=noop}
function LocalPlayer() return {valid=true} end
notification={AddLegacy=noop} concommand={Add=noop} cvars={AddChangeCallback=noop}
function CreateClientConVar() return {GetBool=function() return false end} end
function GetConVar() return nil end
local function hex(n) return string.format('c%063x',n) end -- (an id of digits alone would come back from JSON as a number)
local function path(id) return 'mmd_hotloader/assets/'..id..'/manifest.json' end
-- A manifest with every key the importer writes that something reads.
local function manifest(n)
 local m={id=hex(n),version=5,sourceHash=hex(900+n),name=n==9 and '' or 'Character '..n..(n%3==0 and ' "quoted" \\ name' or ''),vertices=1000+n,triangles=2000+n,bones=6,rigidBodies=n,joints=2,softBodies=0,
  bounds={{-1.5,0,-2},{1.5,20.25+n,2}},warnings=n%2==0 and {'Large texture a.png','Skipped joint b: broken'} or {array=true},
  boneList={},materials={},morphInfo={{name='blink',category=2,type=1}},morphs={'blink'},textures={hex(500+n)}}
 for i,b in ipairs({{'全ての親','master'},{'頭','Head'},{'左足首','LeftFoot'},{'髪1','hair'},{'other','HEAD'},{'最後',''}}) do
  m.boneList[i]={name=b[1],english=b[2],parent=i-2,position={i+n/8,18.5+i+(n%2)*.15228749811649323,-.125*i-(n%2)*5.684341886080802e-14}}
 end
 for i=1,3 do m.materials[i]={name='Part '..i..' "materials":[',base=hex(700+10*n+i),alpha=i==2 and 0 or 1,diffuse={1,.5,.25},note='],"morphInfo":'} end
 if n%2==1 then m.bounds[1][3]=-1.2529988288879395 end
 if n==4 then m.vrm={version='1.0',meta={allowRedistribution=false,authors={'someone'}},springBone={joints={{1},{2}},colliders={{1}}}} end
 if n==5 then m.conversion={format='fbx',materials={'of the source'},morphInfo={1}} end
 return m
end
local function put(n,change) local m=manifest(n) if change then change(m) end disk[path(hex(n))]=encode(m) times[path(hex(n))]=(times[path(hex(n))] or 0)+1 end
for n=1,12 do put(n) end
disk['mmd_hotloader/library/'..hex(2)..'.json']=encode({version=1,name='Mine',favorite=true,folder='Heroes/Old'})
disk['mmd_hotloader/library/'..hex(3)..'.json']=encode({version=1,deleted=true})
-- A start of the game: the add-on's Lua from nothing, on the same disk. Every second one has natives that tell a file's size and time.
local library,hooks,timers,cleanups,early
local starts,asked=0,0
local function start()
 hooks,timers={}, {}
 hook={Add=function(event,key,fn) hooks[event]=hooks[event] or {} hooks[event][key]=fn end,
  Run=function(event,...) for _,fn in pairs(hooks[event] or {}) do fn(...) end end,Remove=noop}
 timer={Simple=function(_,fn) timers[#timers+1]=fn end,Create=function(name,_,_,fn) timers[name]=fn end,
  Remove=function(name) timers[name]=nil end,Exists=function(name) return timers[name]~=nil end}
 function RealTime() return 1000 end CurTime,SysTime=RealTime,RealTime
 cleanups={} mmdhl={native={DeleteAssets=function(list) cleanups[#cleanups+1]=list return '{}' end,GetSourcePaths=function() return encode({[hex(6)]={source='C:/models/six.pmx'}}) end},
  L=function(v) return v end,Localize=function(v) return v end,Decode=function(v,err) if v==nil then return nil,err end return isstring(v) and decode(v) or v end}
 decodes,decoded=0,0 starts=starts+1
 if starts%2==0 then mmdhl.CacheFile=function(p) asked=asked+1 p='mmd_hotloader/'..p if not disk[p] then return -1 end return file.Size(p),file.Time(p) end end
 opened={}
 dofile(source..'/library.lua') library=mmdhl.library
 -- Nothing heavy while the file loads: the list comes with the next tick, or as soon as something asks for it.
 eq(decoded,0,'work while the file loads') eq(library.revision,nil,'listed while the file loads') eq(#timers,1,'the first listing')
 if early then early() elseif starts%3==0 then eq(select('#',hooks.InitPostEntity['MMDHL.LibraryList']()),0,'the hook returns something, which ends the event for other add-ons') local revision=library.revision eq(revision,1) table.remove(timers)() eq(library.revision,revision,'listed twice') else table.remove(timers)() end
end
local Index='mmd_hotloader/library_index.json'
local function snapshot() local out={} for id,row in pairs(library.Rows()) do out[id]=table.Copy(row) end return out end
-- What the list has to be, worked out from the files alone.
local function expected()
 local out={}
 for p,text in pairs(disk) do
  local id=p:match('^mmd_hotloader/assets/(%x+)/manifest%.json$')
  local settings=id and decode(disk['mmd_hotloader/library/'..id..'.json'] or '') or {}
  local m=id and not settings.deleted and decode(text)
  if m then
   out[id]={id=id,settings=settings,name=settings.name or m.name,source=id==hex(6) and 'C:/models/six.pmx' or '',
    info={name=m.name,vertices=m.vertices,bones=m.bones,rigidBodies=m.rigidBodies,warnings=m.warnings,bounds=m.bounds,vrm=m.vrm and true,conversion=m.conversion and true,
     head=m.boneList[5].position,foot=m.boneList[3].position}}
  end
 end
 return out
end
start()
eq(decodes,11,'the first start reads each listed manifest once')
same(snapshot(),expected(),'rows')
eq(rawget(library,'entries'),nil,'the package read library.entries')
if scenario=='restart' then
 -- (Written at the end of the map start's listing; nothing is written while the player plays.)
 assert(disk[Index],'no index written') eq(disk['mmd_hotloader/library_index_new.json'],nil,'the staged file left behind')
 local before=snapshot()
 eq(#cleanups,0,'the whole cache was read for a clean-up of nothing')
 disk['mmd_hotloader/cleanup.json']='["assets/'..hex(40)..'/materials-v5.gma"]' start() eq(#cleanups,1,'what the last session could not delete') eq(cleanups[1],'[]') disk['mmd_hotloader/cleanup.json']=nil
 start() eq(#cleanups,0) eq(decodes,0,'the next start decoded manifests')
 same(snapshot(),before,'the list from the index') same(snapshot(),expected(),'rows')
 eq(times['mmd_hotloader/library_index_new.json'],1,'an unchanged index written again')
 -- What changed since is read, and nothing else: another size, another time alone, a new character, one that is gone.
 put(7,function(m) m.name='Renamed' end) times[path(hex(8))]=9
 put(20) disk[path(hex(1))]=nil
 start() eq(decodes,3,'changed manifests') same(snapshot(),expected(),'rows after changes') eq(library.Row(hex(7)).name,'Renamed')
 local written=disk[Index] put(22) library.Add({hex(22)}) eq(disk[Index],written,'written while the player plays') eq(next(timers),nil,'a timer')
 hooks.ShutDown['MMDHL.LibraryIndex']() assert(disk[Index]~=written,'not written at the end of the map')
 start() eq(decodes,0,'the index follows the changes at a shutdown too') same(snapshot(),expected(),'rows')
 -- A character that was deleted, shown again.
 disk['mmd_hotloader/library/'..hex(3)..'.json']=nil library.Relist() eq(decodes,1,'a character shown again') same(snapshot(),expected(),'rows')
elseif scenario=='damaged' then
 local good=disk[Index]
 local row=function(change) local data=decode(good) for _,r in ipairs(data.rows) do if r[4] then change(r) end end return encode(data) end
 local alone=function(change) local data=decode(good) for _,r in ipairs(data.rows) do if not r[4] then change(r) end end return encode(data) end
 local cases={['missing']=false,['empty']='',['garbage']='not JSON at all',['a list']='[1,2,3]',['no rows']='{"version":2}',['rows of another kind']='{"rows":"x","version":2}',
  ['another version']=(good:gsub('"version":2}$','"version":1}')),
  ['another size']=row(function(r) r[2]=r[2]+1 end),['another time']=row(function(r) r[3]=r[3]+1 end),['size as text']=row(function(r) r[2]=tostring(r[2]) end),
  ['ids of another kind']=row(function(r) r[1]='../'..r[1] end),['no brief']=row(function(r) r[4]=nil end),['a brief of another kind']=row(function(r) r[4]='x' end),
  ['a number for a name']=row(function(r) r[4].name=5 end),['text for vertices']=row(function(r) r[4].vertices='many' end),
  ['numbers for warnings']=row(function(r) r[4].warnings={1} end),['one bound']=row(function(r) r[4].high=nil end),['a bound of another kind']=row(function(r) r[4].low={1,2,3} end),
  ['a place of two numbers']=row(function(r) r[4].head='1 2' end),['a place of words']=row(function(r) r[4].foot='1 2 three' end),['a place of four numbers']=row(function(r) r[4].head='1 2 3 4' end)}
 for at=1,#good-1,math.floor(#good/23) do cases['cut at '..at]=good:sub(1,at) end
 for name,text in pairs(cases) do
  disk[Index]=text or nil start()
  local ok,why=pcall(same,snapshot(),expected(),'rows') if not ok then error(name..': '..why) end
  eq(decodes,11,name..': manifests read')
  start() eq(decodes,0,name..': the index was not made again')
 end
 -- Places the index has no form for: the manifest is read at each start, and its row shows them as they are.
 put(10,function(m) m.bounds[3]={7,8,9} end) put(12,function(m) m.boneList[3].position={1,2,3,4} end)
 for turn=1,3 do start() same(snapshot(),expected(),'rows') eq(decodes,2,'start '..turn..', two manifests with other places: manifests read') end
 put(10) put(12) start() start() eq(decodes,0,'back in the index') good=disk[Index]
 -- The row of a deleted character: its settings alone.
 local hidden=0 alone(function(r) hidden=hidden+1 eq(r[1],hex(3)) eq(r[2],false) end) eq(hidden,1,'rows without a brief')
 for name,text in pairs({['a brief of another kind']=alone(function(r) r[2]=1 r[3]=1 r[4]='x' end),['nothing']=alone(function(r) for k=2,7 do r[k]=false end end),['a number for the text']=alone(function(r) r[7]=5 end)}) do
  disk[Index]=text start() same(snapshot(),expected(),'rows') eq(decodes,0,'deleted, '..name..': manifests read')
 end
elseif scenario=='written' then
 local good=disk[Index]
 put(7,function(m) m.name='Renamed' end) shorten=40 start() shorten=nil
 eq(disk[Index],good,'a write cut short replaced the index') eq(disk['mmd_hotloader/library_index_new.json'],nil,'and stayed behind')
 start() eq(decodes,1,'the old index still counts for what did not change') same(snapshot(),expected(),'rows')
elseif scenario=='whole' then
 -- Another add-on reads library.entries: the old table, plain, whole and the same to iterate, current from then on.
 local function old()
  local out={}
  for id,row in pairs(expected()) do out[id]={id=id,settings=row.settings,name=row.name,source=row.source,info=decode(disk[path(id)])} end
  return out
 end
 same(library.entries,old(),'entries') eq(library.entries,library.entries,'one table')
 local keys={} for k in pairs(library.entries[hex(4)]) do keys[#keys+1]=k end table.sort(keys) eq(table.concat(keys,' '),'id info name settings source')
 local first=library.entries[hex(4)].info
 put(7,function(m) m.name='Renamed' end) put(21) disk[path(hex(1))]=nil
 same(library.Refresh(),old(),'after a rebuild') eq(library.entries[hex(4)].info,first,'an unchanged manifest is the same table')
 put(8,function(m) m.vertices=5 end) library.Add({hex(8)}) same(library.entries,old(),'after an addition')
 assert(library.Update(hex(8),{favorite=true})) same(library.entries,old(),'after a change of settings')
elseif scenario=='manifest' then
 for n=1,12 do same(library.Manifest(hex(n)),decode(disk[path(hex(n))]),'manifest '..n) end
 eq(decodes,23,'each decoded once more') library.Manifest(hex(12)) library.Manifest(hex(9)) eq(decodes,23,'the last few are kept')
 library.Manifest(hex(1)) eq(decodes,24,'an earlier one is not')
 put(9,function(m) m.name='Again' end) eq(library.Manifest(hex(9)).name,'Again','a manifest written again')
 disk[path(hex(9))]=nil eq(library.Manifest(hex(9)),nil,'one that is gone')
 eq(library.Manifest('../'..hex(1)),nil) eq(library.Manifest(nil),nil)
elseif scenario=='materials' then
 for n=1,12 do
  local whole=decode(disk[path(hex(n))]).materials
  if n~=3 then same(library.Materials(hex(n)),whole,'materials '..n) else eq(library.Materials(hex(n)),nil,'a deleted character') end
 end
 -- Read alone, except beside a nested key of the same name (character 5).
 eq(decodes,12,'whole manifests read for them')
 put(6,function(m) m.materials[1].base=hex(1) end) library.Relist() eq(library.Materials(hex(6))[1].base,hex(1),'a manifest written again')
 -- Laid out by something else.
 disk[path(hex(7))]=encode(manifest(7),true) library.Relist() same(library.Materials(hex(7)),manifest(7).materials,'spaced out')
 put(8,function(m) m.materials=nil end) library.Relist() eq(library.Materials(hex(8)),nil,'none')
 decoded=0 for _=1,50 do library.Materials(hex(6)) end eq(decoded,0,'kept while the manifest stays')
elseif scenario=='planted' then
 -- The index says what the list shows. A licence is always read from the manifest.
 local data=decode(disk[Index]) for _,r in ipairs(data.rows) do if r[4] then r[4].vrm=nil r[4].name='Planted' r[4].extra={1,2,3} end end disk[Index]=encode(data)
 start() eq(library.Row(hex(4)).name,'Planted') eq(library.Row(hex(4)).info.extra,nil,'an unknown field kept')
 eq(library.Row(hex(4)).info.vrm,nil) local short,_,allowed=mmdhl.VrmSummary(library.Manifest(hex(4)))
 assert(short and allowed==false,'the licence') eq(library.Manifest(hex(4)).name,'Character 4')
elseif scenario=='on_demand' then
 -- Whoever asks before that tick gets the whole list, whatever they ask for; the tick then has nothing left to do.
 local want=expected()
 for name,ask in pairs({Rows=function() return table.Count(library.Rows())==11 end,Row=function() return library.Row(hex(7)).name=='Character 7' end,entries=function() return library.entries[hex(7)].info.boneList~=nil end,
  Folders=function() return library.Folders()[1]=='Heroes' end,Materials=function() return #library.Materials(hex(7))==3 end,Refresh=function() return library.Refresh()[hex(7)].name=='Character 7' end,
  Add=function() library.Add({hex(7)}) return table.Count(library.Rows())==11 end,Update=function() return library.Update(hex(7),{favorite=true}) and library.Row(hex(7)).settings.favorite end,
  MoveToFolder=function() return library.MoveToFolder({hex(2)},'') end,SetFitStatus=function() return library.SetFitStatus(hex(7),{ok=true}) end,
  slices=function() library.PrepareWorkshopRefresh(noop)() return library.revision==2 end}) do
  disk['mmd_hotloader/library/'..hex(7)..'.json']=nil disk['mmd_hotloader/library/'..hex(2)..'.json']=encode({version=1,name='Mine',favorite=true,folder='Heroes/Old'}) times['mmd_hotloader/library/'..hex(2)..'.json']=9000+starts
  early=function() assert(ask(),name..': an unfinished list') local revision=library.revision table.remove(timers)() eq(library.revision,revision,name..': listed twice') end start()
  if name~='Update' and name~='MoveToFolder' then same(snapshot(),expected(),name) end
 end
 early=nil disk['mmd_hotloader/library/'..hex(7)..'.json']=nil disk['mmd_hotloader/library/'..hex(2)..'.json']=encode({version=1,name='Mine',favorite=true,folder='Heroes/Old'}) start() same(snapshot(),want,'rows')
elseif scenario=='one_table' then
 -- The rows are one table for as long as the map runs: a listing changes its content, nothing takes its place.
 local list=library.Rows() local four=library.Row(hex(4)) assert(four)
 put(4,function(m) m.name='Other' end) disk[path(hex(5))]=nil put(21) library.Relist()
 eq(library.Rows(),list,'another table after a listing') same(snapshot(),expected(),'rows') eq(list[hex(5)],nil,'a removed character') assert(list[hex(21)] and list[hex(4)]~=four) eq(four.name,'Character 4','a row that a window holds changed')
 library.Add({hex(21)}) eq(library.Rows(),list,'another table after an install')
 -- Read in slices, the old list shows until the last call, and the growing one hangs on an upvalue from its first row.
 put(4,function(m) m.name='Third' end) put(22) local function growing() for i=1,60 do local name,value=debug.getupvalue(library.PrepareWorkshopRefresh,i) if name=='readEntries' then for k=1,60 do local n,v=debug.getupvalue(value,k) if n=='held' then return v.building end end end end end
 local steps,most=0,0 local task=coroutine.create(function() return library.PrepareWorkshopRefresh(function() coroutine.yield() end) end) local ok,commit
 repeat ok,commit=coroutine.resume(task) assert(ok,commit) steps=steps+1 local n=0 for _ in pairs(growing() or {}) do n=n+1 end assert(n>=most and growing(),'the growing list is on the stack alone') most=n
  eq(library.Row(hex(4)).name,'Other','a part of a listing shows') eq(library.Row(hex(22)),nil) until coroutine.status(task)=='dead'
 assert(steps>20 and most==12,steps..' steps, '..most..' rows') commit() eq(library.Rows(),list) same(snapshot(),expected(),'rows after the slices') eq(growing(),nil,'the finished list is still held')
elseif scenario=='settings' then
 -- The player's choices: the next start opens none of the settings files, and lists the same.
 local clock=5000 os.time=function() return clock end
 local function own(n) return 'mmd_hotloader/library/'..hex(n)..'.json' end
 local function save(n,settings) disk[own(n)]=encode(settings) times[own(n)]=clock end
 local function row(id) for _,r in ipairs(decode(disk[Index]).rows) do if r[1]==id then return r end end end
 eq(#opened,2,'files read at the first start') eq(row(hex(2))[7],disk[own(2)],'the text in the index, as it is in the file') assert(row(hex(7))[7]=='','a character without a settings file')
 for turn=1,2 do start() eq(#opened,0,'settings read at a later start') same(snapshot(),expected(),'rows') eq(library.Row(hex(2)).name,'Mine') eq(library.Row(hex(3)),nil,'a deleted character is back') end
 -- What a caller does to a row's settings before it saves them never reaches the next listing.
 library.Row(hex(2)).settings.name='Not saved' library.Relist() eq(library.Row(hex(2)).name,'Mine','an unsaved change was kept')
 -- Changed while the game was closed: that file alone.
 clock=6000 save(2,{version=1,name='Mind',favorite=true,folder='Heroes/Old'}) clock=6100 start() eq(#opened,1) eq(library.Row(hex(2)).name,'Mind','the same length, another time')
 -- Written twice within a second, at one length: each listing shows what the file says, and the index does not vouch for it.
 clock=7000 save(2,{version=1,name='AAAA'}) library.Relist() eq(library.Row(hex(2)).name,'AAAA') save(2,{version=1,name='BBBB'}) library.Relist() eq(library.Row(hex(2)).name,'BBBB','a second write within the second')
 clock=7002 library.Relist() hooks.ShutDown['MMDHL.LibraryIndex']() eq(row(hex(2))[7],nil,'a text that may still change is in the index')
 save(2,{version=1,name='CCCC'}) times[own(2)]=7000 start() eq(library.Row(hex(2)).name,'CCCC','a write after the index was made')
 -- Left alone, it counts.
 clock=7003 library.Relist() hooks.ShutDown['MMDHL.LibraryIndex']() start() eq(#opened,0,'settled') eq(library.Row(hex(2)).name,'CCCC')
 -- A clock that was set back: a file from the future is read every time.
 clock=100 library.Relist() save(2,{version=1,name='DDDD'}) times[own(2)]=9000 for _=1,2 do opened={} library.Relist() eq(#opened,1,'a file from the future') end
 -- Gone: no choices. Nonsense in the index: the file is read.
 clock=9100 disk[own(2)]=nil library.Relist() eq(library.Row(hex(2)).name,'Character 2') save(2,{version=1,name='Mine'}) clock=9200 library.Relist() hooks.ShutDown['MMDHL.LibraryIndex']()
 for i,change in ipairs({function(r) r[7]=5 end,function(r) r[5]='x' end,function(r) r[6]=nil r[7]=nil end,function(r) r[7]={1} end}) do
  local data=decode(disk[Index]) for _,r in ipairs(data.rows) do if r[1]==hex(2) then change(r) end end disk[Index]=encode(data) start() eq(library.Row(hex(2)).name,'Mine','nonsense '..i) eq(#opened,1,'nonsense '..i..' was believed')
 end
elseif scenario=='odd' then
 -- A manifest that no importer writes (a crafted pack): the list is still made, and the others are as they were.
 local good=expected()
 local odd={{boneList=5},{boneList={1,'two',{name={},english=7,position=3},{english='head'}}},{warnings='none',bounds=1,name={1}},{vertices='many',vrm=5,conversion='x'},{materials=3}}
 for i,change in ipairs(odd) do put(20+i,function(m) for k,v in pairs(change) do m[k]=v end end) end
 disk[path(hex(30))]='not a manifest' disk[path(hex(31))]='[]'
 for _=1,2 do
  library.Relist() for id,row in pairs(good) do same(library.Row(id),row,'an ordinary character') end
  for i=1,#odd do assert(library.Row(hex(20+i)),'one is missing') library.Materials(hex(20+i)) library.Manifest(hex(20+i)) end
  eq(library.Row(hex(30)),nil,'a file that is no manifest') mmdhl.VrmSummary(library.Manifest(hex(24)))
  hooks.ShutDown['MMDHL.LibraryIndex']() start()
 end
else
 error('unknown scenario '..scenario)
end
if scenario~='whole' and scenario~='on_demand' then eq(rawget(library,'entries'),nil,'the package read library.entries') end
assert(starts<2 or asked>0,'the natives were not asked')
print('PASS '..scenario)
