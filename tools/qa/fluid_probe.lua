-- Fire, smoke and explosions in the running game, for whoever tests fluid/ there. Run it in both realms of a single-player test session (sv_cheats 1).
--   server: rtx_fluid_scene [what]   puts one of everything before the player, or only "fire", "burning", "npc", "chimney", "steam", "trail", "volume",
--                                   "grenade", "system"; "clear" takes all of it away; "bang", "barrel", "rocket", "effect", "water" blow something up
--   client: rtx_fluid_check          holds the variables that the module reads against what Lua knows of the same entities, and says what is told now
-- Prints lines that begin with RTX_FLUID. Documented in fluid_probe.lua.md beside this file.
if SERVER then
    if not game.SinglePlayer() then print("RTX_FLUID_FAIL single-player only") return end
    local NAME = "rtx_fluid_scene"
    local function before(player, ahead, right, up)
        local flat = Angle(0, player:EyeAngles().y, 0)
        local at = player:GetPos() + flat:Forward() * ahead + flat:Right() * right
        local tr = util.TraceLine({start = at + Vector(0, 0, 60), endpos = at - Vector(0, 0, 400), mask = MASK_SOLID_BRUSHONLY})
        return (tr.Hit and tr.HitPos or at) + Vector(0, 0, up or 0), flat
    end
    local function make(class, at, angles, values)
        local ent = ents.Create(class)
        if not IsValid(ent) then print("RTX_FLUID no such entity: " .. class) return end
        ent:SetPos(at) ent:SetAngles(angles or Angle())
        for key, value in pairs(values or {}) do ent:SetKeyValue(key, value) end
        ent:SetName(NAME) ent:Spawn() ent:Activate()
        return ent
    end
    local SCENE = {
        fire = function(p)
            for i, size in ipairs({24, 64, 96, 160}) do
                local fire = make("env_fire", before(p, 260, -260 + i * 110), nil, {firesize = tostring(size), health = "3600", spawnflags = "7", fireattack = "1"})
                if fire then fire:Fire("StartFire") end
            end
        end,
        burning = function(p)
            for i, model in ipairs({"models/props_junk/wood_crate001a.mdl", "models/props_junk/wood_pallet001a.mdl", "models/props_c17/oildrum001.mdl"}) do
                local prop = make("prop_physics", before(p, 380, -200 + i * 90, 24), nil, {model = model, spawnflags = "256"})
                if prop then prop:Ignite(3600) end
            end
        end,
        npc = function(p) local npc = make("npc_citizen", before(p, 380, 160), nil, {citizentype = "1"}) if npc then npc:SetHealth(1e6) npc:Ignite(3600) end end,
        chimney = function(p) make("env_smokestack", before(p, 500, -240, 8), nil, {InitialState = "1", BaseSpread = "12", SpreadSpeed = "15", Speed = "40", StartSize = "20", EndSize = "60", Rate = "24", JetLength = "260", rendercolor = "90 90 90", renderamt = "255", SmokeMaterial = "particle/SmokeStack.vmt"}) end,
        steam = function(p) make("env_steam", before(p, 500, -60, 40), Angle(-20, 0, 0), {InitialState = "1", type = "0", SpreadSpeed = "15", Speed = "160", StartSize = "8", EndSize = "30", Rate = "30", JetLength = "140", rendercolor = "255 255 255", renderamt = "255"}) end,
        trail = function(p) make("env_smoketrail", before(p, 500, 100, 30), nil, {opacity = ".6", spawnrate = "20", lifetime = "4", startcolor = "120 120 120", endcolor = "60 60 60", emittime = "0", minspeed = "5", maxspeed = "12", startsize = "14", endsize = "60", spawnradius = "6"}) end,
        volume = function(p) make("env_particlesmokegrenade", before(p, 620, 260, 10)) end,
        system = function(p) local s = make("info_particle_system", before(p, 620, -100), nil, {effect_name = "fire_large_01", start_active = "1"}) if s then s:Fire("Start") end end,
    }
    SCENE.grenade = SCENE.volume
    local BANG = {
        bang = function(at) local e = make("env_explosion", at + Vector(0, 0, 8), nil, {iMagnitude = "120", spawnflags = "1"}) if e then e:Fire("Explode") end end,
        barrel = function(at) local e = make("prop_physics", at + Vector(0, 0, 24), nil, {model = "models/props_c17/oildrum001_explosive.mdl"}) if e then e:TakeDamage(500) end end,
        rocket = function(at, p) local e = make("rpg_missile", p:EyePos() + p:EyeAngles():Forward() * 60, p:EyeAngles()) if e then e:SetOwner(p) e:SetVelocity(p:EyeAngles():Forward() * 900) end end,
        effect = function(at) local d = EffectData() d:SetOrigin(at + Vector(0, 0, 8)) util.Effect("Explosion", d, true, true) end,
        water = function(at) local d = EffectData() d:SetOrigin(at) d:SetScale(128) d:SetFlags(4) util.Effect("WaterSurfaceExplosion", d, true, true) end,
    }
    concommand.Add(NAME, function(player, _, words)
        local what = words[1] or "all"
        if what == "clear" then for _, e in ipairs(ents.FindByName(NAME)) do e:Remove() end return print("RTX_FLUID cleared") end
        if BANG[what] then return BANG[what](before(player, 300, 0), player) end
        for name, put in pairs(SCENE) do if (what == "all" and name ~= "grenade") or what == name then put(player) end end
        print("RTX_FLUID scene " .. what)
    end)
    print("RTX_FLUID server ready")
    return
