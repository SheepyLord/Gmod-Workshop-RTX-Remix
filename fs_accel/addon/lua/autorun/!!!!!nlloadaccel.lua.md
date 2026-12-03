# !!!!!nlloadaccel.lua

The load accelerator's add-on (R26, [ADR 0140](../../../../docs/decisions/0140-the-load-accelerator.md)), deployed by the
package's `load-accelerator` part as `garrysmod/addons/nlloadaccel`. Its five `!` make it the first autorun of every
realm (GMod runs `lua/autorun` in name order across the add-ons). In RTX starts the autorun adopts the menu's
hooks. In a deliberately RTX-off start the player can enable this one folder after local verification.
The companion is hidden then, so the first map realm starts the accelerator.

Before creating convars or requiring a module, the script checks the existing RTX session report and marker.
The RTX-off path requires an inactive schema-1 report, the `accelerator-without-rtx` capability, a matching PID
and session token, and that token's marker in the loader's process-local listing below the readable report.
A plain on-disk marker or an absent capability gives no grant. The 0.16.0 RTX session check still works.
[RTX session check](../../../../docs/decisions/0206-rtx-a-removed-loader-left-removes-itself.md) · [RTX-off grant](../../../../docs/decisions/0318-the-load-accelerator-without-rtx-as-an-opt-in.md)

In the server and the client realm it:

1. Creates `nativeloader_load_accel` (archived, default 1; 0 leaves the module out from the next start) and
   `nativeloader_load_accel_verify` (not archived; 1 turns the checks on). The menu realm cannot see a client realm's
   Lua convar (RESEARCH, R24), so the client keeps "off" for the companion's menu script as
   `data/nativeloader/load_accel_off.txt` (written while the convar is 0, removed when it is 1, at once on a change).
   It also creates `nativeloader_load_accel_prefetch` (archived, default 1; ADR 0242), whose 0 the client keeps for the
   menu realm as `data/nativeloader/load_accel_prefetch_off.txt` the same way: the menu realm records each load's
   reads and reads them ahead. Then, when on, it includes the third round's Lua files, each with its own switch, before
   any module (sent to clients with `AddCSLuaFile`): [`nlloadaccel/load_callbacks.lua`](../nlloadaccel/load_callbacks.lua.md)
   first (ADR 0241: the load's hooks, timers and net receivers timed, the slowest named), then
   [`nlloadaccel/arc9_icons.lua`](../nlloadaccel/arc9_icons.lua.md) (ADR 0240: ARC9's attachment icons decoded when
   first drawn). Then it loads the `nlfsaccel` module ([`fs_accel`](../../../README.md)) when
   `util.IsBinaryModuleInstalled` finds it.
2. Calls `Install()` for the module's file lookup hooks (part A). They are hooked once per process: normally at menu
   start already, by the companion's [`load_accel.lua`](../../../../companion/nativeloader/lua/nativeloader/menu/load_accel.lua.md),
   which this only adopts (the other realm's copy of the module likewise). The module leaves them out once after a
   start that ended before a map had loaded with them (its marker `data/nativeloader/load_accel_pending.txt`), unless
   the loader recorded that start's end as a clean quit (ADR 0327); then one line says why. The checks' switch is passed on only when it is on, so a map change does not turn off checks turned
   on in the other realm.
3. Replaces `file.Find` with a function that, for a path that is not one of GMod's search paths (`GAME`, `LUA`,
   `DATA`, a mounted game's folder, ...) and the default or `namedesc` sorting, asks the module's index
   (`nlfsaccel.FindInAddon`, part B) and returns its answer when the path is an add-on's title; anything else (a
   wildcard in the folder part as well) and every date sorting goes to GMod's own `file.Find`. Before the first answer
   it compares GMod's and the index's answers for `*`, `lua/*` and `materials/*` in three mounted add-ons, spread over
   the list first: an add-on GMod's table does not hold (GMod finds nothing under it either) is skipped; any difference,
   or no mounted add-on to compare with, leaves every search to GMod for the session, with one console line saying
   which; while the index reports GMod's table changing, GMod answers and the next search tests again. With the checks
   on, every answer is also asked of GMod, a difference is printed (the first ten) and GMod's answer returned.
4. Invalidates the index on `GameContentChanged` (a subscription or a server's add-on mounted or unmounted).
5. 5 s after `InitPostEntity` tells the module a map has loaded (`Settled()`, so its start-up marker may come off) in
   the client realm and on a dedicated server (a listen server's own `InitPostEntity` comes before its client has
   loaded), and in the client realm prints the load's tally:
   `[nativeloader] load accelerator (client): N file lookups answered from memory in F folders; M add-on searches
   answered from the index` (and what the checks found, when they found anything). When links or junctions are among
   the folders cached ([ADR 0239](../../../../docs/decisions/0239-the-load-accelerator-caches-links-junctions-and-character-packs.md)),
   the folder count is followed by ` (L links)`.

`NLLOADACCEL` holds `{ find = <the replacement>, original = <GMod's file.Find> }` once it has run (false while it
gave up). Inputs: the module, GMod's file system. Outputs: console lines; in the client realm the off file. Tested by
[`test_load_accel.py`](../../../../tools/tests/test_load_accel.py.md).
