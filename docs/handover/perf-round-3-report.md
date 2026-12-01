# Performance round 3: the open candidates, the trade-off options, and the player model selector's crash

Claude, 2026-12-01. The user's request of 2026-12-01: "Address the remaining points in the performance optimization
list, also, address the most recent crash when opening the player model selector in the field game. Avoid in-game
test that takes extremely long time. If you find other issues and points to address when you are working, also
address them in this run. Update to workshop when you finish." Later the same morning: "please do the work yourself,
avoid using CodeX, this applies for other sub sessions. If CodeX is running, pack its work for you to take over."
Built on `perf-round-3`.

**Measured** means read in a game session or a build of this work. **Inferred** means worked out from measured numbers
and the code, and not shown by an A/B.

## State

Merged to `main` as `7cf07034` (one commit on `0bc9c17d`; the history is on `perf-round-3`) after `tools\test.ps1
-Config Release` passed (the repository's conventions, 35 of 35 native tests, 2,364 Python tests; the conventions and
Python tests again on the final tree), and uploaded to item 3829070317 as `0.0.0-dev.20261201165924+33e113f0`, as the
user asked ("Update to workshop when you finish"). Its content digest, `a36c552177294a71`, is the package's that rounds
A and B and the guard's last launch tested; its change note is the CHANGELOG entry. Not yet tried in the user's own
game; the guard's field test is opening the player model selector there.

## What was built

