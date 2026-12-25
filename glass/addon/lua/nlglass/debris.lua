-- MIT. Public G1 client API. Native/fallback physics are cosmetic and never network a piece.
if SERVER then return end
if NLGlassDebris and NLGlassDebris.Shutdown then NLGlassDebris.Shutdown() end
local geometry = include("nlglass/debris_mesh.lua")
local fallback = include("nlglass/debris_fallback.lua")
local world = include("nlglass/world.lua")
local batches = include("nlglass/debris_batches.lua")
local individual = include("nlglass/debris_draw.lua")
local view = include("nlglass/debris_view.lua")
local scene = include("nlglass/debris_scene.lua")
scene.Collision = world.Collision
local expiry = include("nlglass/debris_expiry.lua")
local collisionFlags = include("nlglass/debris_settings.lua")
local detail = include("nlglass/debris_detail.lua")
local crumbs = include("nlglass/debris_crumbs.lua")
local grains = include("nlglass/debris_grains.lua")
crumbs.Grains = grains
local preview = detail.Preview
local audio = NLGlass.Sounds
local shape = NLGlass.Shape
local D = {Crumbs = crumbs, Grains = grains, Scene = scene, FALL_AREA = 12, FALL_SPLITS = 24}
NLGlassDebris = D
local lifetime = CreateClientConVar("rtx_glass_debris_lifetime", "120", true, false, "Broken glass lifetime; 0 keeps it until cleanup", 0, 86400)
local budget = CreateClientConVar("rtx_glass_debris_budget", "2000", true, false, "Maximum broken glass pieces", 0, 8192)
local interact = CreateClientConVar("rtx_glass_debris_interact", "1", true, false, "Source bodies and follow-up damage affect your broken glass", 0, 1)
local interactionAvailable, knownInteraction = false, false
local rays, damageQueue, damageByID = {}, {}, {}
local damageFirst, damageLast = 1, 0
local fallStamp, fallCount = -1, 0
local pieces, order, poses, changed = {}, {}, {}, {}
local natives, pending, shrinking, removals, impulses = {}, {}, {}, {}, {}
local stepBusy, stepElapsed, expiryCursor, knownLife = false, 0, 1, -1
local nativeMoving = 0
local first, last, serial, count = 1, 0, 0, 0
local represented, queuedWeight, queuedCount = 0, 0, 0
local creation, createFirst, createLast, createFrame = {}, 1, 0, -1
local landed = {} -- clumps of tempered glass that have met something: dice, a few a frame
local coming = {} -- sheets of tempered glass for the native world, which takes them between two steps
local hung = {} -- when each of the last ones was told: it hangs forty-eight at a time, for some five seconds
local rested = false -- (see nothingLeft)
local waiting = {} -- pieces that have not let go yet, the next one last: {at, queued}
local demand, demandStamp = 0, 0
local blastHistory,blastSerial={},0
local backend, nativeCapacity, fallbackUnavailable = "none", 0, false
local nativeStats = {}
local metrics = { live = 0, moving = 0, sleeping = 0, merged = 0, batches = 0, rebuilds = 0, pending = 0 }
local knownFlags = -1
local stopped = false
local function window() return { values = {}, cursor = 1, count = 0, sum = 0, peak = 0, last = 0 } end
local thinkTime, drawTime, drawCalls = window(), window(), window()
local currentFrame, currentDrawTime, currentDrawCalls = nil, 0, 0
local fallbackFrame = 0
local function sample(w, value)
    w.sum = w.sum - (w.values[w.cursor] or 0) + value
    w.values[w.cursor], w.cursor = value, w.cursor % 120 + 1
    w.count, w.last, w.peak = math.min(120, w.count + 1), value, math.max(w.peak, value)
end
local function advanceFrame()
    local number = FrameNumber and FrameNumber() or fallbackFrame
    if currentFrame == number then return end
    if currentFrame then sample(drawTime, currentDrawTime);sample(drawCalls, currentDrawCalls) end
    currentFrame, currentDrawTime, currentDrawCalls = number, 0, 0
    metrics.culled_pieces, metrics.draw_calls_current = 0, 0
end
local function clamp(value, min, max) return math.max(min, math.min(max, value)) end
local function limit()
    if fallbackUnavailable then return 0 end
    local n = math.floor(clamp(budget:GetInt(), 0, 8192))
    return world.state == "failed" and math.min(n, fallback.limit) or math.min(n, nativeCapacity > 0 and nativeCapacity or 8192)
end
local function unmerge(piece)
    batches.Remove(piece, individual)
    individual.Add(piece)
end
-- Where settled glass lies, in columns of 32 x 32 x 64 units: only a foot asks (what crunches under it).
local ground = {}
local function column(x, y, z) return math.floor(x / 32) .. "/" .. math.floor(y / 32) .. "/" .. math.floor(z / 64) end
local function lay(piece)
    if piece.lies then return end
    local v = piece.position
    piece.lies = column(v.x, v.y, v.z)
    ground[piece.lies] = (ground[piece.lies] or 0) + (piece.weight or 1)
end
local function pick(piece)
    local at = piece.lies
    if not at then return end
    piece.lies = nil
    local left = (ground[at] or 0) - (piece.weight or 1)
    ground[at] = left > 0 and left or nil
end
local function lies(x, y, z, who)
    return grains.Under(who) or ground[column(x, y, z + 8)] ~= nil or ground[column(x, y, z - 8)] ~= nil or crumbs.Lies(x, y, z)
end
local function erase(piece)
    expiry.Remove(piece)
    unmerge(piece);pick(piece)
    if piece.native then
        if not piece.nativeSleeping then nativeMoving = nativeMoving - 1 end
        natives[piece.native] = nil
        if stepBusy then removals[piece.native] = true
        else world.api.Remove(piece.native);poses[piece.native] = nil end
    end
    fallback.Remove(piece)
    individual.RetirePiece(piece)
    individual.Remove(piece)
    pieces[piece.id], pending[piece.id], shrinking[piece.id] = nil, nil, nil
    count = count - 1
    represented = represented - (piece.weight or 1)
