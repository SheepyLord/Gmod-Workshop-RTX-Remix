-- The dances' music on this client: the song a dance starts with, the dance's own or the player's (ADR 0434), kept
-- where the dance is (ADR 0433), and the Motion Manager's previews. Moved out of cl_menu.lua, which is near Garry's
-- Mod's 64 KB limit for a client Lua file (native loader, ADR 0418).
MMDVMDNPC = MMDVMDNPC or {}
MMDVMDNPC.AudioChannels = MMDVMDNPC.AudioChannels or {}
local Music = MMDVMDNPC.Music or {}
MMDVMDNPC.Music = Music

local function L(key, fallback)
    return MMDVMDNPC.L and MMDVMDNPC.L(key, fallback) or (fallback or key)
end

local function LF(key, ...)
    return MMDVMDNPC.LFormat and MMDVMDNPC.LFormat(key, ...) or string.format(L(key, key), ...)
end

-- ---------------------------------------------------------------------------
-- The player's own music for a dance (ADR 0434): kept on this computer only, a copy of the file they chose in
-- data/mmd_vmd_npc/own_music/<motion id>.<mp3|ogg|wav>, listed with its offset in settings/own_music.json. Other
-- players do not have the file, so they hear the dance's own music (or none).
-- ---------------------------------------------------------------------------
local OWN_ROOT = (MMDVMDNPC.DataRoot or "mmd_vmd_npc") .. "/own_music"
local OWN_INDEX = (MMDVMDNPC.SettingsRoot or "mmd_vmd_npc/settings") .. "/own_music.json"
local AUDIO_EXTENSIONS = { "mp3", "ogg", "wav" }
Music.OwnOffsetLimit = 60
local ownIndex

local function own_id(motionID)
    local id = MMDVMDNPC.NormalizeMotionID and MMDVMDNPC.NormalizeMotionID(motionID) or nil
    if not id or not string.match(id, "^[%w_%-%.]+$") then return nil end
    return id
end

-- The data/ path of an entry's file, only inside the own music folder.
local function own_file(entry)
    local relative = string.match(tostring(istable(entry) and entry.sound or ""), "^data/(.+)$")
    if not relative then return nil end
    local extension = string.match(string.lower(relative), "^" .. string.lower(OWN_ROOT) .. "/[%w_%-%.]+%.(%w+)$")
    if extension ~= "mp3" and extension ~= "ogg" and extension ~= "wav" then return nil end
    if string.find(relative, "..", 1, true) then return nil end
    return relative
end

local function own_index()
    if ownIndex then return ownIndex end
    local parsed = util.JSONToTable(file.Read(OWN_INDEX, "DATA") or "")
    ownIndex = istable(parsed) and parsed or {}
    return ownIndex
end

local function save_own_index()
    file.CreateDir(MMDVMDNPC.DataRoot or "mmd_vmd_npc")
    file.CreateDir(MMDVMDNPC.SettingsRoot or "mmd_vmd_npc/settings")
    file.Write(OWN_INDEX, util.TableToJSON(own_index(), true))
end

local function remove_own_files(id, keepExtension)
    for _, extension in ipairs(AUDIO_EXTENSIONS) do
        local path = OWN_ROOT .. "/" .. id .. "." .. extension
        if extension ~= keepExtension and file.Exists(path, "DATA") then file.Delete(path) end
    end
end

-- The player's music for a motion: { sound = "data/...", name = <the chosen file's name>, offset = seconds }, or nil
-- (none chosen, or its file is gone).
function Music.Own(motionID)
    local id = own_id(motionID)
    local entry = id and own_index()[id] or nil
    local relative = own_file(entry)
    if not relative or not file.Exists(relative, "DATA") then return nil end
    return entry
end

local function own_changed(id)
    hook.Run("MMDVMDNPCOwnMusicChanged", id)
end

-- Choosing a file needs the importer's file access (Model Hotloader's native helper, in single player or as the
-- host of a game): true, or false with the reason to show.
function Music.CanChooseOwn()
    local importer = MMDVMDNPC.Importer
    if not istable(importer) or not isfunction(importer.PickAudio) or not isfunction(MMDVMDNPC.ImporterAvailability) then
        return false, L("mmd_vmd_npc.own_music.no_importer")
    end
    local available, reason = MMDVMDNPC.ImporterAvailability()
    if not available then return false, tostring(reason or "") end
    return true
