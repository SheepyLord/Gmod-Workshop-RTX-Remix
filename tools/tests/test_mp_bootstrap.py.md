# test_mp_bootstrap.py

Runs ten discovered unittest cases and the LuaJIT scenarios against the complete production
client bootstrap and the actual packaged cl_rtx.lua. Use tools/test.ps1 or
`python -m unittest discover -s tools/tests -p test_mp_bootstrap.py`
from the repository root. Includes approved/denied fallback boundaries, initialization order and
hook ownership, require caching, literal catalog reads, scoped networking that suppresses owned sends
even when a remote server pools their channel, preserved engine errors for invalid calls and untouched
global net behavior, owned receiver registration kept out of the engine table, unchanged globals,
errors and early exits. LuaJIT is optional
on CI; no game, GPU, temporary files, network or user configuration is needed. Exit zero on success.

The model-reload and normal-load-marker cases use packages/fixes/garrysmod/garrysmod/addons/remixbinary/lua/autorun/cl_rtx.lua
by default. Set NATIVELOADER_TEST_RTX_LUA to a staged source path to validate a pending import.
These cases assert the normal initial/map-initialization timer behavior and the verified late-load
cache-flush guard; bootstrap scenarios also verify the marker is private to each owned environment.
`test_the_final_flush_runs_with_queued_rendering_off` (R4-28): the map-initialization flush switches
`mat_queue_mode` to 0, waits frames, flushes with it off and puts the player's value back; already
off it flushes at once; a switch that does not take skips the flush with a message.

[ADR 0056](../../docs/decisions/0056-guard-and-startup-fallbacks.md) cases: a realm whose normal
loading already ran the payload (cl_rtx.lua's NATIVELOADER_RTX_NORMAL_LOAD, also checked in the
actual file) finishes without a second run on a listen host or an sv_allowcslua 1 server, and
elsewhere leaves out only the add-on that set it; a realm without hook/CompileString finishes instead of
being recompiled on every poll; a server-delivered entity class keeps its definition; and owned
OnGamemodeLoaded, PostGamemodeLoaded and Initialize callbacks are replayed before InitPostEntity.

[ADR 0336](../../docs/decisions/0336-rtx-packages-lua-and-debugging-in-multiplayer.md): `test_another_verified_packages_lua_runs_and_is_reported`
runs `other_package`: a second verified RTX package's Lua (the gm_construct remaster's shape) runs with the RTX
package's, its autorun includes its own file, which reads its own data through `file.Read` on the LUA path, and the
payload's `packages` names it.

Review of 2026-12-06 ([ADR 0364](../../docs/decisions/0364-the-server-view-is-a-live-window-on-the-game.md)):
`test_private_hooks_are_removed_answer_fully_and_globals_read_live` runs `private_hooks` with the module's private hooks
on: a private hook is listed by the package's `GetTable`, answers with six values, is removed by `hook.Remove` and has
its carrier in the game's table; `rawget(_G, name)` in package code reads the game's globals live and its own. The
package's client commands are the engine's (the fixture's command reaches the engine's table and runs there).
