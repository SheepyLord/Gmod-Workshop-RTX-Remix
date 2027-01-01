-- Runs companion/nativeloader/lua/nativeloader/audio.lua (arg[1]) with a stand-in for the module and for the few things of the game it uses.
local scenario = arg[2]
local FILE_SIZE = 5000000
local log, hooks, convars, callbacks, fed, surfaces, hulls = {}, {}, {}, {}, {}, {}, {}
local frames, state, asks = 0, "reading", 0
Vector = function(x, y, z)
    local mt = {}
    mt.__sub = function(a, b) return Vector(a.x - b.x, a.y - b.y, a.z - b.z) end
    return setmetatable({ x = x, y = y, z = z }, mt)
end
MsgN = function(text) log[#log + 1] = text end
istable = function(v) return type(v) == "table" end
IsValid = function(v) return v ~= nil and v.valid ~= false end
local clock = 0
SysTime = function() clock = clock + 0.0002 return clock end
RealTime = function() return frames * 0.02 end
function CreateClientConVar(name, value)
    convars[name] = { value = tonumber(value), GetFloat = function(self) return self.value end }
    return convars[name]
end
cvars = { RemoveChangeCallback = function() end, AddChangeCallback = function(name, f) callbacks[name] = f end }
hook = { Add = function(event, id, f) hooks[event] = f end }
string.StripExtension = function(s) return (s:gsub("%.%w+$", "")) end
game = { GetMap = function() return "gm_test" end }
file = {
    Exists = function(path) return scenario ~= "missing" end,
    Read = function(path) return path:find("heads.dat", 1, true) and "HEADS" or path:find("%.phy$") and "PHY" or nil end,
    Open = function(path)
        assert(path == "maps/gm_test.bsp")
        if scenario == "no map" then return nil end
        local at = 0
        return { Size = function() return FILE_SIZE end, Seek = function(_, p) at = p end, Read = function(_, n) return string.rep("x", n) end, Close = function() log.closed = true end }
    end,
}
Material = function(name) return { IsError = function() return name == "broken" end, GetString = function() return name .. "_surface" end } end
local me = { valid = true, EntIndex = function() return 1 end, GetActiveWeapon = function() return { valid = true, EntIndex = function() return 50 end } end, GetHands = function() end,
    ShouldDrawLocalPlayer = function() return false end }
LocalPlayer = function() return me end
GetViewEntity = function() return me end
EyePos = function() return Vector(0, 0, 64) end
local npc = { IsPlayer = function() return false end, IsNPC = function() return true end, IsNextBot = function() return false end, GetPos = function() return Vector(10, 0, 0) end,
    EyePos = function() return Vector(10, 0, 60) end }
Entity = function(i) return i == 7 and npc or nil end
local door = { GetClass = function() return "func_door" end, IsSolid = function() return true end, IsDormant = function() return false end, GetModel = function() return "*3" end,
    OBBMins = function() return Vector(-32, -4, 0) end, OBBMaxs = function() return Vector(32, 4, 100) end, GetPos = function() return Vector(1, 2, 3) end,
    GetAngles = function() return { p = 0, y = 90, r = 0 } end, EntIndex = function() return 12 end }
local can = setmetatable({ GetClass = function() return "prop_physics" end, OBBMins = function() return Vector(-3, -3, 0) end, OBBMaxs = function() return Vector(3, 3, 8) end,
    GetModel = function() return "models/can.mdl" end }, { __index = door })
ents = { FindInSphere = function() return { door, can } end }

local module = { Version = function() return 1 end, Close = function() log.shut = true end, Set = function(t) log.set = t end, Test = function() end,
    Open = function(heads) assert(heads == "HEADS") if scenario == "unknown engine" then return nil, "another engine" end return true end,
    MapOpen = function(size) assert(size == FILE_SIZE) return { 0, 1036 } end,
    MapFeed = function(at, bytes) assert(#bytes <= 1048576) fed[#fed + 1] = { at, #bytes } end,
    MapNext = function()
        asks = asks + 1
        if asks == 1 then return { 2000, 3000000, 4000000, 10 } end
        state = "parsing"
        return {}
    end,
    MapState = function()
        if state == "parsing" then state = "asking" elseif state == "building" then state = "ready" end
        return state
    end,
    MapNames = function() return { "brick/a", "tools/toolsnodraw", "broken" }, { "models/a.mdl", "" } end,
    MapSurface = function(i, s) surfaces[i] = s end, MapHulls = function(i, b) hulls[i] = b end, MapBuild = function() state = "building" end,
    MapUse = function() log.used = true return 5, 6, 7 end, Shape = function(name) log.shape = name return true end, Things = function(rows) log.things = rows end,
    Own = function(list, first) log.own, log.first = list, first end, Places = function(rows) log.places = rows end,
    Playing = function() return { { entity = 7, channel = 2, own = false } } end, Stats = function() return { test = -1 } end }
require = function(name) assert(name == "nlaudio") log.required = true nlaudio = module end

-- A matching host sends the Lua includes. A verified client can also run its
-- own scripts in a private environment with separate hook identifiers.
local multiplayer = { listen = true, ["matching guest"] = true, ["verified only"] = true,
    ["old sender"] = true, ["listen missing"] = true }
if multiplayer[scenario] then
    local function execute(path, env)
        return setfenv(assert(loadfile(arg[3] .. "/" .. path)), env)()
    end
    local sent, calls = {}, { menus = 0, controllers = 0, Open = 0, MapOpen = 0, Close = 0 }
    execute("autorun/nativeloader_i18n.lua", setmetatable({
        SERVER = true, util = { AddNetworkString = function() end },
        file = { Exists = function() return true end, Find = function() return {} end },
        AddCSLuaFile = function(path) sent[path] = true end
    }, { __index = _G }))
    for _, name in ipairs({"Open", "MapOpen", "Close"}) do
        local real = module[name]
        module[name] = function(...)
            calls[name] = calls[name] + 1
            return real(...)
        end
    end
    if scenario == "listen missing" then file.Exists = function() return false end end
    if scenario == "old sender" then sent["nativeloader/audio.lua"] = nil end
    local clients = {}
    local function client(private)
        local env = private and setmetatable({ NATIVELOADER_VERIFIED_MULTIPLAYER = true }, { __index = _G }) or _G
        local handlers = {}
        clients[#clients + 1] = handlers
        env.hook = { Add = function(event, id, fn) handlers[event] = fn end }
        env.spawnmenu = { AddToolMenuOption = function() calls.menus = calls.menus + 1 end }
        env.include = function(path)
            if not private and not sent[path] then return nil end
            if path == "nativeloader/i18n.lua" then
                local function label(key) return key end
                return { L = label, N = label }
            end
            assert(path == "nativeloader/audio.lua")
            calls.controllers = calls.controllers + 1
            return execute(path, env)
        end
        execute("autorun/client/nativeloader_audio.lua", env)
        if handlers.InitPostEntity then handlers.InitPostEntity() end
        if handlers.PopulateToolMenu then handlers.PopulateToolMenu() end
        if handlers.Think then handlers.Think() end
        return env.NativeLoaderAudio
    end
    local controller
    if scenario ~= "verified only" then
        controller = client(false)
        if scenario == "old sender" then
            assert(not controller and calls.menus == 0, "menu without a controller")
        else
            assert(controller and convars.rtx_audio, "host did not send the sound controller")
        end
    end
    if scenario ~= "listen" and scenario ~= "listen missing" then
        local own = client(true)
        assert(own and (not controller or own == controller), "verified replay replaced the controller")
        controller = own
    end
    for _, h in ipairs(clients) do if h.ShutDown then h.ShutDown() end end
    assert(calls.controllers == 1 and calls.menus == 1)
    local missing = scenario == "listen missing"
    assert(controller.state == (missing and "missing" or "running"))
    for _, name in ipairs({"Open", "MapOpen", "Close"}) do
        assert(calls[name] == (missing and 0 or 1), name .. " called " .. calls[name] .. " times")
    end
    print("ok " .. scenario)
    return
end

local A = dofile(arg[1])
local function change(name, value) convars[name].value = value callbacks[name]() end
if scenario == "off" then convars.rtx_audio.value = 0 end
hooks.InitPostEntity()
local function run(n) for _ = 1, n do frames = frames + 1 if hooks.Think then hooks.Think() end end end
run(200)

if scenario == "off" then
    assert(not log.required and A.state == "off")            -- costs nothing, not even the module
    change("rtx_audio", 1)
    assert(log.required and A.state == "running" and log.set.on == true)
    change("rtx_audio", 0)
    assert(A.state == "off" and log.set.on == false and not log.shut)
elseif scenario == "missing" then assert(A.state == "missing" and not log.required and #log == 1)
elseif scenario == "unknown engine" then assert(A.state == "failed" and A.reason == "another engine" and log.shut and not hooks.Think)
elseif scenario == "no map" then assert(A.state == "running" and A.no_map and not log.used and log.places)
else
    assert(A.state == "running" and log.used and log.closed and A.map == "gm_test")
    local total = 0
    for _, f in ipairs(fed) do total = total + f[2] end
    assert(total == 1036 + 3000000 + 10 and fed[2][1] == 2000 and fed[3][1] == 2000 + 1048576)
    assert(surfaces[1] == "brick/a_surface" and not surfaces[2] and not surfaces[3] and hulls[1] == "PHY" and not hulls[2])
    assert(log.set.on == true and log.set.output == 0 and log.set.head == 0 and log.set.size == 1 and log.set.room == 1 and log.set.walls == 1 and log.set.kinds == 31)
    assert(log.own[1] == 1 and log.own[2] == 50 and log.first == true)
    assert(#log.places == 1 and log.places[1][1] == 7 and log.places[1][5] == 60)     -- a voice at the eyes, not at the feet
    module.Playing = function() return {{entity=7,channel=7,name="nlsounds\\v2\\speaker\\air_02.wav",own=false}} end
    run(10)
    assert(#log.places == 0, "the seated voice already has a head position")
    module.Playing = function() return {{entity=7,channel=7,name="thirdparty/nlsounds/v2/line.wav",own=false}} end
    run(10)
    assert(#log.places == 1 and log.places[1][5] == 60, "foreign dialogue is unchanged")
    local rag = {
        IsPlayer=function()return false end, IsNPC=function()return false end, IsNextBot=function()return false end,
        IsRagdoll=function()return true end, IsWeapon=function()return false end, GetModel=function()return "models/rag.mdl" end,
        GetPos=function()return Vector(200,0,30) end, WorldSpaceCenter=function()return Vector(195,0,31) end
    }
    Entity=function(i) if i==8 then return rag end end
    isvector=function(v) return type(v)=="table" and v.x~=nil end
    module.Playing = function() return {{entity=8,channel=7,name="nlsounds/v2/speaker/air_02.wav",own=false}} end
    run(10)
    assert(log.places[1][3]==-5, "ordinary centre without the character layer")
    mmdhl={life={here={[rag]={on=true}},voice={Mouth=function()return Vector(183,1,33) end}}}
    run(10)
    assert(log.places[1][3]==-17 and log.places[1][5]==3, "a prone mouth has a horizontal offset")
    mmdhl.life.here[rag].failed=true
    run(10)
    assert(log.places[1][3]==-5,"missing pose returns to the centre")
    assert(#log.things == 1 and log.things[1][2] == "*3" and log.things[1][7] == 90)  -- the door, not the can
    change("rtx_audio_weapons", 0) change("rtx_audio_head", 3) change("rtx_audio_walls", 50)
    assert(log.set.kinds == 30 and log.set.head == 2 and log.set.walls == .5)
    hooks.ShutDown()
    assert(log.shut)
end
assert(rawget(_G, "nlaudio") == nil, "a server's scripts would see the module's own name")
print("ok " .. scenario)
