# Performance round 2: the second set of changes, measured

Claude, 2026-11-30. The round the user asked for on 2026-11-30 ("proceed with your recommendation and also work on 6,
7, 8, B, D"): the two measurements recommended at the end of [round 1](perf-round-1-report.md) (the RTX fixes' module
built with optimisation, and a 3840x2160 launch with the game window in front) and five more changes from
[round 1's list](perf-round-1-baseline.md). Built on `perf-round-2`, each with a switch back, and merged to `main` on
2026-11-30 at the user's word ("After the 4K run").

**Measured** means read in a game session of this round. **Inferred** means worked out from measured numbers and the
code, and not shown by an A/B.

## State

Merged as `4d779386` (one commit on `8319f306`; the history is on `perf-round-2`) after `tools\test.ps1 -Config
Release` passed (35 of 35 native tests, 2,331 Python tests), and uploaded to item 3829070317 as
`0.0.0-dev.20261201035555+9dca0789` (content digest `bdc9ba2e8435c5f0`), its change note the CHANGELOG entry. Its
package fingerprint and size are those of the package the 3840x2160 launch and B's last count measured (`s5-h4k`,
`b5-l1080`); the earlier launches ran builds from before the light helper's file-check fix and runtime patch 0131. Not
yet tried in the user's own game.

A power cut ended the first run of that gate on 2026-11-30. Before the merge the repository's objects (`git fsck`),
every tracked file against the commit by content, the round's eleven Git LFS objects by SHA-256 and the PoC against
the last launch's restore receipts were checked: nothing was damaged; one empty `index.lock` was removed.

## What was built

| # | Change | Where | Switch (default) | Record |
|---|---|---|---|---|
| 6 | The Model Hotloader reads a character's bone matrices in one native call after the usual `SetupBones`, instead of one Lua call and one new matrix object per bone; unchanged part visibility is no longer encoded again | the Hotloader's natives (patch `carrier-bones`) and Lua (Codex, task H1) | `mmdhl_native_bone_capture` (1, not saved) | [ADR 0286](../decisions/0286-a-carriers-current-bone-palette-in-one-native-call.md) |
| 7 | The light updater draws a one-triangle helper with the cone's illumination point, bounds and material, instead of the 142-triangle editor cone | the RTX fixes' Lua and a model shipped in the fixes part (Codex, task F2) | `rtx_lightupdater_fast` (1) | [ADR 0287](../decisions/0287-a-one-triangle-light-updater-helper.md) |
| 8 | The outline scan looks at the entities it follows again within a quarter second, new ones at once, instead of up to 256 material slots every frame | `companion/.../nativeloader_model_layers.lua` (Claude) | `nativeloader_model_layers_revisit` (0.25 s; 0 = every frame, not saved) | [ADR 0288](../decisions/0288-the-outline-scan-looks-again-within-a-quarter-second.md) |
| B | The game's render targets get their memory at their first real use (a bind or a clear allocates nothing), and their uses can be counted | runtime patches 0128, 0129 and 0131 (Codex, tasks R3 and R3b) | `rtx.deferGameRenderTargetMemory` (True); `rtx.logGameRenderTargetUse` (False) | [ADR 0289](../decisions/0289-the-games-render-targets-get-their-memory-at-first-use.md) |
| D | The sky not shown releases its resources 10 s after a switch; neither RTX sky creates the raster sky probe | runtime patch 0130 (Codex, task R4) | `rtx.atmosphere.releaseInactiveSky` (True, live) | [ADR 0290](../decisions/0290-the-sky-not-shown-gives-its-memory-back.md) |

## How it was measured

- **The fixes' module built with optimisation** (the recommendation's first measurement, before the time limit): two
  held launches of 60 s each, the published module (`/Od`) against the same sources built with `/Ox /GL`, at
  1920x1080 on the low tier, Modern House's courtyard and gm_csgoagency, with the CPU sampler (each module's CPU on
  each thread). The sampler slows the game (gm_csgoagency ran at 43-46 rendered FPS instead of 68), so only the
  comparison between the two builds counts. The optimised launches ran beside Codex builds.
- **Frame time, 8 GB settings** (`s3-l1080`): the round's switches turned back and forth inside one launch, four rounds
  of 12-second windows: four characters on gm_construct (6, 7, 8 and all three), Modern House's courtyard (7, 8, all).
  The gm_csgoagency launch was stopped when the user limited a round to 20 minutes (2026-11-30, "Only 20 minute round
  is allowed"); from then on each round fit in 20 minutes of launches.
- **Memory** (`m4-l1080`, `m4-h4k`): one launch per setting on gm_construct at 13:00: the switch to the Standard sky and
  back, first with D's option off (today's behaviour), then on, memory 15 s after each switch and pictures, with B's
  counter on.
- **Correctness**: the Hotloader's pose probe (task H1's `tools/qa/hotloader_pose_probe.lua`) once in the character
  launch; same-view pictures of each state in each round; a two-minute diagnostic launch that read the light updater's
  file check in the game.
- **Conditions**: the PoC window did not have the foreground (the user was at the computer), and Codex builds ran at
  times. Differences inside a launch hold; absolute times are higher than with the window in front.

