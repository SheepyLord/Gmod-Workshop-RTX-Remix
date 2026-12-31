MMDVMDNPC = MMDVMDNPC or {}

MMDVMDNPC.Version = 5
MMDVMDNPC.SupportedVersions = {
    [5] = true,
}

MMDVMDNPC.DataRoot = "mmd_vmd_npc"
MMDVMDNPC.MotionRoot = MMDVMDNPC.DataRoot .. "/motions"
MMDVMDNPC.BuiltRoot = MMDVMDNPC.DataRoot .. "/built"
MMDVMDNPC.SettingsRoot = MMDVMDNPC.DataRoot .. "/settings"
MMDVMDNPC.AudioOffsetPath = MMDVMDNPC.SettingsRoot .. "/audio_offsets.json"
MMDVMDNPC.FlexOverridePath = MMDVMDNPC.SettingsRoot .. "/flex_overrides.json"
MMDVMDNPC.CacheExtension = ".json"
MMDVMDNPC.BuiltFormat = "mmd_vmd_npc_built_v2"

-- R10 PMX binding helpers (kept in this trusted bundled source path).
do
-- Exact PMX identities, overflow controllers and the reviewed semantic fallback (ADR 0089).
local M=MMDVMDNPC
local semantics,cp932
function M.MorphSemantics()
 if not semantics then semantics=util.JSONToTable(file.Read('data_static/mmd_vmd_npc/morph_semantics.json','GAME') or '') or {standard={},aliases={},canonical={}} end
 return semantics
