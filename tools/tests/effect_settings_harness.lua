-- Every setting of the package's effects, and every control a player has for them: the shipped pages build themselves on a form that
-- remembers, each control is touched as a hand would, and it is written down which setting moved. Then each page's reset button is
-- pressed. luajit effect_settings_harness.lua <repository root>; prints lines of fields between tabs, for test_effect_settings.py:
--   setting <part> <name> <default> <least> <most>      control <page> <kind> <setting> <text> <least> <most>
--   reset <page> <button>                               kept <page> <setting> <value>  (what the button did not put back)
--   renderer <option> <value>                           what a page writes to the renderer while every setting is at its default
-- A text says which catalog it is from: water, glass, fluid, companion, characters (its key).
local repo = assert(arg[1], "usage: effect_settings_harness.lua <repository root>")
local WATER = repo .. "/packages/fixes/garrysmod/garrysmod/addons/rtx_water/lua/"
local GLASS = repo .. "/glass/addon/lua/nlglass/"
local FLUID = repo .. "/fluid/addon/lua/nlfluid/"
local COMPANION = repo .. "/companion/nativeloader/lua/"
local HOTLOADER = repo .. "/packages/model-hotloader/mmd_hotloader/lua/mmdhl/"

---------------------------------------------------------------- a game that is hardly there
local STUB = newproxy(true)
do
    local mt = getmetatable(STUB)
    mt.__index = function() return STUB end
    mt.__call = function() return STUB end
    mt.__concat = function(a, b) return tostring(a) .. tostring(b) end
end
local ABSENT = {RENDERER = true, RTXWaterNative = true, RTXWater = true, RTXWater_Data = true, NLGlass = true, NLGlassDebris = true, RTXFluid = true, RTXFluidNative = true, NLSounds = true, NATIVELOADER_RENDERER = true, NATIVELOADER_I18N = true, NATIVELOADER_VERIFIED_MULTIPLAYER = true,
    NativeLoaderRTXStart = true, RemixConfig = true, mmdhl = true, RTXFixesLoadNative = true, RTXFixesXNativeReady = true, GetGlobalBool = true}
