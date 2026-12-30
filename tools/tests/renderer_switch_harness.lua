-- Drive the production controller with a queued renderer. Only present() can acknowledge a request.
-- Usage: luajit <this> <controller> <scenario> [<probe of tools/qa> [<fault>]]. The scenarios, what the doubles refuse and
-- the faults are in the adjacent .md.
local script, scenario, probe, fault = arg[1], arg[2], arg[3], arg[4]
local function case(prefix) return scenario:match("^" .. prefix) ~= nil end
local agencyCase, tagsCase, mapCase, serverCase = case("agency"), case("tags"), case("remaster"), case("server")
-- The home page chose Source before the map started.
local launch = case("launch") or scenario == "remaster-launch" or scenario == "remaster-stuck" or scenario == "server-launch"
local profiles = scenario == "profiles" or scenario == "msaa" or launch or mapCase or serverCase or scenario == "next-map" or
    scenario == "probe"
local hasShaders = profiles or agencyCase or tagsCase or scenario == "sm3" or scenario == "guard-light" or scenario == "reversed" or scenario == "reenter" or
    scenario == "turnaround" or scenario == "timings" or scenario == "dx9" or scenario == "leaving" or case("writes") or
    scenario == "new-game" or scenario == "freeze-click" or case("card") or scenario == "covered" or scenario == "taken"

---------------------------------------------------------------- the game

-- What the game does not let client Lua send to the console: the picture's part of the list in its client.dll (public
-- build 27128702). The dev and x86-64 builds have the same names.
local REFUSED = {}
for name in ([[mat_antialias mat_aaquality mat_picmip mat_trilinear mat_forceaniso mat_hdr_level mat_dxlevel mat_vsync
    mat_colorcorrection mat_disable_d3d9ex mat_reducefillrate mat_reduceparticles mat_viewportscale mat_viewportupscale
    mat_setvideomode mat_savechanges mat_supportflashlight mat_monitorgamma r_waterforceexpensive
    r_waterforcereflectentities r_shadowrendertotexture r_rootlod r_worldlights r_teeth mp_decals fps_max sv_cheats
    exec alias toggle incrementvar multvar connect lua_run lua_run_cl]]):gmatch("%S+") do REFUSED[name] = true end

-- For a change of one of these the game reads all its materials once more (materialsystem.dll, OverrideConfig): one more
-- freeze, and what Lua has set on a material since the switch is gone.
local RELOADING = { mat_specular = true, mat_bumpmap = true, mat_reducefillrate = true, mat_softwarelighting = true,
    r_flashlightdepthtexture = true, r_waterforceexpensive = true }

-- now is RealTime, cur CurTime: both stand still for the length of a frame. A material reload stops the game for FREEZE
-- seconds, which only the first one counts, from the next frame on.
local FREEZE = 6
local now, cur, frame, started, lag = 0, 0, 0, false, 0
local calls, reads, syncs, reloads, sent = 0, 0, 0, 0, 0
local hooks, walking, commands, callbacks, variables, timers = {}, {}, {}, {}, {}, {}
local events, selected, pending = {}, {}, {}
-- What Lua has written on the materials, and all of it with who wrote it: "traced" is a file made for path tracing.
local materials, written, rewritten, rewrites = {}, {}, true, 0
local function write(key, text, by) materials[key], written[key] = text, { text = text, by = by } end
-- The runtime's own state outlives the Lua of a map.
local native = { active = false, requested = false, preferred = launch or scenario == "map", source = false, submitted = false }
local observed = scenario ~= "dx9" and fault ~= "dx9"
local poster, profile, options
local presentationPeriod, shaderPeriod, awaitingReturn = 1, 1, false
local changedAt, changedFrame = -math.huge, -math.huge -- the last change of the visibility or of the materials
local level, single, host = "gm_flatgrass", not serverCase, scenario == "server-host"

local function variable(key, text, engine)
    local cv = { value = text }
    variables[key] = cv
    function cv:GetString() return self.value end
    function cv:GetInt() return tonumber(self.value) end
    function cv:SetInt(n) self:SetString(tostring(n)) end
    function cv:GetBool() return self.value == "1" end
    function cv:SetString(s)
        assert(not engine, "console command required")
        if self.value == s then return end
        self.value = s
        if callbacks[key] then callbacks[key]() end
    end
    function cv:SetBool(b) self:SetString(b and "1" or "0") end
    return cv
end
function CreateClientConVar(key, default, save, userinfo)
    if profiles and key:find("^nativeloader_source_") then
        assert(default == "0" and save and not userinfo)
    else
        assert(key == "nativeloader_rtx" and default == "1" and not save and not userinfo)
    end
    return variables[key] or variable(key, default)
