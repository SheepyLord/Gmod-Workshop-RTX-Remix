-- Runs the shipped cl_flashlight.lua with a mocked GMod and checks the RTX Remix lighting page (ADR 0209 follow-up).
local root, mode = arg[1], arg[2]
local function fail(msg) io.stderr:write('FAIL ' .. msg .. '\n') os.exit(1) end
local function eq(a, b, why) if a ~= b then fail((why or '') .. ' ' .. tostring(a) .. ' ~= ' .. tostring(b)) end end

local stub = {}
setmetatable(stub, { __index = function(t) return t end, __call = function(t) return t end })
local hooks, options, convars = {}, {}, {}
CLIENT = true
hook = { Add = function(event, name, fn) hooks[event] = hooks[event] or {} hooks[event][name] = fn end }
function CreateClientConVar(name) convars[name] = true return stub end
function GetConVar(name) return { GetInt = function() return 0 end, GetFloat = function() return 0 end } end
function Color() return {} end
function IsValid() return false end
function RunConsoleCommand() end
spawnmenu = { AddToolMenuOption = function(tab, cat, id, label, cmd, cfg, build)
    options[#options + 1] = { tab = tab, cat = cat, id = id, label = label, build = build } end }
function include(path) return dofile(root .. '/' .. path) end
setmetatable(_G, { __index = function(_, k) if k == 'NativeLoaderRTXStart' then return nil end return stub end })

local bound = {}
local function mock_panel()
    local p = {}
    function p:Help() return stub end
    function p:AddItem() end
    function p:CheckBox(label, cvar) bound[#bound + 1] = { 'check', cvar } return stub end
    function p:NumSlider(label, cvar) bound[#bound + 1] = { 'slider', cvar } return stub end
    function p:ComboBox() local c = { choices = 0 } function c:SetValue() end function c:AddChoice() self.choices = self.choices + 1 end return c end
    return p
end
local binders = {}
vgui = { Create = function(kind)
    local o = setmetatable({}, { __index = function() return function() return stub end end })
    if kind == 'DBinder' then function o:SetConVar(name) binders[#binders + 1] = name end end
    return o end }

local function load_file()
    MMDVMDNPC = { L = function(key) return key end }
    dofile(root .. '/mmd_vmd_npc/cl_flashlight.lua')
end

if mode == 'rtx' or mode == 'norx' or mode == 'unknown' then
    if mode == 'rtx' then NativeLoaderRTXStart = function() return true end
    elseif mode == 'norx' then NativeLoaderRTXStart = function() return false end end
    load_file()
    load_file()                                         -- a second load must not add a second page
    local n = 0 for _ in pairs(hooks.PopulateToolMenu or {}) do n = n + 1 end
    eq(n, 1, 'one PopulateToolMenu hook')
    for _, fn in pairs(hooks.PopulateToolMenu) do fn() end
    if mode ~= 'rtx' then eq(#options, 0, 'nothing registered outside an RTX start') print('PASS lighting ' .. mode) return end
    eq(#options, 1, 'one page')
    local o = options[1]
    eq(o.tab, 'RTX Remix') eq(o.cat, 'Lights') eq(o.id, 'mmd_vmd_npc_lighting')
    eq(o.label, 'mmd_vmd_npc.lighting.page', 'label key')
    o.build(mock_panel())
    -- The tool's sub-tab calls the same function: its panel binds the same settings.
    local first = {} for _, b in ipairs(bound) do first[#first + 1] = b[1] .. ':' .. b[2] end
    local firstBinders = #binders
    bound, binders = {}, {}
    MMDVMDNPC.BuildLightingControls(mock_panel())
    local second = {} for _, b in ipairs(bound) do second[#second + 1] = b[1] .. ':' .. b[2] end
    eq(table.concat(first, ','), table.concat(second, ','), 'same controls on both pages')
    eq(#binders, firstBinders, 'same key binders')
    assert(#first >= 20, 'controls bound: ' .. #first)
    local seen = {}
    for _, b in ipairs(bound) do eq(convars[b[2]], true, 'client convar exists: ' .. b[2]) seen[b[2]] = true end
    assert(seen.mmd_vmd_npc_flashlight_enabled and seen.mmd_vmd_npc_flashlight_brightness and seen.mmd_vmd_npc_flashlight_offset_up)
    eq(binders[1], 'mmd_vmd_npc_flashlight_key', 'the key binder follows its convar')
    eq(convars.mmd_vmd_npc_flashlight_key, true)
    print('PASS lighting rtx')
else
    fail('unknown mode')
end
