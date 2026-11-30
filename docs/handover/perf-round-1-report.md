# Performance round 1: the five changes, measured

Claude, 2026-11-30. Steps 2 and 3 of the round the user asked for on 2026-11-29: higher FPS and less VRAM in RTX
sessions, the same picture, every gain proven. Step 1, the baseline and the ranked list, is
[perf-round-1-baseline.md](perf-round-1-baseline.md). The user picked frame time 1, 2 and 5 and VRAM A and C. All five
are built on `perf-round-1`, each with a switch back, and were merged to `main` on 2026-11-30 at the user's word
("When finished, please proceed to the publish step").

**Measured** means read in a game session of this round. **Inferred** means worked out from measured numbers and the
code, and not shown by an A/B.

## State

Merged as `0c29c550` (one commit on `cf05275d`; the history is on `perf-round-1`) after `tools\test.ps1 -Config
Release` passed (35 of 35 native tests, 2,321 Python tests), and uploaded to item 3829070317 as
`0.0.0-dev.20261130085109+96c83ac9` (content digest `31347fefdf995976`), its change note the CHANGELOG entry. Its
package fingerprint is the one of the package the benchmark measured. Not yet tried in the user's own game.

## What was built

| # | Change | Where | Switch (default) | Record |
|---|---|---|---|---|
| 1 | A buffer lock waits for the frame that last used the buffer, not for everything queued | runtime patch 0127 (Codex, tasks R1 and R1b) | `rtx.usePerBufferLockWait` (True); `rtx.logBufferLockStats` (False) | [ADR 0280](../decisions/0280-a-buffer-lock-waits-for-its-own-frame.md) |
| 2 | The RTX fixes' texture tracker remembers per material and per texture what a bind decides | the fixes' eighteenth native patch, `bind-cache` (Codex, tasks F1 and F1c) | `rtx_texture_bind_cache` (1); `rtx_texture_bind_cache_check` (0) | [ADR 0281](../decisions/0281-the-texture-tracker-remembers-its-decisions.md) |
| 5 | The glass draw loop keeps a dense list, culls by arithmetic and makes a state call only when the value changes | `glass/addon/lua/nlglass/client.lua` (Claude) | `NLGlass.DrawLegacy` (Lua, unset) | [ADR 0282](../decisions/0282-the-glass-draw-loop-makes-no-call-that-changes-nothing.md) |
| A | A game texture nothing has used for five minutes gives its GPU image back below the budget too | runtime patch 0125 (Codex, task R2) | `d3d9.managedTextureLongIdleSeconds` (300 in Garry's Mod) | [ADR 0283](../decisions/0283-idle-game-textures-are-released-below-the-budget-too.md) |
| C | The night sky images load towards dusk and go after dawn | runtime patch 0126 (Codex, task R2) | `rtx.atmosphere.starMapReleaseInDaylight` (True) | [ADR 0284](../decisions/0284-night-sky-images-are-not-held-by-day.md) |

Commits on `perf-round-1` (from `main` at `163891f0`): `c841ef1a` (the baseline and the open candidates),
`5530b540` and `dc77c841` (Codex's measuring tools), `f7915726` (glass), `a31acfb4` and `96ddeeda` (the fixes),
`a3d9b67e` (runtime patches 0125-0127, the runtime's `d3d9.dll` `065afe88...`), `69525bad` (the decision records and
the changelog). The fixes' client module stays the pinned `ReleaseWithSymbols` build (see "Found on the way").

## How it was measured

- **Package:** the branch at `a3d9b67e` built here (`0.0.0-dev.20261130040410+96c83ac9`, runtime `d3d9.dll`
  `065afe88...`), deployed in the PoC with the Modern House RTX and Agency remaster packs, and for the character scene
  the baseline's four imported characters (Characters B, C and D from the user's library, and the package's Linlong).
- **Two settings, one for each kind of player:** 3840x2160 on the high tier (the user's game), and 1920x1080 on the
  low tier with the minimum memory profile (what an 8 GB card gets: its budgets, not its speed). Both with DLSS Ray
  Reconstruction and frame generation at three presented frames per rendered frame, the Enhanced sky at 13:00 with
  the clock stopped, ToPBR on and the user's launch line (`-tickrate 120`). Every frame time here is of rendered
  frames.
- **One launch per map and setting, six in all:** four characters on gm_construct, Modern House RTX's courtyard and
  gm_csgoagency at its first spawn point. In each scene the probe switches between the new code and the earlier code
  paths, A B A B: four rounds, a 12-second window per state and round after 6-14 s of settling. Each change alone
  where it matters there (1 with the characters, 2 in the courtyard and on Agency, 5 on Agency), then all of them
  together (the switches of 1, 2, 5 and C; A cannot be switched in a running game and is on in both states). Per
  window: the frame times taken in `PostRender` and each thread's CPU time. Per state and round: a picture of the same
  view. Per state in round 1: the runtime's memory counters and the hook report.
- **The result is each round's pair** (old minus new) and its range over the four rounds. Step 1 planned alternated
  launches of the published package against the new one; on 2026-11-30 the user asked for fewer launches and a
  simpler procedure. Separate launches of one package had differed by up to 3.9 ms on this shared computer, more than
  most of the effects, and that plan needed about seventy launches. Inside one launch the rounds of one state stayed
  within 0.1-1.2 ms of each other.
- **What "old" is:** the new build with each switch on its earlier path: the full drain (1), the tracker's original
  path (2), the loop as it was (5), the images kept (C). That each switch restores the earlier code is read from the
  code (inferred), not measured against the published build.
- **The memory changes A and C** were measured on 2026-11-29 in scripted launches with the option off, then on: four
  characters spawned, removed and five minutes waited; a clock walk through a day and a night.
- **Conditions:** the PoC window did not have the foreground in 47 of the 48 windows at 1920x1080 and in any window
  at 3840x2160 (the user was at the computer), and other programs used 13-16 % of the machine (median). The morning
  baseline had the foreground. Absolute times are therefore higher than the baseline's, and at 3840x2160 the GPU
  limits more of each frame than it would with the window in front.

## Correctness

- **The bind cache gives the original answers.** With `rtx_texture_bind_cache_check 1` the fixes computed both answers
  on every call: gm_construct with four characters spawned, dancing, removed and `rtx_flush_textures` run, 52,819,401
  calls; Modern House RTX 49,403,649; gm_csgoagency 31,517,549; no call differed (measured, 1600x900).
- **No buffer lock waited.** With `rtx.logBufferLockStats` on, about 420 locks a frame with four characters; in every
  ten-second line of the three maps `csWait=0`, `gpuWait=0`, `switchedToStaging=0`, `preservedMappings=0` (measured).
- **Tests.** Codex's integration run of `tools\test.ps1 -Config Release` on the runtime commit passed (35 native
  tests, 2,376 Python tests); the fork's runtime unit suite 83 of 83; the glass harness gained a case that checks every
  draw's state against the old loop; `tools/check_repo.py` passes on the branch.

## Summary

- **8 GB players (1920x1080, the low tier):** every frame-time change shows, because the processor sets the frame
  there. All five together: four characters 15.5 to 10.3 ms a frame (64 to 97 FPS at the median), gm_csgoagency 17.7
  to 14.6 ms (57 to 68 FPS), Modern House's courtyard 10.6 to 9.5 ms (94 to 105 FPS); the 99th percentile 1.8 to
  7.0 ms lower. By day the night sky images no longer take 67-82 MB.
- **The user's game (3840x2160, the high tier):** the graphics card sets the frame in every scene once the changes are
  in, so less shows in the frame: four characters 16.2 to 14.8 ms (62 to 68 FPS); Modern House and gm_csgoagency
  unchanged in the median, gm_csgoagency's 99th percentile 2.8 ms lower. The processor work is saved all the same
  (1.3-2.7 ms a frame on Source's render thread, 1.8 ms on the runtime's command thread with characters). By day the
  night sky images no longer take 268-284 MB; idle game textures give their memory back after five minutes.
- **The picture is the same** in every scene at both settings: old against new differs as much as the same state shot
  in two rounds (at most 0.02 more, on the 0-255 scale).
- Tonight's 3840x2160 numbers are from a PoC window without the foreground, which this computer runs about 30 %
  slower on the GPU than with it (below); with the window in front the morning baseline was limited by the processor
  with characters and on gm_csgoagency, so the user's game should gain more there than measured tonight (inferred).

## Frame time

Medians and 99th percentiles of rendered frames, the mean of four 12-second windows a state. "Old" is the same build
with the switches on the earlier paths (all five together, A excepted). "By round" is old minus new in each of the
four rounds; FPS is 1000 divided by the median.

### 1920x1080, the low tier and the minimum memory profile (8 GB players): the processor limits

The GPU was 48-83 % busy. Measured (`s-l1080`):

| Scene | New: median (FPS), 99th | Old: median (FPS), 99th | Old minus new, by round | One change alone, by round |
|---|---|---|---|---|
| Four characters on gm_construct | 10.33 ms (96.8), 17.3 | 15.52 ms (64.4), 24.2 | +5.36 ms (+3.66 to +6.40), 52 %; 99th +7.0 | 1: +4.93 ms (+3.71 to +5.88) |
| Modern House RTX, courtyard | 9.52 ms (105.1), 14.2 | 10.63 ms (94.0), 16.0 | +1.10 ms (+0.97 to +1.30), 12 %; 99th +1.8 | 2: +1.43 ms (+1.25 to +1.57) |
| gm_csgoagency | 14.63 ms (68.4), 22.0 | 17.70 ms (56.5), 28.1 | +3.10 ms (+2.95 to +3.14), 21 %; 99th +6.1 | 2: +2.79 ms (+2.38 to +3.27); 5: -0.27 ms (-0.43 to -0.02), 99th +1.6 |

CPU a frame, new against old (all together): with characters the runtime's command thread 7.4 against 9.2 ms and a
Source thread 7.8 against 9.9 ms; in the courtyard Source's render thread 9.0 against 10.5 ms; on gm_csgoagency the
render thread 14.7 against 18.0 ms (the bind cache alone 14.7 against 17.4) and the main thread 7.7 against 10.7 ms
(the glass loop alone 7.9 against 9.7).

### 3840x2160, the high tier (the user's game): the GPU limits

With the new code the GPU was 96-97 % busy in every scene, with the old paths 88-97 %. Measured (`s-h4k`):

| Scene | New: median (FPS), 99th | Old: median (FPS), 99th | Old minus new, by round | One change alone, by round |
|---|---|---|---|---|
| Four characters on gm_construct | 14.82 ms (67.5), 20.9 | 16.20 ms (61.7), 22.9 | +1.48 ms (+0.47 to +2.12), 10 %; 99th +2.1 | 1: +0.76 ms (+0.33 to +2.17) |
| Modern House RTX, courtyard | 19.82 ms (50.5), 25.3 | 19.53 ms (51.2), 25.6 | -0.08 ms (-0.99 to -0.01); 99th -0.1 | 2: -0.03 ms (-0.49 to +0.91) |
| gm_csgoagency | 18.94 ms (52.8), 26.1 | 19.10 ms (52.4), 28.8 | +0.08 ms (-0.19 to +0.68); 99th +2.8 (+0.7 to +4.8) | 2: -0.31 ms (-0.50 to -0.21); 5: -0.18 ms (-0.39 to +0.53), 99th +2.1 |

CPU a frame, new against old: with characters the command thread 7.6 against 9.4 ms; in the courtyard the render
thread 9.1 against 10.8 ms; on gm_csgoagency the render thread 14.7 against 17.4 ms and the main thread 8.2 against
10.3 ms. That work is saved; the frame does not get shorter where the GPU already sets it.

**Tonight's 4K frames are long in both states.** The same views took 14.9 ms (courtyard) and 16.4 ms
(gm_csgoagency) in the morning baseline with the published package, the window in front and the GPU 88-99 % busy;
tonight 19.5-19.8 and 18.6-19.1 ms with the GPU 96-97 % busy. Both states share it, so it is the conditions, not a
change (measured: on 2026-11-29 the morning's launches had the foreground and the evening's did not, and the
evening's 4K courtyard took 18-20 ms with every switch either way). Inferred: the desktop compositor copies a covered 4K window at every presented frame, about three a rendered
frame with frame generation. What the user's game gains at 4K can therefore only be inferred: with characters the
morning's frame (11.9 ms) waited on the processor while the GPU's recorded commands took 7.8 ms, and on
gm_csgoagency (16.4 ms) the GPU was 88 % busy; the processor work saved tonight (1.8 ms on the command thread with
characters, 2.7 ms on the render thread on gm_csgoagency) should bring both towards the GPU's own time.

### The 1600x900 launches of 2026-11-29

Before the hold, the same switches one at a time at 1600x900 (package without A and C, measured, `t-block-h900`):
four characters 9.1 against 13.0 ms with the old lock (+3.9 to +4.6 ms by round); gm_csgoagency's render thread
15.2 against 19.2 ms of CPU a frame with the bind cache off; the glass hook 0.40-0.53 against 2.33-2.95 ms a frame in
the hook report.

## VRAM

"Material textures" are the replacement and night sky images the runtime holds; "game textures" the game's own; "the
driver's total" what the driver has allocated for the game. The budgets are the same in both states of each row.

| Change and scene | 3840x2160, high tier: old -> new | 1920x1080, 8 GB settings: old -> new | How |
|---|---|---|---|
| C: night sky images, 13:00, four characters | material textures 452 -> 184 MB | 238 -> 171 MB | switched in one launch (`s-h4k`, `s-l1080`) |
| C: the same, courtyard | 824 -> 555 MB; driver 7,439 -> 7,170 MB | 260 -> 193 MB | as above |
| C: the same, gm_csgoagency | 573 -> 305 MB; driver 6,816 -> 6,547 MB | 198 -> 131 MB | as above |
| C: gm_construct, no characters, 13:00 | 351 -> 67 MB; driver 6,208 -> 5,939 MB | 137 -> 55 MB | two launches, option off then on (`vc-night-*`) |
| C: at 23:00 | 351 -> 336 MB (loaded) | loaded | as above |
| A: four characters removed, after 320 s | game textures 1,582 -> 766 MB; driver 7,653 -> 7,521 MB | 964 -> 251 MB; driver 4,473 -> 4,433 MB; host copies +709 MB of RAM | two launches (`va-idle-*`) |
| A: two characters removed, two others spawned | driver 7,636 -> 7,170 MB, allocation unchanged | not measured | two launches (`vt-turnover-h4k`) |

- C saves 268-284 MB on the high tier and 67-82 MB on the low tier in any scene by day, measured inside one launch
  (268) and across launches (284, 82). At night the images are loaded as before.
- A shrinks the game textures the runtime uses, and the next textures reuse the memory: with a second pair of
  characters on screen the driver's total was 466 MB lower than without A. The driver's total falls much less than
  the game textures at the moment of the release, because DXVK's allocator gives a block back only when it is empty
  ([RESEARCH](../RESEARCH.md#performance-round-1-buffer-locks-the-allocators-pool-the-fixes-build-2026-11-29-claude)).
  At the 8 GB settings the released images' data goes to host memory: 709 MB more RAM for four characters.
- Changes 1, 2 and 5 change no memory figure (measured, same rows in both states).

## Pictures

The same view in both states, shot in every round: the block difference (`tools/compare_frames.py`, 0-255) of old
against new, beside that of one state shot in two rounds (measured):

| Scene | 1920x1080: old vs new / same state twice | 3840x2160: old vs new / same state twice |
|---|---|---|
| Four characters, the lock alone | 0.17-0.20 / 0.21-0.27 | 0.22-0.28 / 0.25-0.33 |
| Four characters, all together | 0.22-0.27 / 0.23-0.32 | 0.20-0.30 / 0.23-0.35 |
| Courtyard, the bind cache alone | 0.19-0.29 / 0.19-0.43 | 0.21-0.37 / 0.26-0.36 |
| Courtyard, all together | 0.26-0.50 / 0.23-0.61 | 0.20-0.27 / 0.22-0.39 |
| gm_csgoagency, the bind cache alone | 0.55-0.73 / 0.82-1.10 | 0.37-1.16 / 0.41-1.19 |
| gm_csgoagency, the glass loop alone | 0.50-0.72 / 0.52-0.76 | 0.42-0.86 / 0.43-1.44 |
| gm_csgoagency, all together | 0.40-0.64 / 0.45-0.76 | 0.43-0.62 / 0.62-1.09 |

The night sky (C) at every hour tested: 0.08-0.17 at 4K; the first frame after a jump to midnight shows the whole
night sky. Characters released by A and spawned again: 0.16, against 0.20 for two shots of characters never released.

## What did not help

- **Where the GPU limits, nothing here makes the frame shorter.** At 3840x2160 tonight that was Modern House,
  gm_csgoagency and, once the lock wait is gone, the characters. The processor time saved there is headroom only.
- **The buffer lock (1) changes nothing without imported characters** (both large maps, inside the noise at 1600x900
  and 3840x2160): nothing else there rewrites a mesh in place.
- **The glass loop (5) does not shorten gm_csgoagency's median.** By round: -0.43 to -0.02 ms at 1920x1080, -0.39 to
  +0.53 ms at 3840x2160, -0.71 to +0.99 ms at 1600x900. At 1920x1080 the render thread did 0.23 ms more work a frame
  with the new loop; the draws are the same panes with the same state, and only their order differs (the order panes
  were added against a hash table's), so the order is the likely cause (inferred). What the loop gives: 1.9 ms of the
  main thread a frame, and a lower 99th percentile in seven of the eight rounds tonight (by up to 4.2 ms). In Modern
  House's courtyard it was 0.48 ms (1600x900) and 0.73 ms (4K) faster by the median of three rounds on 2026-11-29,
  one round of each about even.
- **On gm_csgoagency at 3840x2160 the bind cache (2) made the frame 0.2-0.5 ms longer** in all four rounds, while the
  render thread did 1.8 ms less work and the GPU went from 93 to 96 % busy: with the processor side faster, the GPU
  sets the frame, and it took longer for one. Not explained; under 3 %.
- **A barely lowers the driver's total by itself** (0.13 of 0.81 GB at 4K): its gain is reuse, and at the 8 GB
  settings it moves the released images to RAM.

## What is left

- **The user's game at 4K: the GPU.** No candidate without a trade-off is left there except 4 (the static merged
  acceleration structure rebuilt every frame: 0.5-0.9 ms of GPU commands at 4K, medium to high risk). The options
  with a trade-off are in the [ROADMAP](../ROADMAP.md#performance-round-1-2026-11-29) (micromaps, frame generation at
  two presented frames, fewer direct-light samples).
- **The processor, where it limits (8 GB settings, and the user's game with the window in front):** gm_csgoagency's
  render thread still takes 14.7 ms a frame: candidate 3, the runtime's own work per draw (4.1-4.3 ms in the
  baseline). With characters: candidate 6, the Model Hotloader's per-frame Lua (1.75 ms with four). The fixes' module
  compiled with optimisation is a separate decision (above).
- **Long frames:** gm_csgoagency's 99th percentile is still 1.5 times its median (22.0 against 14.6 ms at 1920x1080).
- **VRAM:** B (the game's own full-screen targets, 685 MB at 4K, 172 MB at 1080p), D (both skies' targets after a
  switch, 0.2 GB), and the option of compressed character textures (45-144 MB a character).

## Found on the way

- **The fixes' client module ships without optimisation.** Its pinned configuration, garrysmod_common's
  `ReleaseWithSymbols`, is `optimize("Debug")`: `/Od`. Built from the same sources with `/Ox /GL` and link-time code
  generation (Codex, task F1b) it is 1,842,688 bytes against 5,865,984, with 69.76 % less code. It is not part of what
  the user picked and was not measured in this round's benchmark; it changes every function of the module at once, so
  it is a decision of its own. [RESEARCH](../RESEARCH.md#performance-round-1-buffer-locks-the-allocators-pool-the-fixes-build-2026-11-29-claude)
- **nlctl reads a too-long path as a link.** Building the package from `out/worktrees/iss18` failed with "is a link or
  reparse point" on the HL2 part: `GetFileAttributesW` fails on a path of 260 characters or more and returns
  `INVALID_FILE_ATTRIBUTES`, whose reparse bit is set (`loader/core/src/package.cpp:81`). The round's packages were
  built from a worktree at a short path.
- **Another session used the PoC in turns** (branch `menu-spec-notice`); its uncommitted ADR 0280 has the same number
  as this round's ADR 0280: the branch merged second renumbers.

## Ideas for the next loader release

- nlctl: test `GetFileAttributesW` for `INVALID_FILE_ATTRIBUTES` and read long paths (above).
- On this computer's CPU (two unlike halves) the game's thread placement changed the four-character scene by 20 % in
  the baseline. Whether that still matters after change 1 was not measured in this round.

## Limits

- **The PoC is not the user's game:** none of the user's add-ons, the characters without their PBR packs, the PoC's
  own `user.conf` (the baseline's section 10).
- **The window had no foreground** in the benchmark (the user was at the computer), and other programs used 13-16 % of
  the machine. Differences inside a launch hold; absolute times at 4K are about 30 % above what the window gets in
  front.
- **"Old" is the new build with its switches back,** not the published package; that each switch restores the
  earlier path is read from the code. A has no switch in a running game, so it is on in both states (its pass looks at
  256 textures a second).
- **One launch per map and setting:** the four rounds inside it are the repetition; a launch that was slow as a whole
  would not show.
- **Not measured:** an 8 GB card's own speed (where its GPU limits, the processor savings show less; inferred),
  a slower processor (where they show more; inferred), multiplayer, VR, the Standard sky.

## Evidence

In the main checkout's `out/perf1` (ignored by git):

- The benchmark of 2026-11-30: `s-l1080`, `s-h4k` (one folder each: the launches' results, logs, nvidia-smi samples
  and pictures); run with `python -I out/perf1/bench_round1.py` (one command: writes the queue and starts the runner);
  read with `table_view.py`, `round_view.py --vram`, `gpu_busy.py`, `shots_compare.py`. Both restorations of the PoC
  were verified clean.
- 2026-11-29: correctness `c-block-h900`; the bind cache's counters `f1-check-h900`; one switch at a time
  `t-block-h900`, `t-block-h4k`; the glass loop `g1-glass-h900`, `g2-glass-h900`; the memory stories `vc-night-h4k`,
  `vc-night-l1080`, `va-idle-h4k`, `va-idle-l1080`, `vt-turnover-h4k`.
- Not used: three alternated launches of the published package against the new one at 1600x900 (`ab-b2-a1-h900`,
  `ab-b2-b1-h900`, `ab-b2-a3-h900`): the plan they began was replaced by the benchmark above; `queue2-held.json` lists
  the launches it would still have needed.
- The test packages and the short-path worktree they were built in are outside the repository; Codex's briefs and
  reports are in `out/perf1/codex` and `out/sky2/codex`.
