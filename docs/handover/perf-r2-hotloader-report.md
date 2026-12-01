# H1. The Model Hotloader's carrier bone capture

`perf-r2-hotloader` from `8319f306`, 2026-11-30. The native source is commit
`5c2651b4`. The package is ready for the user's game comparison.
[ADR 0286](../decisions/0286-a-carriers-current-bone-palette-in-one-native-call.md)

**Since then** (Claude, 2026-11-30): merged with round 2 and compared in one PoC launch. With four characters at
1920x1080 the median frame is unchanged (-0.01 ms) and the slowest 1 % of frames are 0.8 ms shorter; the pose probe
found all four on the native path and 0 of 58 bones different. The convar `mmdhl_native_bone_capture` is not saved.
[Round report](perf-round-2-report.md)

## Where the time goes

The supplied four-character measurement on gm_construct was 1.75 ms per frame
in `PreRender / MMDHL.Shadows`, about 0.44 ms per character. The wait inside
`native.PrepareFrame` accounts for 0.16 ms per character. The other 0.28 ms
includes bone setup and capture, morphs, parts, physics LOD, water, submission
and the hook's other work. The supplied low-tier baseline at 1920×1080 was
10.3 ms per frame and 10.0 ms of CPU time on Source's busiest thread.

The archived character-scene probe requests the first four sorted assets as
citizen NPCs. Their rig and asset manifests give the following counts in spawn
order. The 18 Source bodies used for motion sampling are present on every rig.

| Fixture | Source asset bones | Carrier bones | Engine flex controllers sampled | Material slots |
|---|---:|---:|---:|---:|
| Character A | 307 | 58 | 91 | 23 |
| Character B | 731 | 58 | 37 | 30 |
| Character C | 485 | 58 | 87 | 40 |
| Character D | 317 | 58 | 94 | 26 |

With all four due, the old path makes 232 `GetBoneMatrix` calls and produces
232 matrix objects, with 14,848 bytes in their float fields alone. The worker's
`--inspect` and `--fit` on seven portable native fixtures gave 56 carrier bones
and 18 body slots each. Their PMX/PMD source bone counts ranged from 25 to 37,
including 33 on the chain and boneless fixtures.

An offline LuaJIT C-module benchmark used synthetic cached 3×4 matrices and the
production rotation conversion, with nine alternating measurements of 30,000
updates. At 58 bones the median was 2.07 µs to fill the synthetic rows and read
them through 58 C calls returning 64-byte userdata. Filling the synthetic rows
alone took 0.07 µs. Including table submission and normalization took 3.97 µs
on the old route. A single C call filling reusable matrices and converting the
same transforms took 2.00 µs including the synthetic fill. At 56 bones the
corresponding full routes took 4.07 and 2.00 µs. The benchmark uses LuaJIT's
plain C API and omits animation, entity dispatch, GLua's interface wrappers,
engine cache lookup and the deform step. Real `SetupBones` time and the frame
saving require the game. Scratch measurements are in `out/h1/bench`.

On an unchanged frame `SyncActorMorphs` still reads the live flex scale and each
weight, compares against the previous buffer, and sends no JSON or native morph
update. An overflow morph reads its local or NW2 value. The manual-bone revision
is one NW2 read and only a changed revision scans the manual entries. All 309
morphs in the four-character fixture use native flex controllers. Keeping the
poll catches animation, replication and edits made outside the Hotloader.

`SyncMaterialState` already returns early between its staggered polls unless a
local revision changes. Previously even a poll with identical flags allocated
two arrays and encoded them as JSON before discovering it had nothing to send.
H1 retains the polling and hidden-parts callback. It reuses the arrays and skips
encoding when their values and the last successful send match. A failed send,
local edit, network change, changed part count or switch back from the other
path is checked against the state actually sent.

## What runs in a frame

