-- Original draw-boundary fixtures. No Workshop code or game is loaded.
return function(ctx, scenario)
    local eq = ctx.eq
    local submitted, built, vertices, ends = 0, 0, 0, 0
    local writes = {color=true, alpha=true, depth=true, stencil=false}
    local overrides = {}
    local function write(key)
        return function(enabled, value)
            overrides[key] = {enabled, value}
            writes[key] = not enabled or value
        end
    end
    render.OverrideColorWriteEnable = write("color")
    render.OverrideAlphaWriteEnable = write("alpha")
    render.OverrideDepthEnable = write("depth")
    render.SetStencilEnable = function(enabled) writes.stencil = enabled end
    local function draw()
        if writes.color or writes.alpha or writes.depth or writes.stencil then submitted = submitted + 1 end
        return "draw", nil, 3
    end
    local meshMeta = {Draw=draw, DrawSkinned=draw, BuildFromTriangles=function() built=built+1 end}
    local instance = setmetatable({}, {__index=meshMeta})
    local emitter, particle, panel = {Draw=draw}, {Render=draw}, {PaintManual=draw, PaintAt=draw}
    local metas = {IMesh=meshMeta, CLuaEmitter=emitter, CNewParticleEffect=particle, Panel=panel}
    local meta = FindMetaTable
    FindMetaTable = function(name) return metas[name] or meta(name) end
    ctx.entity.DrawModel = draw
    local modelReads = 0
    ctx.entity.GetModel = function(self) modelReads=modelReads+1 return self.model or "models/fixture.mdl" end
    I18_NATIVE_PREVIEW = draw
    render.Model = assert(loadstring([[return function(data, ent)
        if ent then ent:DrawModel() else I18_NATIVE_PREVIEW() end
    end]], "@lua/includes/extensions/client/render.lua"))()
    render.RenderView, render.RenderHUD, render.RenderFlashlights = draw, draw, draw
    render.ModelMaterialOverride = render.MaterialOverride
    render.MaterialOverrideByIndex = function() end
    for _, name in ipairs({"DrawBox","DrawSphere","DrawBeam","DrawWireframeBox","DrawWireframeSphere","DrawLine"}) do
        render[name] = draw
    end
    for _,name in ipairs({"DrawRect","DrawText","DrawCircle","DrawLine","DrawOutlinedRect","DrawTexturedRect"}) do
        surface[name] = draw
    end
    local beam, builder, failEnd
    function render.StartBeam() assert(not beam) beam=true end
    function render.AddBeam() assert(beam, "no open beam") end
    function render.EndBeam() assert(beam) beam=nil return draw() end
    function mesh.Begin(first) assert(not builder, "builder already open") builder=first end
    function mesh.Position() assert(builder, "no open native builder") vertices=vertices+1 end
    function mesh.AdvanceVertex() assert(builder) end
    local nativePosition, nativeAdvance = mesh.Position, mesh.AdvanceVertex
    function mesh.End()
        assert(builder)
        local retained = builder == instance
        builder=nil
        ends=ends+1
        if failEnd then error("native End failed") end
        if retained then built=built+1 else return draw() end
    end
    local function batch(first)
        if first then mesh.Begin(first, 4, 1) else mesh.Begin(4, 1) end
        mesh.Position() mesh.AdvanceVertex() mesh.End()
    end
    local function from(path, body)
        return assert(loadstring("return function(...) " .. body .. " end", "@" .. path))()
    end
    local folder = "addons/fixture-weather/lua/weather/"
    local bind = from(folder .. "materials.lua", "render.SetMaterial(...)")
    local named = "Workshop weather fixture"
    engine = {GetAddons=function() return {{title=named,wsid="1001",mounted=true}} end}
    local exists = file.Exists
    file.Exists=function(path,realm)
        if realm == named then return path:sub(1,12) == "lua/weather/" end
        if realm == "GAME" then return path=="shaders/fxc/fixture.vcs" end
        return exists and exists(path,realm) or false
    end
    local rawExists=file.Exists
    local mode="rtx"
    NATIVELOADER_SKY={ownsSkyDraws=function() return mode=="rtx" end}
    local earlyBody=from(folder.."early.lua","I18_EARLY()")
    hook.Add("PostDraw2DSkyBox","early",earlyBody)
    if scenario:find("dlib_late$") then ctx.dlib(hook) end
    if scenario:find("ulib_late$") then ctx.ulib(hook) end
    if scenario=="i18_bench" then
        -- A native call with an observable output prevents LuaJIT from folding the draw loop.
        local ffi=require("ffi")
        if ffi.os=="Windows" then
            local k=ffi.load("kernel32")
            local counter=ffi.new("int64_t[1]")
            meshMeta.Draw=function() k.QueryPerformanceCounter(counter) end
            ctx.entity.DrawModel=meshMeta.Draw
        end
    end
    local rawDraw, rawModel = meshMeta.Draw, ctx.entity.DrawModel
    return function(guard)
        if scenario=="i18_bench" then
            render.SetMaterial(Material("ordinary"))
            local function measure(fn, self, n)
                local t=ctx.clock()
                for i=1,n do fn(self) end
                return (ctx.clock()-t)*1e9/n
            end
            local methods = {
                {"IMesh.Draw", instance, rawDraw, instance.Draw},
                {"Entity.DrawModel", ctx.entity, rawModel, ctx.entity.DrawModel},
            }
            local before={ctx.reads()}
            for _,modeName in ipairs({"JIT", "interpreter"}) do
                for _,method in ipairs(methods) do
                    local name, self, raw, guarded = unpack(method)
                    if modeName=="interpreter" then jit.off(measure,true) jit.off(guarded,true) jit.off(raw,true) end
                    measure(raw,self,10000) measure(guarded,self,10000)
                    local delta, base, current={},{},{}
                    for i=1,11 do
                        if i%2==0 then current[i]=measure(guarded,self,500000) base[i]=measure(raw,self,500000)
                        else base[i]=measure(raw,self,500000) current[i]=measure(guarded,self,500000) end
                        delta[i]=current[i]-base[i]
                    end
                    table.sort(delta) table.sort(base) table.sort(current)
                    print(string.format("I18_BENCH %s %s raw=%.3f guarded=%.3f paired_delta=%.3f ns/draw, 11 x 500000 pairs",
                        name,modeName,base[6],current[6],delta[6]))
                end
            end
            local after={ctx.reads()}
            for i=1,#before do eq(before[i],after[i],"normal draw did policy work") end
            return
        end
        if scenario=="i18_notice_cap" then
            local m=CreateMaterial("unsupported","screenspace_general",{})
            engine.GetAddons=function() return {
                {mounted=true,title="Floating A",file="addons/float-a.gma",wsid="0"},
                {mounted=true,title="Floating B",file="addons/float-b.gma",wsid="0"},
            } end
            for _,name in ipairs({"float-a","float-b"}) do
                from("addons/"..name.."/lua/fixture/draw.lua","render.SetMaterial(...)")(m)
                instance:Draw()
            end
            eq(#guard.omissions,2,"distinct floating archives with no Workshop ID")
            for i=1,140 do
                from("addons/pack"..i.."/lua/pack"..i.."/draw.lua","render.SetMaterial(...)")(m)
                instance:Draw()
            end
            eq(submitted,0) eq(#guard.omissions,128,"bounded even across distinct add-ons")
            return
        end
        if scenario=="i18_domains" then
            local bad = CreateMaterial("domain_custom","screenspace_general",{})
            bind(bad)
            ctx.entity:DrawModel()
            render.Model({},ctx.entity)
            render.RenderView({})
            emitter:Draw() particle:Render()
            panel:PaintManual() panel:PaintAt()
            render.RenderHUD() render.RenderFlashlights()
            render.DrawLine() render.DrawWireframeBox() render.DrawWireframeSphere()
            surface.DrawRect() surface.DrawText() surface.DrawTexturedRect()
            eq(submitted,15,"independent draws still reach native")
            eq(modelReads,0,"a SetMaterial refusal must not inspect a scripted entity")
            instance:Draw() instance:DrawSkinned({}) render.DrawBox() render.DrawSphere() render.DrawBeam()
            eq(submitted,15,"current-material geometry omitted")
            surface.SetMaterial(bad)
            surface.DrawTexturedRect()
            eq(submitted,15,"textured surface draw omitted")
            surface.DrawRect() surface.DrawOutlinedRect() surface.DrawCircle() surface.DrawLine() surface.DrawText()
            eq(submitted,20,"plain surface calls have their own inputs")
            bind(Material("ordinary"))
            render.MaterialOverride(bad)
            instance:Draw() render.DrawBox() ctx.entity:DrawModel() render.Model({},ctx.entity)
            eq(submitted,22,"studio override does not own mesh geometry")
            I18_ENTITY, I18_PANEL, I18_MESH = ctx.entity, panel, instance
            local trusted = from("lua/mmdhl/client.lua", [[
                I18_ENTITY:DrawModel() render.Model({},I18_ENTITY) render.RenderView({})
                I18_PANEL:PaintManual() I18_MESH:Draw() surface.DrawTexturedRect()
            ]])
            bind(bad)
            trusted()
            eq(submitted,28,"bundled calls across live material, model and surface refusals")
            instance:Draw() ctx.entity:DrawModel() surface.DrawTexturedRect()
            eq(submitted,28,"trusted pass did not release another caller's refusal")
            render.MaterialOverride(nil)
            render.MaterialOverrideByIndex(2,bad)
            ctx.entity:DrawModel() eq(submitted,28)
            render.MaterialOverrideByIndex(nil)
            ctx.entity:DrawModel() eq(submitted,29)
            bind(Material("ordinary"))
            local brush = setmetatable({model="*4"},{__index=ctx.entity})
            render.BrushMaterialOverride(bad)
            brush:DrawModel() render.Model({model="*4"},brush)
            render.Model({model="maps/fixture.bsp"})
            eq(submitted,29,"inline brush draws consume the brush override")
            ctx.entity:DrawModel() render.RenderView({}) instance:Draw() eq(submitted,32)
            render.BrushMaterialOverride(nil)
            render.MaterialOverride(bad)
            brush:DrawModel() eq(submitted,33,"studio refusal leaves the BSP brush draw alone")
            render.MaterialOverride(nil)
            render.WorldMaterialOverride(bad)
            render.RenderView({}) instance:Draw() ctx.entity:DrawModel() brush:DrawModel()
            eq(submitted,37,"world-leaf override cannot cancel the rest of a view")
            render.WorldMaterialOverride(nil)
            I18_FOREIGN_MODEL_BIND = from(folder.."model.lua","render.MaterialOverride(...)")
            I18_BAD = bad
            hook.Add("HUDPaint","bundled-tail",from("lua/mmdhl/client.lua",
                "I18_FOREIGN_MODEL_BIND(I18_BAD) return I18_ENTITY:DrawModel()"))
            hook.Call("HUDPaint")
            eq(submitted,38,"bundled registered callback can tail-call its model draw")
            local function logged(fragment)
                for _,line in ipairs(ctx.messages) do if line:find(fragment,1,true) then return true end end
            end
            for _,api in ipairs({"render.SetMaterial","surface.SetMaterial","render.MaterialOverride","render.MaterialOverrideByIndex"}) do
                assert(logged("[nativeloader] RTX guard: "..api..":"),api.." bind diagnostic")
            end
            assert(logged("[nativeloader] RTX compatibility:"),"first-draw notice")
            return
        end
        if scenario:find("^i18_scope_") then
            if scenario=="i18_scope_dlib" then ctx.dlib(hook) end
            if scenario=="i18_scope_ulib" then ctx.ulib(hook) end
            hook.Call("OnGamemodeLoaded")
            local owned = scenario:find("_late$") and ctx.owned or function(fn) return fn end
            local bad, good = CreateMaterial("callback_custom","screenspace_general",{}), Material("ordinary")
            local childRebind, fail
            hook.Add("PreDrawEffects","child",owned(function()
                instance:Draw()
                if childRebind then render.SetMaterial(good) end
            end))
            hook.Add("HUDPaint","first",owned(function()
                render.SetMaterial(bad)
                render.MaterialOverrideByIndex(1,bad)
                instance:Draw() ctx.entity:DrawModel()
                hook.Call("PreDrawEffects")
                instance:Draw() ctx.entity:DrawModel()
                if fail then error("fixture render error") end
            end))
            hook.Add("PostRender","second",owned(function() instance:Draw() ctx.entity:DrawModel() end))
            hook.Call("HUDPaint")
            eq(submitted,1,"only the child drew; parent's untouched bind resumed")
            hook.Call("PostRender")
            eq(submitted,3,"same-frame sibling inherits no refusal")
            childRebind,fail = true,true
            hook.Call("HUDPaint")
            eq(submitted,5,"child's successful rebind released old material only")
            hook.Call("PostRender")
            eq(submitted,7,"failed callback leaked no refusal")
            hook.Add("PreDrawHUD","surface-and-model",owned(function()
                surface.SetMaterial(bad)
                render.MaterialOverride(bad)
                surface.DrawTexturedRect() ctx.entity:DrawModel()
            end))
            hook.Call("PreDrawHUD")
            eq(submitted,7)
            surface.DrawTexturedRect() ctx.entity:DrawModel()
            eq(submitted,9,"surface and studio refusals also ended at callback return")
            return
        end
        if scenario=="i18_cpu_exception" then
            DynSnow = {Version="r55"}
            local fallback = CreateMaterial("dsnow10_fallback_mat","UnlitGeneric",{["$basetexture"]="vgui/white"})
            local other = CreateMaterial("another_white","UnlitGeneric",{["$basetexture"]="vgui/white"})
            local source = "addons/snow-fixture/lua/dynsnow/cl_snowmesh.lua"
            I18_MESH = instance
            local snow = from(source,"I18_MESH:Draw()")
            local elsewhere = from("lua/other/cl_snowmesh.lua","I18_MESH:Draw()")
            eq(guard.QueryCapability("material-bind",fallback),true)
            eq(render.SetMaterial(fallback),fallback,"ordinary engine material bound intact")
            snow() snow() eq(submitted,0)
            eq(#guard.omissions,1) eq(guard.omissions[1].kind,"snow")
            assert(guard.omissions[1].message:find("faces down",1,true))
            elsewhere() render.DrawBox() eq(submitted,2,"other source and primitive kept")
            render.SetMaterial(other) snow() eq(submitted,3,"other material kept")
            render.SetMaterial(Material("!dsnow10_fallback_mat"))
            snow() eq(submitted,3,"another wrapper for the same named material")
            render.SetMaterial(fallback)
            DynSnow.Version="r56" snow() eq(submitted,4,"version must match at draw")
            DynSnow.Version="r55" ctx.cv.nativeloader_guard:SetString("0")
            snow() eq(submitted,5,"off switch delegates")
            return
        end
        if scenario=="i18_draws" then
            local custom=CreateMaterial("i18_custom","screenspace_general",{["$pixshader"]="fixture"})
            custom.shader="Wireframe_DX6" -- The engine may report a fallback for the original program request.
            local normal=Material("ordinary")
            eq(guard.QueryCapability("custom-shader-programs"),false)
            eq(guard.QueryCapability("material-bind",custom),false)
            eq(guard.QueryCapability("material-bind",normal),true)
            eq(guard.QueryCapability("material-bind","not a material"),nil)
            eq(guard.QueryCapability("future"),nil)
            eq(file.Exists,rawExists) assert(file.Exists("shaders/fxc/fixture.vcs","GAME"))
            eq(custom:GetShader(),"Wireframe_DX6") eq(custom:IsError(),false)
            eq(mesh.Position,nativePosition) eq(mesh.AdvanceVertex,nativeAdvance)
            local alias=instance.Draw
            bind(custom)
            eq(#guard.omissions,0,"binding alone drew nothing")
            alias(instance) instance:DrawSkinned({}) render.DrawBox() render.DrawSphere()
            render.DrawBeam()
            eq(submitted,0)
            eq(#guard.omissions,1) eq(guard.omissions[1].addon,named)
            render.OverrideColorWriteEnable(true,true)
            render.OverrideAlphaWriteEnable(true,false)
            render.OverrideDepthEnable(true,true)
            render.SetStencilEnable(true)
            batch(nil) batch(instance) instance:BuildFromTriangles({})
            eq(built,2) eq(vertices,2) eq(ends,2) eq(submitted,0)
            render.StartBeam(2) render.AddBeam() render.EndBeam()
            eq(submitted,0) eq(writes.stencil,true)
            eq(overrides.color[2],true) eq(overrides.alpha[2],false) eq(overrides.depth[2],true)
            failEnd=true
            assert(not pcall(batch))
            failEnd=false
            eq(writes.stencil,true) eq(writes.depth,true) eq(writes.color,true)
            assert(not pcall(mesh.Position),"native builder errors preserved")
            bind(normal)
            local a,b,c=instance:Draw() eq(a,"draw") eq(b,nil) eq(c,3)
            for _,slot in ipairs({"MaterialOverride","ModelMaterialOverride"}) do
                render[slot](custom) ctx.entity:DrawModel() render.Model({})
                eq(submitted,1) render[slot](nil)
            end
            render.MaterialOverrideByIndex(0,custom) render.MaterialOverrideByIndex(1,custom)
            render.MaterialOverrideByIndex(0,nil) ctx.entity:DrawModel() eq(submitted,1)
            render.MaterialOverrideByIndex() ctx.entity:DrawModel() eq(submitted,2)
            bind(custom) render.SetColorMaterialIgnoreZ() render.DrawBox() eq(submitted,3)
            bind(custom) ctx.tick() instance:Draw() eq(submitted,4,"expired binding")
            bind(custom) hook.Call("PreRender") instance:Draw() eq(submitted,4,"second PreRender in the same frame")
            ctx.tick() hook.Call("PreRender") instance:Draw() eq(submitted,5,"frame boundary")
            bind(custom) ctx.cv.nativeloader_guard:SetString("0") batch(nil) instance:Draw() eq(submitted,7)
            ctx.cv.nativeloader_guard:SetString("1")
            bind(normal) mesh.Begin(4,1) mesh.Position() bind(custom) mesh.End() eq(submitted,7,"late refusal")
            render.MaterialOverrideByIndex(3,custom)
            bind(normal) render.MaterialOverride(normal) ctx.entity:DrawModel() eq(submitted,8,"studio override wins")
            render.MaterialOverride(nil) ctx.entity:DrawModel() eq(submitted,8,"indexed refusal resumes")
            render.MaterialOverrideByIndex(3,nil)
            bind(custom) assert(not pcall(render.SetMaterial,{})) instance:Draw() eq(submitted,8,"failed rebind")
            ctx.tick() bind(custom) instance:Draw() eq(submitted,8,"fresh refusal at new frame")
            mesh.Begin(4,1) mesh.Position() bind(normal) mesh.End()
            eq(submitted,8,"batch opened with refused material")
            eq(guard.QueryCapability("material-bind",custom),false)
            return
        end
        if scenario=="i18_dlib" then ctx.dlib(hook) end
        if scenario=="i18_ulib" then ctx.ulib(hook) end
        hook.Call("OnGamemodeLoaded")
        local side, trusted, fog=0,0,0
        I18_EARLY=function() side=side+1 instance:Draw() end
        I18_SKY=function()
            side=side+1
            cam.Start3D() render.SetMaterial(Material("sky dome"))
            batch(nil) batch(instance) instance:Draw() render.DrawSphere() surface.DrawRect()
            ctx.entity:DrawModel() cam.End3D()
        end
        I18_OWN=function() trusted=trusted+1 instance:Draw() end
        I18_FOG=function() fog=fog+1 return true end
        local function add(event,id,path,body) hook.Add(event,id,from(path,body)) end
        add("SetupWorldFog","weather",folder.."fog.lua","return I18_FOG()")
        local skyFn=from(folder.."sky.lua","I18_SKY()")
        local timerFn=from("lua/nlloadaccel/load_callbacks.lua","I18_TIMED_SKY()")
        I18_TIMED_SKY=skyFn
        guard.timed[timerFn]=skyFn
        hook.Add("PreDrawSkyBox","weather",timerFn)
        add("PostDrawSkyBox","weather",folder.."finish.lua","I18_SKY()")
        add("PostDrawSkyBox","portal","lua/autorun/client/cl_render_core.lua","I18_OWN()")
        add("PreDrawSkyBox","tracking","lua/remixlua/cl/customrender/render_core.lua","I18_OWN()")
        hook.Call("PostDraw2DSkyBox") hook.Call("PreDrawSkyBox") hook.Call("PostDrawSkyBox")
        eq(hook.Call("SetupWorldFog"),true) eq(fog,1) eq(side,3) eq(trusted,2) eq(submitted,2)
        eq(built,2) eq(#guard.omissions,1) eq(guard.omissions[1].addon,named)
        local notices=0
        for _,s in ipairs(ctx.messages) do if s:find("RTX compatibility:",1,true) then notices=notices+1 end end
        eq(notices,1)
        for _,own in ipairs({"map","addon"}) do
            mode=own
            local n=submitted
            hook.Call("PreDrawSkyBox") eq(submitted-n,6,"map/add-on sky draws")
        end
        mode="rtx" ctx.cv.nativeloader_guard:SetString("0")
        local n=submitted
        hook.Call("PostDraw2DSkyBox") eq(submitted,n+1)
        ctx.cv.nativeloader_guard:SetString("1")
        hook.Remove("PostDraw2DSkyBox","early")
        local inner=from("lua/remixlua/cl/customrender/render_core.lua","I18_OWN()")
        hook.Add("PostDrawSkyBox","nested-trusted",inner)
        I18_NEST=function()
            local prev=submitted
            hook.Call("PostDrawSkyBox")
            eq(submitted-prev,2,"bundled callbacks nested inside a foreign sky")
            instance:Draw()
            eq(submitted-prev,2,"foreign scope resumed")
            return false,"original result"
        end
        add("PostDraw2DSkyBox","outer",folder.."outer.lua","return I18_NEST()")
        local answer,extra=hook.Call("PostDraw2DSkyBox")
        eq(answer,false) eq(extra,"original result")
        hook.Remove("PostDraw2DSkyBox","outer")
        add("PostDraw2DSkyBox","error",folder.."throw.lua","error('sky error')")
        assert(not pcall(hook.Call,"PostDraw2DSkyBox"))
        n=submitted
        instance:Draw() eq(submitted,n+1,"sky error leaked into world")
        hook.Remove("PostDraw2DSkyBox","error")
        GAMEMODE={PostDraw2DSkyBox=from(folder.."gamemode.lua","I18_EARLY() return true,42")}
        hook.Call("OnReloaded")
        n=submitted
        local yes,value=hook.Call("PostDraw2DSkyBox",GAMEMODE)
        eq(yes,true) eq(value,42) eq(submitted,n,"gamemode sky method")
    end
end
