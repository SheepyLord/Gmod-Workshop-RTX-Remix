-- MIT. Server-observed hits; clients advertise bounded live-piece interest, never damage.
NLGlass = NLGlass or {}
local B = { sent = 0, limited = 0, regions = {}, clients = setmetatable({}, {__mode = "k"}) }
NLGlass.Bullets = B
local NET, INTEREST = "nlglass_debris_hit", "nlglass_debris_interest"
local function numbers(v)
    if not isvector(v) then return end
    local x, y, z = v.x, v.y, v.z
    if x == x and y == y and z == z and math.max(math.abs(x), math.abs(y), math.abs(z)) <= 131072 then return x, y, z end
end
if CLIENT then
    local nextSend, active = 0, false
    net.Receive(NET, function()
        local from, to, damage = net.ReadVector(), net.ReadVector(), net.ReadFloat()
        local radius = net.ReadUInt(5)
        if NLGlassDebris and NLGlassDebris.Ray then NLGlassDebris.Ray(from, to, damage, radius) end
    end)
    function B.Update(api, wanted)
        local now = CurTime()
        if now < nextSend and wanted == active then return end
        if not wanted and not active then return end
        local regions = wanted and api.ReadRegions(EyePos and EyePos() or vector_origin) or {}
        if type(regions) ~= "table" then return end
        active, nextSend = wanted, now + 2
        net.Start(INTEREST)
        net.WriteUInt(math.min(32, #regions), 6)
        for i = 1, math.min(32, #regions) do
            local lo, hi = regions[i][1], regions[i][2]
            net.WriteVector(Vector((lo[1]+hi[1])*.5, (lo[2]+hi[2])*.5, (lo[3]+hi[3])*.5))
            net.WriteFloat(math.min(2048, math.sqrt((hi[1]-lo[1])^2+(hi[2]-lo[2])^2+(hi[3]-lo[3])^2)*.5 + 32))
        end
        net.SendToServer()
    end
    return B
end
util.AddNetworkString(NET);util.AddNetworkString(INTEREST)
local cursor, tokens, scans, stamp, shots = 1, 32, 64, CurTime(), setmetatable({}, {__mode = "k"})
local nextLeaseSweep, leases = 0, 0
function B.Clear()
    B.regions, B.sent, B.limited, cursor = {}, 0, 0, 1
    B.clients, leases, nextLeaseSweep = setmetatable({}, {__mode = "k"}), 0, 0
    tokens, scans, stamp, shots = 32, 64, CurTime(), setmetatable({}, {__mode = "k"})
end
net.Receive(INTEREST, function(bits, ply)
    local now = CurTime()
    if not IsValid(ply) or not ply:IsPlayer() or bits < 6 or bits > 4200 then return end
    local old = B.clients[ply]
    if old and now < old.nextUpdate then B.limited = B.limited + 1;return end
    if not old then
        local retained=0;for _ in pairs(B.clients) do retained=retained+1 end
        if retained>=128 then return end
    end
    local count = net.ReadUInt(6)
    -- net.WriteVector compresses each vector to 3-66 bits; with the 32-bit radius a region takes
    -- 35-98 bits. A 128-bit bound refused every real update (PoC, R8 run 14-glass-r8).
    if count > 32 or bits < 6 + count * 35 then return end
    local regions = {}
    for i = 1, count do
        local x,y,z = numbers(net.ReadVector());local radius = net.ReadFloat()
        if not x or radius ~= radius or radius < 1 or radius > 2048 then return end
        regions[i] = {x,y,z,radius*radius}
    end
    B.clients[ply] = {regions = regions, untilTime = now + 6, nextUpdate = now + 1}
    nextLeaseSweep = 0
    if NLGlass.Server and NLGlass.Server.Stir then NLGlass.Server.Stir() end
end)
-- Brief start-up bridge before a new client's first interest update. Never a lifetime authority.
function B.Mark(origin, radius)
    local x,y,z = numbers(origin);if not x then return end
    B.regions[cursor] = {x,y,z,math.max(768,math.min(2048,radius or 768))^2, untilTime = CurTime()+2, origin = origin}
    cursor = cursor % 32 + 1
end
function B.HasInterest()
    local now = CurTime()
    if now >= nextLeaseSweep then
        leases, nextLeaseSweep = 0, now + .25
        for ply,c in pairs(B.clients) do
            if not IsValid(ply) or c.untilTime <= now then B.clients[ply] = nil
            elseif #c.regions > 0 then leases = leases + 1 end
        end
    end
    if leases > 0 then return true end
    for _,r in ipairs(B.regions) do if r.untilTime > now then return true end end
    return false
end
local function overlaps(x,y,z,dx,dy,dz,length2,r)
    local px,py,pz = r[1]-x,r[2]-y,r[3]-z
    local t = math.max(0,math.min(1,(px*dx+py*dy+pz*dz)/length2))
    px,py,pz = px-dx*t,py-dy*t,pz-dz*t
    return px*px+py*py+pz*pz <= r[4]
end
-- R19 (glass F-01): interest regions are the client's own claim, so they only choose which shots
-- could touch its pieces. Whether the player may learn of a shot is decided here, from what the
-- server knows: the path passes within NEAR units of the player's eyes, or its start, its hit or
-- the point where it passes a claimed region is in the PVS of the player or of its view entity (a
-- camera), the places whose gunfire the engine already sends that player.
B.NEAR = 1024
local function inPVS(point, player, view)
    return player:TestPVS(point) or (view ~= nil and view:TestPVS(point))
end
local function reaches(ply, c, from, to, x,y,z, dx,dy,dz, length2)
    local view
    for _,r in ipairs(c.regions) do
        if overlaps(x,y,z,dx,dy,dz,length2,r) then
            if view == nil then
                view = ply:GetViewEntity()
                if not IsValid(view) or view == ply then view = false end
                local ex,ey,ez = numbers(ply:EyePos())
                if ex then
                    local px,py,pz = ex-x,ey-y,ez-z
                    local t = math.max(0,math.min(1,(px*dx+py*dy+pz*dz)/length2))
                    px,py,pz = px-dx*t,py-dy*t,pz-dz*t
                    if px*px+py*py+pz*pz <= B.NEAR*B.NEAR then return true end
                end
                if inPVS(to,ply,view or nil) or inPVS(from,ply,view or nil) then return true end
            end
            local t = math.max(0,math.min(1,((r[1]-x)*dx+(r[2]-y)*dy+(r[3]-z)*dz)/length2))
            if inPVS(Vector(x+dx*t,y+dy*t,z+dz*t),ply,view or nil) then return true end
        end
    end
    return false
end
function B.Forward(entity, from, to, damage, radius, attacker)
    if not IsValid(entity) or not B.HasInterest() then return end
    local x,y,z = numbers(from);local tx,ty,tz = numbers(to)
    if not x or not tx then return end
    local dx,dy,dz = tx-x,ty-y,tz-z
    local length2 = dx*dx+dy*dy+dz*dz
    radius=tonumber(radius) or 0
    if radius~=radius or radius<0 or radius>16 then return end
    if length2 < .001 or length2 > 131072^2 or not isnumber(damage) or damage ~= damage or damage <= 0 then return end
    local now = CurTime();local elapsed = math.max(0,now-stamp);stamp = now
    tokens,scans = math.min(32,tokens+elapsed*64),math.min(64,scans+elapsed*256)
    if scans < 1 then B.limited=B.limited+1;return end
    scans = scans-1
    local shot = shots[entity] or {tokens=8,stamp=now};shots[entity]=shot
    shot.tokens=math.min(8,shot.tokens+math.max(0,now-shot.stamp)*16);shot.stamp=now
    if tokens < 1 or shot.tokens < 1 then B.limited=B.limited+1;return end
    local recipients, found = RecipientFilter(), false
    for ply,c in pairs(B.clients) do
        if IsValid(ply) and c.untilTime > now and reaches(ply,c,from,to,x,y,z,dx,dy,dz,length2) then
            recipients:AddPlayer(ply);found=true
        end
    end
    for _,r in ipairs(B.regions) do
        if r.untilTime > now and overlaps(x,y,z,dx,dy,dz,length2,r) then recipients:AddPVS(r.origin);found=true end
    end
    if not found then return end
    if IsValid(attacker) and attacker:IsPlayer() then recipients:AddPlayer(attacker) end
    tokens,shot.tokens,B.sent=tokens-1,shot.tokens-1,B.sent+1
    net.Start(NET,true);net.WriteVector(from);net.WriteVector(to);net.WriteFloat(math.min(10000,damage))
    net.WriteUInt(math.max(0,math.min(16,radius or 0)),5);net.Send(recipients)
    return true
end
-- A bullet makes its hole and goes on (ADR 0552): who stands behind a window is hit. The engine lets bullets through its own breakable
-- glass; to it a pane of ours is a thing like any other, so the way beyond is a second bullet, from the far side, a little
-- weaker, a tick later. A shot with a callback belongs to a weapon that reckons with walls itself: left alone. Tempered
-- glass that still stands has stopped it. At most three panes in a row and sixteen bullets a tick.
B.PASSES, B.PASS_TICK = 3, 16
local passing, passed, passedTick = 0, 0, -1
local shot = {}
-- Once an entity has fired with a callback in a tick, all it fires in that tick counts as such: penetration code fires
-- plain bullets of its own from inside the callback.
hook.Add("EntityFireBullets", "NLGlass.DebrisBullets", function(entity, data)
    local tick = engine.TickCount()
    local same = shot.entity == entity and shot.tick == tick
    shot.callback = data.Callback ~= nil or same and shot.callback
    shot.entity, shot.tick, shot.distance, shot.hull = entity, tick, data.Distance, data.HullSize
end)
local function ownPenetration(entity)
    if shot.entity == entity and shot.tick == engine.TickCount() then return shot.callback end
    -- Another add-on answered the hook before ours was asked: only a weapon of the engine is known to have none.
    local weapon = entity.GetActiveWeapon and entity:GetActiveWeapon()
    return IsValid(weapon) and weapon:IsScripted()
end
function B.GoOn(entity, data, attacker, damage)
    local hit, trace = data.Trace.Entity, data.Trace
    if ownPenetration(entity) or damage < 1 or not IsValid(hit) or not hit.NLGlassID or hit:GetClass() == "func_breakable" then return end
    local S = NLGlass.Server
    local record = S and S.byEntity[hit]
    if record and record.state.def.kind == "tempered" and not record.state.all then return end
    local depth, tick = passing, engine.TickCount()
    if passedTick ~= tick then passedTick, passed = tick, 0 end
    if depth >= B.PASSES or passed >= B.PASS_TICK then return end
    passed = passed + 1
    local way = trace.HitPos - trace.StartPos
    local length = way:Length()
    local left = math.min(shot.entity == entity and tonumber(shot.distance) or 56756, 56756) - length
    if length < .01 or left < 8 then return end
    way = way * (1 / length)
    local thickness = record and record.state.def.thickness or 1
    local bullet = { Attacker = attacker, Inflictor = data.Inflictor, Damage = damage * .85, Force = (tonumber(data.Force) or 1) * .85,
        Num = 1, Tracer = 0, AmmoType = data.AmmoType, Dir = way, Spread = vector_origin, Src = trace.HitPos + way * (thickness + .5),
        HullSize = shot.entity == entity and shot.hull or nil, Distance = left, IgnoreEntity = hit }
    timer.Simple(0, function()
        if not IsValid(entity) then return end
        passing = depth + 1
        local ok, err = pcall(entity.FireBullets, entity, bullet)
        passing = 0
        if not ok then ErrorNoHalt("[NLGlass] a bullet beyond the glass: " .. tostring(err) .. "\n") end
    end)
end
hook.Add("PostEntityFireBullets", "NLGlass.DebrisBullets", function(entity, data)
    if not IsValid(entity) or type(data) ~= "table" or type(data.Trace) ~= "table" then return end
    if data.Trace.StartSolid or data.Trace.AllSolid then return end
    if NLGlass.Server and NLGlass.Server.Grain and IsValid(data.Trace.Entity) then NLGlass.Server.Grain(data.Trace.Entity, data.Trace.HitPos) end
    local attacker = IsValid(data.Attacker) and data.Attacker or entity
    local damage = tonumber(data.Damage) or 0
    if damage <= 0 and game.GetAmmoID and game.GetAmmoPlayerDamage then
        local ammo = game.GetAmmoID(data.AmmoType or "")
        damage = (attacker:IsNPC() and game.GetAmmoNPCDamage and game.GetAmmoNPCDamage(ammo) or game.GetAmmoPlayerDamage(ammo)) or 0
    end
    B.Forward(entity,data.Trace.StartPos,data.Trace.HitPos,damage,0,attacker)
    B.GoOn(entity,data,attacker,damage)
    -- Do not return a value: other listeners and the actual pellet remain untouched.
end)
hook.Add("PreCleanupMap", "NLGlass.DebrisBullets", B.Clear)
return B
