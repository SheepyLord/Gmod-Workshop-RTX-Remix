-- What a player can turn down or off in RTX Water (cl_options.lua), how it reaches the renderer (the companion's
-- renderer_options.lua), what wetness does with it (cl_wet.lua) and the page (cl_menu.lua): the shipped files with a stand-in game.
-- luajit rtx_water_options_harness.lua <rtx_water lua folder> <companion lua folder> <scenario>; prints PASS <scenario>.
-- Time passes only by run(seconds); settings and files outlive a map (map()), as they do in the game.
local dir, companion, scenario = arg[1], arg[2], arg[3]
assert(dir and companion and scenario, "usage: rtx_water_options_harness.lua <lua/rtx_water> <companion/lua> <scenario>")
local function eq(a, b, why) if a ~= b then error((why or "") .. ": " .. tostring(a) .. " ~= " .. tostring(b), 2) end end
local function near(a, b, why, by) if not a or math.abs(a - b) > (by or 1e-3) then error((why or "") .. ": " .. tostring(a) .. " is not " .. tostring(b), 2) end end

local STUB = newproxy(true)
do
    local mt = getmetatable(STUB)
    mt.__index = function() return STUB end
    mt.__call = function() return STUB end
    mt.__concat = function(a, b) return tostring(a) .. tostring(b) end
