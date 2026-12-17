# Props under RTX: where the CPU went and what this branch cuts

Claude, 2026-12-16. The coordinating session's brief after the user's Frutiger Aero remaster found the map's frame held
by its props under stock RTX: "Find out why drawing props costs so much CPU in RTX starts, and cut it in the RTX
package". Branch `claude/gifted-poincare-600c7b`, from `main` `d22d03ad`, rebased onto `6e74f2f3` for the merge.
Package only: runtime patch 0139 and the RTX fixes' twenty-fifth native patch,
[ADR 0401](../decisions/0401-props-cost-less-cpu-under-rtx.md).

**Measured** means read in a game session or a build of this work. **Inferred** means worked out from measured numbers
and the code, and not shown by an A/B.

## State

Merged into `main` by fast-forward and published on 2026-12-16, at the user's word ("Merge and publish"). The gate
passed and ADR 0399's checks before an upload are done (Windows Defender clean, the dev branch's copy runs it): see
[Tests](#tests) and [Before an upload](#before-an-upload-adr-0399). Not tried in the user's own game, nor on the
public branch's copy.

## Where the CPU went (measured)

All runs in the PoC at 3840x2160 on the hidden desktop, the user's map mounted as a folder add-on (its remaster's
package left out: stock RTX shows the cost), one launch for each comparison and every comparison inside a launch: other
sessions' jobs (two AI texture generations, an audio analysis, a compile) used 8-20 of the machine's 32 logical
processors meanwhile, so frame times between launches are not compared. Frames are counted against `SysTime()` in
`PostRender` (the engine's own frame time clamps at 100 ms), and `tools/qa/cpu_sampler.py` sampled the game's busiest
threads in chosen windows.

**Launch 1, the published package (`0.0.0-dev.20261216205050+82a23ae0`), a console start** (cheats on: the package's
session settings hold `mat_softwareskin 1`). At the atrium view, 270-320 ms a frame. With `r_drawstaticprops 0` 96-116
ms, with `r_drawentities 0` (no models at all) 14.6 ms, with the package's two frustum-culling patches off 31-34 ms.
Source's render thread (the material system's queue thread) was saturated, 292 ms a frame:

| Module on the render thread | ms a frame, static props on | static props off |
|---|---:|---:|
| `studiorender.dll` | 181.5 | 53.4 |
| the runtime (`d3d9.dll`) | 39.6 | 8.4 |
| `shaderapidx9.dll` | 36.8 | 7.4 |
| `materialsystem.dll` | 13.7 | 3.6 |
| the fixes' module | 11.6 | 4.9 |

Beside it the runtime's two `geometry-processing` threads were saturated as well (209 ms of `d3d9.dll` work a frame
each, half of it `XXH3_64bits_withSeed`, then `deduplicateSortIndices` and `hashVertexRegionIndexed`).

In the same launch the console's `sv_cheats 0` then `1` put every cheat variable back to its default, as GMod's New Game
does before a map (`mat_softwareskin 0`, `r_novis 0`): the views ran at 104-118 ms. There the render thread **waited**
57 % of its time in `D3D9Rtx::submitActiveDrawCallState` (the draw queue full), the CS thread 65 % in
`DrawCallState::finalizeGeometryHashes`, and both geometry workers hashed 98 % of theirs. So:

1. **The runtime hashes every draw's geometry again each frame.** For each ray-traced draw (about 8,000 a frame in the menu start's
   settings, 13,000-15,700 in the console start) it bins the indices, hashes them, hashes positions and texcoords vertex by vertex and computes a bounding box, and keeps
   nothing. A static prop's buffers do not change, so neither do its hashes. In a menu start this alone sets the frame.
2. **In a console start Source skins every prop on the CPU** each frame (`mat_softwareskin 1`), into dynamic buffers in
   world space that the runtime then hashes as new geometry. A model of one bone (every static prop) has nothing to
   skin, and a menu start draws it on the hardware path.

**Launch 2, eight geometry workers** (`rtx.numGeometryProcessingThreads = 8` from an option file): the menu start's
settings 45-76 ms, the console start 183-230 ms, and `mat_softwareskin 0` from the console in the console start 92-105
ms, the game on 9-11 cores instead of 4. So the hashing is the menu start's limit and the skinning the console start's;
with both out of the way the render thread was the limit at about 64-72 ms (the runtime's front end 25 ms,
studiorender 21, the material system, shader API and fixes about 6 each).

## What this branch changes

