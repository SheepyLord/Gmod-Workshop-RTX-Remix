local source, scenario, lookupMilliseconds = ...
lookupMilliseconds = tonumber(lookupMilliseconds) or 0
local measuredClock=os.clock
if scenario=="r8_material_bench" or scenario=="r8_material_cost" or scenario=="i18_bench" or scenario=="hud_bench"
    or scenario=="world_bench" then
    local ffi=require("ffi")
    if ffi.os=="Windows" then
        ffi.cdef[[int QueryPerformanceCounter(int64_t*); int QueryPerformanceFrequency(int64_t*);]]
        local kernel=ffi.load("kernel32") local counter,frequency=ffi.new("int64_t[1]"),ffi.new("int64_t[1]")
        assert(kernel.QueryPerformanceFrequency(frequency)~=0)
        local divisor=tonumber(frequency[0])
        measuredClock=function()assert(kernel.QueryPerformanceCounter(counter)~=0)return tonumber(counter[0])/divisor end
    end
end
local function eq(a,b,why) assert(a==b,(why or "")..": "..tostring(a).." ~= "..tostring(b)) end
-- What the guard asks about its callers, by getinfo's option string. A tail call: the levels stay as they are.
local asked={S=0,Sl=0,f=0}
if scenario=="hot_paths" then
    local real=debug.getinfo
    debug.getinfo=function(level,what) asked[what]=(asked[what] or 0)+1 return real(level,what) end
end
local function pack(...) return {n=select("#",...),...} end
local function denied(fn) local ok,err=pcall(fn) assert(ok,tostring(err)) end -- refused calls return safely
CLIENT, SERVER, MENU_DLL = true, false, false
if scenario=="realm_server" then CLIENT,SERVER=false,true end
if scenario=="realm_menu" then CLIENT,MENU_DLL=false,true end
local multiplayer = scenario=="verified_multiplayer" or scenario=="cached_multiplayer" or scenario:find("^r8_mp_")~=nil
    or scenario=="minemod_notice_multiplayer" or scenario=="dxlevel_multiplayer" or scenario=="dlib_hooks_multiplayer"
    or scenario=="ulib_hooks_multiplayer" or scenario=="i18_dlib_late" or scenario=="i18_ulib_late"
    or scenario=="i18_scope_dlib_late" or scenario=="i18_scope_ulib_late"
__NATIVELOADER_RTX_GUARD_EARLY = not multiplayer and scenario~="no_proof" and scenario~="inherited_proof"
    and scenario~="autorun"
-- status.json as the loader writes it. Remote vanilla clients have none; an RTX-off start reports
-- another outcome. The private multiplayer route never needs it.
local statusText='{\n"schema":1,"loader_version":"0.10.1","utc":"2026-10-31T00:00:00.000Z","process_id":1,"startup_elapsed_ms":1.0,\n'
    ..'"deployment":{"outcome":"unchanged"},\n"activation":{"outcome":"active","reason":"runtime gmod-rtx-remix 1.0.0"},\n"session":{}\n}\n'
if multiplayer or scenario=="no_proof" or scenario=="inherited_proof" or scenario=="remote_initializer"
    or scenario=="realm_server" or scenario=="realm_menu" then statusText=nil end
if scenario=="inactive_start" then statusText=statusText:gsub('"outcome":"active"','"outcome":"inactive"') end
local sentFiles=0
function AddCSLuaFile() sentFiles=sentFiles+1 end
local cv, playerMeta, cvMeta = {}, {}, {}
local materialMeta,projectedMeta,dlightMeta,entityMeta = {},{},{},{}
local getBoolCalls=0
function cvMeta:GetName() return self.name end
function cvMeta:GetString() return self.value end
function cvMeta:GetInt() return tonumber(self.value) or 0 end
function cvMeta:GetFloat() return tonumber(self.value) or 0 end
function cvMeta:GetBool() getBoolCalls=getBoolCalls+1 return tonumber(self.value) ~= 0 end
-- The engine calls a setting's change callbacks inside the change, as every setter here does (conVarChanged, below).
local conVarChanged
for _,name in ipairs({"SetInt","SetFloat","SetString","SetBool"}) do
    cvMeta[name]=function(self,value)
        local old=self.value
        self.value=type(value)=="boolean" and (value and "1" or "0") or tostring(value)
        if conVarChanged and old~=self.value then conVarChanged(self.name,old,self.value) end
        return "set",value
    end
end
local function convar(name,value) local obj=setmetatable({name=name,value=value},{__index=cvMeta}) cv[name]=obj return obj end
local createCount=0
function CreateClientConVar(name,value)
    createCount=createCount+1
    return cv[name] or convar(name,scenario=="off" and "0" or value)
end
function GetConVar(name) return cv[name] end
convar("mat_motion_blur_enabled","0")
convar("mat_dxlevel","90")
convar("mat_hdr_level","2")
convar("mat_queue_mode","0")
convar("ordinary","0")
convar("r_flashlightdepthres","1024") convar("mat_antialias","0") convar("mat_aaquality","0") convar("mat_disable_d3d9ex","1")
convar("r_forcehwlight","0") convar("r_novis","1")
local ptUpdates,ptShadows,entityChanges,surfaceDraws,copyCalls,clearCalls=0,0,0,0,0,0
for _,method in ipairs({"SetFOV","SetHorizontalFOV","SetVerticalFOV","SetNearZ","SetFarZ","SetShadowDepthBias","SetShadowSlopeScaleDepthBias","SetBrightness"}) do
    projectedMeta[method]=function(self,value) self[method]=value return "projection",value end
