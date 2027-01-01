-- The package's sounds (add-on nlsounds) under LuaJIT with the game's API stubbed: the tables as they ship, what is chosen, and what is played.
-- usage: luajit sounds_harness.lua <tables|choose|voices|play|loops|ahead|absent|beside> <lua folder of nlsounds>
-- `tables` prints one line for each clip a table can name (NAME <path> <milliseconds>), for the test to look up in clips.json.
local scenario, folder = arg[1], arg[2]
local function check(ok, why) if not ok then error("FAIL " .. scenario .. ": " .. tostring(why), 2) end end
local function same(a, b, why) check(a == b, (why or "") .. " got " .. tostring(a) .. ", wanted " .. tostring(b)) end
SERVER, CLIENT = false, true
local now, frame, sent = 100, 1, {}
function include(path) return dofile(folder .. "/" .. path) end
function AddCSLuaFile(path) sent[path or "self"] = true end
function isstring(v) return type(v) == "string" end
function istable(v) return type(v) == "table" end
function isfunction(v) return type(v) == "function" end
local V = {} V.__index = V
function V:Distance(o) return math.sqrt((self.x - o.x) ^ 2 + (self.y - o.y) ^ 2 + (self.z - o.z) ^ 2) end
function Vector(x, y, z) return setmetatable({x = x, y = y, z = z}, V) end
function isvector(v) return getmetatable(v) == V end
function IsValid(e) return type(e) == "table" and e.valid == true end
local eye, there, mounts, emitted, hooks, timers = Vector(0, 0, 0), true, {}, {}, {}, {}
function EyePos() return eye end
function RealTime() return now end
function SysTime() return now end
local map = "gm_somewhere"
util = {CRC = function(text) local n = 7 for i = 1, #text do n = (n * 31 + text:byte(i)) % 4294967296 end return string.format("%.0f", n) end}
function FrameNumber() return frame end
local missing, reject = false, false
file = {Exists = function(path, where)
    if where == "MOD" then return there end
    if missing then return false end
    if mounts[path] then return true end
    -- Mounted archives contain the ordinary takes as well as each probe.
    for _, a in pairs(NLSounds.bank.archives) do if path == "sound/" .. a.probe then return false end end
    return there and #mounts > 0
end}
local PROBES = {}
game = {GetMap = function() return map end, MountGMA = function(path) mounts[#mounts + 1] = path for _, a in pairs(NLSounds.bank.archives) do if a.paths[1] == path then mounts["sound/" .. a.probe] = true end end return true end}
FCVAR_ARCHIVE, FCVAR_REPLICATED = 128, 8192
local convars = {}
function CreateConVar(name, default, flags) convars[name] = convars[name] or {value = default, flags = flags} local c = convars[name] function c:GetBool() return tonumber(self.value) ~= 0 end return c end
hook = {Add = function(event, id, f) hooks[event .. "/" .. id] = f end, Remove = function(event, id) hooks[event .. "/" .. id] = nil end}
timer = {Create = function(id, every, _, f) timers[id] = f end, Remove = function(id) timers[id] = nil end, Exists = function(id) return timers[id] ~= nil end}
CHAN_AUTO, CHAN_VOICE = 0, 2
function EmitSound(path, at, ent, channel, volume, level, flags, pitch, dsp) emitted[#emitted + 1] = {path = path, at = at, volume = volume, level = level, pitch = pitch, dsp = dsp} end
local function entity(index, at)
    local e = {valid = true, at = at or Vector(0, 0, 0)}
    function e:EntIndex() return index end
    function e:WorldSpaceCenter() return self.at end
    function e:EmitSound(path, level, pitch, volume, channel, flags, dsp) emitted[#emitted + 1] = {path = path, ent = self, volume = volume, level = level, pitch = pitch, dsp = dsp} end
    return e
end
local patches = {}
function CreateSound(ent, path)
    local p = {ent = ent, path = path, volume = 0}
    function p:SetSoundLevel(l) self.level = l end
    function p:PlayEx(v) self.volume, self.playing = v, not reject end
    function p:IsPlaying() return self.playing end
    function p:ChangeVolume(v) check(self.playing, "changed after its end") self.volume, self.changes = v, (self.changes or 0) + 1 end
    function p:ChangePitch(v) self.pitch = v end
    function p:FadeOut() self.playing, self.faded = false, true end
    function p:Stop() self.playing, self.stopped = false, true end
    patches[#patches + 1] = p
    return p
end
if scenario == "tables" then SERVER, CLIENT = true, false end
if scenario == "absent" then there = false end
dofile(folder .. "/autorun/nlsounds.lua")
local S = NLSounds

-- A cue, its pitch and the shuffled voice bags must not change the next
-- random number a gameplay script will see.
math.randomseed(19037)
local expected = math.random()
math.randomseed(19037)

if scenario == "tables" then
    for _, name in ipairs({"bank", "voices", "pick", "play"}) do check(sent["nlsounds/" .. name .. ".lua"], name .. " is sent") end
    for i = 1, S.voiceData.parts do check(sent["nlsounds/voices_" .. i .. ".lua"], "voices_" .. i .. " is sent") end
    for name, g in pairs(S.bank) do
        if name ~= "archives" then
            check(g.level >= 40 and g.level <= 100 and (g.gain or 1) > 0 and (g.gain or 1) <= 1 and (g.quiet or 1) >= 0 and (g.quiet or 1) <= 1, name .. "'s numbers")
            for tier, list in ipairs(S.Takes(g)) do
                check(#list > 0, name .. " has no takes in tier " .. tier)
                for _, take in ipairs(list) do check(take[1] and take[2] > 0, name) print("NAME " .. take[1] .. " " .. math.floor(take[2] * 1000 + .5)) end
            end
        end
    end
    local moments = {}
    for moment in pairs(S.voiceData.kinds) do moments[#moments + 1] = moment end
    table.sort(moments)
    for _, v in ipairs(S.Voices.List()) do
        print("VOICE " .. v.id .. " " .. v.gender .. " " .. v.temper)
        for _, moment in ipairs(moments) do
            local seen, count = {}, 0
            for n = 0, 40 do
                local c = S.Voices.Clip(v.id, moment, n)
                check(c, v.id .. " has nothing for " .. moment)
                if not seen[c] then
                    seen[c], count = true, count + 1
                    check(math.abs(#c.env - c.seconds * 30) <= 1.01, c.path .. "'s mouth: " .. #c.env .. " steps for " .. c.seconds .. " s")
                    check(c.rate == 30 and c.gain > 0 and c.gain <= 1 and c.level >= 50 and c.level <= 90 and c.pitch >= 85 and c.pitch <= 115, c.path .. "'s numbers")
                    check(c.kind == "cry" or c.kind == "grit" or c.kind == "breath" or c.kind == "voice", c.kind)
                    local top = 0 for i = 1, #c.env do top = math.max(top, c.env:byte(i)) end same(top, 255, c.path .. "'s loudest step")
                    print("NAME " .. c.path .. " " .. math.floor(c.seconds * 1000 + .5))
                end
            end
            print("TAKES " .. v.id .. " " .. moment .. " " .. count)
        end
    end
elseif scenario == "choose" then
    local path = S.Pick("water.body", 0, 3)
    for _ = 1, 20 do same(S.Pick("water.body", 0, 3), path, "the same dice") end
    check(path:find("body_1_", 1, true), path) check(S.Pick("water.body", 1, 3):find("body_3_", 1, true)) check(S.Pick("water.body", .5, 3):find("body_2_", 1, true)) check(S.Pick("water.body", 7, 3):find("body_3_", 1, true), "past the end")
    check(S.Pick("water.body", -1, 3):find("body_1_", 1, true), "before the beginning") same(S.Pick("no such name"), nil) same(S.Pick("archives"), nil) same(S.Pick(nil), nil) check(S.Pick("water.body", .5, 2.5))
    local before for _ = 1, 200 do local p = S.Pick("glass.tick", .2) check(p ~= before, "the same take twice running") before = p end
    local g = S.bank["water.body"] check(S.Loudness(g, 0) < S.Loudness(g, .5) and S.Loudness(g, .5) < S.Loudness(g, 1)) check(math.abs(S.Loudness(g, 1) - g.gain) < 1e-9)
elseif scenario == "voices" then
    local L = S.Voices
    -- Exercise an actual shortage even when every shipped voice has its own takes.
    -- Insert the fixture before the lookup cache is populated, then remove it.
    local all = L.List()
    local absent = {id="missing_take_fixture", kin="sakura", timbre="airf", gender="female", hz=270, turn=107}
    all[#all + 1] = absent
    local fallback = L.Clip(absent.id, "hurt2", 0)
    all[#all] = nil
    check(fallback and fallback.path == L.Clip(absent.kin, "hurt2", 0).path, "nearest compatible voice on a missing cue")
    same(fallback.pitch, absent.turn, "pitch of a borrowed take")
    same(L.Clip(absent.id, "in1", 0).pitch, 100, "shared breath from this timbre")
    same(L.Clip("nobody", "hum", 1), nil) same(L.Clip("sakura", "no such moment", 1), nil)
    for n = 0, 300 do same(L.Clip("sakura", "hum", n), L.Clip("sakura", "hum", n)) end
    local count, seen = 0, {} for n = 0, 60 do local c = L.Clip("rin", "effort", n) if not seen[c] then seen[c] = true count = count + 1 end end
    -- a bag: all of them before one comes again, and never the same twice running
    local last for round = 1, 30 do local got, n = {}, 0 for _ = 1, count do local d = L.Dice("rin", "effort") check(d >= 0 and d < 4096 + count and d == math.floor(d), d) local c = L.Clip("rin", "effort", d) check(c ~= last, "twice running") last = c if not got[c] then got[c] = true n = n + 1 end end same(n, count, "all takes in a round") end
    check(L.Dice("nobody", "hum") >= 0)
    -- a dice from anywhere: large, negative, no whole number
    for _, n in ipairs({65535, -3, 2.7, 1e9}) do check(L.Clip("sakura", "hum", n), "dice " .. n) end
    -- hers first, air from her timbre, else from her nearest relative at her own height
    check(L.Clip("yui", "sigh", 1).path:find("/yui/", 1, true)) check(L.Clip("yui", "in1", 1).path:find("/airf/", 1, true)) check(L.Clip("daigo", "in1", 1).path:find("/airm/", 1, true))
    for _, v in ipairs(L.List()) do
        for moment in pairs(S.voiceData.kinds) do
            for _, c in ipairs(L.Takes(v.id, moment)) do
                if c.path:find("/" .. (v.kin or "-") .. "/", 1, true) then
                    same(c.pitch, v.turn, v.id .. " " .. moment)
                else
                    same(c.pitch, c.path:find("/" .. v.timbre .. "/", 1, true) and math.floor(L.Throat(v.id) * 100 + .5) or 100)
                end
            end
        end
    end
    check(L.Clip("hotaru", "last", 0).pitch > 110 and L.Clip("rin", "last", 0).pitch < 95, "air that all share comes from a throat of her size")
    -- all takes at once; a small throat is brighter, within bounds
    local takes = L.Takes("yui", "in2") check(#takes >= 8) for i = 1, #takes do same(L.Clip("yui", "in2", i - 1), takes[i]) end same(L.Takes("nobody", "in2"), nil) same(L.Takes("yui", "no such moment"), nil)
    check(L.Throat("hotaru") > L.Throat("rin") and L.Throat("hotaru") <= 1.14 and L.Throat("rin") >= .88 and L.Throat("nobody") == 1, "throats")
    -- breath is quiet by itself: at the slider's 45 % a stroke is never above a quarter, one at ease a twentieth; what repeats stays under half a voice
    local kinds = S.voiceData.kinds
    for _, m in ipairs({"in1", "out1", "in2", "out2", "in3", "out3"}) do check(kinds[m].level <= 54 and kinds[m].gain * .45 <= (m:sub(-1) == "1" and .05 or .25), m) end
    for _, m in ipairs({"strain", "shiver", "hum", "sigh", "tired", "fear", "last", "press"}) do check(kinds[m].level <= 68 and kinds[m].gain * (kinds[m].kind == "breath" and m ~= "hum" and m ~= "sigh" and m ~= "shiver" and .45 or .8) <= .34, m) end
    -- Air pushed out of somebody (life_sound.lua's Puff): three weights each of a blow, a foot, a fall, from her timbre, at least five takes; short what is struck, slow what is trodden on.
    for _, who in ipairs({"sakura", "daigo"}) do for name, long in pairs({puff = {.2, 1}, sink = {.7, 2}, slump = {.2, .8}}) do for weight = 1, 3 do
        local moment = name .. weight local list = L.Takes(who, moment) check(#list >= 5, moment) check(kinds[moment].kind == "breath" and kinds[moment].level == (name == "sink" and 68 or 72), moment)
        same(kinds[moment].gain, name == "sink" and .95 or .91, "the loudness test_hotloader_body_sound reckons with")
        for _, c in ipairs(list) do check(c.path:find("/air[fm]/") and c.seconds >= long[1] and c.seconds <= long[2], c.path .. " " .. c.seconds) end
    end end
    -- What is said again and again in a long dying: hers first, then her relative's at her height; the same list on every computer.
    for _, v in ipairs(L.List()) do for moment, few in pairs(L.FEW) do
        local list, own = L.Takes(v.id, moment), 0 for i, c in ipairs(list) do if c.path:find("/" .. v.id .. "/", 1, true) then own = own + 1 same(i, own, "hers come first") same(c.pitch, 100) else check(c.path:find("/" .. v.kin .. "/", 1, true), c.path) same(c.pitch, v.turn) end end
        check(#list >= 2 and (#list <= few or own == #list), v.id .. " " .. moment .. ": " .. #list .. " of which hers " .. own)
        local paths = {} for _, c in ipairs(list) do check(not paths[c.path], "twice in the list") paths[c.path] = true end
    end end
    -- The long time before: enough strokes that nothing repeats soon.
    for _, m in ipairs({"in3", "out3"}) do check(#L.Takes(who, m) >= 14, m) end for _, m in ipairs({"in4", "out4"}) do check(#L.Takes(who, m) >= 10, m) end end
    check(#mounts >= 3, "the voices' archives are there once a clip is asked for")
elseif scenario == "play" then
    same(#mounts, 0, "nothing is mounted by loading") hooks["InitPostEntity/NLSounds"]() same(#mounts, 5, "the map's load mounts them") hook.GetTable = function() return {} end hooks["InitPostEntity/NLSounds.Muffler"]() same(next(hooks), nil, "and nothing stays")
    local at = Vector(100, 0, 0)
    local seconds = S.Play("water.body", at, 1) check(seconds and seconds > 1, seconds) same(#emitted, 1) same(emitted[1].at, at) check(emitted[1].volume > .9) check(math.abs(emitted[1].pitch - 100) <= 4)
    local _, why = S.Play("no such name", at, 1) same(why, "none") _, why = S.Play("archives", at) same(why, "none") _, why = S.Play(nil, at) same(why, "none")
    _, why = S.Play("glass.tick", Vector(3000, 0, 0), .1) same(why, "far") _, why = S.Play("water.body", Vector(3000, 0, 0), 1) check(why ~= "far", "a big splash is heard far") _, why = S.Play("water.body", at, 1, nil, 0) same(why, "far", "a slider at zero")
    -- the engine's distances, as measured in the game: -4.1 at 320 (its own compression aside), -7.3 at 400, -20 at 1200
    check(math.abs(S.Loss(75, 400) + 7.3) < .1, S.Loss(75, 400)) check(math.abs(S.Loss(75, 1200) + 19.5) < .8, S.Loss(75, 1200)) check(S.Loss(75, 60) > -.3)
    -- ten a frame, forty a second
    frame, now, emitted = 2, now + 10, {} for _ = 1, 30 do S.Play("water.drip", at, .5) end same(#emitted, 10) for i = 1, 100 do frame, now = frame + 1, now + .01 for _ = 1, 5 do S.Play("water.drip", at, .5) end end check(#emitted <= 10 + 10 + 41 and #emitted >= 40, #emitted .. " in a second")
    now, frame, emitted = now + 5, frame + 1, {} local e = entity(5, at) check(S.Play("water.foot", e, .5, 80, .5)) same(emitted[1].ent, e) check(math.abs(emitted[1].pitch - 80) <= 3, emitted[1].pitch) e.valid = false same(select(2, S.Play("water.foot", e, .5)), "none")
    same(next(timers), nil, "no timer")
    -- a walk through broken glass: three at a time over kicks, crunches and the ploughing, each counted for two thirds of its length; a bullet's crack is not of that crowd
    now, frame, emitted = now + 5, frame + 1, {} local first = S.Play("glass.kick", at, 1) check(first and first > 1, first) check(S.Play("glass.step", at, .5)) check(S.Play("glass.kick", at, .5)) same(select(2, S.Play("glass.kick", at, 1)), "busy", "a fourth") same(select(2, S.Play("glass.step", at, 1)), "busy")
    check(S.Play("glass.crack", at, 1) and S.Play("glass.curtain", at, 1), "others are not of the crowd") local wader = entity(9, at) same(select(2, S.Loop("glass.plough", wader)), "busy") now, frame = now + first * .7, frame + 1 check(S.Play("glass.kick", at, 1), "and again")
    now, frame = now + 5, frame + 1 local loop = S.Loop("glass.plough", wader) loop:Set(1) check(S.Play("glass.kick", at, .5) and S.Play("glass.kick", at, .5)) same(select(2, S.Play("glass.kick", at, .5)), "busy", "a loop that is heard counts") loop:Set(0) check(S.Play("glass.kick", at, .5), "one that is silent does not") loop:Stop(0) timers["NLSounds.Loops"]()
    -- thirty pieces that land in the same second: eight of them, then as each has had its time
    now, frame, emitted = now + 5, frame + 1, {} for i = 1, 30 do frame, now = frame + 1, now + 1 / 30 S.Play(i % 3 == 0 and "glass.ring" or "glass.burst", at, .5) end check(#emitted >= 8 and #emitted <= 20, #emitted .. " pieces heard of thirty")
    now, frame, emitted = now + 5, frame + 1, {} for i = 1, 28 do frame, now = frame + 1, now + 1 / 56 S.Play("glass.spray", at, i % 4 == 0 and .9 or .3) end same(#emitted, 3, "clumps of a sheet that come down within half a second")
elseif scenario == "loops" then
    local e = entity(5) local loop = S.Loop("water.pour", e) check(loop) check(timers["NLSounds.Loops"]) same(S.Loop("water.body", e), nil, "no loop") same(S.Loop("water.pour", {valid = false}), nil)
    loop:Set(1) local p = patches[1] check(p.volume > .9) local changes = p.changes for _ = 1, 50 do loop:Set(1) end same(p.changes, changes, "the same said again costs nothing") loop:Set(0) same(p.volume, 0)
    for _ = 1, 20 do now = now + .1 loop:Set(.5) timers["NLSounds.Loops"]() end check(p.playing, "a loop that is talked to goes on")
    now = now + .6 timers["NLSounds.Loops"]() check(not p.playing, "a forgotten one ends") check(loop.gone) loop:Set(1)
    now = now + .3 timers["NLSounds.Loops"]() check(p.stopped, "the fade releases its handle") same(next(timers), nil, "and its timer")
    local other = S.Loop("glass.scrape", e) e.valid = false timers["NLSounds.Loops"]() check(not patches[2].playing, "it goes with its entity") same(next(timers), nil)
    -- one patch of a file on an entity: handed back while it runs, ended where it still fades
    patches = {} local who = entity(3) local first = S.Loop("water.pour", who) first:Set(.8) same(S.Loop("water.pour", who), first, "the one that runs") same(#patches, 1)
    first:Stop(.2) check(patches[1].faded and not patches[1].stopped, "it fades") local second = S.Loop("water.pour", who) check(second ~= first) same(#patches, 2) check(patches[1].stopped, "the fading one ends before the new one begins") second:Set(.5)
    second:Set(0) second:Stop(.2) check(patches[2].stopped and not patches[2].faded, "what is silent needs no fade") first = S.Loop("water.drag", who) first:Set(.5) first:Stop(.1) now = now + 1 S.Loop("water.pour", who):Stop(0) check(not patches[3].stopped, "another file, long faded, is left alone")
    local many = 0 for i = 1, 20 do if S.Loop("water.pour", entity(i)) then many = many + 1 end end same(many, S.LOOPS)
    now=now+1 timers["NLSounds.Loops"]()
    hooks["InitPostEntity/NLSounds"]()
    local actor=entity(71)
    missing=true
    same(S.Loop("slide.c.wood",actor,0),nil,"a mounted bank can lack the selected take")
    same(S.Play("step.heel.wood",actor,.7),nil,"a missing footstep must not replace the game")
    missing=false
    local drag=S.Loop("slide.c.wood",actor,0)
    check(drag and drag:Playing())
    drag:Set(.2,87,.1,.05)
    check(drag.volume>0 and drag.volume<.02,"a low gain still starts")
    drag:Set(1,98,.1,1.5) check(math.abs(drag.volume-.9)<.001,"gain after contact curve")
    reject=true
    same(S.Loop("slide.b.metal",actor,1,drag),nil,"a failed change cannot steal a loop")
    check(drag:Playing())
    reject=false
    local nextLoop=S.Loop("slide.b.metal",actor,1,drag)
    check(nextLoop:Playing() and drag.gone and drag.patch.faded,"one crossfade")
    nextLoop.patch.playing=false now=now+.2 timers["NLSounds.Loops"]()
    check(nextLoop.gone and not next(timers),"lost patch gives back the slot")
    -- The limit was lowered while loops play. What is replaced ends anyway, so a chooser that names it is asked for others.
    local limit=S.LOOPS
    for _,fewer in ipairs({limit-1,3}) do
        S.LOOPS=limit
        local old
        for i=1,limit do old=S.Loop("water.pour",entity(80+i)) end
        S.LOOPS=fewer
        local function first(pool) return pool[old] and old or next(pool) end
        reject=true same(S.Loop("water.drag",old.ent,0,old,first),nil) reject=false
        local n=0 for _ in pairs(S.loops) do n=n+1 end same(n,limit,"a failed start ends nothing")
        local new=S.Loop("water.drag",old.ent,0,old,first)
        n=0 for _ in pairs(S.loops) do n=n+1 end
        check(new and new:Playing() and old.gone,"the replacement plays")
        check(n<=S.LOOPS,n.." loops where "..S.LOOPS.." may play")
        for loop in pairs(S.loops) do loop:Stop(0) end
    end
    S.LOOPS=limit
elseif scenario == "ahead" then
    local simple, handed, cost = {}, {}, .001
    timer.Simple = function(wait, f) simple[#simple + 1] = {at = now + wait, f = f} end
    function SoundDuration(path) check(not handed[path], "handed over twice: " .. path) handed[path] = true handed[#handed + 1] = {path, now} now = now + cost return 1 end
    file.AsyncRead = function() error("never again") end
    -- a sixtieth of a second passes; at most one clip in it, and no two within a twentieth
    local function pass(n) for _ = 1, n or 1 do now = now + 1 / 60 local before, list = #handed, simple simple = {} for _, t in ipairs(list) do if t.at <= now then t.f() else simple[#simple + 1] = t end end check(#handed - before <= 1, "one in a frame") check(#simple <= 1, "one timer") end end
    local function pauses(from) for i = from + 1, #handed do check(handed[i][2] - handed[i - 1][2] >= .05, "too soon: " .. handed[i][2] - handed[i - 1][2]) end end
    check(S.Ready("no such name") and S.Ready("archives") and S.Ready("nothing."), "nothing to hand over") same(#simple, 0)
    same(S.Ready("glass."), false) pass(60) same(#handed, 0, "nothing while the map loads") same(#simple, 0) hooks["InitPostEntity/NLSounds"]() pass(60) same(#handed, 6, "the six that come first") pauses(1) same(handed[1][1], S.Takes(S.bank["glass.break_medium"])[1][S.First("glass.break_medium1", #S.Takes(S.bank["glass.break_medium"])[1]) + 1][1], "the same on every computer") check(S.Ready("glass."), "all is there") same(#simple, 0, "and nothing runs any more")
    for _, h in ipairs(handed) do check(h[1]:find("nlsounds/t/glass/", 1, true) and S.Known(h[1]), h[1]) end pass(60) same(#handed, 6, "each once a map")
    -- the first time one is heard it is the one handed over, whatever the dice; then all of them have their turn
    local at, seen = Vector(100, 0, 0), {} emitted = {} S.Play("glass.break_large", at, 1, nil, nil, 3) check(S.Known(emitted[1].path), "the first is ready: " .. emitted[1].path) local known = emitted[1].path
    for k = 1, 40 do now, frame = now + 1, frame + 1 S.Play("glass.break_large", at, 1, nil, nil, k) seen[emitted[#emitted].path] = true end local n = 0 for _ in pairs(seen) do n = n + 1 end same(n, #S.Takes(S.bank["glass.break_large"])[1], "all takes are heard later") for k = 1, 3 do frame = frame + 1 now = now + 1 S.Play("glass.break_large", at, 1, nil, nil, 1) end same(emitted[#emitted].path, emitted[#emitted - 1].path, "the same dice, the same take")
    -- a pane that breaks out of hearing does not use up the one that was handed over
    same(select(2, S.Play("glass.break_medium", Vector(90000, 0, 0), 1, nil, nil, 2)), "far") now, frame = now + 1, frame + 1 S.Play("glass.break_medium", at, 1, nil, nil, 2) check(S.Known(emitted[#emitted].path), "the first one that is heard")
    -- not while something of ours sounds
    now = now + 1 local start = #handed S.Ready("water.") for _ = 1, 30 do frame = frame + 1 S.Play("glass.tick", at, .5) pass() end same(#handed, start, "a pane is breaking") pass(60) same(#handed, start + 6, "then the six of the water") pauses(start + 1)
    -- a slow disk: a hundred times what it took
    cost = .02 start = #handed S.Ready({"nlsounds/a.wav", "nlsounds/b.wav", 5, "nlsounds/a.wav"}) pass(300) same(#handed, start + 2) check(handed[start + 2][2] - handed[start + 1][2] >= 2, "a pause on a slow disk") cost = .001
    -- a voice: the seven that come first, those its first dice means, on the server as here
    start = #handed same(S.Voices.Ready("sakura"), false) pass(60) same(#handed, start + 7, "seven clips, not a whole voice") check(S.Voices.Ready("sakura")) local own = 0
    for i, m in ipairs({"hurt1", "hurt2", "startle", "land", "effort", "in2", "out2"}) do local clip = S.Voices.Clip("sakura", m, S.Voices.Dice("sakura", m)) same(handed[start + i][1], clip.path, "the first " .. m) check(S.Known(clip.path)) end
    local moved = 0 for _, m in ipairs({"hurt1", "hurt2", "startle", "land"}) do local a = S.Voices.First("sakura", m) map = "gm_elsewhere" if S.Voices.First("sakura", m) ~= a then moved = moved + 1 end map = "gm_somewhere" end check(moved > 0, "another map begins with others")
    check(S.Voices.Ready(nil) and S.Voices.Ready("nobody") ~= nil) pass(120) same(#simple, 0)
elseif scenario == "absent" then
    hooks["InitPostEntity/NLSounds"]() check(not S.Has("water.body")) same(select(2, S.Play("water.body", Vector(1, 0, 0), 1)), "none") check(S.Has("step.shoe.concrete"), "the game's own files are always there") check(S.Play("step.shoe.concrete", Vector(1, 0, 0), 1)) same(S.Loop("water.pour", entity(1)), nil) same(#mounts, 0)
    same(#S.Voices.List(), 0, "no voices without their archives") same(S.Voices.Clip("sakura", "hum", 1), nil) check(S.Voices.Dice("sakura", "hum") >= 0)
    -- one of the three is missing: none, so that nobody's lips move without a sound
    there, S = true, nil dofile(folder .. "/autorun/nlsounds.lua") S = NLSounds local exists = file.Exists file.Exists = function(path, where) if path:find("men.gma", 1, true) and not path:find("women", 1, true) then return false end return exists(path, where) end
    same(#S.Voices.List(), 0, "one archive missing") same(S.Voices.Clip("sakura", "hum", 1), nil) check(S.Play("water.body", Vector(100, 0, 0), 1), "the others sound")
elseif scenario == "beside" then
    -- a muffler that answers every sound is asked last, in either realm, and our own sounds in plain sight go past it
    local table_, wall = {EntityEmitSound = {}}, false
    local V2 = getmetatable(Vector(0, 0, 0)) function V2:DistToSqr(o) return self:Distance(o) ^ 2 end
    hook = {Add = function(e, id, f) table_[e] = table_[e] or {} table_[e][id] = f end, Remove = function(e, id) if table_[e] then table_[e][id] = nil end end, GetTable = function() return table_ end}
    util.TraceLine = function(t) check(t.start and t.endpos) if wall then return {Hit = true, HitPos = Vector(50, 0, 0)} end return {Hit = false, HitPos = t.endpos} end
    local function call(sound) for _, f in pairs(table_.EntityEmitSound) do local r = f(sound) if r ~= nil then return r end end local f = GAMEMODE.EntityEmitSound if f then return f(GAMEMODE, sound) end end
    for _, realm in ipairs({"client", "server"}) do
        CLIENT, SERVER = realm == "client", realm == "server" GAMEMODE, NLSounds, table_.EntityEmitSound = {}, nil, {} dofile(folder .. "/autorun/nlsounds.lua")
        local got = {} local name = realm == "client" and "~~SMEMuffler" or "!!SMEMuffler" hook.Add("EntityEmitSound", name, function(s) got[#got + 1] = s.SoundName return realm == "client" end)
        table_.InitPostEntity["NLSounds.Muffler"]() same(table_.InitPostEntity["NLSounds.Muffler"], nil, "once") same(table_.EntityEmitSound[name], nil, "not among the others any more")
        hook.Add("EntityEmitSound", "MMDHL.BodySound", function(s) if s.SoundName:find("body_medium", 1, true) then return false end end)
        same(call({SoundName = "physics/body/body_medium_impact_soft1.wav", Pos = Vector(1, 0, 0)}), false, "ours is asked first") same(#got, 0, realm .. ": and the muffler not at all")
        same(call({SoundName = "weapons/pistol/pistol_fire2.wav"}), realm == "client", "whatever nobody answers is its as before") same(#got, 1)
        local own = {SoundName = "nlsounds/b/c/concrete/torso_hard_01.wav", Pos = Vector(200, 0, 0)}
        if realm == "client" then same(call(own), nil, "a fall in plain sight") same(#got, 1) wall = true same(call(own), true, "behind a wall") wall = false own.Pos, own.Entity = nil, entity(4, Vector(200, 0, 0)) same(call(own), nil, "a voice or a loop on a body in plain sight") wall = true same(call(own), true) wall = false own.Entity = nil same(call(own), true, "nobody knows where") else same(call(own), false) end
    end
    -- a gamemode with an answer of its own keeps it; without a muffler nothing is touched
    CLIENT, SERVER = true, false GAMEMODE, NLSounds, table_.EntityEmitSound = {EntityEmitSound = function(_, s) if s.SoundName == "x" then return false end end}, nil, {} dofile(folder .. "/autorun/nlsounds.lua") local was = GAMEMODE.EntityEmitSound
    table_.InitPostEntity["NLSounds.Muffler"]() same(GAMEMODE.EntityEmitSound, was, "nobody here") hook.Add("EntityEmitSound", "~~SMEMuffler", function() return true end) NLSounds.MufflerLast() same(call({SoundName = "x"}), false) same(call({SoundName = "y"}), true)
    -- it hangs its hook up again in the middle of a map: then it ends the hook for the others as it does by itself, and is asked once
    local times = 0 hook.Add("EntityEmitSound", "~~SMEMuffler", function() times = times + 1 return true end) same(call({SoundName = "z"}), true) same(times, 1, "once")
    -- the switch: off, its hook stays where it is, on either side; kept by the server and the same for everybody
    same(#convars.nlsounds_muffler_last.flags, 2) convars.nlsounds_muffler_last.value = "0"
    for _, client in ipairs({true, false}) do
        CLIENT, SERVER = client, not client GAMEMODE, NLSounds, table_.EntityEmitSound = {}, nil, {} dofile(folder .. "/autorun/nlsounds.lua") local own = function() return client end hook.Add("EntityEmitSound", "!!SMEMuffler", own)
        table_.InitPostEntity["NLSounds.Muffler"]() same(table_.EntityEmitSound["!!SMEMuffler"], own, "left alone") same(GAMEMODE.EntityEmitSound, nil) same(table_.InitPostEntity["NLSounds.Muffler"], nil)
    end
else error("no such scenario") end
same(math.random(), expected, "sound selection consumed gameplay randomness")
print("PASS " .. scenario)
