-- A character that is out of the player's sight for a while (PresentationReleased in mmdhl/carrier.lua, the client's
-- instances in mmdhl/instances.lua): when its world is kept and when it goes. The function is cut out of the shipped file,
-- instances.lua is loaded whole, and the natives count what is made and destroyed.
-- usage: luajit hotloader_absence_harness.lua <mmdhl/carrier.lua> <mmdhl/instances.lua>
local function check(ok, why) if not ok then error("FAIL " .. why, 2) end end
local function read(path) local f = assert(io.open(path, "rb")) local s = f:read("*a"):gsub("\r", "") f:close() return s end
CLIENT, SERVER, EF_NODRAW = true, false, 32
local clock = 1000
function RealTime() return clock end CurTime = RealTime
function IsValid(v) return type(v) == "table" and v.valid ~= false end
function istable(v) return type(v) == "table" end
function LocalPlayer() return {} end
timer = {Simple = function() end}
local hooks = {}
hook = {Add = function(event, id, fn) hooks[event] = fn end, Remove = function() end}
util = {TableToJSON = function() return "{}" end}
local made, destroyed, alive = 0, 0, {}
local native = {RequestAsset = function() end, RebindSourceEntity = function(handle) return alive[handle] ~= nil end, RemoveSourceShadow = function() end, AssetInfo = function(id) return "text of " .. id end,
    CreateInstance = function() made = made + 1 alive[made] = true return made end,
    DestroyInstance = function(handle) check(alive[handle], "destroyed twice") alive[handle] = nil destroyed = destroyed + 1 end}
