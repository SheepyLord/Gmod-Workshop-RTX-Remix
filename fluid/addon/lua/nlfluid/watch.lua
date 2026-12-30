-- MIT. Which of the game's entities burn or smoke. They are met when they come into being and looked for once at the start of it all, never again in between.
-- While there are some, a timer looks once a second what each gives off now; while something does, a hook runs with each frame and follows it twenty times a
-- second. When nothing burns or smokes there is no hook that runs with each frame, and without such an entity no timer either.
local F = RTXFluid
local S, K = F.Sources, F.Kinds
local W = {list = {}, count = 0, follows = false, looks = false}
F.Watch = W

W.FAR = 6000       -- units from the eye
W.EACH = 6         -- sources of one thing at most
W.SETTLE = 1.5     -- s after the last source and blast before the renderer is asked whether anything is left

local function wanted(kind)
    if kind.wants then return F.Wants(kind.wants) end
    return F.Wants("fire") or F.Wants("smoke")
end

---------------------------------------------------------------- with each frame, while there is matter
-- After the picture and not in Think: single-player's menu stops Think and the timers, while the renderer goes on and forgets whom it does not hear of.

local nextFollow, nextBodies, nextAsk = 0, 0, 0
local function sleep()
    if not W.follows then return end
    W.follows = false
    hook.Remove("PostRender", "RTXFluid.Follow")
    F.Bodies.Stop()
end
-- Smoke stands still while the game does, and goes as slowly as it.
local lastReal, lastGame, lastScale = 0, 0, 1
local function pace(now)
    local real, game = now - lastReal, CurTime() - lastGame
    if real < 0.1 then return end
    lastReal, lastGame = now, CurTime()
    local scale = real < 0.5 and math.Clamp(game / real, 0, 10) or 1
    if scale > 0.9 and scale < 1.1 then scale = 1 end
    if (scale ~= 1 or lastScale ~= 1) and F.native.TimeScale then F.native.TimeScale(scale) end
    lastScale = scale
end
local function follow()
    local now = RealTime()
    pace(now)
    if now < nextFollow then return end
    nextFollow = math.max(nextFollow, now - S.OFTEN) + S.OFTEN -- (twenty a second whatever the frame rate)
    for ent, w in pairs(W.list) do
        if #w.sources > 0 then
            if not IsValid(ent) then W.Drop(ent)
            else
                if w.kind.follow then w.kind.follow(w) end
                for _, s in ipairs(w.sources) do S.Tell(s, now) end
            end
        end
    end
    if now >= nextBodies then
        nextBodies = now + 0.5
        F.Bodies.Look(now)
    end
    F.Bodies.Tell(now)
    -- What a source made drifts on after it. The hook goes when the renderer has nothing left.
    if S.count == 0 and now - F.Blasts.last > W.SETTLE and now >= nextAsk then
        nextAsk = now + 0.5
        local stats = F.native.Stats()
        if not stats or stats.running == 0 then sleep() end
    end
end
function W.Wake()
    if W.follows or not F.running then return end
    W.follows = true
    nextFollow, nextBodies = 0, 0
    hook.Add("PostRender", "RTXFluid.Follow", follow)
end

---------------------------------------------------------------- once a second, while there is an entity that could burn or smoke

-- So many in one picture: each answer is a table of what the server sends for an entity. The nearest have their turn first.
local SLICE = 8
local queue, asked = {}, 0
local function ask(w, now)
    -- (nothing where the client is not recognised, or where the class is another than its name says: what its numbers mean is not known then)
    local vars = F.native.EntityVars(w.index)
    if vars and vars.class ~= w.kind.class then vars = nil end
    local ok, problem = pcall(w.kind.look, w, vars or nil)
    if not ok then
        K.Keep(w, 0)
        if not W.complained then W.complained = true ErrorNoHalt("[nlfluid] " .. tostring(problem) .. "\n") end
    end
    -- What is known to be nothing of ours is let go.
    if w.foreign then return W.Drop(w.ent) end
    -- (a new one is told at once)
    local placed = false
    for _, s in ipairs(w.sources) do
        if not s.at then
            if not placed and w.kind.follow then placed = true w.kind.follow(w) end
            S.Tell(s, now)
        end
    end
end
local function lookOn()
    local now = RealTime()
    for _ = 1, SLICE do
        asked = asked + 1
        local w = queue[asked]
        if not w then queue, asked = {}, 0 timer.Remove("RTXFluid.LookOn") break end
        if W.list[w.ent] == w and IsValid(w.ent) and w.room > 0 then ask(w, now) end
    end
    if S.count > 0 then W.Wake() end
end
local function look()
    local eye, order = EyePos(), {}
    for ent, w in pairs(W.list) do
        if not IsValid(ent) then W.Drop(ent)
        else
            local far = ent:GetPos():DistToSqr(eye)
            if not wanted(w.kind) or ent:IsDormant() or far > W.FAR * W.FAR then K.Keep(w, 0)
            else order[#order + 1] = w w.far = far end
        end
    end
    table.sort(order, function(a, b) return a.far < b.far end)
    -- When many burn at once each has fewer, and when there are more than the renderer has names for, the nearest have one. Whoever has to give some up does
    -- that first.
    local each = math.Clamp(math.floor(S.MOST / math.max(#order, 1)), 1, W.EACH)
    for i, w in ipairs(order) do
        w.room = i * each <= S.MOST and each or 0
        if #w.sources > w.room then K.Keep(w, w.room) end
    end
    queue, asked = order, 0
    lookOn()
    if #order > SLICE then timer.Create("RTXFluid.LookOn", 0, 0, lookOn) end
end
W.Look = look
local function watch()
    if W.looks or W.count == 0 then return end
    W.looks = true
    timer.Create("RTXFluid.Look", 1, 0, look)
end

function W.Drop(ent)
    local w = W.list[ent]
    if not w then return end
    K.Keep(w, 0)
    W.list[ent] = nil
    W.count = W.count - 1
    if W.count == 0 and W.looks then
        W.looks = false
        timer.Remove("RTXFluid.Look")
        hook.Remove("EntityRemoved", "RTXFluid")
    end
end
function W.Add(ent)
    if not F.running or not IsValid(ent) or W.list[ent] then return end
    local kind = K.Of(ent)
    if not kind then return end
    W.list[ent] = {ent = ent, index = ent:EntIndex(), kind = kind, sources = {}, room = 0}
    W.count = W.count + 1
    if W.count == 1 then hook.Add("EntityRemoved", "RTXFluid", W.Drop) end
    watch()
    return true
end

-- A new one has its variables with the next frame.
local fresh = false
local function met(ent)
    if not F.running or not IsValid(ent) or not K.Of(ent) then return end
    if not W.Add(ent) or fresh then return end
    fresh = true
    timer.Simple(0, function()
        fresh = false
        if F.running and W.count > 0 then look() end
    end)
end

-- Everything that is there now, once.
function W.Scan()
    for _, ent in ipairs(ents.GetAll()) do W.Add(ent) end
    if W.count > 0 then look() end
end
function W.Start()
    hook.Add("OnEntityCreated", "RTXFluid", met)
    hook.Add("NetworkEntityCreated", "RTXFluid", met)
    W.Scan()
end
function W.Stop()
    hook.Remove("OnEntityCreated", "RTXFluid")
    hook.Remove("NetworkEntityCreated", "RTXFluid")
    for ent in pairs(W.list) do W.Drop(ent) end
    queue, asked = {}, 0
    timer.Remove("RTXFluid.LookOn")
    sleep()
end
