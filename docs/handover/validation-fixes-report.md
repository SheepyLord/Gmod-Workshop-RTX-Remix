# The code validation of 2026-12-01: every finding fixed

The user's request of 2026-12-01: "Please perform a round of independent code validation to find potential
crash-causing and bug-causing code", then, for the list it produced, "All of them". Done by Claude on the branch
`validation-fixes` (worktree `out/worktrees/p3`), from `main` at `fa76efee`. Package only: no loader (`winmm.dll`)
change. [ADR 0297](../decisions/0297-the-code-validation-of-2026-12-01-fixed.md). Committed on `main` as `ad27c738`
(rebased onto two skill commits of another session) and published as `0.0.0-dev.20261201223146+cb08a649`.

## The validation

Eight reviewers, each an independent agent given only the code of one area changed since the repository review of
2026-11-16 (`e8455e32`, 180 commits): the engine guard; the RTX fixes' native patches; the Model Hotloader's Lua; its
natives; the runtime patches; the Enhanced sky; the load accelerator; the companion's Lua. Each finding was then checked
against the code by Claude before it was listed, E1 also against the game's machine code. What had no finding: the
matrix stack guard and the target check, runtime patches 0105, 0121 and 0123-0133 (rounds 2 and 3 included), the whole
Enhanced sky (0107-0113, 0115-0120, 0122), the fixes' cleanup-drain and hook-entry patches, the glass module's BSP reader,
the RTX client module, and the rest of the companion's and the Hotloader's Lua.

