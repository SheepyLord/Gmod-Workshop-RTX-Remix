-- Native loader (ADR 0395): nothing of this add-on in a start where this machine's loader did not start RTX (an off switch such as -nonativeloader, a removed loader), as the companion's first autorun answers.
if NativeLoaderRTXStart and not NativeLoaderRTXStart() then return end
-- On a server whose host has the RTX package too, its copy of this add-on is here already (ADR 0584). This computer's own, which the RTX client module
-- starts later, would tell the renderer of every fire twice.
if NATIVELOADER_VERIFIED_MULTIPLAYER and RTXFluid then return end
-- MIT. Fire, smoke, steam and explosions as simulated matter (fluid/README.md): this add-on finds out where the game has them and tells the renderer. Every
-- client does that for itself. Nothing goes over the network, and a server needs nothing of it: it only hands the files on.
local FILES = {"i18n_data", "i18n", "options", "sprites", "sources", "capsules", "kinds", "blasts", "bodies", "watch", "core", "menu"}
if SERVER then
    AddCSLuaFile()
    for _, name in ipairs(FILES) do AddCSLuaFile("nlfluid/" .. name .. ".lua") end
    if file.Exists("nlfluid/blood.lua", "LUA") then AddCSLuaFile("nlfluid/blood.lua") end
    return
end
-- (Loaded again in a running game: what the last copy told ends first.)
if RTXFluid and RTXFluid.Stop then RTXFluid.Stop() end
RTXFluid = {}
RTXFluid.I18n = include("nlfluid/i18n.lua")
include("nlfluid/options.lua")
RTXFluid.Sprites = include("nlfluid/sprites.lua")
RTXFluid.Sprites.all = table.Add(table.Copy(RTXFluid.Sprites.systems), RTXFluid.Sprites.effects)
for i = 5, #FILES do include("nlfluid/" .. FILES[i] .. ".lua") end
-- Liquid blood flies in the same module and has nothing else to do with the rest.
if file.Exists("nlfluid/blood.lua", "LUA") then include("nlfluid/blood.lua") end
