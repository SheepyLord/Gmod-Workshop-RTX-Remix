-- The dances' music on this client: the song a dance starts with, the dance's own or the player's (ADR 0434, ADR
-- 0449), kept where the dance is (ADR 0433), and the Motion Manager's previews. Moved out of cl_menu.lua, which is
-- near Garry's Mod's 64 KB limit for a client Lua file (native loader, ADR 0418).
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
-- The player's own music for a dance (ADR 0434): kept on this computer only, listed with its offset in
-- settings/own_music.json. Other players do not have the file, so they hear the dance's own music (or none). The file
-- comes from the player's music folder (ADR 0449, below), copied to data/mmd_vmd_npc/own_music/<motion id>.<ext> or,
-- when Garry's Mod's file functions do not reach it, played where it is; or, where the motion importer's file access
-- answers, from Windows' file dialog (a copy).
-- Nothing is deleted but copies this code made, each written down in the list when it falls out of use: the music
-- folder's files, whatever else is in own_music and, while the list cannot be read, every copy stay.
-- ---------------------------------------------------------------------------
local DATA_ROOT = MMDVMDNPC.DataRoot or "mmd_vmd_npc"
local SETTINGS_ROOT = MMDVMDNPC.SettingsRoot or "mmd_vmd_npc/settings"
local OWN_ROOT = DATA_ROOT .. "/own_music"
local IMPORT_ROOT = DATA_ROOT .. "/music_import"
local OWN_INDEX = SETTINGS_ROOT .. "/own_music.json"
local AUDIO_EXTENSIONS = { "mp3", "ogg", "wav" }
Music.OwnOffsetLimit = 60
-- The playing dances of a motion take the music the player now has for it (assigned with the playback below).
local refresh_playing

local function own_id(motionID)
    local id = MMDVMDNPC.NormalizeMotionID and MMDVMDNPC.NormalizeMotionID(motionID) or nil
    if not id or not string.match(id, "^[%w_%-%.]+$") then return nil end
    return id
end

local function listed_type(name)
    local extension = string.match(string.lower(tostring(name or "")), "%.(%w+)$")
    if extension == "mp3" or extension == "ogg" or extension == "wav" then return extension end
    return nil
end

