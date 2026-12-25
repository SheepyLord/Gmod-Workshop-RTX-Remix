# rtx_water.lua

Its first line returns in a start where the loader did not start RTX (`NativeLoaderRTXStart()`, the verified multiplayer initializer excepted; the RTX package's ADR 0395), so nothing of RTX Water runs or prints. Otherwise, on the server this autorun sends the Water client scripts and the previous native-module handoff include. On the client it initializes the Water modules and schedules the first map scan after InitPostEntity. It has no standalone command.

The server also includes `sv_bullets.lua` (where bullets go into the water), `sv_ride.lua` (floating things ride the waves in the
host's own game) and `sh_stand.lua` (a character stands on the water; both realms, for the context menu and the player's own feet).

What a body does in the water starts at [`cl_contacts.lua`](../rtx_water/cl_contacts.lua.md); that page says which file does what.

After the includes it calls `RTXWater.MoveOldDefaults()` (GitHub issue 32, the RTX package's ADR 0374): a game that still holds an old default, Medium simulation quality (`rtx_water_interaction_quality` 2) or 30 wave updates a second (`rtx_water_interaction_rate` 30), gets the new one (High, 60) once; `rtx_water_defaults` records the version of the defaults moved to, and a value the player chose otherwise stays. Version 3 of the defaults (the RTX package's ADR 0540) moves what the package's first-run table had given every new player: splashes 0, splash and wave strength 3, 1,000 drops, each by itself, and the custom look with its refraction of 1.099 only where all four of its values are the old ones.
