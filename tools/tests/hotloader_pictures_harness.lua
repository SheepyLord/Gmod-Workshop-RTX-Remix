-- The Model Hotloader loads a character's pictures before the character stands there (mmdhl/pictures.lua). The shipped file
-- runs in both realms of one generated listen server. Loading a picture moves a clock by what it costs in the game.
-- usage: luajit hotloader_pictures_harness.lua <mmdhl/pictures.lua> <scenario> [<mmdhl/ui.lua>, for `library`]
local path, scenario = arg[1], arg[2]
local function check(ok, why) if not ok then error("FAIL " .. scenario .. ": " .. why, 2) end return ok end
function isstring(v) return type(v) == "string" end
function istable(v) return type(v) == "table" end
function isfunction(v) return type(v) == "function" end
function IsValid(v) return type(v) == "table" and v.valid ~= false end
local clock, errors = 100, {}
function SysTime() return clock end
RealTime = SysTime
function ErrorNoHalt(text) errors[#errors + 1] = text end
local V = {} V.__index = V V.__add = function(a, b) return setmetatable({a[1] + b[1]}, V) end V.__mul = function(a, n) return setmetatable({a[1] * n}, V) end
local function vector(x) return setmetatable({x}, V) end

-- Both realms, and what goes over the wire between them.
local wire = {}
local function realm(server)
    local R = {hooks = {}, timers = {}, receivers = {}}
    R.env = {
        SERVER = server, CLIENT = not server, mmdhl = {},
        hook = {Add = function(event, id, fn) R.hooks[event] = R.hooks[event] or {} R.hooks[event][id] = fn end,
            Remove = function(event, id) if R.hooks[event] then R.hooks[event][id] = nil end end},
        timer = {Create = function(key, every, times, fn) check(times == 0 and not R.timers[key], "timer " .. key) R.timers[key] = fn end, Remove = function(key) R.timers[key] = nil end},
        util = {AddNetworkString = function(name) check(server and name == "mmdhl_pictures", "net string") end, TraceLine = function(t) return {start = t.start, HitPos = t.endpos} end},
        net = {},
    }
    local message
    R.env.net.Start = function(name) message = {name = name, from = R} end
    R.env.net.WriteUInt = function(v, bits) check(bits == 16 and v >= 0 and v < 65536, "number " .. v) message[#message + 1] = v end
    R.env.net.WriteString = function(v) message[#message + 1] = v end
    R.env.net.Broadcast = function() check(server, "only the host") wire[#wire + 1] = message end
    R.env.net.SendToServer = function() check(not server, "only a client") wire[#wire + 1] = message end
    R.env.net.Receive = function(name, fn) R.receivers[name] = fn end
    R.env.net.ReadUInt = function() return table.remove(R.incoming, 1) end
    R.env.net.ReadString = R.env.net.ReadUInt
    setmetatable(R.env, {__index = _G})
    return R
end
local host, client = realm(true), realm(false)
local me = {name = "me"}
function me:GetShootPos() return vector(0) end
function me:EyeAngles() return {Forward = function() return vector(self.looks or 1) end} end
function me:GetVehicle() end
-- What the client has on its disk, and what each picture costs to load: once.
local loads, longest, requested, disk = {}, 0, {}, {}
local function manifest(id) return "mmd_hotloader/assets/" .. id .. "/manifest.json" end
local function model(letter, sizes)
    local id = letter:rep(64)
    disk[manifest(id)] = {id = id, sizes = sizes}
    return id
end
local mounted, there = {}, {}
client.env.file = {Exists = function(name, where) check(where == "DATA", "where") return disk[name] ~= nil end}
client.env.mmdhl.native = {RequestAsset = function(id) requested[id] = (requested[id] or 0) + 1 return true end}
client.env.mmdhl.DescribeAsset = function(id)
    local row = disk[manifest(id)]
    if row.broken then return nil, "broken" end
    row.asked = (row.asked or 0) + 1
    if row.asked < 4 then return nil end
    local materials = {}
    for i, ms in ipairs(row.sizes) do materials[i] = {path = "mmd/" .. id:sub(1, 16) .. "/" .. i, ms = ms} end
    return {materials = materials}
end
client.env.mmdhl.MountPackage = function(name) mounted[name] = true return true end
client.env.Material = function(name)
    local id, i = name:match("^mmd/(%x+)/(%d+)$") id = id:sub(1, 1):rep(64)
    check(mounted["data/mmd_hotloader/assets/" .. id .. "/materials-v5.gma"], "a picture before its archive is mounted")
    if not there[name] then
        there[name] = true loads[#loads + 1] = name clock = clock + disk[manifest(id)].sizes[tonumber(i)] / 1000
    end
    return {IsError = function() return false end, GetTexture = function() return {} end}
end
local spawned = {}
host.env.Spawn_NPC = function(p, name, weapon, tr) spawned[#spawned + 1] = {p = p, name = name, weapon = weapon, tr = tr, at = clock} return {name = name} end
local npcs = {}
host.env.list = {GetForEdit = function(kind) check(kind == "NPC", "list") return npcs end}
host.env.mmdhl.actorRegistrations = {}
for _, R in ipairs({host, client}) do local f = assert(loadfile(path)) setfenv(f, R.env) f() end
local P, C = host.env.mmdhl.pictures, client.env.mmdhl.pictures
for _, fn in pairs(host.hooks.Initialize) do fn() end

local silent
local function deliver()
    local mail = wire wire = {}
    for _, m in ipairs(mail) do
        local to = m.from == host and client or host
        if not (silent and to == host) then to.incoming = {m[1], m[2]} to.receivers[m.name](nil, me) end
    end
end
-- One frame of the client, which is what a player feels, then a tick of the host's timers.
local function frame()
    deliver()
    local before = clock
    for _, fn in pairs(client.hooks.Think or {}) do fn() end
    longest = math.max(longest, clock - before)
    clock = clock + .016
    local due = {} for _, fn in pairs(host.timers) do due[#due + 1] = fn end
    for _, fn in ipairs(due) do fn() end
end
local function idle() return next(client.hooks.Think or {}) == nil and next(host.timers) == nil and #wire == 0 end

if scenario == "spawn" then
    -- Fifteen large pictures and fifty small ones: 1.2 seconds in one call of the game's, one large one in the longest frame here.
    local sizes = {} for i = 1, 15 do sizes[i] = 70 + i end for i = 16, 65 do sizes[i] = .3 end
    local id = model("a", sizes)
    local ready = P.Ask(me, id)
    check(ready() == false, "nobody has loaded anything yet")
    local frames = 0
    while not ready() do frame() frames = frames + 1 check(frames < 200, "never ready") end
    check(#loads == 65, #loads .. " pictures") check(longest < .09, "the longest frame bears " .. longest * 1000 .. " ms")
    check(frames < 45, frames .. " frames") check(requested[id] == 1, "the model was not read ahead")
    -- The next one of its model waits for nothing, and nobody is asked again.
    for _ = 1, 10 do frame() end check(idle(), "something still runs")
    check(P.Ready(me, id) and P.Ask(me, id)() == true and #wire == 0, "asked again")
    -- Another player's client is another matter.
    check(not P.Ready({name = "friend"}, id), "his friend's client was never asked")
elseif scenario == "disk" then
    -- The natives read the archive first, beside the game: no picture before that, and a disk that never ends is not waited for.
    local id = model("a", {40, 40}) local frames, asked = 0, 0
    client.env.mmdhl.native.PicturesRead = function(which) check(which == id and mounted["data/mmd_hotloader/assets/" .. id .. "/materials-v5.gma"], "which archive") asked = asked + 1 check(#loads == 0, "a picture was loaded while the disk still reads") return asked > 20 end
    local ready = P.Ask(me, id) while not ready() do frame() frames = frames + 1 check(frames < 40, "it never comes") end check(#loads == 2 and asked == 21, #loads .. " pictures, asked " .. asked .. " times")
    client.env.mmdhl.native.PicturesRead = function() return false end
    local began = clock ready = P.Ask(me, model("b", {40})) while #loads < 3 do frame() check(clock - began < 12, "it waits for a disk that never ends") end check(clock - began > 9.9, "it did not wait for the disk")
elseif scenario == "limit" then
    -- A client that does not answer holds nobody up for good. The time counts from when everything else is ready.
    silent = true
    local ready = P.Ask(me, model("a", {5, 5}))
    clock = clock + 60 check(ready() == false, "the time began before anybody waited")
    clock = clock + 5.9 check(ready() == false, "too early") clock = clock + .2 check(ready() == true, "it waits for ever")
    check(not P.Ready(me, ("a"):rep(64)), "nobody has said that they are there")
    -- A late answer changes nothing and breaks nothing.
    silent = false for _ = 1, 40 do frame() end check(#errors == 0, tostring(errors[1]))
    -- Whoever has left the game waits for nothing.
    local gone = {name = "gone"} local his = P.Ask(gone, model("b", {5})) check(his() == false) gone.valid = false check(his() == true, "waits for somebody who left")
elseif scenario == "absent" then
    -- A client without the model, one that cannot read it, and words that are no model: an answer at once or no question.
    local ready, frames = P.Ask(me, ("c"):rep(64)), 0
    while not ready() do frame() frames = frames + 1 check(frames < 6, "waits for a model that is not there") end
    check(#loads == 0 and not next(requested), "asked the natives for it")
    local id = model("d", {5}) disk[manifest(id)].broken = true
    ready, frames = P.Ask(me, id), 0
    while not ready() do frame() frames = frames + 1 check(frames < 8, "waits for a broken model") end
    for _, word in ipairs({"", "../x", ("g"):rep(64), 7, {}}) do check(P.Ask(me, word)() == true and #wire == 0, "asked for " .. tostring(word)) end
    check(P.Ask(nil, model("e", {5}))() == true and #wire == 0, "asked for nobody")
elseif scenario == "flood" then
    -- However many models a server asks for at once, eight wait at most and the rest is answered without loading.
    local ready = {}
    for i = 0, 14 do ready[#ready + 1] = P.Ask(me, model(("%x"):format(i), {3, 3})) end
    for _ = 1, 400 do frame() end
    for i, fn in ipairs(ready) do check(fn(), "number " .. i .. " waits") end
    check(#loads == 16, #loads .. " pictures loaded for fifteen requests") check(idle(), "something still runs")
    -- A client can answer only for itself, and only what it was asked.
    local id = model("f", {3}) local mine = P.Ask(me, id) wire = {}
    host.incoming = {15 + 1} host.receivers.mmdhl_pictures(nil, {name = "somebody else"}) check(mine() == false, "somebody else answered for him")
    host.incoming = {999} host.receivers.mmdhl_pictures(nil, me) check(mine() == false, "an answer to nothing")
    host.incoming = {16} host.receivers.mmdhl_pictures(nil, me) check(mine() == true, "his own answer")
elseif scenario == "library" then
    -- The library window's own lines, cut out of PANEL:Think: it describes and draws a character only when its pictures are there.
    local f = assert(io.open(arg[3], "rb")) local ui = f:read("*a"):gsub("\r", "") f:close()
    local from = assert(ui:find("  if IsValid(mmdhl.previewOwner) and mmdhl.previewOwner~=self and", 1, true), "the window's preview has moved")
    local to = assert(ui:find("\n end\n local width=", from, true))
    local think = assert(loadstring("local self,native=... " .. ui:sub(from, to), "ui.lua"))
    local M, described, drawn = client.env.mmdhl, 0, 0
    M.PanelVisible = function() return false end M.Decode = function(v, e) if v == nil then return nil, e end return v end
    M.native.AssetInfo = function(id) described = described + 1 return M.DescribeAsset(id) end
    M.native.CreatePreview = function() drawn = drawn + 1 return 7 end
    client.env.util.TableToJSON = function() return "{}" end
    setfenv(think, client.env)
    local window = {ScaleMultiplier = {GetValue = function() return 1 end}, SetStatus = function(self, text) self.status = text end}
    local function look(id, most) window.selected = id window.previewError = nil for i = 1, most do if window.previewAsset == id or window.previewError then return i end think(window, M.native) frame() end return most end
    local frames = look(model("a", {40, 40, 40}), 40)
    check(window.previewAsset and drawn == 1 and #loads == 3 and frames < 14, "no preview, " .. frames .. " frames") check(described == 1, "described " .. described .. " times") check(longest < .05, "the longest frame bears " .. longest * 1000 .. " ms")
    -- One that cannot be read says so.
    local id = model("b", {5}) disk[manifest(id)].broken = true look(id, 20) check(window.previewError == "broken" and window.status == "broken", "it does not say what is wrong")
elseif scenario == "npc" then
    local id = model("a", {40, 40, 40})
    npcs.mmd_1 = {Model = "models/mmd/1.mdl", Class = "npc_citizen"} npcs.npc_zombie = {Class = "npc_zombie"}
    host.env.mmdhl.actorRegistrations["models/mmd/1.mdl"] = {rig = {asset = id}}
    local spawn = host.env.Spawn_NPC
    -- Anybody else comes in the same call, with the game's own answer.
    check(spawn(me, "npc_zombie", "weapon_pistol").name == "npc_zombie" and #spawned == 1 and spawned[1].tr == nil, "another NPC")
    check(spawn(me, "unknown").name == "unknown" and spawn(me, nil) ~= nil and #spawned == 3, "a name nobody knows")
    -- He clicks twice and looks away: both come a moment later, once each, where he pointed.
    me.looks = 3 check(spawn(me, "mmd_1", "weapon_smg1") == nil and spawn(me, "mmd_1") == nil and #spawned == 3, "it did not wait")
    me.looks = 9 local frames = 0
    while #spawned < 5 do frame() frames = frames + 1 check(frames < 40, "they never come") end
    for _ = 1, 20 do frame() end
    check(#spawned == 5 and spawned[4].tr.HitPos[1] == 3 * 2048 and spawned[5].tr.HitPos[1] == 3 * 2048, "where he looks now, not where he pointed")
    check(longest < .05, "the longest frame bears " .. longest * 1000 .. " ms") check(idle(), "something still runs")
    local weapons = {spawned[4].weapon or "none", spawned[5].weapon or "none"} table.sort(weapons) check(weapons[1] == "none" and weapons[2] == "weapon_smg1", "their weapons")
    -- From then on it is the game's own call again, with a place somebody else chose.
    local tr = {HitPos = "there"} check(spawn(me, "mmd_1", nil, tr).name == "mmd_1" and spawned[6].tr == tr, "it waits again")
    -- Read again while the game runs, nothing is wrapped twice.
    P.Wrap() check(host.env.Spawn_NPC == spawn, "wrapped twice")
    -- He leaves while his NPC waits.
    host.env.mmdhl.actorRegistrations["models/mmd/1.mdl"].rig.asset = model("b", {5}) local friend = setmetatable({name = "friend"}, {__index = me})
    spawn(friend, "mmd_1") friend.valid = false for _ = 1, 10 do frame() end check(#spawned == 6 and next(host.timers) == nil, "an NPC for somebody who left")
    -- Nobody can pile them up without end.
    for _ = 1, 40 do spawn(me, "mmd_1") end check(#spawned == 6 + 24, (#spawned - 6) .. " came at once of 40")
elseif scenario == "preview" then
    -- He clicks through the library: only the one he stays at is loaded to the end, one picture a frame.
    local sizes = {} for i = 1, 12 do sizes[i] = 50 end
    local a, b, d = model("a", sizes), model("b", sizes), model("d", sizes)
    check(C.Loaded(a) == false, "there before it was asked for")
    for _ = 1, 9 do frame() C.Loaded(a) end local some = #loads check(some > 2 and some < 12, some .. " of the first one's")
    check(C.Loaded(b) == false) for _ = 1, 40 do frame() if C.Loaded(b) then break end end
    check(C.Loaded(b) == true and #loads == some + 12, "the first one was loaded on: " .. #loads) check(#wire == 0, "a preview tells the host") check(longest < .06, "the longest frame bears " .. longest * 1000 .. " ms")
    for _ = 1, 5 do frame() end check(idle(), "something still runs")
    -- A character that is to come goes before a preview, which goes on afterwards with what is left.
    check(C.Loaded(a) == false) for _ = 1, 4 do frame() end
    local ready, frames = P.Ask(me, d), 0 while not ready() do frame() C.Loaded(a) frames = frames + 1 check(frames < 25, "it waits for the preview") end
    local before = 0 for _, name in ipairs(loads) do if name:find("aaaa", 1, true) then before = before + 1 end end check(before < 12, "the preview went first")
    for _ = 1, 30 do frame() if C.Loaded(a) then break end end check(C.Loaded(a) and #loads == 36, #loads .. " pictures of three models")
    -- What is there needs no second look, and what cannot be loaded does not keep its preview waiting: that says what is wrong.
    check(C.Loaded(d) and C.Loaded(b) and C.Loaded("no model") and C.Loaded(nil), "it asks for what is there")
    local gone = ("e"):rep(64) check(C.Loaded(gone) == false) for _ = 1, 3 do frame() end check(C.Loaded(gone) == true, "a preview waits for a model that is not there")
    for _ = 1, 5 do frame() end check(idle(), "something still runs")
    -- One he has previewed comes without a wait longer than the way there and back.
    ready = P.Ask(me, b) for _ = 1, 8 do frame() end check(ready() and #loads == 36, "loaded twice")
else
    error("unknown scenario " .. tostring(scenario))
end
check(#errors == 0, tostring(errors[1]))
print("PASS " .. scenario)