| Change | Where | Switch |
|---|---|---|
| A draw from static vertex and index buffers whose bytes are unchanged since an earlier draw of the same ranges takes that draw's geometry hashes and bounding box: each D3D9 buffer has an identity and a count of writes (each lock that may write, each unlock, `ProcessVertices`); the key is those for the position, texcoord and index sources with the ranges, formats, counts, topology, the synchronous hashes and the hash rule; a hit schedules a job that only copies the stored result; entries unused for 600 frames go | runtime patch 0139, [`runtime/README.md`](../../runtime/README.md) | `rtx.reuseGeometryHashes`, on |
| While the `R_StudioRenderFinal` hook draws a model of exactly one bone, studiorender's software-skin bit is cleared and put back afterwards: the engine draws it on its hardware path, as a menu start does. Models of several bones keep the software path; menu starts are unchanged | the fixes' twenty-fifth native patch, [rigid-hardware](../../packages/fixes/licenses/oversized-skinning/rigid-hardware/README.md) | `r_hwskin_rigid`, on, not archived |

Both modules (x86-64 and the other branches' engine) were rebuilt from the recorded tree `e3480b60` with
`tools/ci/build_modules.ps1` and imported; the runtime was rebuilt with `runtime/build_runtime.ps1` through 0139 and
imported (`d3d9.dll` 593,175,552 bytes, SHA-256 `044aa142745cc6f566f9c4d408ddb7313ad25ea53a59e306546496c458657b6a`).

## Results (measured)

**Launch 3, this branch's package (`0.0.0-dev.20261216props1`), gm_frutiger_aero, a console start.** (For its first minutes the user's field game sat idle in its main menu beside it: their own check of another session's work.) The two switches
set from Lua in one session (the runtime option through the debug module, `RTXDebug.Remix.SetConfig`), the same eight
cameras as the remaster's measurements. A is both off (the published package's behaviour), D both on (the default):

| Camera | A: both off | D: both on | |
|---|---:|---:|---:|
| aeroatrium01 | 339 ms (264 sampled) | 88.6, 86.8 ms (106.7 the first window) | 3.0-3.9x |
| aerosky05 | 203 ms | 82.5, 70.7 ms | 2.5-2.9x |
| aerogarden03 | 178 ms | 68.5, 70.1 ms | 2.5-2.6x |
| aeropool02 | 253 ms | 100.1 ms | 2.5x |
| aeroterminal02 | 212 ms | 90.9 ms | 2.3x |
| aeroterminal12 | 163 ms | 62.5 ms | 2.6x |
| aerotransit02 | 192 ms | 72.9 ms | 2.6x |
| aerogarden11 | 181 ms | 68.3 ms | 2.7x |
| **median of the eight** | **198 ms (5.1 fps)** | **72 ms (13.9 fps)** | **2.8x** |

Each change alone, the atrium view: the hash reuse alone 208 ms, the rigid draw alone 189 ms. In the menu start's
settings (the cheat variables reset in the same launch; the rigid switch has nothing to do there), the runtime's reuse
off and on:

| Camera | reuse off | reuse on |
|---|---:|---:|
| aeroatrium01 | 117 ms | 41.8 ms |
| aerosky05 | 109 ms | 36.1 ms |
| aerogarden03 | 109 ms | 35.7, 35.4 ms |

The runtime's own counters (`rtx.logDrawPreparation`, 10 s windows with both on): 93 % of the ray-traced draws took
stored hashes, none missed once warm, 7 % were not eligible (dynamic buffers: skinned characters, particles), from
2,611-2,615 entries for the whole map. Sampled with both on, the geometry workers spent two thirds of their time idle
and 15 ms a frame hashing; the render thread held the frame at about 97 ms at the atrium view (the runtime's front end
32 ms, studiorender 31, the material system 9, the shader API 8, the fixes' module 8), the CS thread 45 ms of scene
work.

**gm_construct (launch 5), an ordinary map.** The same switching at three views. The map is held by the graphics card
at 4K (95-96 % busy, 490-510 W in every window) and draws about 680 ray-traced draws a frame in either state, so the CPU
savings cannot show; the frame stays within about a millisecond:

| View | A: both off | D: both on |
|---|---:|---:|
| the square, the perf rounds' view (823, -657, yaw 180) | 16.2, 14.4 ms | 14.1, 14.9 ms |
| the same place, the other way (yaw 0) | 15.7, 15.8 ms | 17.5, 16.6 ms |
| over the map | 16.8, 17.0 ms | 16.1, 16.3 ms |
| the menu start's settings, the square (reuse off / on) | 15.9 ms | 15.7, 16.0 ms |
| the menu start's settings, over the map | 15.6 ms | 16.1, 16.4 ms |

Faster at two views and slower at one by 1.3 ms, each in both repeats; with the graphics card the limit and the draw
counts equal, this is the scene's variation between windows, not a cost of the change (inferred: not shown by a
further test).