## Results

### The fixes' module built with optimisation (measured, sampled)

| Fixes module on Source's render thread, CPU a frame | Published (`/Od`) | Optimised |
|---|---:|---:|
| gm_csgoagency | 2.80 ms | 2.09 ms |
| Modern House courtyard | 1.29 ms | 0.86 ms |

Without the sampler's slowdown about 0.3-0.5 ms a frame where Source's render thread sets the frame (inferred from the
sampled share). Not built into the package: it changes every function of a GPL module at once and is a decision of
its own.

**Correction, 2026-12-01.** That inference was wrong for the build measured here. The table gives the module's own
time only. The same two launches also show `studiorender.dll` on that thread at 5.91 ms a frame with the published
module and 9.27 ms with the optimised one on gm_csgoagency: the optimised test build made the engine do more, and the
frame as a whole was no shorter. The cause is a detour of the fixes that sits five bytes inside its engine function,
which unoptimised code happened to tolerate. It was found when the optimised module was built for shipping and
compared in the PoC without the sampler (14.3 against 17.3 ms a frame):
[the report on the optimised module](perf-fixes-optimised-report.md).

### Frame time at the 8 GB settings (measured, `s3-l1080`)

Old minus new, by round (positive: the change makes the frame shorter):

| Scene (frame) | 6 bone capture | 7 light helpers | 8 outline revisits | all three |
|---|---|---|---|---|
| Four characters (9.1 ms) | median -0.01 ms (-0.16 to +0.18); 99th +0.83 ms (+0.28 to +1.23) | +0.09 ms (+0.06 to +0.43) | +0.20 ms (+0.08 to +0.66) | +0.05 ms (-0.15 to +0.37); 99th +0.39 |
| Courtyard (9.2-9.4 ms) | - | +0.01 ms (-0.07 to +0.02) | -0.20 ms (-0.40 to +0.52) | +0.07 ms (-0.09 to +0.34) |

- 7 was measured here with the editor cone in both states (see below): only its Lua loop differed. With the triangle
  in use, one launch on empty gm_construct (`l4-l1080`, three rounds of 8 s) moved by -1.68 to +1.95 ms between
  rounds on a busy computer: no result.
- The pose probe: four characters, all on the native path, 0 of 58 bones different, the pose current.

### Memory (measured, `m4-l1080`, `m4-h4k`)

D, the same launch with the option off and on, 15 s after each switch:

| | 1920x1080, low tier: targets / driver | 3840x2160, high tier: targets / driver |
|---|---|---|
| Showing Standard after a switch: both kept / Enhanced released | 699 / 3,730 MB -> 400 / 3,607 MB | 2,066 / 6,700 MB -> 1,384 / 6,382 MB |
| Back on Enhanced: both kept / Standard released | 681 / 3,721 MB -> 546 / 3,394 MB | 1,851 / 6,566 MB -> 1,571 / 6,432 MB |

- Of the saving back on Enhanced, the raster sky probe and its matte that neither RTX sky now creates are about
  134 MB at 4K and 34 MB at 1080p, for every player of the RTX sky (inferred from the launch's first and last rows).
- Pictures: the same view with the option off and on differs by 0.07-0.20 on the 0-255 scale, half a second after a
  return as well, against 0.09-0.17 for one state shot twice: no visible restart by day.

B, the game's render targets (measured with the runtime's counter, patch 0128):

| 1920x1080, low tier, gm_construct settled | Before (eager) | 0129 alone | 0129 + 0131 |
|---|---:|---:|---:|
| Game render targets alive | 35 | 35 | 35 |
| Their logical size | 152 MB | 152 MB | 152 MB |
| Of it with an image | all | all (every target is cleared at its creation) | 9 MB |
| The runtime's game textures (`usedAppTextureBytes`) | - | 300 MB | 134 MB |

At 3840x2160 with four characters (`s5-h4k`, the same counter): 38 game render targets alive, 560 MB in their logical
size, 34 MB of it with an image: **526 MB no longer allocated**. The runtime's game textures were 1,004 MB in that
scene, against 1,582 MB in round 1's baseline of the same scene (another launch: indicative only).

### Correctness found on the way

- **The light helper was never used.** Its file check, which keeps the cone when a mounted model replaces it,
  compared the cone's DX80 and DX90 VTX with the VPK directory's sizes; in the game the file system serves the VPK's
  `cone_helper.sw.vtx` (2,596 bytes) for both names, so the check failed on every stock install. Fixed (`6e684e72`):
  the cone's MDL and VVD and the triangle's four files are checked; the harness's mocked game now returns what the
  real one does. With the fix the game reports `models/rtx_lightupdater/sample.mdl`, and the same view with the
  triangle and with the cone differs by 0.13-0.15 against 0.13-0.16 for one state twice: the same lights.
- **B as first built saved nothing.** The counter showed that the engine binds and clears every render target in the
  frame it creates it, which counted as the first use. See B below.

## What did not help

