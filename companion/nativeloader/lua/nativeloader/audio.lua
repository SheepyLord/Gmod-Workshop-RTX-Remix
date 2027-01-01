-- 3D audio, the Lua side (ADR 0690): gives the module nlaudio the map, the doors and crates in it, whose mouth a voice comes from, and the settings.
-- The module sits beside the game's own mixer and does the rest; no sound is started, stopped or changed here, and nothing is sent to a server.
-- Documented in audio.lua.md beside this file.
local A = { state = "off" }     -- off, missing, failed, running
local api, task, asked
local PIECE = 1048576           -- bytes of the map read at a time
local SLICE = 0.0007            -- seconds of a frame the map may take

A.Settings = {
    { "rtx_audio", "1", "3D audio: sounds come from where they are, through the map's own rooms and walls", 0, 1 },
    { "rtx_audio_output", "0", "3D audio: 0 by what Windows plays on, 1 headphones, 2 loudspeakers", 0, 2 },
    { "rtx_audio_head", "1", "3D audio: whose ears, 1 to 3", 1, 3 },
    { "rtx_audio_head_size", "100", "3D audio: the size of your head in percent of that one", 80, 120 },
    { "rtx_audio_room", "100", "3D audio: reflections and reverb in percent, 0 without", 0, 200 },
    { "rtx_audio_walls", "100", "3D audio: how much walls take in percent, 0 nothing", 0, 200 },
    { "rtx_audio_quality", "1", "3D audio: rays, 0 few to 2 many", 0, 2 },
    { "rtx_audio_weapons", "1", "3D audio for weapons and explosions", 0, 1 },
    { "rtx_audio_voices", "1", "3D audio for the voices of characters", 0, 1 },
    { "rtx_audio_steps", "1", "3D audio for footsteps and bodies", 0, 1 },
    { "rtx_audio_objects", "1", "3D audio for objects, doors and vehicles", 0, 1 },
    { "rtx_audio_ambience", "1", "3D audio for ambient sounds", 0, 1 },
}
local cv = {}
for _, s in ipairs(A.Settings) do cv[s[1]] = CreateClientConVar(s[1], s[2], true, false, s[3], s[4], s[5]) end
local function value(name) return cv[name]:GetFloat() end

local function apply()
    if not api then return end
    local kinds, bit = 0, 1
    for _, kind in ipairs({ "weapons", "voices", "steps", "objects", "ambience" }) do
        if value("rtx_audio_" .. kind) > 0 then kinds = kinds + bit end
        bit = bit * 2
    end
    api.Set({
        on = value("rtx_audio") > 0, output = value("rtx_audio_output"), head = value("rtx_audio_head") - 1, size = value("rtx_audio_head_size") / 100,
        room = value("rtx_audio_room") / 100, walls = value("rtx_audio_walls") / 100, quality = value("rtx_audio_quality"), kinds = kinds,
    })
end

-- ---- the map: read in pieces, a fraction of a millisecond a frame; the module's own thread takes it apart and builds what the rays ask

local slice = 0
local function breathe(force)
    if force or SysTime() > slice then coroutine.yield() end
end
local function wait_for(state)
    while true do
        local now, why = api.MapState()
        if now == state then return end
        if now == nil or now == "failed" then error(why or "no map", 0) end
        breathe(true)
    end
end
local function read_map(path)
    local f = file.Open(path, "rb", "GAME")
    if not f then error("the map's file cannot be opened", 0) end
    local ok, why = pcall(function()
        local ranges, reason = api.MapOpen(f:Size())
        while ranges and ranges[1] do
            for i = 1, #ranges, 2 do
                local at, left = ranges[i], ranges[i + 1]
                while left > 0 do
                    local n = math.min(left, PIECE)
                    f:Seek(at)
                    local bytes = f:Read(n)
                    if not bytes or #bytes ~= n then error("the map's file is cut short", 0) end
                    api.MapFeed(at, bytes)
                    at, left = at + n, left - n
                    breathe()
                end
            end
            ranges, reason = api.MapNext()
        end
        if not ranges then error(reason or "the map cannot be read", 0) end
    end)
    f:Close()
    if not ok then error(why, 0) end
