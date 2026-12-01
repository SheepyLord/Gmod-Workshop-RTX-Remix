# The fixes' client module built with optimisation, and the detour it exposed

Claude, 2026-12-01. The user's "Yes, build it" of 2026-11-30 to "Build the RTX fixes' module with optimisation as the
next step?", the open item of [performance round 2](perf-round-2-report.md). Built on `perf-fixes-opt` and merged to
`main` on 2026-12-01 at the user's word ("Merge and publish").

**Measured** means read in a game session or a build of this work. **Inferred** means worked out from measured numbers
and the code, and not shown by an A/B.

## State

Merged as `6776b6ef` (one commit on `31a3ea2b`; the history is on `perf-fixes-opt`) after `tools\test.ps1 -Config
Release` passed (35 of 35 native tests, 2,350 Python tests), and uploaded to item 3829070317 as
`0.0.0-dev.20261201060934+53e0a2ff` (content digest `bf7d211490c3dbc7`), its change note the CHANGELOG entry. Of that
package's 2,308 files, all but the patch's README and the manifest that lists it have the SHA-256 they had in the
package the last two rounds of launches tested. Not yet tried in the user's own game.

## What was built

| Change | Where | Who |
|---|---|---|
| The client module `gmcl_RTXFixesBinary_win64.dll` is compiled in garrysmod_common's `Release` configuration with a property sheet that adds a full PDB (`/Ox /Ob2 /Oi /GL /Gy /GF /Zi`, link-time code generation), not in `ReleaseWithSymbols` (`/Od`) | `tools/ci/build_modules.ps1`, `tools/ci/pins.json` (`fixes.client_build`), `tools/ci/cache_key.py`, [the sheet and build record](../../packages/fixes/licenses/oversized-skinning/optimised-build/README.md) | Claude |
| The fixes' nineteenth native patch, `hook-entry`: `R_StudioSetupSkinAndLighting` is hooked at its first instruction, and every detour found by a byte signature is checked against the game's function table before it is installed | [the patch](../../packages/fixes/licenses/oversized-skinning/hook-entry/README.md) | Codex (task F3), reviewed by Claude |
| A tool that makes that check against any game build from the sources | [`tools/qa/hook_signature_audit.py`](../../tools/qa/hook_signature_audit.py.md) | Claude |
| Tests of the build recipe and the packaged module, of the patch, and of the tool | [test_fixes_optimised_build](../../tools/tests/test_fixes_optimised_build.py.md), [test_hook_entry](../../tools/tests/test_hook_entry.py.md), [test_hook_signature_audit](../../tools/tests/test_hook_signature_audit.py.md) | Claude, Codex |

Decision: [ADR 0291](../decisions/0291-the-fixes-client-module-is-built-with-optimisation.md). Facts:
[RESEARCH](../RESEARCH.md#the-fixes-client-module-optimised-a-detour-five-bytes-into-its-function-2026-12-01-claude).

## What happened

1. The module was built optimised from the unchanged source (1,842,688 bytes against 5,865,984) and compared with the
   published one in the PoC. **It was 3 ms a frame slower** on gm_csgoagency (measured: 17.3 against 14.3 ms).
2. The CPU profile of both launches showed why: the module's own code was faster, but `studiorender.dll` did half as
   much again, and only the optimised launch dispatched exceptions on the render thread, from
   `StudioDrawPolicy::BoneCount`.
3. Disassembly of the game's `studiorender.dll` showed the cause, a defect in the fixes that is as old as the
   signature (2025-03-27): the detour of `R_StudioSetupSkinAndLighting` sat five bytes inside the function. The
   original, called through the trampoline, restored RBX from a slot that was never written. Unoptimised code keeps
   nothing in RBX; the optimised detour keeps its `this` pointer there, read a model header through a garbage pointer,
   and so no longer put one-bone models on hardware lighting: the engine lit them on the CPU.
4. Codex wrote the patch that hooks the function at its entry and checks every signature detour. With it the optimised
   module is **1.2-1.3 ms a frame faster** than the published one on the same map (measured: 13.5 against 14.7 ms).

The test build measured in round 2 had the same defect; that report's inference of 0.3-0.5 ms came from the module's
own time alone and is [corrected there](perf-round-2-report.md).

## How it was measured

- Three sets of PoC launches at the 8 GB settings (1920x1080, low tier, minimum memory profile), of 19, 20 and 9
  minutes, each within the user's limit of 20 minutes a round. A module cannot be switched inside a launch, so the two
  packages ran in launches of their own, one after the other.
- gm_csgoagency: two views (still, turning), two unsampled 12 s windows each, a picture of each, then a 12 s window
  under the CPU sampler in rounds 1 and 2.
- The new module also in Modern House's courtyard and on gm_construct with two NPCs and a ragdoll in view: the bind
  cache switched off and on, then its self-check on for a window.
- Conditions: the user's computer, shared. The game window had the foreground in some windows and not in others (the
  tables say which). Another session's job ran during round 2's pair.

## Results

### Frame time on gm_csgoagency (measured)

Median frame of each unsampled window, published module against optimised module:

| Round | Published | Optimised | Difference | Conditions |
|---|---|---|---|---|
| 1: the detour five bytes in | 14.33, 14.78, 14.09, 14.16 ms | 17.25, 17.36, 17.34, 17.44 ms | +2.8 to +3.3 ms | published without the foreground, optimised with it; other programs 5-17 % |
| 2: the detour at the entry | 18.46, 16.11, 16.53, 15.99 ms | 15.21, 14.35, 20.32, 14.40 ms | not read | another session's job: other programs 19-66 % of the machine, differently in each window |
| 3: the detour at the entry | 14.67, 14.76, 14.77, 14.70 ms (67.9 FPS) | 13.63, 13.24, 13.26, 13.87 ms (74.1 FPS) | **-1.29 ms** (still), **-1.17 ms** (turning) | other programs 10-20 % in every window; the optimised launch ran first |

