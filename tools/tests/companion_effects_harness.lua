-- The page "New effects" of the RTX Remix tab: the shipped nativeloader_effects.lua and renderer_options.lua with a stand-in game.
-- luajit companion_effects_harness.lua <companion lua folder> <scenario>; prints PASS <scenario>.
local dir, scenario = arg[1], arg[2]
assert(dir and scenario, "usage: companion_effects_harness.lua <companion/lua> <scenario>")
local function eq(a, b, why) if a ~= b then error((why or "") .. ": " .. tostring(a) .. " ~= " .. tostring(b), 2) end end

local NOW, values, defaults, limits, callbacks, commands, hooks, timers, files = 100, {}, {}, {}, {}, {}, {}, {}, {}
function istable(v) return type(v) == "table" end
function isfunction(v) return type(v) == "function" end
function RealTime() return NOW end
local function set(name, value)
    local l = limits[name] value = tostring(value)
    if l and tonumber(value) then value = tonumber(value) < l[1] and tostring(l[1]) or tonumber(value) > l[2] and tostring(l[2]) or value end
    if values[name] == value then return end
    values[name] = value for _, fn in pairs(callbacks[name] or {}) do fn() end
end
local function object(name)
    return {GetName = function() return name end, GetString = function() return values[name] end, GetDefault = function() return defaults[name] end, GetFloat = function() return tonumber(values[name]) or 0 end, GetBool = function() return (tonumber(values[name]) or 0) ~= 0 end}
