# GMall 2: quit to desktop after loading (2026-12-04)

Branch: `codex/gmall-secondary-collision` from `dea62f15`. Package only. The field game was read
for evidence and was not changed.

## Report and cause

The user reported that gm_gmall_2 quit to desktop after loading with Workshop item 3850281578,
the `gm-gmall-2-rtx` content package; other maps loaded. The field minidump
`gmod_win64_20261204_011919_1_PureClass.mdmp` and the retained stack in
`out/gmall-field-crash/exception-stack.txt` put the server thread at:

`mmd::captureSecondaryScene` (`native/bridge.cpp:190`) -> VPhysics's collision query constructor
(`vphysics.dll+0xa680`, call at `+0xa6bC`) -> a collision shape's virtual slot 2 -> VPhysics's
pure virtual handler -> `WriteMiniDump`. This is a native termination; Lua's `pcall` cannot stop it.
The dump did not retain enough of the collision object to name the entity or add-on that made it.

The disassembly of the field's `vphysics.dll` has a single MSVC pure virtual stub matching the
call/branch pattern at RVA `0xc036c`. Its pointer occurs in VPhysics's virtual tables. The
collision query constructor invokes slot 2 of each supplied shape; a shape whose slot 2 is that
stub cannot be queried. This is the failure addressed by [ADR 0337](../decisions/0337-skip-vphysics-pure-virtual-collisions-in-scene-capture.md).

## Change

The Model Hotloader's `native/bridge.cpp` checks that method before scene capture or physics
mirroring reads a collision mesh. It finds the unique pure virtual stub in the loaded Windows
VPhysics code and skips only shapes that dispatch to it. If no unique stub is found, it accepts
only the compact-surface class of a box made by that VPhysics instance. Both captures report
`unsupportedCollides` to diagnostics. `engine_abi.hpp` names `BBoxToCollide` for the fallback.
The source and `scene-collision-guard.patch` are package inputs; all four Hotloader binaries and
their generated hash policy were rebuilt and imported through `tools/inputs.py`.

## Checks

- The original module, on an isolated dedicated server containing the mall map and Hotloader,
  loaded and captured 9,135 objects and 840,138 triangles. It did not crash. This establishes
  that the map alone is insufficient to reproduce the field termination.
- The first, broad guard also loaded but excluded 111 otherwise valid collision objects.
  It was replaced.
- The refined build loaded the same map, captured 9,135 objects and 840,138 triangles,
  reported `unsupportedCollides=0`, and completed the forced scene callback. Logs are
  `out/gmall-field-crash/baseline-server6.log`, `candidate-server.log`, and
  `candidate-precise-server.log` in the main checkout's ignored `out` directory.
- The final rebuilt server binary (SHA-256 `9b0501deb9ade76e354a1f68b24a1e8b46bae00da35b3623d6d0d7ff204dff64`)
  repeated the isolated map check: 9,135 objects, 840,138 triangles, zero skipped,
  and a completed forced callback (`out/gmall-field-crash/final-server.log`).
- `python tools/inputs.py verify --part model-hotloader` passed: 17 parts checked, zero problems.
- `tools/check_repo.py`, `git diff --check` with package CRLF recognized, and the native
  manifest's hash check passed. The source patch applied to the base source and matched
  both changed files after checkout line-ending normalization.
- The package builder completed with `--require-nlctl`: 2,429 files, 3,518,387,695 bytes,
  version `0.0.0-dev.20261204093515+a640f79f`, SHA-256
  `1db6f0bfbe214c62c9a387548878f2b882d8abfbcdd3bad9eebdcc3ef6419048`.
  The local `nlctl` validated the package. Its GMA and summary are under
  `out/gmall-pureclass/dist/` in this branch's worktree.
- The full `tools/test.ps1 -Config Release` run on the default Python 3.14 environment
  did **not** pass: 60 of 63 CTests passed. The signing fixture (`nl_signed_recipes_main`)
  passed alone on retry. Both `nl_loader_update_*` cases timed out at their existing
  junction case even when run serially: the loader log says `exit observer refused: ...
  image path`, so its helper never started. The changed Hotloader paths are not in
  those tests. The Python suite ran 2,632 tests with 56 skips and three errors from
  missing Pillow in that interpreter. The affected image-probe module passed all
  110 tests under the installed Python 3.12, which has Pillow. Logs are
  `out/gmall-pureclass/release-elevated.log`, `signed-retry.log`, and
  `loader-update-retry.log`. No main push or Workshop update was made because the
  repository's full gate did not pass.
- Patch verification files are under `out/gmall-pureclass/patch-smoke/`.