In round 3 the busiest thread's CPU a frame, which is Source's render thread and equals the frame time in both
launches, is 1.08-1.20 ms lower with the optimised module. The slowest 1 % of frames are 0.3-0.9 ms shorter.

### Source's render thread by module (measured, sampled)

ms a rendered frame in the 12 s sampled window of gm_csgoagency's still view:

| Module on the render thread | Published, rounds 1 and 2 | Optimised, detour five bytes in | Optimised, detour at the entry |
|---|---:|---:|---:|
| The fixes' client module (own code) | 1.97, 1.86 | 1.13 | 0.80 |
| `studiorender.dll` | 5.01, 5.00 | 7.73 | 5.98 |
| Exception dispatch (`ntdll`) | 0, 0 | 0.57 | 0 |
| The runtime (`d3d9.dll`) | 4.91, 5.30 | 4.09 | 6.69 |
| The thread in all | 16.48, 16.98 | 17.80 | 20.26 |

The last column's window ran under round 2's load: every module's time is higher in it than in the others. The fixes'
own code is still less than half of the published module's, and `studiorender.dll` is back in step with the runtime
(0.89 of its time, as 0.94-1.02 in the published launches and 1.89 with the misplaced detour).

### The other scenes (measured, the optimised module with the patch)

- Modern House's courtyard: 8.59 ms a frame with the bind cache on, 9.34 ms with it off. The published module ran this
  view at 9.2-9.4 ms in round 2's launches, another evening and another launch: indicative only.
- gm_construct with a Combine soldier, a citizen and a ragdoll in view: 5.03-5.09 ms a frame; the picture shows the
  soldier posed and lit, the ragdoll on the ground and the view model as they should be (looked at, one picture).

### The same picture (measured)

- gm_csgoagency, same view, published against optimised module: 0.66 (still) and 1.28 (turning) on the 0-255 scale,
  against 0.71 and 1.23 for the published module in two launches of the same evening: within the noise between
  launches.
- The bind cache's self-check with the optimised module: 4,402,501 binds checked in the courtyard and 3,728,008 on
  gm_construct with the patch, 3,798,433 and 3,923,162 with the first build; no mismatch in any.
- All ten launches ended with a normal quit, no Lua error, and the PoC restored clean.

### Offline (measured)

- Every standalone regression of the nineteen patches passes with the plain compiler flags and with the module's
  switches forced on each compile (`CL=/Ox /Ob2 /Oi /GL /Gy /GF`, `/W4 /WX`): 67 checks in thirteen test files.
- The packaged module is the build of the pinned sources: a rebuild at the same paths has the same code, byte for
  byte.
- The signature audit against the PoC: with the eighteen-patch source one detour inside a function, with the
  nineteen-patch source none. Ten other detours start at function entries in this game build, and one more is a leaf
  function, which the function table does not list.
- None of the engine's direct callers of the ten hooked functions reads a volatile register after the call before
  writing it: the engine does not count on a detour using few registers.

## What it means for the two kinds of player

- **At the package's minimum (8 GB, 1920x1080), where Source's render thread sets the frame:** measured on
  gm_csgoagency, 14.7 to 13.5 ms a frame, 68 to 74 FPS. Less on maps with fewer draws (inferred from the module's
  share; the courtyard's 0.6-0.8 ms is indicative).
- **The user's game at 3840x2160:** not measured for this change. Where the graphics card sets the frame, as it did
  in rounds 1 and 2 at 4K, the frame stays as it is and the render thread has about a millisecond more headroom
  (inferred).
- **Everyone:** the fixes no longer hand the engine a wrong RBX from this hook.

## The defect the published module has

The published module (and every build since the signature's date) returns from `R_StudioSetupSkinAndLighting`'s hook
with RBX holding whatever the original loaded from an unwritten slot. Of the engine's three callers, one overwrites RBX
at once (inside `R_StudioRenderFinal`, the ordinary path) and two read it afterwards. Whether those two run in a game
was not established, and no crash is attributed to it. It is fixed by the same patch, whatever the build's
optimisation.

## Limits

- Timing is from one map, three pairs of launches, on a shared computer; round 2's pair was disturbed and is not read.
  Round 3's four windows a side do not overlap.
- The hardware-skinning path for ordinary models (`r_forcehwskin 1`) was not exercised: the package keeps that
  setting at its session value, 0, and a session cannot switch it.
- An optimised build's read-only data order depends on the build folder's path. The module tested here was built at
  the paths its record names; a release built on GitHub has the same code and is not the same file.
- F1b's review of what optimisation could break found nothing; a game session did. More such defects may exist where
  no session went: other add-ons' interplay, long sessions, other maps.

## Evidence

In the main checkout's `out/perf1` (ignored by git): `fo-a1-l1080`, `fo-b1-l1080`, `foc-l1080`, `fod-l1080` (round 1,
the first build); `fp-a1-l1080`, `fp-b1-l1080`, `fpc-l1080`, `fpd-l1080` (round 2); `fq-b1-l1080`, `fq-a1-l1080`
(round 3). Readers: `pair_view.py fo|fp|fq l1080`, `sample_frames.py`, `thread_funcs.py`, `shots_compare.py --pair`.
The module and its PDB of each build are kept outside the repository; Codex's brief and report are
`out/perf1/codex/F3-prompt.md` and `out/sky2/codex/F3-last.md`.
