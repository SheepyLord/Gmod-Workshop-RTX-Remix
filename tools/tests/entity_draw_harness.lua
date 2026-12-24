-- Runs the RTX fixes' entity draw fix (cl_rtx_misc.lua) or the render core's frame start (customrender/render_core.lua)
-- against stand-ins for the engine. Arguments: a scenario and the file. Scenarios: draws, trace <seed> (prints every
-- native call of a random session, to compare two versions of the file), collector, collector_off, collector_old.
local scenario, path, seed = arg[1], arg[2], tonumber(arg[3] or "1")
local function check(value, message) if not value then error(message, 2) end end

CLIENT, SERVER = true, false
STUDIO_STATIC_LIGHTING = 16
local now, frame = 100, 1
function RealTime() return now end
CurTime = RealTime
SysTime = os.clock
function FrameNumber() return frame end
function EyePos() return {} end
function DebugPrint() end
function ErrorNoHalt(text) error(text) end
function istable(v) return type(v) == "table" end
function isfunction(v) return type(v) == "function" end
function isstring(v) return type(v) == "string" end
function IsValid(v) return v ~= nil and v ~= NULL end
function table.Empty(t) for k in pairs(t) do t[k] = nil end end
function math.Clamp(value, low, high) return math.min(math.max(value, low), high) end
function Vector(x, y, z) return {x = x or 0, y = y or 0, z = z or 0} end
file = {Exists = function() return false end}
halo, cvars, concommand = {}, {AddChangeCallback = function() end}, {Add = function() end}
timer = {Simple = function() end, Create = function() end, Exists = function() return false end, Remove = function() end}
local hooks, values = {}, {}
hook = {Add = function(event, name, fn) hooks[event] = hooks[event] or {} hooks[event][name] = fn end, Remove = function() end}
function CreateClientConVar(name, default)
    if values[name] == nil then values[name] = tostring(default) end
    return {GetBool = function() return tonumber(values[name]) ~= 0 end, GetInt = function() return tonumber(values[name]) end,
        GetFloat = function() return tonumber(values[name]) end, GetString = function() return values[name] end}
end
function GetConVar(name) return values[name] and CreateClientConVar(name) end
function RunConsoleCommand() end

