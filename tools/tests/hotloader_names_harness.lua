-- GitHub issue 26 (ADR 0373): a Model Hotloader name shown translated keeps the name the model or its package came
-- with beside it. The shipped names.lua runs in the client realm with its translation cache on a stand-in disk and the
-- English catalog's "names.both" format; nothing is sent anywhere (HTTP is a stand-in that records requests).
-- luajit hotloader_names_harness.lua <mmd_hotloader folder> <scenario>; prints PASS <scenario>.
-- Scenarios: label, untranslated, english, renamed, terms.
local root,scenario=unpack(arg)
assert(root and scenario,'usage: hotloader_names_harness.lua <mmd_hotloader folder> <scenario>')
SERVER,CLIENT=false,true
local function noop() end
local function eq(a,b,why) if a~=b then error((why or '')..': '..tostring(a)..' ~= '..tostring(b),2) end end
function istable(v) return type(v)=='table' end
function isstring(v) return type(v)=='string' end
function isfunction(v) return type(v)=='function' end
function IsValid(v) return v~=nil end
function RealTime() return 1000 end
function string.Trim(s) return (tostring(s):gsub('^%s+',''):gsub('%s+$','')) end
function table.Count(t) local n=0 for _ in pairs(t) do n=n+1 end return n end

-- The English catalog's format for a translation with its original.
local catalog={}
for line in io.lines(root..'/resource/localization/en/mmdhl.properties') do
 local key,value=line:match('^mmdhl%.([^=]+)=(.*)$') if key then catalog[key]=value end
end
assert(catalog['names.both'],'the English catalog has no names.both')

-- Convars: the player reads Simplified Chinese and has seen what translation shares.
local convars={mmdhl_translate_names='1',mmdhl_translate_new_imports='1',mmdhl_translate_notice_seen='1',gmod_language='zh-cn'}
local function convar(name) return {GetBool=function() return convars[name]=='1' end,GetString=function() return convars[name] or '' end} end
function CreateClientConVar(name,default) if convars[name]==nil then convars[name]=default end return convar(name) end
function GetConVar(name) return convar(name) end
function RunConsoleCommand(name,value) convars[name]=value end
cvars={AddChangeCallback=noop}
timer={Create=noop,Simple=noop}
hook={Add=noop,Run=noop}
function LocalPlayer() return nil end
local requests=0
function HTTP() requests=requests+1 return true end

-- The disk: the translation cache for zh-CN as names.lua writes it ([source, translation] pairs).
local disk={}
local ID=('a'):rep(64)
file={Read=function(path) return disk[path] end,Write=function(path,text) disk[path]=text end,CreateDir=noop}
util={
 JSONToTable=function(text)
  if text=='CACHE' then return {version=1,pairs={{'Iansan','岩石'},{'Already',false}}} end
  if text=='MODELS' then return {} end
  return nil
 end,
 TableToJSON=function() return '{}' end,
}
disk['mmd_hotloader/translations/zh-CN.json']='CACHE'
disk['mmd_hotloader/translations/models.json']='MODELS'

mmdhl={
 L=function(key,params)
  local text=catalog[key] or key
  return (text:gsub('{(%w+)}',function(name) return params and params[name] or '{'..name..'}' end))
 end,
 I18n={Chosen=function() return '' end},
}
dofile(root..'/lua/mmdhl/names.lua')
local N=mmdhl.names
assert(isfunction(N.EntryLabel),'names.lua has no EntryLabel')

local function workshopEntry(name) return {id=ID,name=name,workshop={package='p',title='A pack'},info={name=name},settings={}} end

if scenario=='label' then
 -- A package's model whose name has a translation: the translation and, beside it, the name it came with.
 local entry=workshopEntry('Iansan')
 local shown,original=N.EntryName('character',entry)
 eq(shown,'岩石','the translation') eq(original,'Iansan','its original')
 local label,kept=N.EntryLabel('character',entry)
 eq(label,'岩石 (Iansan)','the label holds the translation and the package\'s own name')
 eq(kept,'Iansan','the label still names the original')
 -- Part names and the NPC list use the same format.
 eq(N.Both('Iansan',ID),'岩石 (Iansan)','Both')
elseif scenario=='untranslated' then
 -- Kept as authored (false) or not translated yet: the name alone, nothing doubled.
 local label,kept=N.EntryLabel('character',workshopEntry('Already'))
 eq(label,'Already','a name kept as authored') eq(kept,nil,'no original for a name kept as authored')
 label,kept=N.EntryLabel('character',workshopEntry('Changli'))
 eq(label,'Changli','a name waiting for its translation') eq(kept,nil,'no original while waiting')
elseif scenario=='english' then
 -- An English reader: an ASCII name is never sent and shows alone.
 convars.gmod_language='en'
 local label,kept=N.EntryLabel('character',workshopEntry('Iansan'))
 eq(label,'Iansan','an English reader\'s name') eq(kept,nil,'nothing beside it')
 eq(requests,0,'an English name was sent for translation')
elseif scenario=='terms' then
 -- Reading an English name requires one per-character file. Read it only when the name can be shown.
 local looked=0
 mmdhl.terms={Get=function(kind,id)
  eq(kind,'character') eq(id,ID)
  looked=looked+1
  return {embedded={nameEnglish='Written name'}}
 end}
 local translated=workshopEntry('原名')
 eq(N.EntryLabel('character',workshopEntry('Iansan')),'岩石 (Iansan)')
 eq(N.EntryLabel('character',translated),'原名')
 eq(looked,0,'another language used the English record')
 convars.gmod_language='en'
 eq(N.EntryLabel('character',workshopEntry('Iansan')),'Iansan')
 eq(looked,0,'the English reader already reads this name')
 convars.mmdhl_translate_names='0'
 eq(N.EntryLabel('character',translated),'原名')
 eq(looked,0,'translation is disabled')
 convars.mmdhl_translate_names='1'
 convars.mmdhl_translate_notice_seen='0'
 eq(N.EntryLabel('character',translated),'原名')
 eq(looked,0,'no permission to translate')
 convars.mmdhl_translate_notice_seen='1'
 eq(N.EntryLabel('character',translated),'Written name (原名)')
 eq(looked,1,'the embedded English name')
 eq(N.EntryLabel('character',translated),'Written name (原名)')
 eq(looked,1,'same record read twice')
elseif scenario=='renamed' then
 -- A name the player typed stays as typed.
 local entry={id=ID,name='My Iansan',info={name='Iansan'},settings={}}
 local label,kept=N.EntryLabel('character',entry)
 eq(label,'My Iansan','a renamed model') eq(kept,nil,'nothing beside a typed name')
else
 error('unknown scenario '..tostring(scenario))
end
print('PASS '..scenario)