end
function CreateClientConVar(name, default, _, _, _, lo, hi) defaults[name] = default if lo then limits[name] = {lo, hi} end if values[name] == nil then values[name] = default end return object(name) end
function GetConVar(name) if values[name] ~= nil then return object(name) end end
function RunConsoleCommand(name, value) if commands[name] then return commands[name]() end assert(values[name] ~= nil, "no such setting: " .. name) set(name, value) end
cvars = {AddChangeCallback = function(name, fn, id) callbacks[name] = callbacks[name] or {} callbacks[name][id] = fn end}
concommand = {Add = function(name, fn) commands[name] = fn end}
hook = {Add = function(event, id, fn) hooks[event] = hooks[event] or {} hooks[event][id] = fn end}
timer = {Create = function(id, every, times, fn) timers[id] = {every = every, times = times, fn = fn} end, Remove = function(id) timers[id] = nil end, Exists = function(id) return timers[id] ~= nil end}
file = {Size = function(p) return files[p] and #files[p] or -1 end, Read = function(p) return files[p] end, CreateDir = function() end, Write = function(p, t) files[p] = t end}
-- (A question is answered with yes, or with no.)
ASKED, ANSWER = 0, true
function Derma_Query(text, title, yes, doit, no, dont) ASKED = ASKED + 1 assert(#text > 40 and #title > 5 and yes and no, "a question without words") if ANSWER then doit() else dont() end end
local function wait() for _ = 1, 20 do for id, t in pairs(timers) do t.times = t.times - 1 if t.times <= 0 then timers[id] = nil end t.fn() end end end
local alone, hosts = true, false
game = {SinglePlayer = function() return alone end}
function IsValid(e) return e ~= nil end
function LocalPlayer() return {IsListenServerHost = function() return hosts end} end
local told = {}
RemixConfig = {SetConfigVariable = function(option, text) told[option] = text return true end}
-- Texts say which catalog they are from.
include = function(path)
    if path == "nativeloader/i18n.lua" then return {L = function(t) return "L:" .. t end, N = function(t) return t end, A = function(t) return "A:" .. t end, PreparePanel = function(p) PREPARED = p end} end
    return dofile(dir .. "/" .. path)
end
local opened = {}
FILL, TOP = 1, 4
local hidden = true
g_SpawnMenu = {IsVisible = function() return not hidden end, Open = function() hidden = false opened[#opened + 1] = "the spawn menu" end}
local build, place
spawnmenu = {AddToolMenuOption = function(tab, category, id, label, _, _, fn) place, build = {tab, category, id, label}, fn end, ActivateTool = function(name, quiet) opened[#opened + 1] = name .. (quiet and "" or " with its tool") end}

-- What the other add-ons bring.
local function addons(o)
    if o.water ~= false then CreateClientConVar("rtx_water_effects", "1", nil, nil, nil, 0, 1) CreateClientConVar("rtx_water_wet", "100", nil, nil, nil, 0, 150) WATERRESET = 0 commands.rtx_water_reset = function() WATERRESET = WATERRESET + 1 end end
    if o.glass ~= false then
        CreateClientConVar("rtx_glass_windows", "auto") CreateClientConVar("rtx_glass_strength", "1") CreateClientConVar("rtx_glass_crumbs", "1")
        NLGlass = {I18n = {L = function(t) return "G:" .. t end}, Config = {Settings = {{"rtx_glass_windows", "auto"}, {"rtx_glass_strength", "1", .1, 10}}, Debris = {{"rtx_glass_crumbs", "1"}, {"rtx_glass_gone", "1"}}}}
    end
    if o.fluid ~= false then
        CreateClientConVar("rtx_fluid_enable", "1", nil, nil, nil, 0, 1) CreateClientConVar("rtx_fluid_amount", "100", nil, nil, nil, 25, 200)
        RTXFluid = {I18n = {L = function(t) return "F:" .. t end}, SETTINGS = {{"rtx_fluid_enable", "1"}, {"rtx_fluid_amount", "100"}, {"rtx_fluid_gone", "1"}}}
    end
    if o.characters ~= false then
        for _, n in ipairs({"mmdhl_life", "mmdhl_life_body_sounds", "mmdhl_realistic_ragdoll", "mmdhl_active_ragdoll", "mmdhl_damage", "mmdhl_keep_drawn", "nlsounds_muffler_last"}) do CreateClientConVar(n, "1", nil, nil, nil, 0, 1) end
        mmdhl = {L = function(key) return "M:" .. key end, Open = function(mode, sub) opened[#opened + 1] = mode .. "/" .. sub end}
        -- (as their files have them: {name, default, least, most, help})
        mmdhl.life = {SETTINGS = {{"mmdhl_life", "1"}, {"mmdhl_life_feeling", "100"}}, CLIENT_SETTINGS = {{"mmdhl_life_voice", "80"}}}
        mmdhl.anatomy = {SETTINGS = {{"mmdhl_realistic_ragdoll_limpness", "50"}}, CLIENT_SETTINGS = {{"mmdhl_realistic_ragdoll_fingers", "1"}}}
        mmdhl.damage = {SETTINGS = {{"mmdhl_damage", "1"}, {"mmdhl_damage_blasts", "1"}}, CLIENT_SETTINGS = {{"mmdhl_damage_size", "100"}}}
        mmdhl.active = {SETTINGS = {{"mmdhl_active_ragdoll_strength", "100"}, {"mmdhl_active_ragdoll_push", "100"}}}
        for _, part in ipairs({mmdhl.life, mmdhl.active, mmdhl.anatomy, mmdhl.damage}) do for _, list in ipairs({part.SETTINGS, part.CLIENT_SETTINGS}) do for _, s in ipairs(list) do if values[s[1]] == nil then CreateClientConVar(s[1], s[2]) end end end end
    end
end
local rows
local frames = 0
function ScrW() return 1920 end function ScrH() return 1080 end
local function page()
    hidden = false
    rows = {}
    local function add(kind, label, name)
        local c = {kind = kind, label = label, convar = name}
        local parts = {{SetEnabled = function(s, b) s.on = b end, on = true}, {SetEnabled = function(s, b) s.on = b end, on = true}}
        function c:GetChildren() return parts end
        function c:SetEnabled() error("a check box with a label hands this on to nobody") end
        function c:SetAlpha(a) self.alpha = a end
        function c:GetChecked() return self.checked == true end
        function c:SetChecked(b) self.checked = b end
        function c:grey() return not parts[1].on end
        function c:click(b) if parts[1].on then self.checked = b self:OnChange(b) end end
        rows[#rows + 1] = c return c
    end
    hooks.PopulateToolMenu.nativeloader_effects()
    build({Help = function(_, t) return add("help", t) end, ControlHelp = function(_, t) return add("help", t) end, CheckBox = function(_, l, n) return add("check", l, n) end,
        NumSlider = function(_, l, n, lo, hi) local c = add("slider", l, n) c.lo, c.hi, c.on = lo, hi, true function c:SetEnabled(b) self.on = b end return c end, Button = function(_, l, n) return add("button", l, n) end})
end
local function look(seconds) NOW = NOW + (seconds or 1) for _, r in ipairs(rows) do if r.Think then r:Think() end end end
local function box(label) for i, r in ipairs(rows) do if r.kind == "check" and r.label == label then return r, i end end error("no switch: " .. label) end
local function under(label) local _, i = box(label) for k = i + 1, #rows do if rows[k].kind == "check" then break end if rows[k].kind == "button" then return rows[k], rows[i + 1] end end return nil, rows[i + 1] end
local function start(o) addons(o or {}) dofile(dir .. "/autorun/client/nativeloader_effects.lua") end

local S = {}
S.page = function()
    start() page()
    eq(place[1], "RTX Remix", "the tab") eq(place[2], "Start here", "the group") eq(place[4], "L:New effects", "its name")
    local switches = 0 for _, r in ipairs(rows) do if r.kind == "check" then switches = switches + 1 end end eq(switches, 10, "switches")
    for _, x in ipairs({{"A:Water effects", "RTXWater"}, {"A:Things and characters get wet", "RTXWater"}, {"L:Windows break like glass", "GlassSettings"}, {"F:Simulated fire and smoke", "rtx_fluid_settings"}, {"M:life.enable", "physics/life"}, {"M:life.body_sounds", "physics/life"},
        {"M:active.enable", "physics/active"}, {"M:anatomy.enable", "physics/ragdoll"}, {"M:damage.enable", "physics/damage"}}) do
        local button, help = under(x[1]) assert(button, x[1] .. " has no button to its page") eq(help.kind, "help", x[1] .. " says nothing") assert(#help.label > 8, "no words")
        opened = {} button.DoClick() eq(opened[1], x[2], x[1] .. " opens") eq(#opened, 1, "one page")
    end
    eq((under("A:Water effects")).label, "L:Open A:RTX Water", "it names the page") eq((under("L:Windows break like glass")).label, "L:Open G:Glass settings", "in the page's own words") eq((under("F:Simulated fire and smoke")).label, "L:Open F:Fire, smoke and blood", "those of its catalog") eq((under("M:damage.enable")).label, "L:Open M:physics.subtab.damage", "and the library's")
    eq(under("L:Light on smoke, dust and spray"), nil, "this one's settings are here") local n = 0 for _, r in ipairs(rows) do if r.kind == "slider" then n = n + 1 assert(GetConVar(r.convar), "a slider for nothing") if r.convar:find("brightness") then eq(r.lo, 50, "never black") eq(r.hi, 150, "nor glaring") end end end eq(n, 2, "its two sliders")
    eq(rows[#rows].label, "L:Everything back to how it came", "and a way back")
end
S.switches = function()
    start() page() look()
    -- off, and on again as it was
    set("rtx_water_wet", "40") set("rtx_glass_windows", "tempered") look()
    local wet, glass, life = box("A:Things and characters get wet"), box("L:Windows break like glass"), box("M:life.enable")
    eq(wet:GetChecked(), true, "wet") eq(glass:GetChecked(), true, "glass") wet:click(false) glass:click(false) life:click(false)
    eq(values.rtx_water_wet, "0", "dry") eq(values.rtx_glass_windows, "game", "the game's own windows") eq(values.mmdhl_life, "0", "no life") look() eq(wet:GetChecked(), false, "and so it stays")
    wet:click(true) glass:click(true) life:click(true) eq(values.rtx_water_wet, "40", "as wet as before") eq(values.rtx_glass_windows, "tempered", "the glass of before") eq(values.mmdhl_life, "1", "life")
    -- somebody else changes it: the box follows, and changes nothing itself
    set("mmdhl_damage", "0") look() eq(box("M:damage.enable"):GetChecked(), false, "the box follows") eq(values.mmdhl_damage, "0", "and leaves it") set("mmdhl_damage", "1") look() eq(box("M:damage.enable"):GetChecked(), true, "both ways")
    -- wetness hangs on the water's large switch: grey under it, as on the water's own page
    local under_it = box("A:Things and characters get wet") set("rtx_water_effects", "0") look() eq(under_it:grey(), true, "grey without the water's effects") under_it:click(false) eq(values.rtx_water_wet, "40", "and not to be clicked") set("rtx_water_effects", "1") look() eq(under_it:grey(), false, "back")
    -- the page opened while it is off: on is what it was made with
    set("rtx_water_wet", "0") set("rtx_glass_windows", "game") page() look() box("A:Things and characters get wet"):click(true) box("L:Windows break like glass"):click(true)
    assert(values.rtx_water_wet == "100" or values.rtx_water_wet == "40", "wet again: " .. values.rtx_water_wet) assert(values.rtx_glass_windows ~= "game", "glass again")
    -- and all of it back
    for _, r in ipairs(rows) do if r.kind == "check" then r:click(false) end end set("nativeloader_lit_smoke_glow", "20") set("nativeloader_lit_smoke_brightness", "150") RunConsoleCommand("nativeloader_effects_reset") wait()
    for name, value in pairs({rtx_water_effects = "1", rtx_water_wet = "100", rtx_glass_windows = "auto", nativeloader_lit_smoke = "1", nativeloader_lit_smoke_brightness = "100", nativeloader_lit_smoke_glow = "100", mmdhl_life = "1", mmdhl_life_body_sounds = "1", mmdhl_realistic_ragdoll = "1", mmdhl_damage = "1"}) do eq(values[name], value, name .. " after the reset") end
end
S.everything = function()
    -- one button for all pages; it asks first
    start() page() look() local button = rows[#rows]
    local changed = {mmdhl_active_ragdoll = "0", mmdhl_active_ragdoll_strength = "20", mmdhl_active_ragdoll_push = "0", mmdhl_keep_drawn = "0", nlsounds_muffler_last = "0", rtx_glass_strength = "3", rtx_glass_crumbs = "0", rtx_fluid_enable = "0", rtx_fluid_amount = "50", mmdhl_life = "0", mmdhl_life_feeling = "20", mmdhl_life_voice = "5", mmdhl_realistic_ragdoll = "0", mmdhl_realistic_ragdoll_limpness = "90", mmdhl_realistic_ragdoll_fingers = "0", mmdhl_damage_blasts = "0",
        mmdhl_damage_size = "300", nativeloader_lit_smoke = "0", nativeloader_lit_smoke_glow = "10", rtx_glass_windows = "game"}
    for n, v in pairs(changed) do set(n, v) end ANSWER = false button.DoClick() wait() eq(ASKED, 1, "asked") for n, v in pairs(changed) do eq(values[n], v, n .. " after a no") end eq(WATERRESET, 0, "nor the water")
    ANSWER = true button.DoClick() wait() for n in pairs(changed) do eq(values[n], defaults[n], n .. " after a yes") end eq(WATERRESET, 1, "the water by its own reset") eq(next(timers), nil, "nothing is left running")
    -- in somebody else's game: one's own go back, the host's stay
    alone = false for n, v in pairs(changed) do set(n, v) end button.DoClick() wait()
    for _, n in ipairs({"mmdhl_keep_drawn", "rtx_glass_crumbs", "rtx_fluid_enable", "rtx_fluid_amount", "mmdhl_life_voice", "mmdhl_realistic_ragdoll_fingers", "mmdhl_damage_size", "nativeloader_lit_smoke_glow"}) do eq(values[n], defaults[n], n .. ", one's own") end
    for _, n in ipairs({"mmdhl_active_ragdoll", "mmdhl_active_ragdoll_strength", "nlsounds_muffler_last", "rtx_glass_strength", "rtx_glass_windows", "mmdhl_life", "mmdhl_life_feeling", "mmdhl_realistic_ragdoll", "mmdhl_realistic_ragdoll_limpness", "mmdhl_damage_blasts"}) do eq(values[n], changed[n], n .. ", the host's") end
end
S.window = function()
    -- the same page in a window: its buttons open the spawn menu first
    start() page() rows = {} hidden = true local made, form = {}, nil
    vgui = {Create = function(kind, parent) made[#made + 1] = kind .. "<" .. tostring(parent and parent.kind or "") frames = frames + (kind == "DFrame" and 1 or 0)
        local p = {kind = kind, valid = true, Remove = function(s) frames = frames - 1 end} for _, n in ipairs({"SetTitle", "SetSize", "Center", "MakePopup", "Dock", "SetName"}) do p[n] = function() end end
        if kind == "DForm" then form = p for _, n in ipairs({"Help", "ControlHelp"}) do p[n] = function(_, t) rows[#rows + 1] = {kind = "help", label = t} end end
            p.CheckBox = function(_, l) local c = {kind = "check", label = l, GetChildren = function() return {} end, SetAlpha = function() end, SetChecked = function() end, GetChecked = function() return true end} rows[#rows + 1] = c return c end
            p.NumSlider = function(_, l) local c = {kind = "slider", label = l} rows[#rows + 1] = c return c end p.Button = function(_, l) local c = {kind = "button", label = l} rows[#rows + 1] = c return c end end
        return p end}
    commands.nativeloader_effects() eq(table.concat(made, " "), "DFrame< DPanel<DFrame DScrollPanel<DPanel DForm<DScrollPanel", "a window, and light ground under the words") eq(PREPARED, form, "long words are wrapped as in the tab") local n = 0 for _, r in ipairs(rows) do if r.kind == "check" then n = n + 1 end end eq(n, 10, "all switches")
    opened = {} under("A:Water effects").DoClick() eq(table.concat(opened, ", "), "the spawn menu, RTXWater", "the menu, then the page") commands.nativeloader_effects() eq(frames, 1, "one window at a time")
end
S.guest = function()
    -- in somebody else's game: what the host decides is grey, and neither a click nor the reset touches it
    alone = false start() page() look()
    for _, x in ipairs({{"L:Windows break like glass", "rtx_glass_windows"}, {"M:life.enable", "mmdhl_life"}, {"M:life.body_sounds", "mmdhl_life_body_sounds"}, {"M:active.enable", "mmdhl_active_ragdoll"}, {"M:anatomy.enable", "mmdhl_realistic_ragdoll"}, {"M:damage.enable", "mmdhl_damage"}}) do
        local r, before = box(x[1]), values[x[2]] eq(r:grey(), true, x[1] .. " is grey") assert(r.alpha < 200, "and looks it") r:click(false) r:OnChange(false) eq(values[x[2]], before, x[1] .. " stays")
    end
    for _, l in ipairs({"A:Water effects", "A:Things and characters get wet", "L:Light on smoke, dust and spray"}) do eq(box(l):grey(), false, l .. " is one's own") end
    set("mmdhl_life", "0") RunConsoleCommand("nativeloader_effects_reset") wait() eq(values.mmdhl_life, "0", "the host's stays the host's")
    local said = false for _, r in ipairs(rows) do if r.kind == "help" and r.label:find("host") then said = true end end assert(said, "and the page says why")
    -- who hosts the game may
    hosts = true look() eq(box("M:life.enable"):grey(), false, "the host's own") box("M:life.enable"):click(true) eq(values.mmdhl_life, "1", "and it works")
end
S.missing = function()
    -- without the other add-ons there is nothing to switch, and no error
    start({water = false, glass = false, fluid = false, characters = false}) page() look() local n = 0 for _, r in ipairs(rows) do if r.kind == "check" then n = n + 1 end end eq(n, 1, "the light on smoke is the package's own") RunConsoleCommand("nativeloader_effects_reset") wait()
end
S.smoke = function()
    start() page() hooks.InitPostEntity.nativeloader_renderer_options() timers["nativeloader_renderer_options.start"].fn()
    eq(next(told), nil, "nothing is told that nobody changed")
    local sliders = {} for _, r in ipairs(rows) do if r.kind == "slider" then sliders[#sliders + 1] = r end end eq(#sliders, 2, "brightness and glow")
    for _, on in ipairs({false, true}) do box("L:Light on smoke, dust and spray"):click(on) look() for _, s in ipairs(sliders) do eq(s.on, on, s.label) assert((s.alpha == 255) == on, "and it looks so") end end timers.nativeloader_renderer_options = nil told = {}
    local function push() local t = timers.nativeloader_renderer_options assert(t, "nothing on its way") timers.nativeloader_renderer_options = nil t.fn() end
    box("L:Light on smoke, dust and spray"):click(false) push() eq(told["rtx.gmod.particleLight"], "False", "dark as before") eq(told["rtx.gmod.particleLightStrength"], nil, "only that")
    box("L:Light on smoke, dust and spray"):click(true) push() eq(told["rtx.gmod.particleLight"], "True", "lit") set("nativeloader_lit_smoke_brightness", "10") push() eq(told["rtx.gmod.particleLightStrength"], "0.500", "never black")
    set("nativeloader_lit_smoke_glow", "0") push() eq(told["rtx.gmod.particleLightGlow"], "0.000", "no glow")
end
assert(S[scenario], "no such scenario")()
print("PASS " .. scenario)