local function inside(relative, root)
    return string.sub(string.lower(relative), 1, #root + 1) == string.lower(root) .. "/"
end

-- The data/ path of an entry's file: a copy in the own music folder, or a file of the music folder played where it is.
local function own_file(entry)
    local relative = string.match(tostring(istable(entry) and entry.sound or ""), "^data/(.+)$")
    local root = relative and (inside(relative, OWN_ROOT) and OWN_ROOT or inside(relative, IMPORT_ROOT) and IMPORT_ROOT)
    if not root then return nil end
    -- One name and no separator: it cannot lead out of the folder, whatever dots it holds.
    local name = string.sub(relative, #root + 2)
    if string.find(name, "[/\\:]") or not listed_type(name) then return nil end
    -- A copy's name is this code's: the motion's id, which has no two dots in a row.
    if root == OWN_ROOT and (string.find(name, "..", 1, true) or not string.find(name, "^[%w_%-%.]+$")) then return nil end
    return relative
end

-- A name as the game can show it. Windows gives names in the PC's own code page, which is no UTF-8 unless its UTF-8
-- option is on: the letters the game cannot read then show as a mark.
local function shown_name(name)
    name = tostring(name or "")
    return utf8 and utf8.force and utf8.force(name) or name
end

-- Whether the music folder lists the file. The game does not reach every file it lists: its file functions refuse letters
-- outside ASCII and two dots in a row, sound.PlayFile the dots too, and a letter the PC's code page does not have arrives
-- as "?" or as another letter like it.
local listing, listingFrame
local function in_music_folder(name)
    local frame = FrameNumber and FrameNumber()
    if not listing or not isnumber(frame) or frame ~= listingFrame then
        listing, listingFrame = {}, frame
        for _, listed in ipairs(file.Find(IMPORT_ROOT .. "/*", "DATA") or {}) do listing[listed] = true end
    end
    return listing[name] == true
end

local function own_exists(relative)
    if file.Exists(relative, "DATA") then return true end
    return inside(relative, IMPORT_ROOT) and in_music_folder(string.sub(relative, #IMPORT_ROOT + 2))
end

-- The list: the entries by motion id and, in the same file under a key no motion id can be, the copies nothing uses any
-- more, which go at the next start. In memory those are file name = size (as text, "-1" for one that is not whole yet).
local UNUSED_KEY = "*unused"
-- ownMusic.index, ownMusic.unused: fields, not locals of this file, because own_index also runs while the file loads: what
-- the game's LuaJIT compiles then would go on storing into such a local without telling the collector.
local ownMusic = {}
-- The list is there but could not be read: it is no empty list. Nothing is deleted then, and it is read again before
-- anything is written over it.
local indexUnread, nextIndexRead = false, 0
local save_own_index

-- JSON holds UTF-8: a path that is none (a name in the PC's own code page) is written as its bytes.
local function to_hex(text)
    return (string.gsub(text, ".", function(c) return string.format("%02x", string.byte(c)) end))
end
local function from_hex(text)
    return (string.gsub(text, "%x%x", function(pair) return string.char(tonumber(pair, 16)) end))
end

local function read_own_index()
    -- The last argument keeps a motion id that is a number the text it is.
    local parsed = util.JSONToTable(file.Read(OWN_INDEX, "DATA") or "", false, true)
    if not istable(parsed) then return nil end
    local index, unused = {}, {}
    for id, entry in pairs(parsed) do
        if id == UNUSED_KEY then
            for _, copy in pairs(istable(entry) and entry or {}) do
                if istable(copy) and isstring(copy.file) then unused[copy.file] = copy.size or "-1" end
            end
        elseif istable(entry) then
            if isstring(entry.bytes) then entry.sound, entry.bytes = from_hex(entry.bytes), nil end
            index[tostring(id)] = entry
        end
    end
    return index, unused
end

local function own_index()
    if ownMusic.index and (not indexUnread or RealTime() < nextIndexRead) then return ownMusic.index end
    local index, unused = read_own_index()
    if index and ownMusic.index and (next(ownMusic.index) ~= nil or next(ownMusic.unused) ~= nil) then
        -- Read after all: what the player chose meanwhile goes on top, and into the file.
        for id, entry in pairs(ownMusic.index) do index[id] = entry end
        for name, size in pairs(ownMusic.unused) do unused[name] = size end
        timer.Simple(0, function() save_own_index() end)
    end
    indexUnread = not index and file.Exists(OWN_INDEX, "DATA")
    nextIndexRead = RealTime() + 5
    ownMusic.index, ownMusic.unused = index or ownMusic.index or {}, unused or ownMusic.unused or {}
    return ownMusic.index
end

function save_own_index()
    if indexUnread then nextIndexRead = 0 end
    local index = own_index()
    if indexUnread then
        -- What cannot be understood is kept under another name first. A file another program holds is left alone: the
        -- choice stays in memory until the list can be read.
        local text = file.Read(OWN_INDEX, "DATA")
        if text == nil then return end
        if text ~= "" then file.Write(SETTINGS_ROOT .. "/own_music_unreadable.json", text) end
        indexUnread = false
    end
    local out = {}
    for id, entry in pairs(index) do
        local row = table.Copy(entry)
        if row.sound and row.sound ~= shown_name(row.sound) then row.bytes, row.sound = to_hex(row.sound), nil end
        out[id] = row
    end
    local unused = {}
    for name, size in pairs(ownMusic.unused) do unused[#unused + 1] = { file = name, size = size } end
    if #unused > 0 then out[UNUSED_KEY] = unused end
    file.CreateDir(DATA_ROOT)
    file.CreateDir(SETTINGS_ROOT)
    file.Write(OWN_INDEX, util.TableToJSON(out, true))
end

-- The copies the entries name, by path in small letters.
local function named_copies()
    local named = {}
    for _, entry in pairs(own_index()) do
        local path = own_file(entry)
        if path and inside(path, OWN_ROOT) then named[string.lower(path)] = true end
    end
    return named
end

-- Deletes a copy written down as unused. It stays when an entry names it, or when it is not that copy any more (another
-- size: the player put a file of theirs in its place). One that cannot go now, held open by a channel, stays written
-- down for the next start.
local function delete_unused(name)
    local path = own_file({ sound = "data/" .. OWN_ROOT .. "/" .. tostring(name) })
    local size = tonumber(ownMusic.unused[name]) or -1
    local copy = path and not named_copies()[string.lower(path)] and (size < 0 or file.Size(path, "DATA") == size)
    if copy then file.Delete(path) end
    if not copy or not file.Exists(path, "DATA") then ownMusic.unused[name] = nil end
end

-- At the start, when nothing plays them.
local function sweep_unused()
    own_index()
    if indexUnread or next(ownMusic.unused) == nil then return end
    for name in pairs(ownMusic.unused) do delete_unused(name) end
    save_own_index()
end
pcall(sweep_unused)

-- The player's music for a motion: { sound = "data/...", name = <the chosen file's name>, offset = seconds }, or nil
-- (none chosen, or its file is not there; back in its folder, it counts again).
function Music.Own(motionID)
    local id = own_id(motionID)
    local entry = id and own_index()[id] or nil
    local relative = own_file(entry)
    if not relative or not own_exists(relative) then return nil end
    return entry
end

local function own_changed(id)
    hook.Run("MMDVMDNPCOwnMusicChanged", id)
end

-- Makes entry (nil: none) the motion's own music. The dances of the motion now playing switch to it where they are, a
-- preview stops, and only then the earlier copy goes (at the next start if a channel still holds it open).
local function set_own(id, entry)
    local index = own_index()
    local before = index[id]
    local old = own_file(before)
    old = old and inside(old, OWN_ROOT) and string.sub(old, #OWN_ROOT + 2) or nil
    index[id] = entry
    if old then ownMusic.unused[old] = tostring(before.size or -1) end
    save_own_index()
    if Music.StopPreview then Music.StopPreview() end
    if refresh_playing then refresh_playing(id) end
    if old then
        delete_unused(old)
        save_own_index()
    end
    own_changed(id)
end

-- Copies under way, by motion id: the chosen file's name, and the copy's name without its type.
local copies = {}

-- Writes a copy under way down as unused (or, with no size, not any more), in each type it may turn out to be.
local function note_copy(job, size)
    for _, extension in ipairs(AUDIO_EXTENSIONS) do ownMusic.unused[job.base .. "." .. extension] = size end
end

-- A new copy gets a name nothing has: <motion id>.<type>, or <motion id>-<n>.<type>. No file, entry or other copy under
-- way may have it in any type, so a copy never takes the place of another dance's, nor of one a playing dance holds.
-- Until it is whole and chosen it counts as unused: cut short, it goes at the next start.
local function start_copy(id, name)
    local named = named_copies()
    local function taken(base)
        for _, job in pairs(copies) do if job.base == base then return true end end
        for _, extension in ipairs(AUDIO_EXTENSIONS) do
            local path = OWN_ROOT .. "/" .. base .. "." .. extension
            if named[string.lower(path)] or file.Exists(path, "DATA") then return true end
        end
        return false
    end
    -- An id that ends in a dot would make two in a row with its type's, which the game refuses.
    local stem = string.gsub(id, "%.$", "_")
    for n = 1, 999 do
        local base = n == 1 and stem or stem .. "-" .. n
        if not taken(base) then
            local job = { name = name, base = base }
            copies[id] = job
            file.CreateDir(DATA_ROOT)
            file.CreateDir(OWN_ROOT)
            note_copy(job, "-1")
            save_own_index()
            return job
        end
    end
    return nil
end

local function drop_copy(id, job)
    copies[id] = nil
    for _, extension in ipairs(AUDIO_EXTENSIONS) do delete_unused(job.base .. "." .. extension) end
    save_own_index()
end

-- Whether the game plays a file (a path below garrysmod/), from opening it without a sound: done(true), or done(false,
-- noAudio, why), noAudio when it read the file and found nothing it can play (BASS's errors for that). The first bytes
-- do not tell: an Ogg Opus file starts as an Ogg Vorbis one, which is the only kind the game plays.
local NO_AUDIO = { [17] = true, [41] = true, [44] = true }
local function test_play(path, done)
    local answered = false
    local function answer(channel, errorID, errorName)
        local plays = IsValid(channel)
        if plays and channel.Stop then channel:Stop() end
        if answered then return end
        answered = true
        done(plays, NO_AUDIO[errorID] == true, tostring(errorName or errorID or "?"))
    end
    sound.PlayFile(path, "noplay", answer)
    -- Should the game never answer, the choice is not held up for good.
    timer.Simple(10, function() answer() end)
end

-- A whole copy becomes the motion's own music, with the chosen file's name and a fresh offset, once the game plays it.
local function finish_copy(id, job, path, done)
    local name = shown_name(job.name)
    test_play("data/" .. path, function(plays, noAudio, why)
        if not plays then
            drop_copy(id, job)
            return done(false, noAudio and LF("mmd_vmd_npc.own_music.not_audio_fmt", name)
                or LF("mmd_vmd_npc.console.failed_play_music_fmt", name, why))
        end
        copies[id] = nil
        note_copy(job, nil)
        local entry = { sound = "data/" .. path, name = name, offset = 0, size = tostring(file.Size(path, "DATA") or -1) }
        local ok, err = pcall(set_own, id, entry)
        if not ok then return done(false, tostring(err)) end
        done(true, LF("mmd_vmd_npc.own_music.chosen_fmt", name))
    end)
end

-- Windows' file dialog through the motion importer's file access (Model Hotloader's native helper, in single player or
-- as the host of a game; the RTX package's copy of this add-on): nil where there is no importer (the standalone
-- copy), else whether it answers here and why not.
local function native_picker()
    local importer = MMDVMDNPC.Importer
    if not istable(importer) or not isfunction(importer.PickAudio) or not isfunction(MMDVMDNPC.ImporterAvailability) then
        return nil, L("mmd_vmd_npc.own_music.no_importer")
    end
    local available, reason = MMDVMDNPC.ImporterAvailability()
    return available == true, tostring(reason or "")
end

-- Whether Windows' file dialog can choose a file here: true, or false with the reason to show.
function Music.CanChooseOwn()
    local available, reason = native_picker()
    if not available then return false, reason end
    return true
end

-- Asks for an audio file in Windows' dialog and copies it as the motion's own music (started(name) as the copy begins);
-- done(ok, message) once it is chosen or refused, with no message when the player closed the dialog. The earlier choice
-- stays until the new one is whole.
function Music.ChooseOwn(motionID, done, started)
    done = done or function() end
    local id = own_id(motionID)
    if not id then return done(false, L("mmd_vmd_npc.error.select_motion")) end
    local can, reason = Music.CanChooseOwn()
    if not can then return done(false, reason) end
    local importer = MMDVMDNPC.Importer
    importer.PickAudio(function(item)
        local busy = copies[id] ~= nil
        local job = not busy and start_copy(id, item.name) or nil
        if not job then
            if isfunction(item.Release) then item:Release() end
            return done(false, busy and L("mmd_vmd_npc.own_music.busy") or LF("mmd_vmd_npc.own_music.write_failed_fmt", "data/" .. OWN_ROOT))
        end
        if started then started(item.name) end
        importer.CopyAudio(item, OWN_ROOT .. "/" .. job.base, function(ok, pathOrError)
            if not ok then
                drop_copy(id, job)
                return done(false, pathOrError)
            end
            finish_copy(id, job, pathOrError, done)
        end)
    end, function(message) done(false, message) end)
end

function Music.ClearOwn(motionID)
    local id = own_id(motionID)
    if not id or own_index()[id] == nil then return end
    set_own(id, nil)
end

-- The offset of the player's music for the motion; false when there is none to set (a file gone from its folder
-- included), and the offset is the dance's.
function Music.SetOwnOffset(motionID, offset)
    local entry = Music.Own(motionID)
    if not entry then return false end
    entry.offset = math.Clamp(tonumber(offset) or 0, -Music.OwnOffsetLimit, Music.OwnOffsetLimit)
    save_own_index()
    own_changed(own_id(motionID))
    return true
end

-- The music a dance of this motion plays here, and its offset: the player's own first.
function Music.ForMotion(motionID, soundPath, offset)
    local own = Music.Own(motionID)
    if own then return own.sound, tonumber(own.offset) or 0, true end
    return tostring(soundPath or ""), tonumber(offset) or 0, false
end

-- Whether the player's music plays for the motion (the list's Music column; only a motion with an entry asks the disk).
function Music.HasOwn(motionID)
    return Music.Own(motionID) ~= nil
end

-- ---------------------------------------------------------------------------
-- The player's music folder (ADR 0449). Garry's Mod gives Lua no file dialog and reads files only inside the game's
-- folders; it writes only in data/, and only files of a few types, MP3, OGG and WAV among them. So the player puts
-- their music in garrysmod/data/mmd_vmd_npc/music_import, the window below lists it, and the file they choose is
-- copied, a chunk a frame, as the motion's own music, named after the motion. A file the folder lists but the file
-- functions do not reach (in_music_folder above) is played where it is if sound.PlayFile reaches it, which a test play
-- tells, and then has to stay there; if not, the player is asked to rename it. Tried in the game only on a PC with
-- Windows' UTF-8 option on, where a Japanese title played; on others the names come in the PC's own code page.
-- ---------------------------------------------------------------------------
Music.ImportRoot = IMPORT_ROOT
-- How the player finds the folder: from the game's own folder, which Steam opens (Manage, Browse local files).
Music.ImportFolderText = "garrysmod\\data\\" .. (string.gsub(IMPORT_ROOT, "/", "\\"))
Music.ImportLimit = 256 * 1024 * 1024
Music.ImportChunk = 4 * 1024 * 1024
-- A file written to this recently may still be growing (a converter's output).
Music.ImportSettle = 3
-- Made at the start, so that the player finds the folder also before they open the window.
file.CreateDir(DATA_ROOT)
file.CreateDir(IMPORT_ROOT)

-- The type of an audio file from its first bytes, as the motion importer reads it: mp3, ogg, wav or nil.
local function audio_type(head)
    head = tostring(head or "")
    if string.sub(head, 1, 3) == "ID3" then return "mp3" end
    if string.sub(head, 1, 4) == "OggS" then return "ogg" end
    if string.sub(head, 1, 4) == "RIFF" and string.sub(head, 9, 12) == "WAVE" then return "wav" end
    local a, b = string.byte(head, 1, 2)
    -- An MPEG audio frame starts with 11 set sync bits.
    if a == 255 and b and b >= 224 then return "mp3" end
    return nil
end
Music.AudioType = audio_type

-- The music folder's MP3, OGG and WAV files by name: { name, size (-1 when the game cannot read it), time } each.
function Music.ImportList()
    local list = {}
    for _, name in ipairs(file.Find(IMPORT_ROOT .. "/*", "DATA", "nameasc") or {}) do
        if listed_type(name) then
            local path = IMPORT_ROOT .. "/" .. name
            list[#list + 1] = { name = name, size = file.Size(path, "DATA") or -1, time = file.Time(path, "DATA") or 0 }
        end
    end
    return list
end

-- Whether a copy for the motion is running.
function Music.ImportBusy(motionID)
    local id = own_id(motionID)
    return id ~= nil and copies[id] ~= nil
end

-- Why a file of the music folder could not be opened: its name, when the folder lists it and the game does not find it
-- by that; else the file (it is gone, or another program holds it).
local function cannot_open(name)
    if in_music_folder(name) and not file.Exists(IMPORT_ROOT .. "/" .. name, "DATA") then
        return LF("mmd_vmd_npc.own_music.rename_fmt", shown_name(name))
    end
    return LF("mmd_vmd_npc.own_music.read_failed_fmt", shown_name(name))
end

-- A music folder file the file functions cannot open plays where it is, once a test play shows that the game plays it.
local function take_in_place(id, name, done)
    if not in_music_folder(name) then return done(false, cannot_open(name)) end
    local path = "data/" .. IMPORT_ROOT .. "/" .. name
    copies[id] = { name = name }
    test_play(path, function(plays, noAudio)
        copies[id] = nil
        if not plays then
            return done(false, noAudio and LF("mmd_vmd_npc.own_music.not_audio_fmt", shown_name(name)) or cannot_open(name))
        end
        local ok, err = pcall(set_own, id, { sound = path, name = shown_name(name), offset = 0 })
        if not ok then return done(false, tostring(err)) end
        done(true, LF("mmd_vmd_npc.own_music.chosen_in_place_fmt", shown_name(name)))
    end)
end

-- Takes the music folder's file <name> as the motion's own music: copied a chunk a frame so a long file does not hold
-- the game (progress(fraction) as it goes), or played where it is when the file functions cannot open it; then done(ok,
-- message). The earlier choice stays until the new one is whole.
function Music.ImportOwn(motionID, name, done, progress)
    done = done or function() end
    local id = own_id(motionID)
    if not id then return done(false, L("mmd_vmd_npc.error.select_motion")) end
    if copies[id] then return done(false, L("mmd_vmd_npc.own_music.busy")) end
    name = tostring(name or "")
    -- No name leads out of the folder. In an East Asian code page a letter may end in the backslash's byte, which the
    -- game reads as a folder's; "?" stands for a letter the code page does not have.
    if not listed_type(name) or string.find(name, "[/\\:?]") then return done(false, cannot_open(name)) end
    local source = IMPORT_ROOT .. "/" .. name
    local input = file.Open(source, "rb", "DATA")
    if not input then return take_in_place(id, name, done) end
    local size, changed = tonumber(input:Size()) or 0, file.Time(source, "DATA") or 0
    local function refuse(phrase, about)
        input:Close()
        return done(false, LF(phrase, about or shown_name(name)))
    end
    if size > Music.ImportLimit then return refuse("mmd_vmd_npc.own_music.too_large_fmt") end
    if math.abs(os.time() - changed) < Music.ImportSettle then return refuse("mmd_vmd_npc.own_music.still_writing_fmt") end
    local first = size > 0 and input:Read(math.min(size, Music.ImportChunk)) or ""
    local extension = audio_type(first)
    if not extension then return refuse("mmd_vmd_npc.own_music.not_audio_fmt") end
    local job = start_copy(id, name)
    local path = job and OWN_ROOT .. "/" .. job.base .. "." .. extension
    local output = path and file.Open(path, "wb", "DATA")
    if not output then
        if job then drop_copy(id, job) end
        return refuse("mmd_vmd_npc.own_music.write_failed_fmt", "data/" .. (path or OWN_ROOT))
    end
    local written = 0
    local function finish(message)
        if input then input:Close() input = nil end
        if output then output:Close() output = nil end
        if not message and (file.Size(path, "DATA") or -1) ~= size then
            message = LF("mmd_vmd_npc.own_music.write_failed_fmt", "data/" .. path)
        end
        if not message and ((file.Size(source, "DATA") or -1) ~= size or (file.Time(source, "DATA") or 0) ~= changed) then
            message = LF("mmd_vmd_npc.own_music.still_writing_fmt", shown_name(name))
        end
        if message then
            drop_copy(id, job)
            return done(false, message)
        end
        finish_copy(id, job, path, done)
    end
    local function write(data)
        output:Write(data)
        written = written + #data
        if progress then progress(written / math.max(1, size)) end
    end
    local function step()
        if not input then return end
        if written >= size then return finish() end
        local read, data = pcall(input.Read, input, math.min(Music.ImportChunk, size - written))
        if not read or not isstring(data) or #data == 0 then
            return finish(LF("mmd_vmd_npc.own_music.read_failed_fmt", shown_name(name)))
        end
        if not pcall(write, data) then return finish(LF("mmd_vmd_npc.own_music.write_failed_fmt", "data/" .. path)) end
        timer.Simple(0, step)
    end
    write(first)
    timer.Simple(0, step)
end

local function size_text(bytes)
    bytes = tonumber(bytes) or -1
    if bytes < 0 then return "" end
    if bytes < 1024 * 1024 then return string.format("%d KB", math.max(1, math.floor(bytes / 1024 + 0.5))) end
    return string.format("%.1f MB", bytes / (1024 * 1024))
end

-- The window of Choose Your Music…: the music folder's files, where the folder is, and Use for This Dance (or Windows'
-- dialog where the motion importer's file access answers). It lists the folder again while it is open, so files the
-- player adds show up. Its buttons are off only while a copy for the dance runs, not while Windows' dialog is open.
function Music.OpenImportWindow(motionID)
    local id = own_id(motionID)
    if not id then return end
    if IsValid(Music.ImportWindow) then Music.ImportWindow:Remove() end
    -- The folder is made again when it is missing, so the player finds it.
    file.CreateDir(DATA_ROOT)
    file.CreateDir(IMPORT_ROOT)
    local scale = MMDVMDNPC.MenuScale and MMDVMDNPC.MenuScale() or 1
    local function S(value) return math.floor(value * scale + 0.5) end
    local function font(panel, name) if IsValid(panel) and panel.SetFont then panel:SetFont(name) end end

    local frame = vgui.Create("DFrame")
    Music.ImportWindow = frame
    local title = MMDVMDNPC.GetNiceName and MMDVMDNPC.GetNiceName(id) or id
    frame:SetTitle(LF("mmd_vmd_npc.own_music.window_title_fmt", tostring(title or id)))
    frame:SetSize(math.min(S(660), ScrW() - 40), math.min(S(500), ScrH() - 40))
    if frame.SetSizable then frame:SetSizable(true) end
    frame:Center()
    frame:MakePopup()

    local help = vgui.Create("DLabel", frame)
    help:Dock(TOP)
    help:SetWrap(true)
    help:SetAutoStretchVertical(true)
    font(help, "MMDVMDNPCManagerDetails")
    help:SetText(L("mmd_vmd_npc.own_music.folder_help"))

    local folderRow = vgui.Create("DPanel", frame)
    folderRow:SetPaintBackground(false)
    folderRow:Dock(TOP)
    folderRow:DockMargin(0, S(6), 0, 0)
    folderRow:SetTall(S(28))
    local copyPath = vgui.Create("DButton", folderRow)
    copyPath:Dock(RIGHT)
    copyPath:DockMargin(S(6), 0, 0, 0)
    font(copyPath, "MMDVMDNPCManagerText")
    copyPath:SetText(L("mmd_vmd_npc.own_music.copy_path"))
    surface.SetFont("MMDVMDNPCManagerText")
    copyPath:SetWide(math.max(S(120), (surface.GetTextSize(copyPath:GetText())) + S(24)))
    local folder = vgui.Create("DTextEntry", folderRow)
    folder:Dock(FILL)
    font(folder, "MMDVMDNPCManagerText")
    folder:SetText(Music.ImportFolderText)
    if folder.SetEditable then folder:SetEditable(false) end
    local say
    copyPath.DoClick = function()
        SetClipboardText(Music.ImportFolderText)
        say(L("mmd_vmd_npc.own_music.path_copied"))
    end

    local where = vgui.Create("DLabel", frame)
    where:Dock(TOP)
    where:DockMargin(0, S(4), 0, S(6))
    where:SetWrap(true)
    where:SetAutoStretchVertical(true)
    font(where, "MMDVMDNPCManagerDetails")
    where:SetText(L("mmd_vmd_npc.own_music.folder_where"))

    local bottom = vgui.Create("DPanel", frame)
    bottom:SetPaintBackground(false)
    bottom:Dock(BOTTOM)
    bottom:DockMargin(0, S(6), 0, 0)
    bottom:SetTall(S(32))
    local buttons = {}
    local function button(key, tip)
        local b = vgui.Create("DButton", bottom)
        b:Dock(RIGHT)
        b:DockMargin(S(6), 0, 0, 0)
        font(b, "MMDVMDNPCManagerText")
        b:SetText(L(key))
        if tip then b:SetTooltip(tip) end
        surface.SetFont("MMDVMDNPCManagerText")
        b:SetWide(math.max(S(110), (surface.GetTextSize(b:GetText())) + S(28)))
        buttons[#buttons + 1] = b
        return b
    end
    local use = button("mmd_vmd_npc.own_music.use_file", L("mmd_vmd_npc.own_music.choose_tip"))
    local refresh = button("mmd_vmd_npc.own_music.refresh")
    local native, nativeWhy = native_picker()
    local browse
    if native ~= nil then
        browse = button("mmd_vmd_npc.own_music.browse",
            native and L("mmd_vmd_npc.own_music.choose_tip") or LF("mmd_vmd_npc.own_music.unavailable_fmt", nativeWhy))
    end
    -- What a choice is doing, and why a file was refused: above the buttons, on as many lines as it needs (beside them it
    -- was cut off, and notices are drawn under this window).
    local status = vgui.Create("DLabel", frame)
    status:Dock(BOTTOM)
    status:DockMargin(0, S(6), 0, 0)
    status:SetWrap(true)
    status:SetAutoStretchVertical(true)
    font(status, "MMDVMDNPCManagerDetails")
    status:SetText("")

    -- The list, or in its place a line that says the folder has no music yet.
    local empty = vgui.Create("DLabel", frame)
    empty:Dock(FILL)
    empty:SetWrap(true)
    font(empty, "MMDVMDNPCManagerDetails")
    empty:SetText(L("mmd_vmd_npc.own_music.empty"))
    empty:SetContentAlignment(5)
    empty:SetVisible(false)
    local list = vgui.Create("DListView", frame)
    list:Dock(FILL)
    list:SetMultiSelect(false)
    if list.SetDataHeight then list:SetDataHeight(S(24)) end
    list:AddColumn(L("mmd_vmd_npc.own_music.column_file"))
    local sizeColumn = list:AddColumn(L("mmd_vmd_npc.own_music.column_size"))
    if sizeColumn and sizeColumn.SetFixedWidth then sizeColumn:SetFixedWidth(S(110)) end

    local chosen, busy, signature = nil, false, nil
    local function update_buttons()
        use:SetEnabled(chosen ~= nil and not busy)
        refresh:SetEnabled(not busy)
        if browse then browse:SetEnabled(native == true and not busy) end
    end
    function say(text, failed)
        status:SetText(tostring(text or ""))
        status:SetTextColor(failed and Color(255, 120, 100) or Color(220, 225, 230))
    end
    local function fill(force)
        local files = Music.ImportList()
        local parts = {}
        for _, f in ipairs(files) do parts[#parts + 1] = f.name .. "\1" .. tostring(f.size) .. "\1" .. tostring(f.time) end
        local now = table.concat(parts, "\2")
        if now == signature and not force then return end
        signature = now
        local keep = chosen
        chosen = nil
        list:Clear()
        for _, f in ipairs(files) do
            local line = list:AddLine(shown_name(f.name), size_text(f.size))
            line.MusicFile = f.name
            -- Sorted by the size itself, not by its text ("30.3 MB" before "626 KB").
            if line.SetSortValue then line:SetSortValue(2, f.size) end
            if line.Columns then for _, label in ipairs(line.Columns) do font(label, "MMDVMDNPCManagerText") end end
            if f.name == keep then list:SelectItem(line) chosen = f.name end
        end
        if empty:IsVisible() ~= (#files == 0) then
            empty:SetVisible(#files == 0)
            list:SetVisible(#files > 0)
            frame:InvalidateLayout()
        end
        update_buttons()
    end
    local function finished(ok, message)
        busy = Music.ImportBusy(id)
        if not IsValid(frame) then
            if message and message ~= "" then notification.AddLegacy(message, ok and NOTIFY_GENERIC or NOTIFY_ERROR, 6) end
            return
        end
        if ok then
            notification.AddLegacy(message, NOTIFY_GENERIC, 6)
            frame:Close()
            return
        end
        say(message, true)
        update_buttons()
    end
    local function copying(name, fraction)
        if not IsValid(frame) then return end
        busy = true
        update_buttons()
        say(LF("mmd_vmd_npc.own_music.copying_fmt", shown_name(name), math.floor(fraction * 100)))
    end
    local function take(name)
        if busy or not name then return end
        copying(name, 0)
        Music.ImportOwn(id, name, finished, function(fraction) copying(name, fraction) end)
    end
    list.OnRowSelected = function(_, _, line)
        chosen = line and line.MusicFile or nil
        update_buttons()
    end
    list.DoDoubleClick = function(_, _, line) take(line and line.MusicFile) end
    use.DoClick = function() take(chosen) end
    refresh.DoClick = function() fill(true) end
    if browse then
        browse.DoClick = function()
            if busy then return end
            say("")
            Music.ChooseOwn(id, finished, function(name) copying(name, 0) end)
        end
    end
    local nextScan = 0
    local frameThink = frame.Think
    frame.Think = function(self)
        if frameThink then frameThink(self) end
        local now = RealTime()
        if now < nextScan then return end
        nextScan = now + 2
        if not busy then fill(false) end
    end
    fill(true)
    nextScan = RealTime() + 2
    if MMDVMDNPC.OwnScale then MMDVMDNPC.OwnScale(frame) end
    return frame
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
    choose:SetTooltip(L("mmd_vmd_npc.own_music.choose_tip"))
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
        if own then
            -- A file played from the music folder has to stay there, which only this line keeps saying.
            local inPlace = inside(string.sub(own.sound, 6), IMPORT_ROOT)
            label:SetText(LF(inPlace and "mmd_vmd_npc.own_music.chosen_in_place_fmt" or "mmd_vmd_npc.own_music.status_own_fmt", shown_name(own.name)))
        else
            label:SetText(L("mmd_vmd_npc.own_music.status_dance"))
        end
        choose:SetEnabled(motionID ~= nil)
        clear:SetEnabled(own ~= nil)
        row:InvalidateLayout()
    end
    -- The music folder's window (Windows' dialog is in it where the importer's file access answers).
    choose.DoClick = function()
        if motionID then Music.OpenImportWindow(motionID) end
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
        state.playedOnce = true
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
    -- The dance's own music, kept so that a choice made while it plays can switch it (refresh_playing).
    local danceSound, danceOffset = tostring(soundPath or ""), tonumber(offset) or 0
    local own
    soundPath, offset, own = Music.ForMotion(motionID, danceSound, danceOffset)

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
        danceSound = danceSound,
        danceOffset = danceOffset,
    }
    MMDVMDNPC.AudioChannels[token] = state
    -- No music for this dance here (none of its own, none of the player's): a record without a channel, which a choice
    -- made while the dance plays fills.
    if tostring(soundPath or "") == "" then
        state.timerName = nil
        return
    end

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

-- After a choice or Use the Dance's Music: the dances of the motion now playing take the music this player now has
-- for it, where the dance is (paused if the dance is). Also when their song has ended, or never opened.
refresh_playing = function(id)
    local switch = {}
    for token, state in pairs(MMDVMDNPC.AudioChannels or {}) do
        if state.danceSound ~= nil and own_id(state.motionID) == id then
            local soundPath, _, own = Music.ForMotion(id, state.danceSound, state.danceOffset)
            -- The player's music counts as changed whatever its path: the same file may have been chosen anew.
            if own or state.own or tostring(soundPath or "") ~= tostring(state.soundPath or "") then
                switch[#switch + 1] = { token, state }
            end
        end
    end
    for _, item in ipairs(switch) do
        local token, state = item[1], item[2]
        play_synced_audio(token, state.danceSound, state.sourceEntIndex, state.danceOffset, state.startTime,
            state.baseVolume, state.motionID)
        local fresh = MMDVMDNPC.AudioChannels[token]
        if fresh then fresh.paused = state.paused end
    end
end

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
            if state.waitingStart then
                -- Paused until after its song was due and resumed before: its first play is still ahead.
                keep_in_place(state, channel, now, gamePaused, longFrame)
            elseif state.playedOnce and not state.paused then
                -- The song is over, the dance may not be: its record stays until the dance ends (the server's stop),
                -- so that music the player chooses meanwhile plays.
                if channel.Stop then channel:Stop() end
                state.channel = nil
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