end

-- Asks for an audio file and copies it as the motion's own music; done(ok, message) once it is copied or refused.
function Music.ChooseOwn(motionID, done)
    done = done or function() end
    local id = own_id(motionID)
    if not id then return done(false, L("mmd_vmd_npc.error.select_motion")) end
    local can, reason = Music.CanChooseOwn()
    if not can then return done(false, reason) end
    local importer = MMDVMDNPC.Importer
    importer.PickAudio(function(item)
        file.CreateDir(MMDVMDNPC.DataRoot or "mmd_vmd_npc")
        file.CreateDir(OWN_ROOT)
        -- Copied beside the earlier choice first: a read that fails half way leaves that one as it was.
        local staged = id .. "_new"
        importer.CopyAudio(item, OWN_ROOT .. "/" .. staged, function(ok, pathOrError, extension)
            if not ok then
                remove_own_files(staged)
                return done(false, pathOrError)
            end
            remove_own_files(id)
            local path = OWN_ROOT .. "/" .. id .. "." .. extension
            if not file.Rename(pathOrError, path) then
                remove_own_files(staged)
                return done(false, LF("mmd_vmd_npc.import.write_failed_fmt", "data/" .. path))
            end
            local index = own_index()
            index[id] = { sound = "data/" .. path, name = tostring(item.name or ""), offset = 0 }
            save_own_index()
            own_changed(id)
            done(true, LF("mmd_vmd_npc.own_music.chosen_fmt", tostring(item.name or "")))
        end)
    end, function(message) done(false, message) end)
end

function Music.ClearOwn(motionID)
    local id = own_id(motionID)
    if not id then return end
    local index = own_index()
    if index[id] == nil then return end
    index[id] = nil
    remove_own_files(id)
    save_own_index()
    own_changed(id)
end

function Music.SetOwnOffset(motionID, offset)
    local id = own_id(motionID)
    local entry = id and own_index()[id] or nil
    if not istable(entry) then return false end
    entry.offset = math.Clamp(tonumber(offset) or 0, -Music.OwnOffsetLimit, Music.OwnOffsetLimit)
    save_own_index()
    own_changed(id)
    return true
end

-- The music a dance of this motion plays here, and its offset: the player's own first.
function Music.ForMotion(motionID, soundPath, offset)
    local own = Music.Own(motionID)
    if own then return own.sound, tonumber(own.offset) or 0, true end
    return tostring(soundPath or ""), tonumber(offset) or 0, false
end

