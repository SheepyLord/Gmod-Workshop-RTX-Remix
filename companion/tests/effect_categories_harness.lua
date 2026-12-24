local source, scenario = ...
local function eq(a,b) assert(a==b,tostring(a).." ~= "..tostring(b)) end
CLIENT, NativeLoaderRenderGuard = true, {}
local now, writes, queries, loads = 0, {}, 0, 0
function RealTime() return now end
function include() return {L=function(text)return text end} end
local hooks, metas = {}, {CLuaEmitter={},CLuaParticle={}}
hook={Add=function(_,id,fn)hooks[id]=fn end}
function FindMetaTable(name)return metas[name]end
local originalAdd=function(self,name,...)self.args={name,...}return self.result end
metas.CLuaEmitter.Add=originalAdd
metas.CLuaParticle.SetMaterial=function(self,name)self.material=name return 'set' end
render={SetMaterial=function(mat,...)return mat,... end,DrawSprite=function(...)return 'draw',... end}
render.SetColorMaterial=function(...)return 'white',... end
render.SetColorMaterialIgnoreZ=render.SetColorMaterial
util={DecalEx=function(...)return 'decal',... end,Decal=function(...)return 'named',... end,
 DecalMaterial=function()error('observation must not choose another random decal variant')end}
local data={
 decal={shader='LightmappedGeneric',['$decal']=1,hashes={'0xA'}},
 particle={shader='UnlitGeneric',hashes={'0xB'}},
 sprite={shader='Sprite',hashes={'0xC'}},
 mesh={shader='UnlitGeneric',['$vertexcolor']=1,['$vertexalpha']=1,['$translucent']=1,hashes={'0xD'}},
 world={shader='LightmappedGeneric',hashes={'0xE'}},
 cold={shader='Sprite',hashes={}},
 white={shader='Sprite',texture='vgui/white',hashes={'0xF'}},
 invalid={shader='Sprite',hashes={'0x0','0x','0xz','0x12345678901234567','B','0x12\0'}},
}
local cached={'decal','sprite','mesh','world','cold','white','invalid'}
function Material(name)
 loads=loads+1;name=name:gsub('^!','');assert(name~='cold','cold material was loaded')
 local d=assert(data[name],name)
 return {GetName=function()return name end,IsError=function()return false end,
 GetShader=function()return d.shader end,GetInt=function(_,key)return d[key] or 0 end,
 GetTexture=function()return {IsError=function()return false end,GetName=function()return d.texture or name end}end}
end
RemixMaterial={GetCachedMaterials=function()return cached end,GetAllTextureHashes=function(name)queries=queries+1 return data[name].hashes end}
local failures, attempts=0,0
RemixConfig={SetConfigVariable=function(key,value)
 assert(key:match('^rtx%.gmod%.%a+TexturesForSession$'),'persistent option write')
 attempts=attempts+1
 if failures>0 then failures=failures-1 return false end
 writes[key]=value return true
end}
if scenario=='off' then NativeLoaderRenderGuard=nil end
if scenario=='server' then CLIENT=false end
if scenario=='no_api' then RemixConfig=nil RemixMaterial=nil end
assert(loadfile(source))()
local sync=hooks.nativeloader_effect_categories
if scenario=='off' or scenario=='server' then eq(sync,nil)eq(metas.CLuaEmitter.Add,originalAdd)print('PASS '..scenario)return end
local function tick(dt,count)
 now=now+dt
 for _=1,count or 1 do local before=queries sync()assert(queries-before<=12,'unbounded lookups') end
end
local opt=function(kind)return writes['rtx.gmod.'..kind..'TexturesForSession']end
if scenario=='no_api' then tick(1,10)eq(attempts,0)print('PASS '..scenario)return end
local emitter={result={}};eq(metas.CLuaEmitter.Add(emitter,'particle',7),emitter.result)eq(emitter.args[2],7)
tick(0,20)
eq(opt('particle'),'0x000000000000000b, 0x000000000000000c')
eq(opt('decal'),'0x000000000000000a')
eq(opt('legacyEffect'),'0x000000000000000d')
if scenario=='changes' then
 data.particle.hashes={'0x1234'};data.decal.hashes={};tick(3,30)
 eq(opt('particle'),'0x000000000000000c, 0x0000000000001234')eq(opt('decal'),'')