end
local function map_task()
    read_map("maps/" .. game.GetMap() .. ".bsp")
    wait_for("asking")
    local textures, models = api.MapNames()
    for i, name in ipairs(textures or {}) do
        if name ~= "" and name:sub(1, 6) ~= "tools/" then
            local material = Material(name)
            local surface = material and not material:IsError() and material:GetString("$surfaceprop")
            if surface then api.MapSurface(i, surface) end
        end
        breathe()
    end
    for i, model in ipairs(models or {}) do
        local hulls = model ~= "" and file.Read(string.StripExtension(model) .. ".phy", "GAME")
        if hulls then api.MapHulls(i, hulls) end
        breathe()
    end
    api.MapBuild()
    wait_for("ready")
    A.bodies, A.triangles, A.bytes = api.MapUse()
    A.map = game.GetMap()
end

-- ---- what stands and moves near by, large enough to hide a sound or to throw it back

local shapes, kinds = {}, {}
local HIDES = { "prop_physics", "prop_dynamic", "prop_door", "func_door", "func_movelinear", "func_brush", "func_breakable", "func_physbox", "func_track",
    "func_rotating", "func_wall", "prop_vehicle", "gmod_sent_vehicle", "lvs_", "sent_" }
local function hides(class)
    local known = kinds[class]
    if known == nil then
        known = false
        for _, start in ipairs(HIDES) do if class:sub(1, #start) == start then known = true end end
        kinds[class] = known
    end
    return known
end
local function things(eye)
    local rows, reads = {}, 0
    for _, ent in ipairs(ents.FindInSphere(eye, 1600)) do
        if #rows >= 160 then break end
        if hides(ent:GetClass()) and ent:IsSolid() and not ent:IsDormant() then
            local model = ent:GetModel()
            local lo, hi = ent:OBBMins(), ent:OBBMaxs()
            local x, y, z = hi.x - lo.x, hi.y - lo.y, hi.z - lo.z
            -- (two of its three sides: a pole hides nothing, a door does)
            if model and x + y + z - math.min(x, y, z) > 64 and x + y + z - math.max(x, y, z) > 24 then
                if shapes[model] == nil and reads < 4 then
                    reads = reads + 1
                    -- ("*3": a door of the map's own. While the map is still being taken apart there is no answer: ask again.)
                    local own = model:sub(1, 1) == "*"
                    local shape = api.Shape(model, not own and file.Read(string.StripExtension(model) .. ".phy", "GAME") or nil)
                    if shape ~= nil or not own then shapes[model] = shape == true end
                end
                if shapes[model] then
                    local p, a = ent:GetPos(), ent:GetAngles()
                    rows[#rows + 1] = { ent:EntIndex(), model, p.x, p.y, p.z, a.p, a.y, a.r }
                end
            end
        end
    end
    api.Things(rows)
end

-- The game hears everything at an entity's origin: a voice between the feet, a shot at the shooter's boots, a door at its hinge.
local function place(ent, channel, name)
    local origin = ent:GetPos()
    local bodyVoice = channel == 7 and name and name:lower():match("^nlsounds[/\\]v2[/\\]")
    if ent:IsPlayer() or ent:IsNPC() or ent:IsNextBot() then
        -- Source already places the package's secondary voice patches at
        -- the head. Another eye offset puts them a body length too high.
        if bodyVoice and ent:IsNPC() then return nil end
        if channel == 2 or channel == 7 or channel == 1 then
            local eyes = ent:EyePos()
            if channel == 1 then eyes = eyes - Vector(0, 0, 10) end
            return eyes - origin
        end
        return nil
    end
    -- The same script on a prop_ragdoll starts at the pelvis. Use the
    -- current rig's actual mouth when available. Other models keep their
    -- normal centre and there is no dependency on the character add-on.
    if bodyVoice and ent:IsRagdoll() then
        local life = mmdhl and mmdhl.life
        local actor = life and life.here and life.here[ent]
        if actor and actor.on and not actor.failed and life.voice and life.voice.Mouth then
            local ok, mouth = pcall(life.voice.Mouth, actor)
            if ok and isvector(mouth) then return mouth - origin end
        end
    end
    if ent:IsWeapon() then
        local owner = ent:GetOwner()
        return IsValid(owner) and owner.EyePos and owner:EyePos() - Vector(0, 0, 10) - origin or nil
    end
    local model = ent:GetModel()
    if not model or model:sub(1, 1) == "*" then return nil end    -- (the middle already, in the game)
    return ent:WorldSpaceCenter() - origin
end
local function places(playing)
    local rows, seen = {}, {}
    for _, p in ipairs(playing) do
        local key = p.entity * 16 + p.channel
        local ent = p.entity > 0 and not p.own and not seen[key] and Entity(p.entity)
        if ent and IsValid(ent) then
            seen[key] = true
            local offset = place(ent, p.channel, p.name)
            if offset then rows[#rows + 1] = { p.entity, p.channel, offset.x, offset.y, offset.z } end
        end
    end
    api.Places(rows)
end
local function own(ply)
    local list = { ply:EntIndex() }
    local weapon = ply:GetActiveWeapon()
    if IsValid(weapon) then list[#list + 1] = weapon:EntIndex() end
    local hands = ply:GetHands()
    if IsValid(hands) then list[#list + 1] = hands:EntIndex() end
    api.Own(list, not ply:ShouldDrawLocalPlayer() and GetViewEntity() == ply)
end

local next_look = 0
local function think()
    if task then
        slice = SysTime() + SLICE
        local ok, why = coroutine.resume(task)
        if not ok then
            A.no_map = tostring(why)
            MsgN("[nativeloader] 3D audio: no walls and rooms on this map (" .. A.no_map .. ").")
        end
        if not ok or coroutine.status(task) == "dead" then task = nil end
    end
    local now = RealTime()
    if now < next_look or value("rtx_audio") == 0 then return end
    next_look = now + 0.1
    local ply = LocalPlayer()
    if not IsValid(ply) then return end
    own(ply)
    local playing = api.Playing() or {}
    A.playing = #playing
    if #playing > 0 then
        places(playing)
        things(EyePos())
    end
end

-- ---- on and off

local function load_module()
    if not file.Exists("lua/bin/gmcl_nlaudio_win64.dll", "GAME") then return nil, "missing", "gmcl_nlaudio_win64.dll" end
    local ok, why = pcall(require, "nlaudio")
    -- (kept under a name of the package's, which a server's scripts do not see: loader/client/server_view.lua)
    local module = istable(nlaudio) and nlaudio or NativeLoaderAudioModule
    nlaudio, NativeLoaderAudioModule = nil, module
    rawset(getfenv(0), "nlaudio", nil)  -- (the module sets the game's globals, and a guest's verified scripts have their own in front)
    if not ok or not istable(module) or module.Version() ~= 1 then return nil, "failed", tostring(why) end
    local opened, reason = module.Open(file.Read("data_static/nlaudio/heads.dat", "GAME") or "")
    if not opened then
        module.Close()
        return nil, "failed", reason
    end
    return module
end
-- The module is loaded when it is first wanted and stays, silent when switched off, until the map ends.
function A.Update()
    local wanted = value("rtx_audio") > 0
    if wanted and not api and not asked then
        asked = true
        local state, why
        api, state, why = load_module()
        A.state, A.reason = api and "running" or state, why
        if api then
            task = coroutine.create(map_task)
            hook.Add("Think", "nativeloader_audio", think)
        else MsgN("[nativeloader] 3D audio stays off: " .. tostring(why)) end
    end
    if api then
        A.state = wanted and "running" or "off"
        apply()
    end
end
function A.Test()
    if api then api.Test(not A.Testing()) end
end
function A.Testing()
    local s = api and api.Stats()
    return s and s.test >= 0 or false
end
function A.Stats() return api and api.Stats() or nil end
function A.Playing() return api and api.Playing() or {} end

for _, s in ipairs(A.Settings) do
    cvars.RemoveChangeCallback(s[1], "nativeloader_audio")
    cvars.AddChangeCallback(s[1], function() A.Update() end, "nativeloader_audio")
end
hook.Add("InitPostEntity", "nativeloader_audio", A.Update)
hook.Add("ShutDown", "nativeloader_audio", function() if api then api.Close() api = nil end end)
return A
