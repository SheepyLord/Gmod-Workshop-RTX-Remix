-- Inject once per realm in a single-player test session. See character_perf.lua.md.
assert(game.SinglePlayer(), "Use a single-player test copy")
assert(not NLCharacterPerf, "Close the previous measurement first")
local P, tag = {}, "NL.CharacterPerf"
local active, life = mmdhl and mmdhl.active, mmdhl and mmdhl.life
local sample
local function count(t)
    local n = 0
    for _ in pairs(t or {}) do n = n + 1 end
    return n
end
local function summary(list)
    table.sort(list)
    local n, total, long, severe = #list, 0, 0, 0
    if n == 0 then return {n = 0} end
    for _, v in ipairs(list) do
        total = total + v
        if v > 1000/30 then long = long + 1 end
        if v > 50 then severe = severe + 1 end
    end
    return {n = n, mean = total / n, median = list[math.ceil(n * .5)], p95 = list[math.ceil(n * .95)],
        p99 = list[math.ceil(n * .99)], max = list[n], over33 = long, over50 = severe}
end
local function scalarFields(fn)
    if not fn then return end
    local ok, answer = pcall(fn)
    if not ok then return {error = tostring(answer)} end
    if type(answer) ~= "table" then return end
    local out = {}
    for key, value in pairs(answer) do
        local kind = type(value)
        if kind == "number" or kind == "string" or kind == "boolean" then out[key] = value end
    end
    return out
end
local function settings()
    local result = {}
    local function read(name)
        local cv = GetConVar(name)
        if cv then result[name] = cv:GetString() end
    end
    for _, key in ipairs({"ai_disabled","fps_max","fps_max_nofocus","mat_vsync","host_timescale",
        "host_framerate","mmdhl_life","mmdhl_life_seed","mmdhl_life_moving_budget",
        "mmdhl_life_passive_budget","mmdhl_life_nerve_budget","mmdhl_active_ragdoll",
        "mmdhl_active_ragdoll_max","nativeloader_weather","nativeloader_sky_hour",
        "nativeloader_sky_time_passes","nativeloader_sky_follow_map","cl_drawhud","r_drawviewmodel"}) do
        read(key)
    end
    return result
end
function P.settings()
    local result = settings()
    local function add(list)
        for _, option in ipairs(list or {}) do
            local cv = GetConVar(option[1])
            if cv then result[option[1]] = cv:GetString() end
        end
    end
    add(active and active.SETTINGS)
    add(life and life.SETTINGS)
    if CLIENT then add(life and life.CLIENT_SETTINGS) end
    return result