end
local function oldest()
    while first <= last do
        local id = order[first];order[first], first = nil, first + 1
        if pieces[id] then return pieces[id] end
    end
end
local function trim(target)
    while represented > target do local p = oldest();if not p then break end;erase(p) end
end
local function merge(piece)
    if not piece.shrink then batches.Add(piece);lay(piece) end
end
local function physics(piece)
    if backend == "jolt" then
        local g = piece.geometry
        local id
        if g.hulls then id = world.api.SpawnGroup(g.hulls, piece.position, piece.angles, piece.velocity, piece.spin)
        else id = world.api.Spawn(g.hull, piece.position, piece.angles, piece.velocity, piece.spin, piece.minimumSize or 8) end
        if not id then return false end
        piece.native, natives[id] = id, piece
        piece.nativeSleeping, nativeMoving = false, nativeMoving + 1
        poses[id] = {piece.position.x, piece.position.y, piece.position.z, piece.angles.p, piece.angles.y, piece.angles.r, false}
        return true
    elseif backend == "vphysics" then return fallback.Spawn(piece) end
    return false
end
local function failed(reason)
    world.Fail(reason)
    fallbackUnavailable = type(ents.CreateClientProp) ~= "function"
    backend = fallbackUnavailable and "none" or "vphysics"
    stepBusy, removals, impulses = false, {}, {}
    trim(limit())
    for _, p in pairs(pieces) do
        if p.native then poses[p.native], natives[p.native] = nil, nil;p.native = nil end
        unmerge(p);p.sleeping, p.pending, pending[p.id] = false, false, nil
        if not fallback.Spawn(p) then erase(p) end
    end
    nativeMoving = 0;grains.on = false;grains.Clear() -- the crumbs of before stand in
    interactionAvailable, knownInteraction = false, false;scene.Reset()
end
local function ensure()
    if world.state == "new" then
        -- Reserve the hard maximum once so changing the player budget never reimports a map.
        nativeCapacity = 8192
        local cv = GetConVar("sv_gravity")
        world.Begin(nativeCapacity, cv and cv:GetFloat() or 600)
    end
    if world.state == "failed" and backend ~= "vphysics" and not fallbackUnavailable then failed(world.reason) end
end
local function finite(n, max) return isnumber(n) and n == n and math.abs(n) <= max end
local function validVector(v, max)
    return isvector(v) and finite(v.x, max) and finite(v.y, max) and finite(v.z, max)
end
local function push(q)
    createLast=createLast+1;creation[createLast]=q
end
local function wait(q,at) -- kept in order, the next to let go at the end; at most the budget's number of them
    local i=#waiting+1
    while i>1 and waiting[i-1][1]<at do waiting[i]=waiting[i-1];i=i-1 end
    waiting[i]={at,q}
