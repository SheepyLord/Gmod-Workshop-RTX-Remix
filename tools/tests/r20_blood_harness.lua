-- Execute the real R20-C controllers against deterministic, small GMod API doubles.
local root, scenario = arg[1], arg[2]
local function source(path) return root .. "/companion/nativeloader/lua/" .. path end
local clock, calls, cvs, callbacks, hooks, commands = 0, {}, {}, {}, {}, {}
CLIENT, SERVER = true, false
function CurTime() return clock end
math.Clamp = function(v, a, b) return math.max(a, math.min(v, b)) end
math.Rand = function(a, b) return (a + b) / 2 end
local V = {} V.__index = V
function Vector(x, y, z) return setmetatable({x=x or 0,y=y or 0,z=z or 0}, V) end
function V.__add(a,b) return Vector(a.x+b.x,a.y+b.y,a.z+b.z) end
function V.__sub(a,b) return Vector(a.x-b.x,a.y-b.y,a.z-b.z) end
function V.__mul(a,b) return Vector(a.x*b,a.y*b,a.z*b) end
function V:LengthSqr() return self.x^2+self.y^2+self.z^2 end
function V:Distance(b) return math.sqrt((self-b):LengthSqr()) end
function V:GetNormalized() local n=math.sqrt(self:LengthSqr()) return n>0 and self*(1/n) or Vector() end
function V:Cross(b) return Vector(self.y*b.z-self.z*b.y,self.z*b.x-self.x*b.z,self.x*b.y-self.y*b.x) end
function VectorRand() return Vector(0,.2,.1) end
function EyePos() return Vector(-100,0,0) end
function Color(r,g,b,a) return {r=r,g=g,b=b,a=a or 255} end
function IsColor(c) return type(c)=='table' and c.r ~= nil end
function HSVToColor(h,s,v) return Color(h % 255, s*255, v*255) end
color_white = Color(255,255,255)
isfunction = function(v) return type(v)=='function' end
istable = function(v) return type(v)=='table' end
function IsValid(v) return v ~= nil and v ~= false end
function CreateClientConVar(name, default)
    if cvs[name] then return cvs[name] end
    local cv = {value=tostring(default), default=tostring(default)}
    function cv:GetString() return self.value end
    function cv:GetFloat() return tonumber(self.value) or 0 end
    function cv:GetInt() return math.floor(self:GetFloat()) end
    function cv:GetBool() return self:GetFloat() ~= 0 end
    function cv:GetName() return name end
    function cv:GetDefault() return self.default end
    cvs[name]=cv return cv
end
GetConVar = function(name) return cvs[name] end
cvars = {AddChangeCallback=function(name,fn,id) callbacks[name]=callbacks[name] or {} callbacks[name][id]=fn end}
function RunConsoleCommand(name, value)
    if cvs[name] then
        local old=cvs[name].value cvs[name].value=tostring(value)
        for _,fn in pairs(callbacks[name] or {}) do fn(name,old,tostring(value)) end
    end