- `mmdhl_native_bone_capture 1` is the client default, not saved (Claude made it a comparison switch at the
  merge, like round 1's switches). The original
  `InvalidateBoneCache` and GLua `SetupBones` still run once per due actor.
  The client then asks the actual renderable to copy its cache into a bounded
  3×4 buffer. A zero bone mask requests no further bones.
- The client fills the complete one-based Lua palette, retaining scale, and stages
  the normalized rotations and world positions on that instance. After the same
  physics LOD and buoyancy updates, the existing ordered batch consumes that
  frame's staged transforms. Both paths use the same numeric conversion.
- The original Lua path handles client-only entities, player-model copies, the
  legacy ragdoll adapter, custom bone methods, count mismatches, a refused
  capture and older modules. Copies still repair collapsed scales and pull a
  distant bone to its parent. A missing bone prevents submission for that actor.
- `mmdhl_native_bone_capture 0` uses the original per-bone reads, matrix batch
  and visibility serializer immediately. Update-rate LOD, pose smoothing and
  the synchronous wait for deformation retain their existing timing.

## Build and verification

The four Win64 files were built by `tools/ci/build_hotloader.ps1 -Vendor` with
the locked local dependencies, Release, at most six compile jobs. Build identity
`5c2651b460c7-20261130T220832Z`, Hotloader 2.3.1. `tools/inputs.py import`
stored all four files, both native hash records, and the changed package sources.
`carrier-bones.patch` replays against the source after `boneless-bodies.patch`
to the exact bytes of all six changed native and test files.

| Native | Bytes | SHA-256 |
|---|---:|---|
| `gmcl_mmdhl_win64.dll` | 2,938,880 | `38e3947004e6da3a8d159e9f38d974669dfa3595382a5e79208c022b016dbabc` |
| `gmsv_mmdhl_win64.dll` | 1,910,272 | `5b12c922f200fc485a43967f7459459a9aaf93904c74cab37687339b6ccbf9b9` |
| `mmdhl_runtime_win64.dll` | 10,994,688 | `afc183e0010de5d008dcd98e8bae49dbf8c533111689a6f02c7634b9039973a2` |
| `mmdhl_worker.exe` | 4,258,304 | `4c7cdfb8004df9f5c2625b561541b00b2253a68e925c2295e08f22bba4117d5d` |

Each image's CodeView GUID and age match its PDB. Append these sampler
arguments when running from the H1 worktree.

```text
--symbols-for gmcl_mmdhl_win64.dll=out/h1/w/src/build/bin/Release/gmcl_mmdhl_win64.pdb
--symbols-for gmsv_mmdhl_win64.dll=out/h1/w/src/build/bin/Release/gmsv_mmdhl_win64.pdb
--symbols-for mmdhl_runtime_win64.dll=out/h1/w/src/build/bin/Release/mmdhl_runtime_win64.pdb
--symbols-for mmdhl_worker.exe=out/h1/w/src/build/bin/Release/mmdhl_worker.pdb
```

- Hotloader Release CTest passed 38 of 39 directly from the indexed source.
  As in ADR 0266, the checkout omits the `character_import_worker` Python
  driver. In build scratch, the local pinned upstream driver's registry
  expectations were updated for ADR 0234 and it passed all 19 worker checks.
  The full run with that driver passed 39 of 39. The long-path sharing fixture
  needed a short physical temp directory under the main checkout's ignored
  `out`. Both original and supplemented results are in `out/h1/ctest-*.log`.
- All 63 Hotloader Python tests passed, including all 16 idle-frame harness
  tests. The new cases switch A/B/A/B, exercise the real LOD and water code,
  detect a deliberately wrong bone in the game probe, and check fallback, copy
  correction, material retry and live flex changes.
- The repository Release C++ gate passed all 35 CTests, and
  `python -I tools/check_repo.py` passed. Deep verification of the package
  inputs reported zero problems. The four decompressed images and both
  generated records match the staged build byte for byte.

## The game comparison

1. In one warmed launch use the four-character gm_construct scene at 1920×1080
   on the low tier. Keep the same actors, animation, view and LOD settings.
   Alternate 0, 1, 0, 1. Record `MMDHL.Shadows`, `mmdhl.poseCaptureMs`,
   `native.PrepareFrame` wall time, skipped poses, busiest-thread CPU time
   and median/p95 frame time. The candidate saving belongs in capture. Exclude
   the switch and probe frames from timing.
2. Run the [one-frame client probe](../../tools/qa/hotloader_pose_probe.lua.md)
   separately in each position and during fast motion. Expect four native rows
   with the switch on, four Lua rows with it off, zero differing bones, and
   `current` true after submission. It also times the actual GLua `SetupBones`
   and a reference read of every bone from that cache.
3. Check a sudden turn, animation seek, a moving ragdoll and a corpse transfer.
   A hand or head trailing only with capture on, a misplaced limb, or a stale
   native frame is a regression. Check an add-on's first-person or vehicle copy
   with its head collapsed or far away. The chest and collar should follow its
   own pose. Carry a ragdoll rapidly across the physics LOD thresholds and
   in and out of water with buoyancy enabled. Compare the LOD reason, motion
   speeds, pause/resume and waterline. Edit an expression and a bodygroup in
   motion and compare their first visible frame.

All measurements added on this branch were offline. Live engine timings, visual
parity and game-only integration tests await the user's session.