| Change | Where | Who |
|---|---|---|
| The engine guard refuses a render matrix pop that would empty its stack, logs the caller and the running Lua, and traces the pops before the next refusal; test switches for the game | [`engine_guard/matrix_guard.*`](../../engine_guard/README.md), ADR 0292 | Claude |
| Runtime patch 0132: less work per D3D9 draw on the submitting thread (category memo, the draw record moved, geometry jobs published with one check), each behind a live option, and a counter | `runtime/patches/0132-*.patch`, ADR 0293 | Codex started it (task R5, stopped at the user's word); Claude reviewed, finished, tested and measured it |
| Runtime patch 0133: merged acceleration structures whose content did not change are reused (0.4-0.6 ms a frame at 4K), a live option and a counter | `runtime/patches/0133-*.patch`, ADR 0294 | Codex started it (task R6, stopped unbuilt); Claude finished, built, tested and measured it |

## The player model selector's crash

**What the field had (measured, the dump of 2026-12-01).** GMod's "Engine Error" window, `CUtlStack::EnsureCapacity
ran out of memory!`, then exit 0xC0000409, when Sandbox's player model window opened; the first field session with
the optimised fixes' module (ADR 0291), and the only dump of about 170 with that text. Unwound with `.pdata`: the main
thread in `CMatQueuedRenderContext::BeginQueue`, whose `InitializeFrom` copies the hardware render context's eleven
matrix stacks into the queued context at each frame's start; the first, the view stack, had no entry. GMod's
`PopMatrix` pops while a stack holds one entry or more, so a pop that takes the base entry is silent and the game stops
one frame later, far from its cause. The facts and offsets are in
[RESEARCH](../RESEARCH.md#the-player-model-selectors-crash-one-render-matrix-pop-too-many-2026-12-01-claude).

**What causes it (measured in the PoC, partly).** GMod refuses unmatched Lua camera closers itself ("cam.End3D
underflow" and the others; the PoC printed three), so one pop too many comes from native code. Not reproduced with the
selector, an imported character as player model and the published package; none of this repository's native code or
the fixes' patches pops the view stack. The culprit is not known.

**The fix (ADR 0292).** The engine guard wraps `PopMatrix` in both render contexts' vtables (found by RTTI and the
code's shape, never by address) and refuses a pop when the current stack holds one entry or fewer; every other pop runs
the engine's code. The first eight refusals go to `garrysmod/data/native-loader/matrix-stack-guard.log` with the
caller (module+offset) and the running Lua; after a refusal the main thread's pops of that stack made while Lua runs
are kept and listed with the next one, since the refused pop is often the stack owner's own last pop. The console
names each new caller once.

**Proof in the game (measured, PoC, gm_construct, the selector open).** A test switch makes the main thread's next view
pops happen twice, as a native caller with one pop too many would:

| Launch | What happened |
|---|---|
| Guard passive (`-nl_matrix_guard_passive`: refuses nothing) | The field's window, `CUtlStack::EnsureCapacity ran out of memory!`, with the first doubled pops; after OK the game ended with 0xC0000409, as the field's did |
| Guard active | Six pops refused (all `engine.dll` +0xe62ad, the engine's own view pop), the game went on and quit normally; the log listed the traced pops |
| Final package, guard active | Six pops refused, the game went on and quit normally; the trace lists five Lua frames per pop, naming the panel's `cam.End3D` in `lua/vgui/dmodelpanel.lua` and the RTX fixes' map markers' in `cl_map_markers.lua` |

## Candidate 3: less runtime work per draw (runtime patch 0132, ADR 0293)

**What it is.** Three changes to the D3D9 thread's per-draw work, each with a live switch (default on, off is the
earlier path), plus a counter: a memo of each texture's category flags (`rtx.memoizeDrawTextureCategories`), the draw
record moved instead of copied into and out of the draw queue (`rtx.moveDrawCallState`), geometry jobs published with
one capacity check (`rtx.streamlineGeometryJobSubmission`); `rtx.logDrawPreparation` counts. Codex wrote it (task R5)
and had built it when it was stopped; Claude reviewed it (the memo's inputs are only the hash, the camera flag and the
sets, all of whose copies clear it; the fields a move empties are rebuilt before the next draw reads them; the queue's
single producer and release store), committed it and ran its unit tests (`test_texture_category_memo`,
`test_d3d9_draw_submission`, `util_threadpool`, `test_worker_idle`: pass; the unit configuration's `slangpy` GPU test
and its dxbc include path fail as before, unrelated).

**Measured (round A: PoC, gm_csgoagency at 1920x1080 on the 8 GB settings, the processor sets the frame; one launch,
each state two 10 s windows, the game's frames).**

| Switched off | With it (ms) | Without it (ms) | Saved (ms) | Spread of two windows of one state (ms) |
|---|---:|---:|---:|---:|
| All three | 12.87 (76.7 FPS) | 13.26 (74.6 FPS) | 0.39 | 0.38 (the launch's first toggle, noisier) |
| The category memo | 12.59 | 12.83 | 0.23 | 0.06 |
| The record moved | 12.57 | 12.68 | 0.11 | 0.07 |
| The jobs published once | 12.55 | 12.64 | 0.09 | 0.07 |

The three alone add up to 0.43 ms, the all-three switch shows 0.39 ms: about 3 % more frames where the processor
limits. The pictures of each state against the other differ by 1.24-1.31 (mean luma difference, 0-255), against
1.23-1.42 between pictures of the same state minutes apart: the same picture. **Inferred:** at 4K, where the GPU sets
the frame, the frame time does not change; the work is saved on the processor. The counter's numbers were not taken:
the launch's harness set it without the restore value the debug module asks for, so it stayed off (frame times are
unaffected).

## Candidate 4: merged acceleration structures reused (runtime patch 0133, ADR 0294)

**What it is.** Static meshes merged into shared bottom-level acceleration structures were built in full every frame
while nothing moved. Codex's reading of the code (task R6, stopped unbuilt): one changing member sends its whole
bucket through the pool, an attached opacity micromap keeps the content hash from skipping the build, and the view
model's clone marks itself updated every frame. The change: changing world props get buckets of their own, and a
bucket whose inputs (geometry revision, transforms, instance identity, buffers, opacity micromap binding) match last
frame's keeps its structure with no build, update or size query (`rtx.reuseMergedBlas`, live, default on;
`rtx.logMergedBlasStats` counts). Claude finished it (the option rows, the fork's notes), built it on top of patch 0132,
ran `test_merged_blas` (pass) and committed it.

**Measured (round B: PoC, 3840x2160, the GPU sets the frame; one launch per map, each state two 10 s windows; the
game's frames, frame generation on).**

| Scene | With reuse (ms) | Without (ms) | Saved (ms) | Spread of two windows of one state (ms) |
|---|---:|---:|---:|---:|
| Modern House's courtyard, first pair only (see below) | 16.70 (59.9 FPS) | 17.10 (58.8 FPS) | 0.40 | - |
| gm_csgoagency | 16.41 (61.0 FPS) | 17.00 (58.9 FPS) | 0.59 | 0.12 |
| gm_csgoagency at 1920x1080 on the 8 GB settings (round A) | 12.60 | 12.66 | none (the processor sets the frame) | 0.06 |

Corrected after the merge: another session built a package from 09:26:15 to 09:26:43, inside the courtyard's second
pair (16.55 with reuse, 17.42 ms without, and the launch's one long-frame outlier of 31.4 ms), so only the first pair
counts there; the merge's text gave 0.64 ms and fewer long frames from both. gm_csgoagency's launch was undisturbed
and had the foreground throughout: 0.59 ms, and no clear change in the 99th percentile (23.5 and 21.6 ms with reuse,
23.0 and 23.6 ms without). The trade-off windows began after the build had ended.
The runtime's counters, over each launch's windows in either state: on gm_csgoagency without reuse 99.0 % of the merged
triangles were built (about half a million a frame, round 1's figure), with it 0.7 % (the rest reused, changing props
refit); in the courtyard 2,316 builds (90.6 M triangles) in the windows without reuse against 102 (6.4 M) in the
longer time with it. The held physics gun's structure is reused while the camera is still. The pictures: 0.95 against
a floor of 0.75-0.99 in the courtyard, 1.04 against 1.05 between two pictures of one state on gm_csgoagency.

**What was checked of its correctness (measured).** Every launch changes map (gm_construct to the test map) with reuse
on; Modern House RTX's replacement meshes and materials are in the courtyard; switching opacity micromaps off and on
(round B) rebuilt their cache under reuse (190 to 379 MiB) with the pictures inside the floor; R6's own launch:
gm_construct at 1600x900, a prop spawned in view every 3 s (falling, tumbling) and every other one undone, the switch
off and on twice: the launch ended normally, no Lua error and no runtime error beyond the 28 `GetShaderModule` lines
every launch has at start-up; the props drew in both states; with reuse the changing props' buckets were built or
refit (340 builds, 3,596 refits) while the static ones were reused (107,516 reuses against 144 builds, when a prop came
or went), without it the static buckets were built 2,181 times. Not checked: VR's two eyes, a camera cut, the capture
tool.

## The options with a trade-off (measured; nothing changed)

Round B, Modern House's courtyard at 3840x2160 with the settings every tier uses for these (32 initial light samples,
4 spatial samples, 4 radiance cache training iterations, opacity micromaps on, frame generation at two presented
frames per rendered one; the low and medium tiers only cap the micromaps' budget at 512 and 1,024 MB). Each option
switched off and on twice in one launch, a picture of each state:

| Option | Rendered frame (ms) | Rendered FPS | VRAM | Still picture | What it costs |
|---|---|---|---|---|---|
| Opacity micromaps off (`rtx.opacityMicromap.enable`) | 17.21 to 17.82 (spread 0.82) | 58.2 to 56.3 | 0.37 GiB less (379 MiB of micromaps) | change 0.82, floor 0.75-0.99 | slower; only for a card that runs out of memory |
| 8 initial light samples instead of 32 (`rtx.di.initialSampleCount`) | 17.20 to 16.61 (0.09) | 58.2 to 60.1 | none | 0.76 | more noise with many lights and in motion (inferred) |
| 2 spatial samples instead of 4 (`rtx.di.spatialSamples`) | 17.28 to 16.80 (0.06) | 58.1 to 59.6 | none | 0.76 | more noise where lighting converges (inferred) |
| 2 radiance cache training iterations instead of 4 (`rtx.neuralRadianceCache.targetNumTrainingIterations`) | 17.48 to 16.87 (0.11) | 57.6 to 59.4 | none | 0.93 | indirect light slower to follow changes (inferred) |
| Frame generation off (`rtx.dlfg.enable`) | 17.17 to 15.33 (0.25) | 58.3 to 65.4 | 0.25 GiB less (176 MiB of targets) | 0.77 | half the presented frames: about 117 to 65 a second (inferred from two per rendered frame) |

A still picture cannot show what the three sampling options cost: noise in motion and slower convergence. Their
savings were measured one at a time; together they would save about 1.5 ms (inferred, not measured). None is built
as a default. **The user's decision (2026-12-01): keep them as they are.** Do not propose them again unless the user
asks; a later look would need them in motion. The two left from round 1, characters' textures
compressed on the GPU and a smaller Enhanced sky for the low tier, were not measured in this round.

## Other things found and fixed in this run

- Codex's two workers (R5, R6) were stopped at the user's word and their work kept (`out/perf1/codex/README-takeover.md`
  in the main checkout: patches, Codex's notes, its unit tests); every running linked session was told not to use
  Codex.
- The harness's Engine Error watcher posted `IDOK` to the game's error box, which did not close it; it now clicks the
  box's button (scratch tool, not tracked).
- A measuring run cancelled after it had taken the PoC was restored by hand with the harness's own restore (clean).

## Ideas for the next loader release

- None new in this round. Round 1's stand: nlctl's long paths; thread placement on this computer's two unlike CPU halves.

## Limits

- **The PoC is not the user's game:** none of the user's add-ons, the characters without their PBR packs, the PoC's
  own `user.conf`. The selector's crash was not reproduced there; the guard's proof is the test switch.
- **One launch per map and setting** (round A: 9 minutes; round B: 17 minutes; both inside the user's 20 minutes):
  the two rounds inside each launch are the repetition. Time passes in the sky during a launch, so the default state's
  frame time drifts across the launch (16.6 to 17.5 ms in the courtyard); each option is compared only with its own
  default windows, which alternate with it.
- **The foreground:** the game's window had it in round A and in round B's gm_csgoagency launch; in Modern House it
  lost it during the first window without reuse and stayed without it, which raises absolute times but not the
  comparisons (both states alternate under the same conditions). No other game ran during the rounds, and the release
  gate was stopped for them.
- **"Without" is the new build with its switch off,** not the published package; that each switch restores the earlier
  path is read from the code.
- **Not measured:** R5's per-draw cost from its counter (round A's harness left the counter off), the three sampling
  options together, the trade-offs in motion, an 8 GB card's own GPU, a slower processor, multiplayer, VR.
- The machine restarted at 04:30 during the round; round B ran after it, from the same package.

## Evidence

In the main checkout's `out/perf1` (ignored by git): `matrix-20261201`, `matrix2-20261201`, `matrix3-20261201` (the
guard's launches, its logs and the Engine Error watcher's), `r56a-l1080`, `r56b-h4k` (the measuring rounds),
`r6c-h900` (R6's correctness launch), the picture sheets `r56a-sheet.jpg`, `r56b-modern-sheet.jpg` and
`r56b-agency-sheet.jpg` (made by `shot_sheet.py`, the tables by `r56_view.py`), `codex/` (Codex's briefs, packed work
and notes), the crash's copies in `out/crash-20261201`.
