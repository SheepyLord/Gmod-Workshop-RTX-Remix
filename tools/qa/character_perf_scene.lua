-- The performance fixture in a clean gm_construct test copy. See character_perf_scene.lua.md.
assert(game.SinglePlayer() and game.GetMap() == "gm_construct", "Use single-player gm_construct")
assert(not NLCharacterScene, "Close the previous fixture first")
local S, tag = {}, "NL.CharacterScene"
local anchor = Vector(823, -657, -143)
local function floor(pos)
    local tr = util.TraceLine({start=pos+Vector(0,0,64), endpos=pos-Vector(0,0,512), mask=MASK_SOLID_BRUSHONLY})
    assert(tr.Hit and not tr.StartSolid, "No usable courtyard floor")
    return tr.HitPos + Vector(0,0,2)
end
local spot = floor(anchor)
local target = floor(anchor + Vector(115,0,0))
local gaze = (target+Vector(0,0,42)-spot-Vector(0,0,64)):Angle()
local function view(label)
    if label == "six" or label == "twenty" or label == "pile" then
        local eye = spot + Vector(-90,0,158)
        return {origin=eye, angles=(target+Vector(83,0,26)-eye):Angle(), fov=75, drawviewer=false}
    end
    return {origin=spot+Vector(0,0,61), angles=Angle(11,0,0), fov=65, drawviewer=false}
end
if CLIENT then
    local camera, after, finish
    function S.stage(label)
        camera = view(label)
        after, finish = nil, nil
        return {eye=tostring(camera.origin), angles=tostring(camera.angles), fov=camera.fov}
    end
    function S.drive(start, seconds)
        assert(camera and not after and start>SysTime(), "No scene, duplicate or late drive")
        after, finish = start, start+seconds
    end
    hook.Add("CalcView",tag,function() return camera end)
    hook.Add("PreDrawViewModel",tag,function() if camera then return true end end)
    hook.Add("InputMouseApply",tag,function() if camera then return true end end)
    hook.Add("CreateMove",tag,function(cmd)
        if not camera then return end
        local aim, buttons, now = gaze, 0, SysTime()
        local gun = LocalPlayer():GetActiveWeapon()
        if after and now >= after and now < finish and IsValid(gun) and gun:GetClass()=="weapon_physgun" then
            local t = (now-after) % 5
            if t >= .5 and t < 2.7 then
                local fraction = math.Clamp((t-.8)/1.3,0,1)
                aim = Angle(gaze.p-23*fraction, gaze.y+7*math.sin(fraction*math.pi),0)
                buttons = IN_ATTACK
            end
        end
        cmd:ClearMovement()
        cmd:SetButtons(buttons)
        cmd:SetViewAngles(aim)
    end)
    function S.close()
        for _, name in ipairs({"CalcView","PreDrawViewModel","InputMouseApply","CreateMove"}) do
            hook.Remove(name,tag)
        end
        NLCharacterScene = nil
    end