end
-- VMD stores exactly 15 CP932 bytes, ending at the first NUL. Width and case are
-- significant. Never shorten/fold a model name to turn a VMD prefix into a match.
function M.DecodeVMDMorphName(raw)
 if not cp932 then cp932=util.JSONToTable(file.Read('data_static/mmd_vmd_npc/cp932.json','GAME') or '') or {} end
 local out,i={},1
 while i<=math.min(#raw,15) do
  local a=raw:byte(i) if a==0 then break end
  local b=raw:byte(i+1)
  local lead=(a>=0x81 and a<=0x9f) or (a>=0xe0 and a<=0xfc)
  local pair=lead and i<15 and b and b~=0
  -- nanoem's Windows factory uses MultiByteToWideChar(932,0): an invalid
  -- pair consumes both bytes, and an incomplete lead becomes U+30FB.
  out[#out+1]=lead and (pair and cp932[tostring(a*256+b)] or nil) or cp932[tostring(a)] or '・'
  i=i+(pair and 2 or 1)
 end
 return table.concat(out)
end
function M.ModelMorphs(ent)
 return mmdhl and mmdhl.IsMMD and mmdhl.IsMMD(ent) and mmdhl.GetMorphs and mmdhl.GetMorphs(ent) or {}
end
-- Virtual ids use signed 32-bit wire/cache slots and never collide
-- with the model's Source controllers. Keep native names for saved overrides.
function M.MorphControllerID(ent,morph)
 if (morph.native or -1)>=0 then return morph.native end
 local id=(ent:GetFlexNum() or 0)+(morph.mmd or 0)
 return id<=2147483647 and id or nil
end
local function overflow(ent,id)
 local base=ent:GetFlexNum() or 0
 if id<base then return end
 local morph=M.ModelMorphs(ent)[id-base+1]
 if morph and (morph.native or -1)<0 then return morph.mmd end
end
function M.GetModelFlexName(ent,id)
 local morphIndex=overflow(ent,id)
 if morphIndex then local m=M.ModelMorphs(ent)[morphIndex+1] return m.name or m.original or '' end
 return ent:GetFlexName(id) or ''
end
function M.SetModelFlexWeight(ent,id,value)
 local morphIndex=overflow(ent,id)
 if morphIndex then return mmdhl.SetMorphWeight(ent,morphIndex,value) end
 if id>=0 and id<(ent:GetFlexNum() or 0) then ent:SetFlexWeight(id,value) return true end
 return false
end
-- The same for many controllers, list = {id, weight, id, weight, ...} with n numbers: what they belong to is asked for once,
-- not for each (a dance sets its face every tick).
function M.SetModelFlexWeights(ent,list,n)
 local base,morphs=ent:GetFlexNum() or 0,nil
 for at=1,n,2 do
  local id=list[at]
  if id<base then if id>=0 then ent:SetFlexWeight(id,list[at+1]) end
  else
   morphs=morphs or M.ModelMorphs(ent)
   local morph=morphs[id-base+1]
   if morph and (morph.native or -1)<0 then mmdhl.SetMorphWeight(ent,morph.mmd,list[at+1],morphs) end
  end
 end
end
-- The weight SetModelFlexWeight last gave this controller (a dance's start keeps what it does not drive).
function M.GetModelFlexWeight(ent,id)
 local morphIndex=overflow(ent,id)
 if morphIndex then return mmdhl.GetMorphWeight and mmdhl.GetMorphWeight(ent,morphIndex) or 0 end
 if id>=0 and id<(ent:GetFlexNum() or 0) then return ent:GetFlexWeight(id) or 0 end
 return 0
end
function M.ModelFlexList(ent)
 local list,seen={},{}
 for _,m in ipairs(M.ModelMorphs(ent)) do
  local id=M.MorphControllerID(ent,m)
  if id then
   seen[id]=true list[#list+1]={id=id,name=m.name or '',original=m.original or '',morph=m.mmd,overflow=(m.native or -1)<0}
  end
 end
 for id=0,(ent:GetFlexNum() or 0)-1 do if not seen[id] then list[#list+1]={id=id,name=ent:GetFlexName(id) or ''} end end
 table.sort(list,function(a,b) return a.id<b.id end)
 return list
end
function M.ModelFlexLabel(ent,id,name)
 for _,m in ipairs(M.ModelMorphs(ent)) do
  if M.MorphControllerID(ent,m)==id then
   return (m.original or m.name or '')..' ['..(m.name or '')..']'..((m.native or -1)<0 and ' (PMX)' or '')
  end
 end
 return name or M.GetModelFlexName(ent,id)
end
-- Returns nil for ordinary Source models (the existing alias path handles them),
-- a list for PMX models, and the actual resolution reason for diagnostics/tests.
function M.ResolveModelMorph(ent,sourceName,mmdName,index)
 if not index.pmx then return nil end
 local exact=index.original[mmdName]
 if exact then return exact,'name' end
 local data=M.MorphSemantics()
 local standard=data.standard[mmdName] or data.canonical[sourceName]
 if not standard then return {},'unknown meaning' end
 local geometry=mmdhl.GetMorphGeometry and mmdhl.GetMorphGeometry(ent)
 local family=standard.meaning
 local both,left,right={},{},{}
 for _,target in ipairs(index.controllers) do
  local alias=data.standard[target.original] or data.aliases[target.original]
   or data.canonical[target.original] or data.canonical[string.lower(target.original or '')]
  -- Native names can misstate the side or meaning. Only the PMX name's
  -- corpus-checked family is used; its side always comes from this model.
  if alias and alias.meaning==family then
   local shape=geometry and geometry[(target.morph or -1)+1]
   local actual=shape and shape.side or 'unknown'
   if not standard.eye and not standard.sided then actual='both' end
   if actual=='both' then both[#both+1]=target
   elseif actual=='left' then left[#left+1]=target
   elseif actual=='right' then right[#right+1]=target end
  end
 end
 if standard.side=='left' then return left[1] and {left[1]} or {},'meaning' end
 if standard.side=='right' then return right[1] and {right[1]} or {},'meaning' end
 if both[1] then return {both[1]},'meaning' end
 if left[1] and right[1] then return {left[1],right[1]},'meaning pair' end
 return {},'missing bilateral morph'
end

end
-- End R10 PMX binding helpers.
-- Category sentinels: never valid authored category names (authored categories
-- come from the importer's metadata table, plain text). Localized at display
-- time via MMDVMDNPC.CategoryDisplayName.
MMDVMDNPC.CategoryUserImport = "__user_import"
MMDVMDNPC.CategoryAddonOther = "__addon_other"
MMDVMDNPC.VMDFPS = 30
MMDVMDNPC.DefaultFPS = 30
MMDVMDNPC.MinStartDelay = 2
MMDVMDNPC.DefaultStartDelay = 2
-- The last seconds of the start delay blend the dancer from the reference
-- (T-)pose into the dance's first pose instead of snapping there. Shorter than
-- the minimum delay: the first play after a map load stalls while the built
-- animation loads, and that stall should fall on the held T-pose.
MMDVMDNPC.StartTransitionSeconds = 1.5
-- What lowers a dance when "Keep the feet on the ground" is off (sh_ground.lua).
MMDVMDNPC.DefaultPelvisZOffset = -2.5
MMDVMDNPC.DefaultThirdPersonDistance = 120
MMDVMDNPC.DefaultThirdPersonHeight = 24
MMDVMDNPC.DefaultEyeTrackMode = "camera"
MMDVMDNPC.DefaultEyeTrackSmooth = 20
MMDVMDNPC.DefaultEyeTrackBoneMoveBack = 0.10
MMDVMDNPC.DefaultEyeTrackBonePosUD = 0.5
MMDVMDNPC.DefaultEyeTrackBonePosLR = 0.5
MMDVMDNPC.DefaultMusicEnabled = true
MMDVMDNPC.DefaultMusicVolume = 1
MMDVMDNPC.DefaultLoopPlayback = false
MMDVMDNPC.DefaultBuildFramesPerBatch = 32
MMDVMDNPC.MinBuildFramesPerBatch = 1
MMDVMDNPC.MaxBuildFramesPerBatch = 128
MMDVMDNPC.DefaultPlaybackHz = 240
MMDVMDNPC.MinPlaybackHz = 10
MMDVMDNPC.MaxPlaybackHz = 480
MMDVMDNPC.ReferenceFArmAngleThreshold = 20
MMDVMDNPC.ReferenceProbeRightUpperArm = "ValveBiped.Bip01_R_UpperArm"
MMDVMDNPC.ReferenceProbeRightForearm = "ValveBiped.Bip01_R_Forearm"

-- Scene cuts: frames where the dancer jumps to another spot within one frame,
-- as Project Diva and other PV motions move the performer between stage spots
-- at their camera cuts. Playback holds the frame before a cut instead of
-- blending across it (a blend slides the dancer across the stage in 1/30 s),
-- and announces the jump through the networked counter PoseCutNW2 and the
-- client hook MMDVMDNPCPoseCut(ent, seconds), so hair and cloth physics such
-- as Model Hotloader's carry their state across instead of being dragged.
-- The rule is the importer's (tools/vmd_baker.py detect_pose_cuts), applied to
-- the built frames so motions imported before it get their cuts too: a pelvis
-- step above CutMinStep Source units and CutRatio times the median step of the
-- CutNeighbours frames on either side. Change both together.
MMDVMDNPC.CutMinStep = 8
MMDVMDNPC.CutRatio = 4
MMDVMDNPC.CutNeighbours = 3
MMDVMDNPC.PoseCutNW2 = "MMDVMDNPCPoseCut"

-- A built frame in memory: its bones are one list of numbers, {bone, pitch, yaw, roll, x, y, z, bone, ...}, and its flexes
-- another, {flex, weight, flex, ...}. The file has a list for each bone of each frame: 540,000 tables and 69 MB for a dance
-- of three and a half minutes, which Lua's collector went through in every cycle (the native loader's ADR 0516).
-- bonesOnly: for whoever never reads the flexes.
MMDVMDNPC.FrameBone = 7
MMDVMDNPC.FrameFlex = 2
function MMDVMDNPC.FlattenFrame(frame, bonesOnly)
    if not istable(frame) then return frame end
    for _, field in ipairs({ "bones", "flexes" }) do
        local rows, width = frame[field], field == "bones" and 7 or 2
        if not istable(rows) or istable(rows[1]) or rows[1] == nil then
            local list, n = {}, 0
            for _, row in ipairs(istable(rows) and not (bonesOnly and field == "flexes") and rows or {}) do
                list[n + 1] = tonumber(row[1]) or -1
                for k = 2, width do list[n + k] = row[k] or 0 end
                n = n + width
            end
            -- (A list grows by doubling; a copy has the room it needs and no more, a quarter less.)
            frame[field] = n > 0 and n < 4000 and { unpack(list, 1, n) } or list
        end
    end
    return frame
end

local pelvisCache = setmetatable({}, { __mode = "k" })
local poseCutCache = setmetatable({}, { __mode = "k" })
local travelCache = setmetatable({}, { __mode = "k" })

-- Long work of the server that is spread over its ticks: how long a piece of it may go on now, `ratio` times as long as
-- everything else has taken since the last one, at most `most` seconds, or nil. After a long frame the game makes up for the
-- ticks it missed, all in the next one: a few milliseconds in each of them made that frame longer still, up to a second and
-- several in a row, at a dance's start on a busy computer. Every such work asks here and calls WorkDone after each piece.
do
    local tick, rest, ended = -1, 0, 0
    function MMDVMDNPC.WorkSeconds(ratio, most)
        local now = engine.TickCount()
        if now ~= tick then tick, rest = now, SysTime() - ended end
        local seconds = math.min(rest * ratio, most)
        return seconds >= 0.001 and seconds or nil
    end
    function MMDVMDNPC.WorkDone() ended = SysTime() end
end

-- Pelvis position per built frame ({x, y, z} arrays like built.frames, Source
-- units in the dancer's start frame): x and y are the dance's horizontal
-- travel, z its height. Cached per built table.
local function built_pelvis(built, pelvisBone)
    local cached = pelvisCache[built]
    if cached and cached.bone == pelvisBone then return cached end
    -- (On the server a built dance may still be reading its frames, sv_cache.lua; whoever asks needs them all.)
    if MMDVMDNPC.BuiltLoaders and MMDVMDNPC.BuiltLoaders[built] then MMDVMDNPC.LoadBuiltFrames(built, math.huge) end

    local xs, ys, zs, slot = {}, {}, {}, nil
    for index, frame in ipairs(built.frames or {}) do
        local bones = istable(frame) and frame.bones or {}
        local at = slot and bones[slot] == pelvisBone and slot or nil
        if not at then
            for k = 1, #bones, 7 do
                if bones[k] == pelvisBone then
                    slot, at = k, k
                    break
                end
            end
        end
        xs[index] = at and bones[at + 4] or 0
        ys[index] = at and bones[at + 5] or 0
        zs[index] = at and bones[at + 6] or 0
    end
    cached = { bone = pelvisBone, x = xs, y = ys, z = zs }
    pelvisCache[built] = cached
    return cached
end

-- Set of the absolute frames that start after a cut, for a built animation
-- whose pelvis is pelvisBone; cached per built table.
function MMDVMDNPC.BuiltPoseCuts(built, pelvisBone)
    if not istable(built) or not isnumber(pelvisBone) or pelvisBone < 0 then return {} end
    local cached = poseCutCache[built]
    if cached and cached.bone == pelvisBone then return cached.cuts end

    local pelvis = built_pelvis(built, pelvisBone)
    local xs, ys, zs, steps = pelvis.x, pelvis.y, pelvis.z, {}
    for index = 1, #xs do
        steps[index] = index > 1 and math.sqrt((xs[index] - xs[index - 1]) ^ 2 + (ys[index] - ys[index - 1]) ^ 2 + (zs[index] - zs[index - 1]) ^ 2) or 0
    end

    local cuts, first, span, around = {}, math.floor(tonumber(built.frame_start) or 0), MMDVMDNPC.CutNeighbours, {}
    for index = 2, #steps do
        local step = steps[index]
        if step > MMDVMDNPC.CutMinStep then
            -- Frames past either end count as still, as in the importer.
            for k = 1, span do
                around[k] = steps[index - k] or 0
                around[span + k] = steps[index + k] or 0
            end
            table.sort(around)
            local median = (around[span] + around[span + 1]) * 0.5
            if step > MMDVMDNPC.CutRatio * median then cuts[first + index - 1] = true end
        end
    end
    poseCutCache[built] = { bone = pelvisBone, cuts = cuts }
    return cuts
end

-- Playback options that reshape the dancer's horizontal travel (heights stay
-- as built; the importer's "Unify ground height" cancels stage heights). They
-- all work around the spot where the character stood when the dance was
-- started (the origin of the built travel), not the dance's first frame,
-- which a stage-placed motion can put far across its stage:
--   stage jumps kept, percent: 100 keeps each jump to another spot as
--     authored (the one from that spot to the first frame's, then each scene
--     cut's), 0 removes them so the dance goes on where the character stood,
--     values between shorten them;
--   movement range, percent: shrinks the remaining travel around that spot
--     (0 dances on it);
--   movement limit, Source units: a soft bound on the distance from that
--     spot (0 = none), eased in like tanh rather than stopping at a wall.
-- Range and limit act on the dance's path, a moving average over about a
-- second (TravelPathHalfWindow frames either side, never across a cut), not
-- on the hip sway around it: scaling the sway too stiffens the dance and
-- slides the feet even when the dancer stays in place.
MMDVMDNPC.DefaultStageJumps = 100
MMDVMDNPC.DefaultMovementScale = 100
MMDVMDNPC.DefaultMovementLimit = 0
MMDVMDNPC.MaxMovementLimit = 2000
MMDVMDNPC.TravelPathHalfWindow = 15

-- Centred moving average of values[from..to] into out[from..to], the window
-- shortened at the ends of the stretch.
local function smooth_stretch(values, from, to, half, out)
    local prefix = { [from - 1] = 0 }
    for i = from, to do prefix[i] = prefix[i - 1] + values[i] end
    for i = from, to do
        local a, b = math.max(from, i - half), math.min(to, i + half)
        out[i] = (prefix[b] - prefix[a - 1]) / (b - a + 1)
    end
end

function MMDVMDNPC.NormalizeTravelSettings(stageJumps, movementScale, movementLimit)
    return math.Clamp(tonumber(stageJumps) or MMDVMDNPC.DefaultStageJumps, 0, 100),
        math.Clamp(tonumber(movementScale) or MMDVMDNPC.DefaultMovementScale, 0, 100),
        math.Clamp(tonumber(movementLimit) or MMDVMDNPC.DefaultMovementLimit, 0, MMDVMDNPC.MaxMovementLimit)
end

-- The pelvis horizontal travel per built frame under those options, as
-- {x = {...}, y = {...}} indexed like built.frames, to use instead of each
-- frame's own x and y; nil when the options leave the travel as built.
-- Cached per built table and options.
function MMDVMDNPC.BuiltTravel(built, pelvisBone, stageJumps, movementScale, movementLimit)
    if not istable(built) or not isnumber(pelvisBone) or pelvisBone < 0 then return nil end
    stageJumps, movementScale, movementLimit = MMDVMDNPC.NormalizeTravelSettings(stageJumps, movementScale, movementLimit)
    if stageJumps >= 100 and movementScale >= 100 and movementLimit <= 0 then return nil end
    local key = table.concat({ pelvisBone, stageJumps, movementScale, movementLimit }, "|")
    local cached = travelCache[built]
    if cached and cached.key == key then return cached.travel end

    local pelvis = built_pelvis(built, pelvisBone)
    local xs, ys = pelvis.x, pelvis.y
    local n = #xs
    if n <= 0 then return nil end
    local cuts = MMDVMDNPC.BuiltPoseCuts(built, pelvisBone)
    local first = math.floor(tonumber(built.frame_start) or 0)
    local dropped, scale, limit = 1 - stageJumps / 100, movementScale / 100, movementLimit

    -- The travel with each jump shortened by `dropped`: the one from where the
    -- character stood to the first frame's spot, then each cut's.
    local rx, ry, removedX, removedY = {}, {}, dropped * xs[1], dropped * ys[1]
    for index = 1, n do
        if index > 1 and cuts[first + index - 1] then
            removedX = removedX + dropped * (xs[index] - xs[index - 1])
            removedY = removedY + dropped * (ys[index] - ys[index - 1])
        end
        rx[index], ry[index] = xs[index] - removedX, ys[index] - removedY
    end
    -- Its path, smoothed within each stretch between cuts so a jump that is
    -- kept stays a jump instead of turning into a glide.
    local px, py = rx, ry
    if scale < 1 or limit > 0 then
        px, py = {}, {}
        local from = 1
        for index = 2, n + 1 do
            if index > n or cuts[first + index - 1] then
                smooth_stretch(rx, from, index - 1, MMDVMDNPC.TravelPathHalfWindow, px)
                smooth_stretch(ry, from, index - 1, MMDVMDNPC.TravelPathHalfWindow, py)
                from = index
            end
        end
    end

    -- Range and limit act around where the character stood, the travel's origin.
    local outX, outY = {}, {}
    for index = 1, n do
        local dx = px[index] * scale
        local dy = py[index] * scale
        if limit > 0 then
            local distance = math.sqrt(dx * dx + dy * dy)
            if distance > 1e-6 then
                -- tanh, written out: LuaJIT has math.tanh, Lua 5.3+ does not.
                local e = math.exp(-2 * distance / limit)
                local bounded = limit * (1 - e) / (1 + e)
                dx, dy = dx * bounded / distance, dy * bounded / distance
            end
        end
        -- The sway around the path is kept as built.
        outX[index] = dx + rx[index] - px[index]
        outY[index] = dy + ry[index] - py[index]
    end
    local travel = { x = outX, y = outY }
    travelCache[built] = { key = key, travel = travel }
    return travel
end

-- What those options move the dancer by, per frame: (adjusted - built) travel
-- in the dance's start frame, as compact keys {frame, dx, dy} (absolute frames)
-- that linear interpolation reproduces within `tolerance` Source units, with
-- the two frames around each jump kept so a sampler can hold across it. The
-- imported camera adds it so it keeps framing the dancer. nil when no travel.
function MMDVMDNPC.BuiltTravelShiftKeys(built, pelvisBone, travel, tolerance)
    if not istable(travel) then return nil end
    local pelvis = built_pelvis(built, pelvisBone)
    local n = math.min(#pelvis.x, #travel.x)
    if n <= 0 then return nil end
    local first = math.floor(tonumber(built.frame_start) or 0)
    local sx, sy = {}, {}
    for index = 1, n do
        sx[index], sy[index] = travel.x[index] - pelvis.x[index], travel.y[index] - pelvis.y[index]
    end
    tolerance = math.max(0.01, tonumber(tolerance) or 0.5)
    local maxSpan = 60
    local keys = { { first, sx[1], sy[1] } }
    local anchor = 1
    for index = 3, n do
        local fits = index - anchor <= maxSpan
        if fits then
            for i = anchor + 1, index - 1 do
                local t = (i - anchor) / (index - anchor)
                local ex = sx[anchor] + (sx[index] - sx[anchor]) * t - sx[i]
                local ey = sy[anchor] + (sy[index] - sy[anchor]) * t - sy[i]
                if ex * ex + ey * ey > tolerance * tolerance then
                    fits = false
                    break
                end
            end
        end
        if not fits then
            anchor = index - 1
            keys[#keys + 1] = { first + anchor - 1, sx[anchor], sy[anchor] }
        end
    end
    if n > 1 then keys[#keys + 1] = { first + n - 1, sx[n], sy[n] } end
    return keys
end

-- The way a built dance takes the dancer, for the imported camera when it goes
-- round a dancer of another size than the one it was made for (sh_ground.lua,
-- CameraFit): x and y the travel over the floor without the sway around it, z
-- the pelvis height as built, level how high the floor is that it dances on (a
-- stage; a jump is none). Indexed like built.frames; nil without frames.
-- Cached per built table.
do
    local pathCache = setmetatable({}, { __mode = "k" })

    function MMDVMDNPC.BuiltTravelPath(built, pelvisBone)
        if not istable(built) or not isnumber(pelvisBone) or pelvisBone < 0 then return nil end
        local cached = pathCache[built]
        if cached and cached.bone == pelvisBone then return cached end

        local pelvis = built_pelvis(built, pelvisBone)
        local n = #pelvis.x
        if n <= 0 then return nil end
        local cuts = MMDVMDNPC.BuiltPoseCuts(built, pelvisBone)
        local first, half = math.floor(tonumber(built.frame_start) or 0), MMDVMDNPC.TravelPathHalfWindow
        local path = { bone = pelvisBone, x = {}, y = {}, z = pelvis.z, level = {} }
        local from, low = 1, {}
        for index = 2, n + 1 do
            if index > n or cuts[first + index - 1] then
                local to = index - 1
                smooth_stretch(pelvis.x, from, to, half, path.x)
                smooth_stretch(pelvis.y, from, to, half, path.y)
                for i = from, to do
                    local least = math.huge
                    for k = math.max(from, i - half), math.min(to, i + half) do least = math.min(least, pelvis.z[k]) end
                    low[i] = math.max(0, least)
                end
                smooth_stretch(low, from, to, half, path.level)
                from = index
            end
        end
        pathCache[built] = path
        return path
    end
end

-- The bone rotation Angle(p, y, r) cut to `share` (0..1) of its turn about the
-- same axis, as p, y, r: the shortest way from no rotation (the reference
-- pose) to it. Lerping the three angles instead swings limbs through detours
-- on the large turns between a T-pose and a dance pose. The engine converts
-- both ways, so the result reads like any other bone manipulation angle.
do
    local turnMatrix, turnAngle

    function MMDVMDNPC.PartialRotation(p, y, r, share)
        share = math.Clamp(tonumber(share) or 1, 0, 1)
        turnMatrix = turnMatrix or Matrix()
        turnAngle = turnAngle or Angle(0, 0, 0)
        turnAngle.p, turnAngle.y, turnAngle.r = p, y, r
        turnMatrix:SetAngles(turnAngle)
        local m11, m12, m13 = turnMatrix:GetField(1, 1), turnMatrix:GetField(1, 2), turnMatrix:GetField(1, 3)
        local m21, m22, m23 = turnMatrix:GetField(2, 1), turnMatrix:GetField(2, 2), turnMatrix:GetField(2, 3)
        local m31, m32, m33 = turnMatrix:GetField(3, 1), turnMatrix:GetField(3, 2), turnMatrix:GetField(3, 3)
        -- The axis from the antisymmetric part (2 sin(angle) long); near a half
        -- turn, where that vanishes, from the diagonal, signed by the symmetric
        -- part and then by whatever the antisymmetric part still says.
        local ax, ay, az = m32 - m23, m13 - m31, m21 - m12
        local cosine = math.Clamp((m11 + m22 + m33 - 1) * 0.5, -1, 1)
        local sine = 0.5 * math.sqrt(ax * ax + ay * ay + az * az)
        -- atan2 keeps the angle exact near no turn and a half turn, where acos
        -- of the float matrix's trace is off by thousandths of a radian.
        local angle = math.atan2(sine, cosine)
        if angle < 1e-6 then return p * share, y * share, r * share end
        if sine < 1e-3 then
            local rx, ry, rz = ax, ay, az
            local spread = 1 - cosine
            ax = math.sqrt(math.max(0, (m11 - cosine) / spread))
            ay = math.sqrt(math.max(0, (m22 - cosine) / spread))
            az = math.sqrt(math.max(0, (m33 - cosine) / spread))
            if ax >= ay and ax >= az then
                if m12 + m21 < 0 then ay = -ay end
                if m13 + m31 < 0 then az = -az end
            elseif ay >= az then
                if m12 + m21 < 0 then ax = -ax end
                if m23 + m32 < 0 then az = -az end
            else
                if m13 + m31 < 0 then ax = -ax end
                if m23 + m32 < 0 then ay = -ay end
            end
            if ax * rx + ay * ry + az * rz < 0 then ax, ay, az = -ax, -ay, -az end
        end
        local length = math.sqrt(ax * ax + ay * ay + az * az)
        if length < 1e-9 then return p * share, y * share, r * share end
        ax, ay, az = ax / length, ay / length, az / length

        -- Rodrigues' rotation by the shortened turn.
        local turn = angle * share
        local c, s = math.cos(turn), math.sin(turn)
        local t = 1 - c
        turnMatrix:SetField(1, 1, t * ax * ax + c)
        turnMatrix:SetField(1, 2, t * ax * ay - s * az)
        turnMatrix:SetField(1, 3, t * ax * az + s * ay)
        turnMatrix:SetField(2, 1, t * ax * ay + s * az)
        turnMatrix:SetField(2, 2, t * ay * ay + c)
        turnMatrix:SetField(2, 3, t * ay * az - s * ax)
        turnMatrix:SetField(3, 1, t * ax * az - s * ay)
        turnMatrix:SetField(3, 2, t * ay * az + s * ax)
        turnMatrix:SetField(3, 3, t * az * az + c)
        local result = turnMatrix:GetAngles()
        return result.p, result.y, result.r
    end
end

MMDVMDNPC.ForwardReferenceSequenceNames = {
    "Referencef",
    "referencef",
    "ReferenceF",
    "referenceF",
}

MMDVMDNPC.ReferenceSequenceCandidates = {
    {
        basis = "reference",
        names = { "Reference", "reference", "Ref", "ref" },
    },
    {
        basis = "idlenoise",
        names = { "Idlenoise", "idlenoise", "IdleNoise", "idle_noise" },
    },
    -- Stock HL2 NPC models (Alyx, Barney, Kleiner, Eli, Mossman, Breen, the Monk, the G-Man,
    -- Metrocops, Combine soldiers) have no Reference sequence. Their "ragdoll" sequence is the
    -- model's bind pose, the pose a Reference holds, so it stands in for one.
    {
        basis = "reference",
        names = { "ragdoll", "Ragdoll" },
        extra = { exactOnly = true, stockReference = true },
    },
    {
        basis = "reference",
        names = { "idle_all_01", "Idle_All_01", "idle", "Idle01" },
    },
}

MMDVMDNPC.RequiredReferenceSequenceNames = {
    "Reference",
    "reference",
}

-- A model with neither Reference nor Idlenoise may build from its ragdoll sequence (above).
MMDVMDNPC.StockReferenceSequenceNames = { "ragdoll", "Ragdoll" }
MMDVMDNPC.IdlenoiseSequenceNames = { "Idlenoise", "idlenoise", "IdleNoise", "idle_noise" }

local function setup_reference_bones_now(ent)
    if not IsValid(ent) then return end
    if ent.InvalidateBoneCache then ent:InvalidateBoneCache() end
    if ent.SetupBones then ent:SetupBones() end
end

local function exact_sequence_lookup(ent, requestedName)
    if not IsValid(ent) or not requestedName then return nil end

    local requested = tostring(requestedName)
    local requestedLower = string.lower(requested)
    local caseInsensitiveMatch

    if ent.GetSequenceCount and ent.GetSequenceName then
        local okCount, count = pcall(ent.GetSequenceCount, ent)
        count = okCount and tonumber(count) or nil
        if count and count > 0 then
            for seq = 0, count - 1 do
                local okName, sequenceName = pcall(ent.GetSequenceName, ent, seq)
                sequenceName = okName and tostring(sequenceName or "") or ""
                if sequenceName == requested then
                    return seq, sequenceName, true
                elseif sequenceName ~= "" and not caseInsensitiveMatch and string.lower(sequenceName) == requestedLower then
                    caseInsensitiveMatch = { seq = seq, name = sequenceName }
                end
            end
        end

        if caseInsensitiveMatch then
            return caseInsensitiveMatch.seq, caseInsensitiveMatch.name, true
        end

        if count then
            return nil, nil, true
        end
    end

    return nil, nil, false
end

local function lookup_sequence_info_from_names(ent, names, basis, extra)
    if not IsValid(ent) or not ent.LookupSequence then return nil end

    for _, name in ipairs(names or {}) do
        local seq, exactName, exactEnumerationAvailable = exact_sequence_lookup(ent, name)
        if not seq and not (istable(extra) and extra.exactOnly == true and exactEnumerationAvailable) then
            seq = ent:LookupSequence(name)
        end
        if seq and seq >= 0 then
            local actualName = exactName or name
            if not exactName and ent.GetSequenceName then
                local ok, sequenceName = pcall(ent.GetSequenceName, ent, seq)
                if ok and sequenceName and sequenceName ~= "" then actualName = sequenceName end
            end
            local info = {
                seq = seq,
                name = actualName,
                displayName = name,
                lookupName = name,
                actualName = actualName,
                basis = basis or "reference",
            }
            if istable(extra) then
                for key, value in pairs(extra) do
                    if key ~= "exactOnly" then
                        info[key] = value
                    end
                end
            end
            return info
        end
    end

    return nil
end

local function set_sequence_for_reference_probe(ent, seq)
    if not IsValid(ent) or not seq or seq < 0 then return false end

    if ent.SetSequence then ent:SetSequence(seq) end
    if ent.ResetSequence then
        ent:ResetSequence(seq)
    end
    if ent.ResetSequenceInfo then ent:ResetSequenceInfo() end
    if ent.SetCycle then ent:SetCycle(0) end
    if ent.SetPlaybackRate then ent:SetPlaybackRate(0) end
    if ent.SetIK then ent:SetIK(false) end
    if ent.FrameAdvance then ent:FrameAdvance(0) end
    setup_reference_bones_now(ent)
    return true
end

local function bone_world_position_for_reference_probe(ent, bone)
    local matrix = ent.GetBoneMatrix and ent:GetBoneMatrix(bone) or nil
    if matrix then return matrix:GetTranslation() end

    if ent.GetBonePosition then
        local pos = ent:GetBonePosition(bone)
        if pos then return pos end
    end

    return nil
end

local function reference_probe_angle_for_sequence(ent, seq)
    if not IsValid(ent) or not ent.LookupBone or not seq or seq < 0 then return nil end

    local previousSeq = ent.GetSequence and ent:GetSequence() or nil
    local previousCycle = ent.GetCycle and ent:GetCycle() or nil
    set_sequence_for_reference_probe(ent, seq)

    local upperArm = ent:LookupBone(MMDVMDNPC.ReferenceProbeRightUpperArm)
    local forearm = ent:LookupBone(MMDVMDNPC.ReferenceProbeRightForearm)
    local angle = nil

    if upperArm and upperArm >= 0 and forearm and forearm >= 0 then
        local upperPos = bone_world_position_for_reference_probe(ent, upperArm)
        local forearmPos = bone_world_position_for_reference_probe(ent, forearm)
        if upperPos and forearmPos then
            local armVector = forearmPos - upperPos
            if armVector:LengthSqr() > 0.000001 then
                armVector:Normalize()
                local modelNegZ = (ent.GetUp and ent:GetUp() or Vector(0, 0, 1)) * -1
                if modelNegZ:LengthSqr() <= 0.000001 then modelNegZ = Vector(0, 0, -1) end
                modelNegZ:Normalize()

                angle = math.deg(math.acos(math.Clamp(armVector:Dot(modelNegZ), -1, 1)))
            end
        end
    end

    if previousSeq and previousSeq >= 0 then
        set_sequence_for_reference_probe(ent, previousSeq)
        if previousCycle and ent.SetCycle then ent:SetCycle(previousCycle) end
        setup_reference_bones_now(ent)
    end

    return angle
end

-- An Idlenoise basis turns the model a quarter (+Y front, +X left). Half-Life 2's characters (Alyx,
-- Barney, the citizens...) also have an idlenoise sequence: a delta layer (STUDIO_DELTA in its flags)
-- added on top of another, with no pose of its own, so no basis. Such a model builds from its ragdoll
-- sequence. Read from the sequence's flags, never by posing the model: a client-side copy keeps the
-- pose of its first bone set-up for a while.
local STUDIO_DELTA = 0x0004
local function idlenoise_is_basis(ent, seq)
    if not IsValid(ent) or not seq or seq < 0 or not ent.GetSequenceInfo then return true end
    local ok, info = pcall(ent.GetSequenceInfo, ent, seq)
    if not ok or not istable(info) or type(info.flags) ~= "number" then return true end
    return bit.band(info.flags, STUDIO_DELTA) == 0
end

function MMDVMDNPC.ReferenceSequenceNeedsReferenceF(ent, referenceInfo)
    if not istable(referenceInfo) or tostring(referenceInfo.basis or "") ~= "reference" then return false, nil end
    local angle = reference_probe_angle_for_sequence(ent, referenceInfo.seq)
    if not angle then return false, nil end
    return angle < (MMDVMDNPC.ReferenceFArmAngleThreshold or 20), angle
end

function MMDVMDNPC.ResolveAdaptiveReferenceSequenceInfo(ent, referenceInfo, required)
    if not istable(referenceInfo) then return nil end

    local needsReferenceF, angle = MMDVMDNPC.ReferenceSequenceNeedsReferenceF(ent, referenceInfo)
    referenceInfo.armAxisAngle = angle
    referenceInfo.referenceProbeArmAxisAngle = angle
    if not needsReferenceF then return referenceInfo end

    local forwardInfo = lookup_sequence_info_from_names(ent, MMDVMDNPC.ForwardReferenceSequenceNames, "reference", {
        required = required == true,
        exactOnly = true,
        adaptiveReference = true,
        fallbackFrom = referenceInfo.name or referenceInfo.lookupName or "Reference",
        fallbackFromDisplayName = referenceInfo.displayName or referenceInfo.lookupName or referenceInfo.name or "Reference",
        fallbackFromSeq = referenceInfo.seq or -1,
        armAxisAngle = angle,
        referenceProbeArmAxisAngle = angle,
    })
    if forwardInfo then return forwardInfo end

    -- No Referencef: the arms hang nearly straight down (stock HL2 citizens hold them 10 to 13
    -- degrees from vertical). The build re-inclines the upper arms to the standard A-pose
    -- (cl_menu.lua arm_reference_corrections), as it does for every other non-standard arm pose.
    referenceInfo.armsDown = true
    return referenceInfo
end

function MMDVMDNPC.LookupRequiredReferenceSequenceInfo(ent)
    local info = lookup_sequence_info_from_names(ent, MMDVMDNPC.RequiredReferenceSequenceNames, "reference", { required = true, exactOnly = true })
    if not info then
        local idlenoise = lookup_sequence_info_from_names(ent, MMDVMDNPC.IdlenoiseSequenceNames, "idlenoise")
        if not idlenoise or not idlenoise_is_basis(ent, idlenoise.seq) then
            info = lookup_sequence_info_from_names(ent, MMDVMDNPC.StockReferenceSequenceNames, "reference",
                { required = true, exactOnly = true, stockReference = true })
        end
    end
    if not info then return nil end
    return MMDVMDNPC.ResolveAdaptiveReferenceSequenceInfo(ent, info, true)
end

function MMDVMDNPC.LookupReferenceSequenceInfo(ent)
    if not IsValid(ent) or not ent.LookupSequence then return nil end

    for _, candidate in ipairs(MMDVMDNPC.ReferenceSequenceCandidates or {}) do
        local info = lookup_sequence_info_from_names(ent, candidate.names, candidate.basis or "reference", candidate.extra)
        if info and info.basis == "idlenoise" and not idlenoise_is_basis(ent, info.seq) then info = nil end
        if info then
            local resolved, err = MMDVMDNPC.ResolveAdaptiveReferenceSequenceInfo(ent, info, false)
            if resolved or err then return resolved, err end
        end
    end

    local idleSeq = ent.SelectWeightedSequence and ent:SelectWeightedSequence(ACT_IDLE) or -1
    if idleSeq and idleSeq >= 0 then
        local actualName = "ACT_IDLE"
        if ent.GetSequenceName then
            local ok, sequenceName = pcall(ent.GetSequenceName, ent, idleSeq)
            if ok and sequenceName and sequenceName ~= "" then actualName = sequenceName end
        end
        return {
            seq = idleSeq,
            name = actualName,
            displayName = actualName,
            lookupName = "ACT_IDLE",
            actualName = actualName,
            basis = "reference",
        }
    end

    local currentSeq = ent.GetSequence and (ent:GetSequence() or 0) or 0
    local currentName = "current"
    if ent.GetSequenceName then
        local ok, sequenceName = pcall(ent.GetSequenceName, ent, currentSeq)
        if ok and sequenceName and sequenceName ~= "" then currentName = sequenceName end
    end
    return {
        seq = currentSeq,
        name = currentName,
        displayName = currentName,
        lookupName = "current",
        actualName = currentName,
        basis = "reference",
    }
end

function MMDVMDNPC.LookupReferenceSequence(ent)
    local info = MMDVMDNPC.LookupReferenceSequenceInfo(ent)
    return info and info.seq or -1
end

function MMDVMDNPC.ReferenceSequenceDisplayName(info)
    if not istable(info) then return "" end
    return tostring(info.displayName or info.lookupName or info.name or "")
end

function MMDVMDNPC.ReferenceSequenceAxisText(info)
    local basis = istable(info) and tostring(info.basis or "") or tostring(info or "")
    if basis == "idlenoise" then
        return "Idlenoise axes: +Y front, +X left, +Z up"
    end
    return "Reference axes: +X front, -Y left, +Z up"
end

MMDVMDNPC.I18N = MMDVMDNPC.I18N or {}
-- The phrases, one file a language (mmd_vmd_npc/i18n/), in this order: a server sends no client Lua file over
-- 64 KB compressed, so a player whose copy differs from the server's could not get this file whole (native
-- loader, ADR 0418). The languages after English merge over it.
local function phrases(language)
    local path = "mmd_vmd_npc/i18n/" .. language .. ".lua"
    if SERVER then AddCSLuaFile(path) end
    include(path)
end
phrases("en")

local function merge_i18n(overrides)
    local merged = {}
    for key, text in pairs(MMDVMDNPC.I18N.en or {}) do
        merged[key] = text
    end
    for key, text in pairs(overrides or {}) do
        merged[key] = text
    end
    return merged
end

MMDVMDNPC.MergeI18N = merge_i18n
phrases("zh")
phrases("ja")
phrases("ko")
phrases("fr")
phrases("ru")
phrases("ar")
phrases("es")
phrases("zh-tw")
MMDVMDNPC.MergeI18N = nil

-- Localized states and notices used by the motion wheel.
MMDVMDNPC.I18N["en"]["mmd_vmd_npc.camera.state_on"] = "ON"
MMDVMDNPC.I18N["en"]["mmd_vmd_npc.camera.state_off"] = "OFF"
MMDVMDNPC.I18N["en"]["mmd_vmd_npc.camera.mode_dynamic"] = "Dynamic"
MMDVMDNPC.I18N["en"]["mmd_vmd_npc.camera.mode_static"] = "Static"
MMDVMDNPC.I18N["en"]["mmd_vmd_npc.camera.mode_notice"] = "Camera: %s"
MMDVMDNPC.I18N["zh"]["mmd_vmd_npc.camera.state_on"] = "开启"
MMDVMDNPC.I18N["zh"]["mmd_vmd_npc.camera.state_off"] = "关闭"
MMDVMDNPC.I18N["zh"]["mmd_vmd_npc.camera.mode_dynamic"] = "动态"
MMDVMDNPC.I18N["zh"]["mmd_vmd_npc.camera.mode_static"] = "静态"
MMDVMDNPC.I18N["zh"]["mmd_vmd_npc.camera.mode_notice"] = "镜头：%s"
MMDVMDNPC.I18N["zh-tw"]["mmd_vmd_npc.camera.state_on"] = "開啟"
MMDVMDNPC.I18N["zh-tw"]["mmd_vmd_npc.camera.state_off"] = "關閉"
MMDVMDNPC.I18N["zh-tw"]["mmd_vmd_npc.camera.mode_dynamic"] = "動態"
MMDVMDNPC.I18N["zh-tw"]["mmd_vmd_npc.camera.mode_static"] = "靜態"
MMDVMDNPC.I18N["zh-tw"]["mmd_vmd_npc.camera.mode_notice"] = "鏡頭：%s"
MMDVMDNPC.I18N["ja"]["mmd_vmd_npc.camera.state_on"] = "オン"
MMDVMDNPC.I18N["ja"]["mmd_vmd_npc.camera.state_off"] = "オフ"
MMDVMDNPC.I18N["ja"]["mmd_vmd_npc.camera.mode_dynamic"] = "動的"
MMDVMDNPC.I18N["ja"]["mmd_vmd_npc.camera.mode_static"] = "固定"
MMDVMDNPC.I18N["ja"]["mmd_vmd_npc.camera.mode_notice"] = "カメラ: %s"
MMDVMDNPC.I18N["ko"]["mmd_vmd_npc.camera.state_on"] = "켜짐"
MMDVMDNPC.I18N["ko"]["mmd_vmd_npc.camera.state_off"] = "꺼짐"
MMDVMDNPC.I18N["ko"]["mmd_vmd_npc.camera.mode_dynamic"] = "동적"
MMDVMDNPC.I18N["ko"]["mmd_vmd_npc.camera.mode_static"] = "고정"
MMDVMDNPC.I18N["ko"]["mmd_vmd_npc.camera.mode_notice"] = "카메라: %s"
MMDVMDNPC.I18N["fr"]["mmd_vmd_npc.camera.state_on"] = "ACTIVÉ"
MMDVMDNPC.I18N["fr"]["mmd_vmd_npc.camera.state_off"] = "DÉSACTIVÉ"
MMDVMDNPC.I18N["fr"]["mmd_vmd_npc.camera.mode_dynamic"] = "Dynamique"
MMDVMDNPC.I18N["fr"]["mmd_vmd_npc.camera.mode_static"] = "Fixe"
MMDVMDNPC.I18N["fr"]["mmd_vmd_npc.camera.mode_notice"] = "Caméra : %s"
MMDVMDNPC.I18N["ru"]["mmd_vmd_npc.camera.state_on"] = "ВКЛ."
MMDVMDNPC.I18N["ru"]["mmd_vmd_npc.camera.state_off"] = "ВЫКЛ."
MMDVMDNPC.I18N["ru"]["mmd_vmd_npc.camera.mode_dynamic"] = "Динамическая"
MMDVMDNPC.I18N["ru"]["mmd_vmd_npc.camera.mode_static"] = "Статическая"
MMDVMDNPC.I18N["ru"]["mmd_vmd_npc.camera.mode_notice"] = "Камера: %s"
MMDVMDNPC.I18N["es"]["mmd_vmd_npc.camera.state_on"] = "ACTIVADO"
MMDVMDNPC.I18N["es"]["mmd_vmd_npc.camera.state_off"] = "DESACTIVADO"
MMDVMDNPC.I18N["es"]["mmd_vmd_npc.camera.mode_dynamic"] = "Dinámica"
MMDVMDNPC.I18N["es"]["mmd_vmd_npc.camera.mode_static"] = "Fija"
MMDVMDNPC.I18N["es"]["mmd_vmd_npc.camera.mode_notice"] = "Cámara: %s"
MMDVMDNPC.I18N["ar"]["mmd_vmd_npc.camera.state_on"] = "مفعّل"
MMDVMDNPC.I18N["ar"]["mmd_vmd_npc.camera.state_off"] = "معطّل"
MMDVMDNPC.I18N["ar"]["mmd_vmd_npc.camera.mode_dynamic"] = "متحركة"
MMDVMDNPC.I18N["ar"]["mmd_vmd_npc.camera.mode_static"] = "ثابتة"
MMDVMDNPC.I18N["ar"]["mmd_vmd_npc.camera.mode_notice"] = "الكاميرا: %s"

-- The user's requests of 2026-11-14: keep expressions, ragdoll collision, the debug window's timeline.
do
    local phrases = {
        en = {
            ["mmd_vmd_npc.ui.keep_flexes"] = "Keep expressions the motion does not animate",
            ["mmd_vmd_npc.ui.keep_flexes_help"] = "Off: a dance first sets every flex (expression) of the character to zero. On: a dance sets only the flexes its motion animates and gives them back their earlier values when it stops; selecting a character and the debug window leave its other flexes as they are.",
            ["mmd_vmd_npc.ui.ragdoll_collision"] = "Dancing NPCs collide with their ragdoll's body",
            ["mmd_vmd_npc.ui.ragdoll_collision_help"] = "On (default): while an NPC dances, the main bodies of its ragdoll (up to 18) follow the dance, and players, NPCs and props collide with those instead of the NPC's box. The dance and the MMD hair and clothing physics stay as they are.",
            ["mmd_vmd_npc.debug.progress"] = "Progress",
            ["mmd_vmd_npc.debug.progress_tip"] = "Drag to preview any frame of the motion on the selected actor.",
        },
        zh = {
            ["mmd_vmd_npc.ui.keep_flexes"] = "保留动作未驱动的表情",
            ["mmd_vmd_npc.ui.keep_flexes_help"] = "关闭：舞蹈开始时先把角色的所有表情（Flex）归零。开启：舞蹈只设置动作驱动的表情，停止时恢复它们原来的数值；选择角色和调试窗口不会改动其他表情。",
            ["mmd_vmd_npc.ui.ragdoll_collision"] = "跳舞的 NPC 使用布娃娃身体碰撞",
            ["mmd_vmd_npc.ui.ragdoll_collision_help"] = "开启（默认）：NPC 跳舞时，其布娃娃的主要身体部件（最多 18 个）跟随舞蹈，玩家、NPC 和道具与这些部件碰撞，而不是与 NPC 的碰撞盒碰撞。舞蹈本身以及 MMD 头发和衣服的物理保持不变。",
            ["mmd_vmd_npc.debug.progress"] = "进度",
            ["mmd_vmd_npc.debug.progress_tip"] = "拖动以在所选角色上预览动作的任意一帧。",
        },
        ["zh-tw"] = {
            ["mmd_vmd_npc.ui.keep_flexes"] = "保留動作未驅動的表情",
            ["mmd_vmd_npc.ui.keep_flexes_help"] = "關閉：舞蹈開始時先把角色的所有表情（Flex）歸零。開啟：舞蹈只設定動作驅動的表情，停止時恢復它們原來的數值；選擇角色和除錯視窗不會改動其他表情。",
            ["mmd_vmd_npc.ui.ragdoll_collision"] = "跳舞的 NPC 使用布娃娃身體碰撞",
            ["mmd_vmd_npc.ui.ragdoll_collision_help"] = "開啟（預設）：NPC 跳舞時，其布娃娃的主要身體部件（最多 18 個）跟隨舞蹈，玩家、NPC 和道具與這些部件碰撞，而不是與 NPC 的碰撞盒碰撞。舞蹈本身以及 MMD 頭髮和衣服的物理保持不變。",
            ["mmd_vmd_npc.debug.progress"] = "進度",
            ["mmd_vmd_npc.debug.progress_tip"] = "拖曳以在所選角色上預覽動作的任意一格。",
        },
        ja = {
            ["mmd_vmd_npc.ui.keep_flexes"] = "モーションが動かさない表情を保持",
            ["mmd_vmd_npc.ui.keep_flexes_help"] = "オフ：ダンスの開始時にキャラクターのすべての表情（フレックス）をゼロにします。オン：ダンスはモーションが動かす表情だけを設定し、停止時に元の値へ戻します。キャラクターの選択やデバッグウィンドウも、ほかの表情はそのままにします。",
            ["mmd_vmd_npc.ui.ragdoll_collision"] = "ダンス中の NPC はラグドールの体で衝突",
            ["mmd_vmd_npc.ui.ragdoll_collision_help"] = "オン（既定）：NPC がダンスしている間、ラグドールの主要な体のパーツ（最大 18 個）がダンスに追従し、プレイヤー、NPC、プロップは NPC のボックスではなくそれらと衝突します。ダンス自体と MMD の髪や服の物理はそのままです。",
            ["mmd_vmd_npc.debug.progress"] = "進行",
            ["mmd_vmd_npc.debug.progress_tip"] = "ドラッグして、選択中のアクターでモーションの任意のフレームをプレビューします。",
        },
        ko = {
            ["mmd_vmd_npc.ui.keep_flexes"] = "모션이 움직이지 않는 표정 유지",
            ["mmd_vmd_npc.ui.keep_flexes_help"] = "끔: 춤을 시작할 때 캐릭터의 모든 표정(플렉스)을 먼저 0으로 만듭니다. 켬: 춤은 모션이 움직이는 표정만 설정하고, 멈추면 원래 값으로 되돌립니다. 캐릭터 선택과 디버그 창도 다른 표정은 그대로 둡니다.",
            ["mmd_vmd_npc.ui.ragdoll_collision"] = "춤추는 NPC는 래그돌 몸으로 충돌",
            ["mmd_vmd_npc.ui.ragdoll_collision_help"] = "켬(기본값): NPC가 춤추는 동안 래그돌의 주요 몸 부위(최대 18개)가 춤을 따라가며, 플레이어와 NPC, 프롭은 NPC의 상자 대신 이 부위들과 충돌합니다. 춤 자체와 MMD 머리카락·옷 물리는 그대로입니다.",
            ["mmd_vmd_npc.debug.progress"] = "진행",
            ["mmd_vmd_npc.debug.progress_tip"] = "드래그하면 선택한 액터에서 모션의 아무 프레임이나 미리 볼 수 있습니다.",
        },
        fr = {
            ["mmd_vmd_npc.ui.keep_flexes"] = "Garder les expressions que le mouvement n'anime pas",
            ["mmd_vmd_npc.ui.keep_flexes_help"] = "Désactivé : une danse remet d'abord à zéro tous les flex (expressions) du personnage. Activé : une danse ne règle que les flex que son mouvement anime et leur rend leurs valeurs précédentes quand elle s'arrête ; la sélection d'un personnage et la fenêtre de débogage laissent ses autres flex tels quels.",
            ["mmd_vmd_npc.ui.ragdoll_collision"] = "Les PNJ qui dansent entrent en collision avec le corps de leur ragdoll",
            ["mmd_vmd_npc.ui.ragdoll_collision_help"] = "Activé (par défaut) : pendant qu'un PNJ danse, les parties principales du corps de son ragdoll (18 au plus) suivent la danse, et les joueurs, les PNJ et les props entrent en collision avec elles plutôt qu'avec la boîte du PNJ. La danse et la physique des cheveux et des vêtements MMD restent inchangées.",
            ["mmd_vmd_npc.debug.progress"] = "Progression",
            ["mmd_vmd_npc.debug.progress_tip"] = "Faites glisser pour prévisualiser n'importe quelle image du mouvement sur l'acteur sélectionné.",
        },
        ru = {
            ["mmd_vmd_npc.ui.keep_flexes"] = "Сохранять мимику, которую движение не анимирует",
            ["mmd_vmd_npc.ui.keep_flexes_help"] = "Выкл.: танец сначала обнуляет все флексы (мимику) персонажа. Вкл.: танец задаёт только флексы, которые анимирует его движение, и возвращает им прежние значения после остановки; выбор персонажа и окно отладки оставляют остальные флексы как есть.",
            ["mmd_vmd_npc.ui.ragdoll_collision"] = "Танцующие NPC сталкиваются телом своего рэгдолла",
            ["mmd_vmd_npc.ui.ragdoll_collision_help"] = "Вкл. (по умолчанию): пока NPC танцует, основные части тела его рэгдолла (до 18) следуют за танцем, и игроки, NPC и пропы сталкиваются с ними, а не с коробкой NPC. Сам танец и физика волос и одежды MMD не меняются.",
            ["mmd_vmd_npc.debug.progress"] = "Прогресс",
            ["mmd_vmd_npc.debug.progress_tip"] = "Перетащите, чтобы просмотреть любой кадр движения на выбранном актёре.",
        },
        ar = {
            ["mmd_vmd_npc.ui.keep_flexes"] = "الإبقاء على التعابير التي لا تحركها الحركة",
            ["mmd_vmd_npc.ui.keep_flexes_help"] = "معطّل: تبدأ الرقصة بتصفير كل تعابير (فليكس) الشخصية. مفعّل: تضبط الرقصة التعابير التي تحركها الحركة فقط وتعيد لها قيمها السابقة عند توقفها؛ ويترك اختيار الشخصية ونافذة التصحيح باقي التعابير كما هي.",
            ["mmd_vmd_npc.ui.ragdoll_collision"] = "تصطدم الشخصيات الراقصة بجسم دمية الراغدول",
            ["mmd_vmd_npc.ui.ragdoll_collision_help"] = "مفعّل (افتراضي): أثناء رقص الشخصية تتبع أجزاء جسم الراغدول الرئيسية (حتى 18) الرقصة، ويصطدم بها اللاعبون والشخصيات والأغراض بدلاً من صندوق الشخصية. لا تتغير الرقصة نفسها ولا فيزياء شعر وملابس MMD.",
            ["mmd_vmd_npc.debug.progress"] = "التقدم",
            ["mmd_vmd_npc.debug.progress_tip"] = "اسحب لمعاينة أي إطار من الحركة على الممثل المحدد.",
        },
        es = {
            ["mmd_vmd_npc.ui.keep_flexes"] = "Conservar las expresiones que el movimiento no anima",
            ["mmd_vmd_npc.ui.keep_flexes_help"] = "Desactivado: un baile pone primero a cero todos los flex (expresiones) del personaje. Activado: un baile solo ajusta los flex que anima su movimiento y les devuelve sus valores anteriores al detenerse; seleccionar un personaje y la ventana de depuración dejan sus otros flex como están.",
            ["mmd_vmd_npc.ui.ragdoll_collision"] = "Los NPC que bailan chocan con el cuerpo de su ragdoll",
            ["mmd_vmd_npc.ui.ragdoll_collision_help"] = "Activado (predeterminado): mientras un NPC baila, las partes principales del cuerpo de su ragdoll (hasta 18) siguen el baile, y los jugadores, los NPC y los props chocan con ellas en lugar de con la caja del NPC. El baile y la física del pelo y la ropa MMD no cambian.",
            ["mmd_vmd_npc.debug.progress"] = "Progreso",
            ["mmd_vmd_npc.debug.progress_tip"] = "Arrastra para previsualizar cualquier fotograma del movimiento en el actor seleccionado.",
        },
    }
    for language, entries in pairs(phrases) do
        MMDVMDNPC.I18N[language] = MMDVMDNPC.I18N[language] or {}
        for key, text in pairs(entries) do MMDVMDNPC.I18N[language][key] = text end
    end
end

-- The user's request of 2026-11-16: how hard a dancing NPC's ragdoll bodies push what they touch.
do
    local phrases = {
        en = {
            ["mmd_vmd_npc.ui.ragdoll_push"] = "Push strength of a dancing NPC's body (%)",
            ["mmd_vmd_npc.ui.ragdoll_push_help"] = "How hard those bodies push props they touch, in percent of the weight of the character's own ragdoll: 100 (default) pushes like the real body, 0 barely moves props, 500 pushes five times as hard. Players and NPCs are blocked the same at any value.",
        },
        zh = {
            ["mmd_vmd_npc.ui.ragdoll_push"] = "跳舞 NPC 身体的推力（%）",
            ["mmd_vmd_npc.ui.ragdoll_push_help"] = "这些身体部件推动所碰到道具的力度，以角色自身布娃娃重量的百分比表示：100（默认）像真实身体一样推动，0 几乎推不动道具，500 的推力是五倍。无论取何值，对玩家和 NPC 的阻挡都相同。",
        },
        ["zh-tw"] = {
            ["mmd_vmd_npc.ui.ragdoll_push"] = "跳舞 NPC 身體的推力（%）",
            ["mmd_vmd_npc.ui.ragdoll_push_help"] = "這些身體部件推動所碰到道具的力度，以角色本身布娃娃重量的百分比表示：100（預設）像真實身體一樣推動，0 幾乎推不動道具，500 的推力是五倍。無論取何值，對玩家和 NPC 的阻擋都相同。",
        },
        ja = {
            ["mmd_vmd_npc.ui.ragdoll_push"] = "ダンス中の NPC の体の押す強さ（%）",
            ["mmd_vmd_npc.ui.ragdoll_push_help"] = "体のパーツが触れたプロップを押す強さを、キャラクター自身のラグドールの重さに対する割合で指定します。100（既定）は実際の体と同じように押し、0 ではプロップはほとんど動かず、500 では 5 倍の強さで押します。プレイヤーと NPC の遮り方はどの値でも同じです。",
        },
        ko = {
            ["mmd_vmd_npc.ui.ragdoll_push"] = "춤추는 NPC 몸의 미는 힘 (%)",
            ["mmd_vmd_npc.ui.ragdoll_push_help"] = "이 몸 부위들이 닿은 프롭을 미는 힘을 캐릭터 자신의 래그돌 무게에 대한 백분율로 정합니다. 100(기본값)은 실제 몸처럼 밀고, 0이면 프롭이 거의 움직이지 않으며, 500이면 다섯 배로 밉니다. 플레이어와 NPC를 막는 정도는 어떤 값에서도 같습니다.",
        },
        fr = {
            ["mmd_vmd_npc.ui.ragdoll_push"] = "Force de poussée du corps d'un PNJ qui danse (%)",
            ["mmd_vmd_npc.ui.ragdoll_push_help"] = "La force avec laquelle ces parties du corps poussent les props qu'elles touchent, en pourcentage du poids du ragdoll du personnage : 100 (par défaut) pousse comme le vrai corps, 0 ne déplace presque pas les props, 500 pousse cinq fois plus fort. Les joueurs et les PNJ sont bloqués de la même façon quelle que soit la valeur.",
        },
        ru = {
            ["mmd_vmd_npc.ui.ragdoll_push"] = "Сила толчка тела танцующего NPC (%)",
            ["mmd_vmd_npc.ui.ragdoll_push_help"] = "Насколько сильно эти части тела толкают пропы, которых касаются, в процентах от веса собственного рэгдолла персонажа: 100 (по умолчанию) толкает как настоящее тело, 0 почти не сдвигает пропы, 500 толкает в пять раз сильнее. Игроков и NPC тело блокирует одинаково при любом значении.",
        },
        ar = {
            ["mmd_vmd_npc.ui.ragdoll_push"] = "قوة دفع جسم الشخصية الراقصة (%)",
            ["mmd_vmd_npc.ui.ragdoll_push_help"] = "مدى قوة دفع أجزاء الجسم هذه للأغراض التي تلمسها، كنسبة مئوية من وزن دمية الراغدول الخاصة بالشخصية: 100 (افتراضي) يدفع مثل الجسم الحقيقي، و0 بالكاد يحرك الأغراض، و500 يدفع بقوة خمسة أضعاف. يُحجب اللاعبون والشخصيات بالطريقة نفسها مهما كانت القيمة.",
        },
        es = {
            ["mmd_vmd_npc.ui.ragdoll_push"] = "Fuerza de empuje del cuerpo de un NPC que baila (%)",
            ["mmd_vmd_npc.ui.ragdoll_push_help"] = "Con cuánta fuerza esas partes del cuerpo empujan los props que tocan, en porcentaje del peso del ragdoll del propio personaje: 100 (predeterminado) empuja como el cuerpo real, 0 apenas mueve los props, 500 empuja cinco veces más fuerte. Los jugadores y los NPC quedan bloqueados igual con cualquier valor.",
        },
    }
    for language, entries in pairs(phrases) do
        MMDVMDNPC.I18N[language] = MMDVMDNPC.I18N[language] or {}
        for key, text in pairs(entries) do MMDVMDNPC.I18N[language][key] = text end
    end
end

-- The user's request of 2026-11-21 (ADR 0250): leave yourself out of the shot while a camera motion plays.
do
    local phrases = {
        en = {
            ["mmd_vmd_npc.camera.hide_player"] = "Hide yourself during camera motion",
            ["mmd_vmd_npc.camera.hide_player_help"] = "While an imported camera animation drives the view, you are left out of the shot: your body, what you hold and wear, your shadow and reflections, and your flashlight's light. You are back as soon as it ends or you untick this. On by default. On your screen only: in multiplayer, other players still see you.",
        },
        zh = {
            ["mmd_vmd_npc.camera.hide_player"] = "镜头动画时隐藏自己",
            ["mmd_vmd_npc.camera.hide_player_help"] = "当导入的镜头动画控制视角时，你不会出现在画面中：你的身体、手持和穿戴的物品、你的影子和倒影，以及你的手电筒灯光。镜头动画结束或取消勾选后立即恢复显示。默认开启。只影响你自己的画面：在多人游戏中，其他玩家仍然能看到你。",
        },
        ["zh-tw"] = {
            ["mmd_vmd_npc.camera.hide_player"] = "鏡頭動畫時隱藏自己",
            ["mmd_vmd_npc.camera.hide_player_help"] = "當匯入的鏡頭動畫控制視角時，你不會出現在畫面中：你的身體、手持和穿戴的物品、你的影子和倒影，以及你的手電筒燈光。鏡頭動畫結束或取消勾選後立即恢復顯示。預設開啟。只影響你自己的畫面：在多人遊戲中，其他玩家仍然看得到你。",
        },
        ja = {
            ["mmd_vmd_npc.camera.hide_player"] = "カメラモーション中に自分を非表示",
            ["mmd_vmd_npc.camera.hide_player_help"] = "インポートしたカメラアニメが視点を制御している間、自分は画面に映りません：体、手に持つ物や身に着けている物、影と映り込み、フラッシュライトの光。カメラアニメが終わるか、チェックを外すとすぐに元に戻ります。既定でオン。自分の画面だけの変更です：マルチプレイでは、ほかのプレイヤーからは引き続き見えます。",
        },
        ko = {
            ["mmd_vmd_npc.camera.hide_player"] = "카메라 모션 중 자신 숨기기",
            ["mmd_vmd_npc.camera.hide_player_help"] = "가져온 카메라 애니메이션이 시점을 제어하는 동안 자신은 화면에 나오지 않습니다: 몸, 들고 있거나 착용한 것, 그림자와 반사, 손전등 불빛. 카메라 애니메이션이 끝나거나 체크를 해제하면 바로 다시 보입니다. 기본적으로 켜져 있습니다. 내 화면에만 적용됩니다: 멀티플레이에서는 다른 플레이어에게 여전히 보입니다.",
        },
        fr = {
            ["mmd_vmd_npc.camera.hide_player"] = "Vous masquer pendant le mouvement de caméra",
            ["mmd_vmd_npc.camera.hide_player_help"] = "Quand une animation de caméra importée contrôle la vue, vous n'apparaissez pas à l'image : votre corps, ce que vous tenez et portez, votre ombre et vos reflets, et la lumière de votre lampe torche. Vous réapparaissez dès qu'elle se termine ou que vous décochez cette option. Activé par défaut. Sur votre écran seulement : en multijoueur, les autres joueurs vous voient toujours.",
        },
        ru = {
            ["mmd_vmd_npc.camera.hide_player"] = "Скрывать себя во время анимации камеры",
            ["mmd_vmd_npc.camera.hide_player_help"] = "Пока импортированная анимация камеры управляет видом, вы не попадаете в кадр: ваше тело, то, что вы держите и носите, ваша тень и отражения, а также свет вашего фонарика. Вы снова видны, как только она закончится или вы снимете эту галочку. Включено по умолчанию. Только на вашем экране: в мультиплеере другие игроки по-прежнему вас видят.",
        },
        ar = {
            ["mmd_vmd_npc.camera.hide_player"] = "إخفاء نفسك أثناء حركة الكاميرا",
            ["mmd_vmd_npc.camera.hide_player_help"] = "أثناء تحكم تحريك كاميرا مستورد في المنظور، لا تظهر في اللقطة: جسمك وما تحمله وترتديه وظلك وانعكاساتك وضوء مصباحك اليدوي. تعود للظهور فور انتهائه أو عند إلغاء تحديد هذا الخيار. مفعّل افتراضياً. على شاشتك فقط: في اللعب الجماعي يظل اللاعبون الآخرون يرونك.",
        },
        es = {
            ["mmd_vmd_npc.camera.hide_player"] = "Ocultarte durante el movimiento de cámara",
            ["mmd_vmd_npc.camera.hide_player_help"] = "Mientras una animación de cámara importada controla la vista, no apareces en la toma: tu cuerpo, lo que sostienes y llevas puesto, tu sombra y tus reflejos, y la luz de tu linterna. Vuelves a aparecer en cuanto termina o desmarcas esta opción. Activado por defecto. Solo en tu pantalla: en multijugador, los demás jugadores te siguen viendo.",
        },
    }
    for language, entries in pairs(phrases) do
        MMDVMDNPC.I18N[language] = MMDVMDNPC.I18N[language] or {}
        for key, text in pairs(entries) do MMDVMDNPC.I18N[language][key] = text end
    end
end

-- The user's request of 2026-11-24 (ADR 0264): hide the debug windows and stay in debug mode, to move and take
-- screenshots. %s is the key that shows them again.
do
    local phrases = {
        en = {
            ["mmd_vmd_npc.debug.hide_panels"] = "Hide windows",
            ["mmd_vmd_npc.debug.hide_panels_tip_fmt"] = "Hide the debug windows (motion and camera) and stay in debug mode, to move around and take screenshots. Press %s to show them again.",
            ["mmd_vmd_npc.debug.panels_hidden_fmt"] = "Debug windows hidden; debug mode is still on. Press %s to show them again.",
            ["mmd_vmd_npc.ui.debug_panels_key"] = "Show/hide debug windows key",
            ["mmd_vmd_npc.ui.debug_panels_key_help"] = "In debug mode, hides the debug windows (motion and camera) or shows them again; debug mode stays on. Without a key, the context menu key (C by default) shows them again.",
        },
        zh = {
            ["mmd_vmd_npc.debug.hide_panels"] = "隐藏窗口",
            ["mmd_vmd_npc.debug.hide_panels_tip_fmt"] = "隐藏调试窗口（动作和镜头）并保持调试模式，方便移动和截图。按 %s 重新显示。",
            ["mmd_vmd_npc.debug.panels_hidden_fmt"] = "调试窗口已隐藏，调试模式仍然开启。按 %s 重新显示。",
            ["mmd_vmd_npc.ui.debug_panels_key"] = "显示/隐藏调试窗口按键",
            ["mmd_vmd_npc.ui.debug_panels_key_help"] = "在调试模式下隐藏或重新显示调试窗口（动作和镜头），调试模式保持开启。未设置按键时，按上下文菜单键（默认为 C）重新显示。",
        },
        ["zh-tw"] = {
            ["mmd_vmd_npc.debug.hide_panels"] = "隱藏視窗",
            ["mmd_vmd_npc.debug.hide_panels_tip_fmt"] = "隱藏除錯視窗（動作和鏡頭）並保持除錯模式，方便移動和截圖。按 %s 重新顯示。",
            ["mmd_vmd_npc.debug.panels_hidden_fmt"] = "除錯視窗已隱藏，除錯模式仍然開啟。按 %s 重新顯示。",
            ["mmd_vmd_npc.ui.debug_panels_key"] = "顯示/隱藏除錯視窗按鍵",
            ["mmd_vmd_npc.ui.debug_panels_key_help"] = "在除錯模式下隱藏或重新顯示除錯視窗（動作和鏡頭），除錯模式保持開啟。未設定按鍵時，按快捷選單鍵（預設為 C）重新顯示。",
        },
        ja = {
            ["mmd_vmd_npc.debug.hide_panels"] = "ウィンドウを隠す",
            ["mmd_vmd_npc.debug.hide_panels_tip_fmt"] = "デバッグウィンドウ（モーションとカメラ）を隠し、デバッグモードのまま移動やスクリーンショットができます。%s で再表示します。",
            ["mmd_vmd_npc.debug.panels_hidden_fmt"] = "デバッグウィンドウを隠しました。デバッグモードは続いています。%s で再表示します。",
            ["mmd_vmd_npc.ui.debug_panels_key"] = "デバッグウィンドウの表示/非表示キー",
            ["mmd_vmd_npc.ui.debug_panels_key_help"] = "デバッグモード中にデバッグウィンドウ（モーションとカメラ）を隠す、または再表示します。デバッグモードは続きます。キーを設定していないときは、コンテキストメニューのキー（既定は C）で再表示します。",
        },
        ko = {
            ["mmd_vmd_npc.debug.hide_panels"] = "창 숨기기",
            ["mmd_vmd_npc.debug.hide_panels_tip_fmt"] = "디버그 창(모션과 카메라)을 숨기고 디버그 모드를 유지하여 이동하거나 스크린샷을 찍을 수 있습니다. %s 키를 누르면 다시 표시됩니다.",
            ["mmd_vmd_npc.debug.panels_hidden_fmt"] = "디버그 창을 숨겼습니다. 디버그 모드는 계속 켜져 있습니다. %s 키를 누르면 다시 표시됩니다.",
            ["mmd_vmd_npc.ui.debug_panels_key"] = "디버그 창 표시/숨기기 키",
            ["mmd_vmd_npc.ui.debug_panels_key_help"] = "디버그 모드에서 디버그 창(모션과 카메라)을 숨기거나 다시 표시합니다. 디버그 모드는 유지됩니다. 키를 지정하지 않으면 컨텍스트 메뉴 키(기본값 C)로 다시 표시합니다.",
        },
        fr = {
            ["mmd_vmd_npc.debug.hide_panels"] = "Masquer les fenêtres",
            ["mmd_vmd_npc.debug.hide_panels_tip_fmt"] = "Masque les fenêtres de débogage (mouvement et caméra) en restant en mode débogage, pour vous déplacer et prendre des captures d'écran. Appuyez sur %s pour les afficher à nouveau.",
            ["mmd_vmd_npc.debug.panels_hidden_fmt"] = "Fenêtres de débogage masquées ; le mode débogage reste actif. Appuyez sur %s pour les afficher à nouveau.",
            ["mmd_vmd_npc.ui.debug_panels_key"] = "Touche pour afficher/masquer les fenêtres de débogage",
            ["mmd_vmd_npc.ui.debug_panels_key_help"] = "En mode débogage, masque les fenêtres de débogage (mouvement et caméra) ou les affiche à nouveau ; le mode débogage reste actif. Sans touche, la touche du menu contextuel (C par défaut) les affiche à nouveau.",
        },
        ru = {
            ["mmd_vmd_npc.debug.hide_panels"] = "Скрыть окна",
            ["mmd_vmd_npc.debug.hide_panels_tip_fmt"] = "Скрывает окна отладки (движение и камера), не выходя из режима отладки, чтобы перемещаться и делать снимки экрана. Нажмите %s, чтобы показать их снова.",
            ["mmd_vmd_npc.debug.panels_hidden_fmt"] = "Окна отладки скрыты; режим отладки остаётся включённым. Нажмите %s, чтобы показать их снова.",
            ["mmd_vmd_npc.ui.debug_panels_key"] = "Клавиша показа/скрытия окон отладки",
            ["mmd_vmd_npc.ui.debug_panels_key_help"] = "В режиме отладки скрывает окна отладки (движение и камера) или показывает их снова; режим отладки остаётся включённым. Без назначенной клавиши их снова показывает клавиша контекстного меню (по умолчанию C).",
        },
        ar = {
            ["mmd_vmd_npc.debug.hide_panels"] = "إخفاء النوافذ",
            ["mmd_vmd_npc.debug.hide_panels_tip_fmt"] = "يخفي نوافذ التصحيح (الحركة والكاميرا) مع البقاء في وضع التصحيح، للتنقل والتقاط لقطات الشاشة. اضغط %s لإظهارها مجدداً.",
            ["mmd_vmd_npc.debug.panels_hidden_fmt"] = "تم إخفاء نوافذ التصحيح؛ لا يزال وضع التصحيح مفعّلاً. اضغط %s لإظهارها مجدداً.",
            ["mmd_vmd_npc.ui.debug_panels_key"] = "مفتاح إظهار/إخفاء نوافذ التصحيح",
            ["mmd_vmd_npc.ui.debug_panels_key_help"] = "في وضع التصحيح، يخفي نوافذ التصحيح (الحركة والكاميرا) أو يعيد إظهارها؛ يبقى وضع التصحيح مفعّلاً. من دون مفتاح، يعيد مفتاح قائمة السياق (C افتراضياً) إظهارها.",
        },
        es = {
            ["mmd_vmd_npc.debug.hide_panels"] = "Ocultar ventanas",
            ["mmd_vmd_npc.debug.hide_panels_tip_fmt"] = "Oculta las ventanas de depuración (movimiento y cámara) sin salir del modo de depuración, para moverte y hacer capturas de pantalla. Pulsa %s para volver a mostrarlas.",
            ["mmd_vmd_npc.debug.panels_hidden_fmt"] = "Ventanas de depuración ocultas; el modo de depuración sigue activo. Pulsa %s para volver a mostrarlas.",
            ["mmd_vmd_npc.ui.debug_panels_key"] = "Tecla para mostrar/ocultar las ventanas de depuración",
            ["mmd_vmd_npc.ui.debug_panels_key_help"] = "En el modo de depuración, oculta las ventanas de depuración (movimiento y cámara) o vuelve a mostrarlas; el modo de depuración sigue activo. Sin tecla, la tecla del menú contextual (C por defecto) las vuelve a mostrar.",
        },
    }
    for language, entries in pairs(phrases) do
        MMDVMDNPC.I18N[language] = MMDVMDNPC.I18N[language] or {}
        for key, text in pairs(entries) do MMDVMDNPC.I18N[language][key] = text end
    end
end

MMDVMDNPC.LanguageAliases = {
    english = "en",
    en = "en",
    spanish = "es",
    es = "es",
    es_es = "es",
    es_mx = "es",
    chinese = "zh",
    schinese = "zh",
    tchinese = "zh-tw",
    zh = "zh",
    zh_cn = "zh",
    zh_tw = "zh-tw",
    zh_hk = "zh-tw",
    zh_hant = "zh-tw",
    japanese = "ja",
    jp = "ja",
    ja = "ja",
    korean = "ko",
    kr = "ko",
    ko = "ko",
    french = "fr",
    fr = "fr",
    russian = "ru",
    ru = "ru",
    arabic = "ar",
    ar = "ar",
}

function MMDVMDNPC.NormalizeLanguage(lang)
    lang = string.lower(tostring(lang or ""))
    lang = string.gsub(lang, "%s+", "")
    lang = string.gsub(lang, "-", "_")
    if MMDVMDNPC.LanguageAliases[lang] then return MMDVMDNPC.LanguageAliases[lang] end
    local prefix = string.sub(lang, 1, 2)
    return MMDVMDNPC.I18N[prefix] and prefix or "en"
end

function MMDVMDNPC.GameLanguage()
    if CLIENT and GetConVar then
        local cvar = GetConVar("gmod_language")
        if cvar then return MMDVMDNPC.NormalizeLanguage(cvar:GetString()) end
    end
    return "en"
end

function MMDVMDNPC.RegisterI18N(lang)
    if not CLIENT or not language or not language.Add then return end
    local code = MMDVMDNPC.NormalizeLanguage(lang or MMDVMDNPC.GameLanguage())
    local selected = MMDVMDNPC.I18N[code] or MMDVMDNPC.I18N.en or {}
    for key, text in pairs(MMDVMDNPC.I18N.en or {}) do
        language.Add(key, selected[key] or text)
    end
end

function MMDVMDNPC.RegisterEnglishI18N()
    MMDVMDNPC.RegisterI18N("en")
end

function MMDVMDNPC.L(key, fallback)
    key = tostring(key or "")
    local selected = MMDVMDNPC.I18N[MMDVMDNPC.GameLanguage and MMDVMDNPC.GameLanguage() or "en"] or {}
    if selected[key] then return selected[key] end
    return (MMDVMDNPC.I18N.en or {})[key] or fallback or key
end

function MMDVMDNPC.LFormat(key, ...)
    return string.format(MMDVMDNPC.L(key, key), ...)
end

-- Sentinel categories localize; authored ones display as written.
function MMDVMDNPC.CategoryDisplayName(category)
    category = tostring(category or "")
    if category == "" or category == MMDVMDNPC.CategoryUserImport then
        return MMDVMDNPC.L("mmd_vmd_npc.category.user_import", "User Import")
    end
    if category == MMDVMDNPC.CategoryAddonOther then
        return MMDVMDNPC.L("mmd_vmd_npc.category.addon_other", "Addon (Other)")
    end
    return category
end

if CLIENT then
    MMDVMDNPC.RegisterI18N()
    if cvars and cvars.AddChangeCallback then
        cvars.AddChangeCallback("gmod_language", function()
            MMDVMDNPC.RegisterI18N()
        end, "MMDVMDNPCI18N")
    end
end

local function trim(value)
    return string.Trim(tostring(value or ""))
end

function MMDVMDNPC.NormalizeMotionID(raw)
    local id = trim(raw)
    if id == "" then return nil end

    id = string.Replace(id, "\\", "/")
    id = string.GetFileFromFilename(id)
    id = string.gsub(id, "%.json$", "")
    id = string.gsub(id, "%.vmd$", "")
    id = string.lower(id)

    if id == "" then return nil end
    if string.find(id, "..", 1, true) then return nil end
    if string.find(id, "/", 1, true) then return nil end
    if not string.match(id, "^[%w_%-%.]+$") then return nil end

    return id
end

function MMDVMDNPC.MotionPath(motionID)
    local id = MMDVMDNPC.NormalizeMotionID(motionID)
    if not id then return nil end
    return MMDVMDNPC.MotionRoot .. "/" .. id .. MMDVMDNPC.CacheExtension, id
end

function MMDVMDNPC.SafeModelName(modelPath)
    local name = string.lower(trim(modelPath))
    name = string.Replace(name, "\\", "/")
    name = string.gsub(name, "^models/", "")
    name = string.gsub(name, "%.mdl$", "")
    name = string.gsub(name, "[^%w_%-%.]+", "_")
    name = string.gsub(name, "_+", "_")
    name = string.gsub(name, "^_+", "")
    name = string.gsub(name, "_+$", "")
    if name == "" then return "unknown_model" end
    return name
end

-- What follows the motion id in a built-cache file name for this model and these options. A Model
-- Hotloader character's builds take its build model's name (sv_skeletons.lua, ADR 0259), so they
-- follow it across sizes, imports and updates; any other model keeps its own.
function MMDVMDNPC.BuiltTail(modelPath, options)
    options = options or {}
    if MMDVMDNPC.BuildModelKey then modelPath = MMDVMDNPC.BuildModelKey(modelPath) end
    local suffix = string.format(
        "tw%d_ht%d_eye%d_sp%d_fm2",
        options.disableArmTwist and 1 or 0,
        options.disableHandTwist and 1 or 0,
        options.disableEyes and 1 or 0,
        options.disableSpinePelvisCorrection and 1 or 0
    )
    local modelName = MMDVMDNPC.SafeModelName(modelPath or "")
    -- SafeModelName collapses '/', '.', and every special character to '_', so
    -- distinct model paths (models/player/alyx.mdl vs models/player_alyx.mdl)
    -- can sanitize to the same string. Append a CRC of the exact lowercased
    -- model path so different skeletons never share one built-cache file.
    local modelHash = util.CRC(string.lower(trim(modelPath or "")))
    return "_" .. modelName .. "_" .. modelHash .. "_" .. suffix .. MMDVMDNPC.CacheExtension
end

function MMDVMDNPC.BuiltPath(motionID, modelPath, options)
    local id = MMDVMDNPC.NormalizeMotionID(motionID)
    if not id then return nil end
    return MMDVMDNPC.BuiltRoot .. "/" .. id .. MMDVMDNPC.BuiltTail(modelPath, options), id
end

-- {[motion id] = true} for every motion built for this model and these options: one directory listing
-- instead of a file test per motion (the details and the built flags ask after every selection).
function MMDVMDNPC.BuiltMotionIDs(modelPath, options)
    local ids = {}
    if not file or not file.Find then return ids end
    local tail = MMDVMDNPC.BuiltTail(modelPath, options)
    for _, name in ipairs(file.Find(MMDVMDNPC.BuiltRoot .. "/*" .. tail, "DATA") or {}) do
        if #name > #tail and string.sub(name, -#tail) == tail then
            ids[string.sub(name, 1, #name - #tail)] = true
        end
    end
    return ids
end

-- A dancing NPC collides through colliders shaped as its ragdoll's bodies (sv_commands.lua,
-- actor.start_collision; engine bone followers likewise): a trace that hits one of them means the NPC.
function MMDVMDNPC.ActorForTraceEntity(ent)
    if IsValid(ent) and (ent.MMDVMDNPCCollider or (ent.GetClass and ent:GetClass() == "phys_bone_follower")) then
        local owner = ent:GetOwner()
        if not IsValid(owner) and ent.GetParent then owner = ent:GetParent() end
        if IsValid(owner) then return owner end
    end
    return ent
end

function MMDVMDNPC.Chat(ply, message)
    message = "[MMD VMD] " .. tostring(message or "")
    if IsValid(ply) and ply.ChatPrint then
        ply:ChatPrint(message)
    else
        print(message)
    end
end

-- The motion owns the head pose. Aim relative to that pose, using the
-- character's eyes as the forward frame (the head bone axes vary by model).
do
    local face = {}
    MMDVMDNPC.FaceTracking = face

    local function setting(ply, name, fallback)
        local n
        if CLIENT then
            local cv = GetConVar(name)
            if cv then n = cv:GetFloat() end
        elseif IsValid(ply) and ply.GetInfoNum then
            n = tonumber((ply:GetInfoNum(name, fallback)))
        end
        return n and n == n and n or fallback
    end

    function face.Enabled(ply)
        return setting(ply, "mmd_vmd_npc_face_track", 0) ~= 0
    end

    -- The eye controls remain independent when only the head uses the bridge.
    function face.Eyes(ply)
        return setting(ply, "mmd_vmd_npc_eye_track", 1) ~= 0
    end

    local function matches(a, b)
        return a and b and math.abs(math.NormalizeAngle(a.p - b.p)) < 0.01
            and math.abs(math.NormalizeAngle(a.y - b.y)) < 0.01
            and math.abs(math.NormalizeAngle(a.r - b.r)) < 0.01
    end

    -- On pause the previous adjustment is still on the bone. Never read it
    -- as an authored key on the next update or accumulate another turn.
    function face.Reset(ent, state, setup)
        local f = state.faceTrack
        state.faceTrack = nil
        if f and IsValid(ent) and f.model == ent:GetModel() and matches(ent:GetManipulateBoneAngles(f.bone), f.applied) then
            ent:ManipulateBoneAngles(f.bone, f.base, SERVER)
            if setup then setup(ent) end
        end
    end

    function face.Turn(dir, strength, limit)
        -- Fade out across the back of the head to avoid a left/right snap.
        local yaw = math.deg(math.atan2(dir.y, dir.x))
        local pitch = -math.deg(math.atan2(dir.z, math.sqrt(dir.x * dir.x + dir.y * dir.y)))
        local amount = math.Clamp(strength, 0, 100) * 0.01 * math.Clamp((155 - math.abs(yaw)) / 45, 0, 1)
        local side = math.Clamp(limit, 0, 75)
        local up = math.min(35, side * 0.65)
        return math.Clamp(pitch * amount, -up, up), math.Clamp(yaw * amount, -side, side)
    end

    local function compose(parent, child)
        local _, a = LocalToWorld(vector_origin, child, vector_origin, parent)
        return a
    end

    local function relative(parent, child)
        local _, a = WorldToLocal(vector_origin, child, vector_origin, parent)
        return a
    end

    function face.Update(ent, state, now, target, attachment, setup)
        local ply = state.initiator or state.ply
        local f = state.faceTrack
        if not face.Enabled(ply) or not isvector(target) or not ent.GetManipulateBoneAngles or not ent.ManipulateBoneAngles then
            if f then face.Reset(ent, state, setup) end
            return
        end
        if not f or f.model ~= ent:GetModel() then
            local bone = ent:LookupBone("ValveBiped.Bip01_Head1")
            if not bone or bone < 0 then return end
            f = { bone = bone, parent = ent.GetBoneParent and ent:GetBoneParent(bone), model = ent:GetModel(), pitch = 0, yaw = 0 }
            state.faceTrack = f
        end
        local base = ent:GetManipulateBoneAngles(f.bone)
        if not base then return end
        if matches(base, f.applied) then base = f.base end
        local head = ent:GetBoneMatrix(f.bone)
        if not head then return end
        local eyes = attachment(ent)
        local origin = eyes and eyes.Pos or head:GetTranslation()
        local parent = f.parent and f.parent >= 0 and ent:GetBoneMatrix(f.parent)
        local reference = parent and parent:GetAngles() or ent:GetAngles()
        if not f.eyeInHead then
            -- The server can return the previous tick's attachment even after
            -- SetupBones. Measure the fixed axes once, before the first turn.
            local world = head:GetAngles()
            f.bind = compose(relative(reference, world), relative(base, angle_zero))
            f.eyeInHead = relative(world, eyes and eyes.Ang or ent:GetAngles())
            f.inverse = relative(f.eyeInHead, angle_zero)
        end
        local authored = compose(compose(reference, f.bind), base)
        local dir = WorldToLocal(target, angle_zero, origin, compose(authored, f.eyeInHead))
        if not dir or dir:LengthSqr() < 0.01 then return end
        local pitch, yaw = face.Turn(dir, setting(ply, "mmd_vmd_npc_face_strength", 60), setting(ply, "mmd_vmd_npc_face_limit", 45))
        if pitch ~= pitch or yaw ~= yaw then return end
        local dt = math.Clamp(now - (f.last or now), 0, 0.1)
        f.last = now
        local alpha = 1 - math.exp(-dt * math.Clamp(setting(ply, "mmd_vmd_npc_face_speed", 8), 0.1, 30))
        f.pitch, f.yaw = f.pitch + (pitch - f.pitch) * alpha, f.yaw + (yaw - f.yaw) * alpha
        local delta = compose(compose(f.eyeInHead, Angle(f.pitch, f.yaw, 0)), f.inverse)
        f.base, f.applied = base, compose(base, delta)
        ent:ManipulateBoneAngles(f.bone, f.applied, SERVER)
        setup(ent)
    end
end