| # | Where | What | Kind |
|---|---|---|---|
| E1 | engine guard, run check | inside a render block the engine's flush appends the block's EndRender (the material system mutex's release) after the check saw the list; the check put the links back, cut that call off, and the game froze | hang |
| F1 | RTX fixes, bind cache | every precached material bound was pinned, menu and web panels' generated ones too: their owners' deletes did nothing; a texture whose regenerator was freed could be reloaded through freed memory (plausible, GMod's VGUI is closed code) | crash (plausible), memory |
| H1 | Model Hotloader, realistic ragdolls | a rig whose finger bones sit on one point gave no palm: `error('unknown direction PALM')` every frame (experimental, off by default) | error each frame |
| R1 | runtime | the hash, bounds and skinning jobs hold their buffers before they are scheduled; a full worker queue never runs them, so a later lock of the buffer waited forever | hang (unlikely) |
| R2 | runtime | the geometry pool's 16,384 task slots (two workers) against up to 18,438 futures a full draw queue holds: a slot reused before its result was read | wrong results (unlikely) |
| H3 | Model Hotloader, natives | up to four asset checks rewrote `cleanup.json` without a lock (a lost update put a kept model's files back for deletion); every failed check counted as "invalid", which deletes the manifest | data loss |
| H2 | Model Hotloader | after a pack update the client hid and unregistered the older version, also on a server that still offered only that one | cannot pick the character |
| A1 | load accelerator | a junctioned add-on folder renamed, moved or re-pointed while the game runs: the watch followed the old folder, new files "not found" until a restart | wrong answers |
| F2 | RTX fixes, ToPBR driver | a rescan refused by its once-a-second limit or a full queue was never asked again | stale maps |
| H4 | Model Hotloader, natives | the module's close waited for a running check's whole hash | a few seconds |
| E2 | engine guard | module headers read without SEH | crash (none known) |
| C1 | lag report | every sky hook named the render guard as its source | wrong name |
| C2 | lag report | the gamemode's sky methods kept two more wrapper layers after each report | layers |
| C3 | load accelerator | a bundled sky callback added during a load lost its exemption | latent |
| F3 | RTX fixes | a debug line ended in a literal `\n` | cosmetic |
| R0 | runtime, a test | two `Sleep(10)` expected to take 20 ms | flaky gate |

## The fixes

| # | Change | Evidence |
|---|---|---|
| E1 | `engine_guard/run_check.cpp` `Run::step`: a link from the list's last call to a new element further on in its arena, not one the check saw, is an append made before the run; only the object word is put back if it changed. The call runs as a judged stranger | `test_run_check.cpp`: five cases (an append before the run, an append whose call appends again, the last call's object written over as well, a middle call's link, a link back into the list) and the executed flush with a stand-in Lock that appends, as the engine's flush does in a render block. With the old `run_check.cpp` the new checks fail (two test cases, 12 checks); with the new one 87 of 87 pass |
| E2 | `engine_guard/queue_check.cpp`: `section_characteristics` reads the headers under SEH | the engine guard's suite |
| F1, F3 | the fixes' twentieth native patch [`bind-pins`](../../packages/fixes/licenses/oversized-skinning/bind-pins/README.md): `TextFacts` and `PinnedMaterial` in `bind_decision_cache.h`; `ReadMaterial` reads a VGUI or non-scene material from the thread's table; its `$basetexture2` checked without a texture pin; the debug line's newline | `bind_pins_test.cpp` (MSVC, `/W4 /WX`, plain and with the module's optimisation switches); `test_bind_pins.py` checks both sides of the patch and the tracker's use of the rule; the twenty patches give the recorded tree `69a0c30e`; `test_ci_tools.py` replays them from the fork clone |
| F2 | `cl_rtx_topbr_conversion.lua`: `RetryRescans`, `SubmitAgain` | `topbr_harness.lua`: refused, refused again, taken; 30 retries then given up; a newer import replaces the retry; two characters one a second; a failing call drops it. `test_game_rescan.py` reads the code |
| H1 | `anatomy_model.lua`: `A.DirectionVector` returns nil for an unknown direction; `A.Setup` returns nil with the reason | `hotloader_anatomy_harness.lua` `no_palm` (finger bones on one point; no finger bones; an intact rig still plans) |
| H2 | `workshop_updates.lua` `W.ServerKeepsOld`, used by `W.Replacement`, `W.IsHidden` and `W.ApplyReplacements` | `hotloader_workshop_install_harness.lua` `supersede_server_old` |
| H3 | `assets.cpp` `CleanupQueueLock` (a named mutex; flock elsewhere) around `retainCacheFiles` and `deleteAssets`; `transientCheckFailure` and `PollAssetCheck`'s `busy`; the load budget's refusal coded `memory` | `native_tests.cpp`: four threads retaining their own paths, 25 rounds, no lost update; `import_error_tests.cpp`: eight classifications and the `memory` code |
| H4 | `assets.cpp` `hash(..., stop)` in 16 MB steps; `loadAsset` passes its flag | `import_error_tests.cpp`: a set flag ends the hash, a clear one gives the same hash |
| R1, R2, R0 | runtime patch 0134: holds released on an empty future (hash, bounds, skinning); `WorkerThreadPool(..., minTasks)` and `kGeometryFuturesInFlight`; `writeCrashReport(..., attempts)` | the fork's `util_threadpool` test gains "held futures": 40 futures held past a queue of four read their own results; it fails without the minimum ("A held future read another task's result") and passes with it. `test_memory_stats_data` counts three attempts |
| A1 | `fs_accel/loose_cache.cpp`: each link's watch keeps the link and its target's identity (`FILE_ID_INFO`); the watcher thread wakes every 500 ms while a link is cached and drops one that leads elsewhere, nowhere, or whose missing target appeared | `test_loose.cpp`: the target renamed away and a new folder made under its name; the junction re-pointed in place (`FSCTL_SET_REPARSE_POINT`). Both fail with the check switched off and pass with it |
| C1, C2 | `_nativeloader_guard.lua`: `NativeLoaderRenderGuard.originals`; `nativeloader_lag_report.lua`: `named`, and the sky method put back through the guard's second layer | `lag_report_harness.lua` `guard_sky` (fails with the old report) |
| C3 | `load_callbacks.lua`: the three sky events are not timed | `load_callbacks_harness.lua` |

## Builds

- The fixes' client module, `tools/ci/build_modules.ps1 -Only fixes` at the recorded paths: 1,845,760 bytes, SHA-256
  `04c1e4204e84a92e4409ab42b257addcc59e3b7593350c105cc86941e058af93`; its PDB 24,268,800 bytes, kept in
  `out/worktrees/iss18/out/fixes-build/symbols-bind-pins`.
- The Model Hotloader's natives, `tools/ci/build_hotloader.ps1` with the add-on's pinned dependencies (`-Vendor`):
  release 2.3.1, build `163891f01e78-20261201T215204Z`; `gmcl_mmdhl_win64.dll` 2,939,392 bytes, `gmsv_mmdhl_win64.dll`
  1,910,272, `mmdhl_runtime_win64.dll` 10,995,712, `mmdhl_worker.exe` 4,257,792, with `native_policy.lua` and
  `mmdhl-native-release.json`; `source/validation-fixes.patch` (after `carrier-bones.patch`) turns the six sources
  into the part's, checked with `patch -p1`. The CTests `native_runtime` and `import_errors` pass (12 new checks).
- The runtime: patch 0134 (`484c4c24e` on the fork's `claude/perf-draw-path`), `runtime/build_runtime.ps1`:
  `d3d9.dll` 592,880,128 bytes, SHA-256 `afd07ca7d743b635b1aa930fd5e31ca2275405c118928752bebb26985abf3a00`.
- This repository's modules, `tools/ci/repo_builds.py refresh`: both engine guard modules and both load accelerator
  modules; every module current.

## Checks

- `tools\test.ps1 -Config Release` (with `NL_FIXES_CLONE` for the fixes' tree replay): the repository conventions, the
  C++ suites 35 of 35, the Python tests 2,391 in `tools` (2 skipped), 29 in `gmapack` and 26 in `steam` (one skipped
  each); "All checks passed".
- Outside the gate: the Hotloader's CTests `native_runtime` and `import_errors`; the fork's `util_threadpool` and
  `test_memory_stats_data`; the fixes' compiled regressions, plain and with the module's optimisation switches;
  `companion/tests/test_lag_report.py` (seven scenarios).
- Run against the old code, the new tests fail: E1 (12 checks), A1 (both tests), R2 (the held futures), C2
  (`guard_sky`). The others test functions the old code did not have.
- **The PoC, gm_construct with the package built from this branch** (`0.0.0-dev.20261201222808+813bf0cb`, 3,494,618,925
  bytes, checked with `nlctl`), a probe that asks the engine guard's flush from `PostDrawOpaqueRenderables` three times,
  makes and removes six frames holding an `AvatarImage` and a `DHTML` panel, and runs a three-second lag report:
  - each flush: "list 0 held 3063 calls; watched; ran 3064 queued render call(s) through the queued context's flush; 1
    call(s) queued again by the flush" (`render-queue-check.log`): the check saw 3,063 calls and 3,064 ran, the extra
    one the render block's end the engine's flush appended, which the old check cut off. The game drew 2,191 frames
    after the flushes and quit normally;
  - the six panels made and removed, no error;
  - the lag report timed 518 hooks, 161 gamemode functions and 105 net receivers; the gamemode's three sky methods
    were the same functions afterwards. No sky hook was among its slowest lines, so C1 rests on the harness.
  - The session's console part, the guard's log and the report are kept in `out/worktrees/p3/out/fx20/smoke`.

## Not done

- No field session. The other hangs need states a short session does not reach on purpose: a full worker queue (R1,
  R2), a check failing on a locked disk (H3), a link re-pointed during play (A1).
- F1's crash path (a freed texture regenerator) was never observed; what changed is that menu and web materials are
  no longer kept, shown by the unit test, not measured in a game.