end
local function release() -- those whose moment has come go into the queue of bodies
    local now=CurTime()
    while #waiting>0 and waiting[#waiting][1]<=now do
        local w=waiting[#waiting];waiting[#waiting]=nil
        push(w[2])
    end
end
local function popCreation()
    local q=creation[createFirst]
    if q then
        preview.Remove(q)
        creation[createFirst],createFirst=nil,createFirst+1
        queuedWeight,queuedCount=queuedWeight-q.weight,queuedCount-1
    elseif #waiting>0 then
        q=waiting[#waiting][2];waiting[#waiting]=nil
        preview.Remove(q)
        queuedWeight,queuedCount=queuedWeight-q.weight,queuedCount-1
    end
    if createFirst>createLast then creation,createFirst,createLast={},1,0 end
    if createFirst>8192 then
        local compact={};for i=createFirst,createLast do compact[#compact+1]=creation[i] end
        creation,createFirst,createLast=compact,1,#compact
    end
    return q
end
-- All of a pane of tempered glass comes down. The native world works it out, hangs it in its frame, draws it and makes dice of it
-- (ADR 0568): none of that is done here or in this frame. r: the pane's record; impact: what struck it, in its own axes. Answers for how many seconds the pane is
-- still to be drawn; nothing when it has to be done here.
function D.Sheet(r, impact)
    if stopped or backend ~= "jolt" or not grains.on or budget:GetInt() <= 0 or not world.api.Sheet or crumbs.amount:GetFloat() <= 0 then return end
    local frame,def=r.frame,r.state.def
    while hung[1] and hung[1]<CurTime()-5 do table.remove(hung,1) end
    if #hung>=46 or not validVector(frame.origin,131072) then return end -- no room: its pieces are worked out here
    hung[#hung+1]=CurTime()
    local flat,area={},NLGlass.Fracture.Area(def.outline)
    for i,p in ipairs(def.outline) do flat[i*2-1],flat[i*2]=p[1],p[2] end
    local speed=impact.speed and impact.speed>0 and impact.speed or math.min(650,math.sqrt(math.max(0,impact.energy)/2))
    local blow={impact.x,impact.y,impact.dx,impact.dy,impact.dz,math.min(speed,3000),impact.kind=="sharp" and 1 or 0}
    for i,p in ipairs(impact.parts or {}) do if i<=16 then blow[i*3+5],blow[i*3+6],blow[i*3+7]=p.x,p.y,p.r end end
    local tint=NLGlass.Look.Tint(frame.material)
    coming[#coming+1]={flat,frame.origin,frame.angles,blow,{def.thickness,NLGlass.Look.Half(def.thickness)+.03,tint,
        math.floor(math.min(20000,math.Clamp(area/crumbs.DIE,120,crumbs.MOST)*crumbs.amount:GetFloat())),impact.seed or 1,
        math.Clamp((area/crumbs.DIE/crumbs.MOST)^(1/3),1,1.5)}} -- the glass of a large front is thick: fewer dice, and larger ones
    rested=false
    crumbs.Blow(frame,impact,speed,area)
    return .034 -- until the first of it is there; what the web has not reached yet is clear glass that nobody misses for two pictures
end
function D.Spawn(frame, fragments, impact, traceID)
    if stopped then return end
    if type(frame) ~= "table" or type(fragments) ~= "table" or not isvector(frame.origin) or not isangle(frame.angles) then return end
    if not validVector(frame.origin, 131072) or not finite(frame.angles.p, 36000) or
        not finite(frame.angles.y, 36000) or not finite(frame.angles.r, 36000) then return end
    if budget:GetInt() <= 0 then return end
    ensure()
    local max = limit()
    if max == 0 then return end
    local c = frame.color or color_white
    if type(c) ~= "table" or not finite(c.r, 100000) or not finite(c.g, 100000) or
        not finite(c.b, 100000) or not finite(c.a, 100000) then return end
    local color = Color(clamp(c.r, 0, 255), clamp(c.g, 0, 255), clamp(c.b, 0, 255), clamp(c.a, 0, 255))
    local materialName = type(frame.material) == "string" and #frame.material <= 256 and frame.material or NLGlass.Look.Clear
    local material = NLGlass.Look.Lying(materialName, NLGlass.Look.Material(materialName))
    local size = GetConVar("rtx_glass_shard_size")
    local minimumSize = world.api and world.api.ReadSounds and 1 or clamp(size and size:GetFloat() or 8, 4, 64)
    local valid={}
    for i = math.max(1, #fragments - max + 1), #fragments do
        local f = fragments[i]
        if type(f) == "table" and (f.velocity == nil or validVector(f.velocity, 100000)) and
            (f.spin == nil or validVector(f.spin, 36000)) and (f.delay == nil or finite(f.delay, 1e6)) and
            (f.drawn == nil or finite(f.drawn, 64) and f.drawn >= .01) then
            valid[#valid+1]=f
        end
    end
    local now=CurTime()
    valid=crumbs.Break(frame,valid,impact,now) -- the finest of them are no bodies
    demand=math.max(0,demand-math.max(0,now-demandStamp)*256)+#valid;demandStamp=now
    local eye
    if view.ready or EyePos then
        local focus=view.ready and Vector(view.x,view.y,view.z) or EyePos()
        if validVector(focus,131072) then
            local p=WorldToLocal(focus,angle_zero,frame.origin,frame.angles);eye={p.x,p.y,p.z}
        end
    end
    local coarse=world.api and world.api.SpawnGroup and (demand>192 or nativeMoving>256)
    local packed=detail.Pack(valid,1,#valid,coarse,eye)
    local context={origin=frame.origin,angles=frame.angles,color=color,material=material,materialName=materialName,
        minimum=minimumSize,born=now,blastSerial=blastSerial,traceID=traceID,receivedFrame=FrameNumber()}
    -- Body construction prioritizes impact distance with camera distance as a deterministic
    -- tie breaker. Everything else is already visible through the shared ballistic preview.
    local localHit=impact and WorldToLocal(impact,angle_zero,frame.origin,frame.angles)
    for index,q in ipairs(packed) do
        local f=q.parts[1];local x,y=0,0
        for _,v in ipairs(f.poly) do x=x+(v[1] or v.x);y=y+(v[2] or v.y) end
        x,y=x/#f.poly,y/#f.poly
        q.priority=(localHit and (x-localHit.x)^2+(y-localHit.y)^2 or 0)+(eye and ((x-eye[1])^2+(y-eye[2])^2)*.01 or 0)
        q.index=index
    end
    table.sort(packed,function(a,b)
        local da,db=a.parts[1].delay or 0,b.parts[1].delay or 0
        if math.abs(da-db)>.03 then return da<db end
        return a.priority<b.priority or (a.priority==b.priority and a.index<b.index)
    end)
    preview.Add(packed,context)
    for _,q in ipairs(packed) do
        q.weight,q.context=#q.parts,context
        while queuedWeight+q.weight>max do if not popCreation() then break end end
        trim(math.max(0,max-queuedWeight-q.weight))
        local delay=q.parts[1].delay or 0
        if delay>0 then wait(q,now+delay) else push(q) end
        queuedWeight,queuedCount=queuedWeight+q.weight,queuedCount+1
        metrics.creation_peak_pending=math.max(metrics.creation_peak_pending or 0,queuedCount)
        if q.weight>1 then metrics.grouped_fragments=(metrics.grouped_fragments or 0)+q.weight end
    end
    metrics.creation_pending=queuedCount
end
local function buildCreation()
    release()
    if createFrame==fallbackFrame then return end
    createFrame=fallbackFrame
    local before,made,vertices=SysTime(),0,0
    while createFirst<=createLast and made<24 and vertices<8192 do
        local nextQ=creation[createFirst];local estimated=0
        for _,part in ipairs(nextQ.parts) do estimated=estimated+(part.field and 40 or 12)*#part.poly-12 end
        if made>0 and vertices+estimated>8192 then break end
        local q=popCreation();local c,f=q.context,q.parts[1]
        local life=lifetime:GetFloat()
        if life<=0 or CurTime()-c.born<life then
            local near=not view.ready or (c.origin.x-view.x)^2+(c.origin.y-view.y)^2+(c.origin.z-view.z)^2<1200^2
            local g=q.weight>1 and geometry.Group(q.parts,c.color) or geometry.Geometry(f.poly,f.drawn or f.thickness,c.color,f.field,near,f.craze)
            if g then
                local position,a=LocalToWorld(g.center,angle_zero,c.origin,c.angles)
                local offset,agedVelocity
                if q.preview then offset,agedVelocity=preview.Offset(q.preview);position=position+offset end
                serial=serial+1
                local velocity,spin=f.velocity or vector_origin,f.spin or vector_origin
                if q.weight>1 then
                    velocity,spin=Vector(),Vector()
                    for _,part in ipairs(q.parts) do
                        velocity=velocity+(part.velocity or vector_origin)/q.weight
                        spin=spin+(part.spin or vector_origin)/q.weight
                    end
                end
                if agedVelocity then velocity=velocity+agedVelocity-q.preview.velocity end
                local px,py,pz,kicks=position.x,position.y,position.z,0
                for i=#blastHistory,1,-1 do
                    local e=blastHistory[i];if e[1]<=c.blastSerial then break end
                    local dx,dy,dz=px-e[2],py-e[3],pz-e[4];local distance=math.sqrt(dx*dx+dy*dy+dz*dz)
                    if distance<e[5] then
                        local direction=distance>.001 and Vector(dx/distance,dy/distance,dz/distance) or Vector(0,0,1)
                        velocity=velocity+direction*(e[6]*(1-distance/e[5]));kicks=kicks+1
                        if kicks==8 then break end
                    end
                end
                local p={id=serial,geometry=g,position=position,angles=a,velocity=velocity,spin=spin,weight=q.weight,
                    born=CurTime(),ageBorn=c.born,color=c.color,material=c.material,materialName=c.materialName,
                    matrix=Matrix(),scale=Vector(1,1,1),poseDirty=true,sleeping=false,mass=g.mass,
                    minimumSize=c.minimum==1 and 1 or (finite(f.minimum_size,64) and f.minimum_size>=4 and f.minimum_size or c.minimum)}
                if f.burst then p.burst=f.burst;f.burst.hold=f.burst.hold+1-q.weight end
                local ok,mesh,rim=pcall(geometry.Build,g)
                if ok then
                    p.mesh,p.rim=mesh,rim;pieces[p.id],count,represented=p,count+1,represented+q.weight
                    last=last+1;order[last]=p.id;individual.Add(p);expiry.Add(p)
                    if not physics(p) then erase(p)
                    elseif grains.on and p.native and f.shed and q.weight==1 then
                        world.api.Shed(p.native,f.shed,26+math.min(120,velocity:Length()*.3))
                    end
                    if D.Observe then D.Observe("body",c.traceID,FrameNumber(),CurTime(),c.receivedFrame,queuedCount) end
                end
                vertices=vertices+g.size
            end
        end
        made=made+1
        if SysTime()-before>=.0009 then break end
    end
    metrics.created_last,metrics.creation_ms=made,(SysTime()-before)*1000
    metrics.creation_peak_ms=math.max(metrics.creation_peak_ms or 0,metrics.creation_ms)
end
-- Server-supplied, Source-clipped pellet traces. Queue at most 32 and apply at most eight per frame.
function D.Ray(from, to, damage, radius)
    radius = radius or 0
    if stopped or not interact:GetBool() or count == 0 and not grains.Lies() or backend ~= "jolt" or not interactionAvailable or
        not validVector(from, 131072) or not validVector(to, 131072) or not finite(damage, 10000) or damage <= 0 or
        not finite(radius, 16) or radius < 0 or (to - from):LengthSqr() > (radius > 0 and 256 or 131072) ^ 2 then return end
    if #rays == 32 then table.remove(rays, 1);metrics.rays_dropped = (metrics.rays_dropped or 0) + 1 end
    rays[#rays + 1] = {from, to, damage, CurTime() + .5, radius}
end
-- Start the map import ahead of the first break (a map with glass, a spawned pane), so the first
-- pieces do not wait for the world while the player looks at them.
function D.Prepare()
    if stopped or budget:GetInt() <= 0 then return end
    ensure()
    crumbs.Prepare()
    -- A clip's first play stops the game for a millisecond or more, and a break begins three at once: read them now.
    if NLSounds and NLSounds.Ready then NLSounds.Ready("glass.") end
end
function D.Impulse(origin, radius, speed)
    if stopped or not validVector(origin, 131072) or not isnumber(radius) or not isnumber(speed) or radius ~= radius or speed ~= speed or
        radius <= 0 or radius > 131072 or speed < 0 or speed > 100000 then return end
    if preview.Impulse(origin,radius,speed) then -- what still held in its frame goes now, before the rest
        local hold,go={},{}
        for _,w in ipairs(waiting) do
            if w[2].preview and w[2].preview.loose then w[1]=CurTime();go[#go+1]=w else hold[#hold+1]=w end
        end
        for _,w in ipairs(go) do hold[#hold+1]=w end
        waiting=hold
    end
    blastSerial=blastSerial+1
    if queuedCount>0 then
        if #blastHistory==64 then table.remove(blastHistory,1) end
        blastHistory[#blastHistory+1]={blastSerial,origin.x,origin.y,origin.z,radius,speed}
    else blastHistory={} end
    if backend == "jolt" then
        -- Queue engine-independent mutations while a worker owns the world. Bound the event queue.
        if #impulses >= 64 then table.remove(impulses, 1) end
        impulses[#impulses + 1] = {Vector(origin.x, origin.y, origin.z), radius, speed}
    elseif backend == "vphysics" then
        for _, p in pairs(pieces) do fallback.Impulse(p, origin, radius, speed) end
    end
    for _, p in pairs(pieces) do
        local delta = p.position - origin
        local distance = delta:Length()
        if distance < radius then
            unmerge(p);p.sleeping = false
            if p.pending then
                local direction = distance > .001 and delta / distance or Vector(0, 0, 1)
                p.velocity = p.velocity + direction * (speed * (1 - distance / radius))
            end
        end
    end
end
-- A bottle or a jar has burst: its crumbs only, the game has its pieces.
function D.Shed(origin, velocity, radius)
    if stopped or not validVector(origin, 131072) or not validVector(velocity, 100000) or not finite(radius, 255) or radius <= 0 then return end
    crumbs.Burst(origin, velocity, radius, CurTime())
end
function D.Clear()
    -- Cleanup is the one lifecycle boundary allowed to join an in-flight physics step.
    if world.state == "ready" then world.api.Clear();stepBusy = false end
    for _, piece in pairs(pieces) do piece.native = nil;erase(piece) end
    preview.Clear(individual.Retire);audio.Clear();crumbs.Clear();grains.Clear()
    batches.Clear()
    individual.ClearRetired()
    expiry.Clear();scene.Reset()
    pieces, order, poses, changed = {}, {}, {}, {}
    natives, pending, shrinking, removals, impulses = {}, {}, {}, {}, {}
    rays, damageQueue, damageByID, damageFirst, damageLast = {}, {}, {}, 1, 0
    creation,createFirst,createLast,createFrame={},1,0,-1
    waiting,ground,landed,coming,hung={},{},{},{},{}
    represented,queuedWeight,queuedCount,demand,demandStamp=0,0,0,0,0
    blastHistory,blastSerial={},0
    for _, key in ipairs({"splits", "splits_bullet", "splits_blast", "splits_body", "splits_fall", "splits_melee", "split_ms", "split_peak_ms", "damage_dropped", "rays_dropped",
        "created_last","creation_ms","creation_peak_ms","creation_peak_pending","grouped_fragments"}) do metrics[key] = 0 end
    thinkTime, drawTime, drawCalls = window(), window(), window()
    currentFrame, currentDrawTime, currentDrawCalls = nil, 0, 0
    metrics.culled_pieces, metrics.draw_calls_current = 0, 0
    first, last, count, expiryCursor, stepElapsed, nativeMoving = 1, 0, 0, 1, 0, 0
end
function D.Count() return count + queuedCount end
function D.Backend() return backend end
function D.Stats()
    metrics.live, metrics.moving, metrics.sleeping, metrics.pending, metrics.batches, metrics.merged = count, 0, 0, 0, 0, 0
    for _, p in pairs(pieces) do
        if p.pending then metrics.pending = metrics.pending + 1
        elseif p.sleeping then metrics.sleeping = metrics.sleeping + 1
        else metrics.moving = metrics.moving + 1 end
        if p.area and p.area.included[p.id] then metrics.merged = metrics.merged + 1 end
    end
    metrics.batches, metrics.merged = batches.Count()
    metrics.fragments,metrics.creation_pending,metrics.creation_fragments=represented,queuedCount,queuedWeight
    metrics.retired_individual,metrics.released_individual=individual.retireLast-individual.retireFirst+1,individual.released
    metrics.pending=metrics.pending+queuedCount-#waiting
    metrics.waiting,metrics.crumbs,metrics.carpets=#waiting,crumbs.flying,crumbs.carpets
    metrics.grains,metrics.grains_why=grains.on,grains.reason
    metrics.rebuilds, metrics.rebuild_vertices = batches.rebuilds, batches.vertices
    metrics.rebuild_ms, metrics.upload_ms = batches.tick_ms or 0, batches.upload_ms or 0
    metrics.rebuild_peak_ms, metrics.upload_peak_ms = batches.tick_peak_ms or 0, batches.upload_peak_ms or 0
    metrics.retiring_meshes = batches.retireLast - batches.retireFirst + 1
    metrics.think_ms, metrics.draw_ms = thinkTime.sum / math.max(1, thinkTime.count), drawTime.sum / math.max(1, drawTime.count)
    metrics.think_last_ms, metrics.draw_last_ms = thinkTime.last, drawTime.last
    metrics.think_peak_ms, metrics.draw_peak_ms = thinkTime.peak, drawTime.peak
    metrics.draw_calls, metrics.draw_calls_avg = drawCalls.last, drawCalls.sum / math.max(1, drawCalls.count)
    metrics.think_samples, metrics.draw_samples = thinkTime.count, drawTime.count
    metrics.worker_busy = stepBusy
    metrics.collision_flags = knownFlags
    metrics.interaction, metrics.interaction_available = knownInteraction, interactionAvailable
    metrics.scene_bodies, metrics.scene_candidates, metrics.scene_queries = scene.bodies, scene.candidates, scene.queries
    metrics.capture_ms, metrics.scene_cooks = scene.capture_ms, scene.cooks
    metrics.capture_peak_ms = scene.capture_peak_ms
    metrics.scene_examined, metrics.scene_fast_candidates, metrics.scene_fast_bodies = scene.examined, scene.fast_candidates, scene.fast_bodies
    metrics.scene_fast_boxes, metrics.scene_peak_bodies = scene.fast_boxes, scene.peak_bodies
    metrics.damage_pending, metrics.ray_pending = math.max(0, damageLast - damageFirst + 1), #rays
    metrics.preview_draws,metrics.preview_uploads=preview.draws,preview.uploads
    metrics.sounds_received,metrics.sounds_played,metrics.sounds_culled,metrics.sounds_limited=audio.received,audio.played,audio.culled,audio.limited
    if backend == "jolt" then world.api.Stats(nativeStats) end
    metrics.backend, metrics.native, metrics.skipped_models = backend, nativeStats, world.skipped
    return metrics
end
-- Read-only, bounded QA access. Ordinary rendering never requests per-piece motion tables.
function D.Diagnostics(maximum)
    if backend~="jolt" or not world.api.ReadMotion then return nil,"unavailable" end
    -- A moving manager dispatches again in every Think. Poll non-blockingly here too;
    -- otherwise a PostRender diagnostic can never see an idle boundary, even after the
    -- worker has finished. Ordinary rendering does not request this QA-only accessor.
    if stepBusy then
        local done,why=world.api.PollStep()
        if not done then return nil,why or "busy" end
        stepBusy=false
    end
    maximum=finite(maximum,100000) and clamp(math.floor(maximum),1,256) or 256
    local ids={}
    for i=first,last do local p=pieces[order[i]]
        if p and p.native then ids[#ids+1]=p.native;if #ids>=maximum then break end end
    end
    return world.api.ReadMotion(ids)
end
function D.Shutdown() D.Clear();world.Shutdown();stopped, backend = true, "none" end
local function fractures()
    local events, reason = world.api.ReadDamage()
    if events == nil then failed(reason);return end
    for _, event in ipairs(events or {}) do
        if not damageByID[event[1]] then
            if damageLast - damageFirst + 1 >= 64 then
                local old = damageQueue[damageFirst];damageByID[old[1]] = nil
                damageQueue[damageFirst], damageFirst = nil, damageFirst + 1
                metrics.damage_dropped = (metrics.damage_dropped or 0) + 1
            end
            damageLast = damageLast + 1;damageQueue[damageLast] = event;damageByID[event[1]] = true
        end
    end
    local start, processed, now = SysTime(), 0, CurTime()
    metrics.split_ms = 0
    -- One binary replacement per frame; no secondary burst grows with the size of a falling pile.
    while damageFirst <= damageLast and processed < 1 do
        local event = damageQueue[damageFirst];damageQueue[damageFirst], damageFirst = nil, damageFirst + 1
        damageByID[event[1]] = nil
        local parent = natives[event[1]]
        -- What only falls breaks once, in four at most, when it is as large as a hand, and not more than two dozen in a
        -- second: a window that came down whole became four times as many pieces within a second, each drawn twice.
        -- What is struck breaks as small as one likes.
        local falls = event[3] == 8
        if falls and now - fallStamp > 1 then fallStamp, fallCount = now, 0 end
        if parent and parent.burst then parent.speed, landed[#landed + 1] = parent.speed or 160, parent -- dice, not splinters
        elseif parent and falls and (parent.fallen or parent.geometry.area < D.FALL_AREA or fallCount >= D.FALL_SPLITS) then -- it lies as it fell
        elseif parent and limit() >= 2 and world.api.CanSplit(parent.native, parent.minimumSize) then
            if falls then fallCount = fallCount + 1 end
            local maximum=math.min(world.api.ReadSounds and (falls and 4 or 6) or 2,limit())
            -- The parent is being replaced. Evict the oldest *remaining* piece for the extra child.
            -- Temporarily skip a parent at the head, so a hit cannot simply erase it at budget.
            while represented+queuedWeight+maximum-1>limit() do
                local victim = oldest()
                if victim == parent then
                    victim = oldest();first = first - 1;order[first] = parent.id
                end
                if victim then erase(victim) elseif not popCreation() then break end
            end
            if pieces[parent.id] then
                local children, err = world.api.Split(parent.native, parent.minimumSize,maximum)
                if children == nil then failed(err);return end
                if children then
                    erase(parent)
                    local field = shape.Field(parent.id, {}, nil) -- bent like any crack, and tied to no frame
                    field.loose = true
                    local shed, floor = crumbs.Split(parent, now)
                    for _, f in ipairs(children) do
                        if shed == true then world.api.Shed(f.id, math.Clamp(math.floor(NLGlass.Fracture.Area(f.poly) * .22), 2, 12), 90) end
                        local chip = shed and crumbs.Chip(shed, floor, f.position, f.velocity, NLGlass.Fracture.Area(f.poly))
                        local g = not chip and geometry.Geometry(f.poly, f.thickness, parent.color, field, nil, parent.geometry.craze)
                        local ok, mesh, rim = false, nil, nil
                        if g then ok, mesh, rim = pcall(geometry.Build, g) end
                        if ok then
                            serial = serial + 1
                            local p = {id = serial, native = f.id, nativeSleeping = false, geometry = g, mesh = mesh, rim = rim,
                                position = Vector(unpack(f.position)), angles = Angle(unpack(f.angles)),
                                velocity = Vector(unpack(f.velocity)), spin = Vector(unpack(f.spin)),
                                material = parent.material, materialName = parent.materialName, color = parent.color,
                                matrix = Matrix(), scale = Vector(1, 1, 1), poseDirty = true, sleeping = false,
                                born = CurTime(), ageBorn = parent.ageBorn or parent.born, minimumSize = parent.minimumSize, mass = g.mass, fallen = falls or parent.fallen}
                            pieces[p.id], natives[p.native], count, nativeMoving,represented = p, p, count + 1, nativeMoving + 1,represented+1
                            poses[p.native] = {p.position.x, p.position.y, p.position.z, p.angles.p, p.angles.y, p.angles.r, false}
                            last = last + 1;order[last] = p.id;individual.Add(p);expiry.Add(p)
                        else world.api.Remove(f.id) end
                    end
                    metrics.splits = (metrics.splits or 0) + 1
                    for i, kind in ipairs({"bullet", "blast", "body", "fall", "melee"}) do
                        if math.floor(event[3] / 2 ^ (i - 1)) % 2 == 1 then
                            metrics["splits_" .. kind] = (metrics["splits_" .. kind] or 0) + 1
                        end
                    end
                end
                processed = processed + 1
            end
        end
        if SysTime() - start >= .00075 then break end
    end
    metrics.split_ms = (SysTime() - start) * 1000
    metrics.split_peak_ms = math.max(metrics.split_peak_ms or 0, metrics.split_ms)
    if damageFirst > damageLast then damageQueue, damageByID, damageFirst, damageLast = {}, {}, 1, 0 end
    if damageFirst > 128 then
        local compact = {};for i = damageFirst, damageLast do compact[#compact + 1] = damageQueue[i] end
        damageQueue, damageFirst, damageLast = compact, 1, #compact
    end
end
-- Nothing is broken and nothing is on its way. One whole tick that ends so has told the native world, the server and the
-- sounds; the ticks after it would only ask them again.
local function wantedFlags()
    return clamp(collisionFlags:GetInt(), 0, 15) + (grains.on and grains.Share() > 0 and 16 or 0) -- 16: soles
end
local function nothingLeft()
    return not grains.Waiting() and not grains.Lies() and #coming == 0 and count == 0 and queuedCount == 0 and not stepBusy and #impulses == 0 and #rays == 0 and next(removals) == nil and
        next(pending) == nil and damageFirst > damageLast and scene.bodies == 0 and knownFlags == wantedFlags() and
        (not interactionAvailable or knownInteraction == interact:GetBool())
end
local function nativeTick()
    local due = grains.Due()
    if rested and not due and nothingLeft() then return end
    -- Only dice lie there and nothing near them moves: that is looked at ten times a second, when the scene looks round, not in every frame.
    if count == 0 and scene.quiet and CurTime() < scene.again and not due and not stepBusy and not grains.Waiting() and #coming == 0 and
        #impulses == 0 and #rays == 0 and #landed == 0 and queuedCount == 0 and next(pending) == nil and next(removals) == nil and damageFirst > damageLast and
        knownFlags == wantedFlags() and (not interactionAvailable or knownInteraction == interact:GetBool()) and
        not (grains.carried > 0 and scene.Stirs()) then return end
    rested = false
    stepElapsed = math.min(.25, stepElapsed + math.min(FrameTime(), .25))
    if stepBusy then
        local done, reason = world.api.PollStep()
        if done == nil then failed(reason);return end
        if not done then return end
        stepBusy = false
    end
    for id in pairs(removals) do world.api.Remove(id);poses[id], removals[id] = nil, nil end
    grains.Read(scene.Owner)
    local cv = GetConVar("sv_gravity")
    local ok, reason = world.api.SetGravity(cv and cv:GetFloat() or 600)
    if ok and knownFlags ~= wantedFlags() then
        knownFlags = wantedFlags();scene.Feet = knownFlags >= 16 and grains.Feet or nil
        if world.api.SetCollisionFlags then ok, reason = world.api.SetCollisionFlags(knownFlags) end
    end
    if not ok then failed(reason);return end
    if world.api.SetSounds then world.api.SetSounds(audio.setting:GetBool());audio.Drain(world.api) end
    if interactionAvailable and knownInteraction ~= interact:GetBool() then
        knownInteraction = interact:GetBool();ok, reason = world.api.SetInteraction(knownInteraction)
        rays, damageQueue, damageByID, damageFirst, damageLast = {}, {}, {}, 1, 0;scene.Reset()
        if not ok then failed(reason);return end
    end
    if NLGlass and NLGlass.Bullets and NLGlass.Bullets.Update then
        NLGlass.Bullets.Update(world.api, knownInteraction and (count > 0 or grains.Lies()))
    end
    for i = 1, #coming do
        local s = coming[i];coming[i] = nil
        world.api.Sheet(s[1], s[2], s[3], s[4], s[5]);grains.busy = true
    end
    for i = 1, #impulses do
        local event = impulses[i]
        ok, reason = world.api.Impulse(event[1], event[2], event[3])
        if not ok then failed(reason);return end
        impulses[i] = nil
    end
    if knownInteraction then
        for _ = 1, math.min(8, #rays) do
            local r = table.remove(rays, 1)
            if r[4] >= CurTime() then
                if r[5] > 0 and world.api.Melee then
                    ok, reason = world.api.Melee(r[1], r[2], math.min(1e9, r[3] * 16000), clamp(r[3] * 20, 80, 1200), r[5])
                -- A bullet concentrates its energy: 60000 per damage point lets a pistol round (8) split
                -- a whole fallen slab (about 350000 needed) and an SMG round (4-5) all but the largest.
                -- At 12000 per point only small pieces split (PoC R8 21-glass-r8).
                else ok, reason = world.api.Ray(r[1], r[2], math.min(1e9, r[3] * 60000), clamp(r[3] * 20, 80, 1200)) end
                if ok == nil then failed(reason);return end
            end
        end
    end
    local spawned = 0
    for id, p in pairs(pending) do
        p.pending, pending[id] = false, nil
        if not physics(p) then erase(p) end
        spawned = spawned + 1
        if spawned >= 128 then break end
    end
    buildCreation()
    local n
    n, reason = world.api.ReadPoses(poses, changed)
    if n == nil then failed(reason);return end
    metrics.pose_updates = n
    for i = 1, n do
        local id = changed[i]
        local p = natives[id]
        if p then
            local row = poses[id]
            if p.burst then -- a clump of tempered glass holds together until it meets something: the fall ends at once
                local now,at = CurTime(),p.position
                local dt = now - (p.seen or now)
                if dt > 0 then
                    local fall = (at.z - row[3]) / dt
                    if p.fall and p.fall > 45 and fall < p.fall * .55 or row[7] then
                        p.velocity = Vector((row[1] - at.x) / dt, (row[2] - at.y) / dt, 0)
                        p.speed, landed[#landed + 1] = p.fall or 45, p
                    end
                    p.fall = fall
                end
                p.seen = now
            end
            if p.nativeSleeping ~= row[7] then nativeMoving = nativeMoving + (row[7] and -1 or 1) end
            p.nativeSleeping = row[7]
            p.position:SetUnpacked(row[1], row[2], row[3]);p.angles:SetUnpacked(row[4], row[5], row[6])
            p.poseDirty = true
            if p.sleeping and not row[7] then unmerge(p);pick(p) end
            p.sleeping = row[7]
            if p.sleeping then merge(p) end
        end
    end
    for _ = 1, math.min(#landed, 16) do
        local p = table.remove(landed)
        if pieces[p.id] == p and p.burst and crumbs.Dice(p, p.speed) then p.burst = nil;erase(p) else p.burst = nil end
    end
    local sceneMoved = 0
    scene.quiet, scene.again = true, CurTime() + .1 -- (nobody is asked: nothing gives way)
    if knownInteraction then
        fractures()
        if backend ~= "jolt" then return end
        if count > 0 or grains.Lies() and (grains.Share() > 0 or grains.busy or grains.carried > 0) then
            scene.shards, scene.carries = count > 0, grains.bears
            sceneMoved, reason = scene.Capture(world.api, stepElapsed, knownFlags)
            if sceneMoved == nil then failed(reason);return end
        elseif scene.bodies > 0 then world.api.SyncBodies({}, .016);scene.Reset() end
    end
    if grains.on then grains.Hand(EyePos(), clamp(lifetime:GetFloat(), 0, 86400), crumbs.amount:GetFloat()) end
    if nativeMoving == 0 and sceneMoved == 0 and not grains.busy and not due then stepElapsed, rested = 0, nothingLeft();return end -- settled scenes keep their fast path
    if due and nativeMoving == 0 and sceneMoved == 0 and not grains.busy then stepElapsed = math.max(stepElapsed, due) end -- they only grow old
    ok, reason = world.api.BeginStep(stepElapsed)
    stepElapsed = 0
    if not ok then failed(reason);return end
    stepBusy = true
end
local function age()
    local life, now = clamp(lifetime:GetFloat(), 0, 86400), CurTime()
    if life ~= knownLife then
        for _, p in pairs(shrinking) do p.shrink = nil;if p.sleeping then merge(p) end end
        shrinking, expiryCursor, knownLife = {}, first, life
        expiry.Clear()
        for _, p in pairs(pieces) do if p.ageBorn then expiry.Add(p) end end
    end
    if life > 0 then
        while true do
            local p = expiry.PopBefore(now - life + 1)
            if not p then break end
            unmerge(p);shrinking[p.id] = p
        end
        -- Birth order is monotonic. Only the final-second cohort needs per-frame lifetime work.
        expiryCursor = math.max(expiryCursor, first)
        while expiryCursor <= last do
            local p = pieces[order[expiryCursor]]
            if p and p.born + life - now >= 1 then break end
            if p then unmerge(p);shrinking[p.id] = p end
            expiryCursor = expiryCursor + 1
        end
        for _, p in pairs(shrinking) do
            local remaining = (p.ageBorn or p.born) + life - now
            if remaining <= 0 then erase(p) else p.shrink = remaining end
        end
    end
end
local function think()
    if stopped then return end
    local before = SysTime()
    metrics.created_last,metrics.creation_ms=0,0
    fallbackFrame = fallbackFrame + 1;advanceFrame()
    world.Tick()
    if world.state == "ready" and backend ~= "jolt" then
        backend = "jolt"
        world.api.SetCollide(true)
        grains.Open(world.api)
        interactionAvailable = type(world.api.SetInteraction) == "function" and type(world.api.SyncBodies) == "function" and
            type(world.api.ReadRegions) == "function" and type(world.api.ReadDamage) == "function" and
            type(world.api.Ray) == "function" and type(world.api.Split) == "function" and type(world.api.CanSplit) == "function"
    elseif world.state == "failed" and backend ~= "vphysics" and not fallbackUnavailable then failed(world.reason) end
    trim(math.max(0,limit()-queuedWeight))
    while queuedWeight>limit() do if not popCreation() then break end end
    if backend == "jolt" then nativeTick()
    elseif backend == "vphysics" then
        buildCreation()
        for _, p in pairs(pieces) do
            local asleep = p.sleeping
            if not fallback.Update(p) then erase(p)
            else
                if not asleep or not p.sleeping then p.poseDirty = true end
                if asleep and not p.sleeping then unmerge(p);pick(p)
                elseif p.sleeping then merge(p) end
            end
        end
    end
    age()
    crumbs.Tick(lifetime:GetFloat())
    if count > 0 or crumbs.carpets > 0 or grains.Lies() then audio.Walk(lies) end
    batches.Tick(individual)
    individual.Tick()
    if first > 8192 or last > 32768 then
        local compact = {}
        for i = first, last do if pieces[order[i]] then compact[#compact + 1] = order[i] end end
        order, first, last, expiryCursor = compact, 1, #compact, 1
    end
    sample(thinkTime, (SysTime() - before) * 1000)
end
hook.Add("Think", "NLGlass.Debris", think)
hook.Add("PostDrawTranslucentRenderables", "NLGlass.Debris", function(depth, sky)
    if stopped or depth or sky then return end
    local before = SysTime()
    advanceFrame()
    if count == 0 and next(preview.live) == nil and next(batches.areas) == nil and next(individual.groups) == nil and crumbs.flying == 0 and crumbs.carpets == 0 then
        view.CaptureOrigin() -- D.Spawn asks where the last view was
        return
    end
    view.Capture()
    NLGlass.Look.Pass()
    local settledCalls, settledCulled = batches.Draw(view)
    local movingCalls, movingCulled = individual.Draw(view)
    local previewCalls=preview.Draw(individual.Retire,view)+crumbs.Draw(view)
    if previewCalls>0 and D.Observe then D.Observe("preview",nil,FrameNumber(),CurTime(),previewCalls) end
    currentDrawCalls = currentDrawCalls + settledCalls + movingCalls+previewCalls
    currentDrawTime = currentDrawTime + (SysTime() - before) * 1000
    metrics.culled_pieces = metrics.culled_pieces + settledCulled + movingCulled
    metrics.draw_calls_current = currentDrawCalls
end)
hook.Add("PreCleanupMap", "NLGlass.Debris", D.Clear)
hook.Add("ShutDown", "NLGlass.Debris", D.Shutdown)
return D
