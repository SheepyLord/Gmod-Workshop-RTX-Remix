-- Who shows a character while its NPC and the body that stands in for it change places (the Model Hotloader's client,
-- mmdhl/instances.lua, with the rules of who is shown out of mmdhl/carrier.lua): both as shipped, on a made-up game that knows
-- what a client is sent, what it keeps when an entity goes out of its sight, and when an entity is gone.
-- usage: luajit hotloader_handover_harness.lua <scenario> <the add-on's lua/mmdhl folder> [deaf|hears|mixed] [seed]
-- deaf: of an entity that is not sent this client hears nothing more, its networked values included; hears: those still come.
local scenario, folder, hearing = arg[1], arg[2], arg[3] or "deaf"
local function check(ok, why) if not ok then error("FAIL " .. why, 2) end end
local now, hooks, later = 100, {}, {}
CLIENT, SERVER, EF_NODRAW = true, false, 32
MOVETYPE_NONE, RENDERGROUP_TRANSLUCENT, RENDERMODE_TRANSCOLOR = 0, 0, 0
function IsValid(v) return type(v) == "table" and v.valid ~= false end
function istable(v) return type(v) == "table" end
function isnumber(v) return type(v) == "number" end
function isfunction(v) return type(v) == "function" end
function ErrorNoHalt(text) error(text) end
local cvars = {}
function CreateClientConVar(name, default) cvars[name] = default return {GetBool = function() return cvars[name] ~= "0" end} end
function LocalPlayer() return {} end
function RealTime() return now end
function CurTime() return now end
function Color() return {} end
function ClientsideModel() return nil end
timer = {Simple = function(delay, f) later[#later + 1] = {now + delay, f} end}
hook = {Add = function(event, _, f) hooks[event] = hooks[event] or {} table.insert(hooks[event], f) end, Remove = function() end}
util = {TableToJSON = function() return "{}" end}
local printed = {}
local say = print
function print(...) printed[#printed + 1] = table.concat({...}, " ") end

-- The natives: worlds, and which entity each is bound to.
local worlds, made = {}, 0
local native = {
    RequestAsset = function() end, RemoveSourceShadow = function() end,
    AssetInfo = function() return "{}" end,
    CreateInstance = function() made = made + 1 worlds[made] = true return made end,
    DestroyInstance = function(handle) check(worlds[handle], "a world destroyed twice") worlds[handle] = nil end,
    RebindSourceEntity = function(handle) check(worlds[handle], "a world that is gone was handed on") return true end,
}
local entities = {}
mmdhl = {native = native, assets = {}, L = function(text) return text end, RenderAvailable = function() return true end, MountPackage = function() return true end,
    GetGlobalSettings = function() return {} end, Decode = function(text) return text and {} end,
    GetAsset = function(ent) return ent.asset end, GetRig = function(ent) return ent.seen.rig end, IsMMD = function(ent) return IsValid(ent) and ent.asset ~= nil end,
    NoteCharacter = function() end, SettleCharacters = function() end, MarkTeleport = function() end, InvalidateEntityList = function() end,
    Entities = function() local list = {} for _, e in ipairs(entities) do if e.valid then list[#list + 1] = e end end return list end}
-- The rules of who is shown and whose world is let go, as they stand in carrier.lua.
local file = assert(io.open(folder .. "/carrier.lua", "rb")) local text = file:read("*a"):gsub("\r\n", "\n") file:close()
local from = assert(text:find("function mmdhl.PresentationSuppressed(ent)", 1, true), "the rules have moved")
local to = assert(text:find("-- Who is here (ADR 0529)", from, true), "the rules have moved")
assert(loadstring(text:sub(from, to - 1), "=carrier.lua"))()
function mmdhl.PlayerLives() return true end
net = {Receive = function() end, Start = function() end, WriteUInt = function() end, SendToServer = function() end}
local said = {}
function MsgN(text) said[#said + 1] = text end
dofile(folder .. "/seen.lua")
dofile(folder .. "/instances.lua")

-- An entity: what the server has of it (server.*), and what this client was last sent (seen.*).
local count = 0
local function entity(asset, rig, kind)
    count = count + 1
    local e = {asset = asset, index = count, valid = true, kind = kind, removes = {}, dormant = true,
        server = {rig = rig, nodraw = false, inview = true, nw = {MMDHLGeneration = count}, exists = true}, seen = {rig = rig, nodraw = false, nw = {}}}
    function e:EntIndex() return self.index end
    function e:GetClass() return self.kind == "npc" and "npc_combine_s" or "prop_ragdoll" end
    function e:IsPlayer() return false end
    function e:IsNPC() return self.kind == "npc" end
    function e:IsRagdoll() return self.kind ~= "npc" end
    function e:Health() return 0 end -- (What the game tells a client of an NPC's health is not to be relied on.)
    -- (culled: another add-on hides it on this client; far: from his eyes, inches.)
    function e:GetNoDraw() return self.seen.nodraw or self.culled == true end
    function e:IsEffectActive() return self:GetNoDraw() end
    function e:SetNoDraw(on) self.culled = on == true end
    function e:IsDormant() return self.dormant end
    function e:GetNW2Bool(k, d) local v = self.seen.nw[k] if v == nil then return d end return v end
    function e:GetNW2Int(k, d) return self.seen.nw[k] or d end
    function e:GetNW2Float(k, d) return self.seen.nw[k] or d end
    function e:GetNW2String(k, d) return self.seen.nw[k] or d end
    function e:GetNW2Entity(k) return self.seen.nw[k] end
    function e:GetModel() return self.seen.rig.model end
    function e:SetModel() end
    function e:LookupBone() return 0 end
    function e:InvalidateBoneCache() end
    function e:CallOnRemove(id, f) self.removes[id] = f end
    entities[#entities + 1] = e
    return e
end
-- What the server does with either of them, as active.lua does it.
local function noDraw(e, on) e.server.nodraw = on e.server.nw.MMDHLNoDraw = on end
local function take(npc, rig)
    local body = entity(npc.asset, rig or npc.server.rig, "body")
    body.server.inview = npc.server.inview
    body.server.nw.MMDHLFormerActor = npc body.server.nw.MMDHLFormerGeneration = npc.server.nw.MMDHLGeneration
    npc.server.nw.MMDHLActiveTaken = true npc.body = body body.server.nw.MMDHLActiveKind = "npc"
    return body
end
local function giveBack(npc)
    local body = npc.body
    noDraw(npc, false) npc.server.nw.MMDHLActiveTaken = false
    body.server.nw.MMDHLFormerActor = nil body.server.nw.MMDHLActiveKind = "" noDraw(body, true)
    npc.server.nw.MMDHLFormerActor = body npc.server.nw.MMDHLFormerGeneration = body.server.nw.MMDHLGeneration
end
local culling
-- A frame of the client: what it is sent, then what it makes of it. Something that is not sent any more keeps what it was last
-- told of it; what the server removed is gone, in sight or not.
local function frame(seconds)
    now = now + (seconds or 1 / 60)
    for _, e in ipairs(entities) do
        if e.valid and not e.server.exists then
            for _, f in ipairs(hooks.EntityRemoved or {}) do f(e, false) end
            for _, f in pairs(e.removes) do f(e) end e.valid = false
        elseif e.valid then
            local sent = e.server.inview and not e.server.nodraw
            if sent == e.dormant then
                e.dormant = not sent
                for _, f in ipairs(hooks.NotifyShouldTransmit or {}) do f(e, sent) end
            end
            if sent then e.seen.nodraw, e.seen.rig = false, e.server.rig end
            if e.hears == nil then if hearing == "mixed" then e.hears = math.random() < .5 else e.hears = hearing == "hears" end end
            if sent or e.hears then e.seen.nw = {} for k, v in pairs(e.server.nw) do e.seen.nw[k] = v end end
        end
    end
    -- Another add-on's Think comes before the picture is prepared.
    if culling then culling() end
    mmdhl.UpdateClientInstances()
    for i = #later, 1, -1 do if now >= later[i][1] then table.remove(later, i)[2]() end end
end
local function drawn(e) return IsValid(e) and e.MMDHLClientInstance ~= nil and worlds[e.MMDHLClientInstance] and not mmdhl.PresentationSuppressed(e) or false end
local function alive() local n = 0 for _ in pairs(worlds) do n = n + 1 end return n end
local rig = {key = "rig", asset = "a", model = "models/a.mdl", materialGma = "a.gma", scale = 1, bones = {{name = "a", parent = -1, position = {0, 0, 1}, rotation = {0, 0, 0, 1}}, {name = "b", parent = 0, position = {0, 1, 2}, rotation = {0, 0, 0, 1}}}}
local function other(change) local r = {} for k, v in pairs(rig) do r[k] = v end for k, v in pairs(change) do r[k] = v end return r end
local scenarios = {}
local function soldier() local npc = entity("a", rig, "npc") frame() frame() frame() check(drawn(npc) and made == 1, "a soldier") return npc end

-- In sight all the while: one world, and somebody shows it in every frame.
function scenarios.in_sight()
    local npc = soldier()
    for round = 1, 3 do
        local body = take(npc) frame() check(drawn(body), "its body, at once") noDraw(npc, true) for _ = 1, 20 do frame() check(drawn(body) and not drawn(npc), "its body") end
        giveBack(npc) for _ = 1, 25 do frame() check(drawn(npc) and not drawn(body), "itself again, at once") end
        body.server.exists = false for _ = 1, 5 do frame() check(drawn(npc), "and it stays") end
    end
    check(made == 1 and alive() == 1, "one world all the while: " .. made)
end
-- Itself again round the corner: its body was removed before this player saw the NPC. It came into sight alive, armed and not
-- drawn, for good (the user's report of 2026-12-24).
function scenarios.out_of_sight()
    local npc = soldier()
    local body = take(npc) frame() noDraw(npc, true) for _ = 1, 10 do frame() end check(drawn(body), "its body")
    npc.server.inview, body.server.inview = false, false for _ = 1, 60 do frame() end
    giveBack(npc) for _ = 1, 30 do frame() end body.server.exists = false for _ = 1, 30 do frame() end
    npc.server.inview = true
    frame() frame() check(drawn(npc), "seen as soon as it is in sight") for _ = 1, 60 do frame() check(drawn(npc), "and it stays") end
    check(alive() == 1, "one world")
end
-- Its body lay out of sight so long that its world was let go; and it is itself again where the player looks.
function scenarios.world_let_go()
    local npc = soldier()
    local body = take(npc) frame() noDraw(npc, true) for _ = 1, 10 do frame() end
    npc.server.inview, body.server.inview = false, false for _ = 1, 70 do frame(1) end check(alive() == 0, "its world is let go")
    npc.server.inview, body.server.inview = true, true giveBack(npc)
    frame() frame() check(drawn(npc), "seen all the same") for _ = 1, 30 do frame() end body.server.exists = false for _ = 1, 30 do frame() check(drawn(npc), "and it stays") end
end
-- A body with another physics model of the same character (other joints, other hulls, the same bones) shows the same world: its
-- hair and clothing are not made anew, and nobody blinks. One with other bones has a world of its own.
function scenarios.other_physics()
    local npc = soldier()
    local better = other({key = "better", model = "models/b.mdl", bones = {{name = "a", parent = -1, position = {0, 0, 1}, rotation = {0, 0, 0, 1}, physics = 3}, {name = "b", parent = 0, position = {0, 1, 2}, rotation = {0, 0, 0, 1}}}})
    local body = take(npc, better) frame() check(drawn(body) and made == 1, "the same world goes along: " .. made) noDraw(npc, true)
    for _ = 1, 20 do frame() check(drawn(body) and made == 1, "and stays") end
    giveBack(npc) for _ = 1, 25 do frame() check(drawn(npc) and made == 1, "and comes back") end body.server.exists = false frame() check(drawn(npc) and alive() == 1, "for good")
    local taller = other({key = "taller", model = "models/c.mdl", bones = {{name = "a", parent = -1, position = {0, 0, 1.2}, rotation = {0, 0, 0, 1}}, {name = "b", parent = 0, position = {0, 1, 2}, rotation = {0, 0, 0, 1}}}})
    local second = take(npc, taller) frame() frame() check(drawn(second) and made == 2, "other bones: a world of its own")
end
-- Two add-ons beside ours, as they are: one puts whatever is no NPC and has many materials on a list, the other hides who is on it and far off,
-- each frame anew. Whoever is ours is drawn all the same, in every picture; the game's own ragdoll is theirs to hide; and with our setting at 0 so is ours.
function scenarios.hidden_far_off()
    local listed = {}
    DRC = {AggressiveCulls = {}, asked = 0}
    function DRC:SetAggressiveCull(ent, b) check(self == DRC and not b, "asked as it is meant") DRC.asked = DRC.asked + 1
        for i = #DRC.AggressiveCulls, 1, -1 do if DRC.AggressiveCulls[i] == ent then table.remove(DRC.AggressiveCulls, i) break end end ent:SetNoDraw(false) end
    culling = function()
        for _, e in ipairs(entities) do if e.valid and e.kind ~= "npc" and not e.dormant and not listed[e] then listed[e] = true table.insert(DRC.AggressiveCulls, e) end end
        for i = #DRC.AggressiveCulls, 1, -1 do local v = DRC.AggressiveCulls[i] if IsValid(v) then v:SetNoDraw((v.far or 0) > 447) else table.remove(DRC.AggressiveCulls, i) end end
    end
    local other = entity(nil, rig, "ragdoll") other.far = 520
    local npc = entity("a", rig, "npc") npc.far = 520 frame() frame() frame() check(drawn(npc) and other:GetNoDraw(), "an NPC far off is drawn, the game's own ragdoll is hidden") local before = made
    local body = take(npc) body.far = 520 for n = 1, 30 do frame() if n == 6 then noDraw(npc, true) end check(drawn(body) or drawn(npc), "nobody is drawn in picture " .. n) end check(drawn(body) and made == before, "its body is drawn, the same world")
    check(DRC.asked == 1, "asked once: " .. DRC.asked) body.server.nw.MMDHLActiveKind = "corpse" npc.server.exists = false for _ = 1, 400 do frame() end check(drawn(body) and other:GetNoDraw(), "and as it lies dead there; the other one is theirs") check(DRC.asked == 1, "and never again: " .. DRC.asked)
    listed[body] = nil for _ = 1, 3 do frame() check(drawn(body), "put on the list once more: off again before the picture") end check(DRC.asked == 2, "once more: " .. DRC.asked)
    body.server.exists = false for _ = 1, 5 do frame() end check(alive() == 0, "nothing is left")
    cvars.mmdhl_keep_drawn = "0" npc = entity("a", rig, "npc") npc.far = 520 frame() frame() frame() body = take(npc) body.far = 520 for n = 1, 30 do frame() if n == 6 then noDraw(npc, true) end end check(not drawn(body) and not drawn(npc), "with the setting at 0 it is hidden like everything else")
    DRC, culling = nil, nil
end
-- The body comes before its own pose does (as its model is spawned): whoever it comes from is drawn until the pose is there. Not for ever.
function scenarios.its_own_pose()
    for _, kind in ipairs({"npc", "corpse"}) do
        local npc = entity("a", rig, "npc") frame() frame() frame() local before = made
        local body = take(npc) body.server.nw.MMDHLUnposed = true body.server.nw.MMDHLActiveKind = kind
        for n = 1, 3 do frame() check(drawn(npc) and not drawn(body), kind .. ": the body is drawn as it was spawned, in picture " .. n) end
        body.server.nw.MMDHLUnposed = false frame() check(drawn(body) and not drawn(npc) and made == before, kind .. ": then it is the body's, the same world")
        body.server.exists = false npc.server.exists = false for _ = 1, 5 do frame() end check(alive() == 0, "nothing is left")
        npc = entity("a", rig, "npc") frame() frame() frame() body = take(npc) body.server.nw.MMDHLUnposed = true body.server.nw.MMDHLActiveKind = kind
        for _ = 1, 15 do frame() end check(drawn(body), kind .. ": nobody waits for ever")
        -- Killed at once: the game hides the dead one in the tick in which its body is made. Somebody is drawn in every picture.
        local dead = entity("a", rig, "npc") frame() frame() frame() local was = made local left = take(dead) left.server.nw.MMDHLUnposed = true left.server.nw.MMDHLActiveKind = kind dead.server.nodraw = true
        for n = 1, 12 do if n == 7 then dead.server.exists = false end frame() check(drawn(left) and made == was, kind .. ": the dead one is hidden, its body is drawn in picture " .. n) end left.server.exists = false body.server.exists = false npc.server.exists = false for _ = 1, 5 do frame() end
    end
end
-- What tells of the two comes some frames apart, the body's end first: its world waits for the NPC (up to 0.9 s), and no other is made.
-- Not for ever: an NPC that never comes back leaves none behind.
function scenarios.some_frames_apart()
    for _, early in ipairs({0, 1, 3, 10}) do
        local npc = entity("a", rig, "npc") frame() frame() frame() local before = made local body = take(npc) frame() noDraw(npc, true) for _ = 1, 20 do frame() end check(drawn(body), "its body")
        body.server.nw.MMDHLNoDraw, body.server.nodraw, body.server.nw.MMDHLFormerActor, body.server.nw.MMDHLActiveKind = true, true, nil, "" for _ = 1, early do frame() end
        noDraw(npc, false) npc.server.nw.MMDHLActiveTaken = false npc.server.nw.MMDHLFormerActor = body npc.server.nw.MMDHLFormerGeneration = body.server.nw.MMDHLGeneration
        for _ = 1, 5 do frame() end check(drawn(npc), "itself again") if hearing ~= "deaf" then check(made == before, early .. " frames apart: " .. made - before .. " new worlds") end
        body.server.exists = false npc.server.exists = false for _ = 1, 5 do frame() end check(alive() == 0, "nothing is left")
    end
    local npc = entity("a", rig, "npc") frame() frame() frame() local body = take(npc) frame() noDraw(npc, true) for _ = 1, 20 do frame() end noDraw(body, true) for _ = 1, 80 do frame() end check(hearing == "deaf" or alive() == 0, "a body that stays hidden lets its world go")
end
-- Killed, a character leaves its world to its corpse. While the game still has the dead NPC, and after somebody removed the
-- corpse, nobody stands up out of it: the server draws nothing of a dead one.
function scenarios.killed()
    local npc = soldier()
    local corpse = entity("a", rig, "corpse") corpse.server.nw.MMDHLFormerActor = npc corpse.server.nw.MMDHLFormerGeneration = npc.server.nw.MMDHLGeneration
    frame() check(drawn(corpse) and made == 1, "its corpse shows it at once") noDraw(npc, true) frame() check(drawn(corpse) and made == 1, "its corpse shows it") npc.server.exists = false
    for _ = 1, 10 do frame() check(drawn(corpse) and made == 1, "alone") end
    corpse.server.exists = false for _ = 1, 10 do frame() end check(alive() == 0 and made == 1, "and is gone")
end
-- Somebody dies whom no body ever stood in for (the active ragdoll switched off, as it is for most): the game says whose corpse
-- that is while the dead one is still shown. The corpse has that one's world at once, hair and clothing go on, and no other is made.
function scenarios.plain_death()
    -- The game's own ragdoll on this computer (actors.lua, CreateClientsideRagdoll).
    local npc = soldier()
    local corpse = entity("a", rig, "corpse") corpse.dormant, corpse.server.nw = false, {} function corpse:EntIndex() return -1 end
    corpse.MMDHLCorpse, corpse.MMDHLFormerActor, corpse.MMDHLFormerGeneration = true, npc, npc.seen.nw.MMDHLGeneration
    check(mmdhl.TransferPresentation(npc, corpse) and drawn(corpse), "its corpse has its world") frame() check(drawn(corpse) and not drawn(npc) and made == 1, "one world") npc.server.exists = false
    for _ = 1, 30 do frame() check(drawn(corpse) and made == 1, "and no other: " .. made) end
    -- A ragdoll of the server's (corpses kept): the dead one goes some frames later, or is never heard of again.
    for wait = 0, 3 do
        local before = made local other = entity("a", rig, "npc") frame() frame() check(drawn(other) and made == before + 1, "another soldier")
        local lies = entity("a", rig, "corpse") lies.server.nw.MMDHLFormerActor = other lies.server.nw.MMDHLFormerGeneration = other.server.nw.MMDHLGeneration
        for _ = 0, wait do frame() check(drawn(lies) and made == before + 1, "its world lies there with it") end other.server.exists = false
        for _ = 1, 30 do frame() check(drawn(lies) and made == before + 1, "and no other: " .. made - before) end
    end
end
-- An old corpse whose world was let go names whoever has its dead one's number now: a living soldier of the same character. It
-- does not take that one's world: a corpse names the life it comes from, and no two lives have the same number.
function scenarios.wrong_name()
    local corpse = entity("a", rig, "corpse") frame() frame() check(drawn(corpse), "a corpse")
    corpse.server.inview = false for _ = 1, 70 do frame(1) end check(alive() == 0, "out of sight for long")
    local npc = entity("a", rig, "npc") frame() frame() check(drawn(npc), "a new soldier")
    corpse.server.nw.MMDHLFormerActor = npc corpse.server.nw.MMDHLFormerGeneration = 77 corpse.server.inview = true
    for _ = 1, 60 do frame() check(drawn(npc), "the living one keeps its world") end check(drawn(corpse), "and the corpse has one of its own")
end
-- Taken and given back many times at random, in and out of sight, with long and short stays, removed early and late: whoever is
-- alive and in sight is drawn, by itself or by its body, two frames after the last change at the latest.
function scenarios.soak()
    math.randomseed(tonumber(arg[4]) or 7)
    local npcs = {} for i = 1, 6 do npcs[i] = entity("a", rig, "npc") end for _ = 1, 4 do frame() end
    local quiet = {}
    for step = 1, 6000 do
        local npc = npcs[math.random(#npcs)] local dice = math.random()
        if dice < .05 then
            if npc.body then if npc.hides then noDraw(npc, true) end giveBack(npc) npc.leaving = {npc.body, now + math.random() * .4} npc.body = nil npc.hides = nil
            elseif not npc.leaving then take(npc, math.random() < .3 and other({key = "better", model = "models/b.mdl"}) or nil) npc.hides = now + .1 end
            quiet[npc] = 0
        elseif dice < .08 then
            local view = math.random() < .6 npc.server.inview = view if npc.body then npc.body.server.inview = view end quiet[npc] = 0
        end
        for _, n in ipairs(npcs) do
            if n.hides and now >= n.hides and n.body then noDraw(n, true) n.hides = nil quiet[n] = 0 end
            if n.leaving and now >= n.leaving[2] then n.leaving[1].server.exists = false n.leaving = nil end
        end
        frame(math.random() < .02 and 4 or nil)
        for _, n in ipairs(npcs) do
            quiet[n] = (quiet[n] or 0) + 1
            if n.server.inview and quiet[n] >= 3 then check(drawn(n) or n.body and drawn(n.body), "step " .. step .. ": alive, in sight and not drawn") end
        end
    end
end
-- Whatever else may go wrong with the marks: whoever is alive, sent and not hidden is drawn again within half a second, and it is
-- said once. (The watch, mmdhl/seen.lua.)
function scenarios.watched()
    local npc, stranger = soldier(), entity("a", rig, "body") frame() frame() check(drawn(stranger), "a ragdoll beside it")
    local function wrong(why, body)
        local shown = body or npc
        check(not drawn(shown), why .. ": undrawn, as it is meant to be") local began = now
        while not drawn(shown) do check(now - began < .55, why .. ": still undrawn") frame() end
        for _ = 1, 40 do frame() check(drawn(shown), why .. ": and it stays") end
    end
    -- The word that it is sent again never came (another add-on's hook on it had answered first).
    npc.MMDHLNotTransmitting = true frame() wrong("thought not to be sent") check(#said == 1, "said: " .. #said)
    npc.MMDHLNotTransmitting = true frame() wrong("once more") check(#said == 1, "but once")
    -- Its world is said to be with somebody who has one of his own.
    local let = mmdhl.ReleasePresentation let(npc) npc.MMDHLTransferredGeneration, npc.MMDHLTransferredTo = "rig:1", stranger frame() wrong("given away to a stranger") check(#said == 2, "said: " .. #said)
    -- Told to wait for ever.
    let(npc) npc.MMDHLAttachAfter = now + 1000 frame() wrong("told to wait")
    -- Its body has no picture.
    local body = take(npc) frame() noDraw(npc, true) for _ = 1, 20 do frame() end check(drawn(body), "its body")
    let(body) body.MMDHLAttachAfter = now + 1000 frame() wrong("its body told to wait", body)
    -- Nothing is made of whom the server hides, nor of whom is not sent.
    giveBack(npc) for _ = 1, 20 do frame() end body.server.exists = false for _ = 1, 20 do frame() end check(drawn(npc), "itself again")
    local before = made noDraw(npc, true) for _ = 1, 200 do frame() check(not drawn(npc), "hidden by the server") end npc.server.nw.MMDHLNoDraw = false noDraw(npc, false) for _ = 1, 5 do frame() end
    check(drawn(npc) and made <= before + 1, "and shown when the server shows it") npc.server.inview = false for _ = 1, 200 do frame() end check(not drawn(npc), "out of sight nobody is asked for")
end
assert(scenarios[scenario], "which scenario?")()
say("PASS " .. scenario)
