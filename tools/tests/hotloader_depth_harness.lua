-- Runs the actual material builders and DrawCarrier, with engine/native behavior instrumented.
local remix=arg[2]=='remix'
local NOW,FRAME=0,1
function SysTime()return NOW end
function FrameNumber()return FRAME end
function Vector(...)return {...}end
function IsValid(v)return v~=nil and v~=false end
function LocalPlayer()return nil end
local cleanup={}
hook={Add=function(event,id,fn)
 assert(id=='MMDHL.NativeShadows' and (event=='PostCleanupMap' or event=='ShutDown'))
 cleanup[event]=fn
end}
CreateClientConVar=function()return {GetBool=function()return true end}end
cvars={AddChangeCallback=function()end}
file={Exists=function()return false end}
util={TableToJSON=function(v)return v end}
local bitlib=require('bit');bit={band=bitlib.band}
local initialized,checks,stats=false,0,0
local created,bindings,draws={}, {}, {}
local Mat={};Mat.__index=Mat
function Mat:GetName()return self.name end
function Mat:IsError()return false end
function Mat:GetTexture()return self.texture end
function Mat:SetTexture(_,texture)self.texture=texture end
local function texture(name)return {GetName=function()return name end,IsError=function()return false end}end
local sources={}
for i=1,2 do sources['fixture/'..i]=setmetatable({name='fixture/'..i,texture=texture('fixture/texture'..i)},Mat)end
if not remix then sources['fixture/2'].texture=nil end
function Material(path)return sources[path]end
function CreateMaterial(name,shader,params)
 assert(not remix or shader~='DepthWrite','unknown DepthWrite shader was requested on fixed-function Remix')
 if created[name]then return created[name]end
 local copy={};for key,value in pairs(params)do copy[key]=value end
 local material=setmetatable({name=name,shader=shader,params=copy},Mat);created[name]=material;return material