## The same picture (measured)

- **The hashes.** The runtime's geometry-hash debug view (277, colour by each draw's geometry hash) at the atrium view,
  reuse on, off and on again: every object coloured with reuse on has the same colour with it off and again on (no
  colour covering 2,000 pixels or more is missing in either direction). Replacements and acceleration structures keyed
  by those hashes therefore see the same values. [Sheet](#evidence)
- **The rigid draw.** Launch 4, the sky's clock frozen, `r_hwskin_rigid` 0, 1 and 0 again at four views twelve seconds
  apart: the mean difference between the switch's states (4.7, 5.1, 2.2, 5.2 on 0-255) is no larger than between the
  two shots of the same state (4.7, 5.9, 2.6, 5.7). The map's fish and mantas move and cast large shadows, and its glass
  (the towers, the walkway arches) turns darker or clearer within a session in either state, as the big-meshes report
  found; that is not this change's.

## Not tested

- The user's own game, and the public branch's copy (the dev branch's copy ran it, the same engine line).
- A multiplayer start; GPU-skinned characters and Model Hotloader characters in a console start with the rigid draw (they
  have several bones and keep the software path; one-bone Hotloader props were not checked).
- Smaller CPUs: the gains are frame times on a 16-core machine under other jobs' load.
- Maps that write static buffers often (a buffer locked each frame is never reused, by design).

## Tests

- [test_runtime_geometry_reuse.py](../../tools/tests/test_runtime_geometry_reuse.py.md): patch 0139's option and its row
  in `RtxOptions.md`, the buffers' identity and write counts, the key and who may use it, the lookup before the
  buffers' holds and the stored results, the ageing.
- [test_rigid_hardware.py](../../tools/tests/test_rigid_hardware.py.md): the twenty-fifth patch's place and tree, its
  complete files against both sides of the patch, the hook's use of the policy and its restore, the switch, and the
  SDK-free regression `rigid_hardware_test.cpp` (MSVC, `PASS rigid hardware`).
- `test_ci_tools.py`: the twenty-five patches replayed give the recorded tree, and rigid-groups' tree before the
  twenty-fifth (with `NL_FIXES_CLONE` set to the fork's clone).
- The gate: `tools\test.ps1 -Config Release` in `<repo>\out\worktrees\props` at `5feeb8ee`: the repository's
  conventions, 64 of 64 native tests, 2,926 Python tests (14 skipped), "All checks passed". At the merge the branch
  was rebased onto `main` `6e74f2f3` (two commits of documentation and a skill's notes, no package input) and the
  gate run again on the merged commit before the push.

## Before an upload ([ADR 0399](../decisions/0399-releases-checked-on-the-dev-branch-and-scanned-whole.md))

- Windows Defender: the package built from the branch's inputs (`tools\build_package.py --require-nlctl`,
  `0.0.0-dev.20261216234233+6828d275`, 2,419 files, 3,509,458,140 bytes, SHA-256 `16a524b0...`, content digest
  `d94fb668...`) and the 2,421 files `tools\av_check.py --copy --wait 300` unpacked from it: clean, 2026-12-16.
- The dev branch: the same package on the dev branch's copy (build 27072695 of 2026-12-02, the other engine line:
  `gmcl_RTXFixesBinaryMain_win64.dll` loaded and `r_hwskin_rigid` created), gm_frutiger_aero at 1920x1080, a console
  start, both changes off and on in one session: the atrium view 244 ms against 95.8 and 96.3 ms, sky05 218 ms against
  84 and 103 ms; with the rigid draw on, the runtime's reuse off 191 ms and on 86 ms. No Lua error; the copy verified
  vanilla after the uninstall (2,870 files). The dev branch's current build (27327625 of 2026-12-11) needs a Steam
  install switched to that branch, which is the user's to do (as in ADR 0400's report).

## Evidence

In this worktree's `out/props` (ignored by git): the drivers and probes (`props_session.py`, `props_probe.lua`,
`plan1..5.json`, `props_view.py`), each launch's folder under `evidence/` (`p1-stock`, `p2-workers8`, `p3-after`,
`p4-pictures`, `p5-construct`: console and runtime logs, screenshots, `-monitor/records.json`, `nvidia-smi.csv`, the
CPU profiles `cpu-*.json`), and the sheets `p3-hashview-on-off-on.jpg`, `p4-rigid-off-on.jpg`,
`p4-atrium-rigid-0-1-0.jpg`. The PoC's `native-loader/config.json` and `cfg/client.vdf`/`server.vdf` were put back byte
for byte after each launch (checked by SHA-256).
