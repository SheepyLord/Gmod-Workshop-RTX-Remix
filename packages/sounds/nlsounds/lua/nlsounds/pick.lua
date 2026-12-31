-- Which take of which name (both realms; no sound is played here, no file is opened).
--
-- bank.lua holds the names (S.bank): a group is {a = archive or nil for the game's own files, n = the name its files begin with, or
-- f = {{path, ...} a tier}, ms = {"653 702" the takes' lengths a tier}, level = dB, quiet = loudness at strength 0, gain = loudness,
-- loop = true, turn = percent of pitch it changes by itself}. The tiers are light to heavy; strength picks one.
-- voices.lua and its parts hold the voices (S.voiceData): see S.Voices below. All of these files are made by tools/sound/build_sounds.py.
local S = NLSounds
local floor, min, max = math.floor, math.min, math.max
S.ROOT = "nlsounds/"
S.bank = include("nlsounds/bank.lua")
S.voiceData = include("nlsounds/voices.lua")
for i = 1, S.voiceData.parts do
    local name = "nlsounds/voices_" .. i .. ".lua"
    if SERVER then AddCSLuaFile(name) end
    for who, clips in pairs(include(name)) do S.voiceData.clips[who] = clips end
end

-- A group's takes, put together at its first use: {{path, seconds}, ...} a tier.
local function takes(g)
    local t = {}
    for tier, lengths in ipairs(g.ms) do
        local list, i = {}, 0
        for ms in string.gmatch(lengths, "%d+") do
            i = i + 1
            list[i] = {g.f and g.f[tier][i] or string.format("%s%s_%d_%02d.wav", S.ROOT, g.n, tier, i), tonumber(ms) / 1000}
        end
        t[tier] = list
    end
    g.t, g.last = t, {}
    return t
end
S.Takes = takes

-- The game and other add-ons use Lua's global generator. A listener who
-- rejects a take must not change the next grip or step. Keep sound-only
-- draws local and separate the voice shuffle from physical effects.
local function stream(label)
    local seed
    return function()
        seed = (seed or S.First(label, 2147483646) + 1) * 16807 % 2147483647
        return (seed - 1) / 2147483646
    end
end
S.Variation = stream("effects")
local voiceRoll = stream("voices")

-- Chooses: the same dice gives the same take on every computer; without one it is thrown here, never the same take twice running.
function S.Choose(g, strength, dice)
    local t = g.t or takes(g)
    local tiers = #t
    local tier = tiers > 1 and min(tiers, 1 + floor(max(0, strength) * tiers)) or 1
    local list = t[tier]
    local n = #list
    local i
    if dice then i = floor(dice) % n + 1
    else
        i = 1 + floor(S.Variation() * n)
        if i == g.last[tier] then i = i % n + 1 end
        g.last[tier] = i
    end
    return list[i], tier
end
-- Where something with n takes begins on a map, 0 to n - 1: the same on every computer, another one on another map or day.
function S.First(what, n) return tonumber(util.CRC(what .. game.GetMap() .. os.date("%j"))) % n end
-- How loud, 0 to 1, for a strength.
function S.Loudness(g, strength)
    local quiet = g.quiet or 1
    return (quiet + (1 - quiet) * min(1, max(0, strength)) ^ 1.3) * (g.gain or 1)
end
-- path, level (dB), volume (0 to 1), seconds, pitch (percent); nil when there is no such name.
function S.Pick(name, strength, dice)
    local g = isstring(name) and name ~= "archives" and S.bank[name]
    if not g then return nil end
    strength = strength or .5
    local take = S.Choose(g, strength, dice)
    return take[1], g.level, S.Loudness(g, strength), take[2], 100
end

-- Voices ------------------------------------------------------------------------------------------------------------------------
-- S.voiceData = {list = {{id=, name=, gender=, style=, temper=, hz=, timbre=, kin=, turn=}, ...}, kinds = {[moment] = {kind=, level=,
--   gain=}}, clips = {[voice or timbre] = {[moment] = {"<ms>:<mouth>" or "<ms>:<mouth>|<file of another moment>", ...}}}}.
-- The mouth: one character a thirtieth of a second, S.Voices.MOUTH. What a voice has nothing of its own for comes from its timbre (breaths:
-- air without a tone fits everybody) or from its nearest relative in pitch, turned to its own height (turn, percent).
local V = {}
S.Voices = V
V.BANK_VERSION = 2
V.ROOT = S.ROOT .. "v2/"
V.MOUTH = {}
do -- "#" is silence, "c" the loudest: 64 steps of characters that need no escape (no quotation mark, no backslash)
    local at = 0
    for c = 35, 126 do
        if c ~= 92 and at < 64 then V.MOUTH[c] = string.char(floor(at / 63 * 255 + .5)) at = at + 1 end
    end
end
local byVoice = {}
local made = {} -- voice .. moment -> list of clips
-- The voices are there when their archives are: on the disk for a server, mounted for a game that plays them (play.lua does that while a
-- map loads). One that is missing, in a damaged install, counts as none at all: whoever asks keeps the game's own sounds, as everywhere.
local here
local none = {}
function S.Lies(name)
    local a = S.bank.archives[name]
    for i = 1, a and #a.paths or 0 do if file.Exists(a.paths[i], "MOD") then return a.paths[i] end end
    return nil
end
function V.Here()
    if here == nil then
        here = true
        for _, name in ipairs({"cries", "women", "men"}) do
            local archive = S.bank.archives[name]
            if not archive or not archive.probe or archive.probe:sub(1, #V.ROOT) ~= V.ROOT then
                here = false
                break
            end
            local there
            if CLIENT then there = S.Open(name) else there = S.Lies(name) end
            if not there then here = false end
        end
    end
    return here
end
function V.List() return V.Here() and S.voiceData.list or none end
local function voice(id)
    if next(byVoice) == nil then for _, v in ipairs(S.voiceData.list) do byVoice[v.id] = v end end
    return byVoice[id]
end
-- The takes one of them has of a moment, added to a list as this voice says them, up to `most`.
local function add(list, v, from, moment, kind, most)
    local of = from and S.voiceData.clips[from]
    local rows = of and of[moment]
    if not rows then return false end
    -- (Air that all share comes from a throat of her size.)
    local turn = from == v.id and 100 or from == v.timbre and floor(V.Throat(v.id) * 100 + .5) or v.turn or 100
    for i, row in ipairs(rows) do
        if #list >= most then break end
        local ms, mouth, other = string.match(row, "^(%d+):([^|]*)|?(.*)$")
        list[#list + 1] = {path = string.format("%s%s/%s.wav", V.ROOT, from, other ~= "" and other or string.format("%s_%02d", moment, i)), seconds = tonumber(ms) / 1000,
            env = (string.gsub(mouth, ".", function(c) return V.MOUTH[string.byte(c)] end)), rate = 30, kind = kind.kind,
            level = kind.level, gain = kind.gain, pitch = turn}
    end
    return true
end
-- What somebody says again and again while she holds on for a minute, and most voices have twice or three times: below four of her own, her
-- nearest relative's are added at her height.
V.FEW = {strain = 4, sigh = 4, shiver = 4, cough = 4, fear = 4}
local function build(v, moment)
    local kind = S.voiceData.kinds[moment]
    if not kind then return false end
    for _, from in ipairs({v.id, v.timbre or false, v.kin or false}) do
        local list = {}
        if add(list, v, from, moment, kind, 1e9) then
            local few = from == v.id and v.kin and v.kin ~= v.id and V.FEW[moment]
            if few and #list < few then add(list, v, v.kin, moment, kind, few) end
            return list
        end
    end
    return false
end
local function clips(id, moment)
    if not id or not S.voiceData.kinds[moment] then return false end
    local v = voice(id)
    if not v or not V.Here() then return false end
    local of = made[id]
    if not of then of = {} made[id] = of end
    local list = of[moment]
    if list == nil then list = build(v, moment) of[moment] = list end
    return list
end
-- The dice a moment begins with on a map: the same on the server, which throws it, and in each game, which has that clip handed over to the
-- engine ahead (play.lua). Another one on another map or day.
function V.First(id, moment)
    local list = clips(id, moment)
    return list and S.First(id .. moment, #list) or 0
end
-- All takes a voice has of a moment, as Clip gives them; nil when nobody has anything for it. Read only.
function V.Takes(id, moment) return clips(id, moment) or nil end
-- How small her throat is, by the height she speaks at: what turns air that all share (.88 to 1.14).
function V.Throat(id)
    local v = voice(id)
    return v and v.hz and min(1.14, max(.88, (v.hz / (v.gender == "male" and 110 or 270)) ^ .3)) or 1
end
-- The same clip for the same three on every computer; nil when nobody has anything for it.
function V.Clip(id, moment, n)
    local list = clips(id, moment)
    if not list then return nil end
    return list[(floor(n or 0) % #list) + 1]
end
-- A client may hear a voiced exertion cue instead of the shared tired breath.
-- The supplied dice belong to the base cue. Rotate the other takes separately
-- without changing the server's bag, its prewarmed first take or the network.
local alternatives = {}
function V.Alternate(id, moment, dice)
    local list = clips(id, moment)
    if not list then return nil end
    local group = alternatives[list]
    if not group then
        group = {}
        for i, clip in ipairs(list) do group[i] = clip end
        alternatives[list] = group
    end
    local count = group.left or 0
    if count == 0 then count = #group end
    local i = floor(dice or 0) % count + 1
    if count > 1 and group[i] == group.previous then i = i % count + 1 end
    group[i], group[count] = group[count], group[i]
    group.left, group.previous = count - 1, group[count]
    return group[count]
end
-- Each role has a shuffled bag. A physical take may appear in more than one
-- role, so remember the most recent path on the actor as well. The weak key
-- does not keep dead actors alive. Previews without an actor use the voice row.
local bags = {}
local recent = setmetatable({}, {__mode = "k"})
local function fill(bag, n)
    for i = 1, n do bag[i] = i - 1 end
    for i = n, 2, -1 do local j = 1 + floor(voiceRoll() * i) bag[i], bag[j] = bag[j], bag[i] end
    if n > 1 and bag[n] == bag.last then bag[n], bag[1] = bag[1], bag[n] end
end
local function distinct(bag, list, previous)
    local tail = #bag
    if list[bag[tail] + 1].path ~= previous then return true end
    local alternate
    for i = tail - 1, 1, -1 do
        if list[bag[i] + 1].path ~= previous then
            alternate = i
            if bag[i] ~= bag.last then break end
        end
    end
    if not alternate then return false end
    bag[tail], bag[alternate] = bag[alternate], bag[tail]
    return true
end
function V.Dice(id, moment, actor)
    local list = clips(id, moment)
    if not list or #list == 0 then return 0 end
    local n, bag = #list, bags[list]
    if not bag then
        bag = {}
        bags[list] = bag
        fill(bag, n)
        local first = V.First(id, moment)
        for i = 1, n do if bag[i] == first then bag[i], bag[n] = bag[n], bag[i] break end end
    elseif #bag == 0 then fill(bag, n) end
    local owner = type(actor) == "table" and actor or byVoice[id]
    local previous = recent[owner]
    if previous and n > 1 and not distinct(bag, list, previous) and #bag < n then
        -- The only remaining recording just played through another role. Count
        -- it as heard, open a fresh bag and try once. A singleton stays playable.
        fill(bag, n)
        distinct(bag, list, previous)
    end
    local i = bag[#bag]
    bag[#bag] = nil
    bag.last = i
    recent[owner] = list[i + 1].path
    return i + n * floor(voiceRoll() * max(1, floor(4096 / n)))
end