elseif scenario=='wrappers' then
 local mat=Material('mesh');eq(render.SetMaterial(mat,7),mat);eq(render.DrawSprite(9),'draw')
 eq(util.DecalEx(Material('decal'),3),'decal');eq(util.Decal('Blood',3),'named')
 eq(metas.CLuaParticle.SetMaterial({},'particle'),'set')
 tick(3,30);assert(opt('particle'):find('000000000000000d',1,true))
elseif scenario=='retry' then
 failures=20;data.particle.hashes={'0x1234'};local before=attempts;tick(3,20)
 local failed=attempts;tick(0.01,100);eq(attempts,failed);assert(failed>before)
 failures=0;tick(70,30);assert(opt('particle'):find('0000000000001234',1,true))
elseif scenario=='bounded' then
 for i=1,9000 do
  local name='particle'..i;data[name]={shader='Sprite',hashes={'0xB'}}
  metas.CLuaEmitter.Add(emitter,name,i)
 end
 eq(NativeLoaderEffectCategories.Status(),4096)
 tick(1,10);eq(emitter.args[2],9000)
elseif scenario=='packed_flags' then
 data.packed={shader='UnlitGeneric_DX6',['$flags']=2097152+16+32,hashes={'0x10'}}
 data.packeddecal={shader='VertexLitGeneric_DX6',['$flags']=65536,hashes={'0x11'}}
 data.packedsprite={shader='SpriteCard_DX9',hashes={'0x12'}}
 for _,name in ipairs({'packed','packeddecal','packedsprite'}) do cached[#cached+1]=name end
 tick(3,30)
 assert(opt('legacyEffect'):find('0000000000000010',1,true))
 assert(opt('decal'):find('0000000000000011',1,true))
 assert(opt('particle'):find('0000000000000012',1,true))
elseif scenario=='color_helper' then
 render.SetMaterial(Material('mesh'))
 eq(render.SetColorMaterial(9),'white');render.DrawSprite()
 render.SetMaterial(Material('mesh'))
 eq(render.SetColorMaterialIgnoreZ(9),'white');render.DrawSprite()
 tick(3,30)
 assert(not opt('particle'):find('000000000000000d',1,true),'white helper tagged the previous mesh')
elseif scenario=='hash_budget' then
 data.particle.hashes={}
 for i=1,10000 do data.particle.hashes[i]=string.format('0x%x',i) end
 tick(3,30)
 local _,count=opt('particle'):gsub('0x','')
 eq(count,64)
 assert(not opt('particle'):find('0000000000000041',1,true),'material hash cap')
elseif scenario=='burst' then
 -- A burst can use one alias and then a different name on the very same material object.
 local label,count='!FX\\Spark.vmt',0
 local mat={GetName=function()count=count+1 return label end}
 data['fx/spark']={shader='UnlitGeneric',hashes={'0x0','0x0000000000000000','0xyz','0X00AB','0xab','0xBC'}}
 data['!fold']={shader='UnlitGeneric',hashes={'0xc0'}}
 data.fold={shader='UnlitGeneric',hashes={'0xd0'}}
 render.SetMaterial(mat)
 local substitutions,gsub=0,string.gsub
 string.gsub=function(...)substitutions=substitutions+1 return gsub(...)end
 for i=1,500 do assert(render.DrawSprite(i)=='draw') end
 string.gsub=gsub
 eq(count,500)
 assert(substitutions<=3,'normalized the same alias for every sprite')
 label='!!fold'
 render.DrawSprite()
 label='!fold'
 render.DrawSprite()
 -- An ordinary world texture with many variants needs one valid draw to inspect its flags.
 data.world.hashes={}
 for i=1,64 do data.world.hashes[i]=string.format('0x%x',1000+i) end
 local formatted,rep=0,string.rep
 string.rep=function(...)formatted=formatted+1 return rep(...)end
 tick(3,30)
 string.rep=rep
 assert(formatted<64,'formatted every variant of an ordinary world texture')
 eq(opt('particle'),'0x000000000000000b, 0x000000000000000c, 0x00000000000000ab, 0x00000000000000bc, 0x00000000000000c0, 0x00000000000000d0')
elseif scenario=='revision' then
 -- With the tracker's revision nothing is read again until it changes, or twenty seconds later.
 local revision,polls,scans=1,0,0
 local cachedMaterials=RemixMaterial.GetCachedMaterials
 RemixMaterial.GetCachedMaterials=function()scans=scans+1 return cachedMaterials()end
 RemixMaterial.GetMaterialHashRevision=function()polls=polls+1 return revision end
 local function seconds(s) for _=1,s*60 do tick(1/60) end end
 for i=1,40 do cached[#cached+1]='wall'..i data['wall'..i]={shader='LightmappedGeneric',hashes={'0x'..(100+i)}} end
 tick(3) seconds(1)
 local before,read=loads,scans
 seconds(6)
 eq(scans,read)
 -- The three effects are still looked at every two seconds, the walls, the world and the shared white not.
 assert(loads-before<=4*4,'ordinary materials were looked up again: '..(loads-before))
 assert(polls<=32,'the revision is asked for four times a second: '..polls)
 -- A material that comes is there within two seconds and a little.
 cached[#cached+1]='late' data.late={shader='Sprite',hashes={'0xAA'}} revision=2
 seconds(2.5) assert(opt('particle'):find('00000000000000aa',1,true),'a new effect')
 -- One whose hash comes later: the revision says when.
 cached[#cached+1]='slow' data.slow={shader='Sprite',hashes={}} revision=3
 seconds(2.5) data.slow.hashes={'0xBB'} revision=4
 seconds(.75) assert(opt('particle'):find('00000000000000bb',1,true),'a late hash')
 -- Lua turns a wall into an effect: the render guard says so.
 seconds(3) data.wall7.shader='Sprite'
 seconds(1) assert(not opt('particle'):find('0000000000000107',1,true))
 NativeLoaderRenderGuard.MaterialChanged({GetName=function()return 'Wall7'end})
 seconds(.5) assert(opt('particle'):find('0000000000000107',1,true),'a changed material')
 -- One changed that cannot say its name: which one is not known, so all of them are looked at again.
 seconds(3) data.wall8.shader='Sprite'
 seconds(3) assert(not opt('particle'):find('0000000000000108',1,true))
 NativeLoaderRenderGuard.MaterialChanged({GetName=function()error('gone')end})
 seconds(3) assert(opt('particle'):find('0000000000000108',1,true),'a changed material without a name')
 -- Nothing said so: it is found all the same once the safety look comes round.
 data.wall9.shader='Sprite'
 seconds(43) assert(opt('particle'):find('0000000000000109',1,true),'the safety look')
 -- Effects still drawn stay although the cache is read every twenty seconds only.
 seconds(130) assert(opt('particle'):find('000000000000000c',1,true) and opt('decal'):find('000000000000000a',1,true),'expired')
elseif scenario=='revision_gone' then
 -- The tracker has no answer while textures stream in or a refresh is under way: the draw cache is read every two seconds.
 local revision=1
 RemixMaterial.GetMaterialHashRevision=function() return revision end
 local function seconds(s) for _=1,s*60 do tick(1/60) end end
 tick(3) seconds(1)
 revision=nil
 cached[#cached+1]='smoke' data.smoke={shader='SpriteCard',hashes={'0xAA'}}
 local waited=0
 while not (opt('particle') or ''):find('00000000000000aa',1,true) do seconds(.25) waited=waited+.25 assert(waited<60,'never') end
 assert(waited<=2.5,'a new effect waited while the lookup was unavailable: '..waited..' s')
elseif scenario=='quiet' then
 -- R28: nothing changed, so the lists are not built again (no sort, no write); a change builds them once more.
 local sorts,realSort=0,table.sort
 table.sort=function(...)sorts=sorts+1 return realSort(...)end
 local before=attempts
 tick(0.3,400);tick(5,400)
 eq(sorts,0)eq(attempts,before)
 data.sprite.hashes={'0xC','0xCC'};tick(3,60)
 assert(sorts>=3 and sorts<=6,'one rebuild for the change: '..sorts)
 assert(opt('particle'):find('00000000000000cc',1,true))
 local after=sorts;tick(5,400);eq(sorts,after)
 table.sort=realSort
elseif scenario=='late_hash' then
 data.cold.hashes={'0x123'};Material=function(name)
  name=name:gsub('^!','');return {IsError=function()return false end,GetShader=function()return 'Sprite' end,
  GetInt=function()return 0 end,GetTexture=function()return {IsError=function()return false end,GetName=function()return name end}end}
 end
 tick(3,30);assert(opt('particle'):find('0000000000000123',1,true))
end
print('PASS '..scenario)
