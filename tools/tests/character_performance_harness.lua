-- Synthetic hooks and clocks for character_perf.lua. No engine or game assets.
local path, mode = arg[1], arg[2]
CLIENT = mode == "client"
SERVER = not CLIENT
local time, frame, tick, focus = 0, 0, 0, true
local hooks = {}
hook = {
    GetTable = function() return hooks end,
    Add = function(event, id, fn)
        hooks[event] = hooks[event] or {}
        hooks[event][id] = fn
    end,
    Remove = function(event, id)
        if hooks[event] then hooks[event][id] = nil end
    end
}
game = {SinglePlayer=function() return true end, GetMap=function() return "synthetic" end}
timer = {Exists=function() return false end}
ents = {FindByClass=function() return {} end}
engine = {TickCount=function() return tick end, TickInterval=function() return .125 end}
function GetConVar() return nil end
function IsValid(e) return e ~= nil and not e.removed end
function SysTime() return time end
function FrameNumber() return frame end
function ScrW() return 1920 end
function ScrH() return 1080 end
function EyePos() return "eye" end
function EyeAngles() return "angles" end
system = {HasFocus=function() return focus end}
local a = {IsPlayerHolding=function() return false end}
local b = {}
local pair = {a=a,b=b,hand=1}
local function read() return 17 end
local function receive(bits)
    assert(bits==41)
    return mmdhl.life.ReadEvent(),mmdhl.life.ReadEvent()
end
net = {Receivers={["mmdhl.life"]=receive}}
mmdhl = {
    Characters=function() return {[a]=true,[b]=true} end,
    Entities=function() return {} end,
    life={
        NET="MMDHL.Life", ReadEvent=read, Pairs={of={[a]=pair,[b]=pair}},
        burdens={[a]={by=b},[b]={by=a,live=false},[{removed=true}]={by=b}},
        Person=function(e) return {m={seed=e==a and 24 or 15}} end,
        Mind=function() return {state="asleep"} end,
        voice={Budget=function() return 1,4 end}
    },
    active={Driven=function() return {[a]={id=5}} end}
}
RTXWater = {Prints={count=3}}
RemixResource = {GetVramStats=function() return {totalUsedBytes=1234} end}
RemixConfig = {GetUpscalingState=function() return {ready=true,frame_generation=2} end}
local function activeTick() time = time+.002 return true end
if SERVER then hook.Add("Tick","MMDHL.Active",activeTick) end
assert(dofile(path)==0)
local P, tag = NLCharacterPerf, "NL.CharacterPerf"
local function fire(event)
    local fn = hooks[event] and hooks[event][tag]
    if fn then fn() end
end
assert(not pcall(dofile,path))
assert(not pcall(P.begin,-1,0))
assert(not pcall(P.begin,1,-1))
local function traced(x) return x, 2 end
util = {TraceLine=traced, TraceHull=traced}
assert(next(P.settings())==nil)
P.begin(1,1,true)
assert(not pcall(P.begin,1,2))
assert(P.result().pending)
for i=-1,8 do
    time = 1 + i*.125
    local one,two = util.TraceLine(i)
    assert(one==i and two==2)
    if CLIENT then
        frame = i+5
        if i>=4 then frame = frame+2 end
        if i==5 then focus=false end
        if i==7 then focus=true end
        time = time-.005
        fire("PreRender")
        time = 1+i*.125
        fire("PostRender")
        fire("PostRender")
        if i==4 then assert(net.Receivers["mmdhl.life"](41)==17) end
    else
        tick = i+15
        if i>=5 then tick=tick+1 end
        if i==4 then time = time+.09 end
        local observed = time
        assert(hooks.Tick["MMDHL.Active"]())
        time = observed
        fire("Tick")
    end
end
local result = P.result()
assert(result.seconds == 1 and result.hz == 8)
assert(result.interval.n==8 and result.interval.median==125)
assert(result.interval.p95==result.interval.p99 and (result.interval.over50==8 or SERVER))
assert(result.snapshot.actors==2)
assert(result.traceCalls.TraceLine == 8 and result.traceCalls.TraceHull == 0)
assert(util.TraceLine == traced and util.TraceHull == traced)
if CLIENT then
    assert(result.gaps==2 and result.focusChanges==2)
    assert(result.lifeMessages==1 and result.lifeBits==41 and result.lifeBytesPerSecond==41/8)
    assert(result.lifeEvents==2 and result.lifeEventsPerSecond==2)
    assert(result.draw.n==8 and math.abs(result.draw.median-5)<1e-6)
    assert(result.snapshot.upscaling.frame_generation==2 and result.snapshot.voices==1)
    assert(result.snapshot.wetMarks==3 and result.snapshot.allocator.totalUsedBytes==1234)
    assert(net.Receivers["mmdhl.life"]==receive and mmdhl.life.ReadEvent==read)
    assert(not hooks.PreRender[tag] and not hooks.PostRender[tag])
else
    assert(result.gaps==1 and result.tickDebt==0 and result.lateIntervals==1)
    assert(result.interval.over50==7 and math.abs(result.interval.max-215)<1e-6)
    assert(result.snapshot.driven==1 and result.snapshot.states.asleep==2)
    assert(result.snapshot.pairs==1 and result.snapshot.braces==1 and result.snapshot.loads==1)
    assert(result.snapshot.retainedLoads==2 and table.concat(result.snapshot.seeds,",")=="15,24")
    assert(result.activeTick.n==8 and math.abs(result.activeTick.mean-2)<1e-6)
    assert(hooks.Tick["MMDHL.Active"]==activeTick and not hooks.Tick[tag])
end
P.begin(1,3)
-- A layer that sleeps or reloads during a probe must stay asleep or reloaded at cleanup.
if SERVER then hooks.Tick["MMDHL.Active"] = nil else mmdhl.life.ReadEvent = function() return 19 end end
P.close()
assert(not NLCharacterPerf)
if SERVER then
    assert(not next(hooks.Tick))
    assert(dofile(path)==time)
    NLCharacterPerf.begin(1,3)
    tick,time=100,3
    fire("Tick")
    tick,time=101,4
    fire("Tick")
    result=NLCharacterPerf.result()
    assert(result.tickDebt==7 and result.gaps==0 and not result.activeTick)
    NLCharacterPerf.close()
else
    assert(mmdhl.life.ReadEvent()==19 and net.Receivers["mmdhl.life"]==receive)
end
game.SinglePlayer=function() return false end
assert(not pcall(dofile,path))
print("PASS "..mode)