end
hook = {
    Add=function(event,id,fn) hooks[event]=hooks[event] or {} hooks[event][id]=fn end,
    Remove=function(event,id) if hooks[event] then hooks[event][id]=nil end end,
    Run=function(event,...) for _,fn in pairs(hooks[event] or {}) do local r=fn(...) if r~=nil then return r end end end,
}
concommand = {Add=function(name,fn) commands[name]=fn end}
local mats = {}
function Material(name)
    if mats[name] then return mats[name] end
    local mat={name=name}
    function mat:GetName() return self.name end
    function mat:IsError() return false end
    function mat:GetShader()
        if self.shader then return self.shader end
        local model = self.name:find('_model',1,true) or (not self.name:find('_subrect',1,true) and
            (self.name:find('decals/flesh/',1,true) or self.name:find('decals/alienflesh/',1,true) or self.name:find('decals/antlion/',1,true)))
        return model and 'VertexLitGeneric' or 'LightmappedGeneric'
    end
    function mat:GetTexture(key)
        local value=self[key] or ('original:'..self.name)
        if type(value)=='string' then return {GetName=function() return value end} end
        return value
    end
    function mat:GetVector(key) return self[key] or Vector(.7,.8,.9) end
    function mat:SetTexture(key,value)
        if calls.watch_material==self.name then
            calls.material_writes=(calls.material_writes or 0)+1
            calls.texture_trace=calls.texture_trace or {}
            calls.texture_trace[#calls.texture_trace+1]=type(value)=='string' and value or value:GetName()
        end
        self[key]=value
    end
    function mat:SetVector(key,value) self[key]=value end
    mats[name]=mat return mat
end
if scenario=='stock_materials' then
    -- GMod may hand Lua distinct userdata wrappers for one underlying material pointer.
    -- Material mutations still affect the same backing data; wrapper identity is not a key.
    local original_material=Material
    Material=function(name)
        local shared=original_material(name)
        return setmetatable({}, {__index=shared,__newindex=shared})
    end
end
CreateMaterial = function(name,shader,fields) local m=Material(name) for k,v in pairs(fields) do m[k]=v end return m end
local emitter_meta = {Add=function(self,mat,pos,...) return {mat=mat,pos=pos,extra={...},
    SetMaterial=function(s,m) s.mat=m s.material_changed=true end} end}
function FindMetaTable(name) if name=='CLuaEmitter' then return emitter_meta end end
-- A change of renderer makes every material anew, from the part's own .vmt files or from what Lua created it with, and
-- the companion then writes again what Lua had set (_nativeloader_material_writes.lua, the real file). `change` does both.
local change
if scenario=='renderer' then
    local engine,meta,writers,emitter={},{},{},FindMetaTable
    meta.__index=meta
    local function load(m)
        m.values={}
        if m.made then for key,value in pairs(m.made) do m.values[key]=value end return end
        local f=io.open(root..'/packages/blood-overhaul-rtx/nlblood/materials/'..m.name..'.vmt','rb')
        m.missing=not f if not f then return end
        local text=f:read('*a'):gsub('//[^\r\n]*','') f:close()
        m.shader=text:match('^%s*"?([%w_]+)')
        for key,value in text:gmatch('"(%$[%w_]+)"%s+"?([^"\r\n]+)') do
            local x,y,z=value:match('^%[%s*(%S+)%s+(%S+)%s+([^%s%]]+)')
            m.values[key:lower()]=x and Vector(tonumber(x),tonumber(y),tonumber(z)) or value:lower()
        end
    end
    local function object(m) return setmetatable({m=m},meta) end -- each look-up has an object of its own
    function meta:GetName() return self.m.name end
    function meta:IsError() return self.m.missing==true end
    function meta:GetShader() return self.m.shader end
    function meta:GetInt(key) return self.m.values[key] end
    function meta:GetVector(key) local v=self.m.values[key] or Vector(1,1,1) return Vector(v.x,v.y,v.z) end
    function meta:GetTexture(key) local value=self.m.values[key] return value and {GetName=function() return value end} end
    function writers.SetTexture(self,key,value) self.m.values[key]=(type(value)=='string' and value or value:GetName()):lower() end
    function writers.SetVector(self,key,value) self.m.values[key]=Vector(value.x,value.y,value.z) end
    function Material(name)
        name=name:lower()
        if not engine[name] then engine[name]={name=name} load(engine[name]) end
        return object(engine[name])
    end
    function CreateMaterial(name,shader,fields)
        if not engine[name] then engine[name]={name=name,shader=shader,made=fields} load(engine[name]) end
        return object(engine[name])
    end
    function FindMetaTable(name) if name=='IMaterial' then return meta end return emitter and emitter(name) or name=='CLuaEmitter' and emitter_meta or nil end
    function isvector(v) return getmetatable(v)==V end
    function ismatrix() return false end
    function V:Set(v) self.x,self.y,self.z=v.x,v.y,v.z end
    nlengineguard={SourceShadersV1=function() end}
    NativeLoaderRenderGuard={MaterialWriters=writers}
    dofile(source('autorun/_nativeloader_material_writes.lua'))
    local guard=NativeLoaderRenderGuard
    for method,original in pairs(writers) do
        -- As the render guard does it: report the write with the file and line of the caller, then make it.
        meta[method]=function(self,...)
            local from=debug.getinfo(2,'Sl')
            guard.MaterialWritten(self,method,from.source:gsub('\\','/'):match('/(lua/.*)$')..':'..from.currentline,...)
            return original(self,...)
        end
    end
    change=function(traced,forget)
        for _,m in pairs(engine) do load(m) end
        if forget then return end
        local count,failed=guard.ReplayMaterials(traced)
        assert(failed==0,'every value is written')
        hook.Run('NativeLoaderShaderChanged',not traced)
        return count
    end
    calls.look=function()
        local out={}
        for name,m in pairs(engine) do
            local v=m.values['$color2'] or m.values['$color']
            out[name]=tostring(m.values['$basetexture'])..(v and (' %.4f %.4f %.4f'):format(v.x,v.y,v.z) or '')
        end
        return out
    end
end
util = {
    DecalEx=function(...) calls.decals=calls.decals or {} table.insert(calls.decals,{...}) end,
    Effect=function(...) calls.effects=calls.effects or {} table.insert(calls.effects,{...}) end,
    TraceLine=function(t) return {Hit=true,Entity={},HitPos=t.start,HitNormal=Vector(0,0,1)} end,
}
local added = {}
function ParticleEmitter()
    if calls.fail_emitter then return end
    return {
        Add=function(self,mat,pos)
            if calls.reject then return end
            local p={material=mat,position=pos,props={}}
            setmetatable(p,{__index=function(_,key) return function(s,...) s.props[key]={...} end end})
            added[#added+1]=p return p
        end,
        Finish=function() end,
    }
end
local registered, registrations = nil, {}
effects = {Register=function(t,name) registrations[name]=t if name=='BloodImpact' then registered=t end end,
    Create=function() return nil end}
bit = require('bit')
game = {GetWorld=function() return false end}
file = {Exists=function() return false end}
include = function(path)
    if path=='nativeloader/i18n.lua' then return {L=function(s) return s end,N=function(s) return s end,PreparePanel=function() end} end
    if path=='nlblood/shapes.lua' then return dofile(root..'/packages/blood-overhaul-rtx/nlblood/lua/nlblood/shapes.lua') end
    if path=='nlblood/schemes.lua' then return dofile(root..'/packages/blood-overhaul-rtx/nlblood/lua/nlblood/schemes.lua') end
    return dofile(source(path))
end
timer = {Simple=function(_,fn) end}
spawnmenu = {AddToolMenuOption=function(...) calls.panels=calls.panels or {} table.insert(calls.panels,{...}) end,
    AddToolTab=function() end,AddToolCategory=function() end}

if scenario=='server_delivery' then
    SERVER,CLIENT=true,false
    local sent={}
    file.Exists=function() return true end
    AddCSLuaFile=function(path) sent[path or '<self>']=true end
    dofile(source('autorun/!nativeloader_blood.lua'))
    assert(sent['dynamic_toolgun_screen/nl_package.lua'] and sent['autorun/client/nativeloader_bundled_panels.lua'])
    assert(sent['nlblood/shapes.lua'] and sent['nativeloader/blood_impacts.lua'])
elseif scenario=='dts_bootstrap' then
    local count=0
    include=function(path) assert(path=='dynamic_toolgun_screen/nl_original_init.lua') count=count+1 DTScreen={Loaded=true} end
    dofile(source('nativeloader/dts_bootstrap.lua')) dofile(source('nativeloader/dts_bootstrap.lua'))
    assert(count==1)
    DTScreen={Loaded=true,Version='standalone'}
    dofile(source('nativeloader/dts_bootstrap.lua')) assert(count==1 and DTScreen.Version=='standalone')
    SERVER,CLIENT=true,false
    AddCSLuaFile=function() end
    dofile(source('nativeloader/dts_bootstrap.lua')) dofile(source('nativeloader/dts_bootstrap.lua'))
    assert(count==2)
elseif scenario=='budget' then
    local Budget=include('nativeloader/blood_budget.lua')
    local b=Budget.New(3,2)
    assert(b:Take(0,2) and b:Take(.1,2) and not b:Take(.2,2))
    assert(not b:Take(1.5,2), 'live cap survives second rollover')
    assert(b:Take(2,2) and b:Take(2.1,2) and not b:Take(2.2,2))
    local rate=Budget.New(3,10)
    assert(rate:Take(0,.01) and rate:Take(.2,.01) and rate:Take(.9,.01))
    assert(not rate:Take(.99,.01),'rolling-second cap, not calendar buckets')
    assert(rate:Take(1,.01) and not rate:Take(1.01,.01))
    local map=Budget.New(2,3)
    assert(map:Take(0,math.huge) and map:Take(.1,math.huge))
    assert(map:Take(10,math.huge) and not map:Take(1000,math.huge))
    map:Reset() assert(map:Take(1000,math.huge))
elseif scenario=='coexist' or scenario=='absent' or scenario=='preloaded' then
    local loaded={}
    file.Exists=function(path) return scenario~='absent' and (path=='nlblood/shapes.lua' or path=='dynamic_toolgun_screen/nl_package.lua') end
    include=function(path)
        loaded[path]=(loaded[path] or 0)+1
        if path=='nlblood/shapes.lua' then return {} end
    end
    local before=include
    local original
    if scenario=='preloaded' then
        original=util.DecalEx
        BloodOverhaul={OrigDecalEx=original,ConVars={enable={}}}
        util.DecalEx=assert(loadstring('return function() error("old mixer ran") end','@lua/bloodoverhaul/cl_core.lua'))()
        hook.Add('InitPostEntity','bloodoverhaul_apply',function() error('old apply ran') end)
        hook.Add('AddToolMenuCategories','bloodoverhaul_menu',function() error('old category ran') end)
    end
    dofile(source('autorun/!nativeloader_blood.lua'))
    if scenario=='absent' then assert(include==before and not BloodOverhaul) else
        assert(BloodOverhaul.Packaged and NativeLoaderBundledDTS)
        -- Either standalone or package virtual source can be selected; both use these old paths.
        for _=1,2 do
            for _,p in ipairs({'sh_shapes','cl_schemes','cl_core','cl_menu'}) do include('bloodoverhaul/'..p..'.lua') end
            include('dynamic_toolgun_screen/cl_core.lua')
        end
        assert(not loaded['bloodoverhaul/cl_core.lua'])
        assert(loaded['dynamic_toolgun_screen/cl_core.lua']==1)
        include('dynamic_toolgun_screen/lang/fr.lua') include('dynamic_toolgun_screen/lang/fr.lua')
        assert(loaded['dynamic_toolgun_screen/lang/fr.lua']==2,'language reload must work')
        include('other/addon.lua') include('other/addon.lua') assert(loaded['other/addon.lua']==2)
        local guarded=include dofile(source('autorun/!nativeloader_blood.lua')) assert(guarded==include)
        assert(loaded['nativeloader/blood_core.lua']==1 and loaded['nativeloader/blood_impacts.lua']==1)
        if original then
            assert(util.DecalEx==original)
            assert(not hooks.InitPostEntity.bloodoverhaul_apply and not hooks.AddToolMenuCategories.bloodoverhaul_menu)
        end
    end
elseif scenario=='menu_fallback' then
    NativeLoaderBundledDTS=true
    dofile(source('autorun/client/nativeloader_bundled_panels.lua'))
    local adapter=spawnmenu.AddToolMenuOption
    dofile(source('autorun/client/nativeloader_bundled_panels.lua')) assert(adapter==spawnmenu.AddToolMenuOption)
    spawnmenu.AddToolMenuOption('Utilities','dts.menu.category','dts_settings','Settings','','',function() end)
    spawnmenu.AddToolMenuOption('Main','Render','dynamic_toolgun_screen','Screen','gmod_tool dynamic_toolgun_screen','',function() end)
    assert(#calls.panels==1 and calls.panels[1][1]=='RTX Remix' and calls.panels[1][2]=='Rendering')
    assert(calls.panels[1][5]=='gmod_tool dynamic_toolgun_screen')
elseif scenario=='menu' then
    NativeLoaderBundledDTS=true
    dofile(source('autorun/client/nativeloader_menu.lua'))
    spawnmenu.AddToolMenuOption('Utilities','dts.menu.category','dts_settings','#dts.menu.settings','','',function() end)
    spawnmenu.AddToolMenuOption('Main','Render','dynamic_toolgun_screen','#tool.dynamic_toolgun_screen.name','gmod_tool dynamic_toolgun_screen','',function() end)
    spawnmenu.AddToolMenuOption('Utilities','Other','other','Other','','',function() end)
    assert(#calls.panels==2)
    local moved=calls.panels[1]
    assert(moved[1]=='RTX Remix' and moved[2]=='Rendering' and moved[3]=='dynamic_toolgun_screen')
    assert(moved[4]=='Dynamic toolgun screen' and moved[5]=='gmod_tool dynamic_toolgun_screen')
    assert(calls.panels[2][1]=='Utilities')
    NativeLoaderBundledDTS=false
    spawnmenu.AddToolMenuOption('Utilities','dts.menu.category','dts_settings','Settings','','',function() end)
    assert(#calls.panels==3 and calls.panels[3][1]=='Utilities')
else
    BloodOverhaul={Packaged=true,Shapes=include('nlblood/shapes.lua')}
    if scenario=='previous_impact' then
        effects.Create=function(name) if name=='Impact' then return {
            Init=function(self,data) calls.previous_data=data self.started=true end,
            Think=function(self) return self.started end,Render=function(self) self.rendered=true end,
            helper=17,
        } end end
    end
    if scenario=='foreign' then
        local foreign={ Init=function() calls.foreign=true end }
        effects.Register(foreign,'BloodImpact')
        effects.Create=function(name) return registrations[name] end
    end
    include('nlblood/schemes.lua') include('nativeloader/blood_core.lua') include('nativeloader/blood_impacts.lua')
    local BO=BloodOverhaul
    local data={GetColor=function() return 0 end,GetOrigin=function() return Vector() end,
                GetNormal=function() return Vector(1,0,0) end,GetScale=function() return 2 end}
    local function hit() registered:Init(data) end
    if scenario=='ragdolls' or scenario=='previous_impact' or scenario=='multi_hit' or scenario=='foreign'
        or scenario=='reported' or scenario=='donor' or scenario=='emitter' or scenario=='window' then
        function EffectData()
            local d={}
            for _,key in ipairs({'Origin','Normal','Color','Scale'}) do
                d['Set'..key]=function(self,v) self[key]=v end
                d['Get'..key]=function(self) return self[key] end
            end
            return d
        end
        local rag={IsRagdoll=function() return true end,GetClass=function() return 'prop_ragdoll' end,
                   GetBloodColor=function() return nil end,IsWorld=function() return false end}
        local victim=rag
        local surface=70
        util.GetSurfaceData=function() return {material=surface} end
        data.GetEntity=function() return victim end
        data.GetStart=function() return Vector(-100,0,0) end
        data.GetDamageType=function() return 2 end
        data.GetSurfaceProp=function() return 39 end
        data.GetScale=function() return 1 end
        if scenario=='emitter' then
            local original,stats=ParticleEmitter,BO.ImpactStats
            for _,mode in ipairs({"constructor","first","two","setter","finish","liquid"}) do
                clock=clock+2
                local finish,attempts,flows=0,0,0
                local base,charged=stats.particles,BO.ImpactBudgets.particles.total
                calls.effects={}
                if mode=="liquid" then BO.Liquid={Ready=function() return true end,Hit=function() flows=flows+1 return true end} end
                ParticleEmitter=function(...)
                    if mode=="constructor" then error("no emitter") end
                    local emitter=original(...)
                    local add=emitter.Add
                    function emitter:Add(...)
                        attempts=attempts+1
                        if mode=="first" or mode=="liquid" or mode=="two" and attempts>2 then error("broken Add") end
                        local p=add(self,...)
                        if mode=="setter" then p.SetVelocity=function() error("broken setter") end end
                        return p
                    end
                    function emitter:Finish()
                        finish=finish+1
                        if mode=="finish" then error("broken Finish") end
                    end
                    return emitter
                end
                victim=nil hit()
                victim=rag ParticleEmitter=original BO.Liquid=nil
                registrations.Impact.Init({},data)
                local expected=mode=="two" and 2 or mode=="finish" and BO.ImpactPlan(1,100,1) or 0
                local fallback=expected==0 and mode~="liquid"
                assert(#calls.effects==(fallback and 2 or 1) and calls.effects[#calls.effects][1]=="Impact",mode.." surface forwarding")
                if fallback then assert(calls.effects[1][1]=="BloodImpact" and calls.effects[1][3]==false) end
                assert(stats.particles-base==expected and flows==(mode=="liquid" and 1 or 0),mode.." admitted once")
                assert(BO.ImpactBudgets.particles.total-charged==(mode=="liquid" and 12 or expected),mode.." charge")
                assert(finish==(mode=="constructor" and 0 or 1),mode.." finish")
                if mode=="setter" then assert(added[#added].props.SetDieTime[1]==0,"unfinished particle retired") end
            end
        elseif scenario=='window' then
            local point,stats,queries=Vector(),BO.ImpactStats,0
            data.GetOrigin=function() return point end
            data.GetStart=function() return point-Vector(100,0,0) end
            hook.Add("NativeLoaderBloodImpact","crowd",function() queries=queries+1 return true end)
            for _,n in ipairs({64,65,75,80,120,160}) do
                clock=clock+2
                local base,dups,culls,asks=stats.accepted,stats.duplicates,stats.culled,queries
                victim=nil
                for i=1,n do point=Vector(i*2,0,0) hit() end
                victim=rag
                for i=1,n do point=Vector(i*2,0,0) registrations.Impact.Init({},data) end
                local accepted=math.min(n,80)
                assert(stats.accepted-base==accepted and queries-asks==accepted and stats.duplicates-dups==n and stats.culled-culls==n-accepted,
                    "window must hold all outstanding surface matches including culls: "..n)
            end
        elseif scenario=='reported' then
            local stats,queries=BO.ImpactStats,0
            local function burst() victim=nil hit() victim=rag end
            local function impact(name)
                local before=calls.effects and #calls.effects or 0
                registrations[name].Init({},data)
                local call=calls.effects[before+1]
                assert(#calls.effects==before+1 and call[1]==name and call[2]==data and call[3]==false, "one original surface dispatch")
            end
            local function series(kind,first)
                clock=clock+2
                local base,old,stock,denied=stats.accepted,#added,stats.stock,stats.culled
                queries=0
                hook.Add("NativeLoaderBloodImpact","once",function()
                    queries=queries+1
                    if kind=="exception" then error("query failed") end
                    if kind=="claim" then return queries==1 end
                end)
                if kind=="full" then BO.ImpactBudgets.particles:TakeMany(clock,1,512) end
                if kind=="liquid" then BO.Liquid={Ready=function() return true end,Hit=function() error("module failed") end} end
                calls.reject=kind=="fail"
                burst()
                calls.reject=false
                BO.Liquid=nil
                if kind=="full" then BO.ImpactBudgets.particles:Reset() end
                impact(first)
                for _,name in ipairs({"Impact","Impact_GMOD","RagdollImpact"}) do if name~=first then impact(name) end end
                hook.Remove("NativeLoaderBloodImpact","once")
                assert(queries==1,kind.." / "..first.." repeated query")
                assert(stats.accepted-base==((kind=="fail" or kind=="full") and 0 or 1))
                assert(stats.stock-stock==(kind=="fail" and 1 or 0))
                assert(stats.culled-denied==(kind=="full" and 1 or 0))
                local drawn=kind=="normal" or kind=="exception" or kind=="liquid"
                assert(#added-old==(drawn and BO.ImpactPlan(1,100,1) or 0),kind.." second spray")
            end
            for _,name in ipairs({"Impact","Impact_GMOD","RagdollImpact"}) do
                for _,kind in ipairs({"claim","fail","full","normal","exception","liquid"}) do series(kind,name) end
            end
            assert(stats.query_errors==3 and stats.liquid_errors==3,"a provider failure uses the remaining providers")
            clock=clock+2
            local accepted=stats.accepted
            burst() burst()
            impact("RagdollImpact") impact("RagdollImpact")
            impact("Impact_GMOD") impact("Impact") impact("Impact_GMOD") impact("Impact")
            assert(stats.accepted==accepted+2,"each name belongs to each pellet once")
            impact("Impact")
            assert(stats.accepted==accepted+3,"next coincident pellet")
            clock=clock+2
            burst() impact("Impact_GMOD")
            victim=setmetatable({},{__index=rag})
            impact("RagdollImpact")
            assert(stats.accepted==accepted+5,"one unbound report cannot claim two actors")
            clock=clock+2
            burst() clock=clock+.01 impact("Impact")
            assert(stats.accepted==accepted+7,"unbound reports cannot cross frames")
            clock=clock+2
            hook.Run("CreateClientsideRagdoll",{},rag)
            util.TraceLine=function(t) assert(t.hitclientonly) return {Hit=true,Entity=rag,HitPos=Vector(),MatType=70} end
            burst() victim=nil impact("RagdollImpact")
            assert(stats.accepted==accepted+8,"a traced client body also consumes the anonymous report")
            clock=clock+2
            victim=rag
            local stock=stats.stock
            calls.reject=true impact("Impact_GMOD") calls.reject=false
            hit() impact("Impact")
            assert(stats.accepted==accepted+8 and stats.stock==stock+1,"a failed surface observation can forward the later real BloodImpact once")
            clock=clock+2
            local code=0
            data.GetColor=function() return code end
            victim=nil code=1 hit()
            victim=rag impact("Impact")
            assert(stats.accepted==accepted+10,"a different family cannot claim the next actor")
            clock=clock+2
            data.GetOrigin=function() return Vector(5000,0,0) end
            code=0 burst()
            local count=stats.culled
            impact("RagdollImpact")
            assert(stats.culled==count and stats.accepted==accepted+10,"a distance cull covers the entire event")
        elseif scenario=='donor' then
            local stats=BO.ImpactStats
            hook.Run("CreateClientsideRagdoll",{GetBloodColor=function() return 6 end},rag)
            local function fire(kind)
                clock=clock+2
                surface=kind
                registrations.Impact.Init({},data)
            end
            fire(77) fire(nil)
            assert(stats.accepted==0 and #added==0,"known donor must not turn metal or missing surfaces into flesh")
            fire(70)
            assert(stats.accepted==1 and stats.last_colour==6,"absent engine code retains the donor colour")
            rag.GetBloodColor=function() return -1 end
            fire(70) victim=rag hit()
            assert(stats.accepted==1 and #calls.effects==4,"current no-blood outranks donor on both routes")
            rag.GetBloodColor=function() return 3 end
            fire(70) assert(stats.accepted==1 and #calls.effects==5,"mechanical recipient")
            rag.GetBloodColor=function() return 2 end
            fire(70) assert(stats.accepted==2 and stats.last_colour==2,"current recipient colour")
        elseif scenario=='foreign' then
            hit() assert(calls.foreign and #added==0)
            registrations.Impact.Init({},data)
            assert(#added==0 and #calls.effects==1 and calls.effects[1][1]=='Impact')
        elseif scenario=='multi_hit' then
            local point,start=Vector(),Vector(-100,0,0)
            data.GetOrigin=function() return point end
            data.GetStart=function() return start end
            local id=9
            rag.GetCreationID=function() return id end
            local function fire(name) registrations[name].Init({},data) end
            fire("Impact") fire("Impact_GMOD") fire("RagdollImpact") hit()
            assert(BO.ImpactStats.accepted==1 and BO.ImpactStats.duplicates==3 and #calls.effects==3)
            fire("Impact_GMOD") fire("Impact_GMOD") fire("Impact") fire("Impact")
            assert(BO.ImpactStats.accepted==3 and #calls.effects==7, "one match per observed pellet and effect name")
            point=Vector(.5,0,0) fire("RagdollImpact")
            start=Vector(-120,0,0) fire("Impact")
            id=10 fire("Impact_GMOD")
            victim=setmetatable({},{__index=rag}) fire("Impact")
            assert(BO.ImpactStats.accepted==7, "nearby contact, new ray, recycled id and second actor")
            clock=.04 fire("RagdollImpact")
            assert(BO.ImpactStats.accepted==8, "the duplicate window expired")
            hook.Run("PostCleanupMap") fire("Impact")
            assert(BO.ImpactStats.accepted==9, "map change revoked previous observations")
            NativeLoaderRasterActive=true fire("Impact")
            assert(BO.ImpactStats.accepted==9 and #calls.effects==14, "Source keeps the complete ordinary Impact")
            NativeLoaderRasterActive=false
            effects.Create=function(name) if name=='BloodImpact' then return {Init=function() end} end end
            fire("Impact") assert(BO.ImpactStats.accepted==9 and #calls.effects==15, "late add-on owns the next hit")
            effects.Create=function() end
            local former={code=6,actor=41}
            function former:GetBloodColor() return self.code end
            function former:GetNW2Int(key) assert(key=="MMDHLGeneration") return self.actor end
            local current=42
            function victim:GetNW2Entity(key) assert(key=="MMDHLFormerActor") return former end
            function victim:GetNW2Int(key) return key=="MMDHLGeneration" and current or 41 end
            fire("Impact_GMOD")
            assert(BO.ImpactStats.accepted==10 and BO.ImpactStats.last_colour==6,"existing active body inherited the donor palette")
            former.code=-1
            fire("Impact")
            assert(BO.ImpactStats.accepted==10,"a bloodless actor stays dry on its new body")
            current,former.actor=43,44
            fire("Impact")
            assert(BO.ImpactStats.accepted==11 and BO.ImpactStats.last_colour==0,"fresh binding and stale donor")
        elseif scenario=='previous_impact' then
            victim={IsRagdoll=function() return false end,GetClass=function() return 'prop_physics' end,IsWorld=function() return false end}
            local self={}
            registrations.Impact.Init(self,data)
            assert(calls.previous_data==data and self.helper==17 and #added==0)
            assert(registrations.Impact.Think(self)) registrations.Impact.Render(self) assert(self.rendered)
        else
            registrations.Impact.Init({},data)
            assert(BO.ImpactStats.ragdoll_impacts==1 and #added>0 and BO.ImpactStats.last_colour==0)
            assert(calls.effects[#calls.effects][1]=='Impact' and calls.effects[#calls.effects][2]==data and calls.effects[#calls.effects][3]==false)
            local n=#added
            registrations.Impact_GMOD.Init({},data) assert(#added==n,'cross-name duplicate')
            registrations.Impact.Init({},data) assert(#added>n,'separate pellet')
            n=#added surface=77 clock=.1 registrations.Impact.Init({},data) assert(#added==n,'metal stays dry')
            surface=70 rag.GetBloodColor=function() return -1 end
            registrations.Impact.Init({},data) assert(#added==n,'explicitly bloodless stays dry')
            rag.GetBloodColor=function() return nil end
            hook.Run('CreateClientsideRagdoll',{GetBloodColor=function() return 6 end},rag)
            registrations.Impact.Init({},data) assert(BO.ImpactStats.last_colour==6,'source blood colour retained')
            victim=false
            util.TraceLine=function(t) assert(t.hitclientonly) return {Hit=true,Entity=rag,HitPos=Vector(8,0,0),MatType=70} end
            clock=.2 registrations.Impact.Init({},data) assert(BO.ImpactStats.last_colour==6)
            n=#added RunConsoleCommand('nativeloader_blood_impacts','0')
            registrations.Impact.Init({},data) assert(#added==n and calls.effects[#calls.effects][3]==false)
        end
    elseif scenario=='model_mark' then
        RENDERMODE_NORMAL,RENDERMODE_TRANSALPHA=0,4
        local ent={mode=0,code=0,id=71}
        function ent:IsNPC() return true end
        function ent:IsRagdoll() return false end
        function ent:IsWorld() return false end
        function ent:GetClass() return "npc_citizen" end
        function ent:GetBloodColor() return self.code end
        function ent:GetRenderMode() return self.mode end
        function ent:SetRenderMode(value) self.mode=value end
        function ent:GetCreationID() return self.id end
        local kind,impact_point,fail,subject=70,Vector(),false,nil
        util.GetSurfaceData=function() return {material=kind} end
        local modes={}
        util.Effect=function(name,d,override)
            assert((name=="Impact" or name=="Impact_GMOD" or name=="RagdollImpact") and not override and d:GetEntity()==ent)
            modes[#modes+1]=ent.mode
            if fail then error("simulated engine failure") end
        end
        data.GetEntity=function() return subject end
        local tr={GetDamageType=function() return 2 end,GetSurfaceProp=function() return 39 end,
            GetStart=function() return Vector(-100,0,0) end,GetOrigin=function() return impact_point end,
            GetEntity=function() return ent end,GetScale=function() return 1 end}
        local function impact() registrations.Impact.Init({},tr) end
        RunConsoleCommand("bloodoverhaul_scheme","rainbow")
        math.random=function() return 8 end
        hit() impact()
        assert(modes[1]==4 and ent.mode==0 and #calls.decals==1 and BO.ImpactStats.model_marks==1)
        assert(calls.decals[1][1]:GetName()=="decals/bloodoverhaul/red/bo_blood8")
        assert(calls.decals[1][1]["$color"].x==added[1].material["$color"].x and calls.decals[1][4].x==-1)
        impact() assert(modes[2]==0 and #calls.decals==1,"one projection for one burst")
        hit() impact_point=Vector(0,.5,0) impact()
        assert(modes[3]==0 and #calls.decals==1,"another point remains ordinary")
        impact_point=Vector() clock=.02 impact()
        assert(modes[4]==0 and #calls.decals==1,"a stale burst cannot claim the next bullet")
        subject=ent hit() ent.id=72 impact()
        assert(modes[5]==0 and #calls.decals==1,"the actor was replaced")
        subject=nil hit() kind=77 impact()
        assert(modes[6]==0 and #calls.decals==1,"a metal impact on the same actor")
        kind=70 ent.code=-1 impact()
        assert(modes[7]==4 and ent.mode==0 and #calls.decals==1 and BO.ImpactStats.model_hidden==1)
        ent.code=0 ent.mode=1 hit() impact()
        assert(modes[8]==1 and ent.mode==1 and #calls.decals==1,"a custom render mode remains untouched")
        ent.mode=0 hit() fail=true
        local ok=pcall(impact)
        assert(not ok and modes[9]==4 and ent.mode==0 and #calls.decals==2,"even an error restores the model")
        fail=false
        local draw=CreateClientConVar("r_drawmodeldecals","0")
        hit() impact() assert(modes[10]==0 and #calls.decals==2)
        draw.value="1"
        local previous=BO.ModelPattern
        BO.ModelPattern=function() return nil end
        hit() impact() assert(modes[11]==0 and #calls.decals==2,"missing model pattern uses native")
        BO.ModelPattern=previous
        NativeLoaderDX9Active=true ent.code=-1 impact()
        assert(modes[12]==0 and ent.mode==0 and #calls.decals==2,"Source retains complete native handling")
        NativeLoaderDX9Active=false ent.code=0
        RunConsoleCommand("bloodoverhaul_scheme","blue") hit() impact()
        assert(modes[13]==0 and #calls.decals==2,"a matching single-colour stock material stays in use")
        RunConsoleCommand("bloodoverhaul_scheme","rainbow")
        ent.IsRagdoll=function() return true end
        local accepted=BO.ImpactStats.accepted
        impact()
        assert(BO.ImpactStats.accepted==accepted+1 and modes[14]==4 and #calls.decals==3)
        hit() impact()
        assert(BO.ImpactStats.accepted==accepted+2 and modes[15]==4 and #calls.decals==4,"one pellet reported by two routes")
        clock=clock+1
        hit() registrations.Impact_GMOD.Init({},tr) registrations.RagdollImpact.Init({},tr) impact()
        assert(BO.ImpactStats.accepted==accepted+3 and modes[16]==0 and modes[17]==0 and modes[18]==4 and #calls.decals==5,
            "intermediate reports retain one sample for the native model mark")
        clock=clock+1
        hook.Add("NativeLoaderBloodImpact","owner",function() return true end)
        hit() impact()
        assert(BO.ImpactStats.accepted==accepted+4 and modes[19]==0 and #calls.decals==5,"an external owner is never assigned a model mark")
    elseif scenario=='owners' then
        local stats=BO.ImpactStats
        local asked=0
        hook.Add("NativeLoaderBloodImpact","owner",function(_,_,_,rgb)
            asked=asked+1
            assert(asked==1,"recursive colour query")
            rgb.r=0
            hit()
            return true
        end)
        hit()
        assert(stats.claimed==1 and stats.duplicates==1 and stats.impacts==1 and stats.accepted==1 and #added==0 and not calls.effects)
        assert(BO.StockColour(0).r==150,"query may not mutate the user's palette")
        hook.Remove("NativeLoaderBloodImpact","owner")
        calls.reject=true hit()
        assert(stats.failed==1 and stats.stock==1 and stats.accepted==1 and BO.ImpactBudgets.particles.total==0)
        calls.reject=false
        data.GetOrigin=function() return Vector(5000,0,0) end
        hit() assert(stats.culled==1 and stats.stock==1 and #added==0)
        data.GetOrigin=function() return Vector() end
        for i=1,100 do hit() end
        assert(stats.stock==1 and stats.suppressed>=100 and #calls.effects==1,"over-budget hits stay culled")
    elseif scenario=='opt_out' then
        local h=CreateClientConVar("violence_hblood","0")
        local a=CreateClientConVar("violence_ablood","1")
        local r=CreateClientConVar("r_drawparticles","1")
        local code=0
        data.GetColor=function() return code end
        hit() code=-1 hit() code=255 hit()
        local npc={IsRagdoll=function() return false end,GetClass=function() return "npc_citizen" end,GetBloodColor=function() return -1 end}
        code=1 data.GetEntity=function() return npc end hit()
        assert(#added==0 and not calls.effects and BO.ImpactStats.disabled==4)
        data.GetEntity=nil hit()
        local n=#added assert(n>0)
        a.value="0" hit()
        h.value,code,r.value="1",0,"0" hit()
        assert(#added==n and not calls.effects)
        r.value,code="1",3 hit()
        assert(#calls.effects==1 and calls.effects[1][2]==data and #added==n,"mechanical effect forwarded")
        code=0 NativeLoaderDX9Active=true hit()
        assert(#calls.effects==2 and #added==n)
        local ext=emitter_meta.Add({},'decals/blood1',Vector(),99)
        assert(ext.mat=='decals/blood1' and ext.extra[1]==99 and not ext.material_changed)
        local m=Material('decals/blood1')
        util.DecalEx(m,'ent','pos','normal','colour',1,1)
        assert(calls.decals[1][1]==m)
        NativeLoaderDX9Active=false hit()
        assert(#added>n and BO.ImpactStats.provider=="sprites")
    elseif scenario=='callbacks' then
        util.TraceLine=function(t) return {Hit=true,HitWorld=true,HitPos=t.start,HitNormal=Vector(0,0,1)} end
        hit()
        local first,second=added[1],added[2]
        first.props.SetCollideCallback[1](first,Vector(),Vector(0,0,1))
        assert(BO.ImpactBudgets.stains.total==1 and not calls.decals)
        hook.Run("NativeLoaderShaderChanged",true)
        hook.Run("NativeLoaderShaderChanged",false)
        second.props.SetCollideCallback[1](second,Vector(),Vector(0,0,1))
        for _=1,80 do hook.Run("PostRender") end
        assert(not calls.decals and BO.ImpactStats.landings==1 and second.props.SetDieTime[1]==0)
        local stains=BO.ImpactBudgets.stains
        assert(stains.total==0 and #stains.live==0 and #stains.recent==1,
            "cancelling a deferred mark returns the permanent reservation only")
        local before=#added
        hit()
        RunConsoleCommand("nativeloader_blood_impacts","0") RunConsoleCommand("nativeloader_blood_impacts","1")
        local p=added[before+1]
        p.props.SetCollideCallback[1](p,Vector(),Vector(0,0,1))
        assert(not calls.decals and BO.ImpactStats.landings==1)
    elseif scenario=='world_landing' then
        util.TraceLine=function(t) return {Hit=true,HitWorld=true,Entity=false,HitPos=t.start,HitNormal=Vector(0,0,1)} end
        hit()
        for _,p in ipairs(added) do
            if p.props.SetCollideCallback then p.props.SetCollideCallback[1](p,Vector(),Vector(0,0,1)) break end
        end
        assert(BO.ImpactStats.landings==1 and BO.ImpactStats.trace_misses==0)
        for _=1,60 do hook.Run('PostRender') end
        assert(BO.ImpactStats.stains==1 and #calls.decals==1)
    elseif scenario=='patterns_ahead' then
        -- An impact's patterns are loaded one material a frame, at the ends of frames, while its drops fly.
        util.TraceLine=function(t) return {Hit=true,HitWorld=true,Entity=false,HitPos=t.start,HitNormal=Vector(0,0,1)} end
        local loads,find={},Material
        Material=function(name)
            if name:find('decals/bloodoverhaul/red/',1,true) and not loads[name] then loads[name]=true loads[#loads+1]=name end
            return find(name)
        end
        local turn=0
        math.random=function(n) turn=turn+1 return (turn-1)%n+1 end
        hit()
        assert(#loads==0,'nothing is loaded in the middle of a frame')
        local drops,mist,used={},0,{}
        for _,p in ipairs(added) do
            used[p.material:GetName()]=true
            if p.props.SetCollideCallback then drops[#drops+1]=p else mist=mist+1 end
        end
        local kinds=0 for _ in pairs(used) do kinds=kinds+1 end
        assert(#drops>3 and mist>0 and kinds==2,'one material for the drops and one for the mist, not one for each pattern')
        -- The first drop lands at once: its stain waits for its pattern, the others' patterns come in their turn.
        drops[1].props.SetCollideCallback[1](drops[1],Vector(1,2,3),Vector(0,0,1))
        assert(not calls.decals and #loads==0 and BO.ImpactBudgets.stains.total==1)
        for frame=1,2*#drops do
            local before=#loads
            hook.Run('PostRender')
            assert(#loads-before==1,'one material a frame, got '..#loads-before)
            assert((calls.decals and #calls.decals or 0)==(frame>=2 and 1 or 0),'the stain comes with its pattern')
        end
        local d=calls.decals[1]
        assert(d[1]:GetName()=='decals/bloodoverhaul/red/bo_blood1' and d[3].x==1 and d[3].z==5 and d[4].z==1)
        hook.Run('PostRender') hook.Run('PostRender')
        assert(#loads==2*#drops,'and nothing after them')
        -- From now on a drop of a loaded pattern leaves its stain at once.
        drops[2].props.SetCollideCallback[1](drops[2],Vector(),Vector(0,0,1))
        assert(#calls.decals==2 and BO.ImpactStats.stains==2)
        -- One on something that moves does not wait, loaded or not; a cleanup drops what waits.
        util.TraceLine=function(t) return {Hit=true,Entity={},HitPos=t.start,HitNormal=Vector(0,0,1)} end
        data.GetColor=function() return 1 end
        local first=#added+1 hit()
        local landed=0
        for i=first,#added do
            local cb=added[i].props.SetCollideCallback
            if cb and landed==0 then landed=1 cb[1](added[i],Vector(),Vector(0,0,1)) end
        end
        assert(#calls.decals==3,'a stain on an entity is there at once')
        util.TraceLine=function(t) return {Hit=true,HitWorld=true,Entity=false,HitPos=t.start,HitNormal=Vector(0,0,1)} end
        for i=#added,first,-1 do
            local cb=added[i].props.SetCollideCallback
            if cb then cb[1](added[i],Vector(),Vector(0,0,1)) break end
        end
        assert(#calls.decals==3)
        hook.Run('PostCleanupMap')
        for _=1,80 do hook.Run('PostRender') end
        assert(#calls.decals==3,'no stain appears after the map was cleaned up')
        -- Rainbow keeps the same sample across all of one hit, and varies across hits.
        RunConsoleCommand('bloodoverhaul_scheme','rainbow')
        clock=5 first=#added+1 hit() used,kinds={},0
        for i=first,#added do used[added[i].material:GetName()]=true end
        for _ in pairs(used) do kinds=kinds+1 end
        assert(kinds==2,'rainbow: '..kinds)
        local one=added[first].material
        assert(added[first+1].material==one and added[first+4].material['$color'].x==one['$color'].x)
        first=#added+1 hit()
        local two=added[first].material
        assert(one~=two and (one['$color'].x~=two['$color'].x or one['$color'].y~=two['$color'].y))
        RunConsoleCommand('bloodoverhaul_scheme','blue')
        assert(one['$color'].z==232/255 and two['$color'].z==232/255,'a change of the colours reaches the drops in the air')
    elseif scenario=='renderer' then
        local function differs(a,b)
            local n,first=0
            for name,value in pairs(a) do if b[name]~=value then n=n+1 first=first or name..': '..value..' became '..tostring(b[name]) end end
            return n,first
        end
        local wall,flesh,drop='decals/blood1_subrect','decals/alienflesh/shot1_subrect','nlfluid_red_1_drop'
        local natural,file='decals/bloodoverhaul/tex/bo_blood1 1.0000 1.0000 1.0000','decals/alienflesh/shot1'
        BO.Apply()
        for _,scheme in ipairs({'realistic','blue','rainbow','custom'}) do
            RunConsoleCommand('bloodoverhaul_scheme',scheme)
            clock=clock+1 hit()
            for _,code in ipairs({0,1,2,6}) do for i=1,3 do BO.Pattern(code,i) end end
            local before=calls.look()
            assert((before[wall]==natural)==(scheme=='realistic') and before[flesh]~=file and before[drop],scheme)
            -- Without the values written again the colours are lost: the files hold the natural red, and the game's own
            -- picture for the flesh of aliens (that one also with the default scheme).
            change(false,true)
            local lost=calls.look()
            assert(lost[wall]==natural and lost[flesh]==file and not lost[drop]:find(' '),scheme)
            for _,traced in ipairs({false,true,false,true}) do
                change(traced)
                local n,first=differs(before,calls.look())
                assert(n==0,scheme..' '..tostring(traced)..': '..n..' materials changed, '..tostring(first))
            end
        end
        -- A scheme chosen, and patterns and drops first used, while Source draws.
        change(false)
        RunConsoleCommand('bloodoverhaul_scheme','violet')
        BO.Pattern(0,9) BO.Pattern(1,10) clock=clock+1 hit()
        local before=calls.look()
        change(true)
        assert(differs(before,calls.look())==0 and before[wall]:find('_n 0.5725 0.1725 0.8078',1,true),before[wall])
        -- A stain of a pattern in use needs nothing: it has its colour.
        util.DecalEx(Material('decals/blood1'),'ent','pos','normal','colour',1,1)
        assert(calls.decals[#calls.decals][1]:GetTexture('$basetexture'):GetName():sub(-2)=='_n')
        -- Switched off, the game's own decals are as in their files, in both renderers.
        RunConsoleCommand('bloodoverhaul_enable','0')
        for _,traced in ipairs({false,true}) do
            change(traced)
            local off=calls.look()
            assert(off[wall]==natural and off[flesh]==file..' 1.0000 1.0000 1.0000',off[wall]..', '..off[flesh])
        end
    elseif scenario=='stock_materials' then
        local original=Material('decals/blood1_subrect')
        local oldtex,oldcol=original:GetTexture('$basetexture'):GetName(),original:GetVector('$color')
        local model=Material('decals/flesh/blood1')
        local modeltex,modelcol=model:GetTexture('$basetexture'):GetName(),model:GetVector('$color2')
        local shared_model=Material('decals/bloodoverhaul/red/bo_blood1_model')
        local shared_tex,shared_col=shared_model:GetTexture('$basetexture'):GetName(),shared_model:GetVector('$color2')
        local unsafe=Material('decals/yblood2_subrect') unsafe.shader='Subrect'
        local unsafe_tex=unsafe:GetTexture('$basetexture'):GetName()
        local stain=Material('decals/bloodstain_001')
        local staintex=stain:GetTexture('$basetexture'):GetName()
        BO.Apply()
        assert(original:GetTexture('$basetexture'):GetName()=='decals/bloodoverhaul/tex/bo_blood1')
        for _,s in ipairs(BO.Schemes) do
            RunConsoleCommand('bloodoverhaul_scheme',s.id)
            for _,code in ipairs({0,1,2,6}) do
                for i=1,8 do assert(BO.Pattern(code,i),'all eight originals in every family') end
            end
            assert(unsafe:GetTexture('$basetexture'):GetName()==unsafe_tex,'Subrect must not alter its parent')
            assert(stain:GetTexture('$basetexture'):GetName()==staintex,'original did not recolour stains')
        end
        RunConsoleCommand('bloodoverhaul_scheme','blue')
        assert(original:GetTexture('$basetexture'):GetName()=='decals/bloodoverhaul/tex/bo_blood1_n')
        assert(model:GetTexture('$basetexture'):GetName()=='decals/bloodoverhaul/tex/flesh1_n')
        assert(model:GetVector('$color2').z>model:GetVector('$color2').x)
        calls.watch_material=shared_model:GetName() calls.material_writes=0 calls.texture_trace={}
        RunConsoleCommand('bloodoverhaul_scheme','violet')
        for _,texture in ipairs(calls.texture_trace) do
            assert(texture~='original:'..shared_model:GetName(),
                'enabled palette changes must paint directly, without restoring the baseline in between')
        end
        calls.watch_material=shared_model:GetName() calls.material_writes=0
        RunConsoleCommand('bloodoverhaul_enable','0')
        assert(calls.material_writes==1,'one restore for each underlying engine material, including wrapper aliases')
        calls.watch_material=nil
        assert(original:GetTexture('$basetexture'):GetName()==oldtex and original:GetVector('$color').x==oldcol.x)
        assert(model:GetTexture('$basetexture'):GetName()==modeltex and model:GetVector('$color2').z==modelcol.z)
        assert(shared_model:GetTexture('$basetexture'):GetName()==shared_tex and shared_model:GetVector('$color2').x==shared_col.x,
            'stock subrect and mixer aliases must share one original model-material snapshot')
        BO.Pattern(0,1) BO.Apply()
        assert(original:GetTexture('$basetexture'):GetName()==oldtex,'disabled apply must stay restored')
        RunConsoleCommand('bloodoverhaul_enable','1')
        assert(original:GetTexture('$basetexture'):GetName()=='decals/bloodoverhaul/tex/bo_blood1_n')
        -- A later add-on edit while disabled becomes the next restore baseline.
        RunConsoleCommand('bloodoverhaul_enable','0') original:SetTexture('$basetexture','another_addon')
        RunConsoleCommand('bloodoverhaul_enable','1') RunConsoleCommand('bloodoverhaul_enable','0')
        assert(original:GetTexture('$basetexture'):GetName()=='another_addon')
    elseif scenario=='impacts' then
        assert(registered:Think()==false)
        for _,name in ipairs({'nativeloader_blood_impacts','bloodoverhaul_enable','nativeloader_blood_amount'}) do
            RunConsoleCommand(name,'0') hit()
            assert(calls.effects[#calls.effects][1]=='BloodImpact' and calls.effects[#calls.effects][2]==data and calls.effects[#calls.effects][3]==false)
            RunConsoleCommand(name,'1')
        end
        data.GetColor=function() return 3 end hit() assert(#added==0)
        data.GetColor=function() return 0 end
        calls.fail_emitter=true hit() assert(#added==0) calls.fail_emitter=false
        hit() assert(#added>0)
        local back,forward,mist,escaped,grounded=0,0,0,0,0
        for _,p in ipairs(added) do
            if p.props.SetVelocity[1].x<0 then back=back+1 else forward=forward+1 end
            if p.props.SetDieTime[1]<.25 then mist=mist+1 end
            if p.props.SetCollideCallback then
                -- Independent linear-drag flight check: droplets must leave the body and some
                -- must reach ground 48 units below it before their configured lifetime ends.
                local velocity=p.props.SetVelocity[1]
                local vx,vz,x,z=velocity.x,velocity.z,0,0
                local dt,drag=1/120,p.props.SetAirResistance[1]
                for t=dt,p.props.SetDieTime[1],dt do
                    vx=vx*math.max(0,1-drag*dt)
                    vz=(vz+p.props.SetGravity[1].z*dt)*math.max(0,1-drag*dt)
                    x,z=x+vx*dt,z+vz*dt
                end
                if math.abs(x)>12 then escaped=escaped+1 end
                if z< -48 then grounded=grounded+1 end
            end
        end
        assert(back>0 and forward>back and mist>0)
        assert(escaped>=(#added-mist)/2 and grounded>=(#added-mist)/2,'blood must travel out of the body and land')
        local n=BO.ImpactPlan(2,100,1)
        assert(BO.ImpactPlan(2,2000,1)<n and BO.ImpactPlan(2,5000,1)==0)
        assert(BO.ImpactPlan(8,100,2)<=42 and BO.ImpactPlan(2,100,0)==0)
        assert(BO.ImpactPlan(12,100,1)>BO.ImpactPlan(8,100,1))
        assert(BO.ImpactPlan(60,100,1)>BO.ImpactPlan(40,100,1),'multiplayer amounts must remain distinct')
        assert(BO.ImpactPlan(0/0,0,1)>0 and BO.ImpactPlan(math.huge,0,1)>0)
        local pale=BO.Colour(1) local green=BO.Colour(2) assert(pale.g~=green.g)
        for _,scheme in ipairs(BO.Schemes) do
            RunConsoleCommand('bloodoverhaul_scheme',scheme.id)
            for _,code in ipairs({0,1,2,4,5,6}) do assert(IsColor(BO.Colour(code,2))) assert(BO.Pattern(code,1)) end
        end
        assert(not BO.Colour(3) and not BO.Pattern(3,1))
        local external=emitter_meta.Add({},'decals/blood1',Vector(),99)
        assert(external.mat:GetName():find('nlfluid_',1,true) and external.extra[1]==99 and external.material_changed)
        RunConsoleCommand('bloodoverhaul_droplets','0')
        external=emitter_meta.Add({},'decals/blood1',Vector(),99)
        assert(external.mat=='decals/blood1' and external.extra[1]==99)
        local original=Material('decals/blood1')
        RunConsoleCommand('bloodoverhaul_variety','0')
        util.DecalEx(original,'ent','pos','normal','colour',.7,.9)
        assert(calls.decals[#calls.decals][1]:GetName()=='decals/bloodoverhaul/red/bo_blood1')
        RunConsoleCommand('bloodoverhaul_enable','0')
        util.DecalEx(original,'ent','pos','normal','colour',.7,.9)
        local dec=calls.decals[#calls.decals]
        assert(dec[1]==original and dec[2]=='ent' and dec[3]=='pos' and dec[4]=='normal' and dec[5]=='colour' and dec[6]==.7 and dec[7]==.9)
    elseif scenario=='saturation' then
        for i=1,200 do hit() end
        assert(#added<=512 and #BO.ImpactBudgets.particles.recent<=640)
        assert(BO.ImpactStats.culled>0 and BO.ImpactStats.denied>0)
        local function land(first)
            for j=first,#added do
                local p=added[j] local cb=p.props.SetCollideCallback
                if cb then cb[1](p,Vector(),Vector(0,0,1)) cb[1](p,Vector(),Vector(0,0,1)) end
            end
        end
        land(1) assert(#calls.decals==48,'collision storms are rate limited and one-shot')
        for batch=1,12 do
            clock=batch*2 local first=#added+1
            for j=1,30 do hit() end
            land(first)
            assert(#BO.ImpactBudgets.particles.recent<=640 and #BO.ImpactBudgets.particles.live<=512)
        end
        assert(#calls.decals==384 and BO.ImpactBudgets.stains.total==384)
        RunConsoleCommand('nativeloader_blood_impacts','0') RunConsoleCommand('nativeloader_blood_impacts','1')
        assert(BO.ImpactBudgets.stains.total==384,'toggles cannot evade map cap')
        commands.bloodoverhaul_clear() assert(BO.ImpactBudgets.stains.total==0)
        clock=clock+2 local first=#added+1 hit() land(first) assert(#calls.decals>384)
    elseif scenario=='blood_menu' then
        dofile(source('autorun/client/nativeloader_blood_menu.lua'))
        local builder=BO.BuildMenu
        dofile(source('autorun/client/nativeloader_blood_menu.lua'))
        assert(BO.BuildMenu==builder,'repeat catalog owner must not reinitialize the menu')
        hook.Run('PopulateToolMenu')
        assert(#calls.panels==1 and calls.panels[1][1]=='RTX Remix' and calls.panels[1][2]=='Blood')
        assert(calls.panels[1][3]=='bloodoverhaul_settings')
    else error('unknown scenario '..scenario) end
end
print('PASS '..scenario)
