-- MIT. Consolidated settled areas, bounded shared upload scratch and incremental replacement.
local geometry = include("nlglass/debris_mesh.lua")
local B = { areas = {}, work = {}, rebuilds = 0, vertices = 0, batch_count = 0, merged = 0,
    pool = {}, upload = {}, retired = {}, retireFirst = 1, retireLast = 0 }
-- An upload copies its vertices one by one, 0.65 us for each on a busy machine: a pile of 440 pieces in one mesh held a
-- frame up for 12 ms. So a pile is several meshes of this size, one upload a frame (ADR 0520).
local maxVertices, frameVertices, frameSeconds = 4000, 1800, .0006
local function retire(mesh)
    B.retireLast = B.retireLast + 1;B.retired[B.retireLast] = mesh
end
local function retireBatches(list)
    for _, b in ipairs(list) do retire(b.mesh) end
end
local function resetUpload()
    for i = #B.upload, 1, -1 do B.upload[i] = nil end
end
local function cancel(area)
    if B.job and B.job.area == area then
        retireBatches(B.job.batches);B.job = nil;resetUpload()
    end
end
local function dirty(area)
    local now = RealTime()
    if not area.dirty then area.since = now end
    area.dirty, area.due = true, math.min(now + .2, area.since + .75)
    B.work[area.key] = area
end
function B.Add(p)
    if p.area then return end
    local v = p.position
    -- Offset the grid so piles on/around zero do not split across eight cells. Color is already
    -- in the vertices; different tint/alpha values can share a material and a draw.
    local x, y, z = math.floor((v.x + 512) / 1024), math.floor((v.y + 512) / 1024), math.floor((v.z + 512) / 1024)
    local key = x .. "/" .. y .. "/" .. z .. ":" .. p.materialName
    local area = B.areas[key]
    if not area then
        area = { members = {}, included = {}, batches = {}, material = p.material, key = key,
            x = x * 1024, y = y * 1024, z = z * 1024, radius = 887, materialName = p.materialName }
        B.areas[key] = area
    end
    area.radius = math.max(area.radius, 887 + p.geometry.radius)
    p.area, area.members[p.id] = area, p
    dirty(area)
end
function B.Remove(p, individual)
    local area = p.area
    if not area then return end
    local batch = area.included[p.id]
    if batch and batch.valid then
        batch.valid = false;B.batch_count, B.merged = B.batch_count - 1, B.merged - batch.count
        for id in pairs(batch.members) do
            area.included[id] = nil
            local member = area.members[id]
            if member then individual.Add(member) end
        end
    end
    area.members[p.id], area.included[p.id], p.area = nil, nil, nil
    cancel(area) -- never publish removed/woken/shrinking members from an old snapshot
    dirty(area)