end

local function line(...) print("RTX_FLUID " .. string.format(...)) end
concommand.Add("rtx_fluid_check", function()
    local F, problems = RTXFluid, 0
    local function wrong(...) problems = problems + 1 print("RTX_FLUID_WRONG " .. string.format(...)) end
    if not F or not F.Open() then print("RTX_FLUID_FAIL no module") return end
    local native = F.native
    local can, why, noticed, noticedWhy, asks, asksWhy = native.State()
    line("runs %s (%s); renderer %s %s; explosions %s %s; entities %s %s", tostring(F.running), tostring(F.why), tostring(can), tostring(why), tostring(noticed), tostring(noticedWhy), tostring(asks), tostring(asksWhy))
    -- What the module reads against what Lua knows: place, skin, scale, collision group, colour.
    local held, classes = 0, {}
    for _, ent in ipairs(ents.GetAll()) do
        local vars = ent:EntIndex() >= 0 and native.EntityVars(ent:EntIndex())
        if vars then
            classes[vars.class] = (classes[vars.class] or 0) + 1
            local function same(name, mine, theirs, by)
                if vars[name] == nil or theirs == nil then return end
                held = held + 1
                if math.abs(mine - theirs) > (by or 0.01) then wrong("%s of %s (%s): %s, Lua says %s", name, tostring(ent), vars.class, tostring(mine), tostring(theirs)) end
            end
            if not IsValid(ent:GetParent()) and isvector(vars.m_vecOrigin) and ent:GetVelocity():LengthSqr() < 1 then same("m_vecOrigin", vars.m_vecOrigin:Distance(ent:GetNetworkOrigin()), 0, 1) end
            same("m_nSkin", vars.m_nSkin, ent:GetSkin())
            same("m_flModelScale", vars.m_flModelScale, ent:GetModelScale(), 0.02)
            same("m_CollisionGroup", vars.m_CollisionGroup, ent:GetCollisionGroup())
            if isvector(vars.m_clrRender) and ent:GetRenderFX() == 0 then same("m_clrRender", vars.m_clrRender.x * 255, ent:GetColor().r, 1) end
        end
    end
    line("%d numbers of %d classes held against Lua's own", held, table.Count(classes))
    if asks and held < 20 then wrong("only %d numbers to compare", held) end
    for _, w in pairs(F.Watch.list) do
        local vars = native.EntityVars(w.index)
        local s = w.sources[1]
        line("%s %s (%s%s): %d sources%s", tostring(w.ent), w.ent:GetClass(), vars and vars.class or "?", vars and vars.effect and ", " .. vars.effect or "", #w.sources,
            s and string.format(", kind %d, radius %.1f, strength %.2f, hides within %.0f, state %s", s.kind, s.radius, s.options.strength, s.options.hide, tostring(native.SourceState(s.id))) or "")
    end
    RunConsoleCommand("rtx_fluid_status")
    print(problems == 0 and can and noticed and asks and "RTX_FLUID_PASS" or "RTX_FLUID_FAIL " .. problems .. " wrong")
end)
line("client ready")
