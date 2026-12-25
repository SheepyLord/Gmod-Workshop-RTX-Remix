-- How the player's settings for wet things reach the Model Hotloader's characters: the shipped secondary_water.lua with a
-- stand-in game and binary module. luajit hotloader_wetness_harness.lua <mmdhl lua folder> <scenario>; prints PASS <scenario>.
local dir, scenario = arg[1], arg[2]
assert(dir and scenario, "usage: hotloader_wetness_harness.lua <mmdhl folder> <scenario>")
local function eq(a, b, why) if a ~= b then error((why or "") .. ": " .. tostring(a) .. " ~= " .. tostring(b), 2) end end
bit = require("bit")
CONTENTS_WATER, CONTENTS_SLIME = 32, 16
function istable(v) return type(v) == "table" end
function isfunction(v) return type(v) == "function" end
function isnumber(v) return type(v) == "number" end
function math.Clamp(v, lo, hi) return math.max(lo, math.min(hi, v)) end
local now, asked, buoyancy, level = 50, 0, false, 75
function RealTime() return now end
function Vector(x, y, z) return {x = x, y = y, z = z} end
util = {PointContents = function(v) asked = asked + 1 return v.z <= level and CONTENTS_WATER or 0 end}
function GetConVar(name) assert(name == "mmdhl_secondary_buoyancy", name) return {GetBool = function() return buoyancy end} end

-- The binary module: what it was told. Newer ones have WetSettings, and answer SetWet() by it.
local told, heights, dried, settings, shows = 0, {}, {}, nil, true
local native = {
    SetSecondaryWater = function(instance, z) heights[instance] = {z = z, times = (heights[instance] and heights[instance].times or 0) + 1} return true end,
    SetWet = function(instance, amount)
        if instance == nil then return shows and (settings == nil or settings[1]) end
        assert(amount == 0) dried[instance] = (dried[instance] or 0) + 1 return true
    end,
    WetSettings = function(on, strength, seconds)
        assert(type(on) == "boolean" and strength >= 0 and strength <= 1 and seconds >= 5 and seconds <= 600, "refused")
        told, settings = told + 1, {on, strength, seconds} return true
    end,
}
mmdhl = {native = native, GetInstance = function(ent) return ent.id end, IsMMD = function(ent) return ent.id ~= nil end}
local hooks = {}
hook = {Add = function(event, id, fn) hooks[event] = fn end}
-- RTX Water's page
local amount, seconds = 1, 90
RTXWater = {WetAmount = function() return amount end, WetSeconds = function() return seconds end}
dofile(dir .. "/secondary_water.lua")

local people = {}
for i = 1, 6 do people[i] = {id = i, WorldSpaceCenter = function() return Vector(0, 0, 40) end} end
local palette = {}
for i = 1, 3 do palette[i] = {GetTranslation = function() return {z = i * 25} end} end
local function run(time)
    for _ = 1, math.floor(time * 60 + .5) do now = now + 1 / 60 for _, ent in ipairs(people) do mmdhl.UpdateSecondaryWater(ent, palette) end end
end
local function silent(why) asked = 0 run(2) eq(asked, 0, why) end

local S = {}
S.told = function()
    run(3) eq(told, 1, "told once for everybody") eq(settings[1], true, "on") eq(settings[2], 1, "in full") eq(settings[3], 90, "as made")
    assert(math.abs(heights[3].z - 75) < .25, "the water's height") eq(heights[3].times, 1, "sent once while it stays")
    amount = .4 run(.3) eq(told, 2, "a change") eq(settings[2], .4, "less") seconds = 30 run(.3) eq(told, 3, "another") eq(settings[3], 30, "sooner") run(5) eq(told, 3, "and then no more")
    seconds = 9000 run(.3) eq(settings[3], 600, "never a number the module refuses") amount = 7 run(.3) eq(settings[2], 1, "nor this one")
end
S.off = function()
    run(1) assert(asked > 0, "the water is asked for its height") amount = 0 run(.3)
    eq(settings[1], false, "off") for i = 1, 6 do eq(heights[i].z, nil, "its height is taken back") end silent("nobody asks the water any more")
    local times = heights[1].times run(2) eq(heights[1].times, times, "nor tells the module") eq(next(dried), nil, "the module dries them itself")
    -- hair that floats needs the height all the same
    buoyancy = true run(.3) assert(asked > 0, "for the hair") eq(settings[1], false, "still nobody gets wet") buoyancy = false run(.3) silent("and again nothing")
    amount = 1 run(.3) eq(settings[1], true, "on again") assert(asked > 0 and heights[1].z, "and the height is there")
end
S.older = function()
    -- a module from before WetSettings: nobody new gets wet, and whoever is wet is dried by hand, once
    native.WetSettings = nil run(1) assert(heights[1].z, "wet as made") amount = 0 run(.3)
    for i = 1, 6 do eq(dried[i], 1, "dried") eq(heights[i].z, nil, "no water") end silent("nothing is asked") eq(dried[1], 1, "once")
    amount = 1 run(.3) assert(heights[1].z, "and back")
end
S.alone = function()
    -- without RTX Water, or with one from before its settings: as made
    RTXWater = nil run(1) eq(settings[1], true, "on") eq(settings[2], 1, "in full") eq(settings[3], 90, "as made")
    RTXWater = {} run(1) eq(told, 1, "the same")
    -- a renderer that shows nothing wet: the water is not asked
    shows = false run(.3) silent("nobody could see it")
end
S.touch = function()
    -- a splash and the rain reach her, as RTX Water says; nobody else, and nobody while nobody may get wet
    local wetted = {} native.WetTouch = function(...) wetted[#wetted + 1] = {...} return true end run(.3)
    local answer = hooks.RTXWater_Touch(people[3], "splash", 1, 2, 3, 80, 40, .5) eq(answer, nil, "the others who listen are asked, too")
    eq(#wetted, 1, "she") for i, v in ipairs({3, "splash", 1, 2, 3, 80, 40, .5}) do eq(wetted[1][i], v, "as it was said, " .. i) end
    hooks.RTXWater_Touch({}, "rain", 0, 0, -1, 0, 0, 1) eq(#wetted, 1, "not one of the game's own") hooks.RTXWater_Touch({id = 0}, "rain", 0, 0, -1, 0, 0, 1) eq(#wetted, 1, "nor one that is not made yet")
    amount = 0 run(.3) hooks.RTXWater_Touch(people[1], "rain", 0, 0, -1, 0, 0, 1) eq(#wetted, 1, "off is off") amount = 1 run(.3) hooks.RTXWater_Touch(people[1], "rain", 0, 0, -1, 0, 0, 1) eq(#wetted, 2, "and on again")
    native.WetTouch = nil hooks.RTXWater_Touch(people[1], "rain", 0, 0, -1, 0, 0, 1) -- an older module: nothing, and no error
end
S.none = function()
    -- a module that knows nothing of water: nothing happens at all
    native.SetSecondaryWater = nil run(1) eq(told, 0, "not told") eq(asked, 0, "not asked")
end
assert(S[scenario], "no such scenario")()
print("PASS " .. scenario)