The local MSVC `/Zi` build encountered `C1902` (program database manager mismatch). The isolated
native build used embedded `/Z7` debug data as a local build workaround. The production source's
build settings were not changed. The final four binaries and policy carry build identity
`dea62f15f98e-20261204T092829Z` from this branch's base commit and use Release code paths.

## Review (Claude, 2026-12-04)

- **What the dump means.** No collision class with a pure virtual slot 2 can be made, so the shape was not a
  kind VPhysics cannot read: it had been destroyed while its physics object stayed in the environment's list, and
  its memory still held the abstract base's table. Which add-on destroys it is not known. The capture runs only
  while an imported character is in the map (its hair and clothing ask for the scene each tick), so the field run
  had one, and it had the field game's add-ons, which the isolated server lacked.
- **The check made strict.** Memory a destroyed shape left behind can also have been reused, and then its first
  word is anything at all; Codex's check read slot 2 through it. The shape's table is now read through a guarded
  read (a page that is gone is a skip, not a fault), and the table and its slot 2 must lie in VPhysics's own image
  before the pure-call comparison. A shape that fails any test is skipped as before.
- **Naming the add-on.** The scene capture returns the first eight skipped shapes' owners and places
  (`unsupported`), and `secondary_collision.lua` prints one console line per entity per map: "[Model Hotloader
  scene] left out a collision shape VPhysics can no longer read: <class> #<index> <model>" (else the entity
  nearest the place, else the place). The harness scenario `unreadable` checks it
  ([test_hotloader_scene_visibility.py](../../tools/tests/test_hotloader_scene_visibility.py.md)).
- **The natives rebuilt with the project's recipe.** Codex's four binaries came from a Ninja build with `/Z7` and
  were 40-60 % larger than the shipped ones (server 2,745,344 bytes against 1,910,272). They were rebuilt with
  `tools\ci\build_hotloader.ps1` (Visual Studio 17 2022, Release, the pinned vendor folder), as every shipped
  build: client 2,939,392, server 1,913,856, runtime 10,995,712 and worker 4,257,792 bytes, build
  `163891f01e78-20261205T005740Z`, imported with the policy and `mmdhl-native-release.json`. The source record
  `scene-collision-guard.patch` was made again from `main`'s base; applied there with `patch -p1` it gives both
  changed files byte for byte.
- **The full Release gate passed** in this worktree with the rebuilt natives (conventions, CTest 63/63, Python 29 +
  29 + 2,633 tests, "All checks passed"). Codex's two loader-update failures and the Pillow errors do not occur in
  this machine's own environment (Python 3.12 with Pillow).
- **A copy of the public build, the field's** (`GarrysMod_Main`, its `vphysics.dll` byte-identical to the field
  game's), single player on gm_gmall_2 with the map's own add-on (Workshop 3831489187, as a folder add-on: its
  scripted entities exist here, unlike the isolated server: 5 `tj_hat`, 31 `fish_tank`, the photobooths, an NPC, the
  TF2 pickups), the Garry's Mall 2 RTX content package and an imported character spawned as an NPC beside the player,
  so the capture ran every tick for over two minutes. With the published package (`0.0.0-dev.20261204023041`): 9,285
  physics objects read, no crash; the field's shape did not appear here either. With the fixed package
  (`0.0.0-dev.20261205011705+25ca4c00`, content digest `31d08ae0430d3739`): the same 9,285 objects, `unsupportedCollides`
  0 every tick (the pure-call stub was found in the field's `vphysics.dll` and the stricter check passed every real
  shape), capture 1.9-3.5 ms a tick as before, no console line, no Lua error. The photobooth button's
  `PhysicsInit` before `SetModel` is harmless: the photobooth gives it that model before it spawns. Afterwards the
  loader was uninstalled and the copy verifies against its build's depot manifests (2,902 files, no extra file in
  `bin/win64` or `garrysmod/addons`).

## Published

Codex's commit and the review were pushed to `main` as one commit, `0aafaeac` (Codex's own binaries never reached
Git LFS), and published as `0.0.0-dev.20261205013043+11ce5559`, content digest `31d08ae0430d3739…`, the digest of the
package the public-build copy ran.

## The cause in the field game (2026-12-04, evening)

The user's field game still closed on gm_gmall_2 with the published package: two crashes of their own (19:22 and
19:25) and one of a field run (19:33), all access violations at `vphysics.dll+0x80724`, called from `server.dll`'s
physics step, reading a collision vertex (three floats, `movss xmm5,[rdx]`) from an address in freed memory. With
ADR 0337 the Hotloader no longer touched the freed shape, and the game's own physics then did. The memory log of the
user's session showed 10 GB in use and 29 GB free, so not exhaustion.

