-- Native loader (ADR 0395): nothing of this add-on in a start where this machine's loader did not start RTX (an off switch such as -nonativeloader, a removed loader), as the companion's first autorun answers.
if NativeLoaderRTXStart and not NativeLoaderRTXStart() then return end
-- On a server whose host has the RTX package too, its copy of this add-on is here already and hears what the server says (ADR 0584). This
-- computer's own, which the RTX client module starts later without a net of its own, would take over its tables and hear nothing.
if NATIVELOADER_VERIFIED_MULTIPLAYER and NLSounds then return end
-- MIT (the code; the recordings have terms of their own, SOUNDS-LICENSE.txt). The RTX package's sounds: one table of names, one way to ask.
-- RTX Water, the glass, the Model Hotloader's characters and whoever else wants to say what happens ("water.body", "glass.tick") and
-- how strongly; which take, how loud, how far and whether there is room for it is decided here (play.lua). The clips lie in a few
-- archives, mounted when the first of theirs is wanted. While nothing sounds nothing of this runs: no hook, no timer.
NLSounds = NLSounds or {}
local S = NLSounds
S.VERSION = 1
if SERVER then
    AddCSLuaFile()
    for _, name in ipairs({"bank", "voices", "pick", "play"}) do AddCSLuaFile("nlsounds/" .. name .. ".lua") end
end
include("nlsounds/pick.lua")
if CLIENT then include("nlsounds/play.lua") end

-- Beside a sound muffler ("Sound Muffler Extended", Workshop 3529402381; its hooks are named ...SMEMuffler). It answers every sound, on the
-- server with false and a message of its own, on the client with true, and so ends the hook EntityEmitSound for everybody who is asked
-- after it; who that is is chance. Its author wants it asked last ("at the bottom of the stack to let other hooks modify sounds") and names it with
-- that in mind, but names order nothing there. The gamemode's own function is what the game asks last: there it goes, and does what it did.
-- And our sounds in plain sight are not its business: it looks twelve times for walls, half a thousandth of a second for each sound and for each
-- step of a loop's loudness (one fall: two hundred), and what stands in the open it leaves as it is.
-- Once a map, and not at all with nlsounds_muffler_last at 0 (the server's word for everybody). The add-on itself, its files and its settings stay as they are;
-- should it hang its hook up again later in a map, it ends the hook for others as it does by itself, and is heard once all the same.
local EVENT, OWN = "EntityEmitSound", S.ROOT
local last = CreateConVar("nlsounds_muffler_last", "1", {FCVAR_ARCHIVE, FCVAR_REPLICATED},
    "Sound Muffler Extended is asked after all other sound hooks, so that they are heard at all; read when a map begins (0: its hook stays where it hangs itself)", 0, 1)
local sight = {mask = MASK_SOLID_BRUSHONLY}
local function inSight(sound)
    local at = sound.Pos or IsValid(sound.Entity) and sound.Entity:WorldSpaceCenter()
    if not at then return false end
    sight.start, sight.endpos = EyePos(), at
    local tr = util.TraceLine(sight)
    return not tr.Hit or tr.HitPos:DistToSqr(at) < 400
end
function S.MufflerLast()
    local gm, asked = GAMEMODE, hook.GetTable()[EVENT]
    if not gm or not asked then return end
    for name, muffle in pairs(asked) do
        if isstring(name) and isfunction(muffle) and name:find("SMEMuffler$") then
            hook.Remove(EVENT, name)
            local before = gm[EVENT]
            gm[EVENT] = function(self, sound)
                local answer
                if before then answer = before(self, sound) end
                if answer ~= nil then return answer end
                if CLIENT and isstring(sound.SoundName) and sound.SoundName:find(OWN, 1, true) and inSight(sound) then return end
                return muffle(sound)
            end
            return name
        end
    end
end
hook.Add("InitPostEntity", "NLSounds.Muffler", function()
    hook.Remove("InitPostEntity", "NLSounds.Muffler")
    if last:GetBool() then S.MufflerLast() end
end)
