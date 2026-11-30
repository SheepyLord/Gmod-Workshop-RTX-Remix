# test_nlglass.py

R7-C also verifies authoritative pane break registration for bounded debris bullet forwarding;
weak/cracking impacts must register no region. The menu regression covers the local interaction
checkbox, all translations and restoring its default.

Second-pass density regression checks live topology and break-piece bounds, full area, large
and thin panes and all three tested piece sizes. Lit crack strips and walking/running/default
reset cases are covered in the engine harness. Deferred/coalesced client builds, cancellation,
late attachment and shared render/collision extrusion are covered. The module now runs 50 tests.

G1 integration (in-game findings): a player's physics-shadow collision follows the walk/run speed
rule (`walk_run`), the values Glass-Rewrite-Remix archived under shared setting names are reset
once and later choices kept (`settings_migration`), and fracture patterns vary in ray count,
spacing and per-ray ring radii with a ragged hole edge (`irregular` in the fracture harness).
The module now runs 52 tests.

Includes G1-A fix-pass regressions for oriented body contact, pre-movement player collision,
independent client convars, engine-effect-free map output routing, weak native last impacts,
blast ordering and the matching debris-budget bound.

Fracture regressions cover local hits beyond the old cap, weak energy/floor, revision caches,
tempered spiderwebs, 1/256 edge merging, perimeter omission, complete-group coarsening with holes,
bounded topology snapshots and repeatable near-cap timing output.

`test_draw_loop_keeps_every_draws_state_with_fewer_state_calls` (performance round 1) compares the draw loop with
the one before it: the same meshes with the same matrix, colour, alpha and material, fewer state calls.
Client cases count per-message builds and stationary drawing calls, test distance/eye-plane
culling, one readiness sync and targeted pane repair, and record 40-sample server/client handler
timings. The full module currently runs 45 tests, including catalog/compilation checks.

G1-A unit/integration acceptance under LuaJIT, invoked by `tools/test.ps1`:

```powershell
cd tools
python -m unittest tests.test_nlglass -v
```

Runs [the fracture harness](nlglass_fracture_harness.lua.md) and
[the engine harness](nlglass_engine_harness.lua.md) against the actual MIT add-on. Determinism is
also compared across fresh processes. Checks all Lua compiles without GLua conversion, all six
non-English catalogs are complete and MIT, and committed generated shipping data matches the
catalog build exactly. LuaJIT comes from PATH or the existing LOCALAPPDATA installation; missing
LuaJIT skips executable cases, never downloads it. Python catalog checks still execute.

Inputs are repository source and generated in-memory fixtures. Lua subprocesses have timeouts.
Output is unittest diagnostics. No game, game files, user.conf, native module, network or temporary
files outside this repo are used. Exit is unittest's (0 all pass, nonzero otherwise).


R9-G updates tempered expectations to irregular granules and queue expectations to immediate
breaking holes; weak crack queue bounds and deterministic area/snapshot checks remain.

R19 adds `test_late_join_snapshots_are_paced_per_player_once_per_connection` (the engine harness's
`sync_pacing`: glass F-02); `initial_sync` also checks one full initial sync per connection.
