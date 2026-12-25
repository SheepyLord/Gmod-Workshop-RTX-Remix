-- ADR 0584: what a guest of a server fetches of its characters, and what that costs the server. The shipped sharing.lua runs twice under
-- LuaJIT, as the server's and as a guest's, with a net between them that delivers one message after the other, and natives over two caches
-- in memory that count what they read. One scenario per run; prints PASS <scenario>.
local source,scenario=unpack(arg)
local function eq(a,b,why) if a~=b then error((why or '')..': '..tostring(a)..' is not '..tostring(b),2) end end
local clock=1000
local texts,made={},0 -- "JSON": a text that stands for a copy of the table
local function copy(v) if type(v)~='table' then return v end local out={} for k,x in pairs(v) do out[k]=copy(x) end return out end
local function encode(v) made=made+1 local s='json:'..made..':' texts[s]=copy(v) return s end
local function hex(n) return string.format('%064x',n) end
local function key(n) return string.format('%032x',n) end
local function hash(text) local h=5381 for i=1,#text do h=(h*33+text:byte(i))%4294967296 end return string.format('%064x',h) end

local guest={valid=true,at={x=0,y=0,z=0}}
function guest:EyePos() return {DistToSqr=function(_,p) return (p.x-self.at.x)^2+(p.y-self.at.y)^2+(p.z-self.at.z)^2 end} end
function guest:IsAdmin() return false end function guest:IsListenServerHost() return false end function guest:SteamID64() return '1' end
function guest:GetInfo() return '' end

