-- MIT. Replicated gameplay convars must exist in both realms to receive server values.
local C = {}
-- Two names are new since 2026-12-24 (ADR 0551), because their meaning is: rtx_glass_windows (was rtx_glass_map_kind, without "auto") and
-- rtx_glass_shard_size (was rtx_glass_piece_size: the pattern that broke glass then needed other numbers).
C.Settings = {
    {"rtx_glass_windows", "auto"}, {"rtx_glass_spawn_kind", "annealed"},
    {"rtx_glass_strength", "1", 0.1, 10}, {"rtx_glass_show_cracks", "1", 0, 1},
    {"rtx_glass_shard_size", "8", 4, 32}, {"rtx_glass_velocity_transfer", "1", 0, 3},
    {"rtx_glass_player_break_speed", "250", 0, 1000}, {"rtx_glass_player_mass", "85", 1, 500},
    {"rtx_glass_blast_windows", "1", 0, 1},
    -- What is left in the frame of a pane that broke whole, in percent of what is made for it (0: nothing stays, nothing
    -- comes down later), and whether players and characters take loose glass with them that they touch (ADR 0567).
    {"rtx_glass_leftovers", "100", 0, 200}, {"rtx_glass_touch", "1", 0, 1},
}
C.Kinds = {annealed=true, tempered=true, wired=true}
-- Which words a setting that is one of several may hold.
-- "game" leaves a map's windows as the engine has them.
C.Choices = {rtx_glass_windows={auto=true, game=true, annealed=true, tempered=true, wired=true}, rtx_glass_spawn_kind=C.Kinds}
C.Debris = {{"rtx_glass_debris_lifetime","120"},{"rtx_glass_debris_budget","2000"},
    {"rtx_glass_debris_interact","1"},{"rtx_glass_debris_collide_with","3"},{"rtx_glass_sounds","100"},{"rtx_glass_crumbs","1"},
    {"rtx_glass_rain","1"},{"rtx_glass_give","100"}}
if CLIENT then
    CreateClientConVar("rtx_glass_debris_collide_with", "3", true, false, "Source collision target flags", 0, 15)
end
for _,s in ipairs(C.Settings) do
    CreateConVar(s[1],s[2],FCVAR_ARCHIVE+FCVAR_REPLICATED+FCVAR_NOTIFY,"Native loader glass setting",s[3],s[4])
end
-- From which speed on, squared, whoever goes through a frame takes loose glass along. Switched off: only who runs.
function C.Pace() return GetConVar("rtx_glass_touch"):GetBool() and 400 or math.max(400,C.Number("rtx_glass_player_break_speed",250)^2) end
-- A hook that is there only while it is wanted, so that a map without glass costs no call: f(true) puts it up, f(false) takes it down.
function C.Hook(event, name, f)
    local there=false
    hook.Remove(event,name)
    return function(wanted)
        wanted=wanted and true or false
        if wanted==there then return end
        there=wanted
        if wanted then hook.Add(event,name,f) else hook.Remove(event,name) end
    end
end
function C.Number(name, default)
    local c=GetConVar(name)
    return c and c:GetFloat() or default
end
function C.Kind(name)
    local c=GetConVar(name)
    local value=c and c:GetString()
    if C.Choices[name][value] then return value end
    return name=="rtx_glass_windows" and "auto" or "annealed"
end
return C
