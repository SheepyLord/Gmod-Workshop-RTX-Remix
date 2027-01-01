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
-- Who is told that a character came, changed and went (ADR 0529), in the order it is told.
local told, whos = {}, {}
local listeners = {}
for _, event in ipairs({"MMDHLCharacterAppeared", "MMDHLCharacterChanged", "MMDHLCharacterGone"}) do listeners[event] = {test = function(ent, who, was)
    check(who.ent == ent and (event == "MMDHLCharacterGone" or who.instance and ent.MMDHLClientInstance == who.instance), event .. " without its world")
    told[#told + 1] = event:sub(15) .. " " .. ent.index whos[#whos + 1] = {event = event, who = who, was = was}
end} end
hook = {Add = function(event, id, fn) hooks[event] = fn end, Remove = function() end, GetTable = function() return listeners end}
function isstring(v) return type(v) == "string" end
NULL = {valid = false}
function ErrorNoHalt(text) error(text) end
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
-- Use the actual networked rig resolver for both known and missing rigs.
local bind = assert(source:find("local BODY_ID=", 1, true))
local afterBind = assert(source:find("local function networkedAsset", bind, true))
assert(loadstring(source:sub(bind, afterBind - 1), "binding.lua"))()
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
    function e:GetNW2String(name) return name == "MMDHLActiveKind" and self.stands_in or "" end
    function e:GetNW2Bool(name) if name == "MMDHLActiveTaken" then return self.taken or false end return self.server_hides or false end
    function e:GetNW2Float(_, default) return self.fresh or default end
    function e:GetNW2Entity() return self.former or NULL end
    function e:GetNWEntity() return NULL end
    function e:IsPlayer() return false end
    function e:IsNPC() return not self:IsPlayer() and not self:IsRagdoll() end
    function e:IsNextBot() return false end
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
-- What was told since the last time; every event also has to fit the worlds that were made and destroyed.
local function heard(want, why) local got = table.concat(told, ", ") check(got == want, why .. ': told "' .. got .. '" instead of "' .. want .. '"') local list = whos told, whos = {}, {} return list end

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
same(1, 0, "ten corners") heard("Appeared 1", "ten corners")
-- Left behind somewhere: after a minute the world goes, once, and comes again with the character.
sent(her, false) frames(59) same(1, 0, "59 seconds") frames(2) same(1, 1, "a minute") heard("Gone 1", "a minute") frames(100) same(1, 1, "longer")
sent(her, true) check(#marked == 10, "a new world has nothing to go on from") frames(1) same(2, 1, "back after minutes") heard("Appeared 1", "back after minutes")
-- The minute counts from this absence, not from the first one.
sent(her, false) frames(40) sent(her, true) frames(1) sent(her, false) frames(40) same(2, 1, "two absences of 40 seconds") sent(her, true) frames(1)
-- What the server hides goes at once, seen or not.
her.server_hides = true frames(.1) same(2, 2, "hidden by the server") her.server_hides = false frames(1) same(3, 2, "shown again")
sent(her, false) her.server_hides = true frames(.1) same(3, 3, "hidden while it is away") her.server_hides = false sent(her, true) frames(1) same(4, 3, "shown again") heard("Gone 1, Appeared 1, Gone 1, Appeared 1", "hidden and shown twice")
-- Removed while he does not see it: the world goes with the character.
sent(her, false) frames(5) hooks.EntityRemoved(her, false) for _, fn in ipairs(her.removed) do fn(her) end her.valid = false frames(.1) same(4, 4, "removed out of sight") heard("Gone 1", "removed out of sight")
-- A hide on this computer alone keeps its five seconds. They begin again after an absence: an add-on that hides what is far away hides whoever comes back.
local him = character() sent(him, true) frames(1) same(5, 4, "another one") him.nodraw = true frames(3) sent(him, false) frames(30) sent(him, true) frames(4) same(5, 4, "four seconds")
frames(2) same(5, 5, "six seconds") him.nodraw = false frames(1) him.valid = false hooks.EntityRemoved(him, false) for _, fn in ipairs(him.removed) do fn(him) end same(6, 6, "gone") frames(.1) heard("Appeared 2, Gone 2, Appeared 2, Gone 2", "another one")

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
sent(room[6], false) frames(2) local before = #marked told, whos = {}, {}
local body = character("person 6") function body:IsRagdoll() return true end body.former = room[6] sent(body, true) frames(.1)
check(body.MMDHLClientInstance and not room[6].MMDHLClientInstance and marked[#marked] == body and #marked == before + 1, "the body has no world, or a flung one") same(16, 10, "a death out of sight")
local handed = heard("Appeared 9, Gone 8", "a death")
local world = handed[1].who.instance check(handed[1].who.from == room[6] and world == body.MMDHLClientInstance and handed[2].who.instance == world, "it is not told whose world the body took over")
-- She takes another character: one world after the other, one event with what was.
body.rig = {key = "another rig", asset = "person 7", model = "models/a.mdl", materialGma = "a.gma"} body.asset = "person 7" frames(.1) same(17, 11, "another character")
local change = heard("Changed 9", "another character")[1]
check(change.who.instance == body.MMDHLClientInstance and change.was.instance == world and change.who.asset == "person 7" and change.was.asset == "person 6", "a change does not say what was")
for _ = 1, 5 do frames(1) end heard("", "nothing happens")
-- One that has a world of its own already is given another's: one change that says whose it is now.
room[5].asset, room[5].rig = body.asset, body.rig frames(.1) heard("Changed 7", "the same character") local mine = room[5].MMDHLClientInstance
body.stands_in = "npc" check(not mmdhl.TransferPresentation(room[5], body), "taken by a body from somebody who is seen and whom nobody stands in for") room[5].taken = true
check(mmdhl.TransferPresentation(room[5], body), "not handed over") room[5].valid = false body.stands_in = nil frames(.1) change = heard("Changed 9, Gone 7", "a second hand-over")[1]
check(change.who.from == room[5] and change.who.instance == mine and change.was.instance ~= mine, "it is not told whose world came second") same(18, 13, "a second hand-over")
-- A full update takes everybody away and brings them back as they were.
body.GetCreationID=function() return 99 end
body.GetNW2Int=function(_,name) return name=="MMDHLGeneration" and 1 or 0 end
frames(.1) heard("Changed 9", "first binding generation")
local held=body.MMDHLClientInstance
mmdhl.DropCharacter(body, true) hooks.EntityRemoved(body, true)
heard("", "a full update") frames(.1) heard("", "still there after a full update")
check(held==body.MMDHLClientInstance, "one world through a full update")
-- The map is cleaned while some of them are away.
sent(room[1], false) sent(room[2], false) frames(1) hooks.PostCleanupMap() check(next(alive) == nil, "something is left after the map was cleaned")
heard("", "a cleaned map") mmdhl.SettleCharacters() check(#told == 5 and not mmdhl.AnyCharacter(), "after the map was cleaned " .. #told .. " were told of") for _, t in ipairs(told) do check(t:find("^Gone"), t) end told, whos = {}, {}
-- Copies other add-ons draw are not the server's to send: they keep their own rule.
for _, e in ipairs(everybody) do e.valid = false end
local copy = character("copy") copy.MMDHLCopyOf = him copy.index = -1 copy.MMDHLDrawnAt = clock frames(1) local m, d = counts()
check(copy.MMDHLClientInstance, "a copy has no world") frames(5) same(m, d + 1, "a copy nobody draws")
local copied = heard("Appeared -1, Gone -1", "a copy") check(copied[1].who.kind == "copy" and copied[1].who.of == nil and mmdhl.CharacterKind(copy) == "copy", "a copy is a " .. copied[1].who.kind)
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
local player = character("a player's") function player:IsPlayer() return true end function player:Alive() return true end function player:Health() return 100 end check(world(player), "a player waits")
native.RequestRig = nil
-- A player dies. Their health is gone in the frame the corpse comes, though for a tenth of a second they still count as alive:
-- the corpse takes their world over, and the player gets no other until the next life.
frames(.1) told, whos = {}, {} local function player_of(asset) local e = character(asset) e.life, e.health = true, 100 function e:IsPlayer() return true end function e:Alive() return self.life end function e:Health() return self.health end return e end
local dying = player_of("a player's") frames(.1) local mine, m, d = dying.MMDHLClientInstance, counts()
local last = character("a player's") function last:IsRagdoll() return true end last.MMDHLCorpse, last.MMDHLFormerActor = true, dying dying.health = 0 frames(.1)
check(last.MMDHLClientInstance == mine and not dying.MMDHLClientInstance, "a dead player is drawn beside the corpse") dying.life = false frames(1) same(m, d, "a player's death")
local death = heard(("Appeared %d, Appeared %d, Gone %d"):format(dying.index, last.index, dying.index), "a player's death")
check(death[2].who.kind == "corpse" and death[2].who.of == dying and death[2].who.from == dying and select(3, mmdhl.CharacterKind(dying)) == true, "it is not told whose corpse that is, or the dead player is not hidden")
dying.life, dying.health = true, 100 frames(.1) check(dying.MMDHLClientInstance and dying.MMDHLClientInstance ~= mine and last.MMDHLClientInstance == mine, "the next life has no world of its own, or took the corpse's") heard("Appeared " .. dying.index, "the next life")
-- An old corpse that comes into sight in a later life leaves the player's world alone.
local old = character("a player's") function old:IsRagdoll() return true end old.MMDHLCorpse, old.MMDHLFormerActor = true, dying local now = dying.MMDHLClientInstance frames(.1) check(dying.MMDHLClientInstance == now and old.MMDHLClientInstance ~= now, "an old corpse took a living player's world")
-- A player with a corpse on a client that cannot hand over (another carrier): that they are dead is told in the next frame.
frames(.1) told, whos = {}, {} local other = player_of("another's") frames(.1) local strange = character("another's") strange.rig = {key = "rig of nobody", asset = "another's", model = "models/a.mdl", materialGma = "a.gma"} function strange:IsRagdoll() return true end strange.MMDHLCorpse, strange.MMDHLFormerActor = true, other other.health = 0 frames(.2)
death = heard(("Appeared %d, Appeared %d, Changed %d"):format(other.index, strange.index, other.index), "a corpse with another carrier") check(death[3].who.hidden and death[3].was.hidden == false, "a dead player who could not hand over is still shown")
-- An NPC dies whom no body ever stood in for. The game says so while it is still shown: its corpse has its world from that moment
-- on, whether the game made it on this computer or on the server. Nothing is made, nothing destroyed, and nothing waits.
for _, where in ipairs({"here", "on the server"}) do
    local lives = character("a passer-by") frames(.1) local mine, m, d = lives.MMDHLClientInstance, counts()
    local lies = character("a passer-by") function lies:IsRagdoll() return true end
    if where == "here" then lies.MMDHLCorpse, lies.MMDHLFormerActor = true, lives check(mmdhl.TransferPresentation(lives, lies), "the game's word is not enough") else lies.former = lives end
    clock = clock + .01 mmdhl.UpdateClientInstances() check(lies.MMDHLClientInstance == mine and not lives.MMDHLClientInstance, "a corpse " .. where .. " has not its dead one's world")
    for _, fn in ipairs(lives.removed) do fn(lives) end lives.valid = false frames(2) check(lies.MMDHLClientInstance == mine, "nor keeps it") same(m, d, "a plain death " .. where)
end
-- A world handed on twice in one frame (the active ragdoll gives an NPC back that dies at once: body to NPC to corpse): it comes from the body,
-- the one who is known to have had it, and the body goes after it. Back and forth in a frame is nothing.
frames(.1) told, whos = {}, {} local stood, between, left = character("a body's"), character("a body's"), character("a body's") stood.IsRagdoll, left.IsRagdoll = body.IsRagdoll, body.IsRagdoll between.nodraw, left.nodraw = true, true frames(.1) heard("Appeared " .. stood.index, "a body")
local worn = stood.MMDHLClientInstance between.nodraw, left.nodraw = false, false
check(mmdhl.TransferPresentation(stood, between) and mmdhl.TransferPresentation(between, left), "not handed on twice") stood.nodraw, between.nodraw = true, true frames(.02)
local twice = heard(("Appeared %d, Gone %d"):format(left.index, stood.index), "handed on twice in a frame")[1] check(twice.who.from == stood and twice.who.instance == worn, "it does not come from the one who was known to have it")
between.nodraw = false check(mmdhl.TransferPresentation(left, between) and mmdhl.TransferPresentation(between, left), "not handed back and forth") between.nodraw = true frames(.02) heard("", "back and forth in a frame") check(mmdhl.Characters()[left].from == stood, "it comes from itself")
between.nodraw = false check(mmdhl.TransferPresentation(left, between) and mmdhl.TransferPresentation(between, left), "not handed back and forth again") between.nodraw = true function left:GetNW2Bool(name) return name == "MMDVMDNPCDancing" end
frames(.02) check(heard("Changed " .. left.index, "back and forth, and something else with it")[1].who.from == stood, "it comes from itself")
-- A new world of its own (another generation, the map cleaned) comes from nobody.
function left:GetNW2Int() return 5 end frames(.1) twice = heard("Changed " .. left.index, "a new world")[1] check(twice.who.instance ~= worn and twice.was.instance == worn and twice.who.from == nil and twice.was.from == stood, "a new world comes from somebody")
-- The model that dances for a player: whom it dances for is an old networked value, which can come after everything else and which
-- nothing tells of. It is looked at again until it is there, for some seconds, and then no more.
frames(.1) told, whos = {}, {}
local proxy, dances, asked = character("a dance"), true, 0 function proxy:GetClass() return "prop_dynamic" end function proxy:IsNPC() return false end
function proxy:GetNW2Bool(name) return dances and name == "MMDVMDNPCDancing" end function proxy:GetNWEntity() asked = asked + 1 return self.owner or NULL end
frames(.1) check(heard("Appeared " .. proxy.index, "a dancer without an owner")[1].who.kind == "prop", "nobody's dancer is somebody's")
for _ = 1, 50 do frames(.02) end heard("", "nobody's dancer") proxy.owner = other frames(.02)
local owned = heard("Changed " .. proxy.index, "its owner has come")[1] check(owned.who.kind == "dancer" and owned.who.of == other and owned.was.kind == "prop", "it does not dance for them")
asked = 0 for _ = 1, 100 do frames(.02) end check(asked == 0, "a dancer whose owner is known is asked for them again")
local nobodys = character("a dance") nobodys.GetClass, nobodys.IsNPC, nobodys.GetNW2Bool, nobodys.GetNWEntity = proxy.GetClass, proxy.IsNPC, proxy.GetNW2Bool, proxy.GetNWEntity
frames(.1) for _ = 1, 900 do frames(.02) end asked = 0 for _ = 1, 100 do frames(.02) end check(asked == 0, "one that dances for nobody is asked for ever") heard("Appeared " .. nobodys.index, "one that dances for nobody")
-- On somebody else's server, a character whose files are not on this computer yet (ADR 0584): it is asked for with who stands there, a few times
-- a second; the engine's red ERROR sign is not drawn and nobody stands in for it; when the files are here it is as if they had always been.
do
    local asked, hosts, standIns = {}, false, 0
    math.Clamp = function(v, a, b) return math.max(a, math.min(b, v)) end
    mmdhl.HostsServer = function() return hosts end
    mmdhl.RequestSharedRig = function(key, _, ent) asked[#asked + 1] = {key, ent} end
    ClientsideModel = function() standIns = standIns + 1 return {valid = true, SetMaterial = function() end, SetColor = function() end, SetRenderMode = function() end, SetPos = function() end, SetAngles = function() end, Remove = function() end} end
    Color, RENDERMODE_TRANSCOLOR = function() end, 1
    local later = timer.Simple timer.Simple = function(_, fn) fn() end
    local function stranger(name)
        local e = character(name) local rig = e.rig e.rig = nil
        function e:GetNW2String(what) return what == "MMDHLRig" and "rig of " .. name or "" end function e:GetPos() return {} end function e:GetAngles() return {} end
        return e, rig
    end
    local m, d = counts()
    local e, rig = stranger("stranger") frames(1)
    check(e.RenderOverride and e.MMDHLComing, "the engine's ERROR sign stands there") check(standIns == 0, "a stand-in as well") same(m, d, "without its files")
    check(asked[1][1] == "rig of stranger" and asked[1][2] == e, "who stands there is not told") check(#asked >= 2 and #asked <= 6, "asked for " .. #asked .. " times in a second")
    -- Its name, from what the server has told of it, and how it goes.
    local state, much = "waiting", nil mmdhl.ShareOf = function(key) check(key == "rig of stranger", "whose files") return state, much end
    e.GetModel = function() return "models/a.mdl" end mmdhl.actorRegistrations = {["models/a.mdl"] = {rig = {name = "Somebody"}}}
    mmdhl.InCache = function() return false end
    local name, said, part = mmdhl.ComingLabel(e) check(name == "Somebody" and said == "share.label.waiting" and part == nil, "waiting")
    local here = false mmdhl.InCache = function() return here end here = true name, said = mmdhl.ComingLabel(e) check(said == "instances.loading_label", "its files are here") here = false
    state, much = "fetching", .4 name, said, part = mmdhl.ComingLabel(e) check(said == nil and part == .4, "how much of it is here")
    state, much = "refused", "no room" name, said, part = mmdhl.ComingLabel(e) check(said == "share.label.refused" and part == nil, "refused")
    e.rig = rig frames(1) check(e.RenderOverride == nil and e.MMDHLComing == nil and e.MMDHLClientInstance, "its files are here and it is not drawn") same(m + 1, d, "with its files")
    -- What another add-on draws it with stays that add-on's.
    local own = function() end local f, itsRig = stranger("other") f.RenderOverride = own frames(1) check(f.RenderOverride == own, "taken from another add-on") f.rig = itsRig frames(1) check(f.RenderOverride == own, "and lost")
    -- Its files are here and the natives still load the model: neither the ERROR sign nor the stand-in for that second either.
    local info = native.AssetInfo native.AssetInfo = function() return nil end local l = character("loading") frames(1) check(l.RenderOverride and l.MMDHLComing and standIns == 0, "a stand-in while it loads") native.AssetInfo = info frames(.2) check(l.RenderOverride == nil and l.MMDHLClientInstance, "loaded") l.valid = false
    -- A player who wears a character this computer has not got takes an ordinary player model before the files are here: no list names him any
    -- more, and he is to be seen again.
    local w = stranger("worn by a friend") w.IsPlayer = function() return true end w.Alive = function() return true end frames(1) check(w.RenderOverride and w.MMDHLComing, "worn, and not here")
    local all = mmdhl.IsMMD mmdhl.IsMMD = function(ent) return ent ~= w and all(ent) end local list = mmdhl.Entities mmdhl.Entities = function() local out = {} for _, x in ipairs(list()) do if x ~= w then out[#out + 1] = x end end return out end
    frames(.2) check(w.RenderOverride == nil and w.MMDHLComing == nil, "invisible for good as an ordinary player") mmdhl.IsMMD, mmdhl.Entities = all, list w.valid = false
    -- Hidden, or gone from sight: nothing is asked for.
    local g = stranger("hidden") g.nodraw = true local n = #asked frames(1) check(#asked == n and not g.MMDHLComing, "asked for one that nobody sees") g.valid = false
    -- In a game this player hosts nothing has changed: it waits for its own files with a stand-in.
    hosts = true local h = stranger("host's own") frames(1) check(h.RenderOverride == nil and not h.MMDHLComing and standIns == 1, "the host's own game") h.valid = false
    timer.Simple = later
end
print("PASS absence")