end
function GetConVar(key) return variables[key] end
function RealTime() return now end
function CurTime() return cur end
function FrameNumber() return frame end
function IsValid(x) return x ~= nil end
function LocalPlayer() return { IsListenServerHost = function() return host end } end
function NativeLoaderRTXStart() return scenario ~= "vanilla" end
function RTX_SyncPatches() syncs = syncs + 1 end
local messages = 0
function MsgN() messages = messages + 1 end
game = { SinglePlayer = function() return single end, GetMap = function() return level end }
-- GMod's New Game screen turns sv_cheats off: these are back at their defaults then, and the console refuses them.
local CHEATS = { r_novis = "0", r_lightinterp = "5", mat_softwareskin = "0", r_dynamiclighting = "1" }
function RunConsoleCommand(key, text)
    assert(scenario ~= "new-game" or not CHEATS[key], key .. " without cheats")
    if REFUSED[key] then error("RunConsoleCommand: Command is blocked! (" .. key .. ")", 2) end
    assert(not RELOADING[key], key .. " reloads all materials once more")
    assert(scenario ~= "guard-light" or key ~= "r_radiosity", "the light of all props computed once more")
    assert(variables[key] and type(text) == "string", key)
    if key == "r_shadows" and text == "1" and variables.r_shadows.value ~= "1" then
        assert(now - changedAt >= 0.55 and frame - changedFrame >= 4, "shadows in the wake of another change")
    end
    sent = sent + 1
    pending[#pending + 1] = { key, text }
end
-- As the game's hook library: it walks a table, so a hook added to an event while that event runs may break the walk.
local playing = false -- between a map's start and its end
local function walk(event, ...)
    walking[event] = true
    playing = (playing or event == "InitPostEntity") and event ~= "ShutDown"
    for _, fn in pairs(hooks[event] or {}) do fn(...) end
    walking[event] = nil
end
hook = {
    Add = function(event, id, fn)
        assert(type(fn) == "function")
        hooks[event] = hooks[event] or {}
        assert(not walking[event] or hooks[event][id], "a hook was added to " .. event .. " while it ran")
        hooks[event][id] = fn
    end,
    Remove = function(event, id) if hooks[event] then hooks[event][id] = nil end end,
    GetTable = function() return hooks end,
    Run = function(event, traced)
        if event == "NativeLoaderShaderChanged" then
            assert(hasShaders and native.source == traced and native.active)
            selected[#selected + 1] = traced and "sm3" or "fixed"
            if traced then changedAt, changedFrame = now, frame end
        else
            assert(event == "NativeLoaderRendererChanged" and traced ~= NativeLoaderRasterActive)
            if traced then awaitingReturn = true else changedAt, changedFrame = now, frame end
            events[#events + 1] = traced and "rtx" or "source"
        end
        walk(event, traced)
    end
}
cvars = { AddChangeCallback = function(name, fn) callbacks[name] = fn end }
concommand = { Add = function(name, fn) commands[name] = fn end }
-- Timers count game time, and Pause does not say whether it worked.
timer = {
    Create = function(id, delay, repeats, fn) timers[id] = { at = cur + delay, delay = delay, left = repeats, fn = fn } end,
    Simple = function(delay, fn) timers[fn] = { at = cur + delay, delay = delay, left = 1, fn = fn } end,
    Remove = function(id) timers[id] = nil end,
    TimeLeft = function(id)
        local t = timers[id]
        if t then return t.held and -t.held or t.at - cur end
    end,
    Pause = function(id)
        local t = timers[id]
        assert(t and not t.held, "paused a timer that does not run")
        t.held = t.at - cur
        if scenario ~= "tags" then return true end
    end,
    UnPause = function(id)
        local t = timers[id]
        assert(t and t.held, "released a timer that runs")
        t.at, t.held = cur + t.held, nil
        return true
    end
}
local function runTimers()
    local due = {}
    for id, t in pairs(timers) do if not t.held and cur >= t.at then due[#due + 1] = id end end
    for _, id in ipairs(due) do
        local t = timers[id]
        if t and t.left == 1 then timers[id] = nil elseif t then t.at, t.left = cur + t.delay, math.max(t.left - 1, 0) end
        if t then t.fn() end
    end
end

-- The render guard writes the values again (_nativeloader_material_writes.lua, which has tests of its own).
if scenario ~= "writes-older" and fault ~= "writes" then
    NativeLoaderRenderGuard = { ReplayMaterials = function(traced)
        assert(native.source == not traced, "the values of the other renderer")
        assert(not rewritten, "written again without a reload")
        assert(not walking.ShutDown, "a material was changed while the map closed")
        rewritten, rewrites = true, rewrites + 1
        for key, item in pairs(written) do
            if traced or item.by ~= "traced" then materials[key] = item.text end
        end
        if scenario == "writes-error" then error("a material is gone") end
        if fault ~= "stale" or not NativeLoaderRenderGuard.materialWrites then
            NativeLoaderRenderGuard.materialWrites = { failed = 0 }
        end
    end }
end
file = { Read = function(name, where)
    assert(name == "native-loader/status.json" and where == "DATA")
    if scenario == "card-none" then return nil end
    return '{"activation":{"gpu_vendors":[' .. (scenario == "card-other" and "4098,32902" or "32902,4318") .. '],"x":4318}}'
end }

---------------------------------------------------------------- the native module

nlengineguard = {
    PosterStatus = function() if poster then return { state = poster } end end,
    RasterV1 = function(target, leaving)
        if target == nil then
            reads = reads + 1
        else
            assert(type(target) == "boolean")
            assert(started or launch and target, "a renderer request before the map was ready")
            calls, native.requested = calls + 1, target and not leaving
            if not leaving then native.preferred = target end
        end
        local width, height = 0, 0
        if probe and native.active then width, height = 1280, 720 end
        return native.active, native.requested, width, height, "", "", native.preferred
    end
}
if profiles then
    options = { ready = true, upscaler = 1, frame_generation = 1 }
    RemixConfig = { GetUpscalingState = function() return options end }
    nlengineguard.SourceProfileV1 = function(up, grade, fg)
        profile = { value = 100 * up + 10 * grade + fg, writes = (profile and profile.writes or 0) + 1 }
        return true
    end
end
if hasShaders then
    nlengineguard.SourceShadersV1 = function(want)
        if want then
            assert(native.active and native.requested and NativeLoaderRasterActive, "Source materials outside the raster view")
        end
        if want ~= nil then native.submitted = want end
        return native.source, native.source and observed
    end
end
if scenario == "old" then nlengineguard.RasterV1 = nil end

---------------------------------------------------------------- the session

local originals = {
    r_3dsky = "0", r_shadows = "0", r_novis = "1", r_radiosity = "2", r_lightinterp = "0",
    rtx_show_3dsky_warning = "1", rtx_patch_vis_pas = "1", rtx_patch_forcenovis = "0",
    rtx_patch_frustumcull_engine = "1", rtx_patch_cullnode = "0",
    r_WaterDrawReflection = "0", r_WaterDrawRefraction = "0", r_waterforceexpensive = "0",
    mat_softwareskin = "1", mat_disable_bloom = "1", mat_bumpmap = "1", mat_fastnobump = "0",
    mat_specular = "1", r_unloadlightmaps = "0", mat_dxlevel = "90", mat_antialias = "0", mat_aaquality = "0",
    r_forcehwlight = "0", sv_cheats = "0", r_drawmodeldecals = "0", r_dynamiclighting = "0", r_flashlightdepthtexture = "0",
    r_fastzreject = "0"
}
if scenario == "own" then
    originals.r_3dsky, originals.r_shadows, originals.r_novis = "1", "1", "0"
    originals.rtx_show_3dsky_warning = "0"
end
if scenario == "new-game" then for name, default in pairs(CHEATS) do originals[name] = default end end
if scenario == "msaa" then originals.mat_antialias, originals.mat_aaquality = "4", "2" end
for k, v in pairs(originals) do variable(k, v, k:sub(1, 4) ~= "rtx_") end

-- What a remaster of the project does (28 of them read on 28 December 2026): it enforces its engine settings before every
-- frame, starts three seconds after the map and binds textures then. In stock mode it leaves out its settings, and its
-- timers take back what they had stripped. Its mirrors do not know that mode.
local function remasterOf(name, map, binder)
    local R = { map = map, scopedSaved = {}, tag = 0, settings = 0, log = {}, sprites = "shown" }
    _G[name] = R
    function R.ApplyEngineSettings()
        if R.stock then return end
        variables.r_3dsky.value, variables.rtx_patch_vis_pas.value = "0", "1"
    end
    function R.RestoreEngineSettings() error("the remaster owns its saved settings") end
    R[binder] = function(on)
        if binder == "ApplyTags" then assert(on == true, "the original textures were bound") end
        assert(not native.source, "bound its textures to the native materials")
        R.tag = R.tag + 1
        write("tag", "tag", "traced")
    end
    function R.ApplySettings()
        if R.stock then return end
        R.settings, R.log[#R.log + 1] = R.settings + 1, "ApplySettings"
    end
    function R.HideSprites(on) R.sprites, R.log[#R.log + 1] = on and "hidden" or "shown", "HideSprites" end
    if binder == "ApplyTags" then
        function R.NoDraw(on) assert(on and R.stock ~= true) write("cards", "hidden", "traced") end
        -- One that each tick of its timer does or undoes, by the mode it is in.
        local function either(key, text, own)
            return function(on)
                local stripped = on and not R.stock
                if (materials[key] == text) ~= stripped then write(key, stripped and text or own, "traced") end
                R.log[#R.log + 1] = key
            end
        end
        R.StripDetails, R.OpaqueMaterials = either("details", "none", "its own"), either("opaque", "set", "its own")
        -- The RTX fixes give a solid colour a texture of theirs, and this puts the map's own back.
        function R.KeepMapTextures()
            assert(not R.stock, "looks after the map's textures while Source draws")
            assert(native.source == false and walking.PostRender or not R.started, "asked for materials in the middle of a frame")
            if materials.solid ~= "the fixer's" then return 0 end
            write("solid", "the map's", "traced")
            return 1
        end
    else
        function R.SyncTagCategories() R.log[#R.log + 1] = "SyncTagCategories" end
    end
    function R.Start()
        R.HideSprites(true)
        R[binder](true)
        if R.NoDraw then
            R.NoDraw(true) R.StripDetails(true) R.OpaqueMaterials(true) R.KeepMapTextures()
            timer.Create(name .. "_Categories", 2, 0, function() R.StripDetails(true) R.OpaqueMaterials(true) end)
        end
        R.started = true
        R.ApplySettings()
        hook.Add("PreDrawTranslucentRenderables", name .. "_Mirrors", function() R.drawn = frame end)
        -- Without its settings a remaster takes the sky for its own and adds a second sun.
        R.sun = R.settings > 0 and "the atmosphere's" or "a second one"
        timer.Create(name .. "_Settings", 20, 3, function()
            R.ApplySettings()
            if binder == "BindTags" then R.BindTags(true) end
        end)
        timer.Create(name .. "_Sprites", 5, 24, function() R.HideSprites(true) end)
    end
    local enforce = R.ApplyEngineSettings
    if scenario == "remaster-early" or scenario == "remaster-launch" then
        -- The load accelerator measures the callbacks of a map's first seconds.
        enforce = function() return R.ApplyEngineSettings() end
        NativeLoaderRenderGuard.timed = { [enforce] = R.ApplyEngineSettings }
    end
    hook.Add("PreRender", name .. "_EngineSettings", enforce)
    if scenario ~= "remaster-stuck" then
        hook.Add("InitPostEntity", name .. "_Boot", function() timer.Simple(3, R.Start) end)
    end
    if R.KeepMapTextures then
        -- The fixes' material pipeline: once after the map's start, and through all materials again after every return.
        local function pipeline() timer.Simple(0.5, function() if not NativeLoaderRasterActive then materials.solid = "the fixer's" end end) end
        hook.Add("InitPostEntity", "RTXMaterialPipeline_Init", pipeline)
        hook.Add("NativeLoaderRendererChanged", "RTXMaterialPipeline_Refresh", function(traced) if traced then pipeline() end end)
    end
    return R
end
local remaster, initialStock
local tagCalls, syncCalls = 0, 0
if agencyCase then
    level = scenario == "agency-other" and "gm_construct" or "gm_csgoagency"
    if scenario == "agency-leave" then initialStock = false end
    if scenario == "agency-stock" then initialStock = true end
    remaster = {
        stock = initialStock, started = true,
        scopedSaved = {},
        ApplySettings = function()
            tagCalls = tagCalls + 1
            assert(not remaster.stock)
        end,
        RestoreEngineSettings = function() error("the remaster owns its saved settings") end,
        ApplyEngineSettings = function()
            if not remaster.stock and game.GetMap() == "gm_csgoagency" then
                variables.r_3dsky.value, variables.rtx_patch_vis_pas.value = "0", "1"
            end
        end,
    }
    AGRTX = remaster
    hook.Add("PreRender", "AGRTX_EngineSettings", remaster.ApplyEngineSettings)
elseif tagsCase then
    level = scenario == "tags-flat" and "gm_flatgrass" or "gm_construct"
    remaster = {
        map = level, started = true, tagData = {}, scopedSaved = {},
        ApplyEngineSettings = function()
            if not remaster.stock and scenario ~= "tags-unrelated" then
                variables.r_3dsky.value, variables.rtx_patch_vis_pas.value = "0", "1"
            end
        end,
        RestoreEngineSettings = function() error("unwound the whole map") end,
        BindTags = function() error("the render guard writes its textures again") end,
        ApplySettings = function(quiet)
            tagCalls = tagCalls + 1
            assert(quiet == true and not native.source and native.active and native.requested and not remaster.stock)
            if scenario == "tags-error" then error("missing asset") end
        end,
        SyncTagCategories = function() syncCalls = syncCalls + 1 end
    }
    CFRTX = remaster
    local fn = remaster.ApplyEngineSettings
    if scenario == "tags-unrelated" then
        hook.Add("PreRender", "Unrelated", fn)
        fn = function() end
    end
    hook.Add("PreRender", "CFRTX_EngineSettings", fn)
    if scenario ~= "tags-expired" then
        timer.Create("CFRTX_Settings", 3600, 1, function() error("the paused timer ran") end)
        if scenario == "tags-paused" then timers.CFRTX_Settings.held = 3600 end
    end
elseif mapCase then
    remaster = scenario == "remaster-tags" and remasterOf("GGRTX", "gm_gmall_2", "ApplyTags")
        or remasterOf("CFRTX", "gm_construct", "BindTags")
    level = remaster.map
end
---------------------------------------------------------------- running it

local function poll() return hooks.Think and hooks.Think.nativeloader_renderer ~= nil end
local function runCommands()
    local due = pending
    pending = {}
    for _, item in ipairs(due) do
        local key, s = item[1], item[2]
        if key == "r_3dsky" and s == "1" then assert(not GetConVar("rtx_show_3dsky_warning"):GetBool()) end
        if not (fault == "setting" and key == "mat_disable_bloom" and s == "1") then variables[key].value = s end
        if callbacks[key] then callbacks[key]() end
    end
end
-- The picture: the engine makes its materials anew as it begins one, then PreRender runs, then everything is drawn.
-- With `covered` there is no view of the world in it, as with a menu alone, and no PreRender either.
local dark, inSource = 0, false
local unannounced, strict = 0, scenario == "normal" or scenario == "own" or scenario == "sm3" or scenario == "remaster-early"
local covered = false
local function present()
    if frame % presentationPeriod == 0 then native.active = native.requested end
    if frame % shaderPeriod == 0 and native.source ~= native.submitted and not native.stuck then
        -- For a change of r_radiosity the game computes the light of all props again, except within the reload.
        assert(not native.submitted or scenario == "taken" or variables.r_radiosity.value == originals.r_radiosity,
            "the light computed before the reload")
        if scenario == "guard-light" then variables.r_radiosity.value = native.submitted and "4" or originals.r_radiosity end
        -- The reload discards what Lua set on a material and stops the game meanwhile.
        native.source, materials, rewritten, reloads, lag = native.submitted, {}, false, reloads + 1, FREEZE
    end
    if not native.active and not native.requested then awaitingReturn = false end
    assert(not (awaitingReturn and native.submitted), "requested SM3 before the return to RTX was presented")
    frame = frame + 1
    if covered then return end
    walk("PreRender")
    assert(NativeLoaderDX9Active or not NativeLoaderSM3Active, "shader model 3 without Source's materials")
    -- The controller hears of the first rasterised picture when it is there. By the second one everybody knows.
    unannounced = native.active and not NativeLoaderRasterActive and not awaitingReturn and unannounced + 1 or 0
    assert(unannounced <= 1 or not strict, "a raster picture that nobody was told of")
    if NativeLoaderRenderGuard and NativeLoaderRasterActive and not (scenario == "taken" and not native.source) then
        assert(rewritten, "a picture without what Lua had written on the materials")
        assert(native.source or not NativeLoaderDX9Active, "the flag of Source's materials over the fixed ones")
    end
    walk("PreDrawTranslucentRenderables", false, false)
    -- With path tracing's materials a rasterised world with HDR light is nearly black. The renderer does not show such pictures,
    -- for ten seconds of a visit at most, so there may only be a few. A map that starts in Source shows its loading picture.
    inSource = inSource or native.source
    dark = playing and hasShaders and native.active and not native.source and dark + 1 or 0
    local few = scenario == "timings" and 40 or 10
    assert(dark <= few or scenario == "taken" or native.stuck or launch and not inSource, "too long in the dark")
    walk("PostRender")
end
-- A frame: the player's click, what the console was given, the timers, Think, the picture. `frozen`: only the clock goes on.
local click
local function step(count, frozen)
    for _ = 1, count do
        now, cur, lag = now + 0.05 + lag, cur + 0.05, 0
        if click then click = click() end
        if not frozen then runCommands() end
        runTimers()
        walk("Think")
        if not frozen then present() end
    end
end
local function checkOriginals()
    for k, v in pairs(originals) do assert(variables[k].value == v, k .. " should be " .. v) end
    assert(not NativeLoaderRasterActive and not NativeLoaderDX9Active and not NativeLoaderSM3Active)
    assert(not native.active and not native.requested)
    -- With RTX settled nothing of the controller runs from frame to frame.
    if hooks.Think then
        step(12)
        assert(not poll(), "the poll goes on with RTX settled")
        assert(not (hooks.PreRender or {}).nativeloader_renderer, "looks at the materials for ever")
    end
end
-- Source removes the Lua of a map at a change of level. The runtime and the engine's variables stay.
local function nextMap()
    walk("ShutDown")
    step(4)
    inSource = false
    hooks, timers, callbacks, commands, started = {}, {}, {}, {}, false
    -- The guard's record goes with the Lua of the map as well.
    materials, written, rewritten = {}, {}, true
    for name in pairs(variables) do if name:find("^nativeloader_") then variables[name] = nil end end
    NativeLoaderRasterActive, NativeLoaderDX9Active, NativeLoaderSM3Active, NativeLoaderRenderer = nil, nil, nil, nil
end
local mirrors = {}
if serverCase then
    local payload
    util = { NetworkStringToID = function(name)
        assert(name == "nl_mirror_view_v1")
        return scenario == "server-unmodified" and 0 or 92
    end }
    net = {
        Start = function(name) assert(name == "nl_mirror_view_v1" and not host and scenario ~= "server-unmodified") end,
        WriteBool = function(value) assert(type(value) == "boolean") payload = value end,
        SendToServer = function() mirrors[#mirrors + 1] = payload and "hide" or "show" end,
    }
end
local function begin()
    dofile(script)
end

if case("copy") then
    -- A player on another player's server. Unless the server has no copy of the package ("copy-alone"), its copy ran first,
    -- as any server's Lua does. Then the client module runs this computer's own, by the real loader/client/bootstrap.lua.
    single = false
    local alone = scenario == "copy-alone"
    local heard = {}
    local listener = [[
        hook.Add("NativeLoaderRendererChanged", "a script of the package", function(traced)
            HEARD[#HEARD + 1] = (traced and "rtx" or "source") .. ":" .. tostring(NativeLoaderRasterActive)
        end)
        HEARD.flag = function() return NativeLoaderRasterActive end
    ]]
    HEARD = heard
    hook.Run = function(event, ...) walk(event, ...) end
    if not alone then begin() loadstring(listener)() end
    local first, seen = NativeLoaderRenderer, heard.flag
    CLIENT_DLL, GAMEMODE, file, net = true, {}, {}, {}
    CompileString = function(text, name) return loadstring(text, name) end
    ConVarExists = function(name) return variables[name] ~= nil end
    local texts, done = { ["companion/autorun/client/nativeloader_renderer.lua"] = assert(io.open(script, "rb")):read("*a"),
        ["glass/autorun/client/listener.lua"] = listener }, false
    __NATIVELOADER_CLIENT_API = {
        private_hooks_probe = true, carrier_probe = true, mark_convar = function() end,
        list = function() return { "companion/autorun/client/nativeloader_renderer.lua", "glass/autorun/client/listener.lua" } end,
        read = function(key) return texts[key] end,
        finish = function(loaded, errors, why) assert(loaded == 2 and errors == 0, why) done = true end,
    }
    local names = {}
    local create = CreateClientConVar
    function CreateClientConVar(name, ...) names[name] = (names[name] or 0) + 1 return create(name, ...) end
    started = true
    dofile(assert(arg[0]:match("^(.*)tools[/\\]tests")) .. "loader/client/bootstrap.lua")
    assert(done, "the package's Lua did not run")
    assert(NativeLoaderRenderer == first and (names.nativeloader_rtx == nil) == not alone, "two controllers")
    if not alone then walk("InitPostEntity") end
    step(70)
    local before = calls
    variables.nativeloader_rtx:SetBool(false)
    step(12)
    assert(native.active and calls == before + 1, "the renderer was asked " .. calls - before .. " times")
    -- Every script of the package hears it once and reads the same flag, whichever copy it belongs to.
    assert(table.concat(heard, ",") == (alone and "source:true" or "source:true,source:true"), table.concat(heard, ","))
    assert(heard.flag() == true and (alone or seen() == true), "a script reads the flag of another controller")
    assert(NativeLoaderRasterActive == (not alone or nil), "the server's Lua sees the package's flag")
    print("PASS " .. scenario)
    return
end
if scenario == "remaster-guest" or scenario == "remaster-guest-pack" then
    -- A guest of a host that has the package and a map pack. The host's copies run first, as any server's Lua does, and
    -- its controller stays in charge. This computer's own files come through the real loader/client/bootstrap.lua: their
    -- controller stands aside, and their menu entry (!nativeloader_map_reload.lua) reloads the host's pack.
    single = false
    local root = assert(arg[0]:match("^(.*)tools[/\\]tests"))
    local function text(path) local f = assert(io.open(path, "rb")) local all = f:read("*a") f:close() return all end
    local entries = {}
    menubar = { Control = { AddOrGetMenu = function() return { AddOption = function(_, label)
        entries[#entries + 1] = { label = label, SetEnabled = function() end }
        return entries[#entries]
    end } end } }
    concommand.GetTable = function() return commands end
    concommand.Remove = function(name) commands[name] = nil end
    isstring = function(v) return type(v) == "string" end
    isfunction = function(v) return type(v) == "function" end
    SortedPairs = pairs
    hook.Run = function(event, ...) walk(event, ...) end
    begin()
    concommand.Add("cfrtx_reload", loadstring("CFRTX.started = false timer.Simple(3, CFRTX.Start)", "@lua/autorun/gm_construct_rtx.lua"))
    started = true
    walk("InitPostEntity")
    local hosts, done = assert(NativeLoaderRenderer), false
    CLIENT_DLL, GAMEMODE, file, net = true, {}, {}, {}
    CompileString = function(code, name) return loadstring(code, name) end
    ConVarExists = function(name) return variables[name] ~= nil end
    local own = {
        ["companion/autorun/!nativeloader_map_reload.lua"] = text(probe or root .. "companion/nativeloader/lua/autorun/!nativeloader_map_reload.lua"),
        ["companion/autorun/client/nativeloader_renderer.lua"] = text(script),
        ["companion/nativeloader/i18n.lua"] = "return { L = function(label) return label end }",
    }
    local subscribed = scenario == "remaster-guest-pack"
    if subscribed then
        -- Both copies of Flatgrass reuse CFRTX. Its latest function lives in the guest's private hook table.
        own["flat/autorun/gm_flatgrass_rtx.lua"] = [[
            CFRTX = CFRTX or {}
            local apply = CFRTX.ApplyEngineSettings
            function CFRTX.ApplyEngineSettings() return apply() end
            hook.Add("PreRender", "CFRTX_EngineSettings", CFRTX.ApplyEngineSettings)
            concommand.Add("cfrtx_reload", function()
                CFRTX.started = false
                timer.Simple(3, CFRTX.Start)
            end)
        ]]
    end
    __NATIVELOADER_CLIENT_API = {
        private_hooks_probe = true, carrier_probe = true, mark_convar = function() end,
        list = function() local keys = {} for key in pairs(own) do keys[#keys + 1] = key end return keys end,
        read = function(key) return own[key] end,
        finish = function(loaded, errors, why) assert(loaded == (subscribed and 3 or 2) and errors == 0, why) done = true end,
    }
    dofile(root .. "loader/client/bootstrap.lua")
    assert(done and NativeLoaderRenderer == hosts, "the host's controller is not the one in charge")
    step(130)
    assert(remaster.started and #entries == 1 and not commands.cfrtx_reload, "no entry for the host's pack")
    assert(entries[1].NativeLoaderVerifiedReload, "the guest's verified handler must own the entry")
    -- Before the first acknowledgement the menu is still enabled, but the renderer has committed to Source.
    native.requested = true
    entries[1].DoClick()
    assert(remaster.started and not hosts.mapReloadEnds, "reloaded during a pending Source change")
    native.requested = false
    entries[1].DoClick()
    assert(remaster.started == false, "the entry did not reload the host's pack")
    step(20)
    variables.nativeloader_rtx:SetBool(false)
    local untilTime = CurTime() + 5
    while not remaster.started do
        step(1)
        assert(CurTime() < untilTime, "the host's pack never restarted")
        assert(remaster.started or not native.requested, "Source was drawn before the host's pack had started again")
    end
    step(80)
    assert(native.source and NativeLoaderRasterActive, "Source never came")
    assert(remaster.stock and remaster.sprites == "shown", "the guest's map pack is still active in Source")
    local applied = remaster.settings
    variables.nativeloader_rtx:SetBool(true)
    step(520)
    assert(not native.active and not NativeLoaderRasterActive and not remaster.stock, "no return to RTX")
    assert(remaster.sprites == "hidden" and remaster.settings == applied + 1, "resume the pack exactly once")
    print("PASS " .. scenario)
    return
end
begin()
if scenario == "old" or scenario == "vanilla" then
    assert(not next(hooks) and not next(commands) and not next(timers) and not NativeLoaderRenderer and calls == 0)
    print("PASS " .. scenario)
    return
end
assert(NativeLoaderRenderer.status == nlengineguard.RasterV1)
local function switch() commands.nativeloader_rtx_toggle() end
-- A map started in Source shows its first frame rasterised, and says so before anything else of the map starts.
assert((NativeLoaderRasterActive == true) == launch, "the raster picture is not announced")
step(40)
assert(calls == (launch and 1 or 0))
started = true
walk("InitPostEntity")
step(41)
assert(calls == (launch and 1 or 0))
if scenario == "launch-cancel" then
    -- RTX after all, before the map was handed over: what started for the raster picture hears of the change.
    assert(native.active and #events == 0 and variables.r_3dsky.value == "0")
    switch()
    step(40)
    assert(table.concat(events, ",") == "rtx" and reloads == 0, "the map was not told of its traced picture")
    checkOriginals()
    print("PASS " .. scenario)
    return
end
if scenario == "remaster-early" then
    -- Chosen in the moment between this controller and the remaster: the traced picture stays until that one has started.
    switch()
    for _ = 1, 40 do
        step(1)
        assert(remaster.started or not native.requested, "Source was drawn before the remaster had started")
    end
else
    step(19)
end

if scenario == "probe" then
    -- An in-game check of tools/qa beside the real controller, in a game that does everything right, and again with one
    -- fault: a check that cannot pass, or cannot fail, is found here and not in the game.
    local printed, over = {}, false
    function print(...)
        local words = {}
        for i = 1, select("#", ...) do words[i] = tostring(select(i, ...)) end
        local line = table.concat(words, " ")
        printed[#printed + 1] = line
        if line:find("^NL_SHOT_DONE") then
            over = true
        elseif line:find("^NL_SHOT ") then
            timer.Simple(0.5, function() commands.nl_shot_taken() end)
        end
    end
    local function native_(source, traced) return function() return native.source and source or traced end end
    SysTime, ScrW, ScrH = RealTime, function() return 1280 end, function() return 720 end
    util = { TableToJSON = function() return "{}" end }
    render = {
        GetDXLevel = function() return (native.source or fault == "support") and 90 or 80 end,
        SupportsPixelShaders_2_0 = function() return native.source or fault == "support" end,
        SupportsVertexShaders_2_0 = function() return native.source or fault == "support" end,
    }
    function DrawColorModify() end
    function Material(name)
        local shader = name:find("water") and native_("Water_DX9_HDR", "Water_DX60")
            or name:find("brick") and native_("LightmappedGeneric", "LightmappedGeneric_DX6")
            or native_("VertexLitGeneric", "VertexLitGeneric_DX7")
        if fault == "materials" then shader = native_("VertexLitGeneric_DX7", "VertexLitGeneric_DX7") end
        return { GetShader = shader, GetTexture = function() return {
            IsError = function() return false end, GetName = function() return name:find("^!?[vV]") and "vgui/white" or name .. "_normal" end } end,
            SetVector = function(_, key, value) write(name .. key, value, "any") end,
            GetVector = function(_, key) return materials[name .. key] or Vector(1, 1, 1) end }
    end
    function Vector(x, y, z) return { DistToSqr = function(_, b) return (x - b.x) ^ 2 + (y - b.y) ^ 2 + (z - b.z) ^ 2 end, x = x, y = y, z = z } end
    -- The panel's checkbox, the spawn menu around it and the commands of the RTX fixes.
    local checkbox = { m_strConVar = "nativeloader_rtx", DoClick = function() switch() end }
    gui = { IsGameUIVisible = function() return false end }
    g_SpawnMenu = { Open = function() end, Close = function() end }
    spawnmenu = { ActivateTool = function() end, ActiveControlPanel = function()
        return { GetChildren = function() return { checkbox } end }
    end }
    checkbox.GetChildren = function() return {} end
    vgui = { Create = function() return { SetSize = function() end, SetModel = function() end, RebuildSpawnIcon = function() end, Remove = function() end } end }
    commands.rtx_toggle_raytracing = NativeLoaderRenderer.toggle
    concommand.Remove = function(name) commands[name] = nil end
    local send = RunConsoleCommand
    function RunConsoleCommand(name, text)
        if commands[name] then commands[name]() else send(name, text) end
    end
    -- RTX Water: the simulation runs on, and the map's own water is on screen in Source.
    RTXWater = { running = true, source = false, original = {}, Ripples = { tracked = {} }, Surface = { planes = { {} } } }
    hook.Add("NativeLoaderRendererChanged", "RTXWater_Renderer", function(traced)
        if fault ~= "water" then RTXWater.source = not traced end
    end)
    if fault == "msaa" then variables.mat_antialias.value = "4" end
    dofile(probe)
    local from = now
    while not over do
        step(1)
        assert(now - from < 1200, "the probe never ends")
    end
    step(40)
    for _, line in ipairs(printed) do io.write(line, "\n") end
    if fault then os.exit(0) end
    step(200)
    checkOriginals()
    io.write("PASS probe\n")
    return
elseif scenario == "idle" then
    -- Ten minutes of ordinary RTX: no poll, nothing sent, and one read of the renderer a second.
    local before, writes = reads, sent
    for _ = 1, 12000 do
        step(1)
        assert(not poll(), "a poll in ordinary RTX")
    end
    assert(reads - before <= 601 and sent == writes and calls == 0 and syncs == 0, "work in ordinary RTX")
    -- A view that other Lua asked for is taken back.
    nlengineguard.RasterV1(true)
    step(30)
    assert(calls == 2 and native.preferred == false, "somebody else's request stayed")
    checkOriginals()
    -- The change can come out of another Think hook, such as a key that an add-on watches.
    local pressed = true
    hook.Add("Think", "a key", function() if pressed then pressed = false switch() end end)
    step(20)
    assert(native.active and NativeLoaderRasterActive, "a key did nothing")
    switch()
    step(20)
    checkOriginals()
elseif scenario == "msaa" then
    -- Neither value belongs to client Lua. Both directions go ahead with whatever they are.
    local up, fg = variables.nativeloader_source_upscaler, variables.nativeloader_source_frame_generation
    local quick = 0
    switch()
    while not NativeLoaderDX9Active do step(1) quick = quick + 1 assert(quick < 40, "MSAA delayed the switch") end
    step(20)
    assert(native.source and variables.r_shadows:GetBool())
    assert(NativeLoaderRenderer.msaa(), "DLSS follows RTX and cannot run")
    up:SetInt(1) fg:SetInt(1)
    assert(not NativeLoaderRenderer.msaa(), "the player's own MSAA in the way of nothing")
    up:SetInt(3)
    assert(NativeLoaderRenderer.msaa(), "FSR was chosen")
    up:SetInt(0) fg:SetInt(0)
    -- Another RTX upscaler (TAA-U) is not one that Source can follow.
    options.upscaler, options.frame_generation = 3, 0
    assert(not NativeLoaderRenderer.msaa())
    options.frame_generation = 2
    assert(NativeLoaderRenderer.msaa())
    variables.mat_antialias.value = "0"
    assert(not NativeLoaderRenderer.msaa())
    variables.mat_antialias.value = "4"
    switch()
    step(40)
    checkOriginals()
elseif scenario == "profiles" or scenario == "launch" then
    assert(NativeLoaderRenderer.profiles and profile.value == 0 and profile.writes == 1)
    if scenario == "profiles" then switch() end
    step(30)
    assert(native.source and native.active and variables.r_drawmodeldecals:GetBool())
    variables.nativeloader_source_upscaler:SetInt(1)
    variables.nativeloader_source_frame_generation:SetInt(1)
    step(8)
    -- The three go to the runtime together, once for however many changed.
    assert(profile.value == 101 and profile.writes == 2)
    variables.nativeloader_source_upscaler:SetInt(3)
    variables.nativeloader_source_quality:SetInt(1)
    step(16)
    assert(profile.value == 311 and profile.writes == 3)
    assert(options.upscaler == 1 and options.frame_generation == 1, "RTX choices stay independent")
    commands.nativeloader_source_reset()
    step(8)
    assert(profile.value == 0 and profile.writes == 4)
    switch()
    step(40)
    checkOriginals()
    assert(not variables.r_drawmodeldecals:GetBool())
    -- The settings can also change while RTX is on.
    variables.nativeloader_source_quality:SetInt(2)
    step(8)
    assert(profile.value == 20 and not poll())
elseif scenario == "map" then
    -- A module that cannot select Source before the map is ready: the choice of the last map comes after it.
    step(20)
    assert(calls == 1 and native.active and NativeLoaderRasterActive and variables.r_3dsky:GetBool())
    switch()
    step(40)
    checkOriginals()
elseif scenario == "next-map" then
    switch()
    step(40)
    assert(native.source and variables.r_shadows:GetBool())
    nextMap()
    -- Leaving takes the picture and the settings back and keeps the choice.
    assert(native.preferred and not native.requested and not native.submitted)
    for k, v in pairs(originals) do assert(variables[k].value == v, k .. " left behind") end
    launch = true
    begin()
    assert(not variables.nativeloader_rtx:GetBool() and native.requested, "the next map forgot the choice")
    step(5)
    started = true
    walk("InitPostEntity")
    step(100)
    assert(native.source and NativeLoaderDX9Active and variables.r_shadows:GetBool())
    switch()
    step(40)
    checkOriginals()
    nextMap()
    launch = false
    begin()
    assert(variables.nativeloader_rtx:GetBool() and not native.requested, "RTX is the choice of the third map")
elseif serverCase then
    local function until_(limit, done, what)
        local from = now
        while not done() do step(1) assert(now - from < limit, what) end
        return now - from
    end
    -- (Source's materials are there, and the freeze is over.)
    local function inSource() return NativeLoaderDX9Active == true and lag == 0 and native.source end
    local function inRTX() return not native.active and not NativeLoaderRasterActive end
    if scenario == "server-mirror" or scenario == "server-unmodified" then
        local send = scenario == "server-mirror"
        assert(table.concat(mirrors) == (send and "hide" or ""))
        switch()
        until_(FREEZE + 3, inSource, "guest never entered Source")
        step(10)
        assert(table.concat(mirrors) == (send and "hideshow" or ""))
        switch()
        step(25)
        assert(NativeLoaderRenderer.waiting() == "server")
        assert(table.concat(mirrors) == (send and "hideshow" or ""), "a queued request changed the mirror")
        until_(40, inRTX, "guest never returned")
        assert(table.concat(mirrors) == (send and "hideshowhide" or ""), "the guest mirror did not follow the renderer")
    elseif scenario == "server-launch" then
        -- The map's own start is not a change of the player's.
        until_(16, inSource, "never started in Source")
        switch()
        assert(until_(FREEZE + 3, inRTX, "the player's first change was held back") < FREEZE + 3)
        checkOriginals()
    elseif host then
        for _ = 1, 3 do
            switch() until_(FREEZE + 3, inSource, "a host was held back")
            switch() until_(FREEZE + 3, inRTX, "a host was held back")
            step(12)
        end
        assert(not NativeLoaderRenderer.waiting())
    elseif scenario == "server-stuck" then
        -- The engine never makes Source's materials (the guard could not empty its queue, say). That may cost the player the
        -- switch, never his way back to path tracing.
        native.stuck = true
        switch()
        step(80)
        assert(native.active and native.submitted and not native.source and not NativeLoaderDX9Active)
        switch()
        step(100)
        assert(native.requested and not NativeLoaderRenderer.waiting(), "a switch that goes on says nothing of a pause")
        until_(12, inRTX, "no way back from a switch that never ends")
        native.stuck = false
        step(20)
        checkOriginals()
    elseif scenario == "server-leave" then
        -- RTX is chosen again and still waits when the server changes the map, or the player goes.
        switch()
        until_(FREEZE + 3, inSource, "the player's first change was held back")
        switch()
        step(40)
        assert(NativeLoaderRenderer.waiting() == "server" and native.source)
        nextMap()
        assert(native.preferred == false, "the choice that waited was lost with the map")
        begin()
        assert(variables.nativeloader_rtx:GetBool() and not native.requested and not NativeLoaderRasterActive)
    else
        switch()
        until_(FREEZE + 3, inSource, "the player's first change was held back")
        local complete = now
        switch()
        step(20)
        local why, seconds = NativeLoaderRenderer.waiting()
        assert(why == "server" and seconds >= 18 and seconds <= 20 and native.source, "the panel gets no reason")
        -- Taken back in time, it costs nothing.
        switch() step(4)
        assert(not NativeLoaderRenderer.waiting() and native.source)
        switch()
        until_(60, inRTX, "the player's choice was lost")
        assert(now - complete >= 19.9 and now - complete <= 20 + FREEZE + 3, "the pause is wrong: " .. now - complete)
        step(20)
        checkOriginals()
        assert(not NativeLoaderRenderer.waiting())
        -- A server that runs the command every second. Half of ten minutes would be 300 switches.
        local count, from, nextToggle = reloads, now, now
        while now - from < 600 do
            if now >= nextToggle then switch() nextToggle = nextToggle + 1 end
            step(1)
        end
        assert(reloads - count <= 600 / (20 + FREEZE) + 1, "a server switched " .. reloads - count .. " times")
        -- Ten changes at once are still one, and what has not begun can be taken back.
        if variables.nativeloader_rtx:GetBool() ~= true then switch() end
        until_(60, inRTX, "no way back")
        until_(60, function() return not poll() end, "the poll goes on")
        count = reloads
        step(420)
        switch() step(3) switch()
        step(20)
        assert(reloads == count and inRTX())
        -- and does not count as a switch.
        switch()
        until_(FREEZE + 3, inSource, "a change that was taken back holds up the next one")
    end
elseif scenario == "remaster-stuck" then
    -- One whose start never comes (an error in it, say) does not keep the map in between for ever.
    step(90)
    assert(remaster.stock and native.source and NativeLoaderDX9Active, "waits for a remaster that never starts")
    switch()
    step(40)
    assert(not remaster.stock and #remaster.log == 1 and remaster.log[1] == "HideSprites", table.concat(remaster.log, ","))
    checkOriginals()
elseif scenario == "remaster-reload-stuck" then
    -- A reload whose start never comes holds a switch back for no longer than the menu entry says.
    step(80)
    remaster.started, NativeLoaderRenderer.mapReloadEnds = false, CurTime() + 5
    switch()
    local from = now
    while not native.requested do step(1) assert(now - from < 5.5, "waits for a reload that never ends") end
    assert(now - from > 4.5, "did not wait for the reload")
    step(40)
    assert(remaster.stock and native.source)
    switch()
    step(40)
    checkOriginals()
elseif mapCase then
    local function checkMap(what)
        assert(materials.tag == "tag", what .. ": no tag textures")
        if remaster.NoDraw then
            assert(materials.cards == "hidden" and materials.details == "none" and materials.opaque == "set", what .. ": materials lost")
        end
        assert(remaster.sprites == "hidden", what .. ": glow sprites are flat cards in a traced picture")
        assert(not remaster.stock and remaster.settings > 0 and remaster.sun == "the atmosphere's", what .. ": settings")
    end
    -- Of what is made for path tracing Source shows nothing.
    local function checkSource()
        assert(native.source and remaster.stock and variables.r_3dsky:GetBool())
        assert(materials.tag == nil and materials.cards == nil and (materials.details or "its own") == "its own", "a tag in Source")
        assert(remaster.sprites == "shown", "the map's glow sprites are missing in Source")
        local last = remaster.drawn
        step(1)
        assert(remaster.drawn == last, "the remaster's own mirrors are drawn over the map's")
    end
    if scenario == "remaster-early" then
        step(30)
    elseif scenario == "remaster-reload" or scenario == "remaster-reload-gap" then
        -- Reloaded from the spawn menu (!nativeloader_map_reload.lua) a second before the switch: that start comes first.
        step(80)
        checkMap("RTX start")
        remaster.started, NativeLoaderRenderer.mapReloadEnds = false, CurTime() + 5
        if scenario == "remaster-reload-gap" then
            hook.Remove("PreRender", "CFRTX_EngineSettings")
            timer.Simple(2.5, function() hook.Add("PreRender", "CFRTX_EngineSettings", remaster.ApplyEngineSettings) end)
        end
        timer.Simple(3, remaster.Start)
        step(20)
        switch()
        while not remaster.started do
            step(1)
            assert(remaster.started or not native.requested, "Source was drawn before the reloaded remaster had started")
        end
        step(40)
    elseif scenario == "remaster-launch" then
        -- Started in Source: its start comes first, and the return finds everything an RTX start would have.
        step(30)
        assert(remaster.started)
    else
        step(10)
        checkMap("RTX start")
        switch()
        step(40)
    end
    checkSource()
    step(24 * 20) -- past the first of its three settings timers, and through some rounds of the others
    checkSource()
    remaster.log = {}
    local bound = remaster.tag
    switch()
    for _ = 1, 40 do step(1) if NativeLoaderRasterActive == false then break end end
    checkMap("before the first traced picture")
    -- In the order of its own start, and its textures once: the render guard has written them again.
    assert(remaster.tag == bound, "bound twice")
    assert(table.concat(remaster.log, ",") == (remaster.NoDraw and "HideSprites,ApplySettings,details,opaque"
        or "HideSprites,ApplySettings,SyncTagCategories"), table.concat(remaster.log, ","))
    local drawn, wrong = remaster.drawn, 0
    for _ = 1, 60 do
        step(1)
        wrong = materials.solid == "the fixer's" and wrong + 1 or 0
        assert(wrong <= 2, "the RTX fixes' texture stays where the remaster has its own")
    end
    assert(remaster.drawn > drawn and (not remaster.KeepMapTextures or materials.solid == "the map's"))
    checkMap("after the return")
    checkOriginals()
    -- Gone again and back before the ten seconds are over.
    switch() step(40)
    checkSource()
    switch() step(40)
    checkMap("after the second return")
    checkOriginals()
    step(240)
    assert(not (hooks.PostRender or {}).nativeloader_renderer, "goes on with the materials for ever")
    assert(messages == 0, "a function of the remaster failed")
elseif case("writes") then
    -- What Lua wrote on the materials (a tint, an edited wall) is there in both renderers, what was made for path tracing with
    -- RTX only, each time before the first picture with the new materials (present checks that).
    write("tint", "blue", "any") write("tag", "tag", "traced")
    for i = 1, 2 do
        switch()
        step(40)
        if scenario == "writes" then
            assert(native.source and rewrites == 2 * i - 1 and materials.tint == "blue" and materials.tag == nil, "in Source")
        end
        assert(not (hooks.PreRender or {}).nativeloader_renderer, "looks at the materials for ever")
        switch()
        step(40)
        if scenario == "writes" then
            assert(rewrites == 2 * i and materials.tint == "blue" and materials.tag == "tag", "after the return")
        end
        checkOriginals()
    end
    assert(messages == (scenario == "writes-error" and 4 or 0), "each failed restoration must be reported once")
    assert(table.concat(selected, ",") == "sm3,fixed,sm3,fixed")
    -- The map closes in the middle of a return: the materials are made anew after that, and a write then can end the game.
    switch()
    step(40)
    switch()
    for _ = 1, 20 do step(1, true) if not native.submitted then break end end
    assert(native.source and not native.submitted)
    walk("ShutDown")
    step(4)
    assert(not native.source and rewrites == (scenario == "writes-older" and 0 or 5), "a material was changed while the map closed")
elseif scenario == "covered" then
    -- Pictures of a menu alone. The materials are made anew with one of them all the same, and the script looks for itself.
    write("tint", "blue", "any")
    for i = 1, 2 do
        switch()
        for _ = 1, 20 do step(1) if NativeLoaderRasterActive then break end end
        covered = true
        step(30)
        assert(native.source and NativeLoaderDX9Active and materials.tint == "blue", "nobody noticed Source's materials")
        covered = false step(10)
        switch()
        covered = true
        step(30)
        covered = false
        assert(not native.source and not NativeLoaderRasterActive and materials.tint == "blue", "nobody noticed the return")
        step(20)
        checkOriginals()
        assert(#selected == 2 * i)
    end
elseif scenario == "taken" then
    -- Source's materials go although the player wants them: other Lua can reach the guard too. They are asked for again, and
    -- the first picture with them is complete. (Nobody expected the ones without.)
    switch()
    step(40)
    for _ = 1, 4 do nlengineguard.SourceShadersV1(false) step(1) if not native.source then break end end
    assert(not native.source)
    step(60)
    assert(native.source and NativeLoaderDX9Active and NativeLoaderSM3Active and table.concat(selected, ",") == "sm3,fixed,sm3")
    switch()
    step(40)
    checkOriginals()
elseif scenario == "freeze-click" then
    -- The box is clicked again while the game stands still. The click comes with the first frame after it, before the
    -- controller's own turn. Every reload is still told of, or the scripts that put their own things back never would.
    local function till(source) for _ = 1, 30 do step(1) if native.source == source then return end end error("no reload") end
    switch()
    till(true) click = switch
    step(1)
    assert(#selected == 1, "the other scripts hear of it later than they could")
    step(60)
    assert(reloads == 2 and table.concat(selected, ",") == "sm3,fixed", table.concat(selected, ","))
    checkOriginals()
    switch()
    step(60)
    switch()
    till(false) click = switch
    step(60)
    assert(reloads == 5 and table.concat(selected, ",") == "sm3,fixed,sm3,fixed,sm3", table.concat(selected, ","))
    assert(native.source and NativeLoaderDX9Active and variables.r_shadows:GetBool())
    switch()
    step(60)
    checkOriginals()
elseif case("card") then
    -- The game's own hardware file has an NVIDIA card draw the map's depth first. No other card, and no traced picture.
    switch()
    step(40)
    assert(native.source and variables.r_fastzreject.value == (scenario == "card" and "1" or "0"))
    switch()
    step(40)
    checkOriginals()
elseif tagsCase then
    local function remaining() return timer.TimeLeft("CFRTX_Settings") end
    local held = scenario == "tags-paused"
    for i = 1, 2 do
        switch()
        step(32)
        assert(native.source and variables.r_3dsky:GetBool() and not variables.rtx_patch_vis_pas:GetBool())
        if scenario == "tags-unrelated" then
            assert(not remaster.stock and remaining() > 0)
        else
            assert(remaster.stock and (not remaining() or remaining() < 0))
        end
        if scenario == "tags-leave" then
            walk("ShutDown")
            step(20)
            hooks.Think = nil
            checkOriginals()
            assert(not remaster.stock and tagCalls == 0)
            break
        end
        switch()
        step(32)
        checkOriginals()
        assert(not remaster.stock and (not remaining() or (remaining() < 0) == held))
        local expected = scenario == "tags-unrelated" and 0 or i
        -- One that fails does not keep the others from coming back.
        assert(tagCalls == expected and syncCalls == expected)
        assert(messages == (scenario == "tags-error" and i or 0))
    end
elseif agencyCase then
    assert(remaster.stock == initialStock)
    switch()
    step(32)
    assert(NativeLoaderSM3Active and variables.r_3dsky:GetBool() and not variables.rtx_patch_vis_pas:GetBool())
    if scenario == "agency-other" then
        assert(remaster.stock == nil)
    else
        assert(remaster.stock == true)
    end
    if scenario == "agency-replaced" then AGRTX = { stock = true } end
    if scenario == "agency-changed" then remaster.stock = false end
    if scenario == "agency-leave" then walk("ShutDown") hooks.Think = nil else switch() end
    step(32)
    checkOriginals()
    if scenario == "agency-replaced" then
        assert(AGRTX.stock and remaster.stock)
    elseif scenario == "agency-changed" then
        assert(remaster.stock == false)
    else
        assert(remaster.stock == initialStock)
    end
    -- It gets its settings back after a visit of ours: not one that was in stock mode before, or that somebody else took
    -- out of it.
    assert(tagCalls == (scenario == "agency" and 1 or 0) and messages == 0, tagCalls .. " times")
elseif scenario == "timings" then
    -- Move two reversals across the console, material and presentation acknowledgements.
    -- A few stalled frames exercise the case where only the clock advances.
    for period = 1, 7 do
        presentationPeriod, shaderPeriod = period, 1 + period % 3
        for first = 0, 25 do
            for second = 0, 23 do
                switch()
                step(first)
                switch()
                step(second)
                switch()
                step(second % 6, true)
                step(80)
                assert(native.active and native.requested and native.submitted and native.source and NativeLoaderSM3Active)
                assert(variables.r_3dsky:GetBool() and variables.r_shadows:GetBool())
                assert(variables.r_WaterDrawReflection:GetBool() and not variables.mat_softwareskin:GetBool())
                switch()
                step(45)
                checkOriginals()
                assert(not native.submitted and not native.source and not NativeLoaderSM3Active)
            end
        end
    end
elseif hasShaders then
    switch()
    -- To the moment in which the controller hears of the raster picture, and no further.
    for _ = 1, 20 do step(1, native.active) if NativeLoaderRasterActive then break end end
    assert(not native.submitted and NativeLoaderRasterActive)
    step(6, true)
    assert(not native.submitted, "material request before the frame that applies the water settings")
    step(1)
    for _ = 1, 20 do step(1, true) if native.submitted then break end end
    assert(native.submitted and not native.source and NativeLoaderRasterActive and not NativeLoaderSM3Active)
    step(30, true)
    assert(not native.source and not NativeLoaderSM3Active and not variables.r_shadows:GetBool())
    if scenario == "reversed" then
        switch()
        step(8, true)
        assert(not native.submitted and not native.source and #selected == 0)
        assert(native.active and native.requested and not NativeLoaderRasterActive, "tracing resumed before queued restores ran")
    else
        step(25)
        assert(NativeLoaderDX9Active and native.source and variables.r_shadows:GetBool())
        if scenario == "dx9" then
            assert(not NativeLoaderSM3Active, "the family alone does not prove a 3.0 draw")
            observed = true
            step(5)
            assert(#selected == 1, "the first SM3 draw cannot trigger another material reload")
        end
        assert(NativeLoaderSM3Active)
        assert(variables.r_WaterDrawReflection:GetBool() and variables.r_WaterDrawRefraction:GetBool())
        assert(not variables.mat_softwareskin:GetBool() and not variables.mat_disable_bloom:GetBool())
        assert(variables.mat_bumpmap:GetBool() and variables.mat_specular:GetBool())
        assert(variables.r_dynamiclighting:GetBool(), "lightmaps that change with lights")
        assert(variables.r_radiosity.value == "4", "the light that the map's surfaces throw back")
        assert(variables.r_waterforceexpensive.value == "0", "the player's own Water detail")
        if scenario == "leaving" then
            walk("ShutDown")
            assert(not native.submitted and not native.requested and not NativeLoaderSM3Active)
            hooks.Think = nil
            step(4)
            assert(not native.source and rewrites == 1, "a material was changed while the map closed")
        elseif scenario == "reenter" or scenario == "turnaround" then
            switch()
            if scenario == "turnaround" then
                for _ = 1, 20 do step(1, true) if not native.submitted then break end end
                assert(native.source and not native.submitted and native.active and native.requested)
                assert(not NativeLoaderSM3Active and not NativeLoaderDX9Active, "screen effects during the change")
                -- Reverse before the fixed material acknowledgement reaches Lua.
                switch()
                step(4, true)
                assert(not native.submitted, "a pending return to fixed materials was cancelled")
            end
            -- Fixed materials are ready. The previous water and lighting values are still queued.
            for _ = 1, 20 do step(1, not native.source) if not NativeLoaderRasterActive then break end end
            assert(not native.source and not native.submitted and native.active and native.requested and not NativeLoaderRasterActive)
            assert(#pending > 0 and variables.r_WaterDrawReflection:GetBool())
            if scenario == "reenter" then switch() end
            step(10, true)
            assert(not native.submitted and not NativeLoaderRasterActive, "re-entered before queued restores ran")
            assert(native.requested, "tracing resumed before queued restores ran")
            step(1)
            for _ = 1, 16 do step(1, true) if not native.requested or native.submitted then break end end
            assert(native.active and not native.requested and not native.submitted, "the renderer never received the return request")
            step(12, true)
            assert(not native.requested and not native.submitted, "new reload before a traced frame was acknowledged")
            step(30)
            assert(native.source and NativeLoaderSM3Active and variables.r_shadows:GetBool())
            assert(calls == 3 and table.concat(events, ",") == "source,rtx,source")
            assert(variables.r_WaterDrawReflection:GetBool() and variables.r_3dsky:GetBool())
            assert(not variables.mat_softwareskin:GetBool())
            switch()
        else
            switch()
            step(9, true)
            assert(not native.submitted and native.source and native.active and native.requested and NativeLoaderRasterActive)
        end
    end
    step(30)
    checkOriginals()
    if scenario == "sm3" then assert(table.concat(selected, ",") == "sm3,fixed") end
    if scenario == "reenter" or scenario == "turnaround" then
        assert(table.concat(selected, ",") == "sm3,fixed,sm3,fixed")
    end
elseif scenario == "busy" then
    poster = "starting"
    switch()
    step(23)
    assert(calls == 0 and NativeLoaderRenderer.waiting() == "poster")
    poster = "rendering"
    step(10)
    assert(calls == 0)
    poster = nil
    step(22)
    assert(native.active and NativeLoaderRasterActive and not NativeLoaderRenderer.waiting())
    switch()
    step(13)
    NLVR = {}
    switch()
    step(18)
    assert(GetConVar("nativeloader_rtx"):GetBool())
    checkOriginals()
    -- A click right before the map closes. A VR session takes no Source along.
    switch()
    walk("ShutDown")
    assert(native.preferred == false, "the next map of a VR session starts in Source")
elseif scenario == "rapid" then
    switch()
    switch()
    step(20)
    assert(calls == 0)
    switch()
    step(8)
    assert(native.active and NativeLoaderRasterActive and not GetConVar("r_shadows"):GetBool())
    switch()
    step(40)
    assert(table.concat(events, ",") == "source,rtx")
    checkOriginals()
elseif scenario == "shutdown" then
    switch()
    step(8)
    assert(NativeLoaderRasterActive)
    walk("ShutDown")
    hooks.Think = nil
    step(40)
    assert(#events == 1)
    checkOriginals()
elseif scenario == "queued" then
    switch()
    step(25, true)
    assert(native.requested and calls == 1 and not native.active and not NativeLoaderRasterActive and syncs == 0)
    switch()
    step(10, true)
    assert(calls == 2)
    step(10)
    assert(#events == 0)
    checkOriginals()
    -- The return can come before the console has run the entry's commands. Its own go into the same queue.
    switch()
    for _ = 1, 20 do step(1) if NativeLoaderRasterActive then break end end
    assert(#pending > 0 and variables.r_novis.value == "1")
    switch()
    step(10, true)
    assert(not NativeLoaderRasterActive and variables.r_novis.value == "1")
    step(20)
    checkOriginals()
else
    checkOriginals()
    assert(calls == 0)
    switch()
    for _ = 1, 8 do step(1) if NativeLoaderRasterActive then break end end
    step(2)
    assert(native.active and NativeLoaderRasterActive and variables.r_3dsky:GetBool())
    assert(variables.r_radiosity.value == "4" and variables.r_novis.value == "0" and variables.r_lightinterp.value == "5")
    assert(variables.rtx_patch_frustumcull_engine.value == "0")
    assert(variables.rtx_show_3dsky_warning.value == originals.rtx_show_3dsky_warning)
    step(24, true)
    assert(variables.r_shadows.value == originals.r_shadows)
    step(26)
    assert(variables.r_shadows:GetBool())
    NativeLoaderRenderer.toggle()
    step(24)
    assert(calls == 2 and syncs == 2 and table.concat(events, ",") == "source,rtx")
    checkOriginals()
end
print("PASS " .. scenario)
