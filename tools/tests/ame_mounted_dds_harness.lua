-- Real enhancement reader, in-memory loose files and a bounded loader stub.
function istable(v) return type(v)=='table' end
function isstring(v) return type(v)=='string' end
function isnumber(v) return type(v)=='number' end
function isfunction(v) return type(v)=='function' end
function isbool(v) return type(v)=='boolean' end
local function word(n)
 return string.char(n%256,math.floor(n/256)%256,math.floor(n/65536)%256,math.floor(n/16777216)%256)
end
local function dds(side,c)
 local words={[1]=124,[2]=0x1007,[3]=side,[4]=side,[19]=32,[20]=65,[22]=32,
  [23]=0x00ff0000,[24]=0x0000ff00,[25]=0x000000ff,[26]=0xff000000,[27]=0x1000}
 local header='DDS '
 for i=1,31 do header=header..word(words[i] or 0) end
 return header..string.rep(string.char(0,0,c,255),side*side)
end
local path='rtx-remix/mods/Pack/Textures/a.DDS'
local key=string.lower(path)
local loose,reads={},{}
-- BASE_PATH returned zero on the public game even though Exists was false.
local missing=tonumber(arg[2] or '0')
file={
 Exists=function(p) return loose[p]~=nil end,
 Size=function(p) return loose[p] and #loose[p] or missing end,
 Time=function() return 4 end,
 Open=function(p)
  local data=loose[p]
  if not data then return nil end
  local at=0
  return {Seek=function(_,n) at=n end,Read=function(_,n)return data:sub(at+1,at+n)end,Close=function() end}
 end
}
AdvMat={RTXSchema={SanitizeMap=function(p) return p end}}
dofile(arg[1])
local E=AdvMat.RTX.Enhance
local missingInfo,missingReason=E.DDSInfo(path)
assert(not E.Exists(path) and not missingInfo and missingReason=='the file does not exist')
local bytes,digest=dds(1,15),string.rep('a',64)
local fault
nlengineguard={}
function nlengineguard.ReadDdsV1(request,at,count)
 reads[#reads+1]={path=request,at=at,count=count}
 assert(request==key and count<=48*1024 and at>=0 and at+count<=#bytes)
 if count==0 then assert(at==0) return #bytes,digest end
 if fault=='short' then return bytes:sub(at+1,at+count-1) end
 if fault=='error' then error('missing member') end
 return bytes:sub(at+1,at+count)
end
assert(E.Exists(path))
local size,stamp=E.FS.Size(path)
assert(size==#bytes and stamp==digest)
local info=assert(E.DDSInfo(path))
assert(info.width==1 and info.height==1 and info.fileSize==132 and info.format=='bgra8')
local mat={inputs={['inputs:diffuse_texture']={asset='Textures/a.DDS',resolved=path}}}
local pbr,notes=E.Seed(mat)
assert(pbr.maps.albedo==path and #notes.missing==0)
assert(not E.NeedsCarry(path,nil,{maxTextureBytes=1024,maxTextureDimension=8}))
assert(E.NeedsCarry(path,{{op='normal_from_height'}}))
local picture=assert(E.DecodeToPNG(path,info,1,0,'albedo','thumb'))
assert(picture:sub(1,8)=='\137PNG\r\n\26\n')
-- Equal size and time still invalidate decoded content after a pack update.
bytes,digest=dds(1,230),string.rep('b',64)
local changed=assert(E.DDSInfo(path))
assert(changed.stamp~=info.stamp)
assert(E.DecodeToPNG(path,changed,1,0,'albedo','thumb')~=picture)
-- An edit can request a level larger than the 48 KiB native bound.
bytes,digest=dds(128,85),string.rep('c',64)
local full=assert(E.DDSInfo(path))
local before=#reads
local job=coroutine.create(function()
 return E.FS.ReadRange(path,128,128*128*4,{until_=0})
end)
assert(coroutine.resume(job) and coroutine.status(job)=='suspended')
local ok,pixels=coroutine.resume(job)
assert(ok and pixels==bytes:sub(129) and coroutine.status(job)=='dead')
assert(#reads==before+3 and reads[#reads-1].count==49152 and reads[#reads].at==49280)
for _,mode in ipairs({'short','error'}) do
 fault=mode
 assert(not E.DecodeToPNG(path,full,1,0,'albedo','thumb'))
end
fault=nil
local calls=#reads
for _,bad in ipairs({'rtx-remix/mods/~gmod_topbr/a.dds','rtx-remix/mods/!advanced_material_editor/a.dds',
 'rtx-remix/mods/test/../a.dds','rtx-remix/mods/test/b.dds:stream.dds','rtx-remix/mods/test/a.usda',
 'rtx-remix/mods/test/sub//a.dds','textures/a.dds','/rtx-remix/mods/test/a.dds'})do
 assert(not E.Exists(bad))
end
assert(#reads==calls,'unsafe request reached the loader')
loose[path]=dds(2,64)
assert(E.Exists(path) and E.DDSInfo(path).width==2 and E.FS.ReadRange(path,128,3)==string.char(0,0,64))
assert(#reads==calls,'mounted bytes took priority over a loose map')
loose[path]=''
assert(E.Exists(path) and E.FS.Size(path)==0 and not E.DDSInfo(path) and #reads==calls,
       'an empty player file must shadow a mounted texture')
loose[path]='broken'
assert(not E.DDSInfo(path) and #reads==calls,'bad loose map silently fell back')
loose[path]=nil
digest='malformed'
assert(not E.Exists(path))
nlengineguard=nil
assert(not E.DDSInfo(path))
print('PASS mounted DDS')