else
    local ply = assert(player.GetHumans()[1],"No local player")
    local M = assert(mmdhl,"Model Hotloader is required")
    local old = {pos=ply:GetPos(), move=ply:GetMoveType(), angles=ply:EyeAngles(), weapon=ply:GetActiveWeapon()}
    local current, generation, created = nil, 0, {}
    local function clear()
        generation = generation+1
        hook.Remove("Tick",tag)
        for _, ent in ipairs(created) do
            if IsValid(ent) then
                if ent:IsNPC() and M.active and M.active.HandBack then M.active.HandBack(ent,"cleanup") end
                ent:Remove()
            end
        end
        created = {}
    end
    local function resolve(prefix)
        assert(type(prefix)=="string" and #prefix>=8 and prefix:match("^%x+$"),"Use a model ID or prefix")
        local _, dirs = file.Find("mmd_hotloader/assets/*","DATA")
        local match
        for _, id in ipairs(dirs or {}) do
            if #id==64 and id:sub(1,#prefix)==prefix:lower() then
                assert(not match,"Ambiguous model prefix")
                match = id
            end
        end
        return assert(match,"Missing local asset "..prefix)
    end
    local function add(class, model, pos)
        local ent = ents.Create(class)
        assert(IsValid(ent),"Cannot make "..class)
        created[#created+1] = ent
        ent:SetModel(model)
        ent:SetPos(pos)
        ent:SetAngles(Angle(0,180,0))
        if class == "npc_citizen" then ent:SetKeyValue("citizentype","4") end
        ent:Spawn()
        ent:Activate()
    end
    -- A carrier becomes a Life actor on the next tick. Wait for all bindings before
    -- issuing any action. Neither a delayed timer nor a retry can repeat a command.
    local function configure(run, state)
        local life = assert(M.life,"Missing Life layer")
        local deadline = SysTime()+5
        local function prepare()
            if run~=generation or state.configured or state.error then return end
            for i, ent in ipairs(created) do
                assert(IsValid(ent),"Actor lost before binding")
                local p = life.Person(ent)
                if not p or (life.CHOICE and not p.selection) then
                    if SysTime()>=deadline then state.error="No Life binding for actor "..i return end
                    return false
                end
            end
            state.configured = true
            for i, ent in ipairs(created) do
                local p, rig = life.Person(ent), state.rigs[i]
                rig.seed = p.m.seed
                if not ent:IsNPC() then
                    local function command(action, target)
                        assert(life.Person(ent)==p and life.MayAsk(ply,ent),"Actor changed or request refused")
                        local token = life.CHOICE and assert(p.selection,"Missing current selection") or nil
                        local entry = {actor=i, action=action, before=p.rest, bound=token~=nil}
                        state.requests[#state.requests+1] = entry
                        local accepted = life.Asked(ply,ent,action,"",token)
                        entry.after, entry.state = p.rest, p.m.state
                        -- Older servers return nil on success. Read back the accepted rest in both.
                        entry.accepted = accepted~=false and life.Person(ent)==p and p.rest==target
                        assert(entry.accepted,"Actor "..i.." rejected "..action)
                    end
                    if p.rest=="lifeless" then command("awake","awake") end
                    if i%3==2 then
                        if p.rest=="asleep" then command("wake","awake") end
                        assert(p.rest=="awake","Expected an awake ragdoll")
                        state.awakeRequested = state.awakeRequested+1
                    else
                        if p.rest~="asleep" then command("sleep","asleep") end
                        assert(p.rest=="asleep" and p.m.state=="asleep","Expected a sleeping ragdoll")
                        state.sleepRequested = state.sleepRequested+1
                    end
                    rig.rest = p.rest
                end
            end
            state.ready, state.loading = true, SysTime()-state.started
        end
        local function attempt()
            local ok, result = pcall(prepare)
            if not ok then state.error=tostring(result)
            elseif result==false then timer.Simple(.05,attempt) end
        end
        attempt()
    end
    function S.stage(label, prefixes)
        local n = assert(({empty=0,stock=0,one=1,action=1,six=6,pile=6,twenty=20,removed=0})[label],"Bad fixture")
        clear()
        ply:SetMoveType(MOVETYPE_NOCLIP)
        ply:SetPos(spot)
        ply:SetLocalVelocity(vector_origin)
        ply:SetEyeAngles(gaze)
        if ply:HasWeapon("weapon_physgun") then ply:SelectWeapon("weapon_physgun") end
        local run = generation
        local state = {label=label, expected=n, spawned=0, models={}, rigs={}, started=SysTime(),
            requests={}, awakeRequested=0, sleepRequested=0,
            takes=0, returns=0, heldTicks=0, maxDriven=0, picks=0, releases=0, gripSamples=0, peakError=0}
        current = state
        if label=="stock" then
            add("npc_citizen","models/Humans/Group01/male_07.mdl",target)
            add("prop_physics","models/props_junk/wood_crate001a.mdl",target+Vector(0,51,24))
        end
        if n==0 then state.ready=true return state end
        for _, prefix in ipairs(prefixes) do state.models[#state.models+1] = resolve(prefix) end
        assert(#state.models>0,"No model prefixes")
        local function spawn(i)
            if run~=generation then return end
            if i>n then configure(run,state) return end
            local index = i-1
            local row = math.floor(index/5)
            local side = ({0,-1,1,-2,2})[index%5+1]
            local pos = floor(target+Vector(row*62,side*59,0))
            local npc = i%3==1
            if label=="pile" and not npc then
                pos = floor(target+Vector(55,i<4 and -58 or 58,0))
                if i%3==0 then pos=pos+Vector(7,0,83) end
            end
            local id = state.models[(i-1)%#state.models+1]
            local opts = {role=npc and "citizen" or "ragdoll",backend="source",weapon="none",
                position={pos:Unpack()},angles={0,180,0}}
            M.Spawn(ply,id,opts,function(ent,why)
                if run~=generation then if IsValid(ent) then ent:Remove() end return end
                if not IsValid(ent) then state.error=tostring(why or "Invalid actor") return end
                created[#created+1] = ent
                state.spawned = state.spawned+1
                local rig = M.GetRig and M.GetRig(ent)
                state.rigs[i] = {id=id:sub(1,12), role=opts.role, model=ent:GetModel(),
                    bodies=ent:GetPhysicsObjectCount(), bones=rig and rig.bones and #rig.bones,
                    scale=rig and rig.scale}
                timer.Simple(0,function()
                    local ok, err = pcall(spawn,i+1)
                    if not ok then state.error=tostring(err) end
                end)
            end)
        end
        spawn(1)
        return state
    end
    function S.status()
        return current
    end
    function S.drive(after, seconds)
        local state, actor = current, created[1]
        assert(state and state.ready and not state.armed and after>SysTime(),"Unready, duplicate or late drive")
        assert(IsValid(actor) and actor:IsNPC(),"Missing primary citizen")
        local A = assert(M.active,"No Active Ragdoll layer")
        state.armed = true
        local held, waiting = false, false
        hook.Add("Tick",tag,function()
            local now = SysTime()
            if now<after then return end
            if now>=after+seconds or not IsValid(actor) then hook.Remove("Tick",tag) return end
            local n, owns = 0, false
            for ent, st in pairs(A.Driven()) do
                if st.id then n=n+1 end
                if st.npc==actor and st.drag and st.drag.ply==ply then
                    owns = true
                    state.heldTicks = state.heldTicks+1
                    local d = st.drag
                    local part = st.bodies and st.bodies[d.grab]
                    if IsValid(part) and d.at and d.reach then
                        local endpoint = ply:EyePos()+ply:GetAimVector()*d.reach
                        local actual = part:LocalToWorld(d.at)
                        local gap = actual:Distance(endpoint)
                        if d.to then
                            local error = actual:Distance(d.to)
                            state.targetSamples = (state.targetSamples or 0)+1
                            state.peakTargetError = math.max(state.peakTargetError or 0,error)
                            state.totalTargetError = (state.totalTargetError or 0)+error
                        end
                        state.gripSamples = state.gripSamples+1
                        state.peakError = math.max(state.peakError,gap)
                        state.totalError = (state.totalError or 0)+gap
                    end
                end
            end
            if owns~=held then
                if owns then state.picks=state.picks+1 else state.releases=state.releases+1 end
                held = owns
            end
            local taken = A.Waiting(actor)
            if taken~=waiting then
                if taken then state.takes=state.takes+1 else state.returns=state.returns+1 end
                waiting = taken
            end
            state.maxDriven=math.max(state.maxDriven,n)
        end)
    end
    function S.close()
        clear()
        if IsValid(ply) then
            ply:SetMoveType(old.move)
            ply:SetPos(old.pos)
            ply:SetEyeAngles(old.angles)
            if IsValid(old.weapon) then ply:SelectWeapon(old.weapon:GetClass()) end
        end
        NLCharacterScene = nil
    end
end
NLCharacterScene = S
return SysTime()
