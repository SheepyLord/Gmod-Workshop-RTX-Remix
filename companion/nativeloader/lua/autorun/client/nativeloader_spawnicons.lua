-- Spawn icons over several frames (ADR 0403; gmod-turbo's SpawnIcon queue, done our way).
--
-- A spawn list or inventory that opens with hundreds of spawn icons loaded every model image in one frame: with 500
-- icons under RTX the worst frame took 152-178 ms. SpawnIcon:SetModel still runs as before (GMod's own, or any
-- add-on's wrapper of it) and sets the model name, skin, body groups and tooltip at once; only its one costly call, the
-- model image's own SetModel, waits past the first 12 calls of a frame in a queue the next frames apply, 16 a frame
-- (worst frame 48-64 ms). A pending image is applied first when its icon is rebuilt. nativeloader_spawnicon_pacing 0
-- turns it off (what is queued is still applied).
-- ADR 0206: nothing in a start where this machine's loader did not activate RTX (NativeLoaderRTXStart, set by
-- !!!!nativeloader_engine_guard.lua, which runs first).
if NativeLoaderRTXStart and not NativeLoaderRTXStart() then return end

local enabled = CreateClientConVar("nativeloader_spawnicon_pacing", "1", true, false,
    "Load spawn icons' model images over several frames (12 at once, then 16 a frame)")
local FIRST, PER_FRAME = 12, 16
local frame, count = -1, 0
local queue, head, tail = {}, 1, 0

-- The model image's own SetModel with what the icon gave it; nothing when it has nothing pending.
local function apply(image)
    local pending = image.nativeloader_pending
    if not pending then return end
    image.nativeloader_pending = nil
    image:SetModel(unpack(pending, 1, pending.n))
end

hook.Add("Think", "nativeloader_spawnicons", function()
    if head > tail then return end
    local budget = PER_FRAME
    while head <= tail and budget > 0 do
        local image = queue[head]
        queue[head] = nil
        head = head + 1
        if IsValid(image) and image.nativeloader_pending then
            apply(image)
            budget = budget - 1
        end
    end
    if head > tail then head, tail = 1, 0 end
end)

local function install()
    local icon = vgui.GetControlTable("SpawnIcon")
    if not icon or icon.nativeloader_paced or not isfunction(icon.SetModel) then return end
    icon.nativeloader_paced = true
    local inner = icon.SetModel
    icon.SetModel = function(self, ...)
        local f = FrameNumber()
        if f ~= frame then frame, count = f, 0 end
        count = count + 1
        local image = self.Icon
        if count <= FIRST or not enabled:GetBool() or not IsValid(image) then
            if IsValid(image) then image.nativeloader_pending = nil end
            return inner(self, ...)
        end
        -- The icon's own SetModel runs now; its model image's call is kept for a later frame.
        local captured
        image.SetModel = function(_, ...) captured = {n = select("#", ...), ...} end
        local results = {pcall(inner, self, ...)}
        image.SetModel = nil
        if captured then
            if not image.nativeloader_pending then
                tail = tail + 1
                queue[tail] = image
            end
            image.nativeloader_pending = captured
        end
        if not results[1] then error(results[2], 2) end
        return unpack(results, 2, table.maxn(results))
    end
    -- A rebuild renders the image's model: give it the pending one first.
    for _, name in ipairs({"RebuildSpawnIcon", "RebuildSpawnIconEx"}) do
        local original = icon[name]
        if isfunction(original) then
            icon[name] = function(self, ...)
                if IsValid(self.Icon) then apply(self.Icon) end
                return original(self, ...)
            end
        end
    end
end

install()
hook.Add("Initialize", "nativeloader_spawnicons", install)