-- Entities are userdata, as in the game: a method or a field is asked of the type's __index.
local log, looks, tables = {}, 0, setmetatable({}, {__mode = "k"})
local function say(...) log[#log + 1] = table.concat({...}, " ") end
local metas = {Entity = {}, Player = {}}
FindMetaTable = function(name) return metas[name] end
local E = metas.Entity
E.__index = function(self, key)
    local value = E[key]
    if value ~= nil then return value end
    return tables[self][key]
end
E.__newindex = function(self, key, value) tables[self][key] = value end
metas.Player.__index = function(self, key)
    local value = metas.Player[key]
    if value ~= nil then return value end
    return E.__index(self, key)
end
metas.Player.__newindex = E.__newindex
function E:GetModel() return tables[self].model end
function E:GetMaterial() return tables[self].material end
function E:GetMaterials() looks = looks + 1 local out = {} for i = 1, tables[self].slots do out[i] = "slot" .. i end return out end
function E:GetSubMaterial(slot) looks = looks + 1 return tables[self].subs[slot] or "" end
function E:EntIndex() return tables[self].index end
function E:GetClass() return tables[self].class or "prop_physics" end
function E:DrawModel(flags) say("draw", tables[self].index, flags) end
local function entity(index, kind)
    local ent = newproxy(true)
    local meta = getmetatable(ent)
    -- A userdata keeps its own metatable here; the shared one is what the fix has to see.
    debug.setmetatable(ent, metas[kind or "Entity"])
    tables[ent] = {index = index, model = "models/m" .. index % 5 .. ".mdl", slots = 1 + index % 5, material = "", subs = {}}
    return ent, meta
end
function Material(name) return name end
render = {SupportsVertexShaders_2_0 = function() return true end,
    SuppressEngineLighting = function(on) say("suppress", tostring(on)) end,
    MaterialOverride = function(mat) say("override", tostring(mat)) end,
    MaterialOverrideByIndex = function(slot, mat) say("slot", tostring(slot), tostring(mat)) end}
local all = {}
ents = {GetAll = function() return all end, CreateClientside = function() end}

if scenario == "draws" or scenario == "trace" then
    dofile(path)
    local created = hooks.OnEntityCreated.RTXEntityFixups
    for i = 1, 40 do all[i] = entity(i, i % 9 == 0 and "Player" or nil) created(all[i]) end
    local function draw(ent, flags)
        local fix = ent.RenderOverride
        check(fix, "every entity gets the draw fix")
        fix(ent, flags)
    end
    if scenario == "trace" then
        math.randomseed(seed)
        local r = math.random
        for _ = 1, 400 do
            local ent = all[r(#all)]
            local own, act = tables[ent], r(12)
            if act == 1 then own.material = r(2) == 1 and "" or "mat" .. r(5) now = now + 0.6
            elseif act <= 3 then own.subs[r(0, own.slots - 1)] = r(3) > 1 and "sub" .. r(6) or nil now = now + 0.6
            elseif act == 4 then local n = r(0, 4) own.model, own.slots = "models/m" .. n .. ".mdl", 1 + n
            elseif act == 5 then values.rtx_disablevertexlighting = tostring(r(0, 1))
            elseif act == 6 then values.rtx_experimental_manuallight = r(4) == 1 and "1" or "0"
            elseif act == 7 then metas.Player.DrawModel = r(2) == 1 and function(self, flags) say("player", tables[self].index, flags) end or nil
            end
            now = now + 1 / 60
            for _ = 1, r(1, 6) do draw(all[r(#all)], ({nil, 0, 1, 16, 17, 145})[r(6)]) end
        end
        print(table.concat(log, "\n"))
        return
    end
    -- What one draw tells the engine, in this order.
    local function told(ent, flags) log = {} draw(ent, flags) return table.concat(log, "|") end
    check(told(all[1], 1) == "suppress false|draw 1 17|override nil|suppress false", told(all[1], 1))
    check(told(all[1]) == "suppress false|draw 1 16|override nil|suppress false", "no flags")
    check(told(all[1], 16) == "suppress false|draw 1 16|override nil|suppress false", "the static lighting flag twice")
    local two = tables[all[4]]
    two.material, two.subs[0], two.subs[3] = "whole", "a", "b"
    now = now + 1
    check(told(all[4], 1) == "suppress false|override whole|slot 0 a|slot 3 b|draw 4 17|override nil|slot nil nil|suppress false",
        "an entity with a material and two of its slots changed: " .. told(all[4], 1))
    two.subs[0] = nil
    now = now + 0.5
    check(told(all[4], 1) == "suppress false|override whole|slot 3 b|draw 4 17|override nil|slot nil nil|suppress false",
        "a slot put back is seen within half a second")
    two.model, two.slots, two.subs = "models/m0.mdl", 1, {[0] = "c"}
    check(told(all[4], 1):find("slot 0 c", 1, true) and not told(all[4], 1):find("slot 3", 1, true), "another model at once")
    -- A function another add-on gave players of their own is called for players, and only for them.
    metas.Player.DrawModel = function(self, flags) say("player", tables[self].index, flags) end
    check(told(all[9], 1) == "suppress false|player 9 17|override nil|suppress false", "a player's own DrawModel")
    check(told(all[10], 1) == "suppress false|draw 10 17|override nil|suppress false", "a prop's stays")
    metas.Player.DrawModel = nil
    values.rtx_experimental_manuallight = "1"
    check(told(all[1], 1) == "", "manual lighting draws nothing here")
    values.rtx_experimental_manuallight = "0"
    -- At rest: no table for a draw, and the lists are not all read again in one frame.
    for _ = 1, 120 do now = now + 1 / 60 for _, ent in ipairs(all) do draw(ent, 1) end end
    local most = 0
    for _ = 1, 60 do
        now, looks = now + 1 / 60, 0
        for _, ent in ipairs(all) do draw(ent, 1) end
        most = math.max(most, looks)
    end
    check(most > 0 and most < 90, "one frame read " .. most .. " slots of 40 entities again")
    say = function() end
    collectgarbage() collectgarbage("stop")
    local before = collectgarbage("count")
    for _ = 1, 1000 do for i = 1, 40 do draw(all[i], 1) end end
    local kb = collectgarbage("count") - before
    collectgarbage("restart")
    check(kb < 200, "40,000 draws made " .. math.floor(kb) .. " KB of garbage")
    print("PASS draws")
    return
end

-- The collector: a client's heap in small, garbage in every frame, and a count of the collections that ended.
if scenario == "collector_old" then newproxy = nil end
local made = newproxy
if scenario == "collector_off" then values.rtx_rendercore_gc_step = "0" end
local forced, collect = 0, collectgarbage
collectgarbage = function(what, size) if what == "step" then forced = forced + 1 end return collect(what, size) end
render.GetColorModulation = function() return 1, 1, 1 end
dofile(path)
check(RemixRenderCore and RemixRenderCore.BeginFrame, "the render core is there")
RemixRenderCore.StepJobs = RemixRenderCore.StepJobs or function() end
local live = {}
for i = 1, 60000 do live[i] = {i, {i}, tostring(i)} end
collect() collect()
local base, ended, peak, trash = collect("count"), 0, 0, nil
local function mark() local p = made(true) getmetatable(p).__gc = function() ended = ended + 1 mark() end end
if made then mark() end
local perFrame = 60 -- KB
for _ = 1, 4000 do
    frame = frame + 1
    for i = 1, perFrame do trash = {i, i, i, i, i, i, i, i, i, i, i, i, i, i, i, i, i, i, i, i, i, i, i, i, i, i, i, i, i, i, i, i, i, i, i, i, i, i, i, i, i, i, i, i, i, i, i, i, i, i, i, i, i, i, i, i, i, i, i, i, i, i, i, i, i, i, i, i, i, i, i, i, i, i, i, i, i, i, i, i, i, i, i, i, i, i, i, i, i, i, i, i, i, i, i, i, i, i, i, i, i, i, i, i, i, i, i, i, i, i, i, i, i, i, i, i, i, i, i, i, i, i, i, i} end
    -- Twice in a frame, as with a skybox: the work of one real frame is done once.
    RemixRenderCore.BeginFrame(false, true)
    RemixRenderCore.BeginFrame(false, false)
    peak = math.max(peak, collect("count"))
end
io.write(string.format("live %.1f MB, peak %.1f MB, %d collections, %d forced steps\n", base / 1024, peak / 1024, ended, forced))
if scenario == "collector_off" then
    check(forced == 0, "0 leaves the collector to Lua")
elseif scenario == "collector_old" then
    check(forced == 4000, "without a way to see the end every frame steps, as before")
else
    -- 4,000 frames make about 240 MB. A collection may begin every 8 MB (15 % of this heap is less), and does.
    check(ended >= 12 and ended <= 36, ended .. " collections")
    check(forced < 3000, "steps were forced in " .. forced .. " of 4,000 frames")
    check(peak < base + 8 * 1024 + 12 * 1024, "the heap grew by " .. math.floor(peak - base) .. " KB")
    -- One that ends between two frames, in a step of Lua's own, is over: the next frame must not begin another.
    local before
    repeat
        before, frame = forced, frame + 1
        for i = 1, 60 do trash = {i, tostring(i) .. frame, {i, i, i, i, i, i, i, i}} end
        RemixRenderCore.BeginFrame(false, false)
    until forced > before
    collect("collect")
    before = forced
    for _ = 1, 20 do frame = frame + 1 RemixRenderCore.BeginFrame(false, false) end
    check(forced == before, "a collection was begun again right after the last one ended")
end
check(#live == 60000 and trash)
print("PASS " .. scenario)