end
local ABSENT = {RTXWaterNative = true, RTXWater = true, RTXWater_Data = true, NATIVELOADER_RENDERER = true, NATIVELOADER_I18N = true, RemixConfig = true, mmdhl = true}
setmetatable(_G, {__index = function(_, name)
    if ABSENT[name] then return nil end
    if type(name) == "string" and name:match("^[A-Z][A-Z0-9_]*$") then return 0 end
    return STUB
end})
CLIENT, SERVER = true, false
function istable(v) return type(v) == "table" end
function isstring(v) return type(v) == "string" end
function isfunction(v) return type(v) == "function" end
function Color(r, g, b, a) return {r = r, g = g, b = b, a = a} end
function math.Clamp(v, lo, hi) return math.max(lo, math.min(hi, v)) end
string.Explode = function(sep, s) local t = {} for w in (s .. sep):gmatch("(.-)" .. sep) do t[#t + 1] = w end return t end
bit = require("bit")

-- What outlives a map: the saved settings and the files under data/.
local saved, files, defaults, limits = {}, {}, {}, {}
SAVED, FILES, WRITES = saved, files, 0
file = {
    Exists = function(path, where)
        if where == "LUA" then return path == "nativeloader/renderer_options.lua" end
        return files[path] ~= nil
    end,
    Size = function(path) return files[path] and #files[path] or -1 end,
    Read = function(path) return files[path] end,
    CreateDir = function() end,
    Write = function(path, text) files[path] = text WRITES = WRITES + 1 end,
}
local NOW, FRAME, hooks, timers, callbacks, commands
local function set(name, value)
    local old, l = saved[name], limits[name]
    value = tostring(value)
    if l and l[1] and tonumber(value) and tonumber(value) < l[1] then value = tostring(l[1]) end
    if l and l[2] and tonumber(value) and tonumber(value) > l[2] then value = tostring(l[2]) end
    if old == value then return end
    saved[name] = value
    for _, fn in pairs(callbacks[name] or {}) do fn(name, old, value) end
end
SET = set
local function object(name)
    return {GetName = function() return name end, GetString = function() return saved[name] end, GetDefault = function() return defaults[name] end,
        GetFloat = function() return tonumber(saved[name]) or 0 end, GetInt = function() return math.floor(tonumber(saved[name]) or 0) end,
        GetBool = function() return (tonumber(saved[name]) or 0) ~= 0 end, SetString = function(_, v) set(name, v) end, SetInt = function(_, v) set(name, v) end}
end
function CreateClientConVar(name, default, keep, _, _, lo, hi)
    defaults[name], limits[name] = default, {lo, hi}
    if saved[name] == nil then saved[name] = default end
    return object(name)
end
function GetConVar(name) if saved[name] ~= nil then return object(name) end end
function RunConsoleCommand(name, ...) if commands[name] then commands[name](nil, name, {...}) else assert(saved[name] ~= nil, "no such setting: " .. tostring(name)) set(name, (...)) end end
function CurTime() return NOW end
function RealTime() return NOW end
function EyePos() return {x = 0, y = 0, z = 0} end
function IsValid(e) return e ~= nil and e ~= STUB and e.valid ~= false end
hook = {Add = function(event, id, fn) hooks[event] = hooks[event] or {} hooks[event][id] = fn end, Remove = function(event, id) if hooks[event] then hooks[event][id] = nil end end,
    Run = function(event, ...) for _, fn in pairs(hooks[event] or {}) do local answer = fn(...) if answer ~= nil then return answer end end end}
timer = {Create = function(id, every, times, fn) timers[id] = {at = NOW + every, every = every, left = times, fn = fn} end, Remove = function(id) timers[id] = nil end,
    Exists = function(id) return timers[id] ~= nil end, Simple = function(after, fn) timers[{}] = {at = NOW + after, every = after, left = 1, fn = fn} end}
cvars = {AddChangeCallback = function(name, fn, id) callbacks[name] = callbacks[name] or {} callbacks[name][id or #callbacks[name] + 1] = fn end}
concommand = {Add = function(name, fn) commands[name] = fn end}
include = function(path) assert(path == "nativeloader/renderer_options.lua", path) return dofile(companion .. "/" .. path) end

-- The renderer: what it was told, which options it has, and since when it can be asked.
TOLD, LACKS = {}, {}
local function remix(at)
    TOLD.at = at or 0
    RemixConfig = {SetConfigVariable = function(option, text)
        TOLD.asked = (TOLD.asked or 0) + 1
        if LACKS[option] then return false end
        TOLD[option] = text TOLD.taken = (TOLD.taken or 0) + 1
        return true
    end, GetConfigVariable = function() return "" end}
end
local function run(seconds, each)
    local till = NOW + seconds
    while NOW < till - 1e-9 do
        NOW, FRAME = NOW + 1 / 120, FRAME + 1
        for id, t in pairs(timers) do
            if NOW >= t.at - 1e-9 then
                t.at = NOW + t.every
                if t.left > 0 then t.left = t.left - 1 if t.left == 0 then timers[id] = nil end end
                t.fn()
            end
        end
        for _, fn in pairs(hooks.Think or {}) do fn() end
        if each then each() end
    end
end

-- A map starts: a new Lua state, the same settings and files. Of the water add-on only what these files ask for is there.
local W
local function map()
    NOW, FRAME, hooks, timers, callbacks, commands = 100, 1, {}, {}, {}, {}
    NATIVELOADER_RENDERER, RTXWater, RTXWater_Data = nil, {}, {order = {types = {"lake"}, waves = {"calm"}}, types = {lake = {label = "Lake"}}, waves = {calm = {label = "Calm"}}}
    W = RTXWater
    W.cv = {}
    for _, c in ipairs {{"enable", "rtx_water_enable", "1"}, {"splashes", "rtx_water_splashes", "1"}, {"interaction", "rtx_water_interaction", "1"}, {"light", "rtx_water_light", "100"}} do
        W.cv[c[1]] = CreateClientConVar(c[2], c[3], true, false, "", 0, 1000)
    end
    REFRESHED = 0
    W.ScheduleRefresh = function() REFRESHED = REFRESHED + 1 end
    -- (as cl_core.lua)
    concommand.Add("rtx_water_reset", function() for _, c in pairs(W.cv) do RunConsoleCommand(c:GetName(), c:GetDefault()) end end)
    dofile(dir .. "/cl_options.lua")
    for _, c in ipairs {{"lens", "rtx_water_lens", "1"}, {"sounds", "rtx_water_sounds", "1"}} do W.cv[c[1]] = CreateClientConVar(c[2], c[3], true, false, "", 0, 1) end
    hook.Run("InitPostEntity")
    return W
end
local function told(option) return TOLD["rtx.gmod.water." .. option] end

local S = {}

-- One number for each effect; the large switch answers for all of them and touches none.
S.share = function()
    map()
    local ids = {}
    for _, e in ipairs(W.EFFECTS) do
        ids[#ids + 1] = e.id
        eq(W.Share(e.id), 1, e.id .. " as made")
        assert(GetConVar(e.name), e.name .. " is not there") eq(GetConVar(e.name):GetDefault() == (e.most and "100" or "1"), true, e.name .. "'s default")
    end
    for _, id in ipairs {"wet", "prints", "shore", "foam", "mist", "drips", "bubbles", "rings", "caustics", "thrown", "shafts", "splashes", "lens", "sounds"} do assert(W.EFFECT[id], id .. " is missing") end
    SET("rtx_water_mist", "35") near(W.Share("mist"), .35, "a third")
    SET("rtx_water_foam", "500") near(W.Share("foam"), 2, "no more than twice")
    SET("rtx_water_wet", "400") near(W.Share("wet"), 1.5, "half as much again is the most") near(W.WetAmount(), 1, "but nothing is wetter than wet")
    SET("rtx_water_wet", "60") near(W.WetAmount(), .6, "an older renderer is told less") W.Knows = function(id, option) return id == "wet" and option == "rtx.gmod.wetStrength" end
    near(W.WetAmount(), 1, "one that has the strength itself is told how wet it is") SET("rtx_water_wet", "0") eq(W.WetAmount(), 0, "off is off for both")
    SET("rtx_water_drips", "0") eq(W.Share("drips"), 0, "off")
    SET("rtx_water_sounds", "0.4") near(W.Share("sounds"), .4, "a loudness")
    SET("rtx_water_splashes", "0") eq(W.Share("splashes"), 0, "an older switch")
    eq(W.Share("nothing of this name"), 1, "a name nobody knows is as made")
    near(W.WetSeconds(), 90, "until dry") SET("rtx_water_wet_seconds", "9999") near(W.WetSeconds(), 600, "ten minutes at most") SET("rtx_water_wet_seconds", "1") near(W.WetSeconds(), 5, "five seconds at least")
    local heard = {} hook.Add("RTXWater_OptionsChanged", "test", function(id) heard[id] = (heard[id] or 0) + 1 end)
    SET("rtx_water_effects", "0")
    for _, id in ipairs(ids) do eq(W.Share(id), 0, id .. " with the large switch off") eq(heard[id], 1, id .. " was told") end
    eq(REFRESHED, 1, "the splashes are configured anew")
    eq(SAVED.rtx_water_mist, "35", "the player's own number is kept")
    SET("rtx_water_effects", "1") near(W.Share("mist"), .35, "and is back")
    heard = {} SET("rtx_water_mist", "36") eq(heard.mist, 1, "one is told") eq(heard.foam, nil, "the others not")
    heard = {} SET("rtx_water_wet_seconds", "60") eq(heard.wet, 1, "the time is wetness's")
    RunConsoleCommand("rtx_water_reset")
    for _, id in ipairs(ids) do eq(W.Share(id), 1, id .. " after the reset") end
    near(W.WetSeconds(), 90, "and the time")
end

-- What nobody changed on our page stays with the Remix menu; what somebody did change is told at each start from then on.
S.renderer = function()
    remix() map() run(40)
    eq(TOLD.asked, nil, "nothing is written while everything is as made") eq(WRITES, 0, "no file") eq(next(timers), nil, "no timer is left")
    SET("rtx_water_shore", "50") eq(TOLD.asked, nil, "not in the middle of the change") run(.2)
    eq(told("shoreReach"), "1.000", "half the wet edge") eq(TOLD.taken, 1, "and nothing else")
    SET("rtx_water_rings", "0") SET("rtx_water_foam", "0") run(.2)
    eq(told("rings"), "False", "no rings") eq(told("foam"), "False", "no foam")
    SET("rtx_water_shore", "100") run(.2) eq(told("shoreReach"), "2.000", "back as made")
    eq(told("lightStrength"), nil, "never the light, which nobody touched") eq(told("thrownLight"), nil, "nor what it throws")
    -- in Remix's menu somebody saves now: the renderer starts without foam from here on. The page brings it back in the next game, too.
    SET("rtx_water_foam", "100") run(.2) eq(told("foam"), "True", "foam again")
    TOLD = {} remix() map() run(3)
    eq(told("foam"), "True", "told at the next start, at its default") eq(told("shoreReach"), "2.000", "this one too") eq(told("rings"), "False", "and what is off")
    eq(told("lightStrength"), nil, "what nobody touched is never told") eq(next(timers), nil, "no timer is left")
    -- the large switch, and back; what does not change is not written again
    local before = TOLD.taken SET("rtx_water_effects", "0") run(.2)
    eq(TOLD.taken - before, 7, "six numbers and one switch, not the rings, which were off")
    eq(told("foam"), "False", "no foam") eq(told("shoreReach"), "0.000", "a dry shore") eq(told("lightStrength"), "0.000", "even light") eq(told("thrownLight"), "0.000", "none on walls") eq(told("shafts"), "0.000", "no shafts")
    SET("rtx_water_effects", "1") run(.2)
    eq(TOLD["rtx.gmod.wetDarkness"], nil, "the darkness has no large switch: without wetness there is none") eq(TOLD["rtx.gmod.wetStrength"], "1.000", "as made")
    SET("rtx_water_wet_dark", "35") run(.2) eq(TOLD["rtx.gmod.wetDarkness"], "0.350", "a third darker") SET("rtx_water_wet_dark", "0") run(.2) eq(TOLD["rtx.gmod.wetDarkness"], "0.000", "colours stay")
    SET("rtx_water_wet_drops", "0") run(.2) eq(TOLD["rtx.gmod.wetDrops"], "0.000", "no drops, only the shine") SET("rtx_water_wet_drops", "100") run(.2) eq(TOLD["rtx.gmod.wetDrops"], "1.000", "as made")
    eq(TOLD["rtx.gmod.wetLight"], nil, "nobody touched the shine") SET("rtx_water_wet_shine", "150") run(.2) eq(TOLD["rtx.gmod.wetLight"], "1.500", "half as much again") RunConsoleCommand("rtx_water_reset") run(.3) eq(TOLD["rtx.gmod.wetLight"], "1.000", "the page's button takes it back") SET("rtx_water_rings", "0") run(.2)
    eq(told("lightStrength"), "1.000", "as made") eq(told("thrownLight"), "1.500", "as made") eq(told("shafts"), "1.000", "as made") eq(told("foam"), "True", "foam") eq(told("rings"), "False", "the player's own stays off")
end

-- A slider that is dragged for two seconds writes ten times a second at most, and ends at what it says.
S.dragged = function()
    remix() map() run(3)
    local v = 100
    run(2, function() v = v - .25 SET("rtx_water_caustics", string.format("%.2f", v)) end) run(.2)
    assert(TOLD.taken >= 10 and TOLD.taken <= 21, "written " .. TOLD.taken .. " times in two seconds") near(tonumber(told("lightStrength")), v / 100, "the last word")
end

-- An older renderer refuses an option: asked once a map, and the page knows it. One that is not ready yet is waited for.
S.older = function()
    LACKS["rtx.gmod.water.foamStrength"] = true
    remix() map() run(3) eq(W.Knows("foam", "rtx.gmod.water.foamStrength"), nil, "nobody asked")
    for i = 1, 5 do SET("rtx_water_foam", tostring(50 + i)) run(.2) end
    eq(W.Knows("foam", "rtx.gmod.water.foamStrength"), false, "it has none") eq(W.Knows("foam", "rtx.gmod.water.foam"), true, "this one it has") eq(TOLD.asked, 2, "asked once each")
    TOLD = {} RemixConfig = nil map() run(9) eq(TOLD.asked, nil, "nobody to ask") remix() run(3) eq(told("foam"), "True", "told as soon as it can hear")
    TOLD = {} RemixConfig = nil map() run(60) eq(next(timers), nil, "no waiting for ever") remix() SET("rtx_water_foam", "0") run(.2) eq(told("foam"), "False", "and later by a change")
end

-- A crate in the lake, looked at by what the renderer is told of it: place 1 has below, above and flow at 15, 16, 17.
local tracked, wetNow = {}, {}
local function crate()
    local m = {1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1, 0}
    local e = {m = m}
    function e:Unpack() return unpack(m) end
    for _, n in ipairs {"IsPlayer", "IsNPC", "IsNextBot", "IsVehicle", "IsRagdoll", "IsDormant"} do e[n] = function() return false end end
    function e:OBBMins() return {x = -20, y = -20, z = -20} end
    function e:OBBMaxs() return {x = 20, y = 20, z = 20} end
    function e:EntIndex() return 7 end
    function e:GetBoneSurfaceProp() return "Wood" end
    function e:GetWorldTransformMatrix() return self end
    return e
end
local function wetworld()
    map()
    W.Ripples, W.running, wetNow = {tracked = tracked}, true, {}
    W.Bodies, W.Contacts = {Animated = function() return false end, data = {}}, {FIELDS = 10}
    RTXWaterNative = {Wet = function(flat, n)
        wetNow = {calls = (wetNow.calls or 0) + 1}
        for i = 0, n - 1 do local t = {} for q = 1, 18 do t[q] = flat[i * 18 + q] assert(t[q] == t[q]) end wetNow[i + 1] = t end
        return n
    end, Stats = function() return {rendererKnowsWet = true} end}
    dofile(dir .. "/cl_wet.lua")
    return W.Things
end
S.wet = function()
    LACKS["rtx.gmod.wetStrength"] = true remix()
    local H, e = wetworld(), crate()
    local st = {inWater = true, plane = {z = 0}, lastPlane = {z = 0}} tracked[e] = st
    H.Add(e) run(1) eq(#wetNow, 1, "wet") eq(wetNow[1][15], 1, "in full")
    -- half: what the player sees is the power 1.5 of it
    SET("rtx_water_wet", "50") run(.3) near(wetNow[1][15], .5 ^ 1.5, "half of it")
    -- off: dry at once, and nothing goes on
    SET("rtx_water_wet", "0") eq(#wetNow, 0, "the renderer has let go of it") eq(hooks.Think and hooks.Think.RTXWater_Wet, nil, "no hook") eq(#H.order, 0, "nothing is kept")
    H.Add(e) eq(#H.order, 0, "and nobody new gets wet") local calls = wetNow.calls run(2) eq(wetNow.calls, calls, "nothing is told")
    -- on again: it is still in the water
    SET("rtx_water_wet", "100") run(.3) eq(#wetNow, 1, "wet again") eq(wetNow[1][15], 1, "in full")
    SET("rtx_water_effects", "0") eq(#wetNow, 0, "the large switch dries it") eq(hooks.Think and hooks.Think.RTXWater_Wet, nil, "no hook") SET("rtx_water_effects", "1") run(.3) eq(#wetNow, 1, "and back")
    -- without splashes things get wet all the same
    SET("rtx_water_splashes", "0") H.Clear() H.Add(e) run(.3) eq(#wetNow, 1, "wetness goes by its own switch") SET("rtx_water_splashes", "1")
end
-- A renderer with a strength of its own for the look: a thing is as wet as it is, and the look is half as strong.
S.wetlook = function()
    remix() local H, e = wetworld(), crate() run(3)
    tracked[e] = {inWater = true, plane = {z = 0}, lastPlane = {z = 0}} H.Add(e) run(.3)
    SET("rtx_water_wet", "50") run(.5) eq(TOLD["rtx.gmod.wetStrength"], "0.500", "half the look") eq(wetNow[1][15], 1, "and wet as it is")
    SET("rtx_water_wet", "150") run(.5) eq(TOLD["rtx.gmod.wetStrength"], "1.500", "half as much again") eq(wetNow[1][15], 1, "and no wetter") SET("rtx_water_wet", "0") run(.5) eq(#wetNow, 0, "dry")
end
S.drying = function()
    -- out of the water: as made 90 s, with a quarter of the time everything is four times as fast
    local function drying(seconds, looks)
        local H, e = wetworld(), crate()
        SET("rtx_water_wet_seconds", tostring(seconds))
        local st = {inWater = true, plane = {z = 0}, lastPlane = {z = 0}} tracked[e] = st
        H.Add(e) run(1) st.inWater = false
        local t0, seen, gone = NOW, {}, nil
        run(seconds * 1.1, function()
            local t = (NOW - t0) / seconds
            for _, at in ipairs(looks) do if not seen[at] and t >= at then seen[at] = {wetNow[1] and wetNow[1][15] or 0, wetNow[1] and wetNow[1][17] or 0, wetNow[1] and wetNow[1][16] or 0} end end
            if not gone and #wetNow == 0 then gone = NOW - t0 end
        end)
        tracked[e] = nil
        return seen, gone, H
    end
    local looks = {.05, .1, .3, .6, .95}
    local made, dry, H = drying(90, looks)
    near(dry, 90, "dry after a minute and a half", .5) eq(hooks.Think.RTXWater_Wet, nil, "no hook") eq(#H.order, 0, "nothing is kept")
    near(made[.05][1], .95, "it dries evenly", .01) near(made[.6][1], .4, "all the time", .01) near(made[.05][2], .55, "it runs at first", .03) near(made[.3][2], 0, "for ten seconds") near(made[.1][3], 0, "the rest of it stays dry", .01) assert(made[.95][1] < .06 and made[.95][1] > 0, "damp at the end")
    local quick, soon = drying(22.5, looks)
    near(soon, 22.5, "a quarter of the time", .5)
    for _, at in ipairs(looks) do near(quick[at][1], made[at][1], "the same course at " .. at, .02) near(quick[at][2], made[at][2], "the same flow at " .. at, .09) end
end

-- The page: a stand-in for Derma that keeps every control.
local rows
local function control(kind, label, name)
    local c = {kind = kind, label = label, convar = name, on = true, valid = true}
    if name then assert(GetConVar(name), "a control for a setting that is not there: " .. name) end
    -- As in the game: a slider hands it on to its parts, a check box with a label does not; what counts is whether its part answers.
    local parts = {{SetEnabled = function(s, b) s.on = b end, on = true}, {SetEnabled = function(s, b) s.on = b end, on = true}}
    function c:SetEnabled(b) if kind == "check" then return end self.on = b end
    function c:GetChildren() return parts end
    function c:SetAlpha(a) self.alpha = a self.on = parts[1].on and parts[2].on assert(self.on == (a == 255), "it looks as it is") end
    function c:GetChecked() if name then return GetConVar(name):GetBool() end return self.checked == true end
    function c:SetChecked(b) self.checked = b end
    function c:click(b) if name then SET(name, b and "1" or "0") else self.checked = b self:OnChange(b) end end
    for _, n in ipairs {"SetText", "SetTextColor", "SetValue", "SetPalette", "SetAlphaBar", "SetTall", "SetColor", "SizeToContents"} do c[n] = function(s, v) s[n .. "V"] = v end end
    function c:AddChoice() end function c:IsMenuOpen() return false end
    rows[#rows + 1] = c
    return c
end
local function form(title)
    local f = {title = title, valid = true}
    function f:ClearControls() end function f:SetExpanded(b) self.open = b end function f:SetName(t) self.title = t rows[#rows + 1] = {kind = "group", label = t} end function f:AddItem() end
    function f:Help(t) return control("help", t) end function f:ControlHelp(t) return control("help", t) end
    function f:CheckBox(l, n) return control("check", l, n) end
    function f:NumSlider(l, n, lo, hi, d) local c = control("slider", l, n) c.lo, c.hi = lo, hi return c end
    function f:ComboBox(l) return control("combo", l) end
    function f:Button(l, n) return control("button", l) end
    return f
end
local function page()
    rows = {}
    W.Native, W.Splash, W.Ripples = {ok = true}, {core = true, Flying = function() return 0 end}, {tracked = {}, Count = function() return 0 end, stats = {}}
    for _, n in ipairs {"rtx_water_walk", "rtx_water_custom", "rtx_water_color", "rtx_water_mesh", "rtx_water_native", "rtx_water_ride", "rtx_water_bullets", "rtx_water_type", "rtx_water_waves", "rtx_water_interaction_quality", "rtx_water_interaction_rate",
        "rtx_water_interaction_strength", "rtx_water_interaction_reach", "rtx_water_splash_strength", "rtx_water_splash_randomness", "rtx_water_splash_drops", "rtx_water_wave_strength", "rtx_water_wave_speed", "rtx_water_wave_direction", "rtx_water_wave_scale", "rtx_water_clarity", "rtx_water_ior"} do CreateClientConVar(n, "1") end
    W.Available = function() return true end W.state, W.knowsLight = nil, nil
    W.Surface, W.SetOption, game = {}, function(_, text) KINDS = text return true end, {GetMap = function() return "gm_a" end} file.Delete = function(path) files[path] = nil end util = {TableToJSON = function(v) return v end}
    dofile(dir .. "/cl_kinds.lua")
    vgui = {Create = function(kind) if kind == "DForm" then return form() end return control(kind) end}
    local build
    spawnmenu = {AddToolMenuOption = function(_, _, _, _, _, _, fn) build = fn end}
    dofile(dir .. "/cl_menu.lua")
    hook.Run("PopulateToolMenu") build(form())
end
local function row(kind, name) for _, r in ipairs(rows) do if r.kind == kind and r.convar == name then return r end end end
local function box(label) for _, r in ipairs(rows) do if r.kind == "check" and r.label == label then return r end end error("no box " .. label) end
-- The foam in detail: percent of the renderer's own numbers, a choice that sets several of them, and waves of the wind that are off.
S.foam = function()
    remix() map() run(3)
    for _, f in ipairs(W.FOAM) do eq(GetConVar(f.name):GetDefault(), "100", f.name) end
    eq(SAVED.rtx_water_wind, "0", "water is calm") eq(TOLD.asked, nil, "nothing is written while everything is as made")
    SET("rtx_water_foam_shore", "50") SET("rtx_water_foam_size", "150") SET("rtx_water_foam_quality", "1") run(.2)
    eq(told("foamShore"), "0.500", "half at the shore") eq(told("foamScale"), "1.500", "larger holes") eq(told("foamQuality"), "0", "splashes only")
    eq(told("foamCrests"), nil, "nobody touched the crests") eq(told("wind"), nil, "nor the wind")
    page() eq(W.Chosen(W.FOAMS), nil, "a mix of one's own") RunConsoleCommand("rtx_water_reset") run(.2) eq(W.FOAMS[W.Chosen(W.FOAMS)].name, "Natural", "as made")
    local function choose(name) for i, c in ipairs(W.FOAMS) do if c.name == name then for k, v in pairs(c) do if k ~= "name" then RunConsoleCommand(k, v) end end run(.3) eq(W.Chosen(W.FOAMS), i, name) return end end error(name) end
    choose("Stormy sea") eq(told("wind"), "True", "rough water") eq(told("windSlope"), "0.150", "steep") eq(told("windLength"), "160.0", "and long") assert(tonumber(told("foamCrests")) > 1.2, "more whitecaps") eq(REFRESHED > 0, true, "the water is configured anew for the time")
    choose("Natural") eq(told("wind"), "False", "calm again") eq(told("windSlope"), "0.040", "as the renderer has it") eq(told("windLength"), "42.0", "this too") eq(told("foamCrests"), "1.000", "as made")
    choose("None") eq(told("foam"), "False", "no foam") choose("Subtle") eq(told("foam"), "True", "foam again") assert(tonumber(told("foamStrength")) < .8, "less of it")
end

S.page = function()
    remix() map() page()
    -- every effect of the table has a control, and every slider goes from off to its most
    for _, e in ipairs(W.EFFECTS) do
        local kind = (e.most or e.id == "sounds") and "slider" or "check"
        local r = row(kind, e.name) assert(r, e.name .. " has no " .. kind)
        if e.most then eq(r.lo, 0, e.name .. " can be dragged off") eq(r.hi, e.most, e.name .. "'s end") end
    end
    assert(row("check", "rtx_water_effects"), "no large switch") assert(row("slider", "rtx_water_wet_seconds"), "no time until dry")
    local reset = false for _, r in ipairs(rows) do if r.kind == "button" and r.label == "Reset settings" then reset = true end end assert(reset, "no way back")
    -- the box of an effect with a slider: off at 0, and back to what it was
    local wet = box("Things and characters get wet") run(1) eq(wet:GetChecked(), true, "ticked") SET("rtx_water_wet", "40") run(1) wet:click(false) eq(SAVED.rtx_water_wet, "0", "unticked is 0") run(1)
    eq(wet:GetChecked(), false, "and stays so") wet:click(true) eq(SAVED.rtx_water_wet, "40", "ticked again is what it was") run(1)
    SET("rtx_water_wet", "0") run(1) eq(wet:GetChecked(), false, "the slider at 0 unticks it") SET("rtx_water_wet", "7") run(1) eq(wet:GetChecked(), true, "and ticks it")
    -- what does nothing is grey
    local mist, seconds, waves = row("slider", "rtx_water_mist"), row("slider", "rtx_water_wet_seconds"), row("check", "rtx_water_interaction")
    local above = {SetAlpha = function(s, a) s.alpha = a end} seconds.NativeLoaderLabel = above
    eq(mist.on, true, "mist") eq(seconds.on, true, "seconds") SET("rtx_water_effects", "0") run(1) eq(mist.on, false, "mist without water effects") eq(seconds.on, false, "seconds without them") assert(above.alpha and above.alpha < 200, "nor the words above them") eq(waves.on, true, "the waves of bodies stay")
    local dark = row("slider", "rtx_water_wet_dark") assert(dark, "no control for darker when wet") eq(dark.lo, 0, "from none") eq(dark.hi, 100, "to all") eq(dark.on, false, "dark without effects")
    eq(row("check", "rtx_water_splashes").on, false, "splashes") eq(row("slider", "rtx_water_caustics").on, false, "the light") SET("rtx_water_effects", "1") run(1) eq(mist.on, true, "mist again") eq(dark.on, true, "dark again")
    SET("rtx_water_wet", "0") run(1) eq(seconds.on, false, "dry things have no time") eq(box("Things and characters get wet").on, true, "but can be made wet")
    -- drops before the eye are the native core's, as the clear ones in the air are: without it the row is grey
    local eye, core = row("check", "rtx_water_lens"), W.Splash.core
    W.Splash.core = false run(1) eq(eye.on, false, "no drops before the eye without the core") W.Splash.core = true run(1) eq(eye.on, true, "with it") W.Splash.core = core run(1)
    -- an older renderer: no light, and foam only on or off
    W.state, W.knowsLight = {native = true, type = "lake", waves = "calm"}, false run(1) eq(row("slider", "rtx_water_caustics").on, false, "an older renderer has no such light") W.knowsLight = true run(1) eq(row("slider", "rtx_water_caustics").on, true, "this one has")
    LACKS["rtx.gmod.water.foamStrength"] = true run(3) SET("rtx_water_foam", "60") run(1) eq(row("slider", "rtx_water_foam").on, false, "it knows no strength") eq(box("Foam on the water").on, true, "but on and off")
    SET("rtx_water_effects", "0") run(1) SET("rtx_water_effects", "1") run(1) eq(row("slider", "rtx_water_foam").on, false, "also after the large switch")
end

-- What was found on the map stands on the page, and the player's word for the water they look at.
S.waters = function()
    remix() map() page() run(1)
    local function line(start) for _, r in ipairs(rows) do if r.kind == "help" and (r.SetTextV or ""):find(start, 1, true) == 1 then return r.SetTextV end end end
    local choice for _, r in ipairs(rows) do if r.kind == "combo" and r.label == "The water you look at" then choice = r end end assert(choice, "no choice")
    eq(line("On this map:"), nil, "nothing is said before anything is found") eq(choice.on, false, "nothing to choose") eq(choice.SetValueV, "Look at some water", "it says what to do")
    local K, lake, pool = W.Kinds, {kind = "lake", x = 1, y = 2, z = 3, bounds = {0, 0, 9, 9}}, {kind = "pool", x = 5, y = 6, z = 7, bounds = {0, 0, 9, 9}}
    K.bodies, W.running, K.Ask = {lake, pool, {kind = "pool", x = 0, y = 0, z = 0, bounds = {0, 0, 9, 9}}}, true, function() K.seen = lake end run(2)
    eq(line("On this map:"), "On this map: Pools: 2, Lakes: 1", "what was found") eq(choice.on, true, "one can choose") eq(choice.SetValueV, "Automatic: Lake", "what it is taken for")
    choice.OnSelect(choice, 2, "Pool", "pool") run(1) eq(K.Of(lake), "pool", "the player says so") eq(choice.SetValueV, "Pool", "and sees it") eq(line("On this map:"), "On this map: Pools: 3", "counted") assert(KINDS:find("^1 1 2 3"), "and the renderer knows")
    choice.OnSelect(choice, 1, "Automatic", "") run(1) eq(choice.SetValueV, "Automatic: Lake", "and back")
    SET("rtx_water_pools_calm", "0") eq(KINDS, "none", "pools are not calm") K.told = false run(1) eq(choice.on, false, "an older renderer has none of it")
end

-- Which rows can be used, and when. A grey one that would still do something is as wrong as a live one that does nothing: with the waves of bodies off
-- characters get wet all the same (the Model Hotloader's module sees the water itself), so their row has to answer.
S.greys = function()
    remix() map() page() W.state, W.knowsLight, W.Splash.core, W.Native.ok = {native = true, type = "lake", waves = "calm"}, true, true, true W.White = W.White or {} W.White.air = true
    local function those(on) run(2) local t = {} for _, r in ipairs(rows) do if r.convar and (r.on ~= false) == on then t[#t + 1] = r.convar:gsub("^rtx_water_", "") end end table.sort(t) return table.concat(t, " ") end
    SET("rtx_water_custom", "1") eq(those(false), "", "grey with everything on") SET("rtx_water_custom", "0") eq(those(false), "clarity ior", "grey without a look of one's own")
    local water = "custom effects enable interaction light mesh native pools_calm walk wave_direction wave_scale wave_speed wave_strength wind"
    local function also(list) local t = {} for w in (water .. " " .. list):gmatch("%S+") do t[#t + 1] = w end table.sort(t) return table.concat(t, " ") end
    SET("rtx_water_effects", "0") eq(those(true), also("bullets interaction_rate interaction_reach interaction_strength ride"), "without effects: the water and its waves") SET("rtx_water_effects", "1")
    SET("rtx_water_interaction", "0") eq(those(true), also("caustics foam foam_crests foam_shore foam_size foam_thickness foam_time foam_wakes rings shafts shore thrown_light wet wet_dark wet_drops wet_seconds wet_shine"), "without the waves of bodies: the light, and wet characters")
end

assert(S[scenario], "no such scenario")()
print("PASS " .. scenario)
