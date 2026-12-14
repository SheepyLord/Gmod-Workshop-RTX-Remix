# rtx_water.lua

Its first line returns in a start where the loader did not start RTX (`NativeLoaderRTXStart()`, the verified multiplayer initializer excepted; the RTX package's ADR 0395), so nothing of RTX Water runs or prints. Otherwise, on the server this autorun sends the Water client scripts and the previous native-module handoff include. On the client it initializes the Water modules and schedules the first map scan after InitPostEntity. It has no standalone command.

After the includes it calls `RTXWater.MoveOldDefaults()` (GitHub issue 32, the RTX package's ADR 0374): a game that still holds an old default, Medium simulation quality (`rtx_water_interaction_quality` 2) or 30 wave updates a second (`rtx_water_interaction_rate` 30), gets the new one (High, 60) once; `rtx_water_defaults` records the version of the defaults moved to, and a value the player chose otherwise stays.