end
function projectedMeta:Update() ptUpdates=ptUpdates+1 return "updated" end
function projectedMeta:Remove() self.valid=false return "removed" end
function projectedMeta:SetEnableShadows(value) ptShadows=ptShadows+1 self.shadows=value end
function ProjectedTexture() return setmetatable({valid=true},{__index=projectedMeta}) end
function entityMeta:SetMaterial(value) entityChanges=entityChanges+1 return "entity",value end
function entityMeta:SetSubMaterial(index,value) entityChanges=entityChanges+1 return "sub",index,value end
local commands={}
function RunConsoleCommand(...) commands[#commands+1]={...} return "run",... end
function playerMeta:ConCommand(...) commands[#commands+1]={...} return "command",... end
game={ConsoleCommand=function(...) commands[#commands+1]={...} return "console",... end}
function FindMetaTable(name) if name=="Player" then return playerMeta elseif name=="ConVar" then return cvMeta elseif name=="Entity" then return entityMeta elseif name=="IMaterial" then return materialMeta elseif name=="ProjectedTexture" then return projectedMeta elseif name=="dlight_t" then return dlightMeta end end
local statusReads=0
local vmtFiles = {}
local gameReads,archiveProbes=0,0
file={Read=function(name,realm)
    if name=="native-loader/status.json" then eq(realm,"DATA") statusReads=statusReads+1 return statusText end
    if realm=="GAME" then
        gameReads=gameReads+1
        if vmtFiles[name]==nil then
            -- Model a failed search through 761 mounted add-ons with a minimum CPU lookup cost.
            -- This deliberately measures added guard I/O separately from the engine's Material cache.
            archiveProbes=archiveProbes+761
            local untilTime=measuredClock()+lookupMilliseconds/1000
            while measuredClock()<untilTime do end
        end
        return vmtFiles[name]
    end
    eq(name,"cfg/nativeloader_session.cfg") eq(realm,"MOD")
    return 'mat_dxlevel "90"\nmat_queue_mode "0"\nr_novis "1"\n'
end}
function ScrW() return 1920 end
function ScrH() return 1080 end
function IsValid(obj) return type(obj)=="table" and obj.valid==true end
local messages,errorReports={},{}
function MsgN(text) messages[#messages+1]=text end
function ErrorNoHaltWithStack(text) errorReports[#errorReports+1]=text end
local now,frameCount=0,1
function SysTime() return now end
function FrameNumber() return frameCount end
if scenario=="prerender_boundary" then FrameNumber=nil end
IMAGE_FORMAT_DEFAULT=-1
IMAGE_FORMAT_BGRA8888=12
IMAGE_FORMAT_RGBA8888=0
IMAGE_FORMAT_R32F=nil -- the live importer build does not export this supported native format
IMAGE_FORMAT_COUNT=999
RT_SIZE_NO_CHANGE,RT_SIZE_FULL_FRAME_BUFFER,RT_SIZE_LITERAL,RT_SIZE_HDR=0,4,8,3
MATERIAL_RT_DEPTH_SEPARATE,MATERIAL_RT_DEPTH_SHARED,MATERIAL_RT_DEPTH_NONE,MATERIAL_RT_DEPTH_ONLY=1,0,2,3
local targets,rtCalls={},{}
local allocatorFails=false
local fallbackRTCalls=0
local function texture(name,w,h)
    return {name=name,w=w,h=h,Width=function(t)return t.w end,Height=function(t)return t.h end,GetName=function(t)return t.name end}
end
function GetRenderTarget(name,w,h)
    rtCalls[#rtCalls+1]={name,w,h}
    local key=name:lower():gsub("%.[^./]*$","")
    targets[key]=targets[key] or texture(key,w,h)
    return targets[key],"rt-return"
end
function GetRenderTargetEx(name,w,h,size,depth,flags,rtflags,format)
    if allocatorFails then error("allocator failed") end
    if name=="_nativeloader_inert_rt_v1" then fallbackRTCalls=fallbackRTCalls+1
    else rtCalls[#rtCalls+1]={name,w,h,size,depth,flags,rtflags,format} end
    if size==4 then w,h=ScrW(),ScrH() end
    targets[name]=targets[name] or texture(name,w,h)
    return targets[name],"ex-return"
end
local created,mats,shaderQueries,stringQueries={},{},0,0
local nativeMaterials,materialRequests={},{}
local mutationCalls=0
for _,method in ipairs({"SetShader","SetShaderAndParams","SetTexture","SetString","SetInt","SetFloat","SetVector","SetMatrix","SetUndefined","Recompute","SetDynamicImage"}) do
    materialMeta[method]=function(self,key,value) mutationCalls=mutationCalls+1 self[key or "recomputed"]=value or true end
end
local function material(shader,data,name)
    return setmetatable({shader=shader,data=data or {},name=name,GetName=function(self)return self.name end,
        GetShader=function(self)shaderQueries=shaderQueries+1 return self.shader end,
        GetString=function(self,key)stringQueries=stringQueries+1 return self.data[key] end,
        GetTexture=function(self,key)return self.data[key] end,
        IsError=function()return false end}, {__index=materialMeta})
end
function materialMeta:SetShader(shader) mutationCalls=mutationCalls+1 self.shader=shader end
function materialMeta:SetShaderAndParams(shader,data) mutationCalls=mutationCalls+1 self.shader=shader self.data=data or {} end
function materialMeta:SetString(key,value) mutationCalls=mutationCalls+1 self.data[key]=value end
function materialMeta:SetTexture(key,value) mutationCalls=mutationCalls+1 self.data[key]=value end
function CreateMaterial(name,shader,data)
    if name~="_nativeloader_inert_material_v1" then created[#created+1]={name,shader,data} end
    nativeMaterials[name]=nativeMaterials[name] or material(shader,data,name)
    return nativeMaterials[name]
end
function Material(name,...)
    mats[#mats+1]=name materialRequests[#materialRequests+1]={name,...}
    nativeMaterials[name]=nativeMaterials[name] or material(name=="bad_shader" and "screenspace_general" or "UnlitGeneric",nil,name)
    return nativeMaterials[name]
end
local depthCalls,quadCalls,setMaterialCalls,rtExCalls,targetQueries=0,0,0,0,0
local currentRT, rtStack=nil,{}
local cameraDepth,clipDepth,modelDepth=0,0,0
local cameraModes={}
local depthRange={0,0.1}
render={}
function render.PushRenderTarget(tex) rtStack[#rtStack+1]={value=currentRT} currentRT=tex return "push" end
function render.PopRenderTarget() assert(#rtStack>0,"native RT underflow") currentRT=table.remove(rtStack).value end
function render.GetRenderTarget() targetQueries=targetQueries+1 return currentRT end
function render.SetRenderTarget(tex) currentRT=tex return "target" end
function render.SetRenderTargetEx(index,tex) rtExCalls=rtExCalls+1 if index==0 then currentRT=tex end return "mrt",index,tex end
function render.GetResolvedFullFrameDepth() depthCalls=depthCalls+1 return texture("_rt_resolvedfullframedepth",1920,1080) end
function render.GetScreenEffectTexture() return texture("_rt_FullFrameFB",1920,1080) end
function render.CopyRenderTargetToTexture(...) copyCalls=copyCalls+1 return "copy",... end
function render.CopyTexture(...) copyCalls=copyCalls+1 return "copy-texture",... end
function render.Clear() clearCalls=clearCalls+1 end
local captureCalls,readCalls,screenValue=0,0,10
function render.CapturePixels(...) captureCalls=captureCalls+1 return "captured",... end
function render.ReadPixel(x,y) readCalls=readCalls+1 return screenValue,math.floor(x)%256,math.floor(y)%256,255,"native" end
function render.RedownloadAllLightmaps() depthCalls=depthCalls+1 return "reload" end
local function nativeMaterialArgument(mat)
    assert(type(mat)=="table" and type(mat.GetShader)=="function","native binding needs an IMaterial")
    return mat
end
function render.SetMaterial(mat) nativeMaterialArgument(mat) setMaterialCalls=setMaterialCalls+1 return mat end
function render.SetColorMaterial(...)return 'white',... end
render.SetColorMaterialIgnoreZ=render.SetColorMaterial
function render.MaterialOverride(mat) if mat~=nil then nativeMaterialArgument(mat) end return mat end
function render.DrawScreenQuad() quadCalls=quadCalls+1 return "quad" end
render.DrawQuad=render.DrawScreenQuad
render.DrawSprite=render.DrawScreenQuad
render.BrushMaterialOverride=render.MaterialOverride
render.WorldMaterialOverride=render.MaterialOverride
local resets,slotCalls=0,0
if scenario=="world_bench" or scenario=="hot_paths" then
    render.MaterialOverride=function(mat) if mat==nil then resets=resets+1 end return mat end
    render.MaterialOverrideByIndex=function(index,mat)
        slotCalls=slotCalls+1
        return index,nil,mat,nil
    end
    -- Prevent LuaJIT from folding a loop of mock engine calls into one arithmetic expression.
    for _,fn in ipairs({cvMeta.GetBool,render.MaterialOverride,render.MaterialOverrideByIndex,
                       materialMeta.SetFloat,materialMeta.SetVector}) do jit.off(fn) end
end
surface={SetMaterial=nativeMaterialArgument,DrawTexturedRect=function()surfaceDraws=surfaceDraws+1 end,SetTexture=function()end}
surface.DrawTexturedRectUV=surface.DrawTexturedRect
local fontCalls={}
function surface.CreateFont(name,data,...) fontCalls[#fontCalls+1]={name,data,...} return "font",name end
function render.DepthRange(a,b) depthRange={a,b} end
function render.PushCustomClipPlane() clipDepth=clipDepth+1 end
function render.PopCustomClipPlane() assert(clipDepth>0) clipDepth=clipDepth-1 end
local viewCalls,viewCallback=0,nil
function render.RenderView(...) viewCalls=viewCalls+1 if viewCallback then return viewCallback(...) end return "view",... end
cam={}
function cam.Start(view)
    cameraDepth=cameraDepth+1
    cameraModes[cameraDepth]=type(view)=="table" and type(view.type)=="string" and view.type:sub(1,1)=="2" and "2D" or "3D"
    return "camera"
end
function cam.End3D()
    assert(cameraDepth>0 and cameraModes[cameraDepth]=="3D","native 3D camera underflow/mode mismatch")
    cameraModes[cameraDepth]=nil cameraDepth=cameraDepth-1
end
cam.End=cam.End3D
function cam.Start2D() return cam.Start({type="2D"}) end
function cam.End2D()
    assert(cameraDepth>0 and cameraModes[cameraDepth]=="2D","native 2D camera underflow/mode mismatch")
    cameraModes[cameraDepth]=nil cameraDepth=cameraDepth-1
end
function cam.Start3D() return cam.Start({type="3D"}) end
local matrixCalls=0
function cam.PushModelMatrix()
    modelDepth=modelDepth+1
    matrixCalls=matrixCalls+1
end
function cam.PopModelMatrix()
    assert(modelDepth>0) modelDepth=modelDepth-1
    matrixCalls=matrixCalls+1
end
if scenario=="world_bench" then
    jit.off(cam.PushModelMatrix)
    jit.off(cam.PopModelMatrix)
elseif scenario=="hot_paths" then
    local push,pop=cam.PushModelMatrix,cam.PopModelMatrix
    function cam.PushModelMatrix(fail,...)
        if fail then error(fail,0) end
        push()
        return ...
    end
    function cam.PopModelMatrix(fail,...)
        if fail then error(fail,0) end
        pop()
        return ...
    end
end
function cam.Start3D2D() cameraDepth=cameraDepth+1 cameraModes[cameraDepth]="3D2D" cam.PushModelMatrix() end
function cam.End3D2D()
    assert(cameraDepth>0 and cameraModes[cameraDepth]=="3D2D","native 3D2D counter underflow")
    cam.PopModelMatrix() cameraModes[cameraDepth]=nil cameraDepth=cameraDepth-1
end
function cam.StartOrthoView() cameraDepth=cameraDepth+1 cameraModes[cameraDepth]="ortho" end
function cam.EndOrthoView()
    assert(cameraDepth>0 and cameraModes[cameraDepth]=="ortho","native ortho counter underflow")
    cameraModes[cameraDepth]=nil cameraDepth=cameraDepth-1
end
local meshEnds=0
mesh={Begin=function()end,End=function()meshEnds=meshEnds+1 end}
local hooks={}
hook={GetTable=function()return hooks end}
function hook.Add(event,id,fn) hooks[event]=hooks[event] or {} hooks[event][id]=fn end
function hook.Remove(event,id) if hooks[event] then hooks[event][id]=nil end end
function hook.Call(event,gm,...)
    for id,fn in pairs(hooks[event] or {}) do
        local r
        if type(id)=="string" then r=pack(fn(...))
        elseif IsValid(id) then r=pack(fn(id,...))
        else hooks[event][id]=nil end
        if r and r[1]~=nil then return unpack(r,1,6) end
    end
    if gm and gm[event] then return gm[event](gm,...) end
end
function hook.Run(event,...) return hook.Call(event,nil,...) end
local timers,changes={},{}
timer={Create=function(id,delay,count,fn)timers[id]=fn end,Simple=function(delay,fn)timers.simple=fn end}
cvars={AddChangeCallback=function(name,fn,id)changes[name]={fn=fn,id=id}end}
function conVarChanged(name,old,new) if changes[name] then changes[name].fn(name,old,new) end end
local postCalls=0
function DrawBloom(...) postCalls=postCalls+1 return "bloom",... end
halo={Render=function(...)postCalls=postCalls+1 return "halo",... end}
local previewCalls, previewExpected, previewSlots, previewOverride, deferredPreview = 0, false, {}, nil, nil
if scenario=="preview_materials" or scenario=="preview_late" then
    for _,name in ipairs({"preview_a","preview_b","user_choice"}) do
        local tex=texture(name.."_texture",128,128) tex.IsError=function()return false end
        local mat=material("VertexLitGeneric_DX6",{["$basetexture"]=tex})
        mat.GetName=function()return name end
        mat.GetInt=function(_,key)return key=="$flags" and 2097152 or 0 end
        nativeMaterials[name]=mat
    end
    render.SuppressEngineLighting=function()end
    render.MaterialOverrideByIndex=function(index,mat)if index==nil then previewSlots={} else previewSlots[index]=mat end end
    render.MaterialOverride=function(mat)previewOverride=mat return mat end
    render.Model=function(data,entity,extra)
        previewCalls=previewCalls+1
        if previewExpected then
            assert(previewOverride and previewOverride:GetShader()=="UnlitGeneric")
        else eq(entity.subs[0],"")eq(entity.subs[1],"user_choice") end
        if data.fail then error("preview failure") end
        render.SuppressEngineLighting(false) -- the stock render.Model helper resets this after a draw
        return nil,"model",extra
    end
    local originalMaterialLookup=Material
    Material=function(name,...)
        local original=originalMaterialLookup(name,...)
        return setmetatable({}, {__index=original}) -- native lookups can expose fresh Lua userdata wrappers
    end
    if scenario=="preview_late" then deferredPreview=render.Model render.Model=nil render.SuppressEngineLighting=nil end
end
local beforeCall,beforeAdd,beforeRT,beforeMaterial=hook.Call,hook.Add,GetRenderTargetEx,CreateMaterial
local beforeLoad=Material
local beforeTimer,beforeCvars=timer.Create,cvars.AddChangeCallback
local privateHook,privateEnvironment,temporaryAPI
-- The verified bootstrap's private environment: the marker is raw-set there and nowhere else.
privateHook=setmetatable({Add=function(...)return hook.Add(...)end},{__index=hook})
privateEnvironment=setmetatable({hook=privateHook},{__index=_G,__newindex=_G})
rawset(privateEnvironment,"NATIVELOADER_VERIFIED_MULTIPLAYER",true)
local function ownedFunction(fn) return setfenv(fn,privateEnvironment) end
local cachedOwnedCalls,cachedGoodCalls=0,0
local cachedOwned,cachedCommunity,cachedInit,cachedObject,cachedObjectFn
if scenario=="cached_multiplayer" then
    cachedOwned=ownedFunction(function()
        cachedOwnedCalls=cachedOwnedCalls+1
        render.PushRenderTarget(texture("existing-late-hook",32,32))
        error("existing owned render callback failure")
    end)
    cachedCommunity=function()return "server-delivered"end
    cachedInit=ownedFunction(function()return "loading identity"end)
    cachedObject={valid=true}
    cachedObjectFn=ownedFunction(function(self,value)eq(self,cachedObject)eq(value,7)return false,2,nil,4,5,6,7 end)
    hook.Add("HUDPaint","already-registered",cachedOwned)
    hook.Add("PostDrawHUD","server-hud",cachedCommunity)
    hook.Add("PostRender",cachedObject,cachedObjectFn)
    for _,event in ipairs({"Initialize","InitPostEntity","OnReloaded"}) do hook.Add(event,"loading",cachedInit) end
end
-- DLib (Workshop 1153306104, gitlab.com/DBotThePony/DLib, MIT) brings its own hook library and takes the global one
-- over when its autorun runs, after the early guard. A stand-in written for the test, doing what DLib's
-- lua/dlib/modules/hook.lua does: hooks kept by event, priority and name, each a record whose callback it calls; every
-- change rebuilds the event's list in priority order without the disabled ones (Reconstruct, looked up at each use); the
-- hooks registered before move over; GetTable, Add, Remove, Run and Call leave the global table, which reads DLib's in
-- their place; its Call passes the call on to Call2, looked up at each call; hook.GetTable() gives the plain table.
local function dlibTakeover(global)
    local H,registry,plain,lists,disabled={},{},{},{},{}
    DLib={hook=H}
    local function passthrough(event,gm,...)
        if gm~=nil and gm[event]~=nil then return gm[event](gm,...) end
    end
    function H.GetTable() return plain end
    function H.GetDLibTable() return registry end
    H.GetULibTable=H.GetDLibTable
    function H.Reconstruct(event)
        if event==nil then for name in pairs(registry) do H.Reconstruct(name) end return end
        if disabled[event] then lists[event]=function() end return end
        local byPriority=registry[event]
        if not byPriority then lists[event]=passthrough return end
        local priorities={}
        for priority in pairs(byPriority) do priorities[#priorities+1]=priority end
        table.sort(priorities)
        local callables={}
        for _,priority in ipairs(priorities) do
            local names={}
            for id in pairs(byPriority[priority]) do names[#names+1]=id end
            table.sort(names,function(a,b) return tostring(a)<tostring(b) end)
            for _,id in ipairs(names) do
                local data=byPriority[priority][id]
                if not data.disabled then
                    local fn=data.callback
                    if type(id)=="string" then callables[#callables+1]=fn
                    elseif IsValid(id) then callables[#callables+1]=function(...) return fn(id,...) end end
                end
            end
        end
        lists[event]=function(name,gm,...)
            for i=1,#callables do
                local a,b,c,d,e,f=callables[i](...)
                if a~=nil then return a,b,c,d,e,f end
            end
            return passthrough(name,gm,...)
        end
    end
    function H.Add(event,id,fn,priority)
        registry[event]=registry[event] or {}
        for _,names in pairs(registry[event]) do
            if names[id] then priority=priority or names[id].priority names[id]=nil end
        end
        priority=priority or 0
        registry[event][priority]=registry[event][priority] or {}
        registry[event][priority][id]={event=event,priority=priority,callback=fn,fn=fn,id=id}
        plain[event]=plain[event] or {}
        plain[event][id]=fn
        H.Reconstruct(event)
    end
    function H.Remove(event,id)
        if not registry[event] then return end
        if plain[event] then plain[event][id]=nil end
        for _,names in pairs(registry[event]) do
            if names[id] then names[id]=nil H.Reconstruct(event) return end
        end
    end
    function H.DisableHook(event,id)
        for _,names in pairs(registry[event] or {}) do
            if names[id] then names[id].disabled=true H.Reconstruct(event) return true end
        end
        return false
    end
    function H.Call2(event,gm,...) return (lists[event] or passthrough)(event,gm,...) end
    function H.Run2(event,...) return H.Call2(event,nil,...) end
    H.Call=function(...) return H.Call2(...) end
    H.Run=function(...) return H.Run2(...) end
    for event,names in pairs(global.GetTable()) do
        for id,fn in pairs(names) do H.Add(event,id,fn,0) end
    end
    for _,key in ipairs({"GetTable","Add","Remove","Run","Call"}) do rawset(global,key,nil) end
    DLib.ghook=global
    setmetatable(global,{__index=H,__newindex=function(_,key,value) if H[key]~=value then rawset(H,key,value) end end})
    return H
end
-- ULib (ULX's library, Workshop 557962238, github.com/TeamUlysses/ulib) brings its own hook library as well, from its
-- client autorun (ulib_init.lua includes ulib/cl_init.lua, which includes lua/ulib/shared/hook.lua), after the early
-- guard. A stand-in written for the test, doing what ULib's hook library does: it reads hook.GetTable() first, then runs
-- with the hook table itself as its environment (module("hook")), so its GetTable, GetULibTable, Add, Remove, Run and
-- Call take the place of the fields there; the old hooks are added again at the default priority. It keeps the hooks as
-- registry[event][priority][name] = {fn = ..., isstring = ...}, the priority lists -2..2 made with an event's first
-- hook, and the add-on's own function in a plain table that GetTable gives. Add drops a call whose function, event or
-- priority is not one, rounds the priority down into -2..2 and first removes the name at every priority. Call runs the
-- priorities in order and each record's fn as it comes to it, takes a value only from -1..1 (-2 and 2 are monitors),
-- drops the hook of an object that is no longer valid from both tables, then calls the gamemode's method. Add and Run
-- find Remove and Call in the hook table when they run.
local function ulibTakeover(global)
    if rawget(global,"GetULibTable") then return end
    local old=global.GetTable()
    local chunk=assert(loadstring([[
        local registry, plain, valid, floor, kind, iterate = {}, {}, ...
        function GetTable() return plain end
        function GetULibTable() return registry end
        function Add(event, id, fn, priority)
            priority = priority or 0
            if kind(fn) ~= "function" or kind(event) ~= "string" or kind(priority) ~= "number" then return end
            priority = floor(priority)
            if priority < -2 then priority = -2 elseif priority > 2 then priority = 2 end
            Remove(event, id)
            if registry[event] == nil then
                registry[event] = {[-2] = {}, [-1] = {}, [0] = {}, [1] = {}, [2] = {}}
                plain[event] = {}
            end
            registry[event][priority][id] = {fn = fn, isstring = kind(id) == "string"}
            plain[event][id] = fn
        end
        function Remove(event, id)
            if kind(event) ~= "string" or registry[event] == nil then return end
            for priority = -2, 2 do registry[event][priority][id] = nil end
            plain[event][id] = nil
        end
        function Run(event, ...) return Call(event, nil, ...) end
        function Call(event, gm, ...)
            local levels = registry[event]
            if levels ~= nil then
                for priority = -2, 2 do
                    for id, record in iterate(levels[priority]) do
                        local a, b, c, d, e, f
                        if record.isstring then a, b, c, d, e, f = record.fn(...)
                        elseif valid(id) then a, b, c, d, e, f = record.fn(id, ...)
                        else levels[priority][id] = nil plain[event][id] = nil end
                        if a ~= nil and priority > -2 and priority < 2 then return a, b, c, d, e, f end
                    end
                end
            end
            if not gm then return end
            local method = gm[event]
            if method == nil then return end
            return method(gm, ...)
        end
    ]],"@lua/ulib/shared/hook.lua"))
    setfenv(chunk,global)
    chunk(IsValid,math.floor,type,pairs)
    for event,names in pairs(old) do
        for id,fn in pairs(names) do global.Add(event,id,fn) end
    end
end
-- R23 (ADR 0130): the engine guard module, recorded. The early view loads it; the late private
-- multiplayer route must not.
local engineGuardCalls={}
do
    local realRequire=require
    require=function(name)
        if name~="nlengineguard" then return realRequire(name) end
        engineGuardCalls[#engineGuardCalls+1]="require"
        if scenario~="engine_guard" then error("module not found") end
        nlengineguard={SetMessage=function(title,body) engineGuardCalls[#engineGuardCalls+1]="message "..title.."|"..body end,
            StartupDone=function(seconds)
                engineGuardCalls[#engineGuardCalls+1]=seconds and ("deadline "..seconds) or "done"
                return seconds==nil
            end}
    end
    if scenario=="engine_guard" then
        -- The companion's words helper, as the early view includes it in a local game.
        include=function(path)
            if path=="nativeloader/prelude/dxlevel.lua" then return end
            eq(path,"nativeloader/engine_guard_words.lua") return function() return "Titel","Text %s" end
        end
        file.Delete=function(name) engineGuardCalls[#engineGuardCalls+1]="delete "..name end
    end
end
-- ADR 0246: where the RTX client module did not run the DirectX level prelude, the guard includes it, through
-- the engine's include in a local game and through the bootstrap's scoped include on a remote server.
local included={}
local function recordInclude(path) included[#included+1]=path end
if scenario=="dxlevel_fallback" or scenario=="dxlevel_present" then include=recordInclude end
if scenario=="dxlevel_present" then NativeLoaderDXLevel={version=1,installation="prelude"} end
if scenario=="dxlevel_multiplayer" then rawset(privateEnvironment,"include",recordInclude) end
-- A remote server's DLib takes the hook library over before the late route installs the guard, and the server's add-ons
-- register through it: MineMod (its stand-in), and an owned callback of the bootstrap's.
local dlibMultiplayer
if scenario=="dlib_hooks_multiplayer" then
    dlibMultiplayer={library=dlibTakeover(hook),ownedCalls=0}
    dlibMultiplayer.call2=dlibMultiplayer.library.Call2
    MINEMOD_HUD_CALLS=0
    MC={TexturePackPending=true,ResourcePacks={jobs={{state="failed",error="resource_sampling_unsupported:[[0,0,0]]"}},
        lastId=1}}
    assert(loadstring([[
        local R = MC.ResourcePacks
        hook.Add("HUDPaint", "mc_resource_pack_loading", function()
            MINEMOD_HUD_CALLS = MINEMOD_HUD_CALLS + 1
            draw.SimpleText("Default texture pack is not ready: " .. tostring(R.jobs[R.lastId].error))
        end)
    ]],"@lua/mc/cl_resource_packs.lua"))()
    hook.Add("PostRender","owned-early",ownedFunction(function()
        dlibMultiplayer.ownedCalls=dlibMultiplayer.ownedCalls+1 error("owned render failure")
    end))
end
-- A remote server's ULib likewise: its client autorun ran before the late route, and the server's add-ons registered
-- through it, MineMod (its stand-in), an effect and an owned callback of the bootstrap's among them.
local ulibMultiplayer
if scenario=="ulib_hooks_multiplayer" then
    ulibTakeover(hook)
    ulibMultiplayer={call=rawget(hook,"Call"),add=rawget(hook,"Add"),registry=hook.GetULibTable(),plain=hook.GetTable(),
        ownedCalls=0,effectCalls=0}
    MINEMOD_HUD_CALLS=0
    MC={TexturePackPending=true,ResourcePacks={jobs={{state="failed",error="resource_sampling_unsupported:[[0,0,0]]"}},
        lastId=1}}
    assert(loadstring([[
        local R = MC.ResourcePacks
        hook.Add("HUDPaint", "mc_resource_pack_loading", function()
            MINEMOD_HUD_CALLS = MINEMOD_HUD_CALLS + 1
            draw.SimpleText("Default texture pack is not ready: " .. tostring(R.jobs[R.lastId].error))
        end)
    ]],"@lua/mc/cl_resource_packs.lua"))()
    assert(loadstring('hook.Add("RenderScreenspaceEffects","ssr",function() ULIB_MP_EFFECT() end, 1)',
        "@lua/postprocess/pp_ssr.lua"))()
    ULIB_MP_EFFECT=function() ulibMultiplayer.effectCalls=ulibMultiplayer.effectCalls+1 end
    hook.Add("PostRender","owned-early",ownedFunction(function()
        ulibMultiplayer.ownedCalls=ulibMultiplayer.ownedCalls+1 error("owned render failure")
    end),-1)
end
local drawCases
if scenario:find("^i18_") then
    drawCases = dofile("tools/tests/render_guard_draws.lua")({
        eq=eq, cv=cv, entity=entityMeta, messages=messages, clock=measuredClock,
        dlib=dlibTakeover, ulib=ulibTakeover, owned=ownedFunction, tick=function() frameCount=frameCount+1 end,
        reads=function() return getBoolCalls,shaderQueries,stringQueries,gameReads end,
    }, scenario)
end
if multiplayer or scenario=="inherited_proof" then
    if multiplayer then
        temporaryAPI=setmetatable({},{__index=function()error("temporary client API must not be consulted")end})
        __NATIVELOADER_CLIENT_API=temporaryAPI
    else
        -- A global marker cannot authorize installation, nor can an inherited one.
        NATIVELOADER_VERIFIED_MULTIPLAYER=true
        dofile(source)
        rawset(privateEnvironment,"NATIVELOADER_VERIFIED_MULTIPLAYER",nil)
    end
    local chunk=assert(loadfile(source))
    setfenv(chunk,privateEnvironment)
    chunk()
else
    dofile(source)
end
local guard=NativeLoaderRenderGuard
if scenario=="no_proof" or scenario=="inherited_proof" or scenario=="realm_server" or scenario=="realm_menu"
    or scenario=="remote_initializer" or scenario=="inactive_start" then
    eq(guard,nil) eq(createCount,0) eq(hook.Call,beforeCall) eq(GetRenderTargetEx,beforeRT) eq(CreateMaterial,beforeMaterial)
    eq(cv.mat_motion_blur_enabled:GetString(),"0")
    DrawBloom() halo.Render() eq(postCalls,2)
    RunConsoleCommand("mat_dxlevel","95") eq(#commands,1)
    eq(#messages,0)
    eq(sentFiles,0,"the guard is never sent to clients by AddCSLuaFile")
    print("PASS "..scenario)
    return
end
eq(guard.version,2)

if multiplayer then eq(#engineGuardCalls,0,"the late multiplayer route never loads the engine guard") end
if scenario=="dxlevel_fallback" or scenario=="dxlevel_multiplayer" then
    eq(guard.installation,scenario=="dxlevel_fallback" and "early" or "verified multiplayer bootstrap")
    eq(#included,1) eq(included[1],"nativeloader/prelude/dxlevel.lua")
    print("PASS "..scenario)
    return
end
if scenario=="dxlevel_present" then
    eq(guard.installation,"early") eq(#included,0,"the client module's prelude already installed it")
    print("PASS "..scenario)
    return
end
if scenario=="engine_guard" then
    eq(guard.installation,"early")
    eq(engineGuardCalls[1],"require") eq(engineGuardCalls[2],"message Titel|Text %s")
    eq(nlengineguard.SetMessage,nil,"the first call wins and the function leaves the table")
    local loaded=hook.GetTable().PostGamemodeLoaded and hook.GetTable().PostGamemodeLoaded.nativeloader_engine_guard
    assert(loaded,"the gamemode's load bounds the watch") loaded()
    eq(engineGuardCalls[3],"deadline 150")
    local done=hook.GetTable().Initialize and hook.GetTable().Initialize.nativeloader_engine_guard
    assert(done,"the watch ends at Initialize")
    done()
    eq(engineGuardCalls[4],"done") eq(engineGuardCalls[5],"delete native-loader/startup-stall.json")
    print("PASS "..scenario)
    return
end
if drawCases then
    drawCases(guard)
elseif scenario=="verified_multiplayer" then
    eq(__NATIVELOADER_RTX_GUARD_EARLY,false)
    eq(guard.installation,"verified multiplayer bootstrap")
    eq(statusReads,0,"the private route does not consult status.json")
    eq(rawget(_G,"NATIVELOADER_VERIFIED_MULTIPLAYER"),nil,"proof remains private to the verified chunk")
    eq(__NATIVELOADER_CLIENT_API,temporaryAPI,"temporary API is neither used nor changed")
    eq(hook.Call,beforeCall,"the remote server's dispatcher stays unchanged")
    eq(rawget(privateHook,"Call"),nil,"no private proxy-only dispatcher replacement")
    local calls=0
    local fn=ownedFunction(function()calls=calls+1 error("verified MP callback failure")end)
    privateHook.Add("PostRender","mp-failure",fn)
    local registry=hook.GetTable()
    assert(registry.PostRender["mp-failure"]~=fn,"owned late render registration is wrapped")
    for _=1,4 do hook.Call("PostRender") end
    eq(calls,3,"quarantined after three consecutive failures")
    eq(guard.late_render_wrappers,true)
    eq(#errorReports,1,"the original error is reported once per interval")
    assert(errorReports[1]:find("verified MP callback failure",1,true))
    -- Server-delivered callbacks, timers and cvar callbacks keep their identity and engine behaviour.
    local server=function()error("server callback error")end
    hook.Add("PostRender","server",server)
    eq(registry.PostRender.server,server,"community registration unchanged")
    assert(not pcall(hook.Call,"PostRender"),"a server error still propagates as in vanilla GMod")
    hook.Remove("PostRender","server")
    local serverTimer=function()error("server timer")end
    timer.Create("server-timer",1,0,serverTimer) eq(timers["server-timer"],serverTimer)
    local ownedTimer=ownedFunction(function()error("owned timer")end)
    timer.Create("owned-timer",1,0,ownedTimer) assert(timers["owned-timer"]~=ownedTimer,"owned timer protected")
    for _=1,3 do timers["owned-timer"]() end
    local installed=hook.Add
    local again=assert(loadfile(source)) setfenv(again,privateEnvironment) again()
    eq(hook.Add,installed) eq(createCount,2) eq(NativeLoaderRenderGuard,guard)
elseif scenario=="cached_multiplayer" then
    eq(guard.installation,"verified multiplayer bootstrap") eq(guard.late_render_wrappers,true)
    local registry=hook.GetTable()
    assert(registry.HUDPaint["already-registered"]~=cachedOwned,"existing owned render entry wrapped")
    eq(registry.PostDrawHUD["server-hud"],cachedCommunity,"existing server entry keeps its identity")
    for _,event in ipairs({"Initialize","InitPostEntity","OnReloaded"}) do
        eq(registry[event].loading,cachedInit,"loading identity retained for bootstrap replay")
    end
    hook.Add("HUDPaint","healthy",ownedFunction(function()cachedGoodCalls=cachedGoodCalls+1 end))
    for _=1,4 do beforeCall("HUDPaint") end
    eq(cachedOwnedCalls,3) eq(cachedGoodCalls,4) eq(#rtStack,0)
    local laterBadCalls=0
    local laterBad=ownedFunction(function()laterBadCalls=laterBadCalls+1 error("future render callback failure")end)
    hook.Add("HUDPaint","later",laterBad)
    for _=1,4 do beforeCall("HUDPaint") end
    eq(laterBadCalls,3) eq(cachedGoodCalls,8)
    hook.Add("HUDPaint","later",laterBad) -- Same ID/function does not reset quarantine.
    beforeCall("HUDPaint") eq(laterBadCalls,3) eq(cachedGoodCalls,9)
    local replaced=0
    hook.Add("HUDPaint","later",ownedFunction(function()replaced=replaced+1 end))
    beforeCall("HUDPaint") eq(replaced,1) eq(cachedGoodCalls,10)
    local result=pack(beforeCall("PostRender",nil,7))
    eq(result.n,6) eq(result[1],false) eq(result[2],2) eq(result[3],nil) eq(result[6],6)
    local initFn=ownedFunction(function()return "replay"end)
    hook.Add("InitPostEntity","new-owned-init",initFn)
    eq(registry.InitPostEntity["new-owned-init"],initFn,"future owned init identity retained")
    cv.nativeloader_guard.value="0"
    assert(not pcall(beforeCall,"HUDPaint")) eq(cachedOwnedCalls,4,"off bypasses late quarantine")
elseif scenario=="install" then
    eq(guard.installation,"early")
    local call,rt=hook.Call,GetRenderTargetEx
    dofile(source)
    eq(createCount,2) eq(hook.Call,call) eq(GetRenderTargetEx,rt)
    eq(GetConVar("mat_motion_blur_enabled"):GetString(),"1")
    eq(cv.mat_motion_blur_enabled.value,"0")
    DrawBloom() halo.Render() eq(postCalls,0)
    cv.nativeloader_guard.value="0"
    eq(DrawBloom(7),"bloom") eq(halo.Render(),"halo") eq(postCalls,2)
    eq(GetConVar("mat_motion_blur_enabled"):GetInt(),0)
elseif scenario=="autorun" then
    -- A local RTX start whose early view was unavailable installs from the companion autorun.
    eq(guard.installation,"autorun") eq(statusReads,1)
    assert(hook.Call~=beforeCall,"local dispatcher protected as in the early route")
    eq(guard.late_render_wrappers,nil)
    local fn=function()error("local addon error")end
    hook.Add("HUDPaint","local",fn)
    eq(hook.GetTable().HUDPaint["local"],fn,"local registrations keep their identity")
    hook.Call("HUDPaint") eq(#guard.errors,1)
    DrawBloom() eq(postCalls,0)
elseif scenario=="pins" then
    RunConsoleCommand("mat_dxlevel","95") eq(#commands,0)
    cv.mat_dxlevel:SetInt(95) cv.mat_dxlevel:SetFloat(95) cv.mat_dxlevel:SetString("bogus") cv.mat_queue_mode:SetBool(true)
    cv.mat_hdr_level:SetString("1")
    local spoof=assert(loadstring('RunConsoleCommand("mat_dxlevel","95")', "@lua/autorun/nativeloader_imposter.lua"))
    spoof()
    eq(cv.mat_dxlevel.value,"90") eq(cv.mat_queue_mode.value,"0") eq(cv.mat_hdr_level.value,"2")
    cv.mat_queue_mode:SetBool(false) eq(cv.mat_queue_mode.value,"0")
    local player=setmetatable({},{__index=playerMeta})
    player:ConCommand('echo "a;b"; mat_dxlevel 95')
    game.ConsoleCommand("echo ok\nmat_queue_mode 1")
    player:ConCommand('alias later "mat_dxlevel 95; echo x";later')
    RunConsoleCommand("incrementvar","mat_queue_mode","0","3","1")
    RunConsoleCommand("mat_reloadallmaterials") player:ConCommand("mat_setvideomode 1920 1080 1")
    eq(#commands,0)
    player:ConCommand('echo "mat_dxlevel 95; still text"')
    RunConsoleCommand("ordinary","1") player:ConCommand("mat_dxlevel")
    eq(#commands,3)
    RunConsoleCommand("mat_dxlevel","90.0") eq(#commands,4)
    local before=#messages
    RunConsoleCommand("mat_dxlevel","95") RunConsoleCommand("mat_dxlevel","95")
    eq(#messages,before+1,"one note for this new call site")
    -- r_forcehwlight stays 0 for every Lua caller, the fixes' own Lua included (R3-016, R8).
    local issued=#commands
    RunConsoleCommand("r_forcehwlight","1") cv.r_forcehwlight:SetInt(1) cv.r_forcehwlight:SetString("1")
    local mapAddon=assert(loadstring('local cv=GetConVar("r_forcehwlight") pcall(cv.SetString,cv,"1")', "@lua/autorun/br_rtx.lua"))
    mapAddon()
    local fixesLua=assert(loadstring('RunConsoleCommand("r_forcehwlight","1")', "@lua/remixlua/cl/settings.lua"))
    fixesLua()
    eq(cv.r_forcehwlight.value,"0","no Lua turns hardware lighting on") eq(#commands,issued)
    RunConsoleCommand("r_forcehwlight","0") eq(#commands,issued+1,"setting it to 0 stays allowed")
    -- A map remaster may scope r_novis to its map, through pcall too; other add-ons keep the session value.
    local other=assert(loadstring('local cv=GetConVar("r_novis") pcall(cv.SetString,cv,"0")', "@lua/autorun/some_addon.lua"))
    other() eq(cv.r_novis.value,"1","an ordinary add-on keeps the session's r_novis")
    local remaster=assert(loadstring('local cv=GetConVar("r_novis") pcall(cv.SetString,cv,"0")', "@lua/autorun/br_rtx.lua"))
    remaster() eq(cv.r_novis.value,"0","an RTX map remaster scopes r_novis to its map")
    local remasterHw=assert(loadstring('local cv=GetConVar("r_forcehwlight") pcall(cv.SetString,cv,"1")', "@lua/br_rtx/cl_main.lua"))
    remasterHw() eq(cv.r_forcehwlight.value,"0","critical pins hold for remasters too")
elseif scenario=="native_nul" then
    local nul=string.char(0)
    local player=setmetatable({},{__index=playerMeta})
    denied(function()RunConsoleCommand("mat_restart"..nul)end)
    denied(function()RunConsoleCommand("mat_hdr_level"..nul,"0")end)
    denied(function()RunConsoleCommand("alias","later","mat_restart"..nul)end)
    denied(function()player:ConCommand("echo safe"..nul..";mat_restart")end)
    denied(function()game.ConsoleCommand("echo safe"..nul.."\nmat_hdr_level 0")end)
    denied(function()CreateMaterial("name"..nul,"UnlitGeneric",{})end)
    denied(function()CreateMaterial("name","DepthWrite"..nul,{})end)
    denied(function()Material("normal"..nul)end)
    eq(#commands,0,"no malformed native command strings")
    eq(#created,0,"no malformed native material creation")
    eq(#mats,0,"no malformed native material load")
    RunConsoleCommand("ordinary","1")
    CreateMaterial("ordinary","UnlitGeneric",{})
    Material("normal")
    eq(#commands,1) eq(#created,1) eq(#mats,1)
elseif scenario=="model_reload" then
    -- ADR 0338: r_flushlod from client Lua is refused in a game this process hosts (its server's physics shares the
    -- model cache), through every console route, and the add-on is named; on another machine's server it passes.
    local player=setmetatable({},{__index=playerMeta})
    game.SinglePlayer=function() return true end
    local before=#messages
    local dynabase=assert(loadstring('RunConsoleCommand("r_flushlod")', "@lua/wos/dynabase/core/sh_model_operations.lua"))
    dynabase()
    player:ConCommand("r_flushlod") player:ConCommand("echo a; R_FlushLod")
    RunConsoleCommand("alias","later","r_flushlod")
    eq(#commands,0,"no model reload in a single-player game")
    local text=table.concat(messages,"\n",before+1)
    assert(text:find("r_flushlod",1,true) and text:find("lua/wos/dynabase/core/sh_model_operations.lua",1,true),
        "the refusal names the add-on: "..text)
    game.SinglePlayer=function() return false end
    game.GetIPAddress=function() return "loopback" end
    RunConsoleCommand("r_flushlod") eq(#commands,0,"a listen server's host shares the model cache too")
    game.GetIPAddress=function() return "203.0.113.7:27015" end
    RunConsoleCommand("r_flushlod") eq(#commands,1,"on another machine's server the reload stays")
    RunConsoleCommand("ordinary","1") eq(#commands,2)
elseif scenario=="targets" then
    local tex,extra=GetRenderTarget("fresh",256,256) eq(extra,"rt-return")
    local full=GetRenderTargetEx("_GMOD_FrameBlend",-1,-1,4,0,0,0,-1) eq(full.w,1920)
    GetRenderTargetEx("literal",300,250,8,0,0,0,12)
    local shadow=GetRenderTargetEx("mmdhl_shadow_r32",1024,1024,RT_SIZE_NO_CHANGE,MATERIAL_RT_DEPTH_SEPARATE,14,0,27)
    eq(shadow.w,1024) eq(shadow.h,1024) eq(rtCalls[#rtCalls][8],27,"actual importer signature reaches native allocation")
    -- The native API truncates fractional sizes, as stock code computing ScrW() / 3 relies on.
    local third=GetRenderTarget("third",ScrW()/3.5,ScrH()/2.5) eq(rtCalls[#rtCalls][2],ScrW()/3.5,"original arguments forwarded")
    assert(third,"fractional dimensions accepted")
    GetRenderTargetEx("fractional",300.75,250.5,8,0,0,0,12)
    for i=1,30 do GetRenderTarget("importer_copy_"..i,2048,2048) end
    local before=#rtCalls
    for _,name in ipairs({"_rt_shadowdepthtexture_0","_RT_RESOLVEDFULLFRAMEDEPTH.changed","_rt_resolvedfullframedepthsky"}) do
        denied(function()GetRenderTargetEx(name,512,512,8,0,0,0,12)end)
    end
    for _,value in ipairs({0,-2,math.huge,0/0,100000,0.5}) do denied(function()GetRenderTarget("bad",value,256)end) end
    denied(function()GetRenderTargetEx("badformat",128,128,8,0,0,0,9999)end)
    denied(function()GetRenderTargetEx("unknownlarge",128,128,8,0,0,0,2147483647)end)
    denied(function()GetRenderTargetEx("badsize",128,128,nil,0,0,0,12)end)
    denied(function()GetRenderTargetEx("baddepth",128,128,8,9999,0,0,12)end)
    denied(function()GetRenderTargetEx("badflags",128,128,8,0,math.huge,0,12)end)
    denied(function()GetRenderTargetEx("sentinel",128,128,8,0,0,0,IMAGE_FORMAT_COUNT)end)
    IMAGE_FORMAT_BGRA8888=9999
    denied(function()GetRenderTargetEx("changed",128,128,8,0,0,0,IMAGE_FORMAT_BGRA8888)end)
    eq(#rtCalls,before,"rejected before native allocation")
    GetRenderTargetEx("snapshot",128,128,8,0,0,0,12)
    render.PushRenderTarget(nil) render.PopRenderTarget()
    render.PushRenderTarget(tex) cam.Start2D() render.SetMaterial(CreateMaterial("ok","UnlitGeneric",{}))
    eq(render.DrawScreenQuad(),"quad") cam.End2D() render.PopRenderTarget()
    eq(#rtStack,0) eq(cameraDepth,0) eq(quadCalls,1)
    eq(render.SetRenderTargetEx(0,tex),"mrt")
    render.SetRenderTargetEx(0)
    local calls=rtExCalls denied(function()render.SetRenderTargetEx(1,tex)end) eq(rtExCalls,calls)
    -- Clearing MRT slots 1-3 with nil is legal stock behaviour; other slots are not.
    for slot=1,3 do eq(select(2,render.SetRenderTargetEx(slot,nil)),slot) end
    eq(rtExCalls,calls+3)
    for _,slot in ipairs({4,-1,1.5}) do denied(function()render.SetRenderTargetEx(slot,nil)end) end
    eq(rtExCalls,calls+3)
elseif scenario=="hud_composite" then
    -- R27 (ADR 0141): HUD Mk.2 asks for a "depth-only" full-screen target in a colour format, draws its HUD into it
    -- and that target over the screen; refused, its composite showed the white placeholder over everything.
    local before=#rtCalls
    local rt=GetRenderTargetEx("NeneS-hud-hudrt-1920-1080",1920,1080,RT_SIZE_NO_CHANGE,MATERIAL_RT_DEPTH_ONLY,33552,4,IMAGE_FORMAT_RGBA8888)
    eq(#rtCalls,before+1,"allocated natively") eq(rtCalls[#rtCalls][5],MATERIAL_RT_DEPTH_SEPARATE,"a colour target with its own depth buffer")
    eq(rt.name,"NeneS-hud-hudrt-1920-1080","not the inert target") eq(fallbackRTCalls,0)
    local noted=false
    for _,line in ipairs(messages) do noted=noted or line:find("depth-only colour target given its own depth buffer",1,true)~=nil end
    assert(noted,"one note says so")
    local hud=CreateMaterial("NeneS-hud-hudrt","UnlitGeneric",{["$basetexture"]="models/debug/debugwhite"})
    hud:SetTexture("$basetexture",rt) eq(hud.data["$basetexture"],rt,"bound")
    render.PushRenderTarget(rt) eq(currentRT,rt) render.Clear(0,0,0,0,true,true) eq(clearCalls,1) render.PopRenderTarget()
    surface.SetMaterial(hud) surface.DrawTexturedRect(0,0,1920,1080) eq(surfaceDraws,1,"the composite is drawn")
    -- A depth-only request in a format with no colour still gets the inert target; a material Lua created whose base
    -- texture was refused draws nothing, not its placeholder, until a binding goes through.
    local depth=GetRenderTargetEx("realdepth",512,512,RT_SIZE_NO_CHANGE,MATERIAL_RT_DEPTH_ONLY,0,0,9999)
    eq(fallbackRTCalls,1,"the inert target")
    local placeholder=CreateMaterial("composite","UnlitGeneric",{["$basetexture"]="models/debug/debugwhite"})
    denied(function()placeholder:SetTexture("$basetexture",depth)end)
    eq(placeholder.data["$basetexture"],"models/debug/debugwhite","the binding was refused")
    surface.SetMaterial(placeholder) surface.DrawTexturedRectUV(0,0,1920,1080,0,0,1,1) eq(surfaceDraws,1,"not drawn")
    local binds=setMaterialCalls
    render.SetMaterial(placeholder) eq(setMaterialCalls,binds+1,"the transparent material bound instead")
    eq(render.DrawScreenQuad(),nil) eq(quadCalls,0,"no quad")
    placeholder:SetTexture("$basetexture",rt) eq(placeholder.data["$basetexture"],rt)
    surface.SetMaterial(placeholder) surface.DrawTexturedRect(0,0,1920,1080) eq(surfaceDraws,2,"drawn again")
    render.SetMaterial(placeholder) eq(render.DrawScreenQuad(),"quad")
    -- Naming a refused target, by creation or by SetString, is refused the same way.
    local named=CreateMaterial("named","UnlitGeneric",{["$basetexture"]="RealDepth"})
    surface.SetMaterial(named) surface.DrawTexturedRect(0,0,10,10) eq(surfaceDraws,2,"created naming a refused target")
    local later=CreateMaterial("later","UnlitGeneric",{["$basetexture"]="models/debug/debugwhite"})
    denied(function()later:SetString("$basetexture","realdepth")end)
    surface.SetMaterial(later) surface.DrawTexturedRect(0,0,10,10) eq(surfaceDraws,2,"SetString of a refused name")
    -- A shared loaded material keeps its own texture and keeps drawing.
    local shared=Material("shared_stock")
    denied(function()shared:SetTexture("$basetexture",depth)end)
    surface.SetMaterial(shared) surface.DrawTexturedRect(0,0,10,10) eq(surfaceDraws,3,"a loaded material still draws")
    -- A texture bound by ID after a refused material draws (draw.RoundedBox's corners).
    surface.SetMaterial(placeholder) placeholder:SetTexture("$basetexture",depth)
    surface.SetMaterial(placeholder) surface.DrawTexturedRect(0,0,10,10) eq(surfaceDraws,3,"refused again")
    surface.SetTexture(5) surface.DrawTexturedRectUV(0,0,10,10,0,0,1,1) eq(surfaceDraws,4,"SetTexture ends the refusal")
    -- A name refused, then allocated: it is a real target, and binding or naming it draws.
    GetRenderTargetEx("mirror_rt",64,64,RT_SIZE_NO_CHANGE,MATERIAL_RT_DEPTH_SEPARATE,16384,0,IMAGE_FORMAT_RGBA8888)
    local mirror=GetRenderTargetEx("mirror_rt",64,64,RT_SIZE_NO_CHANGE,MATERIAL_RT_DEPTH_SEPARATE,0,0,IMAGE_FORMAT_RGBA8888)
    eq(mirror.name,"mirror_rt","allocated on the second request")
    local mirrored=CreateMaterial("mirrored","UnlitGeneric",{["$basetexture"]="models/debug/debugwhite"})
    mirrored:SetTexture("$basetexture",mirror) eq(mirrored.data["$basetexture"],mirror)
    surface.SetMaterial(mirrored) surface.DrawTexturedRect(0,0,10,10) eq(surfaceDraws,5,"its binding goes through")
    local byname=CreateMaterial("byname","UnlitGeneric",{["$basetexture"]="mirror_rt"})
    surface.SetMaterial(byname) surface.DrawTexturedRect(0,0,10,10) eq(surfaceDraws,6,"and naming it draws")
    -- A name allocated, then refused once: still its texture. Names are exact: rt_scale_0.75 is not rt_scale_0.5.
    GetRenderTargetEx("shared_rt",64,64,RT_SIZE_NO_CHANGE,MATERIAL_RT_DEPTH_SEPARATE,0,0,IMAGE_FORMAT_RGBA8888)
    GetRenderTargetEx("shared_rt",0,64,RT_SIZE_NO_CHANGE,MATERIAL_RT_DEPTH_SEPARATE,0,0,IMAGE_FORMAT_RGBA8888)
    GetRenderTargetEx("rt_scale_0.75",0,64,RT_SIZE_NO_CHANGE,MATERIAL_RT_DEPTH_SEPARATE,0,0,IMAGE_FORMAT_RGBA8888)
    GetRenderTargetEx("rt_scale_0.5",64,64,RT_SIZE_NO_CHANGE,MATERIAL_RT_DEPTH_SEPARATE,0,0,IMAGE_FORMAT_RGBA8888)
    GetRenderTargetEx("_rt_FullFrameFB",0,64,RT_SIZE_NO_CHANGE,MATERIAL_RT_DEPTH_SEPARATE,0,0,IMAGE_FORMAT_RGBA8888)
    for i,name in ipairs({"shared_rt","rt_scale_0.5","_rt_FullFrameFB"}) do
        local m=CreateMaterial("uses_"..i,"UnlitGeneric",{["$basetexture"]=name})
        surface.SetMaterial(m) surface.DrawTexturedRect(0,0,10,10) eq(surfaceDraws,6+i,name.." still draws")
    end
    -- Created naming a refused target, then bound to a real one: drawn again. A repeat creation of a name changes nothing.
    local lazy=CreateMaterial("lazy","UnlitGeneric",{["$basetexture"]="realdepth"})
    surface.SetMaterial(lazy) surface.DrawTexturedRect(0,0,10,10) eq(surfaceDraws,9,"lost at creation")
    lazy:SetTexture("$basetexture",rt) surface.SetMaterial(lazy) surface.DrawTexturedRect(0,0,10,10) eq(surfaceDraws,10)
    local again=CreateMaterial("NeneS-hud-hudrt","UnlitGeneric",{["$basetexture"]="realdepth"})
    surface.SetMaterial(again) surface.DrawTexturedRect(0,0,10,10) eq(surfaceDraws,11,"the cached material keeps drawing")
    -- Depth-only in a float format is what real depth passes use: still the inert target.
    local calls=#rtCalls
    GetRenderTargetEx("float_depth",64,64,RT_SIZE_NO_CHANGE,MATERIAL_RT_DEPTH_ONLY,0,0,24)
    eq(#rtCalls,calls,"not allocated")
elseif scenario=="shaders" then
    eq(CreateMaterial("depth","DepthWrite",{}):GetShader(),"DepthWrite")
    eq(CreateMaterial("fx","SCREENSPACE_GENERAL",{}):GetShader(),"SCREENSPACE_GENERAL")
    eq(#created,2,"native creation is preserved; unsafe bindings are filtered")
    denied(function()render.SetMaterial(material("screenspace_general"))end) eq(setMaterialCalls,1,"bound a transparent supported fallback")
    eq(Material("bad_shader"):GetShader(),"screenspace_general") eq(#mats,1,"native loading is preserved")
    denied(function()render.GetResolvedFullFrameDepth()end)
    denied(function()render.RedownloadAllLightmaps()end) eq(depthCalls,1,"depth getter is legal; rebuild is inert")
    render.SetMaterial(Material("normal")) render.MaterialOverride(nil) render.DrawScreenQuad()
    eq(quadCalls,1)
elseif scenario=="preview_materials" or scenario=="preview_late" then
    if deferredPreview then
        render.Model=deferredPreview render.SuppressEngineLighting=function()end
        hook.Call("Initialize")
    end
    local entity={subs={[0]="",[1]="user_choice"},
        GetMaterials=function()return {"preview_a","preview_b"}end,
        GetSubMaterial=function(self,index)return self.subs[index]end,
        SetSubMaterial=function(self,index,value)self.subs[index]=value end}
    local function restored()eq(entity.subs[0],"")eq(entity.subs[1],"user_choice")eq(previewSlots[0],nil)eq(previewSlots[1],nil)end
    render.SuppressEngineLighting(true)
    render.Model({},entity,7) restored() -- outside a protected preview
    hook.Add("HUDPaint","normal",function()render.Model({},entity,7)end)hook.Call("HUDPaint")restored()
    hook.Add("PostRender","preview",function()
        render.SuppressEngineLighting(true)
        local a,b,c=render.Model({},entity,7)eq(a,nil)eq(b,"model")eq(c,7)
        local d,e,f=render.Model({},entity,8)eq(d,nil)eq(e,"model")eq(f,8)
        for i=1,300 do render.Model({},entity,i) end
        eq(guard.model_preview.materials,1,"preview cache counts used identities, not transient Lua wrappers or unused skins")
        restored()
    end)
    previewExpected=true
    hook.Call("PostRender")restored()eq(#guard.errors,0)
    local savedModel=render.Model
    render.Model=function(...)return savedModel(...)end
    hook.Call("InitPostEntity")hook.Call("PostRender")restored()eq(#guard.errors,0)
    entity.GetMaterials=function()return {"preview_a"}end
    hook.Call("PostRender")restored()eq(previewOverride,nil)eq(#guard.errors,0)
    entity.GetMaterials=function()return {"preview_a","preview_b"}end
    previewExpected=false
    render.MaterialOverride(material("UnlitGeneric"))hook.Call("PostRender")restored()
    eq(#guard.errors,0)eq(#errorReports,0)
    hook.Remove("PostRender","preview")render.MaterialOverride(nil)
    hook.Add("PostRender","failure",function()render.SuppressEngineLighting(true)previewExpected=true render.Model({fail=true},entity)end)
    hook.Call("PostRender")restored()eq(#guard.errors,1)eq(#guard.cleanup_errors,0)
    hook.Remove("PostRender","failure")previewExpected=false
    render.SuppressEngineLighting(false)
    hook.Add("PostRender","lit",function()render.Model({},entity,7)end)hook.Call("PostRender")restored()
elseif scenario=="effect_observer" then
    util = {}
    assert(loadfile((source:gsub("_nativeloader_guard%.lua$","_nativeloader_effect_categories.lua"))))()
    assert(NativeLoaderEffectCategories)
    _G.r20dBadMaterial=material("screenspace_general")
    assert(loadstring([[render.SetMaterial(r20dBadMaterial) render.DrawSprite()]],"@lua/ordinary_particles.lua"))()
    eq(#guard.blocked,2) eq(quadCalls,0)
    for _,record in ipairs(guard.blocked) do
        assert(record.source:find("ordinary_particles.lua",1,true),"observer hid the original caller: "..record.source)
    end
    render.SetMaterial(material("UnlitGeneric")) eq(render.DrawSprite(),"quad")
    for _,helper in ipairs({render.SetColorMaterial,render.SetColorMaterialIgnoreZ}) do
        render.SetMaterial(r20dBadMaterial)
        eq(helper(7),'white')eq(render.DrawSprite(),"quad")
    end
    eq(quadCalls,3) eq(#guard.errors,0)
elseif scenario=="camera_aliases" then
    hook.Add("PostRender","dupe-icon",function()
        -- Stock icon.lua does 32 cameras per prop per outline pass, plus the final pass.
        for _=1,257 do cam.Start({type="3D",w=512,h=512}) cam.End() end
        for _,start in ipairs({cam.Start,cam.Start3D}) do
            for _,finish in ipairs({cam.End,cam.End3D}) do
                start() cam.Start3D() cam.End() finish()
            end
        end
        cam.Start2D() cam.Start({type="2D"}) cam.End2D() cam.End2D()
        cam.Start({type="2d"}) cam.End2D()
        cam.StartOrthoView() cam.EndOrthoView()
    end)
    hook.Call("PostRender")
    eq(#guard.blocked,0) eq(#guard.errors,0) eq(cameraDepth,0) eq(modelDepth,0)
    -- Cross-family closers must leave both native stacks intact for the proper closer.
    hook.Add("HUDPaint","mismatch",function()
        cam.Start3D2D() cam.End() cam.End2D() cam.End3D()
        eq(cameraDepth,1) eq(modelDepth,1)
        cam.End3D2D()
        cam.Start2D() cam.End3D2D() cam.End() cam.End3D()
        eq(cameraDepth,1) eq(modelDepth,0) cam.End2D()
        cam.Start3D() cam.End2D() eq(cameraDepth,1) cam.End()
    end)
    hook.Call("HUDPaint")
    eq(#guard.blocked,7) eq(#guard.errors,0) eq(cameraDepth,0) eq(modelDepth,0)
    -- Rejected pushes must also be balanced through any ordinary-camera alias.
    hook.Add("PreRender","virtual",function()
        for _=1,40 do cam.Start3D() end
        for _=1,40 do cam.End() end
        cam.Start({type="2D",w=math.huge}) cam.End2D()
        eq(cameraDepth,0)
    end)
    hook.Call("PreRender") eq(#guard.errors,0) eq(cameraDepth,0)
    hook.Add("PostDrawOpaqueRenderables","failure",function()
        cam.Start3D() cam.Start2D() cam.End2D() cam.Start3D2D() error("camera cleanup")
    end)
    hook.Call("PostDrawOpaqueRenderables") eq(cameraDepth,0) eq(modelDepth,0) eq(#guard.cleanup_errors,0)
    hook.Add("PostDrawViewModel","generic-2d",function()cam.Start({type="2D"})error("generic 2D cleanup")end)
    hook.Call("PostDrawViewModel") eq(cameraDepth,0) eq(#guard.cleanup_errors,0)
    hook.Add("PostDrawPlayerHands","ortho",function()cam.StartOrthoView()error("ortho cleanup")end)
    hook.Call("PostDrawPlayerHands") eq(cameraDepth,0) eq(#guard.cleanup_errors,0)
elseif scenario=="views" then
    render.RenderView(nil) render.RenderView({w=512,h=512}) eq(viewCalls,2,"sequential stock views")
    viewCallback=function()return render.RenderView({})end
    denied(function()render.RenderView({})end)
    viewCallback=nil
    render.RenderView({}) eq(viewCalls,7,"nested state restored")
    local count=viewCalls denied(function()render.RenderView({w=math.huge})end) eq(viewCalls,count)
    denied(function()render.RenderView({origin={x=0,y=0,z=0/0}})end) eq(viewCalls,count)
    cam.Start3D() cam.End3D() cam.Start3D2D() cam.End3D2D()
    eq(cameraDepth,0) eq(modelDepth,0)
elseif scenario=="hooks" then
    local calls=0
    local bad=function()calls=calls+1 error("C:/Users/private-person/secret.txt")end
    hook.Add("PostRender","bad",bad)
    local registry=hook.GetTable()
    for _=1,5 do hook.Call("PostRender") end
    eq(calls,3,"quarantine needs three consecutive failures") eq(hook.GetTable(),registry) eq(registry.PostRender.bad,bad)
    eq(#errorReports,1,"original error reported once per interval")
    assert(errorReports[1]:find("private-person",1,true),"the engine error output receives the original message")
    for _,record in ipairs(guard.errors) do assert(not record.reason:find("private-person",1,true)) end
    assert(guard.errors[#guard.errors].reason:find("quarantined",1,true))
    local good=function()return false,2,nil,4,5,6,7 end
    hook.Add("PostRender","bad",good)
    local values=pack(hook.Call("PostRender")) eq(values.n,6) eq(values[1],false) eq(values[3],nil) eq(values[6],6)
    eq(registry.PostRender.bad,good)
    hook.Remove("PostRender","bad")
    local object={valid=true}
    local objectFn=function(self,a)eq(self,object)eq(a,"argument")end
    hook.Add("HUDPaint",object,objectFn) hook.Add("HUDPaint",{valid=false},function()error("invalid object")end)
    hook.Call("HUDPaint",nil,"argument") eq(hook.GetTable().HUDPaint[object],objectFn)
    local gm={RenderScene=function(self,a)eq(a,9)return "gm",nil,3 end}
    local result=pack(hook.Call("RenderScene",gm,9)) eq(result.n,3) eq(result[1],"gm")
    -- A gamemode method is contained and reported, never quarantined (base GM:PostDrawViewModel draws the hands).
    local hands=0
    gm.PostDrawViewModel=function(self) hands=hands+1 if hands<=6 then error("hands failed") end return "hands" end
    for _=1,6 do eq(select("#",hook.Call("PostDrawViewModel",gm)),0) end
    eq(hook.Call("PostDrawViewModel",gm),"hands","gamemode method still runs after repeated failures") eq(hands,7)
    -- A success resets the streak; failures spread further than the window apart never quarantine.
    local flaky,flakyCalls=nil,0
    flaky=function() flakyCalls=flakyCalls+1 if flakyCalls%3~=0 then error("intermittent") end end
    hook.Add("PreDrawHUD","flaky",flaky)
    for _=1,9 do hook.Call("PreDrawHUD") end
    eq(flakyCalls,9,"intermittent failures are contained without quarantine")
    local slowCalls=0
    hook.Add("PostDrawHUD","slow",function()slowCalls=slowCalls+1 error("slow")end)
    for _=1,4 do now=now+11 hook.Call("PostDrawHUD") end
    eq(slowCalls,4,"failures outside the window do not accumulate")
    hook.Call("PostDrawHUD") hook.Call("PostDrawHUD") hook.Call("PostDrawHUD")
    eq(slowCalls,6,"three failures within the window quarantine")
    -- Reports are rate-limited per callback and name the suppressed count.
    local reportsBefore=#errorReports
    now=now+11
    hook.Add("PostDrawHUD","slow",function()error("slow again")end)
    for _=1,3 do hook.Call("PostDrawHUD") end
    eq(#errorReports,reportsBefore+1,"one report per callback per interval")
    hook.Add("UnrelatedEvent","bad",bad) assert(not pcall(hook.Call,"UnrelatedEvent"))
    for _,message in ipairs(messages) do assert(not message:find("private-person",1,true)) end
elseif scenario=="cost_safeguards" then
    -- R28 (ADR 0143). Read-backs: a calling file may read back eight times at once and five times in four seconds.
    local function addon(path,code) return assert(loadstring(code,"@"..path))() end
    local eye=addon("addons/eye/lua/autorun/client/eye.lua",
        "return function(x,y) local a=render.CapturePixels() local r,g,b,alpha=render.ReadPixel(x,y) return r,g,b,alpha,a end")
    now=100
    -- Twice a second: nineteen are made before the allowance is used up.
    for i=1,19 do
        local r,g,b,a,captured=eye(3,4) eq(r,10) eq(g,3) eq(b,4) eq(a,255) eq(captured,"captured","native returns kept")
        now=now+0.5
    end
    eq(captureCalls,19,"the allowance: nineteen reads at two a second") eq(guard.readbacks.allowed,19)
    eq(select("#",render.ReadPixel(3,4)),5,"a read after a read-back that was made returns what the engine returns")
    screenValue=99
    local blockedBefore=#guard.blocked
    local r,g,b,a,captured=eye(3,4)
    eq(captureCalls,19,"the twentieth is not made") eq(captured,nil)
    eq(r,10,"answered from the last picture read") eq(g,3) eq(b,4) eq(a,255)
    eq(#guard.blocked,blockedBefore+1) eq(guard.blocked[#guard.blocked].api,"render.CapturePixels")
    eq(guard.blocked[#guard.blocked].source,"lua/autorun/client/eye.lua:1")
    local reads=readCalls
    r,g,b,a=eye(7,8) eq(r,10,"a pixel the picture does not hold gets its last pixel") eq(g,3) eq(b,4) eq(a,255)
    eq(readCalls,reads,"no native read while refused")
    eq(select("#",render.ReadPixel(3,4)),4,"an answer from memory is one colour")
    for _=1,40 do now=now+0.5 eye(3,4) end
    eq(captureCalls,19,"a periodic reader stays refused while it keeps asking") eq(guard.readbacks.refused,42)
    eq(#guard.blocked,blockedBefore+1,"told once")
    -- Another add-on reads its own picture meanwhile; the refused one still gets its last values.
    local picker=addon("addons/picker/lua/autorun/client/picker.lua",
        "return function(x,y) render.CapturePixels() return render.ReadPixel(x,y) end")
    eq(picker(5,6),99,"another caller's read is real") eq(captureCalls,20)
    eq(eye(3,4),10,"and the refused caller keeps its own last picture") eq(captureCalls,20)
    eq(picker(5,6),99) eq(captureCalls,21)
    -- Quiet for five seconds: read again, and the picture is new.
    now=now+5.1
    eq(eye(3,4),99,"after five quiet seconds the read is made") eq(captureCalls,22)
    -- About once a second is never limited, however long and however unevenly.
    local meter=addon("addons/meter/lua/autorun/client/meter.lua",
        "return function() render.CapturePixels() return render.ReadPixel(1,1) end")
    local before=captureCalls
    for _=1,30 do now=now+1.2 eq(meter(),99) end
    for i=1,300 do now=now+(i%2==0 and 0.85 or 1.15) eq(meter(),99) end
    eq(captureCalls,before+330,"a reader that asks about once a second is never limited")
    -- Four at once every 1.1 seconds is more than the allowance refills: the third burst is cut.
    local burst=addon("addons/burst/lua/autorun/client/burst.lua",
        "return function() for _=1,4 do render.CapturePixels() render.ReadPixel(1,1) end end")
    before=captureCalls
    for _=1,6 do now=now+1.1 burst() end
    eq(captureCalls,before+10,"bursts that keep coming use the allowance up")
    -- Eight at once, one time, are all made.
    local batch=addon("addons/batch/lua/autorun/client/batch.lua",
        "return function(n) for _=1,n do render.CapturePixels() render.ReadPixel(1,1) end end")
    before=captureCalls
    now=now+20 batch(8)
    eq(captureCalls,before+8,"a batch of eight is made in full")
    -- The package's own tools are never limited.
    local tool=addon("addons/!advanced_material_editor/lua/advmat/cl_56_texops.lua",
        "return function() render.CapturePixels() return render.ReadPixel(2,2) end")
    before=captureCalls
    for _=1,50 do eq(tool(),99) end
    eq(captureCalls,before+50,"bundled callers read as often as they ask")
    -- Two targets read through one helper keep a picture each; a target read for the first time is read.
    local fx=addon("addons/fx/lua/autorun/client/fx.lua",
        "return function(rt,x,y) render.PushRenderTarget(rt) render.CapturePixels() local r=render.ReadPixel(x,y) render.PopRenderTarget() return r end")
    local scol,lum,third=GetRenderTarget("fx_scol",16,16),GetRenderTarget("fx_lum",16,16),GetRenderTarget("fx_third",16,16)
    now=now+20
    before=captureCalls
    local made=0
    for _=1,12 do
        screenValue=21 eq(fx(scol,0,0),21)
        screenValue=42 eq(fx(lum,0,0),42)
        now=now+0.5
    end
    made=captureCalls-before
    assert(made>=8 and made<24,"the pair of read-backs is limited after its allowance: "..made)
    screenValue=77
    before=captureCalls
    eq(fx(scol,0,0),21,"a refused read of one target gets that target's last picture")
    eq(fx(lum,0,0),42,"and the other target its own")
    eq(captureCalls,before,"neither is made")
    eq(fx(third,0,0),77,"a target this call never read is read") eq(captureCalls,before+1)
    eq(fx(third,0,0),77,"and is then answered from that picture") eq(captureCalls,before+1)
    screenValue=99
    -- A read-back through pcall belongs to the file that called pcall, not to one shared caller.
    local first=addon("addons/first/lua/autorun/client/first.lua",
        "return function() local ok=pcall(render.CapturePixels) return render.ReadPixel(1,1) end")
    local second=addon("addons/second/lua/autorun/client/second.lua",
        "return function() local ok=pcall(render.CapturePixels) return render.ReadPixel(1,1) end")
    now=now+20
    before=captureCalls
    blockedBefore=#guard.blocked
    for _=1,12 do first() end
    eq(captureCalls,before+8,"the first file's allowance")
    eq(guard.blocked[#guard.blocked].source,"lua/autorun/client/first.lua:1")
    for _=1,3 do second() end
    eq(captureCalls,before+11,"the second file has its own")
    -- Pixel coordinates are truncated as the engine does, in the picture and in the answer.
    local frac=addon("addons/frac/lua/autorun/client/frac.lua",
        "return function(x,y) render.CapturePixels() return render.ReadPixel(x,y) end")
    now=now+20
    screenValue=31
    for _=1,8 do eq(frac(1.5,2.25),31) end
    screenValue=99
    before=captureCalls
    eq(frac(1.9,2.75),31,"a fractional coordinate finds its pixel") eq(captureCalls,before)
    -- A file that reads more pixels than a picture holds is scanning an image: never limited.
    local scan=addon("addons/scan/lua/autorun/client/scan.lua",
        "return function(n) render.CapturePixels() local last for i=0,n-1 do last=render.ReadPixel(i%64,math.floor(i/64)) end return last end")
    now=now+20
    before=captureCalls
    eq(scan(1100),99)
    for _=1,40 do eq(scan(4),99) end
    eq(captureCalls,before+41,"an image scan is never answered from memory")
    -- A refused picture stops answering after five quiet seconds, also without a new read-back.
    now=now+20
    for _=1,10 do eye(3,4) now=now+0.1 end
    before=captureCalls
    screenValue=55
    eq(eye(3,4),99,"refused again after a new run, answered from its last picture") eq(captureCalls,before)
    local direct=addon("addons/eye/lua/autorun/client/eye.lua","return function(x,y) return render.ReadPixel(x,y) end")
    eq(direct(3,4),99,"a later read without a read-back still gets the picture")
    now=now+5.1
    eq(direct(3,4),55,"but not after five seconds")
    -- A reader of one sample a second that overran once is let in again when its requests have fallen back.
    local steady=addon("addons/steady/lua/autorun/client/steady.lua",
        "return function() render.CapturePixels() return render.ReadPixel(1,1) end")
    now=now+20
    before=captureCalls
    for _=1,5 do now=now+1 steady() end
    for _=1,9 do steady() end
    eq(captureCalls,before+12,"the burst uses the allowance up: seven of its nine are made")
    local back
    for i=1,40 do
        now=now+1
        local calls=captureCalls
        steady()
        if captureCalls>calls then back=back or i end
    end
    assert(back and back>4 and back<30,"let in again after a while, not for good: "..tostring(back))
    before=captureCalls
    for _=1,30 do now=now+1 steady() end
    eq(captureCalls,before+30,"and never limited after that")
    -- Read-backs every frame, and a pixel read only afterwards: the engine's last picture, not black.
    local late=addon("addons/late/lua/autorun/client/late.lua",
        "return {grab=function() render.CapturePixels() end, read=function() return render.ReadPixel(2,3) end}")
    now=now+20
    before=captureCalls
    for _=1,20 do late.grab() now=now+0.0125 end
    eq(captureCalls,before+8,"a read-back every frame is limited although nothing was read from it")
    screenValue=88
    reads=readCalls
    eq(late.read(),88,"nothing remembered: the engine's last picture is read") eq(readCalls,reads+1)
    screenValue=99
    late.grab()
    eq(late.read(),88,"and remembered") eq(readCalls,reads+1)
    -- Two add-ons that read through one shared library are two readers.
    LIBRARY=addon("addons/shared/lua/autorun/client/shared_lib.lua",
        "return function(x,y) render.CapturePixels() return render.ReadPixel(x,y) end")
    local viaFirst=addon("addons/user_a/lua/autorun/client/user_a.lua","return function() local r=LIBRARY(4,4) return r end")
    local viaSecond=addon("addons/user_b/lua/autorun/client/user_b.lua","return function() local r=LIBRARY(4,4) return r end")
    now=now+20
    screenValue=41
    before=captureCalls
    for _=1,12 do viaFirst() end
    eq(captureCalls,before+8,"the first add-on's allowance")
    screenValue=99
    eq(viaFirst(),41,"it is answered from its last picture")
    eq(viaSecond(),99,"the second add-on's single read through the same library is made") eq(captureCalls,before+9)
    -- Another file reading a great many pixels of a reader's picture does not make that reader a scanner.
    local owner=addon("addons/owner/lua/autorun/client/owner.lua",
        "return function() render.CapturePixels() return render.ReadPixel(0,0) end")
    local stranger=addon("addons/stranger/lua/autorun/client/stranger.lua",
        "return function(n) local last for i=0,n-1 do last=render.ReadPixel(i%64,math.floor(i/64)) end return last end")
    now=now+20
    owner() stranger(1100)
    before=captureCalls
    for _=1,20 do owner() end
    assert(captureCalls-before<=8,"still limited: "..(captureCalls-before))
    screenValue=55
    -- The switch allows every read: a refused caller reads the screen itself again at once.
    now=now+20
    for _=1,10 do eye(3,4) now=now+0.1 end
    screenValue=66
    before=captureCalls
    eq(eye(3,4),55,"refused again") eq(captureCalls,before)
    cv.nativeloader_guard_readbacks:SetString("1")
    eq(direct(3,4),66,"the limit off: a real read at once")
    for _=1,10 do eq(eye(3,4),66) end eq(captureCalls,before+10,"nativeloader_guard_readbacks 1 allows them")
    cv.nativeloader_guard_readbacks:SetString("0")
    screenValue=99
    -- The same font definition is made once.
    local arial={font="Arial",size=20,weight=500}
    eq(select(2,surface.CreateFont("r28",arial)),"r28","native returns kept")
    for _=1,20 do surface.CreateFont("r28",{font="Arial",size=20,weight=500}) end
    eq(#fontCalls,1,"the same definition again is not made again") eq(guard.fonts.calls,20)
    arial.size=22 surface.CreateFont("r28",arial) eq(#fontCalls,2,"a changed definition is made")
    surface.CreateFont("r28",arial) eq(#fontCalls,2,"and is then known, although the caller reused its table")
    surface.CreateFont("r28",{font="Arial",size=22}) eq(#fontCalls,3,"fewer keys is another definition")
    surface.CreateFont("r28",{font="Arial",size=22,weight=500}) eq(#fontCalls,4)
    surface.CreateFont("r28b",{font="Arial",size=22,weight=500}) eq(#fontCalls,5,"another name")
    surface.CreateFont("r28",{font="Arial",size=22,weight=500},"extra") eq(#fontCalls,6,"unknown arguments go to the engine")
    surface.CreateFont(nil,nil) eq(#fontCalls,7,"the engine answers invalid arguments itself")
    surface.CreateFont("R28",{font="Arial",size=22,weight=500}) eq(#fontCalls,7,"the engine knows a font's name without case")
    now=now+11
    surface.CreateFont("r28",{font="Arial",size=22,weight=500}) eq(#fontCalls,8,"after ten seconds the same definition is made again")
    surface.CreateFont("r28",{font="Arial",size=22,weight=500}) eq(#fontCalls,8)
    local inherited=setmetatable({size=22},{__index={font="Arial"}})
    surface.CreateFont("r28c",inherited) surface.CreateFont("r28c",inherited)
    eq(#fontCalls,10,"a table with a metatable goes to the engine every time")
    -- Slow render callbacks are named once, with their hook; PreDrawViewModels is protected now.
    local function frames(count,body)
        for _=1,count do hook.Call("PreRender") now=now+0.010 body() end
    end
    hook.Add("PreDrawViewModels","R28Slow",function() now=now+0.006 end)
    hook.Add("PreDrawViewModels","quick",function() now=now+0.0005 end)
    local told=#messages
    frames(400,function() hook.Call("PreDrawViewModels") end)
    eq(#guard.slow,1,"one record for the slow callback") eq(guard.slow[1].api,"PreDrawViewModels") eq(guard.slow[1].id,"R28Slow")
    assert(guard.slow[1].ms>5.9 and guard.slow[1].ms<6.1,"about 6 ms of every frame: "..guard.slow[1].ms)
    assert(guard.slow[1].worst_ms>5.9 and guard.slow[1].worst_ms<6.1)
    local named=0
    for i=told+1,#messages do if messages[i]:find("R28Slow takes",1,true) then named=named+1 end end
    eq(named,1,"named once in the console")
    frames(400,function() hook.Call("PreDrawViewModels") end)
    eq(#guard.slow,1,"a later window updates the record")
    -- Another function under the same name (a timing wrapper, a closure added again) continues the record.
    for i=1,3 do
        hook.Add("PreDrawViewModels","R28Slow",function() now=now+0.006+i*0.0001 end)
        frames(400,function() hook.Call("PreDrawViewModels") end)
    end
    eq(#guard.slow,1,"one record for one hook name")
    hook.Remove("PreDrawViewModels","R28Slow")
    -- A function that times another one (the lag report's) says so: the record names the function it times, and a
    -- callback the guard leaves out stays left out under its timer.
    TICK=function(seconds) now=now+seconds end
    local hog=addon("addons/hog/lua/autorun/client/hog.lua","return function() TICK(0.007) end")
    local timing=addon("addons/nativeloader/lua/autorun/nativeloader_lag_report.lua",
        "return function(fn) return function(...) return fn(...) end end")
    local hogTimer=timing(hog)
    guard.timed[hogTimer]=hog
    hooks.PreDrawViewModels=hooks.PreDrawViewModels or {}
    hooks.PreDrawViewModels.hog=hogTimer
    frames(400,function() hook.Call("PreDrawViewModels") end)
    eq(#guard.slow,2) eq(guard.slow[2].id,"hog") eq(guard.slow[2].source,"lua/autorun/client/hog.lua")
    hooks.PreDrawViewModels.hog=nil
    local ran=0
    COUNT=function() ran=ran+1 end
    local glow=addon("addons/lifemod/lua/lifemod/render/modules/glow.lua","return function() COUNT() end")
    local glowTimer=timing(glow)
    hooks.PostDrawHUD=hooks.PostDrawHUD or {}
    hooks.PostDrawHUD.glow=glowTimer
    hook.Call("PostDrawHUD") eq(ran,1,"a timer the guard was not told about is an ordinary callback")
    guard.timed[glowTimer]=glow
    hook.Call("PostDrawHUD") eq(ran,1,"told, the callback it times stays left out")
    guard.timed[glowTimer]="not a function"
    hook.Call("PostDrawHUD") eq(ran,2,"anything but a function is no entry")
    hooks.PostDrawHUD.glow=nil
    hook.Add("PreDrawViewModels","R28Slow",function() now=now+0.006 end)
    hook.Remove("PreDrawViewModels","R28Slow") hook.Remove("PreDrawViewModels","quick")
    -- A window needs thirty frames as well as five seconds: twelve frames say nothing yet, a slide show is measured.
    hook.Add("PostRender","rare",function() now=now+0.5 end)
    for _=1,12 do hook.Call("PreRender") hook.Call("PostRender") end
    eq(#guard.slow,2,"twelve frames are no window")
    for _=1,20 do hook.Call("PreRender") hook.Call("PostRender") end
    eq(#guard.slow,3,"thirty frames at two a second are one") eq(guard.slow[3].id,"rare")
    assert(guard.slow[3].ms>499 and guard.slow[3].ms<501)
    hook.Remove("PostRender","rare")
    -- A gamemode method is named as the gamemode's; an entity's hook by its kind.
    local gm={PostDrawHUD=function() now=now+0.008 end}
    frames(400,function() hook.Call("PostDrawHUD",gm) end)
    eq(#guard.slow,4) eq(guard.slow[4].id,"the gamemode")
    local object={valid=true}
    hook.Add("PreDrawHUD",object,function() now=now+0.008 end)
    frames(400,function() hook.Call("PreDrawHUD") end)
    eq(#guard.slow,5) eq(guard.slow[5].id,"<table>")
    hook.Remove("PreDrawHUD",object)
    -- The records are bounded.
    for i=1,40 do hook.Add("HUDPaint","hog"..i,function() now=now+0.005 end) end
    frames(60,function() hook.Call("HUDPaint") end)
    eq(#guard.slow,32,"at most 32 records")
    -- A failing PreDrawViewModels callback is contained like any protected render callback.
    hook.Add("PreDrawViewModels","bad",function() error("view model stage failed") end)
    hook.Call("PreDrawViewModels") eq(#guard.errors,1)
    hook.Remove("PreDrawViewModels","bad")
    -- A hook the guard stopped after repeated errors stays stopped under a timer, and after the timer is gone.
    local fails=0
    local failing=function() fails=fails+1 error("always fails") end
    hook.Add("PostDrawHUD","failing_hud",failing)
    for _=1,12 do hook.Call("PostDrawHUD") end
    local stoppedAt=fails
    assert(stoppedAt>=1 and stoppedAt<12,"stopped after repeated errors: "..stoppedAt)
    local failingTimer=timing(failing)
    guard.timed[failingTimer]=failing
    hooks.PostDrawHUD.failing_hud=failingTimer
    for _=1,6 do hook.Call("PostDrawHUD") end
    eq(fails,stoppedAt,"still out under its timer")
    hooks.PostDrawHUD.failing_hud=failing
    for _=1,6 do hook.Call("PostDrawHUD") end
    eq(fails,stoppedAt,"and after the timer is taken away")
    hook.Remove("PostDrawHUD","failing_hud")
elseif scenario=="report_caps" then
    -- A flood of refusals from many sources cannot hide later error records.
    for i=1,140 do
        local spam=assert(loadstring('RunConsoleCommand("mat_dxlevel","95")', "@lua/autorun/spam"..i..".lua"))
        spam()
    end
    eq(#guard.blocked,128)
    hook.Add("HUDPaint","after-flood",function()error("after the flood")end)
    hook.Call("HUDPaint")
    eq(#guard.errors,1,"error records keep their own cap")
elseif scenario=="cleanup" then
    local base,child=texture("base",128,128),texture("child",128,128)
    render.PushRenderTarget(base) cam.Start3D() render.PushCustomClipPlane() cam.PushModelMatrix()
    hook.Add("HUDPaint","bad",function()
        render.PushRenderTarget(child) cam.Start2D() render.PushCustomClipPlane() cam.PushModelMatrix()
        mesh.Begin()
        error("stop")
    end)
    hook.Call("HUDPaint")
    eq(#rtStack,1) eq(cameraDepth,1) eq(clipDepth,1) eq(modelDepth,1) eq(currentRT,base)
    eq(depthRange[1],0) eq(depthRange[2],0.1) eq(meshEnds,0,"no fake mesh abort")
    eq(#guard.cleanup_errors,0)
    hook.Add("PostRender","settarget",function()render.SetRenderTarget(child)error("stop")end)
    hook.Call("PostRender") eq(currentRT,base)
    cam.PopModelMatrix() render.PopCustomClipPlane() cam.End3D() render.PopRenderTarget()
    eq(#rtStack,0) eq(cameraDepth,0) eq(clipDepth,0) eq(modelDepth,0)
elseif scenario=="stack_ownership" then
    local base,child,temporary=texture("caller",128,128),texture("cross-hook",64,64),texture("temporary",32,32)
    render.PushRenderTarget(base) cam.Start3D() render.PushCustomClipPlane() cam.PushModelMatrix()
    for id,fn in pairs({rt=render.PopRenderTarget,camera=cam.End3D,clip=render.PopCustomClipPlane,model=cam.PopModelMatrix}) do
        hook.Add("HUDPaint",id,function()fn()end)
    end
    hook.Call("HUDPaint")
    eq(#rtStack,1) eq(currentRT,base) eq(cameraDepth,1) eq(clipDepth,1) eq(modelDepth,1)
    for _,id in ipairs({"rt","camera","clip","model"}) do hook.Remove("HUDPaint",id) end
    cam.PopModelMatrix() render.PopCustomClipPlane() cam.End3D() render.PopRenderTarget()

    hook.Add("HUDPaint","nested-pop",function()render.PopRenderTarget()end)
    hook.Add("PreRender","active-parent",function()
        render.PushRenderTarget(base)
        hook.Call("HUDPaint")
        eq(#rtStack,1,"nested callback preserves its active ancestor") eq(currentRT,base)
        render.PopRenderTarget()
    end)
    hook.Call("PreRender")
    eq(#rtStack,0)
    hook.Remove("PreRender","active-parent") hook.Remove("HUDPaint","nested-pop")

    -- A completed successful Pre callback may intentionally open a scope for Post.
    render.PushRenderTarget(base)
    hook.Add("PreRender","cross-open",function()render.PushRenderTarget(child,0,0,64,64)end)
    hook.Add("PostRender","cross-close",function()render.PopRenderTarget()end)
    hook.Call("PreRender") eq(#rtStack,2) eq(currentRT,child)
    hook.Call("PostRender") eq(#rtStack,1) eq(currentRT,base)

    -- An error after that permitted pop replays only its known recorded RT push.
    hook.Call("PreRender")
    hook.Add("PostRender","cross-close",function()
        render.PopRenderTarget()
        render.PushRenderTarget(temporary)
        error("failure after completed cross-callback pop")
    end)
    hook.Call("PostRender")
    eq(#rtStack,2) eq(currentRT,child) eq(#guard.cleanup_errors,0)
    hook.Add("PostRender","cross-close",function()render.PopRenderTarget()end)
    hook.Call("PostRender") eq(#rtStack,1) eq(currentRT,base)
    render.PopRenderTarget() eq(#rtStack,0)
    hook.Remove("PreRender","cross-open") hook.Remove("PostRender","cross-close")

    -- Do not invent a previous native camera context from implicit defaults.
    hook.Add("PreRender","camera-open",function()cam.Start3D()end)
    hook.Add("PostRender","camera-close",function()cam.End3D()error("after camera pop")end)
    hook.Call("PreRender") eq(cameraDepth,1)
    hook.Call("PostRender") eq(cameraDepth,0)
    eq(#guard.cleanup_errors,1,"unreplayable completed camera pop is explicit")
    assert(guard.cleanup_errors[1].reason:find("cannot be safely replayed",1,true))
elseif scenario=="nested_cleanup" then
    local base,a,b=texture("caller",128,128),texture("parent",64,64),texture("child",32,32)
    render.PushRenderTarget(base)
    hook.Add("PostRender","child",function()render.PushRenderTarget(b)end)
    hook.Add("HUDPaint","parent",function()
        render.PushRenderTarget(a)
        hook.Call("PostRender")
        error("parent fails after successful child push")
    end)
    hook.Call("HUDPaint")
    eq(#rtStack,1,"successful child's extra scope unwinds before its parent's")
    eq(currentRT,base) eq(#guard.cleanup_errors,0)
    render.PopRenderTarget()

    render.PushRenderTarget(base)
    hook.Add("PostRender","child",function()render.SetRenderTarget(b)end)
    hook.Add("HUDPaint","parent",function()hook.Call("PostRender")error("parent fails after child direct target change")end)
    hook.Call("HUDPaint")
    eq(#rtStack,1) eq(currentRT,base,"nested direct target change restores parent's entry target")
    eq(#guard.cleanup_errors,0)
    render.PopRenderTarget()

    -- A successful child's permitted cross-callback pop is restored once.
    hook.Add("PreRender","open",function()render.PushRenderTarget(a)end)
    hook.Call("PreRender")
    hook.Add("PostRender","child",function()render.PopRenderTarget()end)
    hook.Add("HUDPaint","parent",function()hook.Call("PostRender")error("parent fails after child pop")end)
    hook.Call("HUDPaint")
    eq(#rtStack,1) eq(currentRT,a) eq(#guard.cleanup_errors,0)
    render.PopRenderTarget()

    -- A failed child's own restoration must not be propagated and replayed again.
    hook.Call("PreRender")
    hook.Add("PostRender","child",function()render.PopRenderTarget()error("child fails after pop")end)
    hook.Add("HUDPaint","parent",function()hook.Call("PostRender")error("parent fails after cleaned child")end)
    hook.Call("HUDPaint")
    eq(#rtStack,1) eq(currentRT,a) eq(#guard.cleanup_errors,0)
    render.PopRenderTarget() eq(#rtStack,0)
elseif scenario=="leaks" then
    -- The stock toolgun screen pushes an RT and a 2D camera, then calls the tool's DrawToolScreen
    -- unprotected; a failing tool leaves both open in every frame.
    local screen=texture("toolgun_screen",256,256)
    local function toolScreen() render.PushRenderTarget(screen) cam.Start2D() error("DrawToolScreen failed") end
    for _=1,40 do frameCount=frameCount+1 assert(not pcall(toolScreen)) end
    render.PushRenderTarget(screen) cam.Start2D() cam.End2D() render.PopRenderTarget()
    eq(#guard.blocked,0,"leaked unowned scopes never reach the tracked stack limit")
    -- Forty broken ENT:Draw calls inside one frame leave unowned scopes that do not count either.
    for _=1,40 do assert(not pcall(function()cam.Start3D2D() error("ENT:Draw failed")end)) end
    cam.Start3D2D() cam.End3D2D()
    eq(#guard.blocked,0)
    -- A leaked unowned scope from an earlier frame is forgotten, so it cannot satisfy a later pop.
    assert(not pcall(toolScreen)) frameCount=frameCount+1
    denied(function()render.PopRenderTarget()end)
    -- A protected callback's own scopes stay bounded; ignored pushes/pops balance safely.
    local depth=#rtStack
    hook.Add("HUDPaint","runaway",function() for _=1,40 do render.PushRenderTarget(screen) end for _=1,40 do render.PopRenderTarget() end end)
    hook.Call("HUDPaint")
    eq(#rtStack,depth,"runaway pushes and their ignored pairs stay balanced")
    eq(guard.blocked[#guard.blocked].reason,"tracked stack limit")
    hook.Remove("HUDPaint","runaway")
    -- Thirty-two of the callback's own scopes are allowed, as before.
    hook.Add("HUDPaint","deep",function() for _=1,32 do render.PushRenderTarget(screen) end for _=1,32 do render.PopRenderTarget() end end)
    local blocked=#guard.blocked
    hook.Call("HUDPaint") eq(#guard.blocked,blocked) eq(#rtStack,depth)
elseif scenario=="prerender_boundary" then
    -- Without FrameNumber, a top-level PreRender is the frame boundary.
    local screen=texture("toolgun_screen",256,256)
    local function toolScreen() render.PushRenderTarget(screen) cam.Start2D() error("DrawToolScreen failed") end
    assert(not pcall(toolScreen))
    render.PushRenderTarget(screen) render.PopRenderTarget()
    hook.Add("PreRender","open",function()render.PushRenderTarget(screen)end)
    hook.Add("PostRender","close",function()render.PopRenderTarget()end)
    hook.Call("PreRender")
    hook.Call("PostRender")
    eq(#guard.blocked,0,"a Pre/Post scope survives the boundary it was opened after")
    denied(function()cam.End2D()end)
    denied(function()render.PopRenderTarget()end)
elseif scenario=="hud_bench" then
    -- A frame full of 2D drawing calls, a thousand in each case, as a menu and HUD add-ons make them. No limit in milliseconds: the numbers are
    -- for bench_render_guard.py, which compares two guards.
    local mat=material("UnlitGeneric")
    -- GMod's own skin draws every framed element of a menu with one binding and nine textured rectangles.
    local framed=assert(loadstring([[return function(mat) for i=1,100 do surface.SetMaterial(mat) for part=1,9 do surface.DrawTexturedRectUV(i,part,8,8,0,0,1,1) end end end]],
        "@lua/derma/derma_gwen.lua"))()
    -- Twenty add-ons with twenty-five icons each.
    local icons={}
    for n=1,20 do icons[n]=assert(loadstring([[return function(mat) for i=1,25 do surface.SetMaterial(mat) surface.DrawTexturedRect(i,i,16,16) end end]],
        "@lua/autorun/client/hud_"..n..".lua"))() end
    -- Five hundred painters that an add-on makes anew in every frame: nothing is remembered for a function.
    local anew=assert(loadstring([[return function(mat) for i=1,500 do local function paint() surface.SetMaterial(mat) surface.DrawTexturedRect(i,i,16,16) end paint() end end]],
        "@lua/autorun/client/hud_anew.lua"))()
    for _,row in ipairs({{"menu",function() framed(mat) end,900},{"icons",function() for n=1,20 do icons[n](mat) end end,500},{"made_anew",function() anew(mat) end,500}}) do
        local times,before={},surfaceDraws
        for frame=1,600 do
            local start=measuredClock()
            row[2]()
            if frame>100 then times[#times+1]=measuredClock()-start end
        end
        eq(surfaceDraws-before,600*row[3],row[1]..": something was not drawn")
        table.sort(times)
        print(string.format('BENCH {"case":"%s","calls":1000,"frames":500,"elapsed_ms":%.6f}',row[1],times[250]*1000))
    end
elseif scenario=="world_bench" then
    -- A busy game, measured one activity at a time. The number of calls through to the engine is invariant.
    local mat=material("UnlitGeneric")
    local hooksRun=0
    for n=1,200 do
        hook.Add("HUDPaint","world_"..n,function() hooksRun=hooksRun+1 end)
    end
    local reset=assert(loadstring([[return function() for i=1,1000 do render.MaterialOverride(nil) end end]],
        "@lua/remixlua/cl/cl_rtx_misc.lua"))()
    local slots=assert(loadstring([[return function(mat) for i=1,10 do
        for slot=0,19 do render.MaterialOverrideByIndex(slot,mat) end render.MaterialOverrideByIndex() end end]],
        "@lua/entities/rtx_pseudoplayer.lua"))()
    local set=assert(loadstring([[return function(mat) for i=1,100 do
        mat:SetFloat("$alpha",1) mat:SetVector("$color",i) end end]],
        "@lua/mmdhl/native_render.lua"))()
    local function measure(label,calls,run,read)
        local times,before={},read()
        for frame=1,600 do
            local start=measuredClock()
            run(mat)
            if frame>100 then times[#times+1]=measuredClock()-start end
        end
        eq(read()-before,600*calls,label..": the number of calls changed")
        table.sort(times)
        -- A separate, short run to count temporary allocations. No collection inside these 20 frames.
        collectgarbage("collect")
        collectgarbage("stop")
        local start=collectgarbage("count")
        for frame=1,20 do run(mat) end
        local kib=(collectgarbage("count")-start)/20
        collectgarbage("restart")
        eq(read()-before,620*calls,label..": calls during allocation measurement")
        print(string.format('BENCH {"case":"%s","calls":%d,"frames":500,"elapsed_ms":%.6f,"heap_kib":%.6f}',
            label,calls,times[250]*1000,kib))
    end
    measure("hooks",200,function() hook.Call("HUDPaint") end,function() return hooksRun end)
    measure("reset",1000,reset,function() return resets end)
    measure("slots",210,slots,function() return slotCalls end)
    measure("setters",200,set,function() return mutationCalls end)
    -- Each pane with a mesh in NLGlass.Draw has one model matrix push and one pop.
    hook.Add("PostDrawTranslucentRenderables","glass",function()
        for i=1,269 do cam.PushModelMatrix(i) cam.PopModelMatrix() end
    end)
    measure("matrices",538,function() hook.Call("PostDrawTranslucentRenderables") end,function() return matrixCalls end)
    eq(modelDepth,0)
    eq(#guard.errors,0)
    eq(#guard.blocked,0)
elseif scenario=="late_finish" or scenario=="late_finish_twice" then
    -- A callback that waits in a coroutine ends after the one that started it: the record of neither may be used again
    -- while another still leads to it. `turns` ends a walk in a circle.
    local tex,turns=texture("late",8,8),0
    jit.off() jit.flush()
    debug.sethook(function()
        turns=turns+1
        -- Not an error: the guard's handler would walk the same circle again.
        if turns>200 then io.stderr:write("the guard walks in a circle\n") os.exit(1) end
    end,"",100000)
    local waiting={}
    hook.Add("PostDrawHUD","waits",function() if waiting.start then coroutine.yield() end end)
    hook.Add("HUDPaint","starts",function()
        waiting.start=true
        for i=1,scenario=="late_finish" and 1 or 2 do
            waiting[i]=coroutine.create(function() hook.Call("PostDrawHUD") end)
            assert(coroutine.resume(waiting[i]))
        end
        waiting.start=false
        -- Of two, the first ends while the one that started it still runs.
        if waiting[2] then assert(coroutine.resume(waiting[1])) end
    end)
    for round=1,3 do
        hook.Call("HUDPaint")
        assert(coroutine.resume(waiting[2] or waiting[1]))
        hook.Add("PreDrawOpaqueRenderables","opens",function() render.PushRenderTarget(tex) end)
        hook.Add("PostDrawOpaqueRenderables","outer",function() hook.Call("PostRender") end)
        hook.Add("PostRender","closes",function() render.PopRenderTarget() end)
        hook.Call("PreDrawOpaqueRenderables") hook.Call("PostDrawOpaqueRenderables")
        eq(#rtStack,0,"render targets left open")
        hook.Remove("PreDrawOpaqueRenderables","opens") hook.Remove("PostDrawOpaqueRenderables","outer") hook.Remove("PostRender","closes")
    end
    debug.sethook()
    eq(#guard.errors,0,"errors")
elseif scenario=="material_changed" then
    -- The effect observer is told of every change that can make a material another kind, and only of those; the guard's
    -- switch does not matter, a refused change is none.
    local told={}
    guard.MaterialChanged=function(mat) told[#told+1]=mat end
    local mat=Material("effects/some")
    local function count(what,wanted,fn) local before=#told fn() eq(#told-before,wanted,what) end
    for _,switch in ipairs({"1","0"}) do
        cv.nativeloader_guard:SetString(switch)
        count("shader",1,function()mat:SetShader("UnlitGeneric")end)
        count("shader with parameters",1,function()mat:SetShaderAndParams("UnlitGeneric",{})end)
        count("recomputed",1,function()mat:Recompute()end)
        count("another picture",1,function()mat:SetDynamicImage("some.png")end)
        for _,key in ipairs({"$flags","$additive","$TRANSLUCENT","$vertexcolor","$vertexalpha","$decal"}) do
            count(key,1,function()mat:SetInt(key,1)end)
        end
        count("base texture",1,function()mat:SetTexture("$basetexture",texture("effects/other",4,4))end)
        count("made undefined",1,function()mat:SetUndefined("$additive")end)
        for _,key in ipairs({"$color","$alpha","$frame","$detail"}) do count(key,0,function()mat:SetFloat(key,1)end) end
    end
elseif scenario=="hot_paths" then
    -- hook.Call reads the switch only for the events it protects.
    local reads=getBoolCalls
    for _=1,50 do hook.Call("Think") hook.Call("Tick") end
    eq(getBoolCalls,reads,"unprotected events never read the guard switch")
    -- A protected callback that never touches render targets queries no entry target.
    local plain=0
    hook.Add("HUDPaint","plain",function()plain=plain+1 end)
    local queries,files=targetQueries,asked.S
    for _=1,50 do hook.Call("HUDPaint") end
    eq(plain,50,"every hook ran")
    eq(asked.S-files<=1,true,"a render hook's source is read once")
    eq(targetQueries,queries,"entry render target recorded lazily")
    -- Replacing a hook directly bypasses registration. The old callback's answer must not follow its name.
    local old=hooks.HUDPaint.plain
    hooks.HUDPaint.plain=assert(loadstring("return function() error('inert effect ran') end","@lua/postprocess/fxaa.lua"))()
    hook.Call("HUDPaint") eq(#guard.errors,0) eq(plain,50)
    hooks.HUDPaint.plain=old
    hook.Call("HUDPaint") eq(plain,51)
    local resetLookups=asked.f+asked.S+asked.Sl
    for _=1,50 do render.MaterialOverride(nil) end
    eq(resets,50,"every model reset reached the engine")
    eq(asked.f+asked.S+asked.Sl,resetLookups,"a reset needs no file, line or caller")
    -- Shader names are cached per material object.
    local mat=Material("normal") local before=shaderQueries
    for _=1,50 do render.SetMaterial(mat) end
    eq(shaderQueries,before+1,"shader name first queried at binding, then cached")
    local fresh=material("UnlitGeneric")
    for _=1,50 do render.SetMaterial(fresh) end
    eq(shaderQueries,before+2,"one query for a new material object")
    local function changes(label)
        return assert(loadstring([[return function(mat)
            mat:SetShader("screenspace_general")
            local a,b,c,d=render.MaterialOverrideByIndex(3,mat)
            return a,b,c,d
        end]],"@"..label))()
    end
    local own=changes("lua/mmdhl/native_render.lua")
    local other=changes("lua/mmdhl/native_render.lua:123")
    local raw=material("screenspace_general")
    local lines,slots,mutations=asked.Sl,slotCalls,mutationCalls
    for _=1,50 do own(raw) end
    eq(asked.Sl-lines<=1,true,"no repeated location normalization for an approved setter or override")
    eq(slotCalls-slots,50) eq(mutationCalls-mutations,50)
    local result=pack(render.MaterialOverrideByIndex(5,mat))
    eq(result.n,4) eq(result[1],5) eq(result[2],nil) eq(result[3],mat) eq(result[4],nil)
    slots,mutations=slotCalls,mutationCalls
    for _=1,50 do other(raw) end
    eq(slotCalls,slots,"a derived source label cannot grant a bundled override")
    eq(mutationCalls,mutations,"a derived source label cannot grant a bundled mutation")
    eq(guard.blocked[#guard.blocked].source,"lua/mmdhl/native_render.lua:123:3")
    render.MaterialOverrideByIndex()
    local function transient()
        local temporary=assert(loadstring([[return function(mat) mat:SetFloat("$alpha",1) end]],"@lua/temporary.lua"))()
        hook.Add("HUDPaint","temporary",temporary)
        hook.Call("HUDPaint",nil,mat)
        hook.Remove("HUDPaint","temporary")
        return setmetatable({temporary},{__mode="v"})
    end
    local held=transient()
    collectgarbage("collect")
    eq(held[1],nil,"the caches release a removed callback that changes a material")
    -- A drawing call's caller is looked up once for a function and once for a file; its line only for a refusal.
    local hud=assert(loadstring([[return function(mat) surface.SetMaterial(mat) surface.DrawTexturedRect(0,0,1,1)
        render.SetMaterial(mat) end, function() return function(mat) surface.SetMaterial(mat) end end]],"@lua/autorun/client/some_hud.lua"))
    local draw,anew=hud()
    local lines,files,drawn=asked.Sl,asked.S,surfaceDraws
    for _=1,50 do draw(mat) end
    eq(surfaceDraws-drawn>=50,true,"a plain add-on's draws")
    for _=1,50 do anew()(mat) end
    eq(asked.Sl,lines,"no line of a caller that is let through")
    eq(asked.S-files<=51,true,"a file is named once for a function")
    -- An effect add-on's file stays refused from the first call to the last, and what reports it names the line.
    local effect=assert(loadstring("return function(mat) surface.SetMaterial(mat) surface.DrawTexturedRect(0,0,1,1) end","@lua/postprocess/fxaa.lua"))()
    drawn,lines=surfaceDraws,asked.Sl
    local refused=#guard.blocked
    for _=1,50 do effect(mat) end
    eq(surfaceDraws,drawn,"an effect's draw went through")
    eq(#guard.blocked>refused,true) eq(asked.Sl>lines,true)
    eq(guard.blocked[#guard.blocked].source,"lua/postprocess/fxaa.lua:1")
    -- A target change still records and restores the entry target on failure.
    local base,other=texture("base",64,64),texture("other",64,64)
    render.SetRenderTarget(base)
    hook.Add("PostRender","switch",function()render.SetRenderTarget(other)error("switch failed")end)
    hook.Call("PostRender") eq(currentRT,base) eq(targetQueries,queries+1)
    -- A callback may open and close many scopes before it fails. Only the live ones unwind.
    local token,complete={},false
    hook.Add("PostDrawEffects","matrix",function()
        local ok,why=pcall(cam.PushModelMatrix,token)
        eq(ok,false) eq(why,token)
        for i=1,269 do
            local values=pack(cam.PushModelMatrix(nil,i,nil,3,nil))
            eq(values.n,4) eq(values[1],i) eq(values[2],nil) eq(values[3],3) eq(values[4],nil)
            ok,why=pcall(cam.PopModelMatrix,token)
            eq(ok,false) eq(why,token) eq(modelDepth,1)
            values=pack(cam.PopModelMatrix(nil,nil,i,nil))
            eq(values.n,3) eq(values[1],nil) eq(values[2],i) eq(values[3],nil)
        end
        render.PushRenderTarget(other) render.PopRenderTarget()
        cam.Start2D() cam.End2D()
        cam.PushModelMatrix() render.PushCustomClipPlane()
        eq(modelDepth,1) eq(clipDepth,1)
        complete=true
        error("deliberate failure with two scopes left")
    end)
    hook.Call("PostDrawEffects")
    eq(complete,true) eq(modelDepth,0) eq(clipDepth,0) eq(cameraDepth,0)
    eq(currentRT,base) eq(#guard.cleanup_errors,0)
elseif scenario=="callbacks" then
    local calls=0
    timer.Create("bad",1,0,function()calls=calls+1 error("bad")end)
    for _=1,5 do timers.bad() end eq(calls,3,"timer quarantine after three consecutive failures")
    timer.Simple(0,function(a)eq(a,8)return "ok",nil,3 end)
    local v=pack(timers.simple(8)) eq(v.n,3)eq(v[3],3)
    cvars.AddChangeCallback("unrelated",function(name,old,new)eq(name,"unrelated")eq(old,"0")eq(new,"1")return 9 end,"identifier")
    eq(changes.unrelated.id,"identifier") eq(changes.unrelated.fn("unrelated","0","1"),9)
    local cvarCalls=0
    cvars.AddChangeCallback("flaky",function()cvarCalls=cvarCalls+1 error("cvar")end)
    changes.flaky.fn() changes.flaky.fn() eq(cvarCalls,2,"two failures do not quarantine")
    cv.nativeloader_guard.value="0"
    assert(not pcall(timers.bad)) eq(calls,4,"off bypasses quarantine")
elseif scenario=="minemod_notice" or scenario=="minemod_notice_multiplayer" then
    -- GitHub issue 5 (ADR 0210): MineMod bakes its default texture pack only after a probe draws its own shader into a
    -- small target and reads pixels back. The guard refuses that shader (ADR 0086, unchanged), the samples are the clear
    -- colour, and MineMod's HUDPaint hook writes "Default texture pack is not ready: resource_sampling_unsupported:..."
    -- in the middle of the screen on every map. Stand-ins for its hook and its probe, with MineMod's own source labels.
    eq(guard.installation,multiplayer and "verified multiplayer bootstrap" or "early")
    if multiplayer then eq(hook.Call,beforeCall,"the remote dispatcher stays unchanged: registration alone filters") end
    local drawn={}
    draw={SimpleText=function(text)drawn[#drawn+1]=text end}
    MINEMOD_HUD_CALLS=0
    local R={jobs={},lastId=nil}
    MC={TexturePackPending=true,ResourcePacks=R}
    assert(loadstring([[
        local R = MC.ResourcePacks
        hook.Add("HUDPaint", "mc_resource_pack_loading", function()
            MINEMOD_HUD_CALLS = MINEMOD_HUD_CALLS + 1
            if not MC.TexturePackPending then return end
            local text, job = "Baking the default texture pack", R.lastId and R.jobs[R.lastId]
            if job and job.state == "failed" then text = "Default texture pack is not ready: " .. tostring(job.error)
            elseif R.restoreError then text = "Default texture pack is not ready: " .. tostring(R.restoreError) end
            draw.SimpleText(text, "DermaDefaultBold", ScrW() / 2, ScrH() / 2)
        end)
        hook.Add("Think", "mc_resource_pack_think", function() MINEMOD_HUD_CALLS = MINEMOD_HUD_CALLS + 100 end)
    ]],"@lua/mc/cl_resource_packs.lua"))()
    local registered=hook.GetTable().HUDPaint.mc_resource_pack_loading
    local function frame() hook.Call("HUDPaint") end
    local function noted()
        local count=0
        for _,line in ipairs(messages) do if line:find("MineMod's default texture pack",1,true) then count=count+1 end end
        return count
    end
    -- While it bakes, its own line shows.
    R.jobs[1],R.lastId={state="building"},1
    frame() eq(#drawn,1) eq(drawn[1],"Baking the default texture pack") eq(MINEMOD_HUD_CALLS,1)
    -- The probe is refused as before: the transparent material is bound in its place.
    local blockedBefore=#guard.blocked
    assert(loadstring([[
        local m = CreateMaterial("mc_resource_sampling_mc_sampling_ps30_0", "screenspace_general_8tex",
            {["$vertexshader"] = "mc_sampling_vs30", ["$pixshader"] = "mc_sampling_ps30", ["$c0_x"] = 0})
        render.SetMaterial(m)
    ]],"@lua/mc/resources/cl_sampling.lua"))()
    local probe=guard.blocked[blockedBefore+1]
    assert(probe and probe.api=="render.SetMaterial" and probe.source:find("lua/mc/resources/cl_sampling.lua",1,true)==1,
        "the probe's shader stays inert")
    -- Its failure is that refusal: the line stays off the screen, frame after frame, through either dispatcher.
    R.jobs[1]={state="failed",error="resource_sampling_unsupported:[[0,0,0],[0,0,0],[0,0,0],[0,0,0],[0,0,0],[0,0,0]]"}
    for _=1,3 do frame() end
    beforeCall("HUDPaint")
    eq(#drawn,1,"not drawn") eq(MINEMOD_HUD_CALLS,1,"its hook is not entered")
    eq(noted(),1,"one console note")
    local record=guard.adapted[#guard.adapted]
    eq(record.api,"hook.HUDPaint") eq(record.source,"lua/mc/cl_resource_packs.lua")
    assert(record.reason:find("resource_sampling_unsupported",1,true),"the note names the failure")
    eq(#guard.errors,0)
    -- MineMod's other events and other add-ons' HUDPaint hooks are untouched.
    hook.Call("Think") eq(MINEMOD_HUD_CALLS,101,"its other hook runs")
    local otherCalls=0
    assert(loadstring('hook.Add("HUDPaint","other_hud",function() OTHER_HUD() end)',"@lua/autorun/client/other_hud.lua"))()
    OTHER_HUD=function() otherCalls=otherCalls+1 end
    frame() eq(otherCalls,1) eq(#drawn,1)
    hook.Remove("HUDPaint","other_hud")
    -- Any other failure shows, as MineMod wrote it.
    R.jobs[1].error="resource_sampling_probe:sampling shader descriptor missing"
    frame() eq(#drawn,2) assert(drawn[2]:find("resource_sampling_probe",1,true))
    R.jobs[1].error=nil R.jobs[1].state="cancelled" R.restoreError="missing_atlas_default"
    frame() eq(#drawn,3) eq(drawn[3],"Default texture pack is not ready: missing_atlas_default")
    R.restoreError=nil
    -- State the guard cannot read shows the line as before, without an error of the guard's.
    R.jobs[1]={state="failed",error="resource_sampling_unsupported:[[0,0,0]]"}
    MC.ResourcePacks=setmetatable({},{__index=function()error("unexpected MineMod state")end})
    frame() eq(#drawn,4) eq(#guard.errors,0)
    MC.ResourcePacks=R
    -- Not pending: MineMod draws nothing of its own, and the guard does not stand in its way.
    MC.TexturePackPending=false
    local calls=MINEMOD_HUD_CALLS
    frame() eq(MINEMOD_HUD_CALLS,calls+1) eq(#drawn,4)
    MC.TexturePackPending=true
    frame() eq(#drawn,4,"hidden again")
    -- With the guard switched off, MineMod is as it is.
    cv.nativeloader_guard.value="0"
    frame() eq(#drawn,5) assert(drawn[5]:find("resource_sampling_unsupported",1,true))
    cv.nativeloader_guard.value="1"
    frame() eq(#drawn,5) eq(noted(),1,"still one console note")
    -- A new registration of the hook (an autorefresh) is kept off the screen the same way.
    assert(loadstring([[hook.Add("HUDPaint", "mc_resource_pack_loading", function() draw.SimpleText("again") end)]],
        "@lua/mc/cl_resource_packs.lua"))()
    assert(hook.GetTable().HUDPaint.mc_resource_pack_loading~=registered,"the new function is registered")
    frame() beforeCall("HUDPaint") eq(#drawn,5)
    eq(guard.adapted[#guard.adapted],record,"no second record") eq(noted(),1) eq(#guard.errors,0)
elseif scenario=="dlib_hooks" then
    -- The Workshop report of 2026-11-21: MineMod's "Default texture pack is not ready" line (ADR 0210) is on the screen
    -- again with DLib installed. The early guard is in place before any autorun; DLib's autorun then takes the hook
    -- library over (the stand-in above), and every hook added after it runs from DLib's own lists.
    eq(guard.installation,"early")
    local drawn={}
    draw={SimpleText=function(text)drawn[#drawn+1]=text end}
    -- An effect whose autorun runs before DLib's registers through the guard's filter, and moves over to DLib.
    local early=0
    assert(loadstring('hook.Add("RenderScreenspaceEffects","ssdo",function() EARLY_EFFECT() end)',
        "@lua/postprocess/ssdo.lua"))()
    EARLY_EFFECT=function() early=early+1 end
    local library=dlibTakeover(hook)
    eq(rawget(hook,"Call"),nil,"DLib took the dispatcher") eq(rawget(hook,"Add"),nil,"and the registration")
    -- Add-ons after DLib: MineMod (its stand-in, as in minemod_notice), another effect, a depth pass, a failing render
    -- callback, HUDs with DLib's priorities, one that DLib disabled, a hook of an object.
    MINEMOD_HUD_CALLS=0
    local R={jobs={{state="failed",
        error="resource_sampling_unsupported:[[0,0,0],[0,0,0],[0,0,0],[0,0,0],[0,0,0],[0,0,0]]"}},lastId=1}
    MC={TexturePackPending=true,ResourcePacks=R}
    assert(loadstring([[
        local R = MC.ResourcePacks
        hook.Add("HUDPaint", "mc_resource_pack_loading", function()
            MINEMOD_HUD_CALLS = MINEMOD_HUD_CALLS + 1
            if not MC.TexturePackPending then return end
            local text, job = "Baking the default texture pack", R.lastId and R.jobs[R.lastId]
            if job and job.state == "failed" then text = "Default texture pack is not ready: " .. tostring(job.error) end
            draw.SimpleText(text, "DermaDefaultBold", ScrW() / 2, ScrH() / 2)
        end)
        hook.Add("Think", "mc_resource_pack_think", function() MINEMOD_HUD_CALLS = MINEMOD_HUD_CALLS + 100 end)
    ]],"@lua/mc/cl_resource_packs.lua"))()
    local minemod=hook.GetTable().HUDPaint.mc_resource_pack_loading
    local late=0
    assert(loadstring('hook.Add("RenderScreenspaceEffects","ssr",function() LATE_EFFECT() end)',
        "@lua/postprocess/pp_ssr.lua"))()
    LATE_EFFECT=function() late=late+1 end
    local depth=function() return true end
    hook.Add("NeedsDepthPass","wants_depth",depth)
    local badCalls=0
    hook.Add("PostRender","bad",function()
        badCalls=badCalls+1 render.PushRenderTarget(texture("left_open",32,32)) error("render callback failure")
    end)
    local order={}
    hook.Add("HUDPaint","second",function() order[#order+1]="second" end,5)
    hook.Add("HUDPaint","first",function() order[#order+1]="first" end,-5)
    local muted=0
    hook.Add("HUDPaint","muted",function() muted=muted+1 end)
    library.DisableHook("HUDPaint","muted")
    local object,objectCalls={valid=true},0
    hook.Add("HUDPaint",object,function(self) eq(self,object) objectCalls=objectCalls+1 end)
    -- The gamemode loads: the engine's loading events go through DLib's hook.Call, before anything draws.
    for _,event in ipairs({"PreGamemodeLoaded","OnGamemodeLoaded","PostGamemodeLoaded","Initialize"}) do hook.Call(event) end
    eq(guard.hook_library,"DLib","the guard found DLib's hook library")
    local function said()
        local count=0
        for _,line in ipairs(messages) do if line:find("DLib",1,true) then count=count+1 end end
        return count
    end
    eq(said(),1,"one console line says so")
    local function frame()
        hook.Call("PreRender") hook.Call("RenderScreenspaceEffects") hook.Call("HUDPaint") hook.Call("PostRender")
    end
    for _=1,4 do frame() end
    eq(#drawn,0,"MineMod's line stays off the screen") eq(MINEMOD_HUD_CALLS,0,"its hook is not entered")
    hook.Call("Think") eq(MINEMOD_HUD_CALLS,100,"its other hook runs")
    eq(early,0) eq(late,0,"the effects stay inert, registered before DLib or after it")
    eq(badCalls,3,"a failing render callback is contained, and quarantined after three failures")
    eq(#rtStack,0,"what it left open is closed")
    eq(#order,8) eq(order[1],"first") eq(order[2],"second","DLib's order and priorities stay")
    eq(muted,0,"a hook DLib disabled stays disabled")
    eq(objectCalls,4,"a hook of an object gets its object")
    eq(hook.Call("NeedsDepthPass"),false,"no depth pass")
    eq(hook.GetTable().HUDPaint.mc_resource_pack_loading,minemod,"hook.GetTable() gives the add-ons' own functions")
    eq(hook.GetTable().NeedsDepthPass.wants_depth,depth)
    -- A hook added once the guard is in DLib's place, and an autorefreshed MineMod, are protected the same way.
    local later=0
    hook.Add("PostRender","later",function() later=later+1 error("later failure") end)
    assert(loadstring([[hook.Add("HUDPaint", "mc_resource_pack_loading", function() draw.SimpleText("again") end)]],
        "@lua/mc/cl_resource_packs.lua"))()
    for _=1,4 do frame() end
    eq(later,3) eq(#drawn,0)
    -- Slow render callbacks are named with their hook through DLib as well (R28).
    hook.Add("PreDrawViewModels","heavy",function() now=now+0.006 end)
    for _=1,400 do hook.Call("PreRender") now=now+0.010 hook.Call("PreDrawViewModels") end
    local slow
    for _,record in ipairs(guard.slow) do if record.id=="heavy" then slow=record end end
    assert(slow and slow.api=="PreDrawViewModels","a slow callback is named with its hook")
    -- A second gamemode event finds the guard in place: nothing is wrapped twice.
    hook.Call("InitPostEntity")
    eq(said(),1) eq(#drawn,0)
    -- With the guard switched off, everything runs as DLib runs it.
    cv.nativeloader_guard.value="0"
    hook.Remove("PostRender","bad") hook.Remove("PostRender","later")
    frame()
    eq(#drawn,1) eq(drawn[1],"again","MineMod's line shows with the guard off")
    eq(early,1) eq(late,1)
    eq(hook.Call("NeedsDepthPass"),true)
elseif scenario=="dlib_hooks_multiplayer" then
    -- DLib was in charge before the late route: the guard finds it at its install and takes its place in DLib's
    -- Reconstruct only. The remote server's dispatcher, DLib's Call2, stays as it is (ADR 0052).
    eq(guard.installation,"verified multiplayer bootstrap")
    eq(guard.hook_library,"DLib","found at the late install")
    local library=dlibMultiplayer.library
    eq(library.Call2,dlibMultiplayer.call2,"the remote server's dispatcher stays as it is")
    local drawn={}
    draw={SimpleText=function(text)drawn[#drawn+1]=text end}
    for _=1,4 do hook.Call("HUDPaint") hook.Call("PostRender") end
    eq(#drawn,0,"MineMod's line, registered before the late route, stays off the screen") eq(MINEMOD_HUD_CALLS,0)
    eq(dlibMultiplayer.ownedCalls,3,"an owned render callback registered before it is protected and quarantined")
    -- Registered after the install: an owned callback through the private hook proxy, a server's own callback.
    local later=0
    privateHook.Add("PostRender","owned-late",ownedFunction(function() later=later+1 error("owned late failure") end))
    for _=1,4 do hook.Call("PostRender") end
    eq(later,3)
    local server=function() error("server callback error") end
    hook.Add("PostRender","server",server)
    eq(hook.GetTable().PostRender.server,server,"a server's registration keeps its identity")
    assert(not pcall(hook.Call,"PostRender"),"a server's error still propagates as in vanilla GMod")
    hook.Remove("PostRender","server")
    hook.Add("NeedsDepthPass","depth",function() return true end)
    eq(hook.Call("NeedsDepthPass"),false,"the filter answers the depth pass")
    eq(library.Call2,dlibMultiplayer.call2)
elseif scenario=="ulib_hooks" then
    -- ULib, like DLib above: its client autorun runs after the early guard and puts its own hook library in the hook
    -- table's fields, over the guard's dispatcher and filter. Every hook then runs from ULib's records, through the
    -- dispatcher the engine took after the autoruns: ULib's.
    eq(guard.installation,"early")
    local drawn={}
    draw={SimpleText=function(text)drawn[#drawn+1]=text end}
    local guardCall,guardAdd=hook.Call,hook.Add
    -- Before ULib's autorun: an effect registers through the guard's filter, and a render callback that fails.
    local early,earlyBad=0,0
    assert(loadstring('hook.Add("RenderScreenspaceEffects","ssdo",function() EARLY_EFFECT() end)',
        "@lua/postprocess/ssdo.lua"))()
    EARLY_EFFECT=function() early=early+1 end
    hook.Add("PostDrawHUD","early_bad",function() earlyBad=earlyBad+1 error("early render failure") end)
    ulibTakeover(hook)
    local ulibCall,ulibAdd,ulibRemove,ulibGet=rawget(hook,"Call"),rawget(hook,"Add"),rawget(hook,"Remove"),
        rawget(hook,"GetTable")
    assert(ulibCall~=guardCall and ulibAdd~=guardAdd,"ULib took the dispatcher and the registration")
    local registry,plain=hook.GetULibTable(),hook.GetTable()
    -- Add-ons after ULib: MineMod (its stand-in, as in minemod_notice), another effect, a depth pass, a failing render
    -- callback, HUDs at ULib's priorities and monitors, a hook of an object and one of an object that goes away.
    MINEMOD_HUD_CALLS=0
    local R={jobs={{state="failed",
        error="resource_sampling_unsupported:[[0,0,0],[0,0,0],[0,0,0],[0,0,0],[0,0,0],[0,0,0]]"}},lastId=1}
    MC={TexturePackPending=true,ResourcePacks=R}
    assert(loadstring([[
        local R = MC.ResourcePacks
        hook.Add("HUDPaint", "mc_resource_pack_loading", function()
            MINEMOD_HUD_CALLS = MINEMOD_HUD_CALLS + 1
            if not MC.TexturePackPending then return end
            local text, job = "Baking the default texture pack", R.lastId and R.jobs[R.lastId]
            if job and job.state == "failed" then text = "Default texture pack is not ready: " .. tostring(job.error) end
            draw.SimpleText(text, "DermaDefaultBold", ScrW() / 2, ScrH() / 2)
        end)
        hook.Add("Think", "mc_resource_pack_think", function() MINEMOD_HUD_CALLS = MINEMOD_HUD_CALLS + 100 end)
    ]],"@lua/mc/cl_resource_packs.lua"))()
    local minemod=plain.HUDPaint.mc_resource_pack_loading
    local late=0
    assert(loadstring('hook.Add("RenderScreenspaceEffects","ssr",function() LATE_EFFECT() end, -1)',
        "@lua/postprocess/pp_ssr.lua"))()
    LATE_EFFECT=function() late=late+1 end
    local depth=function() return true end
    hook.Add("NeedsDepthPass","wants_depth",depth)
    local badCalls=0
    hook.Add("PostRender","bad",function()
        badCalls=badCalls+1 render.PushRenderTarget(texture("left_open",32,32)) error("render callback failure")
    end,1)
    local order={}
    hook.Add("HUDPaint","watch_first",function() order[#order+1]="watch_first" return "ignored" end,-2)
    hook.Add("HUDPaint","first",function() order[#order+1]="first" end,-1)
    hook.Add("HUDPaint","normal",function() order[#order+1]="normal" end)
    hook.Add("HUDPaint","second",function() order[#order+1]="second" end,1)
    hook.Add("HUDPaint","watch_last",function() order[#order+1]="watch_last" return "ignored" end,2)
    local object,objectCalls={valid=true},0
    hook.Add("HUDPaint",object,function(self) eq(self,object) objectCalls=objectCalls+1 end)
    local gone,goneCalls={valid=true},0
    hook.Add("HUDPaint",gone,function() goneCalls=goneCalls+1 end)
    -- An add-on that keeps ULib's Add in a local and registers with it later.
    local cachedAdd=hook.Add
    -- The gamemode loads: the engine's loading events go through ULib's hook.Call, before anything draws.
    for _,event in ipairs({"PreGamemodeLoaded","OnGamemodeLoaded","PostGamemodeLoaded","Initialize"}) do hook.Call(event) end
    eq(guard.hook_library,"ULib","the guard found ULib's hook library")
    local function said()
        local count=0
        for _,line in ipairs(messages) do if line:find("ULib",1,true) then count=count+1 end end
        return count
    end
    eq(said(),1,"one console line says so")
    eq(rawget(hook,"Call"),ulibCall) eq(rawget(hook,"Add"),ulibAdd) eq(rawget(hook,"Remove"),ulibRemove)
    eq(rawget(hook,"GetTable"),ulibGet,"ULib's functions stay in the hook table")
    eq(hook.GetTable(),plain) eq(hook.GetULibTable(),registry,"and the tables it gives stay its own")
    local gm={NeedsDepthPass=function() return true end}
    local function frame()
        hook.Call("PreRender",gm) hook.Call("RenderScreenspaceEffects",gm) hook.Call("HUDPaint",gm)
        hook.Call("PostDrawHUD",gm) hook.Call("PostRender",gm)
    end
    frame()
    eq(table.concat(order," "),"watch_first first normal second watch_last","ULib's priorities and monitors stay")
    gone.valid=false
    for _=1,3 do frame() end
    eq(#drawn,0,"MineMod's line stays off the screen") eq(MINEMOD_HUD_CALLS,0,"its hook is not entered")
    hook.Call("Think") eq(MINEMOD_HUD_CALLS,100,"its other hook runs")
    eq(early,0) eq(late,0,"the effects stay inert, registered before ULib or after it")
    eq(badCalls,3,"a failing render callback is contained, and quarantined after three failures")
    eq(earlyBad,3,"one registered before ULib as well")
    eq(#rtStack,0,"what it left open is closed")
    eq(objectCalls,4,"a hook of an object gets its object")
    eq(goneCalls,1) eq(plain.HUDPaint[gone],nil,"the hook of an object that went away is dropped, as ULib does")
    eq(hook.Call("NeedsDepthPass",gm),false,"no depth pass")
    eq(plain.HUDPaint.mc_resource_pack_loading,minemod,"hook.GetTable() gives the add-ons' own functions")
    eq(plain.NeedsDepthPass.wants_depth,depth)
    hook.Remove("NeedsDepthPass","wants_depth")
    eq(hook.Call("NeedsDepthPass",gm),false,"none either where only the gamemode asks for one")
    -- ULib's rule for values: one from -1..1 ends the call, one from a monitor does not.
    local after=0
    hook.Add("PreDrawHUD","answer",function() return "answered" end,-1)
    hook.Add("PreDrawHUD","after",function() after=after+1 end,1)
    eq(hook.Call("PreDrawHUD"),"answered") eq(after,0)
    hook.Add("PostDrawEffects","watch",function() return "ignored" end,-2)
    hook.Add("PostDrawEffects","real",function() return "real" end)
    eq(hook.Call("PostDrawEffects"),"real")
    -- Added once the guard is inside ULib, through hook.Add and through the reference kept before, and an autorefreshed
    -- MineMod: the same protections.
    local later,cached=0,0
    hook.Add("PostRender","later",function() later=later+1 error("later failure") end)
    cachedAdd("PostRender","cached",function() cached=cached+1 error("cached failure") end,-1)
    assert(loadstring([[hook.Add("HUDPaint", "mc_resource_pack_loading", function() draw.SimpleText("again") end)]],
        "@lua/mc/cl_resource_packs.lua"))()
    for _=1,4 do frame() end
    eq(later,3) eq(cached,3) eq(#drawn,0)
    -- Slow render callbacks are named with their hook through ULib as well (R28), and each frame is counted once.
    hook.Add("PreDrawViewModels","heavy",function() now=now+0.006 end)
    for _=1,400 do hook.Call("PreRender") now=now+0.010 hook.Call("PreDrawViewModels") end
    local slow
    for _,record in ipairs(guard.slow) do if record.id=="heavy" then slow=record end end
    assert(slow and slow.api=="PreDrawViewModels","a slow callback is named with its hook")
    assert(slow.ms>5.5 and slow.ms<6.5,"its share of each frame: "..tostring(slow.ms))
    -- A second gamemode event finds the guard in place: nothing is wrapped or added twice.
    hook.Call("InitPostEntity")
    eq(said(),1) eq(#drawn,0)
    local own=0
    for _,list in pairs(registry.NeedsDepthPass) do
        for id in pairs(list) do if tostring(id):find("nativeloader",1,true) then own=own+1 end end
    end
    eq(own,1,"the guard's own depth pass answer once")
    -- With the guard switched off, everything runs as ULib runs it.
    cv.nativeloader_guard.value="0"
    for _,id in ipairs({"bad","later","cached"}) do hook.Remove("PostRender",id) end
    hook.Remove("PostDrawHUD","early_bad")
    frame()
    eq(#drawn,1) eq(drawn[1],"again","MineMod's line shows with the guard off")
    eq(early,1) eq(late,1)
    eq(hook.Call("NeedsDepthPass",gm),true)
elseif scenario=="ulib_hooks_multiplayer" then
    -- ULib was in charge before the late route: the guard finds it at its install and works inside its records only.
    -- The remote server's dispatcher, ULib's Call, stays as it is, and the guard adds no hook of its own (ADR 0052).
    eq(guard.installation,"verified multiplayer bootstrap")
    eq(guard.hook_library,"ULib","found at the late install")
    eq(rawget(hook,"Call"),ulibMultiplayer.call,"the remote server's dispatcher stays as it is")
    eq(hook.GetTable(),ulibMultiplayer.plain) eq(hook.GetULibTable(),ulibMultiplayer.registry)
    eq(hook.GetTable().NeedsDepthPass,nil,"no hook of the guard's own") eq(hook.GetTable().PreRender,nil)
    local drawn={}
    draw={SimpleText=function(text)drawn[#drawn+1]=text end}
    for _=1,4 do hook.Call("HUDPaint") hook.Call("RenderScreenspaceEffects") hook.Call("PostRender") end
    eq(#drawn,0,"MineMod's line, registered before the late route, stays off the screen") eq(MINEMOD_HUD_CALLS,0)
    eq(ulibMultiplayer.effectCalls,0,"an effect registered before it stays inert")
    eq(ulibMultiplayer.ownedCalls,3,"an owned render callback registered before it is protected and quarantined")
    -- Registered after the install: an owned callback through the private hook proxy, one through ULib's Add as the
    -- server's Lua kept it, and a server's own callback.
    local later,direct=0,0
    privateHook.Add("PostRender","owned-late",ownedFunction(function() later=later+1 error("owned late failure") end))
    ulibMultiplayer.add("PostRender","owned-direct",ownedFunction(function()
        direct=direct+1 error("owned direct failure")
    end),1)
    for _=1,4 do hook.Call("PostRender") end
    eq(later,3) eq(direct,3)
    local server=function() error("server callback error") end
    hook.Add("PostRender","server",server)
    eq(hook.GetTable().PostRender.server,server,"a server's registration keeps its identity")
    assert(not pcall(hook.Call,"PostRender"),"a server's error still propagates as in vanilla GMod")
    hook.Remove("PostRender","server")
    hook.Add("NeedsDepthPass","depth",function() return true end)
    eq(hook.Call("NeedsDepthPass"),false,"the filter answers the depth pass")
    eq(rawget(hook,"Call"),ulibMultiplayer.call)
elseif scenario=="off" then
    GetRenderTargetEx("_rt_shadowdepthtexture_0",-99,-99,999,0,0,0,9999)
    CreateMaterial("depth","DepthWrite",{}) render.GetResolvedFullFrameDepth() render.SetRenderTargetEx(2)
    cv.mat_dxlevel:SetString("95") eq(cv.mat_dxlevel.value,"95")
    DrawBloom() halo.Render() eq(postCalls,2)
    eq(#guard.blocked,0) eq(#guard.errors,0)
elseif scenario:find("^r8_") then
    local context={eq=eq,texture=texture,material=material,guard=guard,cv=cv,vmtFiles=vmtFiles,rtCalls=rtCalls,
        created=created,mats=mats,messages=messages,errorReports=errorReports,rtStack=rtStack,
        nativeMaterials=nativeMaterials,materialRequests=materialRequests,
        nativeMaterial=beforeLoad,guardSource=source,
        clock=measuredClock,
        projectedMeta=projectedMeta,entityMeta=entityMeta,beforeCall=beforeCall,changes=changes,timers=timers,
        ownedFunction=ownedFunction,
        failAllocator=function()allocatorFails=true end,
        stats=function()return {quad=quadCalls,copy=copyCalls,surface=surfaceDraws,mutation=mutationCalls,
            clear=clearCalls,entity=entityChanges,updates=ptUpdates,shadows=ptShadows,views=viewCalls,
            fallback=fallbackRTCalls,rtEx=rtExCalls,camera=cameraDepth,currentRT=currentRT,
            gameReads=gameReads,archiveProbes=archiveProbes,shaderQueries=shaderQueries,stringQueries=stringQueries}end}
    dofile("tools/tests/render_guard_addon_replays.lua")(scenario,context)
else error("unknown scenario "..tostring(scenario)) end
print("PASS "..scenario)
