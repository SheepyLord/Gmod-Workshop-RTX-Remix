-- Runs the companion's spawn icon pacing, LuaJIT limits and SQLite WAL files (ADRs 0403-0405) against small stand-ins
-- for the game: a SpawnIcon whose SetModel calls its model image as GMod's does, jit.opt and sql that record what they
-- were asked, convars with change callbacks. Usage: luajit speedups_harness.lua <file> <scenario>; prints PASS <scenario>.
local source, scenario = ...
local function eq(a, b, why) assert(a == b, (why or "") .. ": " .. tostring(a) .. " ~= " .. tostring(b)) end
CLIENT, SERVER = true, false
FCVAR_ARCHIVE = 128
function isfunction(v) return type(v) == "function" end
function IsValid(v) return type(v) == "table" and v.valid == true end
table.maxn = table.maxn or function(t) local n = 0 for k in pairs(t) do if type(k) == "number" and k > n then n = k end end return n end

local hooks = {}
hook = {Add = function(event, id, fn) hooks[event] = hooks[event] or {} hooks[event][id] = fn end,
    Remove = function(event, id) if hooks[event] then hooks[event][id] = nil end end}
local function run_hooks(event) for _, fn in pairs(hooks[event] or {}) do fn() end end

local convars, callbacks = {}, {}
local function convar(name, default)
    convars[name] = convars[name] or {value = default}
    local cv = convars[name]
    return {GetBool = function() return tonumber(cv.value) ~= 0 end, GetString = function() return cv.value end}
end
function CreateClientConVar(name, default) return convar(name, default) end
function CreateConVar(name, default) return convar(name, default) end
cvars = {AddChangeCallback = function(name, fn) callbacks[name] = fn end}
local function set_convar(name, value)
    local old = convars[name].value
    convars[name].value = value
    if callbacks[name] then callbacks[name](name, old, value) end
end

local frame = 1
function FrameNumber() return frame end

if scenario:match("^icons") then
    -- A SpawnIcon as GMod's vgui/spawnicon.lua makes it: its own fields, then its model image's SetModel, then the
    -- tooltip. The model image records what it was given and when.
    local images = {}
    local Image = {}
    Image.__index = Image
    function Image:SetModel(mdl, skin, bodygroups) self.model = {mdl, skin, bodygroups, frame} end
    local SpawnIcon = {}
    function SpawnIcon:SetModel(mdl, skin, bodygroups)
        self.m_strModelName = mdl
        self.m_iSkin = skin or 0
        self.m_strBodyGroups = bodygroups or "000000000"
        self.Icon:SetModel(mdl, skin, bodygroups)
        if mdl == "models/bad.mdl" then error("a failing add-on wrapper") end
        self.tooltip = mdl
    end
    function SpawnIcon:RebuildSpawnIcon() self.rebuilt_with = self.Icon.model and self.Icon.model[1] end
    vgui = {GetControlTable = function(name) return name == "SpawnIcon" and SpawnIcon or nil end}
    local function make()
        local icon = setmetatable({valid = true}, {__index = SpawnIcon})
        icon.Icon = setmetatable({valid = true}, Image)
        images[#images + 1] = icon.Icon
        return icon
    end
    dofile(source)
    if scenario == "icons" then
        local icons = {}
        for i = 1, 40 do
            icons[i] = make()
            icons[i]:SetModel("models/m" .. i .. ".mdl", 1, "000000001")
        end
        for i = 1, 40 do
            eq(icons[i].m_strModelName, "models/m" .. i .. ".mdl", "model name at once " .. i)
            eq(icons[i].tooltip, "models/m" .. i .. ".mdl", "tooltip at once " .. i)
            eq(icons[i].m_iSkin, 1, "skin at once " .. i)
        end
        for i = 1, 12 do eq(icons[i].Icon.model[1], "models/m" .. i .. ".mdl", "first twelve at once " .. i) end
        for i = 13, 40 do eq(icons[i].Icon.model, nil, "later ones wait " .. i) end
        -- The instance override is gone: the model image's own method again.
        eq(rawget(icons[20].Icon, "SetModel"), nil, "no instance override left")
        frame = 2
        run_hooks("Think")
        for i = 13, 28 do eq(icons[i].Icon.model[1], "models/m" .. i .. ".mdl", "sixteen next frame " .. i) end
        eq(icons[29].Icon.model, nil, "the rest still waits")
        eq(icons[13].Icon.model[2], 1, "skin given to the image")
        eq(icons[13].Icon.model[3], "000000001", "body groups given to the image")
        frame = 3
        run_hooks("Think")
        for i = 29, 40 do eq(icons[i].Icon.model[1], "models/m" .. i .. ".mdl", "the rest " .. i) end
        -- A second SetModel before the drain: only the last model reaches the image, once.
        frame = 4
        local a = {}
        for i = 1, 13 do a[i] = make() a[i]:SetModel("models/a" .. i .. ".mdl") end
        a[13]:SetModel("models/b13.mdl")  -- the 14th call of the frame: still waiting, replaced
        frame = 5
        run_hooks("Think")
        eq(a[13].Icon.model[1], "models/b13.mdl", "the last model wins")
        -- A rebuild applies the pending image first.
        frame = 6
        local r = {}
        for i = 1, 13 do r[i] = make() r[i]:SetModel("models/r" .. i .. ".mdl") end
        eq(r[13].Icon.model, nil, "13th waits")
        r[13]:RebuildSpawnIcon()
        eq(r[13].rebuilt_with, "models/r13.mdl", "rebuilt with the pending model")
        -- An icon removed before the drain is skipped.
        frame = 7
        local gone = {}
        for i = 1, 13 do gone[i] = make() gone[i]:SetModel("models/g" .. i .. ".mdl") end
        gone[13].Icon.valid = false
        frame = 8
        run_hooks("Think")
        eq(gone[13].Icon.model, nil, "an invalid image is skipped")
    elseif scenario == "icons_off" then
        set_convar("nativeloader_spawnicon_pacing", "0")
        local icons = {}
        for i = 1, 30 do icons[i] = make() icons[i]:SetModel("models/o" .. i .. ".mdl") end
        for i = 1, 30 do eq(icons[i].Icon.model[1], "models/o" .. i .. ".mdl", "off: all at once " .. i) end
    elseif scenario == "icons_error" then
        -- The icon's own SetModel fails after its image call (an add-on's wrapper, say): the error reaches the caller,
        -- the model image keeps no stand-in, and its call is still applied later, as it would have been at once.
        local icons = {}
        for i = 1, 12 do icons[i] = make() icons[i]:SetModel("models/e" .. i .. ".mdl") end
        local bad = make()
        local ok, err = pcall(function() bad:SetModel("models/bad.mdl") end)
        assert(not ok and tostring(err):find("a failing add-on wrapper", 1, true), "the error reaches the caller")
        eq(rawget(bad.Icon, "SetModel"), nil, "no instance override left after an error")
        frame = 2
        run_hooks("Think")
        eq(bad.Icon.model[1], "models/bad.mdl", "its image call applied later")
    end
    -- Installing twice wraps once.
    local before = SpawnIcon.SetModel
    run_hooks("Initialize")
    eq(SpawnIcon.SetModel, before, "installed once")
