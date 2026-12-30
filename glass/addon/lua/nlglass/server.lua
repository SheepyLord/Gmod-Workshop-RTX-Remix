-- MIT. Authoritative pane registry, damage, map adapters and reliable state/break events.
-- open: the records of panes with a hole in them, as a list; what is left in their frames is loose (ADR 0567).
local S={records={},byEntity={},surfaces={},open={},epoch=0,nextID=0}
local F,G,D,P,C=NLGlass.Fracture,NLGlass.Geometry,NLGlass.Damage,NLGlass.Protocol,NLGlass.Config
NLGlass.Server=S
-- A client cannot otherwise distinguish a remote listen host from a dedicated server.
-- This advertises UI availability only; every clear request is still validated below.
if SetGlobalBool then SetGlobalBool("NLGlass.ListenServer",not game.IsDedicated()) end
-- Native output objects are not exposed by GetKeyValues/TriggerOutput. Capture the raw repeated
-- map keys and let the original entity's unused OnUser channel keep Source's I/O semantics.
S.outputs=setmetatable({},{__mode="k"})
hook.Add("EntityKeyValue","NLGlass.Outputs",function(ent,key,value)
    local class=ent:GetClass() if class~="func_breakable_surf" and class~="func_breakable" then return end
    key=string.lower(key)
    if key~="onbreak" and not key:match("^onuser[1-4]$") then return end
    local o=S.outputs[ent] or {breaks={},users={}} S.outputs[ent]=o
    if key=="onbreak" then o.breaks[#o.breaks+1]=value else o.users[tonumber(key:sub(-1))]=true end
end)
for _,name in ipairs({"nlglass_state","nlglass_hit","nlglass_fall","nlglass_take","nlglass_remove","nlglass_blast","nlglass_sync","nlglass_clear","nlglass_clear_debris","nlglass_setting"}) do util.AddNetworkString(name) end
-- Glass-Rewrite-Remix archived two of these names with other meanings (contact speed 100, velocity
-- transfer 2) and GMod restores archived values, so a walk would break glass. Reset them once;
-- rtx_glass_settings_version records it, and later choices are kept. Until 2026-12-24 the companion then gave every new
-- player that add-on's numbers once more, as first-run defaults (80, 80 kg and 2): exactly these three together are
-- nobody's choice and go back too, once. The third step hands a chosen kind of map windows over to its new name; annealed was
-- what everybody had, and "auto" takes its place.
CreateConVar("rtx_glass_settings_version","0",FCVAR_ARCHIVE,"Native loader glass: settings migration done")
if GetConVar("rtx_glass_settings_version"):GetInt()<3 then CreateConVar("rtx_glass_map_kind","annealed",FCVAR_ARCHIVE,"Obsolete: rtx_glass_windows") end
function S.MigrateSettings()
    -- Set at once, not through the console: the first map's windows are made before a console command would run.
    local function set(name,value) GetConVar(name):SetString(value) end
    local version=GetConVar("rtx_glass_settings_version"):GetInt()
    if version>=3 then return end
    local speed,mass,transfer="rtx_glass_player_break_speed","rtx_glass_player_mass","rtx_glass_velocity_transfer"
    local classic=version<2 and C.Number(speed)==80 and C.Number(mass)==80 and C.Number(transfer)==2
    for _,s in ipairs(C.Settings) do
        if (version<1 and s[1]~=mass or classic) and (s[1]==speed or s[1]==mass or s[1]==transfer) then set(s[1],s[2]) end
    end
    local old=GetConVar("rtx_glass_map_kind")
    if old and old:GetString()=="tempered" and C.Kind("rtx_glass_windows")=="auto" then set("rtx_glass_windows","tempered") end
    set("rtx_glass_settings_version","3")
end
S.MigrateSettings()
local function send(target) if target then net.Send(target) else net.Broadcast() end end
-- R19 (glass F-02): what a player asks for is paced. Without GMod's byte count, one pane per tick.
S.SYNC_BYTES=16000
local function written()
    return tonumber(net.BytesWritten and net.BytesWritten()) or S.SYNC_BYTES
end
-- Returns the bytes written, for the pacing below.
function S.Snapshot(r,target)
    S.Refresh(r)
    net.Start("nlglass_state") P.WriteRecord(r)
    local bytes=written()
    send(target)
    return bytes
end
-- Keeps the list of open panes: the last one takes the place of one that goes.
local function listed(r,is)
    if is==(r.openAt~=nil) then return end
    if is then S.open[#S.open+1]=r r.openAt=#S.open local o=r.frame.origin r.ox,r.oy,r.oz=o.x,o.y,o.z return end
    local last=S.open[#S.open]
    S.open[r.openAt]=last last.openAt=r.openAt S.open[#S.open]=nil r.openAt=nil
end
function S.Forget(r)
    if not S.records[r.id] then return end
    S.records[r.id]=nil listed(r,false) S.Guests.Gone(r.id)
    if r.entity then S.byEntity[r.entity]=nil end
    if r.original then
        if S.surfaces[r.original]==r then
            S.surfaces[r.original]=nil
            if not r.outputFired and IsValid(r.original) then
                r.original:SetNoDraw(false) r.original:SetNotSolid(false)
                local phys=r.original:GetPhysicsObject() if IsValid(phys) then phys:EnableCollisions(true) end
            end
        end
    end
    net.Start("nlglass_remove") net.WriteUInt(r.id,32) net.Broadcast()
    timer.Simple(0,S.Stir) -- never out of the middle of a hook
end
function S.Refresh(r)
    if r.localOrigin and IsValid(r.entity) then
        r.frame.origin,r.frame.angles=LocalToWorld(r.localOrigin,r.localAngles,r.entity:GetPos(),r.entity:GetAngles())
        local o=r.frame.origin r.ox,r.oy,r.oz=o.x,o.y,o.z
    end
end
function S.Register(entity,frame,def,native)
    def=G.ValidDefinition(def)
    if not def then return end
    S.nextID=S.nextID+1
    local r={id=S.nextID,entity=entity,entityIndex=entity:EntIndex(),native=native or false,frame=frame,
        state=F.New(def),nextSeed=S.nextID*7919%2147483646+1,contacts=setmetatable({},{__mode="k"}),
        touched=setmetatable({},{__mode="k"}),touchedAt=setmetatable({},{__mode="k"}),epoch=S.epoch}
    r.localOrigin,r.localAngles=WorldToLocal(frame.origin,frame.angles,entity:GetPos(),entity:GetAngles())
    r.size=0 for _,p in ipairs(def.outline) do r.size=math.max(r.size,math.sqrt(p[1]^2+p[2]^2)) end
    S.records[r.id],S.byEntity[entity]=r,r S.Stir()
    entity.NLGlassID=r.id
    if not native and IsValid(entity.NLGlassOriginal) then
        local existing=S.surfaces[entity.NLGlassOriginal]
        if not existing or not IsValid(existing.entity) or existing.entity==entity then
            r.original=entity.NLGlassOriginal S.surfaces[r.original]=r
            r.original:SetNoDraw(true) r.original:SetNotSolid(true)
            local phys=r.original:GetPhysicsObject() if IsValid(phys) then phys:EnableCollisions(false) end
        else entity.NLGlassOriginal=nil end -- a duplicate cannot steal a map window's output bridge
    end
    S.Snapshot(r)
    return r
end
function S.Definition(outline,thickness,kind,strength)
    return {outline=outline,thickness=thickness,kind=kind or "annealed",
        strength=strength or C.Number("rtx_glass_strength",1),piece_size=C.Number("rtx_glass_shard_size",8),
        velocity_transfer=C.Number("rtx_glass_velocity_transfer",1)}
end
-- What a map's window is made of (ADR 0551), unless the setting says it: wired where its material says so and over people's heads,
-- tempered where it is as tall as a door (shop fronts, doors, glass walls), window glass otherwise.
function S.WindowKind(frame,outline)
    local choice=C.Kind("rtx_glass_windows")
    if C.Kinds[choice] then return choice end
    local name=string.lower(frame.sourceMaterial or "")
    if name:find("wire",1,true) or name:find("reinforc",1,true) or name:find("security",1,true) then return "wired" end
    if name:find("temper",1,true) then return "tempered" end
    if math.abs(G.WorldVector(frame,{0,0,1}).z)>0.5 then return "wired" end
    local low,high=math.huge,-math.huge
    for _,p in ipairs(outline) do local z=G.WorldPoint(frame,Vector(p[1],p[2],0)).z low,high=math.min(low,z),math.max(high,z) end
    local tall=high-low
    return tall>=84 and F.Area(outline)/math.max(1,tall)>=28 and "tempered" or "annealed"
end
S.MODEL="models/props_phx/construct/glass/glass_plate1x1.mdl" -- glass to the engine: its bullet holes, its sounds, MAT_GLASS for other add-ons
function S.Collision(r)
    r.rebuild=nil
    if r.native or not IsValid(r.entity) then return end
    local ent=r.entity
    local polys=F.Solids(r.state)
    if #polys==0 then ent:Remove() return end
    local ok=ent:PhysicsInitMultiConvex(G.Convexes(polys,r.state.def.thickness))
    if ok==false or not IsValid(ent:GetPhysicsObject()) then
        -- Nothing is left but slivers, under a third of a unit wide: the engine passes over such a cell in a list and refuses
        -- a list of nothing else. They come down. Never leave the model's placeholder cube as an invisible blocker.
        ent:PhysicsDestroy() ent:SetNotSolid(true)
        S.Impact(r,D.Fallback(r),"all")
        if IsValid(ent) then ent:Remove() end
        return
    end
    ent:EnableCustomCollisions(true) ent:SetMoveType(MOVETYPE_NONE) ent:SetSolid(SOLID_VPHYSICS)
    ent:SetNotSolid(false) ent:SetTrigger(true) ent:UseTriggerBounds(true,4)
    local phys=ent:GetPhysicsObject()
    phys:EnableMotion(false) phys:SetMaterial("glass")
    ent:CollisionRulesChanged()
end
-- The same a moment later, once for all the hits of that moment: only a body on its way through needs it at once. Until then a
-- bullet that meets what is gone goes on, and nothing is where all of it is gone.
S.REBUILD=0.04
function S.Rebuild(r)
    if r.rebuild then return end
    r.rebuild=true
    timer.Simple(S.REBUILD,function() if r.rebuild and r.epoch==S.epoch and S.records[r.id]==r then S.Collision(r) end end)
end
local function originalOutput(r,impact)
    if r.outputFired or not IsValid(r.original) then return end
    r.outputFired=true
    local o=S.outputs[r.original]
    if not o or #o.breaks==0 then return end
    local channel
    for i=4,1,-1 do if not o.users[i] then channel=i break end end
    if not channel then
        ErrorNoHalt("[NLGlass] map OnBreak bridge unavailable: all four OnUser outputs are in use\n")
        return
    end
    for _,value in ipairs(o.breaks) do r.original:SetKeyValue("OnUser"..channel,value) end
    r.original:Fire("FireUser"..channel,"",0,IsValid(impact.attacker) and impact.attacker or r.original,r.original)
end
-- Tells whoever wants to know that a pane gave way (characters flinch and look, others may add what they like): once per
-- pane and tick, in a turn of its own, so that a listener's mistake or its own damage never meets a half-made hole.
local function announce(r,impact,pieces,whole)
    if r.announced==engine.TickCount() then return end
    r.announced=engine.TickCount()
    local area=0 for _,piece in ipairs(pieces) do area=area+(piece.area or F.Area(piece.poly)) end
    local info={pane=r.entity,origin=G.WorldPoint(r.frame,Vector(impact.x,impact.y,0)),
        normal=G.WorldVector(r.frame,{0,0,impact.dz<0 and -1 or 1}),area=area,kind=r.state.def.kind,
        attacker=impact.attacker,hitter=impact.inflictor,energy=impact.energy,whole=whole or false}
    timer.Simple(0,function() hook.Run("NLGlassBreak",info) end)
end
-- After a break something always comes down later: up to three shards that hang by a thread, within some ten seconds. Of what
-- a whole break leaves in the frame six in ten do, within half a minute.
S.FALL_DELAY,S.LEFT_DELAY={0.7,9},{1,25}
function S.Fall(r)
    r.falling=(r.falling or 1)-1
    if r.epoch~=S.epoch or S.records[r.id]~=r or r.state.all then return end
    r.nextSeed=(r.nextSeed*16807)%2147483647
    local id=F.Weak(r.state,r.nextSeed)
    if not id then return end
    S.Refresh(r)
    local before=r.state.revision
    if #F.Release(r.state,id,r.nextSeed)==0 then return end
    if NLGlass.Bullets then NLGlass.Bullets.Mark(r.frame.origin,768) end
    net.Start("nlglass_fall") net.WriteUInt(r.id,32) net.WriteUInt(before,32) net.WriteUInt(id,32) net.WriteUInt(r.nextSeed,31) net.Broadcast()
    if r.state.all then S.Collision(r) else S.Rebuild(r) end
end
local function later(r,count,most,delay)
    local random=F.Generator(r.nextSeed+31)
    for _=1,count or 1+random(3) do
        if (r.falling or 0)>=(most or 3) then return end
        r.falling=(r.falling or 0)+1
        delay=delay or S.FALL_DELAY
        timer.Simple(delay[1]+(delay[2]-delay[1])*random(1000)/1000,function() S.Fall(r) end)
    end
end
-- A window of the engine's own is gone with its entity when it breaks. What stays in its frame is ours from then on: a pane
-- like the others, made a moment later, that knows nothing of the window (ADR 0567).
S.TAKE_DELAY=0.1
local function take(r)
    local old=r.entity
    if S.byEntity[old]==r then S.byEntity[old]=nil end
    r.native,r.entity,r.entityIndex,r.localOrigin,r.localAngles=false,nil,0,nil,nil
    r.due=CurTime()+S.TAKE_DELAY S.leaving[#S.leaving+1]=r
    if #S.leaving==1 then timer.Simple(S.TAKE_DELAY,S.TakeNext) end
end
-- One after the other, some twenty shards a tick: a blast breaks a dozen windows at once, and their collision in one tick would be felt.
S.leaving={}
function S.TakeNext()
    local shards=0
    while S.leaving[1] and shards<20 do
        local r=S.leaving[1]
        if r.epoch==S.epoch and r.due>CurTime()+.001 then timer.Simple(r.due-CurTime(),S.TakeNext) return end
        table.remove(S.leaving,1)
        if r.epoch==S.epoch and S.records[r.id]==r and not r.state.all then
            shards=shards+#r.state.cells
            local pane=ents.Create("nlglass_pane")
            if IsValid(pane) then
                pane:SetPos(r.frame.origin) pane:SetAngles(r.frame.angles)
                pane.NLGlassLeftover,S.taking=true,r
                pane:Spawn() S.taking=nil
            end
            if not IsValid(pane) or r.entity~=pane then S.Forget(r) end
        end
    end
    if S.leaving[1] then timer.Simple(0,S.TakeNext) end
end
-- The new entity asks for the record it is made for.
function S.Take(pane)
    local r=S.taking
    if not r then return end
    r.entity,r.entityIndex,r.broken=pane,pane:EntIndex(),nil
    r.localOrigin,r.localAngles=Vector(),Angle()
    S.byEntity[pane]=r pane.NLGlassID=r.id pane.NLGlassDefinition=r.state.def
    net.Start("nlglass_take") net.WriteUInt(r.id,32) net.WriteUInt(r.entityIndex,16) net.Broadcast()
    return r
end
-- How many of a hundred shards that could stay in the frame of a pane that breaks whole do (rtx_glass_leftovers: 100 is as made).
S.LEFT=34
local function left(r,forceAll)
    if forceAll=="all" or r.state.open or r.state.def.kind~="annealed" then return 0 end
    -- Of a window in a door of the engine's nothing stays: what is ours would not move with it.
    if r.native and IsValid(r.entity) and r.entity.GetParent and IsValid(r.entity:GetParent()) then return 0 end
    return math.Clamp(math.floor(S.LEFT*C.Number("rtx_glass_leftovers",100)/100+0.5),0,100)
end
local function nobody() return true end -- wants the pieces of a sheet of tempered glass (F.Apply)
-- forceAll: true breaks the pane whole, "all" leaves nothing in the frame either. now: a body is on its way through the hole.
function S.Impact(r,impact,forceAll,now)
    if not r or r.broken or r.epoch~=S.epoch or S.records[r.id]~=r then return false end
    S.Refresh(r)
    r.lastImpact=r.native and impact or {energy=impact.energy} -- native engine health may break on a hit too weak to show cracks; nobody's body is held on to for ours
    local old={id=r.id,entityIndex=r.entityIndex,native=r.native,frame=r.frame,localOrigin=r.localOrigin,localAngles=r.localAngles,
        state=F.Snapshot(r.state)}
    -- The net of wired glass holds what is broken, but not for ever: after six times what breaks the pane it comes down whole.
    if r.state.def.kind=="wired" and not r.native then
        r.taken=(r.taken or 0)+impact.energy
        if r.taken>=6*F.Threshold(r.state.def) then forceAll=true end
    end
    impact.left=left(r,forceAll) forceAll=forceAll and true or false
    local before=old.state
    local pieces,accepted,broke,spent=F.Apply(r.state,impact,forceAll,r.native,nobody)
    if not accepted then return false end
    if #pieces>0 and NLGlass.Bullets then
        local radius=768
        for _,v in ipairs(r.state.def.outline) do radius=math.max(radius,768+math.sqrt(v[1]*v[1]+v[2]*v[2])) end
        NLGlass.Bullets.Mark(r.frame.origin,radius)
    end
    if #pieces>0 then announce(r,impact,pieces,r.state.all) end
    net.Start("nlglass_hit") net.WriteUInt(r.id,32) net.WriteUInt(old.state.revision,32)
    -- The first hole must show in the frame that hears of it, whether the pane's cracks had arrived or not; who has seen it
    -- knows the rest, and asks if not.
    local tell=broke and not before.open
    net.WriteBool(tell) if tell then P.WriteRecord(old) end
    P.WriteImpact(impact) net.WriteBool(forceAll) net.WriteBool(r.native) net.Broadcast()
    if S.Observe then S.Observe("sent",r.id,engine.TickCount(),CurTime(),SysTime()) end
    local stands=#r.state.cells
    if broke then S.Guests.Gone(r.id) if not r.state.all then listed(r,true) end end
    if not r.native then
        if broke then
            originalOutput(r,impact)
            if now or r.state.all then S.Collision(r)
            else
                if forceAll and IsValid(r.entity) then r.entity:SetNotSolid(true) end
                S.Rebuild(r)
            end
        end
    elseif forceAll then
        r.broken=true
        if r.state.all then S.Forget(r) else take(r) end
    end
    if #pieces>0 and not r.state.all and r.state.def.kind=="annealed" and C.Number("rtx_glass_leftovers",100)>0 then
        if forceAll then later(r,math.ceil(stands*0.6),10,S.LEFT_DELAY)
        elseif before.open then later(r,1,2) -- blow by blow, or a shot would empty the frame by itself
        else later(r) end
    end
    return true,pieces,spent
end
function S.Damage(entity,dmg)
    local r=S.byEntity[entity] or S.surfaces[entity]
    if not r then return end
    if S.Observe then S.Observe("damage",r.id,engine.TickCount(),CurTime(),SysTime()) end
    S.Refresh(r)
    if dmg:IsDamageType(DMG_BLAST) then S.Blast(dmg) end
    local impact=D.FromDamage(r,dmg)
    S.Impact(r,impact,nil,impact.parts~=nil and impact.kind=="blunt") -- a body's own blow: it goes through
    return not r.native
end
-- A grain of a shot that met a pane, told before the damage of all of them is.
function S.Grain(entity,position)
    local r=S.byEntity[entity]
    if not r or not r.state.open then return end
    local tick=engine.TickCount()
    if not r.grains or r.grains.tick~=tick then r.grains={tick=tick} end
    if #r.grains<D.MAX_PARTS then r.grains[#r.grains+1]=G.LocalPoint(r.frame,position) end
end
function S.Contact(entity,data)
    local r=S.byEntity[entity]
    if not r then return end
    local hitter=data.HitEntity
    if not hitter then return end
    -- A player's or NPC's physics shadow collides too: bodies follow the break-speed rule, never the
    -- prop energy rule (85 kg at a 200 units/s walk is far above the breaking energy).
    if IsValid(hitter) and (hitter:IsPlayer() or hitter:IsNPC()) then return S.Body(entity,hitter,data.TheirOldVelocity) end
    S.Refresh(r)
    local stamp=engine.TickCount()
    if r.contacts[hitter]==stamp then return end
    -- A touch is no blow: what has less than a twentieth of what breaks the pane leaves no mark, does not add up, and is
    -- not looked at any closer. It does not speak for the rest of its body either, which may come in the same tick. What is loose
    -- in a frame feels a tenth of that.
    local impact=D.FromCollision(r,data,r.state.open and F.Unit(r.state.def)*2000 or F.Threshold(r.state.def)*0.05)
    if not impact then return end
    r.contacts[hitter]=stamp
    local before=S.Motion(hitter,data)
    -- Source prohibits destroying/rebuilding a physics object during its collision callback.
    timer.Simple(0,function()
        if not IsValid(entity) then return end
        local _,pieces,spent=S.Impact(r,impact,nil,true)
        if pieces and #pieces>0 then S.GoOn(before,impact.energy,spent or 0.35*F.Threshold(r.state.def)) end
    end)
end
-- What breaks a pane goes on (ADR 0552). The physics engine has already thrown it back when we hear of the contact, so how every part
-- of it moved before is kept until the hole is there, one tick later, and given back less what the glass cost: a blow that
-- just broke it keeps six tenths of the speed, ten times that energy all but two hundredths.
S.moved,S.movedTick={},-1 -- of this tick alone: an entry names its body, so a table with weak keys would never let one go
function S.Motion(hitter,data)
    if not IsValid(hitter) or hitter:IsPlayer() or hitter:IsNPC() then return end
    -- The second pane of a tick hears of parts that the first has thrown back already: the first contact's memory holds.
    local tick=engine.TickCount()
    if S.movedTick~=tick then S.moved,S.movedTick={},tick end
    if S.moved[hitter] then return S.moved[hitter] end
    local hit=data.HitObject
    local count=hitter.GetPhysicsObjectCount and math.min(hitter:GetPhysicsObjectCount() or 0,32) or 0
    local parts={}
    for i=0,count-1 do
        local phys=hitter:GetPhysicsObjectNum(i)
        if IsValid(phys) and phys:IsMotionEnabled() then
            local own=phys==hit
            parts[#parts+1]={phys,own and data.TheirOldVelocity or phys:GetVelocity(),own and data.TheirOldAngularVelocity or phys:GetAngleVelocity()}
        end
    end
    S.moved[hitter]={entity=hitter,parts=parts}
    return S.moved[hitter]
end
function S.GoOn(before,energy,cost)
    if not before or not IsValid(before.entity) then return end
    if before.entity:IsPlayerHolding() then return end -- the hand or the gun that holds it moves it
    local keep=math.sqrt(math.Clamp(1-cost/math.max(1,energy),0.36,0.98))
    for _,part in ipairs(before.parts) do
        local phys,velocity,spin=part[1],part[2],part[3]
        if IsValid(phys) and phys:IsMotionEnabled() and velocity then
            phys:SetVelocityInstantaneous(velocity*keep)
            if spin and phys.SetAngleVelocityInstantaneous then phys:SetAngleVelocityInstantaneous(spin*keep) end
        end
    end
end
-- A player in noclip (flying through walls) or spectating passes through the world: it never
-- touches, so it never fractures glass.
function S.Ghost(body)
    if not IsValid(body) or not body:IsPlayer() then return false end
    local move=body:GetMoveType()
    return move==MOVETYPE_NOCLIP or move==MOVETYPE_OBSERVER
end
-- Somebody who moves through a frame, or along it, takes what is loose there with them, at any pace (ADR 0567): what still
-- holds stands in their way as before, until they run. Answers whether something went.
function S.Touch(r,body,at,velocity)
    local tick=engine.TickCount()
    if r.broken or (r.touchedAt[body] or -9)>tick-2 or velocity:LengthSqr()<C.Pace() then return false end
    r.touchedAt[body]=tick
    S.Refresh(r)
    local impact=D.FromTouch(r,body,at,velocity)
    if not impact then return false end
    local _,pieces=S.Impact(r,impact,nil,true)
    return pieces~=nil and #pieces>0
end
-- The same for whoever the engine tells us of from inside its own work, where nothing may be rebuilt.
local function brush(r,body)
    if (r.touchedAt[body] or -9)>engine.TickCount()-2 then return end
    timer.Simple(0,function()
        if not IsValid(body) or S.records[r.id]~=r then return end
        local velocity=body:GetVelocity()
        if velocity:LengthSqr()<400 and body.GetGroundSpeedVelocity then velocity=body:GetGroundSpeedVelocity() end
        S.Touch(r,body,body:GetPos(),velocity)
    end)
end
function S.Body(entity,body,velocity,point,now)
    local r=S.byEntity[entity]
    if not r or S.Ghost(body) then return end
    if r.state.open and not now and (body:IsNPC() or body.IsNextBot and body:IsNextBot()) then brush(r,body) end -- players: SetupMove
    S.Refresh(r)
    local stamp=engine.TickCount()
    if r.contacts[body] and stamp-r.contacts[body]<6 then return end
    local impact=D.FromBody(r,body,velocity,point)
    if not impact then return end
    r.contacts[body]=stamp
    -- Before the player's own movement the hole can be made at once: they run through it and never feel the pane. A touch
    -- or a collision is told from inside the engine's physics, where nothing may be rebuilt.
    if now then S.Impact(r,impact,nil,true)
    else timer.Simple(0,function() if IsValid(entity) then S.Impact(r,impact,nil,true) end end) end
end
-- Touch can arrive after the player mover has clipped the velocity against frozen VPhysics.
-- Sweep the moving player's real hull before that clipping; no scan/tick work for idle panes.
local moves=C.Hook("SetupMove","NLGlass.PlayerContact",function(ply,mv)
    if not next(S.records) or S.Ghost(ply) then return end
    local velocity=mv:GetVelocity()+ply:GetBaseVelocity()
    local speed,origin=velocity:LengthSqr(),mv:GetOrigin()
    if speed<400 then return end
    local open=#S.open
    if open>0 and ply.InVehicle and ply:InVehicle() then open=0 end
    local px,py,pz=origin.x,origin.y,origin.z
    for i=open,1,-1 do
        local r=S.open[i]
        if r then
            local reach=r.size+96 local dx,dy,dz=r.ox-px,r.oy-py,r.oz-pz
            if dx*dx+dy*dy+dz*dz<reach*reach and IsValid(r.entity) and S.Touch(r,ply,origin,velocity) then
                velocity=velocity*0.96 mv:SetVelocity(mv:GetVelocity()*0.96) -- it costs a little
            end
        end
    end
    if speed<math.max(1,C.Number("rtx_glass_player_break_speed",250)^2) then return end
    local mins,maxs=ply:GetCollisionBounds()
    local tr=util.TraceHull({start=origin,endpos=origin+velocity*engine.TickInterval(),mins=mins,maxs=maxs,
        filter=ply,mask=MASK_PLAYERSOLID})
    if tr and tr.Hit and S.byEntity[tr.Entity] then -- none for a while after a map starts
        local point=origin+velocity*(engine.TickInterval()*tr.Fraction)+(mins+maxs)*0.5
        S.Body(tr.Entity,ply,velocity,point,true)
    end
end)
-- What is asked for every move, command and sound is there only while there is a pane, or somebody has pieces of one.
function S.Stir()
    local any=next(S.records)~=nil
    moves(any)
    local watched=any or NLGlass.Bullets~=nil and NLGlass.Bullets.HasInterest()
    if NLGlass.Blasts then NLGlass.Blasts.Listen(watched) end
    if NLGlass.Melee then NLGlass.Melee.Listen(watched) end
end
function S.NativeBreak(r,breaker,whole)
    if not r or r.broken or not r.native or r.epoch~=S.epoch then return end
    S.Refresh(r)
    local impact=r.lastImpact or D.Fallback(r,breaker)
    S.Impact(r,impact,whole or true)
end
function S.TrackNative(ent)
    if not IsValid(ent) or ent:GetClass()~="func_breakable" or C.Kind("rtx_glass_windows")=="game" then return end
    if S.byEntity[ent] then return S.byEntity[ent] end
    local phys=ent:GetPhysicsObject()
    if not IsValid(phys) or phys:GetMaterial()~="glass" then return end
    local frame,outline,thickness=G.FromEntity(ent)
    if frame then return S.Register(ent,frame,S.Definition(outline,thickness,S.WindowKind(frame,outline)),true) end
end
function S.ReplaceSurface(ent)
    if not IsValid(ent) or S.surfaces[ent] or C.Kind("rtx_glass_windows")=="game" then return end
    local frame,outline,thickness=G.FromEntity(ent)
    if not frame then return end
    local pane=ents.Create("nlglass_pane")
    if not IsValid(pane) then return end
    pane.NLGlassDefinition=S.Definition(outline,thickness,S.WindowKind(frame,outline))
    pane.NLGlassFrame=frame pane.NLGlassOriginal=ent pane:SetPos(frame.origin) pane:SetAngles(frame.angles) pane:Spawn()
    local r=S.byEntity[pane]
    if not r then pane:Remove() return end
    r.original=ent S.surfaces[ent]=r
    ent:SetNoDraw(true) ent:SetNotSolid(true)
    local phys=ent:GetPhysicsObject() if IsValid(phys) then phys:EnableCollisions(false) end
end
local function scan()
    -- Most cleanup paths remove these, but a save/other add-on can retain a scripted pane.
    -- Reattach survivors before scanning brushes, so they do not leave ghost collision or get
    -- a second map replacement. Properties persist; broken state may reset.
    for _,ent in ipairs(ents.FindByClass("nlglass_*")) do
        if ent.NLGlassLeftover and not S.byEntity[ent] then ent:Remove() -- the window it was left of is back
        elseif ent.NLGlassDefinition and not S.byEntity[ent] then ent.NLGlassFrame=nil ent:Initialize() end
    end
    for _,ent in ipairs(ents.FindByClass("func_breakable_surf")) do S.ReplaceSurface(ent) end
    for _,ent in ipairs(ents.FindByClass("func_breakable")) do S.TrackNative(ent) end
end
hook.Add("InitPostEntity","NLGlass.Map",scan)
hook.Add("OnEntityCreated","NLGlass.Map",function(ent)
    local class=ent:GetClass()
    if class=="func_breakable_surf" or class=="func_breakable" then
        timer.Simple(0,function()
            if not IsValid(ent) then return end
            if class=="func_breakable_surf" then S.ReplaceSurface(ent) else S.TrackNative(ent) end
        end)
    end
end)
hook.Add("EntityTakeDamage","NLGlass.Damage",function(ent,dmg)
    -- The scripted entity owns OnTakeDamage; returning nil here permits all other add-on hooks.
    if S.byEntity[ent] and not S.byEntity[ent].native then return end
    if dmg:IsDamageType(DMG_BLAST) then S.Blast(dmg) end
    S.TrackNative(ent)
    if S.Damage(ent,dmg) then return true end
end)
hook.Add("AcceptInput","NLGlass.Input",function(ent,input,activator,caller)
    input=string.lower(input)
    if input~="break" and input~="shatter" then return end
    local surface=S.surfaces[ent]
    local r=S.byEntity[ent] or surface or S.TrackNative(ent)
    if not r then return end
    S.Refresh(r)
    local breaker=IsValid(activator) and activator or caller
    if r.native then r.breaker=breaker return end -- engine still owns health, solids and outputs
    S.Impact(r,D.Fallback(r,breaker),true)
    return true
end)
gameevent.Listen("break_breakable")
hook.Add("break_breakable","NLGlass.NativeBreak",function(data)
    local index=tonumber(data.entindex)
    for _,r in pairs(S.records) do
        if r.native and r.entityIndex==index then
            local breaker=Player(tonumber(data.userid) or 0)
            S.NativeBreak(r,IsValid(breaker) and breaker or r.breaker)
            break
        end
    end
end)
hook.Add("EntityRemoved","NLGlass.Remove",function(ent)
    local r=S.byEntity[ent]
    if not r then return end
    if r.native then
        -- Event ordering varies: removal and break_breakable can both arrive for the same brush.
        -- One that nobody broke (a tool, a map's Kill, another add-on) leaves nothing in its frame.
        timer.Simple(0,function() S.NativeBreak(r,r.breaker,"all") end)
    else
        S.Forget(r)
    end
end)
-- R19 (glass F-02): a late joiner's snapshots go out paced instead of in one callback. A near-cap
-- pane is about 10 KiB, so dozens of cracked panes sent at once could overflow a joiner's reliable
-- stream. Each player gets one full initial sync per connection (the player entity lives exactly one
-- connection; a later request for pane 0 is ignored), and its targeted resyncs, served first, share
-- the same queue. Every tick sends each waiting player at least one pane, then more while that
-- tick's bytes for the player stay under SYNC_BYTES. Timers run only while something waits: there is
-- no per-tick polling. A pane gone by its turn is sent as a removal.
S.syncQueues={}
local pumping=false
local function pump()
    pumping=false
    for ply,q in pairs(S.syncQueues) do
        if not IsValid(ply) then S.syncQueues[ply]=nil
        else
            local spent=0
            while q.first<=q.last and spent<S.SYNC_BYTES do
                local id=q.ids[q.first]
                q.ids[q.first],q.queued[id],q.first=nil,nil,q.first+1
                local r=S.records[id]
                if r then spent=spent+S.Snapshot(r,ply)
                else
                    net.Start("nlglass_remove") net.WriteUInt(id,32)
                    spent=spent+written() net.Send(ply)
                end
            end
            if q.first>q.last then S.syncQueues[ply]=nil end
        end
    end
    if next(S.syncQueues)~=nil then pumping=true timer.Simple(0,pump) end
end
local function enqueue(ply,id,urgent)
    local q=S.syncQueues[ply]
    if not q then q={ids={},queued={},first=1,last=0} S.syncQueues[ply]=q end
    if q.queued[id] then return end
    q.queued[id]=true
    if urgent then q.first=q.first-1 q.ids[q.first]=id else q.last=q.last+1 q.ids[q.last]=id end
    if not pumping then pumping=true timer.Simple(0,pump) end
end
-- What a map's windows are made of, how strong and how coarse, may be chosen while the game runs: every one that nothing has hit yet
-- is made anew, and with "game" each without a hole goes back to the engine as it was. The rest waits for a clean-up of the map.
function S.Retake()
    local back,list=C.Kind("rtx_glass_windows")=="game",{}
    for _,r in pairs(S.records) do
        if (r.native or IsValid(r.original)) and IsValid(r.entity) and not r.state.open and not r.state.all and not r.broken then list[#list+1]=r end
    end
    for _,r in ipairs(list) do
        if back then
            if r.native then S.Forget(r) else r.entity:Remove() end -- its removal shows the original again
        elseif #r.state.impacts==0 and r.state.damage==0 then
            local old=r.state.def
            local def=G.ValidDefinition(S.Definition(old.outline,old.thickness,S.WindowKind(r.frame,old.outline)))
            if def and (def.kind~=old.kind or def.strength~=old.strength or def.piece_size~=old.piece_size or def.velocity_transfer~=old.velocity_transfer) then
                r.state=F.New(def)
                if not r.native then r.entity.NLGlassDefinition=def end
                for _,ply in ipairs(player.GetAll()) do enqueue(ply,r.id,false) end
            end
        end
    end
    if back then return end
    for _,ent in ipairs(ents.FindByClass("func_breakable_surf")) do S.ReplaceSurface(ent) end
    for _,ent in ipairs(ents.FindByClass("func_breakable")) do S.TrackNative(ent) end
end
if cvars and cvars.AddChangeCallback then
    for _,name in ipairs({"rtx_glass_windows","rtx_glass_strength","rtx_glass_shard_size","rtx_glass_velocity_transfer"}) do
        cvars.AddChangeCallback(name,function(_,old,new)
            if old~=new then timer.Create("NLGlass.Retake",0.2,1,S.Retake) end
        end,"NLGlass.Retake")
    end
end
hook.Add("PreCleanupMap","NLGlass.Clear",function()
    S.epoch=S.epoch+1 S.records={} S.byEntity={} S.surfaces={} S.open={}
    S.syncQueues={} S.Stir() -- every pane registered after cleanup is broadcast anyway
    net.Start("nlglass_clear") net.Broadcast()
end)
hook.Add("PostCleanupMap","NLGlass.Map",scan)
-- Restored saves/duplicates register fresh intact states through the entity's restore method.
hook.Add("PostRestore","NLGlass.Restore",scan)
net.Receive("nlglass_sync",function(_,ply)
    if not IsValid(ply) then return end
    local id=net.ReadUInt(32)
    if id==0 then
        if ply.NLGlassFullSync then return end
        ply.NLGlassFullSync=true
        local ids={}
        for rid in pairs(S.records) do ids[#ids+1]=rid end
        table.sort(ids)
        for _,rid in ipairs(ids) do enqueue(ply,rid,false) end
        if NLGlass.OpticsServer then NLGlass.OpticsServer.Sync(ply) end -- (what props are made of: optics_server.lua)
        return
    end
    local window=ply.NLGlassSyncWindow
    if not window or window.at<CurTime()-2 then window={at=CurTime(),count=0,ids={}} ply.NLGlassSyncWindow=window end
    if window.count>=16 or window.ids[id] then return end
    window.count=window.count+1 window.ids[id]=true
    enqueue(ply,id,true)
end)
net.Receive("nlglass_setting",function(_,ply)
    if not IsValid(ply) or not ply:IsAdmin() then return end
    local index,value=net.ReadUInt(4),net.ReadString()
    if #value>32 then return end
    if index==0 then
        for _,s in ipairs(C.Settings) do RunConsoleCommand(s[1],s[2]) end
        return
    end
    local s=C.Settings[index]
    if not s then return end
    if C.Choices[s[1]] then
        if not C.Choices[s[1]][value] then return end
    else
        value=tonumber(value)
        if not value or value~=value then return end
        value=tostring(math.Clamp(value,s[3],s[4]))
    end
    RunConsoleCommand(s[1],value)
end)
net.Receive("nlglass_clear_debris",function(_,ply)
    if not IsValid(ply) or not ply:IsAdmin() or (game.IsDedicated and game.IsDedicated()) then return end
    if (S.clearDebrisAt or -10)>CurTime()-1 then return end
    S.clearDebrisAt=CurTime()
    net.Start("nlglass_clear_debris") net.Broadcast()
end)
-- A blast breaks windows farther away than it hurts people: down a street, one after the other as the wave reaches them.
-- Bounded: the nearest forty, one break a tick; panes with outputs or a name of their own belong to a map's logic and are
-- left alone.
S.WAVE_SPEED,S.WAVE_WINDOWS=13500,40
local wave,waving={},false
local function step()
    waving=false
    local now,broke=CurTime(),false
    local i=1
    while i<=#wave do
        local w=wave[i]
        if S.records[w.id]~=w.record or w.record.state.all or w.epoch~=S.epoch then table.remove(wave,i)
        elseif w.at<=now and not broke then
            table.remove(wave,i)
            if w.force>0.05 and w.record.state.revision==w.revision then -- the blast's own damage has not met it in the meantime
                local r=w.record
                S.Refresh(r)
                local threshold=F.Threshold(r.state.def)
                local impact=D.Normalize(r,w.origin,r.frame.origin-w.origin,threshold*w.force,"blast",nil,nil)
                impact.speed=math.Clamp(math.floor(120+260*w.force),120,600)
                if r.native then -- the engine owns it: it cracks, and is told to break where one of ours would, if it is no stronger
                    S.Impact(r,impact)
                    if w.force>=1 and r.entity:Health()<=60*w.force then r.entity:Fire("Break") end
                else S.Impact(r,impact,w.force>1.6) end
                broke=true
            end
        else i=i+1 end
    end
    if #wave>0 then
        local soon=math.huge for _,w in ipairs(wave) do soon=math.min(soon,w.at) end
        waving=true timer.Simple(math.max(0,soon-now),step)
    end
end
-- Whether a map leaves a window to anybody: no name, no outputs; one the engine owns must be breakable by damage, too.
local function free(r)
    local own=r.native and r.entity or r.original
    if not IsValid(own) then return not r.native end
    local outputs=S.outputs[own]
    if own.GetName and (own:GetName() or "")~="" or outputs and #outputs.breaks>0 then return false end
    return not r.native or own:Health()>0 and own:GetInternalVariable("m_takedamage")~=0 and not own:HasSpawnFlags(1) -- 1: only by a trigger
end
-- Twice what a pane holds beside the blast, nothing at the end of its reach; in between it cracks.
local function strength(distance,reach) return 2.4*math.max(0,1-distance/reach)^1.5 end
-- seen: the panes an earlier word of the same blast has taken; those that still wait get the strength this one tells of.
function S.BlastWindows(origin,radius,seen)
    if not GetConVar("rtx_glass_blast_windows"):GetBool() then return 0 end
    local reach=math.min(1500,radius*2.5)
    for _,w in pairs(seen or {}) do w.force=strength(w.distance,reach) end
    local found={}
    for id,r in pairs(S.records) do
        if not r.broken and not r.state.all and not (seen and seen[id]) then
            local distance=math.max(0,(r.frame.origin-origin):Length()-r.size)
            if distance<reach and free(r) then
                found[#found+1]={id=id,record=r,revision=r.state.revision,epoch=S.epoch,origin=origin,distance=distance}
            end
        end
    end
    table.sort(found,function(a,b) if a.distance~=b.distance then return a.distance<b.distance end return a.id<b.id end)
    local taken=0
    for _,w in ipairs(found) do
        w.force=strength(w.distance,reach)
        if #wave<S.WAVE_WINDOWS and w.force>0.05 then
            w.at=CurTime()+0.03+w.distance/S.WAVE_SPEED
            wave[#wave+1]=w taken=taken+1 if seen then seen[w.id]=w end
        end
    end
    if taken>0 and not waving then waving=true timer.Simple(0.03,step) end
    return taken
end
-- Bottles and jars of glass that break leave the crumbs a window leaves: where, how large and how fast, never faster than
-- sixteen a second.
util.AddNetworkString("nlglass_shed")
local shedTokens,shedStamp=16,0
hook.Add("PropBreak","NLGlass.Shed",function(_,prop)
    if not IsValid(prop) then return end
    local phys=prop:GetPhysicsObject()
    local material=IsValid(phys) and string.lower(phys:GetMaterial() or "") or ""
    if not material:find("glass",1,true) then return end
    local now=CurTime()
    shedTokens=math.min(16,shedTokens+math.max(0,now-shedStamp)*16) shedStamp=now
    if shedTokens<1 then return end
    shedTokens=shedTokens-1
    local at=prop:WorldSpaceCenter()
    net.Start("nlglass_shed",true) net.WriteVector(at) net.WriteVector(phys:GetVelocity())
    net.WriteUInt(math.Clamp(math.floor(prop:BoundingRadius()),1,255),8) net.SendPVS(at)
end)
local function installBlasts()
    -- MIT. Observe exact Lua blasts, native explosion inputs and native grenade sounds. Never
    -- change damage, sound tables, hook returns or Source physics. Duplicate observations coalesce.
    local S=NLGlass.Server
    local previous=NLGlass.Blasts
    if previous and previous.Restore then previous.Restore() end
    local B={active=true,sent=0,deduplicated=0,limited=0,pending=0,tokens=16,stamp=CurTime(),recent={}}
    NLGlass.Blasts=B
    local function finite(v) return type(v)=="number" and v==v and math.abs(v)<=131072 end
    local function enqueue(origin,radius,damage,source)
        if not B.active then return end
        if not origin or not finite(origin.x) or not finite(origin.y) or not finite(origin.z) or
            not finite(radius) or radius<=0 or not finite(damage) or damage<=0 then return end
        local now=CurTime()
        B.tokens=math.min(16,B.tokens+math.max(0,now-B.stamp)*32);B.stamp=now
        radius=math.Clamp(radius,1,2048)
        local exact=source~="damage" -- what somebody suffers only lets one guess the radius: beside the blast far too large
        for i=#B.recent,1,-1 do
            local e=B.recent[i]
            if now-e.time>.1 then table.remove(B.recent,i)
            elseif (origin-e.origin):LengthSqr()<32^2 then
                -- What is told exactly replaces a guess before anything is sent, up or down; of two alike the larger counts.
                if exact and not e.exact or exact==e.exact and radius>e.radius then
                    e.radius,e.exact=radius,exact S.BlastWindows(e.origin,radius,e.windows)
                end
                e.damage=math.max(e.damage,damage)
                B.deduplicated=B.deduplicated+1;return
            end
        end
        if B.tokens<1 or B.pending>=32 then B.limited=B.limited+1;return end
        B.tokens=B.tokens-1
        local e={origin=Vector(origin.x,origin.y,origin.z),radius=radius,damage=damage,time=now,source=source,windows={},exact=exact}
        if #B.recent>=32 then table.remove(B.recent,1) end
        B.recent[#B.recent+1]=e;B.pending=B.pending+1
        S.BlastWindows(e.origin,e.radius,e.windows)
        local epoch=S.epoch
        -- Damage/OnBreak callbacks may schedule glass. Keep their ordering; the ballistic preview
        -- and deferred queue both retain blasts received while body construction is pending.
        timer.Simple(0,function() timer.Simple(0,function()
            B.pending=B.pending-1
            if not B.active or S.epoch~=epoch then return end
            net.Start("nlglass_blast");net.WriteVector(e.origin);net.WriteFloat(e.radius)
            net.WriteFloat(math.Clamp(e.damage*10,180,1800));net.Broadcast();B.sent=B.sent+1
            if B.Observe then B.Observe(e) end
        end) end)
    end
    B.Emit=enqueue
    function S.Blast(dmg)
        local inflictor=dmg:GetInflictor()
        -- ReportedPosition is the thrower's position for CBaseGrenade, not the explosion.
        -- Many add-ons name the gun or the player for an explosive round or a mine: they stand elsewhere, and only the damage
        -- knows where, if anybody told it.
        local origin
        if IsValid(inflictor) and not (inflictor:IsPlayer() or inflictor:IsNPC() or inflictor:IsWeapon()) then origin=inflictor:WorldSpaceCenter()
        else origin=dmg:GetDamagePosition() if origin.x==0 and origin.y==0 and origin.z==0 then return end end
        enqueue(origin,math.Clamp(dmg:GetDamage()*4,64,2048),dmg:GetDamage(),"damage")
    end
    local original,wrapped={},{}
    local function wrap(name,observe)
        local fn=util[name]
        if type(fn)~="function" then return end
        original[name]=fn
        wrapped[name]=function(...)
            -- Cosmetic observation failure must never interfere with the caller's damage.
            local ok,err=pcall(observe,...)
            if not ok then ErrorNoHalt("[NLGlass] blast observation: "..tostring(err).."\n") end
            return fn(...)
        end
        util[name]=wrapped[name]
    end
    wrap("BlastDamage",function(_,_,pos,radius,damage) enqueue(pos,radius,damage,"util.BlastDamage") end)
    wrap("BlastDamageInfo",function(info,pos,radius) enqueue(pos,radius,info:GetDamage(),"util.BlastDamageInfo") end)
    function B.Restore()
        B.active=false
        for name,fn in pairs(original) do if util[name]==wrapped[name] then util[name]=fn end end
    end
    hook.Add("AcceptInput","NLGlass.BlastInput",function(ent,input)
        local class=ent:GetClass()
        if string.lower(input)~="explode" or (class~="env_explosion" and class~="env_physexplosion") then return end
        local keys=ent:GetKeyValues() or {}
        local damage=tonumber(keys.iMagnitude or keys.imagnitude or keys.magnitude) or 100
        local radius=tonumber(keys.iRadiusOverride or keys.iradiusoverride or keys.radius) or damage*2.5
        enqueue(ent:GetPos(),radius>0 and radius or damage*2.5,damage,"input:"..class)
    end)
    B.Listen=C.Hook("EntityEmitSound","NLGlass.BlastSound",function(data)
        if data.OriginalSoundName~="BaseGrenade.Explode" and data.SoundName~="BaseGrenade.Explode" then return end
        local ent=data.Entity
        if not IsValid(ent) then return end
        local damage=ent.GetInternalVariable and ent:GetInternalVariable("m_flDamage") or 100
        local radius=ent.GetInternalVariable and ent:GetInternalVariable("m_DmgRadius") or 250
        enqueue(ent:GetPos(),tonumber(radius) or 250,tonumber(damage) or 100,"native-grenade")
    end)
    -- GMod's input hook observes native ExplosionCreate too: PoC barrels and RPGs both
    -- reached the env_explosion route with zero damage victims. No entity polling is needed.
    return B
end
S.InstallBlastObserver=installBlasts
installBlasts()
include("nlglass/guests.lua")
return S
