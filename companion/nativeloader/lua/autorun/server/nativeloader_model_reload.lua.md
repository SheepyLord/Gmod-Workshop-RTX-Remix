# nativeloader_model_reload.lua

[ADR 0338](../../../../../docs/decisions/0338-no-model-reload-from-lua-while-a-hosted-map-runs.md): no model reload
from server Lua while the map runs. `r_flushlod` reloads studio models, and a reload frees the collision data of
models whose physics objects live on (the map's ragdolls, anything spawned); the next physics step that reads one ends
the game. gm_gmall_2 closed this way in the user's field game (2026-12-04) when wOS DynaBase's client reloaded the
shared model cache; the render guard refuses the client's flush, this file the server's later ones.

- **When.** Server realm (`autorun/server`), never sent to clients. Not on a dedicated server (`game.IsDedicated()`),
  and only in an RTX start of this machine's loader (`NativeLoaderRTXStart()`, set by
  `!!!!nativeloader_engine_guard.lua`); otherwise it returns before changing anything.
- **What.** Wraps `RunConsoleCommand` and `game.ConsoleCommand`. Until `InitPostEntity` everything passes, so an
  add-on's reload at the server's start (DynaBase's, after mounting its animations) still works. From then on a
  command line that starts with `r_flushlod` (any case, alone or among `;`-separated commands) is not run, and the
  console gets one English line per call site: `[nativeloader] r_flushlod left out while the map runs: ... (<file>:<line>)`.
  Every other command passes unchanged. A player typing `r_flushlod` in the console is not affected.
- **Tests.** `tools/tests/test_render_guard.py`'s `test_server_refuses_a_model_reload_once_the_map_runs` runs the file
  under LuaJIT with stand-ins (before and after `InitPostEntity`, both routes, the names, a dedicated server, a start
  without RTX).

Writes nothing. Has no exit code (a Garry's Mod autorun file).
