-- GMod MCP bridge, server realm (tools/gmod_mcp; see bridge_sv.lua.md).
--
-- The GMod MCP server writes this file to data/gmod_mcp/bridge_sv.txt and the Lua channel loads it with RunString in
-- a game this copy hosts (single-player or a listen server). It registers no console command and no network
-- string; the server calls GMODMCP.<Function>{...} from its own snippets and reads the results from data files.
-- It records events for the agent (damage, deaths, use, the local player's chat in single-player only: nobody
-- else's chat is ever recorded), drives the local player through StartCommand/SetupMove, and runs NPC commands and
-- reaction rules in the game so NPCs react to the player without waiting for the agent.

GMODMCP = GMODMCP or {}
local M = GMODMCP
M.VERSION = 2
M.REALM = "server"
M.boot = M.boot or SysTime()

local EVENT_LIMIT = 400
M.events = M.events or {}
M.seq = M.seq or 0
M.dropped = M.dropped or 0
M.npcs = M.npcs or {}        -- [Entity] = state (follow, move target, spawned by us)
M.rules = M.rules or {}      -- [id] = reaction rule
M.ruleSeq = M.ruleSeq or 0
M.serial = M.serial or 0

-- ------------------------------------------------------------------ helpers

local function vec(t, default)
    if isvector(t) then return t end
    if istable(t) then
        return Vector(tonumber(t[1] or t.x) or 0, tonumber(t[2] or t.y) or 0, tonumber(t[3] or t.z) or 0)
    end
    return default
end

local function ang(t, default)
    if isangle(t) then return t end
    if istable(t) then
        return Angle(tonumber(t[1] or t.p) or 0, tonumber(t[2] or t.y) or 0, tonumber(t[3] or t.r) or 0)
    end
    return default
end
M.vec, M.ang = vec, ang

-- The local player: the only one in single-player, the host on a listen server.
function M.player()
    if game.SinglePlayer() then return Entity(1) end
    for _, p in ipairs(player.GetHumans()) do
        if p:IsListenServerHost() then return p end
    end
    return NULL
end

-- An entity as plain data. Players carry no name or id: other players' identities are never reported.
local function ref(e)
    if not IsValid(e) then return nil end
    local r = { index = e:EntIndex(), class = e:GetClass() }
    if e:IsPlayer() then
        r.player = true
        r.me = (e == M.player())
        return r
    end
    local name = e:GetName()
    if name and name ~= "" then r.name = name end
    return r
end
M.ref = ref

-- An entity from a tool's reference: an index, "player"/"me", "look" (what the player aims at), a targetname, or a
-- table with an index.
function M.find(r)
    if r == nil then return nil end
    if isentity(r) then return IsValid(r) and r or nil end
    if isnumber(r) then
        local e = Entity(r)
        return IsValid(e) and e or nil
    end
    if isstring(r) then
        if r == "player" or r == "me" then
            local p = M.player()
            return IsValid(p) and p or nil
        end
        if r == "look" then
            local p = M.player()
            if not IsValid(p) then return nil end
            local tr = p:GetEyeTrace()
            return IsValid(tr.Entity) and tr.Entity or nil
        end
        local n = tonumber(r)
        if n then return M.find(n) end
        for _, e in ipairs(ents.FindByName(r)) do
            if IsValid(e) then return e end
        end
        return nil
    end
    if istable(r) and r.index then return M.find(tonumber(r.index)) end
    return nil
end

local function need(e, what)
    if not IsValid(e) then error((what or "entity") .. " not found", 0) end
    return e
end

-- A position: a vector ({x, y, z} or [x, y, z]), an entity reference (its position), or nil.
function M.where(t)
    if t == nil then return nil end
    if isvector(t) then return t end
    if istable(t) and (t[1] ~= nil or t.x ~= nil) then return vec(t) end
    local e = M.find(t)
    if IsValid(e) then return e:GetPos() end
    return nil
end

-- A point in front of the player on the ground, `distance` units along the aim, for spawning.
local function inFront(distance)
    local p = M.player()
    need(p, "the local player")
    local start = p:EyePos()
    local tr = util.TraceLine({ start = start, endpos = start + p:GetAimVector() * (distance or 150), filter = p })
    local down = util.TraceLine({ start = tr.HitPos + tr.HitNormal * 8, endpos = tr.HitPos + tr.HitNormal * 8 - Vector(0, 0, 4096), filter = p })
    return down.HitPos + Vector(0, 0, 4)
end
M.inFront = inFront

-- ------------------------------------------------------------------ events

function M.event(kind, data)
    M.seq = M.seq + 1
    data = data or {}
    data.seq, data.type, data.t = M.seq, kind, math.Round(CurTime(), 3)
    local list = M.events
    list[#list + 1] = data
    while #list > EVENT_LIMIT do
        table.remove(list, 1)
        M.dropped = M.dropped + 1
    end
end

function M.Events(o)
    o = o or {}
    local since = tonumber(o.since) or 0
    local limit = math.Clamp(tonumber(o.limit) or 100, 1, EVENT_LIMIT)
    local types = istable(o.types) and o.types or nil
    local out = {}
    for _, e in ipairs(M.events) do
        if e.seq > since and (not types or table.HasValue(types, e.type)) then
            out[#out + 1] = e
            if #out >= limit then break end
        end
    end
    local last = M.events[#M.events]
    return { events = out, next = (#out > 0 and out[#out].seq) or since, latest = last and last.seq or 0,
             dropped = M.dropped }
end

-- ------------------------------------------------------------------ the world as the agent sees it

local SKIP = { "^env_", "^info_", "^point_", "^logic_", "^ambient_", "^light", "^func_brush$", "^func_detail",
               "^predicted_viewmodel$", "^gmod_hands$", "^physgun_beam$", "^beam$", "^spotlight_end$", "^phys_",
               "^keyframe_", "^filter_", "^trigger_", "^path_", "^game_", "^ai_", "^scripted_", "^water_lod",
               "^sky_camera$", "^shadow_control$", "^manipulate_", "^worldspawn$", "^soundent$", "^player_manager",
               "^team_manager", "^bodyque$", "^network$", "^gmod_gamerules$", "^scene_manager$", "^raggib",
               "^instanced_scripted_scene$", "^lua_run$", "^move_rope$", "^keyframe_rope$", "^func_areaportal",
               "^func_occluder", "^func_illusionary$", "^prop_dynamic_ornament$", "^npc_template_maker$",
               "^npc_maker$", "^aiscripted_schedule$", "^assault_", "^hint$", "^color_correction$",
               "^edit_", "^gmod_mcp" }

local function interesting(e, classes)
    local class = e:GetClass()
    if istable(classes) and #classes > 0 then
        for _, pattern in ipairs(classes) do
            if string.find(class, pattern) then return true end
        end
        return false
    end
    if e:IsWeapon() and IsValid(e:GetOwner()) then return false end
    for _, pattern in ipairs(SKIP) do
        if string.find(class, pattern) then return false end
    end
    return true
end

local function describe(e, from)
    local d = ref(e)
    d.model = e:GetModel()
    d.pos = e:GetPos()
    d.ang = e:GetAngles()
    if from then d.dist = math.Round(e:GetPos():Distance(from), 1) end
    if e.Health and e:GetMaxHealth() > 0 then
        d.health, d.max_health = e:Health(), e:GetMaxHealth()
    end
    local phys = e:GetPhysicsObject()
    if IsValid(phys) then d.frozen = not phys:IsMotionEnabled() end
    if e:IsNPC() then
        local enemy = e:GetEnemy()
        d.npc = { state = e:GetNPCState(), schedule = e.GetCurrentSchedule and e:GetCurrentSchedule() or nil,
                  enemy = ref(enemy), weapon = IsValid(e:GetActiveWeapon()) and e:GetActiveWeapon():GetClass() or nil }
        local p = M.player()
        if IsValid(p) then
            d.npc.disposition_to_player = e:Disposition(p)
            d.npc.sees_player = e:Visible(p)
        end
        local st = M.npcs[e]
        if st then
            d.mcp = { following = st.follow and ref(st.follow.target) or nil, moving_to = st.moveTo,
                      spawned = st.spawned or nil }
        end
        local rules = 0
        for _, rule in pairs(M.rules) do
            if rule.npc == e then rules = rules + 1 end
        end
        if rules > 0 then d.mcp = d.mcp or {} d.mcp.rules = rules end
    end
    return d
end
M.describe = describe

function M.Hello()
    local cheats, cslua = GetConVar("sv_cheats"), GetConVar("sv_allowcslua")
    local p = M.player()
    return { version = M.VERSION, realm = "server", map = game.GetMap(), singleplayer = game.SinglePlayer(),
             maxplayers = game.MaxPlayers(), dedicated = game.IsDedicated(), humans = #player.GetHumans(),
             listen_host = IsValid(p) and p:IsListenServerHost() or false, gamemode = engine.ActiveGamemode(),
             sv_cheats = cheats and cheats:GetBool() or false, sv_allowcslua = cslua and cslua:GetBool() or false,
             player = IsValid(p) and p:EntIndex() or nil, boot = M.boot }
end

function M.World(o)
    o = o or {}
    local p = M.player()
    local radius = math.Clamp(tonumber(o.radius) or 2000, 32, 65536)
    local limit = math.Clamp(tonumber(o.limit) or 40, 1, 300)
    local out = M.Hello()
    out.time = math.Round(CurTime(), 2)
    local center = vec(o.center) or (IsValid(p) and p:GetPos()) or Vector()
    if IsValid(p) then
        local tr = p:GetEyeTrace()
        local weapon = p:GetActiveWeapon()
        local weapons = {}
        for _, w in ipairs(p:GetWeapons()) do weapons[#weapons + 1] = w:GetClass() end
        out.player = { index = p:EntIndex(), pos = p:GetPos(), eye = p:EyePos(), ang = p:EyeAngles(),
                       vel = p:GetVelocity(), health = p:Health(), armor = p:Armor(), alive = p:Alive(),
                       on_ground = p:IsOnGround(), crouching = p:Crouching(),
                       noclip = p:GetMoveType() == MOVETYPE_NOCLIP, god = p:HasGodMode(),
                       weapon = IsValid(weapon) and weapon:GetClass() or nil, weapons = weapons,
                       driving = M.drive and M.drive.kind or nil }
        out.look = { pos = tr.HitPos, normal = tr.HitNormal, dist = math.Round(tr.HitPos:Distance(p:EyePos()), 1),
                     entity = ref(tr.Entity), world = tr.HitWorld, sky = tr.HitSky, texture = tr.HitTexture }
    end
    local list = {}
    for _, e in ipairs(ents.FindInSphere(center, radius)) do
        if IsValid(e) and e ~= p and interesting(e, o.classes) then
            list[#list + 1] = { e = e, d = e:GetPos():DistToSqr(center) }
        end
    end
    table.sort(list, function(a, b) return a.d < b.d end)
    out.entities = {}
    for i = 1, math.min(#list, limit) do
        out.entities[i] = describe(list[i].e, center)
    end
    out.entities_in_radius = #list
    return out
end

-- ------------------------------------------------------------------ the local player

local BUTTONS = { attack = IN_ATTACK, attack2 = IN_ATTACK2, jump = IN_JUMP, duck = IN_DUCK, crouch = IN_DUCK,
                  use = IN_USE, reload = IN_RELOAD, speed = IN_SPEED, run = IN_SPEED, walk = IN_WALK,
                  zoom = IN_ZOOM }

local function buttonBits(list)
    local bits = 0
    for _, name in ipairs(istable(list) and list or {}) do
        local b = BUTTONS[name]
        if not b then error("unknown button '" .. tostring(name) .. "'", 0) end
        bits = bit.bor(bits, b)
    end
    return bits
end

local function endDrive(reason)
    local d = M.drive
    if not d then return end
    M.drive = nil
    M.event("drive_done", { kind = d.kind, reason = reason, id = d.id,
                            pos = IsValid(M.player()) and M.player():GetPos() or nil })
end

local function lookAngle(p, target)
    local dir = target - p:EyePos()
    local a = dir:Angle()
    a.p = math.NormalizeAngle(a.p)
    a.r = 0
    return a
end

hook.Add("StartCommand", "gmod_mcp_drive", function(ply, cmd)
    local d = M.drive
    if not d or ply ~= M.player() then return end
    cmd:SetForwardMove(d.fwd or 0)
    cmd:SetSideMove(d.side or 0)
    if d.buttons and d.buttons ~= 0 then cmd:SetButtons(bit.bor(cmd:GetButtons(), d.buttons)) end
    if d.view then cmd:SetViewAngles(d.view) end
end)

hook.Add("SetupMove", "gmod_mcp_drive", function(ply, mv, cmd)
    local d = M.drive
    if not d or ply ~= M.player() then return end
    mv:SetForwardSpeed(d.fwd or 0)
    mv:SetSideSpeed(d.side or 0)
    if d.view then mv:SetMoveAngles(d.view) end
    if d.buttons and d.buttons ~= 0 then mv:SetButtons(bit.bor(mv:GetButtons(), d.buttons)) end
end)

hook.Add("Think", "gmod_mcp_drive", function()
    local d = M.drive
    if not d then return end
    local p = M.player()
    if not IsValid(p) or not p:Alive() then endDrive("player unavailable") return end
    local t = CurTime()
    if d.lookAt then
        local target = d.lookAt
        if isentity(target) then target = IsValid(target) and target:WorldSpaceCenter() or nil end
        if not target then endDrive("look target gone") return end
        d.view = lookAngle(p, target)
        p:SetEyeAngles(d.view)
    end
    if d.dest then
        local here, there = p:GetPos(), d.dest
        local flat = Vector(there.x - here.x, there.y - here.y, 0)
        local dist = flat:Length()
        if dist <= d.radius then endDrive("arrived") return end
        local yaw = flat:Angle().y
        d.view = Angle(d.pitch or 0, yaw, 0)
        p:SetEyeAngles(d.view)
        d.fwd = d.run and p:GetRunSpeed() or p:GetWalkSpeed()
        if t >= d.checkAt then
            if d.lastDist and d.lastDist - dist < 8 then
                d.stuck = (d.stuck or 0) + 1
                d.buttons = bit.bor(d.baseButtons or 0, IN_JUMP)   -- try a hop over what blocks the way
                if d.stuck >= 4 then endDrive("stuck") return end
            else
                d.stuck = 0
                d.buttons = d.baseButtons or 0
            end
            d.lastDist, d.checkAt = dist, t + 0.6
        end
    end
    if d.untilT and t >= d.untilT then endDrive(d.dest and "timeout" or "done") end
end)

local function startDrive(d)
    if M.drive then endDrive("replaced") end
    M.driveSerial = (M.driveSerial or 0) + 1
    d.id = M.driveSerial
    d.checkAt = CurTime() + 0.6
    d.baseButtons = d.buttons or 0
    M.drive = d
    return { drive = d.id, kind = d.kind, seconds = d.untilT and math.Round(d.untilT - CurTime(), 2) or nil }
end

-- Player{action = ..., ...}: what the agent's "hands" do.
function M.Player(o)
    o = o or {}
    local p = need(M.player(), "the local player")
    local action = o.action
    if action == "teleport" then
        local pos = M.where(o.pos)
        if not pos then error("teleport needs pos", 0) end
        p:SetPos(pos)
        if o.ang then p:SetEyeAngles(ang(o.ang)) end
        p:SetLocalVelocity(Vector(0, 0, 0))
    elseif action == "look" then
        local target = o.at and M.where(o.at)
        if target then p:SetEyeAngles(lookAngle(p, target))
        elseif o.ang then p:SetEyeAngles(ang(o.ang))
        else error("look needs ang or at", 0) end
    elseif action == "move" then
        local speed = o.run and p:GetRunSpeed() or p:GetWalkSpeed()
        local buttons = buttonBits(o.buttons)
        if o.run then buttons = bit.bor(buttons, IN_SPEED) end
        return startDrive({ kind = "move", fwd = (tonumber(o.forward) or 0) * speed, side = (tonumber(o.side) or 0) * speed,
                            buttons = buttons, untilT = CurTime() + math.Clamp(tonumber(o.seconds) or 1, 0.05, 120),
                            lookAt = o.look_at and (M.find(o.look_at) or M.where(o.look_at)) or nil })
    elseif action == "goto" then
        local dest = M.where(o.pos or o.target)
        if not dest then error("goto needs pos or target", 0) end
        local buttons = o.run and IN_SPEED or 0
        return startDrive({ kind = "goto", dest = dest, radius = tonumber(o.radius) or 48, run = o.run and true or false,
                            buttons = buttons, untilT = CurTime() + math.Clamp(tonumber(o.timeout) or 30, 1, 300) })
    elseif action == "press" then
        return startDrive({ kind = "press", fwd = 0, side = 0, buttons = buttonBits(o.buttons),
                            untilT = CurTime() + math.Clamp(tonumber(o.seconds) or 0.2, 0.05, 60) })
    elseif action == "track" then
        local target = M.find(o.target) or M.where(o.target)
        if not target then error("track needs a target", 0) end
        return startDrive({ kind = "track", fwd = 0, side = 0, lookAt = target,
                            untilT = CurTime() + math.Clamp(tonumber(o.seconds) or 5, 0.1, 600) })
    elseif action == "stop" then
        endDrive("stopped")
    elseif action == "give" then
        local w = p:Give(tostring(o.class))
        if not IsValid(w) and not p:HasWeapon(tostring(o.class)) then error("could not give " .. tostring(o.class), 0) end
        if o.select ~= false then p:SelectWeapon(tostring(o.class)) end
    elseif action == "weapon" then
        if not p:HasWeapon(tostring(o.class)) then error("the player has no " .. tostring(o.class), 0) end
        p:SelectWeapon(tostring(o.class))
    elseif action == "strip" then
        p:StripWeapons()
    elseif action == "ammo" then
        p:GiveAmmo(math.Clamp(tonumber(o.amount) or 100, 1, 9999), tostring(o.type or "Pistol"), true)
    elseif action == "god" then
        if o.on == false then p:GodDisable() else p:GodEnable() end
    elseif action == "noclip" then
        p:SetMoveType(o.on == false and MOVETYPE_WALK or MOVETYPE_NOCLIP)
    elseif action == "health" then
        if o.health then p:SetHealth(tonumber(o.health)) end
        if o.armor then p:SetArmor(tonumber(o.armor)) end
    elseif action == "kill" then
        p:Kill()
    elseif action == "respawn" then
        p:Spawn()
    elseif action == "say" then
        p:Say(string.sub(tostring(o.text or ""), 1, 200))
    else
        error("unknown player action '" .. tostring(action) .. "'", 0)
    end
    return { player = describe(p) }
end

-- ------------------------------------------------------------------ NPCs

local DISPOSITIONS = { hate = D_HT, fear = D_FR, like = D_LI, neutral = D_NU }
local DISPOSITION_NAMES = { hate = "D_HT", fear = "D_FR", like = "D_LI", neutral = "D_NU" }

local function npcState(npc)
    local st = M.npcs[npc]
    if not st then
        st = {}
        M.npcs[npc] = st
    end
    return st
end

-- Text over an NPC's head on the host's screen (the client bridge draws it); the chat line carries it too.
function M.client(code)
    local p = M.player()
    if not IsValid(p) then return false end
    if not M.clientReady then
        p:SendLua('if not GMODMCP then RunString(file.Read("gmod_mcp/bridge_cl.txt","DATA") or "","gmod_mcp_bridge_cl") end')
        M.clientReady = true
    end
    p:SendLua(code)
    return true
end

local function bubble(npc, text, seconds)
    local short = string.gsub(string.sub(text, 1, 150), "[%c]", " ")
    M.client(string.format("if GMODMCP and GMODMCP.Bubble then GMODMCP.Bubble(%d,%q,%g) end", npc:EntIndex(), short,
                           seconds or 4))
end

local function moveTo(npc, pos, run, arrive)
    npc:SetLastPosition(pos)
    npc:SetSchedule(run and SCHED_FORCED_GO_RUN or SCHED_FORCED_GO)
    local st = npcState(npc)
    st.moveTo, st.arrive = pos, arrive or 64
end

local ACTIONS = {}

ACTIONS.say = function(npc, a)
    local text = tostring(a.text or "")
    if text == "" then error("say needs text", 0) end
    local name = a.name or npc:GetName()
    if not name or name == "" then name = npc:GetClass() end
    PrintMessage(HUD_PRINTTALK, name .. ": " .. text)
    bubble(npc, text, tonumber(a.seconds) or math.Clamp(#text / 8, 5, 15))
    if a.sound then npc:EmitSound(tostring(a.sound)) end
    M.event("npc_said", { npc = ref(npc), text = string.sub(text, 1, 200) })
end

ACTIONS.face = function(npc, a)
    local target = M.where(a.target or "player")
    if not target then error("face needs a target", 0) end
    npc:SetIdealYawAndUpdate((target - npc:GetPos()):Angle().y)
    if npc.SetEyeTarget then npc:SetEyeTarget(target + Vector(0, 0, 60)) end
end

ACTIONS["goto"] = function(npc, a)
    local pos = M.where(a.pos or a.target)
    if not pos then error("goto needs pos or target", 0) end
    moveTo(npc, pos, a.run, tonumber(a.arrive))
end

ACTIONS.follow = function(npc, a)
    local target = M.find(a.target or "player")
    if not IsValid(target) then error("follow needs a target", 0) end
    npcState(npc).follow = { target = target, distance = tonumber(a.distance) or 120, run = a.run and true or false }
end

ACTIONS.unfollow = function(npc)
    npcState(npc).follow = nil
end

ACTIONS.attack = function(npc, a)
    local target = M.find(a.target or "player")
    if not IsValid(target) then error("attack needs a target", 0) end
    npc:AddEntityRelationship(target, D_HT, 99)
    npc:SetEnemy(target)
    npc:UpdateEnemyMemory(target, target:GetPos())
    npc:SetSchedule(SCHED_CHASE_ENEMY)
end

ACTIONS.flee = function(npc, a)
    local from = M.where(a.target or "player")
    if not from then error("flee needs a target", 0) end
    local away = npc:GetPos() - from
    away.z = 0
    if away:LengthSqr() < 1 then away = VectorRand() away.z = 0 end
    away:Normalize()
    moveTo(npc, npc:GetPos() + away * (tonumber(a.distance) or 500), true)
end

ACTIONS.relationship = function(npc, a)
    local disposition = DISPOSITIONS[a.disposition]
    if not disposition then error("disposition is one of hate, fear, like, neutral", 0) end
    local priority = math.Clamp(tonumber(a.priority) or 99, 0, 99)
    local target = a.target or "player"
    if isstring(target) and string.match(target, "^[%a_][%w_]*$") and target ~= "player" and target ~= "me"
        and target ~= "look" and not IsValid(M.find(target)) then
        npc:AddRelationship(target .. " " .. DISPOSITION_NAMES[a.disposition] .. " " .. priority)   -- a class
    else
        local e = M.find(target)
        if not IsValid(e) then error("relationship target not found", 0) end
        npc:AddEntityRelationship(e, disposition, priority)
    end
end

ACTIONS.gesture = function(npc, a)
    local name = tostring(a.name or "")
    local seq = npc:LookupSequence(name)
    if seq and seq >= 0 then
        npc:AddGestureSequence(seq)
    elseif string.match(name, "^ACT_[%u%d_]+$") and isnumber(_G[name]) then
        npc:AddGesture(_G[name])
    else
        error("no gesture or sequence '" .. name .. "' on " .. npc:GetModel(), 0)
    end
end

ACTIONS.sequence = function(npc, a)
    local seq = npc:LookupSequence(tostring(a.name or ""))
    if not seq or seq < 0 then error("no sequence '" .. tostring(a.name) .. "' on " .. npc:GetModel(), 0) end
    npc:SetNPCState(NPC_STATE_SCRIPT)
    npc:SetSchedule(SCHED_NPC_FREEZE)
    npc:ResetSequence(seq)
    npc:SetCycle(0)
    npc:SetPlaybackRate(1)
    local seconds = tonumber(a.seconds) or npc:SequenceDuration(seq)
    timer.Simple(math.Clamp(seconds, 0.1, 60), function()
        if IsValid(npc) then
            npc:SetNPCState(NPC_STATE_IDLE)
            npc:SetSchedule(SCHED_IDLE_STAND)
        end
    end)
end

ACTIONS.sound = function(npc, a)
    npc:EmitSound(tostring(a.path or ""), tonumber(a.level) or 75, tonumber(a.pitch) or 100)
end

ACTIONS.stop = function(npc)
    local st = npcState(npc)
    st.follow, st.moveTo = nil, nil
    npc:SetEnemy(NULL)
    npc:ClearSchedule()
    npc:SetSchedule(SCHED_IDLE_STAND)
end

ACTIONS.health = function(npc, a)
    npc:SetHealth(math.max(1, tonumber(a.value) or npc:Health()))
end

ACTIONS.weapon = function(npc, a)
    npc:Give(tostring(a.class or "weapon_pistol"))
end

ACTIONS.remove = function(npc)
    npc:Remove()
end

function M.npcAct(npc, a)
    local name = a["do"] or a.action
    local fn = ACTIONS[name]
    if not fn then error("unknown NPC action '" .. tostring(name) .. "'", 0) end
    fn(npc, a)
end

function M.NPCSpawn(o)
    o = o or {}
    local p = M.player()
    local class = tostring(o.class or "npc_citizen")
    if not string.match(class, "^[%w_]+$") then error("bad class name", 0) end
    local pos = vec(o.pos) or inFront(tonumber(o.distance) or 150)
    local npc = ents.Create(class)
    if not IsValid(npc) then error("cannot create " .. class, 0) end
    npc:SetPos(pos)
    local yaw = tonumber(o.yaw)
    if not yaw and IsValid(p) then yaw = (p:GetPos() - pos):Angle().y end
    npc:SetAngles(Angle(0, yaw or 0, 0))
    if o.weapon then npc:SetKeyValue("additionalequipment", tostring(o.weapon)) end
    if o.squad then npc:SetKeyValue("squadname", tostring(o.squad)) end
    for k, v in pairs(istable(o.keyvalues) and o.keyvalues or {}) do npc:SetKeyValue(tostring(k), tostring(v)) end
    M.serial = M.serial + 1
    npc:SetName(tostring(o.name or ("mcp_npc_" .. M.serial)))
    npc:Spawn()
    npc:Activate()
    if o.model then npc:SetModel(tostring(o.model)) end
    if o.health then
        npc:SetMaxHealth(tonumber(o.health))
        npc:SetHealth(tonumber(o.health))
    end
    if o.disposition and IsValid(p) then
        local d = DISPOSITIONS[o.disposition]
        if d then npc:AddEntityRelationship(p, d, 99) end
    end
    if IsValid(p) and undo then
        undo.Create("NPC")
        undo.AddEntity(npc)
        undo.SetPlayer(p)
        undo.Finish("NPC (" .. class .. ")")
    end
    npcState(npc).spawned = true
    M.event("npc_spawned", { npc = ref(npc) })
    return { npc = describe(npc, IsValid(p) and p:GetPos() or nil) }
end

function M.NPC(o)
    o = o or {}
    local npc = M.find(o.npc)
    if not IsValid(npc) or not npc:IsNPC() then error("no NPC " .. tostring(o.npc), 0) end
    if o.action == "describe" or o.action == nil then
        return { npc = describe(npc, IsValid(M.player()) and M.player():GetPos() or nil) }
    end
    M.npcAct(npc, o)
    if not IsValid(npc) then return { removed = true } end
    return { npc = describe(npc, IsValid(M.player()) and M.player():GetPos() or nil) }
end

-- React{npc=, trigger=, radius=, cooldown=, once=, words=, actions={...}}: a rule the game runs by itself.
local TRIGGERS = { near = true, far = true, sees = true, damaged = true, used = true, chat = true, killed = true }

function M.React(o)
    o = o or {}
    local npc = M.find(o.npc)
    if not IsValid(npc) or not npc:IsNPC() then error("no NPC " .. tostring(o.npc), 0) end
    if not TRIGGERS[o.trigger] then error("trigger is one of near, far, sees, damaged, used, chat, killed", 0) end
    if not istable(o.actions) or #o.actions == 0 then error("a rule needs actions", 0) end
    for _, a in ipairs(o.actions) do
        if not ACTIONS[a["do"] or a.action] then error("unknown NPC action '" .. tostring(a["do"] or a.action) .. "'", 0) end
    end
    M.ruleSeq = M.ruleSeq + 1
    local rule = { id = M.ruleSeq, npc = npc, trigger = o.trigger, radius = tonumber(o.radius) or 200,
                   cooldown = tonumber(o.cooldown) or 5, once = o.once and true or false, actions = o.actions,
                   words = istable(o.words) and o.words or nil, last = -1e9, inside = false, fired = 0 }
    M.rules[rule.id] = rule
    return { rule = rule.id, npc = ref(npc), trigger = rule.trigger }
end

function M.Unreact(o)
    o = o or {}
    local removed = 0
    for id, rule in pairs(M.rules) do
        if (o.rule and id == tonumber(o.rule)) or (not o.rule and (not o.npc or rule.npc == M.find(o.npc))) then
            M.rules[id] = nil
            removed = removed + 1
        end
    end
    return { removed = removed }
end

function M.Rules()
    local out = {}
    for id, rule in pairs(M.rules) do
        out[#out + 1] = { rule = id, npc = ref(rule.npc), trigger = rule.trigger, radius = rule.radius,
                          cooldown = rule.cooldown, once = rule.once, fired = rule.fired, actions = rule.actions }
    end
    table.SortByMember(out, "rule", true)
    return { rules = out }
end

local function fire(rule, detail)
    local t = CurTime()
    if t - rule.last < rule.cooldown then return end
    rule.last, rule.fired = t, rule.fired + 1
    M.event("react", { rule = rule.id, npc = ref(rule.npc), trigger = rule.trigger, detail = detail })
    local delay = 0
    for _, a in ipairs(rule.actions) do
        delay = delay + (tonumber(a.delay) or 0)
        local npc = rule.npc
        timer.Simple(delay, function()
            if IsValid(npc) then
                local ok, err = pcall(M.npcAct, npc, a)
                if not ok then M.event("react_error", { rule = rule.id, error = tostring(err) }) end
            end
        end)
    end
    if rule.once then M.rules[rule.id] = nil end
end

local function triggerOn(kind, npc, detail)
    for _, rule in pairs(M.rules) do
        if rule.trigger == kind and rule.npc == npc then fire(rule, detail) end
    end
end

-- ------------------------------------------------------------------ the game's own events

hook.Add("PostEntityTakeDamage", "gmod_mcp", function(target, dmg, took)
    if not took then return end
    local attacker = dmg:GetAttacker()
    local p = M.player()
    local involved = target == p or attacker == p or (IsValid(target) and (target:IsNPC() or target:IsNextBot()))
    if not involved then return end
    M.event("damage", { target = ref(target), attacker = ref(attacker), amount = math.Round(dmg:GetDamage(), 2),
                        dmgtype = dmg:GetDamageType(), health = IsValid(target) and target:Health() or nil })
    if IsValid(target) and target:IsNPC() and attacker == p then triggerOn("damaged", target, { amount = dmg:GetDamage() }) end
end)

hook.Add("OnNPCKilled", "gmod_mcp", function(npc, attacker)
    M.event("npc_killed", { npc = ref(npc), attacker = ref(attacker) })
    local p = M.player()
    if IsValid(p) then
        for _, rule in pairs(M.rules) do
            if rule.trigger == "killed" and IsValid(rule.npc) and rule.npc ~= npc
                and rule.npc:GetPos():Distance(npc:GetPos()) <= rule.radius then
                fire(rule, { killed = ref(npc) })
            end
        end
    end
end)

hook.Add("PlayerDeath", "gmod_mcp", function(victim, inflictor, attacker)
    if victim == M.player() then M.event("player_died", { attacker = ref(attacker) }) end
end)

hook.Add("PlayerSpawn", "gmod_mcp", function(ply)
    if ply == M.player() then M.event("player_spawned", {}) end
end)

hook.Add("PlayerUse", "gmod_mcp", function(ply, ent)
    if ply ~= M.player() or not IsValid(ent) then return end
    local t = CurTime()
    if M.lastUse and M.lastUse.ent == ent and t - M.lastUse.t < 1 then return end
    M.lastUse = { ent = ent, t = t }
    M.event("use", { entity = ref(ent) })
    if ent:IsNPC() then triggerOn("used", ent, {}) end
end)

-- The local player's chat in single-player only: on a server other players' messages are theirs, and this bridge
-- records nobody's chat there.
hook.Add("PlayerSay", "gmod_mcp", function(ply, text)
    if not game.SinglePlayer() or ply ~= M.player() then return end
    local said = string.sub(tostring(text), 1, 200)
    M.event("chat", { text = said })
    local lower = string.lower(said)
    for _, rule in pairs(M.rules) do
        if rule.trigger == "chat" and IsValid(rule.npc) and IsValid(ply)
            and rule.npc:GetPos():Distance(ply:GetPos()) <= rule.radius then
            local match = not rule.words
            for _, word in ipairs(rule.words or {}) do
                if string.find(lower, string.lower(tostring(word)), 1, true) then match = true break end
            end
            if match then fire(rule, { text = said }) end
        end
    end
end)

hook.Add("OnEntityCreated", "gmod_mcp", function(ent)
    timer.Simple(0, function()
        if IsValid(ent) and (ent:IsNPC() or ent:IsNextBot()) then M.event("npc_created", { npc = ref(ent) }) end
    end)
end)

hook.Add("EntityRemoved", "gmod_mcp", function(ent)
    if M.npcs[ent] then M.npcs[ent] = nil end
    for id, rule in pairs(M.rules) do
        if rule.npc == ent then M.rules[id] = nil end
    end
end)

-- Followers, arrivals and the distance and sight triggers, four times a second.
timer.Create("gmod_mcp_tick", 0.25, 0, function()
    local p = M.player()
    local t = CurTime()
    for npc, st in pairs(M.npcs) do
        if not IsValid(npc) then
            M.npcs[npc] = nil
        else
            local f = st.follow
            if f then
                if not IsValid(f.target) then
                    st.follow = nil
                else
                    local d = npc:GetPos():Distance(f.target:GetPos())
                    if d > f.distance then
                        if t >= (st.nextGo or 0) then
                            npc:SetLastPosition(f.target:GetPos())
                            npc:SetSchedule(f.run and SCHED_FORCED_GO_RUN or SCHED_FORCED_GO)
                            st.nextGo, st.following = t + 0.75, true
                        end
                    elseif st.following then
                        st.following = false
                        npc:SetSchedule(SCHED_IDLE_STAND)
                        npc:SetIdealYawAndUpdate((f.target:GetPos() - npc:GetPos()):Angle().y)
                    end
                end
            end
            if st.moveTo and npc:GetPos():Distance(st.moveTo) <= (st.arrive or 64) then
                M.event("npc_arrived", { npc = ref(npc), pos = st.moveTo })
                st.moveTo = nil
            end
        end
    end
    if not IsValid(p) then return end
    for _, rule in pairs(M.rules) do
        local npc = rule.npc
        if IsValid(npc) and (rule.trigger == "near" or rule.trigger == "far" or rule.trigger == "sees") then
            local inside = npc:GetPos():Distance(p:GetPos()) <= rule.radius
            if rule.trigger == "sees" then inside = inside and npc:Visible(p) end
            if rule.trigger == "far" then
                if rule.inside and not inside then fire(rule, {}) end
            elseif inside and not rule.inside then
                fire(rule, {})
            end
            rule.inside = inside
        end
    end
end)

-- ------------------------------------------------------------------ things in the world

function M.Spawn(o)
    o = o or {}
    local p = M.player()
    local kind = o.kind or "prop"
    local pos = vec(o.pos) or inFront(tonumber(o.distance) or 120)
    local e
    if kind == "prop" or kind == "ragdoll" then
        if not isstring(o.model) or not util.IsValidModel(o.model) then error("a valid model is needed: " .. tostring(o.model), 0) end
        e = ents.Create(kind == "prop" and "prop_physics" or "prop_ragdoll")
        e:SetModel(o.model)
    elseif kind == "vehicle" then
        local v = list.Get("Vehicles")[tostring(o.class)]
        if not v then error("no vehicle '" .. tostring(o.class) .. "' in the spawn list", 0) end
        e = ents.Create(v.Class)
        e:SetModel(v.Model)
        for k, value in pairs(v.KeyValues or {}) do e:SetKeyValue(k, value) end
        e.VehicleTable = v
    else
        local class = tostring(o.class or "")
        if not string.match(class, "^[%w_]+$") then error("bad class name", 0) end
        e = ents.Create(class)
        if not IsValid(e) then error("cannot create " .. class, 0) end
        if o.model then e:SetModel(tostring(o.model)) end
    end
    e:SetPos(pos + Vector(0, 0, tonumber(o.lift) or 8))
    e:SetAngles(ang(o.ang) or Angle(0, IsValid(p) and p:EyeAngles().y + 180 or 0, 0))
    for k, v in pairs(istable(o.keyvalues) and o.keyvalues or {}) do e:SetKeyValue(tostring(k), tostring(v)) end
    if o.name then e:SetName(tostring(o.name)) end
    e:Spawn()
    e:Activate()
    if o.frozen then
        local phys = e:GetPhysicsObject()
        if IsValid(phys) then phys:EnableMotion(false) end
    end
    if IsValid(p) and undo then
        undo.Create(kind)
        undo.AddEntity(e)
        undo.SetPlayer(p)
        undo.Finish()
    end
    M.event("spawned", { entity = ref(e) })
    return { entity = describe(e, IsValid(p) and p:GetPos() or nil) }
end

function M.Entity(o)
    o = o or {}
    local e = M.find(o.target)
    if not IsValid(e) then error("entity not found: " .. tostring(o.target), 0) end
    if o.remove then
        e:Remove()
        return { removed = true }
    end
    if o.pos then e:SetPos(vec(o.pos)) end
    if o.ang then e:SetAngles(ang(o.ang)) end
    local phys = e:GetPhysicsObject()
    if o.freeze ~= nil and IsValid(phys) then phys:EnableMotion(not o.freeze) phys:Wake() end
    if o.velocity and IsValid(phys) then phys:SetVelocity(vec(o.velocity)) end
    if o.color then
        local c = o.color
        e:SetColor(Color(tonumber(c[1] or c.r) or 255, tonumber(c[2] or c.g) or 255, tonumber(c[3] or c.b) or 255, tonumber(c[4] or c.a) or 255))
        if (tonumber(c[4] or c.a) or 255) < 255 then e:SetRenderMode(RENDERMODE_TRANSALPHA) end
    end
    if o.material then e:SetMaterial(tostring(o.material)) end
    if o.model then e:SetModel(tostring(o.model)) end
    if o.health then e:SetHealth(tonumber(o.health)) end
    if o.name then e:SetName(tostring(o.name)) end
    if o.ignite then e:Ignite(tonumber(o.ignite) or 5) end
    if o.extinguish then e:Extinguish() end
    for k, v in pairs(istable(o.keyvalues) and o.keyvalues or {}) do e:SetKeyValue(tostring(k), tostring(v)) end
    if o.input then e:Fire(tostring(o.input), o.param ~= nil and tostring(o.param) or "", tonumber(o.delay) or 0) end
    return { entity = describe(e, IsValid(M.player()) and M.player():GetPos() or nil) }
end

function M.ConVars(names)
    local out = {}
    for _, name in ipairs(istable(names) and names or {}) do
        local c = GetConVar(tostring(name))
        if c then
            out[#out + 1] = { name = c:GetName(), value = c:GetString(), default = c:GetDefault(),
                              help = c:GetHelpText(), cheat = c:IsFlagSet(FCVAR_CHEAT),
                              replicated = c:IsFlagSet(FCVAR_REPLICATED), archive = c:IsFlagSet(FCVAR_ARCHIVE),
                              min = c:GetMin(), max = c:GetMax() }
        else
            out[#out + 1] = { name = tostring(name), missing = true }
        end
    end
    return { realm = "server", convars = out }
end

function M.Unload()
    M.drive = nil
    M.rules = {}
    M.npcs = {}
    M.events = {}
    timer.Remove("gmod_mcp_tick")
    for _, h in ipairs({ "StartCommand", "SetupMove", "Think" }) do
        hook.Remove(h, "gmod_mcp_drive")
    end
    for _, h in ipairs({ "PostEntityTakeDamage", "OnNPCKilled", "PlayerDeath", "PlayerSpawn",
                         "PlayerUse", "PlayerSay", "OnEntityCreated", "EntityRemoved" }) do
        hook.Remove(h, "gmod_mcp")
    end
    GMODMCP = nil
    return { unloaded = true }
end

M.event("bridge_loaded", { realm = "server", map = game.GetMap() })