- **6 does not shorten the median.** The pose probe timed the per-bone reads it removes at 0.02-0.07 ms a character;
  the rest of the Hotloader's 0.44 ms a character (round 1's baseline) is elsewhere (the deform wait 0.16 ms, the
  morph sync, the physics LOD). What it gives is fewer long frames: no 232 new matrix objects a frame to collect.
- **7 and 8 are small**: at most 0.1-0.2 ms in the character scene and nothing measurable in the courtyard.
- **B as first built (0129 alone) saved nothing** in the game, as the counter showed; 0131 was added for it.

## 3840x2160 (measured, `s5-h4k`)

The launch waited until nobody had used the computer for five minutes, so that its window could take the foreground;
the user came back a minute into it, and only the first of its twelve windows had the foreground. The GPU was 96 %
busy in both states: the GPU set the frame, as in round 1's 4K launches.

| Four characters on gm_construct | New: median (FPS), 99th | Old: median (FPS), 99th | Old minus new, by round |
|---|---|---|---|
| Rounds 1 and 2 switched back together | 14.13 ms (70.8), 19.3 | 14.40 ms (69.4), 19.9 | +0.39 ms (+0.03 to +0.40); 99th +0.66 (+0.32 to +0.71) |
| Round 2 alone | 14.46 ms (69.2), 20.8 | 14.41 ms (69.4), 20.2 | -0.07 ms (-0.19 to +0.12); 99th -0.60 (-0.73 to -0.45) |

- CPU a frame with rounds 1 and 2 against the old paths: the runtime's command thread 7.2 against 8.2 ms, a Source
  thread 7.2 against 9.0 ms; the GPU limit leaves most of it as headroom.
- Round 2 alone: no change in the median; the 99th percentile 0.45-0.73 ms longer with it in all three rounds. Not
  explained; at the GPU's limit, and opposite to the 1920x1080 launch, where 6 lowered the 99th percentile by 0.8 ms.
- Pictures: both switches within their noise (0.19-0.31 against 0.22-0.34).
- What the user's game gains at 4K with the window in front is therefore still inferred (round 1's report).

## What is left

- **The fixes' module built with optimisation**: about 0.3-0.5 ms a frame where Source's render thread limits
  (inferred from the sampled measurement above); a build-configuration change of the GPL module, for the user to
  decide, with a correctness pass (the bind cache's self-check and a PoC session) before it ships. (That figure does
  not hold for the test build: see the correction above. The user said to build it on 2026-11-30; what the correctness
  pass found and what was built is in [its report](perf-fixes-optimised-report.md).)
- From round 1's list: 3 (the runtime's per-draw work on the render thread, 0.4-0.9 ms on large maps, medium risk) and
  4 (the static acceleration structure rebuilt every frame, up to 0.5 ms of GPU at 4K, medium to high risk), and the
  options with a trade-off ([ROADMAP](../ROADMAP.md#performance-round-1-2026-11-29)).
- The Hotloader's per-character time beyond the bone reads: the wait for the deform step (0.16 ms a character) and the
  morph sync; making the deform asynchronous would show the pose a frame late (a trade-off).

## Limits

- The PoC is not the user's game; the window had no foreground in the measured launches; Codex builds ran at times.
- Frame times at the 8 GB settings are inside one launch each, four rounds; gm_csgoagency's launch was stopped at the
  user's 20-minute limit and not repeated.
- B was measured by the runtime's own counter and memory statistics in one launch per state, not as two alternated
  launches; 0131's pixels were checked offline (identical readbacks) and in the PoC by the same-view pictures of the
  other launches, not by an add-on that samples the game's targets (a scope, a screen effect): those allocate at their
  first real use, as before.
- D's return after a release was looked at by day only; the five missing frames of real stars at night are task R4's
  offline finding.
- 7's lights were compared by same-view pictures in one settled view on gm_construct, not draw by draw (the D3D9
  light descriptions through a turn, a secondary view and a moving lamp, as [F2's hand-off](perf-r2-lights.md) asks),
  and its CPU time by thread was not measured. That the engine picks the same lights for the triangle is inferred
  from the model (the cone's illumination point, bounds and material) and from those pictures.

## Evidence

In the main checkout's `out/perf1` (ignored by git):

- `p-b2-l1080`, `p-b2opt-l1080` (the optimised module, sampled); `s3-l1080` (the 8 GB settings' switches; its
  gm_csgoagency launch stopped); `m4-l1080`, `m4-h4k` (D and B's count); `d4-l1080` (the light updater's file check
  in the game); `l4-l1080` (the triangle in use); `b5-l1080` (B with 0131); `s5-h4k` (4K, and B at 4K).
- The round in one command each: `bench_r2b.py`, `bench_r2c.py`; readers `table_view.py`, `round_view.py --vram`,
  `shots_compare.py`, `gamert_view.py`, `module_compare.py`.
- Codex's briefs and reports: `out/perf1/codex/{R3,R3b,R4,F2,H1,RI2,RI3}-prompt.md`, `out/sky2/codex/*-last.md`; the
  task hand-offs [perf-r2-lights.md](perf-r2-lights.md) and [perf-r2-hotloader-report.md](perf-r2-hotloader-report.md).