end
local lighting,flashlights=0,0
local native={SetNativeVertexCache=function()end,SetupSourceLighting=function()lighting=lighting+1 return true end}
function native.CheckRenderer()checks=checks+1;initialized=true;return true end
function native.RenderStats()stats=stats+1;return {fixedFunctionRemix=initialized and remix}end
function native.SetInstanceMaterials(_,names)bindings[#bindings+1]=names;return true end
function native.DrawInstance(_,translucent,depth)
 assert(not remix or not depth,'Source depth pass submitted to Remix')
 draws[#draws+1]={depth=depth,translucent=translucent}
end
local modulation,blend={.2,.3,.4},.8
render={SuppressEngineLighting=function()end,SetLightingOrigin=function()end,
 GetColorModulation=function()return unpack(modulation)end,GetBlend=function()return blend end,
 SetColorModulation=function(r,g,b)modulation={r,g,b}end,SetBlend=function(v)blend=v end,
 ResetModelLighting=function()end,SetLocalModelLights=function()end,RenderFlashlights=function(callback)flashlights=flashlights+1 callback()end}
local info={materials={{path='fixture/1',twoSided=false},{path='fixture/2',twoSided=true,alphaTexture=true}}}
mmdhl={native=native,InCache=function()return false end,assets={asset=info},sourceTextureVersion=10,depthMaterials={asset={'stale error material'}},
 L=function(key)return key end,Decode=function(v)return v end,GetAsset=function()return 'asset'end,
 GetInstance=function()return 1 end,IsMMD=function()return true end,PresentationSuppressed=function()return false end}
local entity={MMDHLClientInstance=1,MMDPresentationFrame=1}
function entity:GetColor()return {r=255,g=255,b=255,a=255}end
function entity:GetMaterial()return ''end
function entity:GetSubMaterial()return ''end
function entity:EntIndex()return 42 end
assert(loadfile(arg[1]))()
assert(mmdhl.sourceTextureVersion==11 and not mmdhl.depthMaterials.asset,'stale material cache was not invalidated')
mmdhl.LightingOrigin=function()return Vector(0,0,0)end
mmdhl.DrawCarrier(entity,false,0)
assert(checks==1 and stats==1,'renderer must initialize before its cached backend query')
assert(#draws==2,'normal color and flashlight rendering continues')
assert(modulation[1]==.2 and modulation[2]==.3 and modulation[3]==.4 and blend==.8,'render state restored')
if remix then
 assert(next(created)==nil,'Remix created unused shader clones')
 assert(entity.MMDNamesSent=='asset' and #bindings==1,'valid color registration completed')
 for i=1,2 do assert(bindings[1].depth[i]=='fixture/'..i,'unused depth names remain valid public materials')end
 local before=#draws
 mmdhl.DrawCarrier(entity,false,1073741824)
 mmdhl.DrawCarrier(entity,false,536870912)
 assert(#draws==before,'both Source depth-view flags are skipped on Remix')
else
 assert(not entity.MMDNamesSent and next(created)==nil,'pending texture did not create an immutable bad clone')
 local before=#draws
 mmdhl.DrawCarrier(entity,false,1073741824)
 assert(#draws==before,'Source depth waits for its real texture')
 NOW=.3;sources['fixture/2'].texture=texture('fixture/texture2')
 mmdhl.DrawCarrier(entity,false,1073741824)
 assert(entity.MMDNamesSent=='asset' and #bindings==2,'Source depth recovers after the texture arrives')
 for i=1,2 do
  local name='mmdhl_depth_v11_asset_'..i
  local material=assert(created[name])
  assert(material.shader=='DepthWrite' and material.params['$basetexture']=='fixture/texture'..i)
  assert(material.params['$alphatest']=='1' and material.params['$alphatestreference']=='.5')
  assert(material.params['$nocull']==(i==2 and '1' or '0'),'cutout cull mode preserved')
  assert(material.texture==sources['fixture/'..i].texture,'depth binds actual uploaded texture')
 end
 mmdhl.DrawCarrier(entity,false,536870912)
 assert(draws[#draws].depth,'Source SSAO depth view still draws')
end
local registered=#bindings
for i=1,100 do FRAME=FRAME+1;mmdhl.DrawCarrier(entity,false,0)end
assert(#bindings==registered and checks==1 and stats==1,'ready mappings and backend are cached')
-- The first pass has already polled the materials. A second pass with no surfaces
-- must not gather lights, set up flashlights or disturb the render state.
local before,lit,flash=#draws,lighting,flashlights
mmdhl.DrawCarrier(entity,true,0)
assert(#draws==before and lighting==lit and flashlights==flash,'empty translucent pass set up lights')
entity.MMDSoftNamesSent='asset'
mmdhl.DrawCarrier(entity,true,0)
if remix then
 assert(#draws==before and lighting==lit,'Remix soft triangles redrawn in a second pass')
else
 assert(#draws==before+2 and lighting==lit+2,'Source soft triangles not drawn and lit')
end
entity.MMDSoftNamesSent=nil
before,lit=#draws,lighting
function entity:GetSubMaterial(i)return i==0 and 'override' or '' end
entity.MMDHLMaterialRevision=1
mmdhl.DrawCarrier(entity,true,0)
assert(#draws==before+2 and draws[#draws].translucent and lighting==lit+2,'an override added between passes was missed')
function entity:GetSubMaterial()return ''end
entity.MMDHLMaterialRevision=2
mmdhl.DrawCarrier(entity,true,0)
assert(#draws==before+2,'an override removed between passes was drawn')
FRAME=FRAME+8
function entity:GetSubMaterial()return 'network' end
mmdhl.DrawCarrier(entity,true,0)
assert(#draws==before+4,'translucent pass with a poll due missed a network override')
assert(modulation[1]==.2 and modulation[2]==.3 and modulation[3]==.4 and blend==.8,'translucent state not restored')
-- A character whose materials were made before it came: a step at a time, and its first draw makes none. They are the ones
-- a draw without that makes, under the same names.
do
 NOW=100
 local function made(asset,ahead)
  for name in pairs(created)do created[name]=nil end
  local parts={materials={{path='fixture/1',twoSided=false,softTriangles=3},{path='fixture/2',twoSided=true},{path='fixture/1',twoSided=true,softTriangles=1}}}
  mmdhl.assets[asset]=parts mmdhl.GetAsset=function()return asset end
  local rests=0
  if ahead then
   local job=coroutine.wrap(function()mmdhl.ReadyMaterials(asset,parts,function()rests=rests+1 coroutine.yield(true)end)end)
   local count=0
   while job()do local now=0 for _ in pairs(created)do now=now+1 end assert(now<=count+2,'more than one part in a step')count=now end
   for name in pairs(created)do local params=created[name].params params.kept=true end
  end
  local new={MMDHLClientInstance=2,MMDPresentationFrame=1,GetColor=entity.GetColor,GetMaterial=function()return ''end,GetSubMaterial=function()return ''end,EntIndex=function()return 43 end}
  mmdhl.DrawCarrier(new,false,0)
  assert(new.MMDNamesSent==asset,'the materials were not registered: '..tostring(mmdhl.renderError))
  local out={}
  for name,material in pairs(created)do
   if ahead then assert(material.params.kept,'the first draw made '..name)material.params.kept=nil end
   local keys={}for k,v in pairs(material.params)do keys[#keys+1]=k..'='..tostring(v)end table.sort(keys)
   out[#out+1]=name:gsub(asset,'*')..' '..material.shader..' '..material.texture:GetName()..' '..table.concat(keys,' ')
  end
  table.sort(out)return table.concat(out,'\n'),#out,rests,bindings[#bindings]
 end
 local drawn,count,_,names=made('plain')
 local ready,same,rests,readyNames=made('early',true)
 assert(drawn==ready and count==same,'other materials than at a first draw:\n'..drawn..'\n--\n'..ready)
 assert(count==(remix and 2 or 7),count..' materials')assert(rests==(remix and 3 or 6),rests..' rests')
 for i=1,3 do assert((names.soft[i]:gsub('plain','*'))==(readyNames.soft[i]:gsub('early','*')),'another soft name')end
 -- A draw in the middle of it: both end with one list of the same names.
 for name in pairs(created)do created[name]=nil end
 local parts={materials={{path='fixture/1',twoSided=false,softTriangles=3},{path='fixture/2',twoSided=true,softTriangles=2}}}
 mmdhl.assets.middle=parts mmdhl.GetAsset=function()return 'middle'end
 local job=coroutine.create(function()mmdhl.ReadyMaterials('middle',parts,coroutine.yield)end)
 for _=1,2 do assert(coroutine.resume(job))end
 local new={MMDHLClientInstance=3,MMDPresentationFrame=1,GetColor=entity.GetColor,GetMaterial=function()return ''end,GetSubMaterial=function()return ''end,EntIndex=function()return 44 end}
 mmdhl.DrawCarrier(new,false,0)
 local first=mmdhl.softMaterials.middle assert(new.MMDNamesSent=='middle' and first)
 while coroutine.status(job)~='dead'do assert(coroutine.resume(job))end
 assert(mmdhl.softMaterials.middle==first,'the list was replaced under a character that uses it')
end
cleanup.PostCleanupMap()
cleanup.ShutDown()
print('PASS: '..arg[2]..' depth shader routing, initialization, material readiness and draw state')