elseif scenario:match("^jit") then
    local asked, flushed = {}, 0
    jit = {opt = {start = function(...) asked[#asked + 1] = table.concat({...}, ",") end},
        flush = function() flushed = flushed + 1 end}
    if scenario == "jit_server" then CLIENT, SERVER = false, true end
    dofile(source)
    eq(asked[1], "maxtrace=8000,maxmcode=16384", "raised at load")
    eq(flushed, 0, "no flush at load")
    local name = scenario == "jit_server" and "nativeloader_luajit_limits_server" or "nativeloader_luajit_limits"
    set_convar(name, "0")
    eq(asked[2], "maxtrace=1000,maxmcode=512", "LuaJIT's limits back")
    eq(flushed, 1, "and a flush")
    set_convar(name, "1")
    eq(asked[3], "maxtrace=8000,maxmcode=16384", "raised again")
    -- Once per map, a frame after every InitPostEntity handler has ended (ADR 0521).
    local said = 0
    SysTime = os.clock
    local level = 0
    GetConVar = function(name) assert(name == "developer") return {GetInt = function() return level end} end
    MsgN = function(text) assert(text:find(CLIENT and "client" or "server", 1, true)) said = said + 1 end
    run_hooks("Think")
    eq(flushed, 1, "nothing before the map's loading is over")
    run_hooks("InitPostEntity")
    eq(flushed, 1, "not while InitPostEntity runs")
    run_hooks("Think")
    eq(flushed, 2, "one flush a frame later")
    for _ = 1, 50 do run_hooks("Think") end
    eq(flushed, 2, "and no other")
    eq(said, 0, "a player's console says nothing")
    level = 1
    run_hooks("InitPostEntity") run_hooks("Think")
    eq(said, 1, "a developer's says it, once per map")
    eq(#asked, 3, "the limits stay as they are")
elseif scenario == "jit_missing" then
    jit = nil
    dofile(source)  -- nothing to do, no error
elseif scenario:match("^sql") then
    local statements, mode = {}, scenario == "sql_already" and "wal" or "delete"
    sql = {Query = function(q) statements[#statements + 1] = q end,
        QueryValue = function(q)
            statements[#statements + 1] = q
            local wanted = q:match("^PRAGMA journal_mode=(%a+)$")
            if wanted then mode = wanted:lower() end
            return mode
        end}
    if scenario == "sql_server" then CLIENT, SERVER = false, true end
    dofile(source)
    local text = table.concat(statements, ";")
    eq(mode, "wal", "WAL at load")
    assert(text:find("PRAGMA synchronous=NORMAL", 1, true), "synchronous=NORMAL: " .. text)
    if scenario == "sql_already" then
        assert(not text:find("journal_mode=WAL", 1, true), "already WAL: not asked again: " .. text)
    end
    local name = scenario == "sql_server" and "nativeloader_sqlite_wal_server" or "nativeloader_sqlite_wal"
    set_convar(name, "0")
    eq(mode, "delete", "the journal back when switched off")
    set_convar(name, "1")
    eq(mode, "wal", "WAL again")
elseif scenario == "rtx_off" then
    -- A start without RTX: the file returns before doing anything.
    function NativeLoaderRTXStart() return false end
    local touched = false
    jit = {opt = {start = function() touched = true end}, flush = function() touched = true end}
    sql = {Query = function() touched = true end, QueryValue = function() touched = true end}
    vgui = {GetControlTable = function() touched = true end}
    dofile(source)
    assert(not touched, "nothing done without RTX")
    assert(next(hooks) == nil, "no hook without RTX")
end
print("PASS " .. scenario)