setmetatable(_G, {__index = function(_, name)
    if ABSENT[name] then return nil end
    if type(name) == "string" and name:match("^[A-Z][A-Z0-9_]*$") then return 0 end
    return STUB
end})
CLIENT, SERVER = true, false
bit = require("bit")
unpack = unpack or table.unpack
function istable(v) return type(v) == "table" end
function isstring(v) return type(v) == "string" end
function isfunction(v) return type(v) == "function" end
function isnumber(v) return type(v) == "number" end
function Color(r, g, b, a) return {r = r, g = g, b = b, a = a} end
function math.Clamp(v, lo, hi) return math.max(lo, math.min(hi, v)) end
function math.Round(v) return math.floor(v + .5) end
string.Explode = function(sep, s) local t = {} for w in (s .. sep):gmatch("(.-)" .. sep) do t[#t + 1] = w end return t end
function IsValid(p) return p ~= nil and p ~= STUB end
function RealTime() return 1 end
function CurTime() return 1 end
hook = {Add = function(event, id, fn) if event == "PopulateToolMenu" then POPULATE[#POPULATE + 1] = fn end end, Remove = function() end, Run = function() end}
-- (Pages wait a moment before they send what a slider says: here it comes at once.)
timer = {Create = function(_, _, times, fn) if TOUCHING then for _ = 1, times do fn() end end end, Remove = function() end, Exists = function() return false end, Simple = function() end}
game = {SinglePlayer = function() return true end}
function LocalPlayer() return {IsAdmin = function() return true end, IsListenServerHost = function() return true end} end
properties = {Add = function() end}
function Derma_Query(_, _, _, yes) yes() end
language = {Add = function() end}
file = {Exists = function(path) return path:find("^nativeloader/") ~= nil end, Size = function() return -1 end, Read = function() end, Write = function() end, CreateDir = function() end, Find = function() return {} end}
cvars = {AddChangeCallback = function() end}

---------------------------------------------------------------- settings
local PART, values, info, parts, commands = nil, {}, {}, {}, {}
local moved = {}
local function set(name, value) moved[name] = true values[name] = tostring(value) end
local function object(name)
    return {GetName = function() return name end, GetString = function() return values[name] end, GetDefault = function() return info[name].default end, GetMin = function() return tonumber(info[name].lo) end, GetMax = function() return tonumber(info[name].hi) end, GetFloat = function() return tonumber(values[name]) or 0 end,
        GetInt = function() return math.floor(tonumber(values[name]) or 0) end, GetBool = function() return (tonumber(values[name]) or 0) ~= 0 end, SetString = function(_, v) set(name, v) end, SetInt = function(_, v) set(name, v) end}
end
local function define(name, default, lo, hi)
    if not info[name] then
        info[name] = {default = tostring(default), lo = lo, hi = hi, part = PART} values[name] = tostring(default)
        parts[PART] = parts[PART] or {} table.insert(parts[PART], name)
        print(table.concat({"setting", PART, name, tostring(default), tostring(lo or ""), tostring(hi or "")}, "\t"))
    end
    return object(name)
end
function CreateClientConVar(name, default, _, _, _, lo, hi) return define(name, default, lo, hi) end
function CreateConVar(name, default, _, _, lo, hi) return define(name, default, lo, hi) end
function GetConVar(name) if values[name] ~= nil then return object(name) end end
function GetConVarNumber(name) return tonumber(values[name]) or 0 end
function RunConsoleCommand(name, value) if commands[name] then return commands[name](nil, name, {value}) end if values[name] == nil then error("a control for a setting that does not exist: " .. tostring(name)) end set(name, value) end
concommand = {Add = function(name, fn) commands[name] = fn end}
-- The glass page sends what an admin sets: the number of the setting in its table, 0 for all of them back.
local sent
net = {Start = function(name) sent = {name = name} end, WriteUInt = function(v) sent[#sent + 1] = v end, WriteString = function(v) sent[#sent + 1] = v end, Receive = function() end, SendToServer = function()
    if sent.name ~= "nlglass_setting" then return end
    local list = NLGlass.Config.Settings
    if sent[1] == 0 then for _, s in ipairs(list) do set(s[1], s[2]) end else set(assert(list[sent[1]], "a setting the glass does not have")[1], sent[2]) end
end}

---------------------------------------------------------------- pages
local PAGE, controls
local function control(kind, text, name)
    if name == "" then name = nil end
    local c = {kind = kind, text = text ~= "" and text or nil, name = name}
    if c.text == nil then c.text = LAST_HELP end
    if name and values[name] == nil and not commands[name] then error(tostring(PAGE) .. " has a control for a setting that does not exist: " .. name) end
    controls[#controls + 1] = c
    return setmetatable(c, {__index = function(_, key) if key == "Think" or key == "DoClick" or key == "text" or key == "name" or type(key) ~= "string" or not key:find("^[A-Z]") or key:find("^MMDHL") or key:find("^On") or key:find("^NLGlass") or key:find("^RTXFluid") or key:find("^RTXWater") or key:find("^NativeLoader") then return nil end return function(self, v) if key == "SetConVar" then self.name = v elseif key == "SetText" or key == "SetName" then self.text = v elseif key:find("^Is") then return false elseif key == "GetChildren" then return {} elseif key == "GetTall" or key == "GetWide" then return 20 elseif key == "GetChecked" then return false end return self end end})
end
local function form()
    local f = {}
    local more = {AddItem = true, SetName = true, SetExpanded = true, ClearControls = true, Dock = true, DockMargin = true, SetTall = true}
    function f:Help(text) LAST_HELP = text return control("text", text) end
    f.ControlHelp = f.Help
    function f:CheckBox(text, name) return control("check", text, name) end
    function f:NumSlider(text, name, lo, hi, decimals) local c = control("slider", text, name) c.lo, c.hi = lo, hi return c end
    function f:ComboBox(text, name) local c = control("combo", text, name) c.choices = {} function c:AddChoice(label, value) c.choices[#c.choices + 1] = {label, value} return #c.choices end return c end
    function f:Button(text, command) local c = control("button", text) c.command = command return c end
    return setmetatable(f, {__index = function(_, key) if more[key] then return function() end end end})
end
vgui = {Create = function(kind) if kind == "DForm" then return form() end return control(kind) end}
spawnmenu = {AddToolMenuOption = function(_, _, _, _, _, _, build) BUILD = build end, ActivateTool = function() end}
-- The interface that the character library's pages are written for (physics_settings.lua, SettingsForm).
local function characterForm()
    local f = form()
    local ui = {root = f, form = true, muted = Color(1, 1, 1)}
    function ui.text(text) return f:Help(text) end function ui.status() return f:Help("") end
    function ui.check(name, text) return f:CheckBox(text, name) end
    function ui.number(text, lo, hi, decimals) return f:NumSlider(text, nil, lo, hi, decimals) end
    function ui.slider(name, text, lo, hi, decimals) return f:NumSlider(text, name, lo, hi, decimals) end
    function ui.combo(text) return f:ComboBox(text) end
    function ui.action(text, fn) local b = f:Button(text) b.DoClick = fn b.Add = function() return control("small button", "") end return b end
    function ui.binder() return control("binder", "") end function ui.collision() end function ui.accuracy() return f:NumSlider("", nil, -1, 7, 0) end
    function ui.advanced() end function ui.main() end
    return ui
end

-- Touches a control and says which settings moved.
local function touch(c)
    moved, TOUCHING = {}, true
    if c.name and c.kind ~= "button" then moved[c.name] = true end
    if c.kind == "slider" and c.OnValueChanged then c:OnValueChanged(c.lo) c:OnValueChanged(c.hi) end
    if c.kind == "check" and c.OnChange then c:OnChange(true) c:OnChange(false) c:OnChange(true) end
    if c.kind == "combo" and c.OnSelect then for i, choice in ipairs(c.choices) do c:OnSelect(i, choice[1], choice[2]) end end
    if c.ValueChanged then c:ValueChanged(Color(10, 20, 30)) c:ValueChanged(Color(200, 100, 50)) end
    TOUCHING = false
    return moved
end
local function press(c) TOUCHING = true if c.command then RunConsoleCommand(c.command) end if c.DoClick then c:DoClick() end TOUCHING = false end
-- of: the parts whose settings the page's button puts back; it has to put back whatever else the page shows, too, and the settings in also.
local SHOWN = {}
local function page(name, resets, of, build, also)
    PAGE, controls, LAST_HELP = name, {}, nil
    build()
    local shown = {} SHOWN[name] = shown
    for _, c in ipairs(controls) do
        if c.kind ~= "text" and c.kind ~= "button" and c.kind ~= "small button" then
            for setting in pairs(touch(c)) do shown[setting] = true print(table.concat({"control", name, c.kind, setting, tostring(c.text), tostring(c.lo or ""), tostring(c.hi or "")}, "\t")) end
        end
    end
    -- all of it somewhere else, and the way back
    local all, there = {}, {}
    local function add(n) if info[n] and not there[n] then there[n] = true all[#all + 1] = n end end
    for _, part in ipairs(of) do for _, n in ipairs(parts[part] or {}) do add(n) end end
    for _, list in ipairs({shown, also or {}}) do for n in pairs(list) do add(n) end end
    for _, n in ipairs(all) do local i = info[n] local d = tonumber(i.default) values[n] = d and tostring(tonumber(i.lo) and tonumber(i.lo) ~= d and i.lo or tonumber(i.hi) and tonumber(i.hi) ~= d and i.hi or d + 1) or "something else" end
    local pressed = 0
    for _, c in ipairs(controls) do if c.kind == "button" and resets[c.text] then pressed = pressed + 1 print(table.concat({"reset", name, c.text}, "\t")) press(c) end end
    for _, n in ipairs(all) do
        local a, b = tonumber(values[n]), tonumber(info[n].default)
        if not (a and b and math.abs(a - b) < 1e-6 or values[n] == info[n].default) then print(table.concat({"kept", name, n, values[n]}, "\t")) end
        values[n] = info[n].default
    end
end

---------------------------------------------------------------- the water
POPULATE = {}
include = function(path)
    if path == "nativeloader/i18n.lua" then return {A = function(t) return "water:" .. t end, L = function(t) return "companion:" .. t end, N = function(t) return t end, P = function(t) return t end, PreparePanel = function() end} end
    local module = dofile(COMPANION .. path)
    if path == "nativeloader/renderer_options.lua" and not RENDERER then
        RENDERER = {} local add = module.Add
        module.Add = function(id, convars, options) RENDERER[#RENDERER + 1] = options return add(id, convars, options) end
    end
    return module
end
local function read(path) local f = assert(io.open(path, "rb")) local s = f:read("*a") f:close() return (s:gsub("\r\n", "\n")) end
PART = "water"
RTXWater = {}
for name in read(WATER .. "autorun/rtx_water.lua"):match("local FILES = {(.-)\n}"):gmatch('"(rtx_water/[%w_]+%.lua)"') do dofile(WATER .. name) end
RTXWater.Surface = RTXWater.Surface or {}
page("RTX Water", {["water:Reset settings"] = true}, {"water"}, function() for _, fn in ipairs(POPULATE) do fn() end BUILD(form()) end)

---------------------------------------------------------------- the glass
POPULATE = {}
PART = "glass"
NLGlass = {I18n = {L = function(t) return "glass:" .. t end, Phrase = function() end}}
NLGlass.Config = dofile(GLASS .. "config.lua")
-- (Its other files want the game's physics: their settings are read out of them.)
for _, name in ipairs({"client", "damage", "debris", "debris_batches", "debris_bullets", "debris_crumbs", "debris_detail", "debris_draw", "debris_expiry", "debris_fallback", "debris_grains", "debris_melee", "debris_mesh", "debris_scene", "debris_settings", "debris_view", "geometry", "look", "shape", "sounds", "world"}) do -- (shine.lua runs as it is)
    local f = io.open(GLASS .. name .. ".lua", "rb")
    if f then f:close() for setting, default in read(GLASS .. name .. ".lua"):gmatch('CreateClientConVar%(%s*"([%w_]+)"%s*,%s*"([^"]*)"') do define(setting, default) end end
end
dofile(GLASS .. "shine.lua")
page("Glass settings", {["glass:Reset to Defaults"] = true}, {"glass"}, function() dofile(GLASS .. "menu.lua") NLGlass.BuildSettings(form()) end)

---------------------------------------------------------------- fire and smoke
POPULATE = {}
PART = "fluid"
RTXFluid = {I18n = {L = function(t) return "fluid:" .. t end}, Status = function() return "off" end}
dofile(FLUID .. "options.lua") dofile(FLUID .. "menu.lua")
page("Fire, smoke and blood", {["fluid:Reset to Defaults"] = true}, {"fluid"}, function() RTXFluid.BuildSettings(form()) end)

---------------------------------------------------------------- the characters
-- A table of settings as it stands in a file: <name>={ ... } up to the line with its closing brace.
local function literal(path, name) return assert((loadstring or load)("return {" .. assert(read(path):match("\n" .. name:gsub("%.", "%%.") .. "=(%b{})"), name .. " in " .. path):sub(2)))() end
local function settings(part, list) PART = part for _, d in ipairs(list) do define(d[1], d[2], d[3], d[4]) end end
mmdhl = {L = function(key) return "characters:" .. key end, SettingsForm = characterForm, SettingsTab = characterForm, native = {}}
-- The older page Hair and Clothing, for the row about spawning on it. (What it says to the natives and its shortcuts are left out.)
do
    local form, tab, native = mmdhl.SettingsForm, mmdhl.SettingsTab, mmdhl.native
    mmdhl.Decode, mmdhl.CollideDefault, mmdhl.SecondaryBackends, mmdhl.BindGlobalChoice, mmdhl.native = function() end, 3, {}, function() end, {GetWorkerCapabilities = function() end}
    settings("spawning", {{"mmdhl_spawn_wait", "4", 0, 10}}) settings("hair", {{"mmdhl_translate_names", "0", 0, 1}, {"mmdhl_toggle_physics_key", "0"}, {"mmdhl_reset_all_key", "0"}})
    dofile(HOTLOADER .. "physics_settings.lua") dofile(HOTLOADER .. "physics_lod.lua") mmdhl.SettingsForm, mmdhl.SettingsTab = form, tab
    -- (the rest of its settings are made in files that want the game: their names and defaults are all here)
    for name, value in pairs(mmdhl.PhysicsSettingDefaults) do define(name, value) end
    page("Hair and Clothing", {["characters:physics.restore_defaults"] = true}, {"spawning", "hair"}, function() mmdhl.BuildPhysicsSettingsForm(form()) end)
    mmdhl.native = native
end
-- (The active ragdoll's are there before the first page is built: another page may show one of them.)
local ACTIVE = {SETTINGS = literal(HOTLOADER .. "active.lua", "M.SETTINGS")}
settings("active", {{"mmdhl_active_ragdoll", assert(read(HOTLOADER .. "active.lua"):match("CreateConVar%('mmdhl_active_ragdoll','(%d)'")), 0, 1}}) settings("active", ACTIVE.SETTINGS)
settings("active", {{"mmdhl_keep_drawn", assert(read(HOTLOADER .. "seen.lua"):match("CreateClientConVar%('mmdhl_keep_drawn','(%d)'")), 0, 1}})
-- (The sounds' own, on Life and Feelings for whoever has the add-on it is about.)
settings("sounds", {{"nlsounds_muffler_last", assert(read(repo .. "/packages/sounds/nlsounds/lua/autorun/nlsounds.lua"):match('CreateConVar%("nlsounds_muffler_last", "(%d)"')), 0, 1}})
hook.GetTable = function() return {EntityEmitSound = {["1_SMEMuffler"] = function() end}} end
do
    local Life = {here = {}, DEFAULTS = {}, SETTINGS = literal(HOTLOADER .. "life.lua", "Life.SETTINGS"), CLIENT_SETTINGS = literal(HOTLOADER .. "life.lua", "Life.CLIENT_SETTINGS"), model = {TEMPERS = {{id = "balanced"}}}, Number = function() return 0 end, Available = function() return true end, Count = function() return {alive = 0, ms = 0} end}
    for _, list in ipairs({Life.SETTINGS, Life.CLIENT_SETTINGS}) do for _, d in ipairs(list) do Life.DEFAULTS[d[1]] = d[2] end settings("life", list) end
    mmdhl.life = Life
    page("Life and Feelings", {["characters:life.restore"] = true}, {"life", "sounds"}, function() dofile(HOTLOADER .. "life_ui.lua") mmdhl.BuildLifeSettingsForm(form()) end)
end
do
    local A = {SETTINGS = literal(HOTLOADER .. "anatomy.lua", "A.SETTINGS"), CLIENT_SETTINGS = literal(HOTLOADER .. "anatomy.lua", "A.CLIENT_SETTINGS"), EXPERIMENTAL = literal(HOTLOADER .. "anatomy.lua", "A.EXPERIMENTAL")}
    local function sorted(experimental) local out = {} for _, list in ipairs({A.SETTINGS, A.CLIENT_SETTINGS}) do for _, d in ipairs(list) do if (A.EXPERIMENTAL[d[1]] or false) == experimental then out[#out + 1] = d end end end return out end
    settings("joints", {{"mmdhl_realistic_ragdoll", "1", 0, 1}}) settings("joints", sorted(false)) settings("fingers", sorted(true))
    mmdhl.anatomy = A dofile(HOTLOADER .. "anatomy_ui.lua")
    page("Joints", {["characters:anatomy.restore"] = true}, {"joints"}, function() mmdhl.BuildAnatomySettingsForm(form()) end)
    page("Experimental fingers", {["characters:anatomy.restore"] = true}, {"fingers"}, function() mmdhl.BuildExperimentalFingerSettingsForm(form()) end)
end
do
    local D = {SETTINGS = literal(HOTLOADER .. "damage.lua", "D.SETTINGS"), CLIENT_SETTINGS = literal(HOTLOADER .. "damage.lua", "D.CLIENT_SETTINGS"), Available = function() return true end}
    settings("holes", D.SETTINGS) settings("holes", D.CLIENT_SETTINGS) mmdhl.damage = D dofile(HOTLOADER .. "damage_ui.lua")
    page("Bullet holes", {["characters:damage.restore"] = true}, {"holes"}, function() mmdhl.BuildDamageSettingsForm(form()) end)
end
do
    mmdhl.active = ACTIVE dofile(HOTLOADER .. "active_ui.lua")
    page("Active ragdoll", {["characters:active.restore"] = true}, {"active"}, function() mmdhl.BuildActiveSettingsForm(form()) end)
end

---------------------------------------------------------------- the large switches
POPULATE = {}
PART = "effects"
mmdhl.Open = function() end
dofile(COMPANION .. "autorun/client/nativeloader_effects.lua")
-- (Its button is for the settings of all these pages and for all that they show; the fingers' page has only its settings.)
local all = {} for _, name in ipairs({"RTX Water", "Glass settings", "Fire, smoke and blood", "Active ragdoll", "Life and Feelings", "Joints", "Bullet holes"}) do for n in pairs(SHOWN[name]) do all[n] = true end end
page("New effects", {["companion:Everything back to how it came"] = true}, {"effects", "water", "glass", "fluid", "active", "life", "joints", "fingers", "holes", "sounds"}, function() for _, fn in ipairs(POPULATE) do fn() end BUILD(form()) end, all)
for _, options in ipairs(RENDERER) do for option, value in pairs(options()) do print(table.concat({"renderer", option, value}, "\t")) end end
print("done")
