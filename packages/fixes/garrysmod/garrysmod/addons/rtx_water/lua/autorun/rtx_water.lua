-- Native loader (ADR 0206, ADR 0395): only in this machine's RTX starts, as the companion's first autorun says, or under the verified multiplayer initializer; an off switch, a removed loader or files a loader left behind run none of this.
if not (NATIVELOADER_VERIFIED_MULTIPLAYER or NativeLoaderRTXStart and NativeLoaderRTXStart()) then return end
-- On a server whose host has the RTX package too, its copy of this add-on is here already and hears what the server says (ADR 0584). This
-- computer's own, which the RTX client module starts later without a net of its own, would take over its tables and hear nothing.
if NATIVELOADER_VERIFIED_MULTIPLAYER and RTXWater then return end
-- RTX Water: path-traced water for Garry's Mod RTX, on any map.
-- Water type, waves, and the waves and splashes players, objects and bullets make in it, all
-- client side; the server only reports where bullets go into the water (sv_bullets.lua) and, in the
-- host's own game, lets floating things ride the waves (sv_ride.lua).
-- The materials live in the Remix mod rtx-remix/mods/rtx_water.

local FILES = {
	"rtx_water/cl_data.lua",
	"rtx_water/cl_core.lua",
	"rtx_water/cl_options.lua",
	"rtx_water/cl_surface.lua",
	"rtx_water/cl_kinds.lua",
	"rtx_water/cl_ripples.lua",
	"rtx_water/cl_bodies.lua",
	"rtx_water/cl_contacts.lua",
	"rtx_water/cl_splash.lua",
	"rtx_water/cl_clouds.lua",
	"rtx_water/cl_white.lua",
	"rtx_water/cl_mist.lua",
	"rtx_water/cl_prints.lua",
	"rtx_water/cl_runoff.lua",
	"rtx_water/cl_wet.lua",
	"rtx_water/cl_reach.lua",
	"rtx_water/cl_lens.lua",
	"rtx_water/cl_under.lua",
	"rtx_water/cl_ride.lua",
	"rtx_water/cl_sounds.lua",
	"rtx_water/cl_native.lua",
	"rtx_water/sh_stand.lua",
	"rtx_water/cl_menu.lua",
}

if SERVER then
	AddCSLuaFile("rtx_water/previous_native.lua")
	for _, f in ipairs(FILES) do AddCSLuaFile(f) end
	include("rtx_water/sv_bullets.lua")
	include("rtx_water/sv_ride.lua")
	include("rtx_water/sh_stand.lua")
	return
end

RTXWater = RTXWater or {}
for _, f in ipairs(FILES) do include(f) end
-- Settings that still hold an old default move to the new one once (GitHub issue 32).
RTXWater.MoveOldDefaults()

-- World brush surfaces exist from InitPostEntity on; gmRTX finishes its own map setup
-- (texture categories, material fixers) in the seconds after, so start after it.
hook.Add("InitPostEntity", "RTXWater_Boot", function()
	timer.Simple(2, function() RTXWater.Start() end)
end)