local realms={}
local function realm(server)
 local R={cache={},times={},read=0,manifests=0,whole=0,checks={},sent={},inbox={},notices={},progress={},hooks={},later={}}
 local other=function() return realms[server and 'guest' or 'server'] end
 local env setmetatable(R,{__index=function(_,k) return env[k] end})
 local function noop() end
 local message,reader,at
 local handles,serial={},0
 local function handle(v) serial=serial+1 handles[serial]=v return serial end
 local function manifestOf(asset,rigs,sourceOnly)
  R.manifests=R.manifests+1
  local files={}
  local function add(path,derive) local text=R.cache[path] if not text then return false end R.read=R.read+#text if derive then R.whole=R.whole+1 end files[#files+1]={path=path,size=#text,sha256=hash(text),derive=derive} return true end
  for _,name in ipairs({'manifest.json','model.bin'}) do if not add('assets/'..asset..'/'..name) then return nil,'gone from the cache' end end
  if not sourceOnly and not add('assets/'..asset..'/materials-v5.gma','source_materials_v5') then return nil,'no archive' end
  for path in pairs(R.cache) do if path:find('^textures/') and R.uses[asset] and R.uses[asset][path] then add(path) end end
  for _,k in ipairs(rigs) do for _,name in ipairs({'rig.json','carrier.gma'}) do if not add('rigs/'..k..'/'..name) then return nil,'no carrier' end end end
  table.sort(files,function(a,b) return a.path<b.path end)
  return encode({version=1,asset=asset,name='Character '..asset:sub(-2),files=files})
 end
 R.uses={}
 local native={
  GetSharedManifest=function(asset,rigs,sourceOnly) return manifestOf(asset,rigs=='[]' and {} or texts[rigs],sourceOnly) end,
  SharedFileMatches=function(path,size,sha) R.checks[path]=(R.checks[path] or 0)+1 local text=R.cache[path] if not text or #text~=size then return false end R.read=R.read+#text return hash(text)==sha end,
  StartSharedExport=function(path,size,digest) local text=R.cache[path] if not text or #text~=size or hash(text)~=digest then return nil,'Shared source changed; request a fresh manifest' end return handle(string.rep('h',80)..text) end,
  GetSharedExportSize=function(h) local v=handles[h] if type(v)=='table' then if v.late and v.late>0 then v.late=v.late-1 return 0 end v.build() return 1 end return #v end,
  ReadSharedExport=function(h,offset,count) return handles[h]:sub(offset+1,offset+count) end,
  ReleaseSharedExport=function(h) handles[h]=nil end,
  StartSharedMaterialBuild=function(asset) if R.cannotBuild then return nil,'preparation queue is full' end R.builds_begun=(R.builds_begun or 0)+1 return handle({late=R.late or 2,build=function() R.cache['assets/'..asset..'/materials-v5.gma']=R.builds or realms.server.cache['assets/'..asset..'/materials-v5.gma'] end}) end,
  BeginSharedFile=function(path,size,sha,wire) if R.full then return nil,'Not enough free disk space for this model transfer' end return handle({path=path,size=size,sha=sha,wire=wire,text=''}) end,
  AppendSharedChunk=function(h,offset,bytes) local t=handles[h] eq(offset,#t.text,'a chunk out of order') t.text=t.text..bytes return true end,
  CommitSharedFile=function() return true end,
  PollSharedCommit=function(h) local t=handles[h] local text=t.text:sub(81) if #text~=t.size or hash(text)~=t.sha then return nil,'Shared file failed SHA256 verification' end R.cache[t.path]=text handles[h]=nil return true end,
  CancelSharedFile=function(h) R.dropped=(R.dropped or 0)+1 handles[h]=nil end,
 }
 local net={}
 function net.Start(name) message={name=name} end
 local function put(v) message[#message+1]=v end
 for _,n in ipairs({'String','UInt','Bool','Float','Data'}) do net['Write'..n]=function(v) put(v) end net['Read'..n]=function() at=at+1 return reader[at] end end
 local function post() R.sent[#R.sent+1]=message local to=other().inbox to[#to+1]=message end
 function net.Send() post() end net.SendToServer=post net.Broadcast=post
 local receivers={} net.Receive=function(name,fn) receivers[name]=fn end
 function R.deliver() local m=table.remove(R.inbox,1) if not m then return false end reader,at=m,0 if receivers[m.name] then receivers[m.name](0,guest) end return true end
 local hooks=R.hooks
 local E={SERVER=server,CLIENT=not server,net=net,NOTIFY_HINT=3,NOTIFY_ERROR=1,
  istable=function(v) return type(v)=='table' end,isstring=function(v) return type(v)=='string' end,isnumber=function(v) return type(v)=='number' end,isfunction=function(v) return type(v)=='function' end,
  IsValid=function(v) return type(v)=='table' and v.valid~=false end,Color=noop,MsgN=noop,ErrorNoHalt=function(t) error(t) end,
  RealTime=function() return clock end,SysTime=function() R.ticks=(R.ticks or 0)+(R.slow or 0) return clock+R.ticks end,CurTime=function() return clock end,
  LocalPlayer=function() return guest end,player={GetAll=function() return {guest} end,GetHumans=function() return {guest} end},
  game={SinglePlayer=function() return false end,IsDedicated=function() return true end},
  hook={Add=function(e,id,fn) hooks[e]=hooks[e] or {} hooks[e][id]=fn end,Run=function(e,...) for _,fn in pairs(hooks[e] or {}) do fn(...) end end,Remove=noop},
  timer={Simple=function(after,fn) R.later[#R.later+1]={at=clock+after,fn=fn} end,Create=noop,Exists=function() return false end,Remove=noop},concommand={Add=noop},
  notification={AddLegacy=function(text) R.notices[#R.notices+1]=text end},
  file={Read=function() return nil end,Write=noop,CreateDir=noop,Exists=function() return false end,Time=function() return 0 end},
  util={AddNetworkString=noop,TableToJSON=encode,JSONToTable=function(s) return copy(texts[s]) end,Compress=function(s) return s end,Decompress=function(s) return s end}}
 E.math=setmetatable({Clamp=function(v,a,b) return math.max(a,math.min(b,v)) end},{__index=math})
 env=setmetatable(E,{__index=_G}) E._G=E
 E.mmdhl={native=native,L=setmetatable({},{__call=function(_,k,v) return k..(v and v.name and ':'..v.name or '') end}),Localize=function(v) return v end,
  Decode=function(v,err) if v==nil then return nil,err end return type(v)=='string' and copy(texts[v]) or v end,I18n={Token=function(v) return v end},
  CacheSize=function(p) return R.cache[p] and #R.cache[p] or -1 end,CacheFile=function(p) if not R.cache[p] then return -1 end return #R.cache[p],R.times[p] or 1 end,InCache=function(p) return R.cache[p]~=nil end,
  actorRegistrations={},UnregisterAsset=noop,rigs={}}
 local chunk=assert(loadfile(source..'/sharing.lua')) setfenv(chunk,env) chunk()
 hooks.InitPostEntity=nil hooks['MMDHL.ShareProgress']=nil -- (the panel is drawn by the game)
 function R.think() local due=R.later R.later={} for _,t in ipairs(due) do if clock>=t.at then t.fn() else R.later[#R.later+1]=t end end for _,fn in pairs(hooks.Think or {}) do fn() end end
 return R
end
realms.server=realm(true) realms.guest=realm(false)
local S,G=realms.server,realms.guest
-- A character on the server: her model, two pictures, the archive made of them, and a carrier.
local function character(n,pictures)
 local asset=hex(n) S.cache['assets/'..asset..'/manifest.json']='manifest '..n S.cache['assets/'..asset..'/model.bin']=string.rep('m',300+n)
 S.cache['assets/'..asset..'/materials-v5.gma']=string.rep('a',90000)..n
 S.uses[asset]={} for i=1,pictures or 2 do local text='picture '..n..'/'..i..string.rep('p',2000) local path='textures/'..hash(text)..'.png' S.cache[path]=text S.uses[asset][path]=true end
 S.cache['rigs/'..key(n)..'/rig.json']='rig '..n S.cache['rigs/'..key(n)..'/carrier.gma']='carrier '..n
 S.mmdhl.approved.assets[asset]={name='Character '..n} S.mmdhl.approved.rigs[key(n)]={asset=asset,role='citizen'}
 return key(n),asset
end
local function stands(x,asset,rig) return {valid=true,at={x=x,y=0,z=0},GetPos=function(e) return e.at end,GetNW2String=function(_,k) return k=='MMDHLAsset' and (asset or '') or rig or '' end} end
-- Both sides' frames, until nothing more is said (or for so many frames).
local function run(frames,each)
 for i=1,frames or 400 do
  clock=clock+1/60 if each then each(i) end
  S.think() G.think()
  local more repeat more=S.deliver() local b=G.deliver() more=more or b until not more
 end
end
local function asks() local out={} for _,m in ipairs(G.sent) do if m.name=='mmdhl_share' and m[1]=='request' then out[#out+1]=m[3] end end return out end
-- (One that was told to wait a moment is asked for again: counted once.)
local function wanted() local out={} for _,k in ipairs(asks()) do if out[#out]~=k then out[#out+1]=k end end return out end
local function said(command,from) local n=0 for _,m in ipairs((from or G).sent) do if m[1]==command then n=n+1 end end return n end

if scenario=='fetched_whole' then
 -- The whole way of one character: everything of her arrives, her archive is made by the guest, and neither side has read one for it.
 local rig,asset=character(1) local ent=stands(100,asset,rig)
 run(400,function() if not G.mmdhl.InCache('rigs/'..rig..'/carrier.gma') then G.mmdhl.RequestSharedRig(rig,nil,ent) end end)
 for path,text in pairs(S.cache) do eq(G.cache[path],text,path) end
 eq(S.whole,0,'archives the server read and hashed') eq(G.checks['assets/'..asset..'/materials-v5.gma'],nil,'times the guest read the archive')
 assert(S.read<10000,'the server read '..S.read..' bytes for it') eq(#asks(),1,'requests') eq(said('done'),1)
 -- A second guest, or the same one later: the files are the same, nothing is hashed again. One that was written again is.
 local before=S.manifests G.cache={} run(200,function() if not G.mmdhl.InCache('rigs/'..rig..'/carrier.gma') then G.mmdhl.RequestSharedRig(rig,nil,ent) end end)
 eq(S.manifests,before,'manifests made for the second time') eq(G.cache['rigs/'..rig..'/carrier.gma'],'carrier 1')
 S.times['assets/'..asset..'/model.bin']=2 G.cache={} clock=clock+5 run(200,function() if not G.mmdhl.InCache('rigs/'..rig..'/carrier.gma') then G.mmdhl.RequestSharedRig(rig,nil,ent) end end)
 eq(S.manifests,before+1,'a file that was written again')
elseif scenario=='archive_not_made' then
 -- A guest who cannot make the archive, and one whose archive comes out another: they get the server's, with its hash.
 for turn,case in ipairs({'cannot','other'}) do
  local rig,asset=character(turn) G.cannotBuild=case=='cannot' G.builds=case=='other' and 'something else' or nil
  clock=clock+31 G.mmdhl.RequestSharedRig(rig,nil,stands(100,asset,rig)) run(400) -- (one archive in half a minute for one guest)
  local path='assets/'..asset..'/materials-v5.gma' eq(G.cache[path],S.cache[path],case..': the archive') eq(S.whole,turn,case..': archives read, one for each who could not')
  eq(G.cache['rigs/'..rig..'/carrier.gma'],'carrier '..turn)
 end
elseif scenario=='archive_asked_for_again_and_again' then
 -- A crafted guest who asks for the archive and takes it back sixty times in a second, for one character and for six in turn: the server reads one.
 local rigs={} for n=1,6 do rigs[n]=character(n) end
 local function put(...) S.inbox[#S.inbox+1]={name='mmdhl_share',...} S.deliver() end
 local function last(command) for i=#S.sent,1,-1 do if S.sent[i][1]==command then return S.sent[i] end end end
 for turn=1,360 do
  clock=clock+1/60 put('request',0,rigs[turn<=60 and 1 or turn%6+1]) local offer=last('offer')
  for i,f in ipairs(texts[offer[4]].files) do if f.derive then put('file',offer[2],i) end end put('cancel',offer[2],'x') run(1)
 end
 eq(S.whole,1,'archives read in six seconds')
 -- An honest one with room for the pictures and not for the archive: one read for all of his tries.
 clock=clock+31 S.whole=0 G.inbox={} S.inbox={} local rig,asset=character(7) local ent=stands(100,asset,rig) G.cannotBuild=true
 local begin=G.mmdhl.native.BeginSharedFile G.mmdhl.native.BeginSharedFile=function(path,...) if path:find('v5') then return nil,'Not enough free disk space for this model transfer' end return begin(path,...) end
 run(60*600,function() G.mmdhl.RequestSharedRig(rig,nil,ent) end) eq(S.whole,1,'archives read for a full disk') assert(#asks()>=3,'he tried '..#asks()..' times')
elseif scenario=='shown_in_a_menu' then
 -- Whom a menu shows comes before all who stand there; of many shown one after the other the last, and Cancel is undone by it.
 local ents,rigs={},{} for n,x in ipairs({900,500,1500}) do local rig,asset=character(n) rigs[n]=rig ents[n]=stands(x,asset,rig) end
 for n=4,9 do rigs[n]=character(n) end
 local function look() for n,e in ipairs(ents) do if not G.mmdhl.InCache('rigs/'..rigs[n]..'/carrier.gma') then G.mmdhl.RequestSharedRig(rigs[n],nil,e) end end end
 look() for n=4,9 do G.mmdhl.ShowSharedRig(rigs[n]) end run(1500,look)
 local order={} for i,r in ipairs(wanted()) do for n,k in ipairs(rigs) do if k==r then order[i]=n end end end eq(table.concat(order,' '),'9 2 1 3','the order')
 local rig,asset=character(10) S.cache['assets/'..asset..'/model.bin']=string.rep('m',900000) local ent=stands(100,asset,rig) local function stand() G.mmdhl.RequestSharedRig(rig,nil,ent) end
 clock=clock+2 run(6,stand) eq(G.mmdhl.ShareOf(rig),'fetching') G.mmdhl.CancelSharedTransfer() run(60*60,stand) eq(G.mmdhl.InCache('rigs/'..rig..'/carrier.gma'),false,'Cancel holds')
 G.mmdhl.ShowSharedRig(rig) run(600,stand) eq(G.mmdhl.InCache('rigs/'..rig..'/carrier.gma'),true,'shown in a menu')
elseif scenario=='slow_build' then
 -- A computer that needs nine minutes for the material archive: one request, one build, and she is there; one whose build never ends is let go.
 local rig,asset=character(1) local ent=stands(100,asset,rig) G.late=60*540 local function look() G.mmdhl.RequestSharedRig(rig,nil,ent) end
 run(60*560,function() if not G.mmdhl.InCache('assets/'..asset..'/materials-v5.gma') then look() end end)
 eq(#asks(),1,'requests') eq(G.builds_begun,1,'archives made at once') eq(said('done'),1) eq(S.mmdhl.GetTransferDiagnostics(guest).finished,true,'the server has given up')
 local rig2,asset2=character(2) G.late=1e9 G.mmdhl.RequestSharedRig(rig2,nil,stands(100,asset2,rig2)) run(60*100) eq(G.mmdhl.ShareOf(rig2),'fetching') run(60*650) eq(G.mmdhl.ShareOf(rig2)~='fetching',true,'a build that never ends holds the line for ever')
elseif scenario=='told_in_portions' then
 -- A guest joins a host with 700 characters and 900 saved carriers, 300 bytes each: never more than some 8 kB at a time, everything once, and
 -- whatever is withdrawn meanwhile not at all. The host's own client is told at once.
 local told,host={},false S.mmdhl.IsHost=function() return host end S.mmdhl.NewerActor=function() end
 for n=1,700 do S.mmdhl.approved.assets[hex(n)]={name='Character '..n} end
 for n=1,900 do S.mmdhl.actorRegistrations['model '..n]={rig={asset=hex(n%700+1),key=key(n)}} end
 S.mmdhl.SendActorRegistration=function(rig) told[rig.key]=(told[rig.key] or 0)+1 S.net.Start('registration') S.net.WriteString(string.rep('n',300)) S.net.Send(guest) end
 local function heard() local n,bytes=0,0 for _,m in ipairs(S.sent) do n=n+1 for i=1,#m do bytes=bytes+#tostring(m[i]) end end return n,bytes end
 S.mmdhl.SendSharedCatalog(guest) local n,bytes=heard() assert(n<=24 and bytes<9000,'at once: '..n..' messages, '..bytes..' bytes')
 local most=0 S.mmdhl.approved.assets[hex(700)]=nil S.mmdhl.actorRegistrations['model 900']=nil
 for i=1,900 do clock=clock+1/60 local before=select(2,heard()) S.think() most=math.max(most,select(2,heard())-before) end
 assert(most<9000,'in one frame: '..most) local names,twice=0,0 local seen={} for _,m in ipairs(S.sent) do if m.name=='mmdhl_catalog' then names=names+1 if seen[m[1]] then twice=twice+1 end seen[m[1]]=true end end
 assert(names>=699 and names<=700 and twice==0,'names '..names..', twice '..twice) local carriers=0 for k,v in pairs(told) do carriers=carriers+1 eq(v,1,'told twice') end assert(carriers>=898 and carriers<=900,'carriers '..carriers)
 -- One who asks again in the middle hears it once from there, not two lists side by side; one who leaves hears nothing more.
 S.sent={} S.mmdhl.SendSharedCatalog(guest) clock=clock+.3 S.think() S.mmdhl.SendSharedCatalog(guest) most=0 for i=1,60 do clock=clock+1/60 local before=heard() S.think() most=math.max(most,heard()-before) end assert(most<=24,'two lists at a time: '..most)
 guest.valid=false local before=heard() for i=1,60 do clock=clock+1/60 S.think() end eq(heard(),before,'told after he has left') guest.valid=true
 host=true S.sent={} S.later={} S.mmdhl.SendSharedCatalog(guest) assert(heard()>=1597,'the host\'s own client waits: '..heard())
 -- A pack of twenty that is approved while he is there: twenty names, not twenty times everything.
 S.sent={} S.later={} host=false for n=801,820 do S.mmdhl.ApproveWorkshopAsset(hex(n),'New '..n,'pack') end for i=1,60 do clock=clock+1/60 S.think() end eq(heard(),20,'messages for a pack of twenty')
elseif scenario=='nearest_first' then
 -- Five stand there, asked for in no order; the nearest is fetched first, and one that comes nearer is not kept waiting by the others.
 local ents,rigs={},{} for n,x in ipairs({900,500,1500,200,1200}) do local rig,asset=character(n) rigs[n]=rig ents[n]=stands(x,asset,rig) end
 local function look() for n,e in ipairs(ents) do if not G.mmdhl.InCache('rigs/'..rigs[n]..'/carrier.gma') then G.mmdhl.RequestSharedRig(rigs[n],nil,e) end end end
 run(1500,function(i) if i==3 then ents[3].at.x=20 end look() end)
 local order={} for i,r in ipairs(wanted()) do for n,k in ipairs(rigs) do if k==r then order[i]=n end end end
 eq(table.concat(order,' '),'4 3 2 1 5','the order') eq(#G.notices,1,'the hint is said once')
 -- What the player asks for goes before everybody who stands there.
 local rig6,asset6=character(6) local rig7,asset7=character(7) local rig8=character(8) local arrived
 G.mmdhl.RequestSharedRig(rig6,nil,stands(300,asset6,rig6)) G.mmdhl.RequestSharedRig(rig7,nil,stands(5,asset7,rig7)) G.mmdhl.RequestSharedRig(rig8,function(ok) arrived=ok end)
 run(90) eq(wanted()[6],rig8,'the one the player asked for') run(600) eq(arrived,true)
elseif scenario=='gone_again' then
 -- Whoever has gone out of sight before their turn is not fetched; back again, they are.
 local first,a1=character(1) local second,a2=character(2) local far=stands(800,a2,second)
 G.mmdhl.RequestSharedRig(second,nil,far) G.mmdhl.RequestSharedRig(first,nil,stands(10,a1,first))
 G.think() eq(asks()[1],first) clock=clock+11 run(300) eq(#asks(),1,'fetched for nobody') eq(G.mmdhl.InCache('rigs/'..second..'/carrier.gma'),false)
 G.mmdhl.RequestSharedRig(second,nil,far) run(300) eq(G.mmdhl.InCache('rigs/'..second..'/carrier.gma'),true)
elseif scenario=='refused' then
 -- A full disk, or a server that says no: they stand there and ask twenty times a second. Asked for after 5 s, 15 s and 45 s, not before.
 local rig,asset=character(1) local ent=stands(100,asset,rig) G.full=true
 local times={} local count=0
 local function look() G.mmdhl.RequestSharedRig(rig,nil,ent) local n=#asks() if n>count then count=n times[n]=clock end end
 run(60*70,look) eq(count,4,'requests in 70 s') for i,gap in ipairs({5,15,45}) do assert(math.abs(times[i+1]-times[i]-gap)<1.5,'try '..(i+1)..' after '..(times[i+1]-times[i])..' s') end
 local state,why=G.mmdhl.ShareOf(rig) eq(state,'refused') assert(tostring(why):find('disk space'),why)
 -- Room again: at the next try she comes.
 G.full=false run(60*140,look) eq(G.mmdhl.InCache('rigs/'..rig..'/carrier.gma'),true,'after there is room') eq(G.mmdhl.ShareOf(rig),'waiting')
elseif scenario=='cancelled' then
 -- The player's Cancel holds: she stands there and is not fetched again by herself, only when the player asks for her.
 local rig,asset=character(1) local ent=stands(100,asset,rig) S.cache['assets/'..asset..'/model.bin']=string.rep('m',900000)
 local function look() G.mmdhl.RequestSharedRig(rig,nil,ent) end
 run(6,look) eq(G.mmdhl.ShareOf(rig),'fetching') G.mmdhl.CancelSharedTransfer() assert((G.dropped or 0)>=1,'the half file stays') run(60*400,look)
 eq(#asks(),1,'asked for again behind the player\'s back') eq(G.mmdhl.ShareOf(rig),'refused')
 local got G.mmdhl.RequestSharedRig(rig,function(ok) got=ok end) run(600) eq(got,true) eq(#asks(),2)
elseif scenario=='withdrawn' then
 -- The server edits or removes a character while one fetches her and another waits: neither goes on, and nothing is asked for in circles.
 local rig,asset=character(1) local rig2,asset2=character(2) local third,asset3=character(3) S.cache['assets/'..asset..'/model.bin']=string.rep('m',900000)
 local e1,e2,e3=stands(10,asset,rig),stands(20,asset2,rig2),stands(30,asset3,third)
 for _,p in ipairs({{rig,e1},{rig2,e2},{third,e3}}) do G.mmdhl.RequestSharedRig(p[1],nil,p[2]) end
 run(6) eq(G.mmdhl.ShareOf(rig),'fetching')
 S.mmdhl.approved.assets[asset]=nil S.mmdhl.approved.assets[asset2]=nil S.mmdhl.SendCatalogWithdrawal(false,{asset,asset2})
 run(400) assert((G.dropped or 0)>=1,'the half file stays') eq(table.concat(wanted(),' '),rig..' '..third,'asked for') eq(G.mmdhl.InCache('rigs/'..third..'/carrier.gma'),true) eq(G.mmdhl.InCache('rigs/'..rig2..'/carrier.gma'),false)
elseif scenario=='left_in_the_middle' then
 -- A guest who leaves: the server lets go of the file it was sending, and somebody else is served.
 local rig,asset=character(1) S.cache['assets/'..asset..'/model.bin']=string.rep('m',900000)
 G.mmdhl.RequestSharedRig(rig,nil,stands(10,asset,rig)) run(6) assert(S.mmdhl.GetTransferDiagnostics(guest),'nothing under way')
 S.hooks.PlayerDisconnected['MMDHL.TransferDisconnect'](guest) S.inbox={} G.inbox={} eq(S.mmdhl.GetTransferDiagnostics(guest).finished,false)
 realms.guest=realm(false) G=realms.guest S.inbox={} G.mmdhl.RequestSharedRig(rig,nil,stands(10,asset,rig)) run(400) eq(G.mmdhl.InCache('rigs/'..rig..'/carrier.gma'),true,'the next one')
elseif scenario=='a_share_of_a_frame' then
 -- A guest who has most of it already reads so much in a frame, not all of it in one.
 local rig,asset=character(1,20) for path,text in pairs(S.cache) do if not path:find('carrier') and not path:find('v5') then G.cache[path]=text end end
 G.slow=.0015 local most,last=0,0 G.mmdhl.RequestSharedRig(rig,nil,stands(10,asset,rig))
 local function count() local n=0 for _,c in pairs(G.checks) do n=n+c end return n end
 run(200,function() local n=count() most=math.max(most,n-last) last=n end)
 eq(G.mmdhl.InCache('rigs/'..rig..'/carrier.gma'),true) eq(last>=22,true,'files read') assert(most<=4,'files read in one frame: '..most)
else error('unknown scenario '..tostring(scenario)) end
print('PASS '..scenario)