Field runs (the user's game ended with an orderly `quit` first; its Hotloader library and `cfg/*.vdf` backed up and
found unchanged afterwards; each probe and its data removed again):

- **f1, an event log** (`lua/autorun/server`, every `PhysicsInit*`, `SetModel`, removal and `game.MountGMA`, flushed per
  line): the map's objects were made by 34 s, the player spawned at 77 s, and the game closed before the server's first
  timer tick, in the map's first physics steps. The console's last lines warned that
  `models/Humans\male_shared.ani` does not match its model (the user's loose add-on `ipg_npc_motion` ships a modified
  `male_shared.mdl` and Workshop 3345390323, "Day One [Campaign]", a different `.ani`); a copy run with exactly that
  pair printed the warning and did not crash, so it is a side issue.
- **f2, a scan**: every physics object's mesh read through VPhysics (`PhysObj:GetMeshConvexes`), each written to disk
  first, at the map's start, at the player's spawn and on five ticks. At the start all 4,276 were read; at the spawn
  the game closed ("pure virtual", 19:49) on `prop_ragdoll` `models/lamarr.mdl` body 0, the first ragdoll reached.
- **f3, a watch in both realms** (`game.MountGMA`, `PhysCollide:Destroy`, `CreatePhysCollidesFromModel`,
  `util.GetModelInfo`, client props and ragdolls, console commands that reload): only wOS DynaBase (Workshop
  2916561591) acted, `game.MountGMA` of its own package and `RunConsoleCommand("r_flushlod")`
  (`lua/wos/dynabase/core/sh_model_operations.lua:96-97`) at the server's start and again in the client while it
  loaded, after the server's ragdolls existed; the game closed at the same ragdoll. The field's `models/lamarr.mdl`
  and its `.phy` come from Workshop 3022183926, the "Half Life 2 Animation Fix".

In a copy of the public build: a client flush alone with the stock Lamarr did not crash (run A); DynaBase's whole
sequence, mount and flush in both realms, with the Animation Fix's models crashed on the same ragdoll at the spawn
(run C, 20:04); the same with the package of ADR 0338 kept running for two minutes, all 4,289 objects read at the
spawn and on five ticks, the guard's console line naming the stand-in's file (run D). The decision and its limits:
[ADR 0338](../decisions/0338-no-model-reload-from-lua-while-a-hosted-map-runs.md). Its tests are in
`tools/tests/test_render_guard.py` (the client rule's harness scenario and the server file under LuaJIT); each fails
with its rule taken out.

## Published and checked in the field game

`1d540c32`, published as `0.0.0-dev.20261205034100+6de271ac`. In the field game, deployed after one start that
fetched it, gm_gmall_2 loaded three times (runs f5-f7, single player, 1920x1080, the user's add-ons and settings)
with no crash; the guard refused DynaBase's client flush at two call sites,
`lua/wos/dynabase/core/sh_model_operations.lua:97` and `lua/wos/dynabase/core/cl_core.lua:21`.

**The map's frame rate there: 18 fps** (median frame 54.5 ms, p95 57 ms, 30 s and 8 s windows agree). Measured in one
launch each (8 s per state): the remaster's 1,772 active Remix lights limited to 13 or switched off, GUI Scaler's
`PostRenderVGUI` hook (reported at 6.6 ms a frame) removed, physics paused (`phys_timescale 0`) and NPC AI off
(`ai_disabled 1`) changed nothing (within 0.5 ms); the fish tanks not drawn saved 0.6 ms, the remaster's PVS
visibility instead of PAS 3.5 ms, no prop drawn 5.7 ms. The lag report counts 15.0 ms per server tick at 66 ticks a
second, of which Lua hooks are 1.2 ms (Enhanced Entity Expression Response's `RPE_Transition_Think` the largest, 0.6
ms); entity Think functions, timers and the engine's own work are not counted. The Hotloader's main-thread sampler
returned no report. Not established: whether the cost is the map's own or the field's add-on set (a copy of the
public build with the map alone was not timed).

## Remaining field check

Load gm_gmall_2 in the field game with the package of ADR 0338 (the first start after the publish downloads it, the
second deploys it) and stay past the former quit point, the player's first physics steps. The game should not quit,
and the console should name DynaBase's file once ("[nativeloader] RTX guard: r_flushlod: ..."). If it still quits,
the probes in the worktree's `out/gmall` (`zz_nl_physscan.lua`, `zz_nl_physwatch.lua`) name the object and the call.