end
function P.snapshot()
    local hooks = {}
    for event, listeners in pairs(hook.GetTable()) do
        for id in pairs(listeners) do
            if type(id) == "string" and id:find("^MMDHL%.") then
                if id:find("Life") or id:find("Active") then hooks[#hooks+1] = event .. "/" .. id end
            end
        end
    end
    table.sort(hooks)
    local s = {map=game.GetMap(), tick=engine.TickInterval(), branch=BRANCH, version=VERSION,
        hooks=hooks, lifeTimer=timer.Exists("MMDHL.Life"), watchTimer=timer.Exists("MMDHL.LifeWatch"),
        npc=#ents.FindByClass("npc_*"), ragdolls=#ents.FindByClass("prop_ragdoll"),
        props=#ents.FindByClass("prop_physics"), constraints=#ents.FindByClass("phys_constraint*"),
        actors=mmdhl and mmdhl.Characters and count(mmdhl.Characters()), settings=settings()}
    if SERVER then
        s.awake = active and active.Awake and active.Awake() or false
        s.driven, s.held, s.controlled = 0, 0, 0
        for ent, st in pairs(active and active.Driven and active.Driven() or {}) do
            s.controlled = s.controlled + 1
            if st.id then s.driven = s.driven + 1 end
            if st.held or st.drag or IsValid(ent) and ent:IsPlayerHolding() then s.held = s.held + 1 end
        end
        if life and life.Pairs and life.Pairs.of then
            s.pairs, s.braces = 0, 0
            for ent, pair in pairs(life.Pairs.of) do
                if ent == pair.a then
                    s.pairs = s.pairs+1
                    if pair.hand then s.braces = s.braces+1 end
                end
            end
        end
        if life and life.burdens then
            s.loads, s.retainedLoads = 0, 0
            for ent, load in pairs(life.burdens) do
                if load.by then
                    if IsValid(ent) and IsValid(load.by) and load.live ~= false then s.loads = s.loads+1
                    else s.retainedLoads = s.retainedLoads+1 end
                end
            end
        end
        s.states, s.seeds = {}, {}
        for ent in pairs(mmdhl and mmdhl.Characters and mmdhl.Characters() or {}) do
            local person = life and life.Person and life.Person(ent)
            if person and person.m and person.m.seed then s.seeds[#s.seeds+1] = person.m.seed end
            local mind = life and life.Mind and life.Mind(ent)
            local state = mind and mind.state or "unknown"
            s.states[state] = (s.states[state] or 0) + 1
        end
        table.sort(s.seeds)
    else
        s.width, s.height, s.focus = ScrW(), ScrH(), system.HasFocus()
        s.eye, s.angles = tostring(EyePos()), tostring(EyeAngles())
        s.models = mmdhl and mmdhl.Entities and #mmdhl.Entities()
        s.presented = 0
        for _, ent in ipairs(mmdhl and mmdhl.Entities and mmdhl.Entities() or {}) do
            if ent.MMDPresentationFrame and ent.MMDPresentationFrame >= FrameNumber()-2 then
                s.presented = s.presented + 1
            end
        end
        s.installing = mmdhl and mmdhl.workshop and mmdhl.workshop.Busy()
        s.renderError = mmdhl and mmdhl.renderError
        s.life = scalarFields(life and life.Count)
        if life and life.voice and life.voice.Budget then s.voices, s.voiceCap = life.voice.Budget() end
        s.source = NativeLoaderRasterActive == true
        if NativeLoaderRenderer and NativeLoaderRenderer.status then
            s.source, s.requestedSource = NativeLoaderRenderer.status()
        end
        s.upscaling = scalarFields(RemixConfig and RemixConfig.GetUpscalingState)
        s.allocator = scalarFields(RemixResource and RemixResource.GetVramStats)
        s.fluid = scalarFields(RTXFluid and RTXFluid.running and RTXFluid.native and RTXFluid.native.Stats)
        s.blood = scalarFields(RTXFluidNative and RTXFluidNative.BloodStats)
        s.wetMarks = RTXWater and RTXWater.Prints and RTXWater.Prints.count
        s.water = scalarFields(RTXWaterNative and RTXWaterNative.Stats)
    end
    return s
end

local function restore()
    if not sample then return end
    hook.Remove("Tick", tag)
    hook.Remove("PreRender", tag)
    hook.Remove("PostRender", tag)
    for _, r in ipairs(sample.wrappers) do
        if r.owner[r.key] == r.wrapper then r.owner[r.key] = r.original end
    end
    sample.wrappers = {}
end
local function wrap(s, owner, key, make)
    if not owner or type(owner[key]) ~= "function" then return end
    local old = owner[key]
    local wrapper = make(old)
    s.wrappers[#s.wrappers+1] = {owner=owner, key=key, original=old, wrapper=wrapper}
    owner[key] = wrapper
    return true
end
local function timing(s, diagnostics)
    if diagnostics then
        s.traceCalls = {}
        for _, key in ipairs({"TraceLine","TraceHull"}) do
            local name = key
            if wrap(s, util, name, function(original)
                return function(...)
                    if s.first and not s.done then s.traceCalls[name] = s.traceCalls[name]+1 end
                    return original(...)
                end
            end) then s.traceCalls[name] = 0 end
        end
    end
    if SERVER then
        -- Profile just the existing Active callback. Never install one on an idle map.
        s.hasActiveHook = wrap(s, hook.GetTable().Tick, "MMDHL.Active", function(original)
            return function(...)
                local t = SysTime()
                local result = original(...)
                if s.first and not s.done then s.active[#s.active+1] = 1000*(SysTime()-t) end
                return result
            end
        end)
    elseif life then
        local function countMessage(original)
            return function(bits, ...)
                if s.first and not s.done then
                    s.messages, s.bits = s.messages + 1, s.bits + bits
                end
                return original(bits,...)
            end
        end
        s.hasNetwork = wrap(s, net.Receivers, string.lower(life.NET), countMessage)
        if life.NET_EPISODE then
            wrap(s, net.Receivers, string.lower(life.NET_EPISODE), countMessage)
        end
        s.hasEvents = wrap(s, life, "ReadEvent", function(original)
            return function(...)
                if s.first and not s.done then s.events = s.events + 1 end
                return original(...)
            end
        end)
    end
end
local function record()
    local s = sample
    local now = SysTime()
    if not s or s.done or now < s.after then return end
    local id = SERVER and engine.TickCount() or FrameNumber()
    if id == s.id then return end
    if not s.first then
        s.first, s.firstKB = now, collectgarbage("count")
        if CLIENT then s.focus = system.HasFocus() end
    else
        local dt = (now-s.last)*1000
        s.intervals[#s.intervals+1] = dt
        s.gaps = s.gaps + math.max(0, id-s.id-1)
        if SERVER then
            if dt > s.tick * 1500 then s.late = s.late + 1 end
        else
            if s.pre and s.preFrame == id then s.draw[#s.draw+1] = 1000*(now-s.pre) end
            local focus = system.HasFocus()
            if focus ~= s.focus then s.focus = focus s.changes = s.changes + 1 end
        end
    end
    s.last, s.id = now, id
    if now-s.first >= s.seconds then
        s.done, s.lastKB = true, collectgarbage("count")
        restore()
    end
end
function P.begin(seconds, after, diagnostics)
    assert(not sample or sample.done, "Measurement in progress")
    assert(seconds >= 1 and seconds <= 300 and after >= SysTime(), "Use a future start and 1-300 seconds")
    local s = {seconds=seconds, after=after, wrappers={}, intervals={}, draw={}, active={}, tick=engine.TickInterval(),
        bits=0, messages=0, events=0, gaps=0, late=0, changes=0}
    sample = s
    timing(s, diagnostics)
    if SERVER then hook.Add("Tick", tag, record) else
        hook.Add("PreRender", tag, function() s.pre, s.preFrame = SysTime(), FrameNumber() end)
        hook.Add("PostRender", tag, record)
    end
    return SysTime()
end
function P.result()
    local s = assert(sample,"No measurement")
    if not s.done then return {pending=true, now=SysTime(), samples=#s.intervals} end
    local dt = s.last - s.first
    local result = {traceCalls=s.traceCalls, start=s.first, finish=s.last, seconds=dt, gaps=s.gaps, interval=summary(s.intervals),
        hz=#s.intervals/dt, luaFirstKiB=s.firstKB, luaLastKiB=s.lastKB, snapshot=P.snapshot()}
    if SERVER then
        result.lateIntervals, result.tick = s.late, s.tick
        result.tickDebt = math.max(0, math.floor(dt / s.tick + .5) - #s.intervals)
        if s.hasActiveHook then result.activeTick = summary(s.active) end
    else
        result.focusChanges, result.draw = s.changes, summary(s.draw)
        if s.hasNetwork then
            result.lifeMessages, result.lifeBits, result.lifeBytesPerSecond = s.messages, s.bits, s.bits/8/dt
        end
        if s.hasEvents then result.lifeEvents, result.lifeEventsPerSecond = s.events, s.events/dt end
    end
    return result
end
function P.close()
    restore()
    sample, NLCharacterPerf = nil, nil
end
NLCharacterPerf = P
return SysTime()
