-- How glass shines (nlglass/shine.lua): the shipped file and the companion's renderer_options.lua with a stand-in game.
-- luajit glass_shine_harness.lua <glass addon lua folder> <companion lua folder>; prints PASS.
local glass, companion = arg[1], arg[2]
assert(glass and companion, "usage: glass_shine_harness.lua <glass/addon/lua> <companion lua>")
local function eq(a, b, why) if a ~= b then error((why or "") .. ": " .. tostring(a) .. " ~= " .. tostring(b), 2) end end
function istable(v) return type(v) == "table" end
function isfunction(v) return type(v) == "function" end
function math.Clamp(v, lo, hi) return math.max(lo, math.min(hi, v)) end
local values, defaults, callbacks, timers, hooks, told = {}, {}, {}, {}, {}, {}
file = {Exists = function() return true end, Size = function() return -1 end, Read = function() end, CreateDir = function() end, Write = function() end}
local function object(n) return {GetName = function() return n end, GetString = function() return values[n] end, GetDefault = function() return defaults[n] end, GetFloat = function() return tonumber(values[n]) end, GetBool = function() return tonumber(values[n]) ~= 0 end} end
function CreateClientConVar(n, d, keep, _, _, lo, hi) assert(keep, "kept by the game") assert(lo == 0 and hi) defaults[n], values[n] = d, d return object(n) end
function GetConVar(n) return object(n) end
cvars = {AddChangeCallback = function(n, fn) callbacks[n] = callbacks[n] or {} table.insert(callbacks[n], fn) end}
hook = {Add = function(e, _, fn) hooks[e] = fn end}
timer = {Create = function(id, _, _, fn) timers[id] = fn end, Remove = function(id) timers[id] = nil end, Exists = function(id) return timers[id] ~= nil end}
RemixConfig = {SetConfigVariable = function(o, t) told[#told + 1] = o .. "=" .. t return true end}
include = function(path) return dofile(companion .. "/" .. path) end
NLGlass = {Config = {Debris = {{"rtx_glass_crumbs", "1"}}}, I18n = {L = function(t) return t end}}
dofile(glass .. "/nlglass/shine.lua")
hooks.InitPostEntity() timers["nativeloader_renderer_options.start"]() eq(#told, 0, "nothing is told that nobody changed") eq(#NLGlass.Config.Debris, 5, "the page's reset knows all four")
local function set(n, v) values[n] = v for _, fn in ipairs(callbacks[n]) do fn() end local t = timers.nativeloader_renderer_options timers.nativeloader_renderer_options = nil t() return told[#told] end
eq(set("rtx_glass_edges", "50"), "rtx.gmod.glassEdgeGlints=1.000", "half as bright") eq(set("rtx_glass_edges", "900"), "rtx.gmod.glassEdgeGlints=2.500", "never chalk") eq(set("rtx_glass_edges", "100"), "rtx.gmod.glassEdgeGlints=2.000", "as made")
eq(set("rtx_glass_light", "0"), "rtx.gmod.glassLight=False", "no light through it") eq(set("rtx_glass_light", "1"), "rtx.gmod.glassLight=True", "and again") eq(set("rtx_glass_light_bands", "200"), "rtx.gmod.glassLightPattern=2.000", "strong bands")
eq(set("rtx_glass_lamps", "0"), "rtx.gmod.lampGlints=0.000", "no lamps") eq(#told, 7, "each once")
-- the page's rows: the bands are grey while the light is off
local rows = {} local function row(kind) return function(_, text, name) local c = {name = name, SetEnabled = function(s, b) s.on = b end, SetAlpha = function(s, a) s.alpha = a end} rows[#rows + 1] = c rows[name or text or 0] = c return c end end
NLGlass.Shine.Rows({Help = row("help"), NumSlider = row("slider"), CheckBox = row("check")})
for _, s in ipairs(NLGlass.Shine.SETTINGS) do assert(rows[s[1]], s[1] .. " has no row") end
local bands = rows.rtx_glass_light_bands bands:Think() eq(bands.on, true, "bands") values.rtx_glass_light = "0" bands:Think() eq(bands.on, false, "none without light") assert(bands.alpha < 200 and rows["Bands of light on the floor (%)"].alpha < 200, "and it looks so, its words too") values.rtx_glass_light = "1" bands:Think() eq(bands.on, true, "back")
print("PASS")