local everybody, marked = {}, {}
mmdhl = {native = native, assets = {}, L = function(text) return text end, RenderAvailable = function() return true end, MountPackage = function() return true end,
    GetGlobalSettings = function() return {iterations = 10} end, Decode = function(text) return text and {} end, InvalidateEntityList = function() end,
    GetAsset = function(ent) return ent.asset end, GetRig = function(ent) return ent.rig end, IsMMD = function(ent) return IsValid(ent) end,
    Entities = function() local out = {} for _, e in ipairs(everybody) do if IsValid(e) then out[#out + 1] = e end end return out end,
    MarkTeleport = function(ent) if mmdhl.GetInstance(ent) > 0 then marked[#marked + 1] = ent end end}
local source = read(arg[1])
local from = assert(source:find("function mmdhl.GetInstance(ent)", 1, true))
local to = assert(source:find("local entityFrame,", from, true))
assert(loadstring(source:sub(from, to - 1), "carrier.lua"))()
dofile(arg[2])
local function character(asset)
    asset = asset or "person"
    local e = {asset = asset, rig = {key = "rig of " .. asset, asset = asset, model = "models/a.mdl", materialGma = "a.gma"}, index = #everybody + 1, removed = {}}
    function e:GetClass() return "npc_citizen" end
    function e:EntIndex() return self.index end
    function e:GetNW2Int() return 0 end
    function e:GetNW2String() return "" end
    function e:GetNW2Bool() return self.server_hides or false end
    function e:GetNW2Float(_, default) return self.fresh or default end
    function e:GetNW2Entity() return self.former end
    function e:IsPlayer() return false end
    function e:IsRagdoll() return false end
    function e:GetModel() return self.rig.model end
    function e:LookupBone() return 0 end
    function e:InvalidateBoneCache() end
    function e:CallOnRemove(_, fn) self.removed[#self.removed + 1] = fn end
    function e:GetNoDraw() return self.nodraw or false end
    function e:IsEffectActive() return false end
    function e:IsDormant() return self.dormant or false end
    everybody[#everybody + 1] = e
    return e
end
local function frames(seconds) local till = clock + seconds repeat clock = clock + math.min(.1, seconds) mmdhl.UpdateClientInstances() until clock >= till - 1e-6 end
local function sent(e, on) e.dormant = not on hooks.NotifyShouldTransmit(e, on) end
local function counts() return made, destroyed end
local function same(m, d, why) check(made == m and destroyed == d, why .. ": " .. made .. " made and " .. destroyed .. " destroyed instead of " .. m .. " and " .. d) end

-- Someone walks beside him through ten corners: one world, posed in the first frame of each return, its hair carried along.
local her = character()
sent(her, true) check(#marked == 0, "carried along before it has a world")
frames(1) same(1, 0, "the first appearance")
for i = 1, 10 do
    sent(her, false) frames(i % 2 == 0 and 30 or .3)
    check(mmdhl.PresentationSuppressed(her) and her.MMDHLAwaySince, "drawn or posed while nobody sends it")
    her.MMDHLPoseFrame = 7
    sent(her, true) check(her.MMDHLPoseFrame == nil and #marked == i and marked[i] == her, "the hair is flung after it, or it is drawn once more where it was")
    frames(1) check(her.MMDHLAwaySince == nil, "still taken for absent")
end
same(1, 0, "ten corners")
-- Left behind somewhere: after a minute the world goes, once, and comes again with the character.
sent(her, false) frames(59) same(1, 0, "59 seconds") frames(2) same(1, 1, "a minute") frames(100) same(1, 1, "longer")
sent(her, true) check(#marked == 10, "a new world has nothing to go on from") frames(1) same(2, 1, "back after minutes")
-- The minute counts from this absence, not from the first one.
sent(her, false) frames(40) sent(her, true) frames(1) sent(her, false) frames(40) same(2, 1, "two absences of 40 seconds") sent(her, true) frames(1)
-- What the server hides goes at once, seen or not.
her.server_hides = true frames(.1) same(2, 2, "hidden by the server") her.server_hides = false frames(1) same(3, 2, "shown again")
sent(her, false) her.server_hides = true frames(.1) same(3, 3, "hidden while it is away") her.server_hides = false sent(her, true) frames(1) same(4, 3, "shown again")
-- Removed while he does not see it: the world goes with the character.
sent(her, false) frames(5) for _, fn in ipairs(her.removed) do fn(her) end her.valid = false frames(.1) same(4, 4, "removed out of sight")
-- A hide on this computer alone keeps its five seconds. They begin again after an absence: an add-on that hides what is far away hides whoever comes back.
local him = character() sent(him, true) frames(1) same(5, 4, "another one") him.nodraw = true frames(3) sent(him, false) frames(30) sent(him, true) frames(4) same(5, 4, "four seconds")
frames(2) same(5, 5, "six seconds") him.nodraw = false frames(1) him.valid = false for _, fn in ipairs(him.removed) do fn(him) end same(6, 6, "gone")

-- Six people in a room he leaves, one after the other out of his sight. For ten seconds all of them keep their worlds, then only the four he saw last.
local room = {} for i = 1, 6 do room[i] = character("person " .. i) sent(room[i], true) end frames(1) same(12, 6, "a room of six")
for i = 1, 6 do sent(room[i], false) frames(.5) end
frames(6) same(12, 6, "nine seconds") frames(5) same(12, 8, "fourteen seconds")
for i = 1, 6 do check((room[i].MMDHLClientInstance ~= nil) == (i > 2), "the wrong ones went: " .. i) end
frames(5) same(12, 8, "nineteen seconds")
-- Back in the room only the two are made again. While he looks at all six nobody has to go.
for i = 1, 6 do sent(room[i], true) end frames(30) same(14, 8, "back in the room")
-- They go out of his sight in the same moment: two have to give up their worlds, but not in the same frame.
for i = 1, 6 do sent(room[i], false) end
local most = 0 for _ = 1, 120 do local before = destroyed frames(.1) most = math.max(most, destroyed - before) end check(most == 1, most .. " worlds went in one frame") same(14, 10, "all at once")
for i = 1, 6 do sent(room[i], true) end frames(1) same(16, 10, "back again")
-- One of them dies while he does not see it. Its body takes the world over and is carried to where it lies.
sent(room[6], false) frames(2) local before = #marked
local body = character("person 6") body.former = room[6] sent(body, true) frames(.1)
check(body.MMDHLClientInstance and not room[6].MMDHLClientInstance and marked[#marked] == body and #marked == before + 1, "the body has no world, or a flung one") same(16, 10, "a death out of sight")
-- The map is cleaned while some of them are away.
sent(room[1], false) sent(room[2], false) frames(1) hooks.PostCleanupMap() check(next(alive) == nil, "something is left after the map was cleaned")
-- Copies other add-ons draw are not the server's to send: they keep their own rule.
for _, e in ipairs(everybody) do e.valid = false end
local copy = character("copy") copy.MMDHLCopyOf = him copy.index = -1 copy.MMDHLDrawnAt = clock frames(1) local m, d = counts()
check(copy.MMDHLClientInstance, "a copy has no world") frames(5) same(m, d + 1, "a copy nobody draws")
-- A new character whose carrier is still being read: tried again in every frame, with nothing standing in for it. After half
-- a second of that it is waited for like everything else, with a stand-in.
timer.Simple = function(_, fn) fn() end
local stood = 0
ClientsideModel = function() stood = stood + 1 return {SetNoDraw = function() end, SetParent = function() end, Remove = function() end, valid = false} end
local tries, state = 0, false
native.RequestRig = function() tries = tries + 1 return state end
local m, d = counts()
local new = character("late one") new.fresh = clock sent(new, true)
local function step(seconds) for _ = 1, math.floor(seconds / .02 + .5) do clock = clock + .02 mmdhl.UpdateClientInstances() end end
step(.02) check(tries == 0, "made in the frame in which it came") step(.08) check(tries >= 4 and not new.MMDHLClientInstance and not new.MMDHLAttachError, "not tried in every frame: " .. tries) check(stood == 0, "something stands in for it at once")
local quick = tries
step(2) check(tries < quick + 70, "tried in every frame for good: " .. tries) check(new.MMDHLAttachAfter > clock - .06, "it is given up") check(stood > 0, "nothing stands in for it after half a second")
state = true step(.1) check(new.MMDHLClientInstance and new.MMDHLSoonSince == nil, "it does not come") same(m + 1, d, "one world")
-- One that a spawn has just made (the server marks it) waits a frame for its world, whatever follows one on the screen does
-- not: the ragdoll that takes the place of another in the same tick, a corpse, a player.
local function world(e) clock = clock + .02 mmdhl.UpdateClientInstances() return e.MMDHLClientInstance ~= nil end
local function goes(e) for _, fn in ipairs(e.removed) do fn(e) end e.valid = false end
local function spawned(asset) local e = character(asset) e.fresh = clock return e end
local one = spawned("nobody yet") check(not world(one) and world(one), "the first one")
local second = spawned("nobody yet") check(not world(second) and world(second), "a second one")
goes(one) goes(second) local other = character("nobody yet") check(world(other), "what takes its place waits")
goes(other) clock = clock + .5 local body = character("nobody yet") function body:IsRagdoll() return true end check(world(body), "a corpse waits")
local late = spawned("nobody yet") clock = clock + 5 check(world(late), "one that comes into sight long after its spawn waits")
local player = character("a player's") function player:IsPlayer() return true end function player:Alive() return true end check(world(player), "a player waits")
native.RequestRig = nil
print("PASS absence")