end
local function smaller(a, b) return a.size < b.size end
local function start(area)
    -- What no valid mesh has yet, and the smallest meshes that fit into the last one with it: a piece that comes to rest
    -- later does not have the whole pile built again, and a pile does not become many small meshes.
    local list, size, valid, taken, takes = {}, 0, {}, {}, 0
    for id, p in pairs(area.members) do
        if not area.included[id] then list[#list + 1], size = p, size + #p.geometry.vertices end
    end
    for _, b in ipairs(area.batches) do if b.valid then valid[#valid + 1] = b end end
    table.sort(valid, smaller)
    local fresh, rest = #list, size % maxVertices
    for _, b in ipairs(valid) do
        if rest + b.size > maxVertices then break end
        rest, taken[b], takes = rest + b.size, true, takes + 1
    end
    if fresh > 0 or takes > 1 then
        for b in pairs(taken) do for id in pairs(b.members) do list[#list + 1] = area.members[id] end end
    else taken = {} end
    B.job = { area = area, list = list, cursor = 1, members = {}, count = 0, batches = {}, taken = taken }
    area.dirty = false -- arrivals during this snapshot request one later revision
end
local function build(job, individual, deadline)
    local area = job.area
    while job.cursor <= #job.list do
        local p = job.list[job.cursor]
        local size = #p.geometry.vertices
        if B.vertices + size > frameVertices or #B.upload + size > maxVertices then break end
        geometry.Transformed(p, B.upload, B.pool)
        job.members[p.id] = true
        job.count, job.cursor, B.vertices = job.count + 1, job.cursor + 1, B.vertices + size
        if SysTime() >= deadline then break end
    end
    local nextPiece = job.list[job.cursor]
    if #B.upload > 0 and (not nextPiece or #B.upload + #nextPiece.geometry.vertices > maxVertices) then
        -- One upload per frame, only after previous frames have prepared its reusable buffer.
        local before = SysTime()
        local mesh = geometry.Build(B.upload, area.material)
        B.upload_ms = (SysTime() - before) * 1000
        B.upload_peak_ms = math.max(B.upload_peak_ms or 0, B.upload_ms)
        job.batches[#job.batches + 1] = { mesh = mesh, members = job.members, count = job.count, size = #B.upload, valid = true }
        job.members, job.count = {}, 0
        resetUpload()
    end
    if job.cursor > #job.list then
        local batches = {}
        for _, b in ipairs(area.batches) do
            if b.valid and not job.taken[b] then batches[#batches + 1] = b
            else
                if b.valid then B.batch_count, B.merged = B.batch_count - 1, B.merged - b.count end
                retire(b.mesh)
            end
        end
        for _, b in ipairs(job.batches) do
            batches[#batches + 1] = b
            B.batch_count, B.merged = B.batch_count + 1, B.merged + b.count
            for id in pairs(b.members) do area.included[id] = b;individual.Remove(area.members[id]) end
        end
        area.batches, B.job = batches, nil
        if not area.dirty then B.work[area.key] = nil end
        B.rebuilds = B.rebuilds + 1
    end
end
function B.Tick(individual)
    local before = SysTime()
    B.vertices, B.upload_ms = 0, 0
    -- Resource release can synchronize with the renderer too. Do not destroy a whole old pile in
    -- the publication frame, or allocate thousands of transient vertex tables for its replacement.
    for _ = 1, 2 do
        local mesh = B.retired[B.retireFirst]
        if not mesh then break end
        mesh:Destroy();B.retired[B.retireFirst] = nil;B.retireFirst = B.retireFirst + 1
    end
    if B.retireFirst > B.retireLast then B.retireFirst, B.retireLast = 1, 0 end
    if not B.job then
        local candidate
        for key, area in pairs(B.work) do
            if not next(area.members) then
                retireBatches(area.batches);B.areas[key], B.work[key] = nil, nil
            elseif RealTime() >= area.due and (not candidate or area.due < candidate.due) then candidate = area end
        end
        if candidate then start(candidate) end
    end
    local job = B.job
    if job then
        local ok = pcall(build, job, individual, before + frameSeconds)
        if not ok then
            local area = job.area
            cancel(area);area.dirty, area.since, area.due = true, RealTime(), RealTime() + 1
        end
    end
    B.tick_ms = (SysTime() - before) * 1000
    B.tick_peak_ms = math.max(B.tick_peak_ms or 0, B.tick_ms)
end
function B.Draw(view)
    local calls, culled, materialName = 0, 0, nil
    for _, area in pairs(B.areas) do
        local visible = view.Visible(area, area.radius, false)
        for _, b in ipairs(area.batches) do
            if b.valid then
                if visible then
                    if materialName ~= area.materialName then render.SetMaterial(area.material);materialName = area.materialName end
                    b.mesh:Draw();calls = calls + 1
                else culled = culled + b.count end
            end
        end
    end
    return calls, culled
end
function B.Count() return B.batch_count, B.merged end
function B.Clear()
    for _, area in pairs(B.areas) do
        for _, b in ipairs(area.batches) do b.mesh:Destroy() end
    end
    if B.job then for _, b in ipairs(B.job.batches) do b.mesh:Destroy() end end
    for i = B.retireFirst, B.retireLast do B.retired[i]:Destroy() end
    B.areas, B.work, B.job, B.retired = {}, {}, nil, {}
    B.retireFirst, B.retireLast, B.batch_count, B.merged = 1, 0, 0, 0
    B.vertices, B.tick_ms, B.tick_peak_ms, B.upload_ms, B.upload_peak_ms = 0, 0, 0, 0, 0
    resetUpload() -- retain the bounded pool so the next break does not recreate every vertex
end
return B