-- Whether the player chose music for the motion (the list's Music column; no disk check).
function Music.HasOwn(motionID)
    local id = own_id(motionID)
    return id ~= nil and istable(own_index()[id])
end

-- The Motion Manager's line for the player's own music (cl_menu.lua builds the manager around it): what plays for
-- this player, Choose your music and Use the dance's music. opts: columns (the manager's columns layout), S (its
-- scale), font(panel, name), style(button), tint(panel, role), changed() after a choice. row:SetMotion(id) follows the
-- selected motion.
function Music.BuildOwnControls(parent, opts)
    opts = opts or {}
    local S = opts.S or function(value) return value end
    local row = vgui.Create("DPanel", parent)
    row:SetPaintBackground(false)
    local label = vgui.Create("DLabel", row)
    label:SetWrap(true)
    local buttons = vgui.Create("DPanel", row)
    buttons:SetPaintBackground(false)
    local choose = vgui.Create("DButton", buttons)
    local clear = vgui.Create("DButton", buttons)
    choose:SetText(L("mmd_vmd_npc.own_music.choose"))
    clear:SetText(L("mmd_vmd_npc.own_music.use_dance"))
    clear:SetTooltip(L("mmd_vmd_npc.own_music.use_dance_tip"))
    for _, button in ipairs({ choose, clear }) do
        if opts.font then opts.font(button, "MMDVMDNPCManagerText") end
        if opts.style then opts.style(button) end
    end
    if opts.font then opts.font(label, "MMDVMDNPCManagerDetails") end
    if opts.tint then opts.tint(label, "muted") end
    if opts.columns then
        label:Dock(TOP)
        label:SetAutoStretchVertical(true)
        buttons:Dock(TOP)
        buttons:DockMargin(0, S(4), 0, 0)
        buttons:SetTall(S(32))
        buttons.PerformLayout = function(_, w, h)
            local half = math.floor((w - S(6)) / 2)
            choose:SetPos(0, 0) choose:SetSize(half, h)
            clear:SetPos(half + S(6), 0) clear:SetSize(w - half - S(6), h)
        end
        -- The row follows its wrapped line (as the manager's metadata panel does).
        row.Think = function(self)
            local tall = label:GetTall() + buttons:GetTall() + S(4)
            if self:GetTall() ~= tall then self:SetTall(tall) end
        end
    else
        row:SetTall(40)
        buttons:Dock(RIGHT)
        buttons:SetWide(380)
        choose:Dock(LEFT) choose:SetWide(185) choose:DockMargin(0, 6, 6, 6)
        clear:Dock(FILL) clear:DockMargin(0, 6, 0, 6)
        label:Dock(FILL)
        label:DockMargin(0, 0, 8, 0)
    end

    local motionID
    local function refresh()
        if not IsValid(row) then return end
        local own = motionID and Music.Own(motionID) or nil
        local can, why = Music.CanChooseOwn()
        local text = own and LF("mmd_vmd_npc.own_music.status_own_fmt", tostring(own.name or "")) or L("mmd_vmd_npc.own_music.status_dance")
        if not can then text = text .. "\n" .. LF("mmd_vmd_npc.own_music.unavailable_fmt", tostring(why or "")) end
        label:SetText(text)
        choose:SetEnabled(motionID ~= nil and (can or isfunction(MMDVMDNPC.OpenImporterResolve)))
        choose:SetTooltip(can and L("mmd_vmd_npc.own_music.choose_tip") or tostring(why or ""))
        clear:SetEnabled(own ~= nil)
        row:InvalidateLayout()
    end
    choose.DoClick = function()
        if not motionID then return end
        if not Music.CanChooseOwn() then
            if MMDVMDNPC.OpenImporterResolve then MMDVMDNPC.OpenImporterResolve() end
            return
        end
        Music.ChooseOwn(motionID, function(ok, message)
            if message and message ~= "" then notification.AddLegacy(message, ok and NOTIFY_GENERIC or NOTIFY_ERROR, 6) end
            refresh()
        end)
    end
    clear.DoClick = function()
        if motionID then Music.ClearOwn(motionID) end
    end
    hook.Add("MMDVMDNPCOwnMusicChanged", row, function(_, id)
        if id == motionID then
            refresh()
            if opts.changed then opts.changed(id) end
        end
    end)
    hook.Add("MMDVMDNPCImportAvailabilityChanged", row, function() refresh() end)
    function row:SetMotion(id)
        motionID = id ~= nil and own_id(id) or nil
        refresh()
    end
    refresh()
    return row
end

-- ---------------------------------------------------------------------------
-- Playing a file
-- ---------------------------------------------------------------------------
local function stop_audio_channel(token)
    token = tonumber(token) or 0
    local state = MMDVMDNPC.AudioChannels[token]
    if not state then return end

    if state.timerName then timer.Remove(state.timerName) end
    if state.channel and state.channel.Stop then state.channel:Stop() end
    MMDVMDNPC.AudioChannels[token] = nil
end

local function stop_audio_preview()
    local preview = MMDVMDNPC.AudioPreview
    MMDVMDNPC.AudioPreview = nil
    if preview and preview.channel and preview.channel.Stop then
        preview.channel:Stop()
    end
end
Music.StopPreview = stop_audio_preview

local function audio_file_candidates(soundPath)
    soundPath = tostring(soundPath or "")
    soundPath = string.Replace(soundPath, "\\", "/")
    soundPath = string.gsub(soundPath, "^/+", "")
    if soundPath == "" then return {} end

    local out = {}
    local seen = {}
    local function add(path)
        path = tostring(path or "")
        if path ~= "" and not seen[path] then
            seen[path] = true
            out[#out + 1] = path
        end
    end

    if string.StartWith(soundPath, "sound/") then
        add(soundPath)
        add(string.sub(soundPath, 7))
    elseif string.StartWith(soundPath, "data/") then
        add(soundPath)
    else
        add("sound/" .. soundPath)
        add(soundPath)
    end

    return out
end

local function play_audio_file_candidates(soundPath, flags, callback)
    local candidates = audio_file_candidates(soundPath)
    local index = 1

    local function try_next(lastErrID, lastErrName, lastFilename)
        local filename = candidates[index]
        index = index + 1
        if not filename then
            callback(nil, lastErrID, lastErrName, lastFilename or tostring(soundPath or ""))
            return
        end

        sound.PlayFile(filename, flags, function(channel, errID, errName)
            if IsValid(channel) then
                callback(channel, nil, nil, filename)
                return
            end
            try_next(errID, errName, filename)
        end)
    end

    try_next()
end

-- The Motion Manager's "Preview Music Only": the music this player hears for the motion (their own first).
local function play_audio_preview(soundPath, offset, volume, motionID)
    stop_audio_preview()
    if motionID then soundPath = Music.ForMotion(motionID, soundPath, offset) end
    if tostring(soundPath or "") == "" then
        print("[MMD VMD] " .. L("mmd_vmd_npc.error.no_imported_music"))
        return
    end

    local seek = math.max(0, -(tonumber(offset) or 0))
    volume = math.Clamp(tonumber(volume) or MMDVMDNPC.DefaultMusicVolume or 1, 0, 2)
    play_audio_file_candidates(soundPath, "noplay", function(channel, errID, errName)
        if not IsValid(channel) then
            print("[MMD VMD] " .. LF("mmd_vmd_npc.console.failed_preview_music_fmt", tostring(errName or errID or L("mmd_vmd_npc.ui.unknown", "unknown"))))
            return
        end
        MMDVMDNPC.AudioPreview = { channel = channel }
        if seek > 0 and channel.SetTime then channel:SetTime(seek) end
        if channel.SetVolume then channel:SetVolume(volume) end
        channel:Play()
    end)
end
Music.PlayPreview = play_audio_preview

-- Music spatialization. In the default omnidirectional mode the channel is 2D
-- (equal in both ears — the engine's audio listener follows the animated
-- camera, and a swooping camera makes true 3D audio swirl around the head) and
-- the volume is driven manually from the PLAYER's distance to the dancer:
-- full volume inside mmd_vmd_npc_music_range, then a sharp quadratic fade to
-- silence across mmd_vmd_npc_music_fade. Unchecking the option restores true
-- 3D positional audio using the same range/fade values.
local function music_omni_enabled()
    local cvar = GetConVar("mmd_vmd_npc_music_omni")
    if not cvar then return true end
    return cvar:GetBool()
end

local function music_range_settings()
    local rangeCvar = GetConVar("mmd_vmd_npc_music_range")
    local fadeCvar = GetConVar("mmd_vmd_npc_music_fade")
    local range = math.max(0, rangeCvar and rangeCvar:GetFloat() or 1500)
    local fade = math.max(10, fadeCvar and fadeCvar:GetFloat() or 300)
    return range, fade
end

-- The dancer arrives as an entity index (not an entity handle): a client can
-- receive the start message before the entity is networked to it (PAS is wider
-- than PVS), and a handle read then would stay NULL forever. Re-resolving the
-- index lets the source become valid as soon as the entity appears. Once it has,
-- the music belongs to that entity alone: Source reuses entity indices, and an
-- NPC spawned later at the same index must not bring a removed dancer's song back.
local function audio_source_entity(state)
    if state.source ~= nil then return IsValid(state.source) and state.source or nil end
    local index = tonumber(state.sourceEntIndex) or 0
    if index <= 0 then return nil end
    local ent = Entity(index)
    if IsValid(ent) then state.source = ent return ent end
    return nil
end

local function omni_volume_factor(state)
    local ply = LocalPlayer()
    if not IsValid(ply) then return 1 end
    local src = audio_source_entity(state)
    -- Unresolvable dancer (not networked to us / removed): gate closed. Full
    -- volume here would play the song map-wide for players who were merely in
    -- the potentially-audible set when it started.
    if not src then return 0 end
    local range, fade = music_range_settings()
    local dist = ply:GetPos():Distance(src:GetPos())
    if dist <= range then return 1 end
    local t = 1 - math.Clamp((dist - range) / fade, 0, 1)
    return t * t
end

-- ---------------------------------------------------------------------------
-- Where the music should be (ADR 0433). The dance follows the game's clock (CurTime), which a long frame (a
-- screenshot, a hitch) advances by at most half a second (measured in the PoC), while the music plays on in real time:
-- after a hitch the two never met again. The music's place is worked out from the dance's own clock each frame, and a
-- channel more than ResyncDrift away from it for ResyncHold (or ResyncBig at once) is put back there.
-- ---------------------------------------------------------------------------
Music.ResyncDrift = 0.08
Music.ResyncHold = 0.2
Music.ResyncBig = 0.35
Music.ResyncSettle = 0.3
-- A seek lands off its aim (measured in the PoC, the bundled MP3: 0.01-0.1 s behind, and up to 0.3 s either way 100 s
-- in, where the file's seek table is coarse): each seek's landing is read once it settled and the next seeks aim that
-- much ahead, at most SeekBiasLimit, so a place where seeks land anywhere costs one seek more at the most.
Music.SeekBiasLimit = 0.12
-- The game's clock stands still this long (single player's pause menu) before the music waits with it.
Music.StallSeconds = 0.15
-- A frame this much longer than the usual (at least LongFrame seconds) is a hitch: the game's clock may catch up only in
-- the next frame (a hook that held the frame before this one ran; a stalled server's tick arriving), so its reading of
-- the song waits for that frame. Measured in the PoC: a 0.5 s hitch read inside its own frame put the song back and
-- forth by half a second.
Music.LongFrame = 0.25

-- Seconds into the song where the dance is now: the dance's epoch (the server's CurTime when its frame_start
-- played, the same epoch the camera motion follows), less the offset (positive: the song starts later).
local function expected_time(state)
    if not state.startTime then return nil end
    return CurTime() - state.startTime - (state.offset or 0)
end
Music.ExpectedTime = expected_time

-- The game's own time scale (host_timescale, game.SetTimeScale): the song plays at that speed, as the dance does.
local function game_time_scale()
    local cvar = GetConVar("host_timescale")
    local scale = cvar and cvar:GetFloat() or 1
    if game.GetTimeScale then scale = scale * (tonumber(game.GetTimeScale()) or 1) end
    if scale <= 0 then return 1 end
    return math.Clamp(scale, 0.05, 4)
end

local function seek(state, channel, at)
    if channel.SetTime then channel:SetTime(math.max(0, at + (state.seekBias or 0))) end
    state.settleUntil = RealTime() + Music.ResyncSettle
    state.offSince = nil
    state.landing = true
end

-- One check of one playing dance's channel; now is RealTime(), longFrame says this frame came after a hitch.
local function keep_in_place(state, channel, now, gamePaused, longFrame)
    if state.paused then return end
    local expected = expected_time(state)
    if not expected then return end
    local channelState = channel.GetState and channel:GetState()
    if gamePaused then
        -- The game (and the dance) stands still, the song would play on: it waits with them.
        if channelState == GMOD_CHANNEL_PLAYING then
            channel:Pause()
            state.waitingGame = true
        end
        return
    end
    if state.waitingGame then
        state.waitingGame = nil
        if expected >= 0 then
            seek(state, channel, expected)
            channel:Play()
        end
        return
    end
    if expected < -Music.ResyncDrift then
        -- Its start is still ahead (a positive offset, a resume, a hitch on the way): it waits until then.
        if channelState == GMOD_CHANNEL_PLAYING then
            channel:Pause()
            state.waitingStart = true
        end
        return
    end
    if state.waitingStart then
        state.waitingStart = nil
        seek(state, channel, expected)
        channel:Play()
        return
    end
    if channelState ~= GMOD_CHANNEL_PLAYING or not channel.GetTime or longFrame then return end
    if now < (state.settleUntil or 0) then return end
    local drift = channel:GetTime() - expected
    state.drift = drift
    if state.landing then
        -- Where the last seek landed: the next aim that much ahead. A drift two seeks did not take away is this
        -- channel's to keep (below ResyncBig), so seeks never follow each other for a drift they cannot remove.
        state.landing = nil
        state.seekBias = math.Clamp((state.seekBias or 0) - drift, 0, Music.SeekBiasLimit)
        if (state.episodeSeeks or 0) >= 2 and math.abs(drift) > (state.tolerance or Music.ResyncDrift) then
            state.tolerance = math.min(Music.ResyncBig - 0.05, math.abs(drift) + 0.03)
        end
    end
    if math.abs(drift) <= (state.tolerance or Music.ResyncDrift) then
        state.offSince, state.episodeSeeks = nil, 0
        return
    end
    state.offSince = state.offSince or now
    if math.abs(drift) < Music.ResyncBig and now - state.offSince < Music.ResyncHold then return end
    local length = channel.GetLength and channel:GetLength() or -1
    if length > 0 and expected >= length then return end
    state.episodeSeeks = (state.episodeSeeks or 0) + 1
    seek(state, channel, expected)
    state.resyncs = (state.resyncs or 0) + 1
    state.lastResyncDrift = drift
end

local function play_synced_audio(token, soundPath, sourceEntIndex, offset, startTime, volume, motionID)
    token = tonumber(token) or 0
    if token <= 0 then return end
    local own
    soundPath, offset, own = Music.ForMotion(motionID, soundPath, offset)
    if tostring(soundPath or "") == "" then return end

    stop_audio_channel(token)
    offset = tonumber(offset) or 0
    startTime = tonumber(startTime) or CurTime()
    volume = math.Clamp(tonumber(volume) or MMDVMDNPC.DefaultMusicVolume or 1, 0, 2)

    local audibleStart = startTime + math.max(0, offset)
    local wait = math.max(0, audibleStart - CurTime())
    local timerName = "MMDVMDNPCAudioStart_" .. tostring(token)
    local state = {
        token = token,
        soundPath = soundPath,
        sourceEntIndex = tonumber(sourceEntIndex) or 0,
        timerName = timerName,
        baseVolume = volume,
        startTime = startTime,
        offset = offset,
        motionID = tostring(motionID or ""),
        own = own == true,
    }
    MMDVMDNPC.AudioChannels[token] = state

    timer.Create(timerName, wait, 1, function()
        if MMDVMDNPC.AudioChannels[token] ~= state then return end
        local omni = music_omni_enabled()
        state.omni = omni
        play_audio_file_candidates(soundPath, omni and "noplay" or "3d noplay", function(channel, errID, errName, filename)
            if not IsValid(channel) then
                print("[MMD VMD] " .. LF("mmd_vmd_npc.console.failed_play_music_fmt", filename, tostring(errName or errID or L("mmd_vmd_npc.ui.unknown", "unknown"))))
                return
            end
            -- A stop that raced the async file load already removed this state;
            -- do not let the finished channel play forever as an orphan.
            if MMDVMDNPC.AudioChannels[token] ~= state then
                if channel.Stop then channel:Stop() end
                return
            end
            state.channel = channel
            local src = audio_source_entity(state)
            if omni then
                if channel.SetVolume then channel:SetVolume(volume * omni_volume_factor(state)) end
            else
                local range, fade = music_range_settings()
                if channel.Set3DFadeDistance then channel:Set3DFadeDistance(range, range + fade) end
                if channel.SetPos and src then channel:SetPos(src:GetPos()) end
                if channel.SetVolume then channel:SetVolume(volume) end
            end
            local scale = game_time_scale()
            if scale ~= 1 and channel.SetPlaybackRate then channel:SetPlaybackRate(scale) end
            state.rate = scale
            -- Where the dance is now (the file load took a moment, or the dance started at a later frame).
            local seekTo = math.max(0, expected_time(state) or 0)
            if seekTo > 0 and channel.SetTime then
                channel:SetTime(seekTo)
                state.landing = true
            end
            state.settleUntil = RealTime() + Music.ResyncSettle
            if not state.paused then
                channel:Play()
                state.playedOnce = true
            end
        end)
    end)
end
Music.PlaySynced = play_synced_audio

net.Receive("mmdvmd_audio_start", function()
    local token = net.ReadUInt(32)
    local soundPath = net.ReadString()
    local sourceEntIndex = net.ReadUInt(16)
    local offset = net.ReadFloat()
    local started = net.ReadFloat()
    local volume = net.ReadFloat()
    -- Since ADR 0433/0434: the motion (whose own music this player may have) and the epoch at full precision.
    local motionID = net.ReadString()
    local startedExact = net.ReadDouble()
    startedExact = tonumber(startedExact) or 0
    if startedExact > 0 then started = startedExact end
    play_synced_audio(token, soundPath, sourceEntIndex, offset, started, volume, motionID)
end)

net.Receive("mmdvmd_audio_stop", function()
    stop_audio_channel(net.ReadUInt(32))
end)

net.Receive("mmdvmd_audio_pause", function()
    local token = net.ReadUInt(32)
    local paused = net.ReadBool()
    -- The dance's epoch: a resume moves it on by the pause, and the song's place follows it.
    local started = net.ReadDouble()
    started = tonumber(started) or 0
    local state = MMDVMDNPC.AudioChannels[tonumber(token) or 0]
    if not state then return end

    state.paused = paused == true
    if started > 0 then state.startTime = started end
    local channel = state.channel
    if not IsValid(channel) then return end

    if state.paused then
        if channel.Pause then channel:Pause() end
    else
        state.waitingGame, state.waitingStart = nil, nil
        local expected = expected_time(state)
        if expected and expected < -Music.ResyncDrift then
            state.waitingStart = true
            return
        end
        if expected then seek(state, channel, expected) end
        if channel.Play then
            channel:Play()
            state.playedOnce = true
        end
    end
end)

-- The game's clock: standing still while real time goes on means single player's pause menu (or a paused server).
local lastCur, lastMoved = nil, 0
-- The frames' real length (SysTime, which runs on inside a frame): a usual one, and whether this one came after a hitch.
local lastWall, usualFrame = nil, 1 / 60
local function after_hitch()
    local wall = SysTime()
    local gap = lastWall and (wall - lastWall) or 0
    lastWall = wall
    if gap > math.max(Music.LongFrame, usualFrame * 4) then return true end
    usualFrame = usualFrame + (math.Clamp(gap, 0, 1) - usualFrame) * 0.05
    return false
end
local function game_clock_stalled(now)
    local cur = CurTime()
    if cur ~= lastCur then
        lastCur = cur
        lastMoved = now
        return false
    end
    return now - lastMoved >= Music.StallSeconds
end

-- Once a frame, from Think or, while single player's pause menu holds Think (measured in the PoC: Think stops, PostRender
-- runs every frame and the songs play on), from PostRender.
local lastFrame
local function follow()
    local frameNumber = FrameNumber and FrameNumber()
    if isnumber(frameNumber) then
        if frameNumber == lastFrame then return end
        lastFrame = frameNumber
    end
    local channels = MMDVMDNPC.AudioChannels
    if not channels or next(channels) == nil then
        lastCur, lastWall = nil, nil
        return
    end
    local now = RealTime()
    local gamePaused = game_clock_stalled(now)
    local longFrame = after_hitch()
    local scale = game_time_scale()
    for token, state in pairs(channels) do
        local channel = state.channel
        audio_source_entity(state)
        if state.source ~= nil and not IsValid(state.source) then
            -- The dancer died or was removed: the song ends with it, also when the
            -- server's stop never arrives (an older server, a lost message).
            stop_audio_channel(token)
        elseif channel and channel.GetState and channel:GetState() == GMOD_CHANNEL_STOPPED then
            -- A "noplay" channel reports STOPPED until its first Play(); a
            -- channel deliberately held back because the playback was paused
            -- before the file finished loading must not be reaped, or the
            -- later resume finds nothing and the music never plays.
            if state.playedOnce and not state.paused then
                stop_audio_channel(token)
            end
        elseif channel then
            if state.omni then
                -- Volume tracks the player-to-dancer distance every frame so
                -- range/fade convar tweaks apply live to running music.
                if channel.SetVolume then
                    channel:SetVolume((state.baseVolume or 1) * omni_volume_factor(state))
                end
            else
                local src = audio_source_entity(state)
                if channel.SetPos and src then
                    channel:SetPos(src:GetPos())
                end
            end
            if state.rate ~= scale and channel.SetPlaybackRate then
                channel:SetPlaybackRate(scale)
                state.rate = scale
            end
            keep_in_place(state, channel, now, gamePaused, longFrame)
        end
    end
end
hook.Add("Think", "MMDVMDNPCAudioFollow", follow)
hook.Add("PostRender", "MMDVMDNPCAudioFollow", follow)
