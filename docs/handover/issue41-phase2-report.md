# GitHub issue 41, phase 2: bullet holes painted by the Model Hotloader's natives (2026-12-21)

Phase 2 of [issue41-hotloader-damage-plan.md](issue41-hotloader-damage-plan.md), started on the user's "Start phase 2"
of 2026-12-21 after [phase 1](issue41-phase1-report.md). Built by Claude on the branch `issue41-plan`, merged on
2026-12-22 ([the merge](issue41-phase4-report.md#the-merge)).
[ADR 0444](../decisions/0444-bullet-holes-painted-by-the-hotloaders-natives.md) (Accepted). The feature is still off
and not announced (the user's decision of 2026-12-20): nothing in the game shoots holes yet; test commands do, behind
`mmdhl_damage_test` (0). No changelog line, no loader change, no runtime change (phase 1's patch, 0152 since the merge, is used as it is).

## What was built

- **The natives** (`packages/model-hotloader/source/bullet-damage.patch`; `Source.md` lists every file):
  - `native/damage.hpp`, `native/damage.cpp`: the search, the brush, the masks, the damaged-triangle sets and the name
    rule ([ADR 0444](../decisions/0444-bullet-holes-painted-by-the-hotloaders-natives.md) 1-6).
  - `native/rtx_damage_mask_api.h`: a byte-identical copy of the runtime's C types (phase 1 promised it; a test checks
    it against patch 0152). The exports are resolved from the process's `d3d9.dll`; without them, or at another API
    version, a shot is refused and nothing else changes.
  - `native/renderer.cpp`: the split draw. A part with holes draws its other triangles as they are, then its damaged
    ones with the part's mask set by `rtxmask_SetForDraws` on the thread that draws, right after the bind, cleared
    after the draws and a flush. Index lists and buffers of each pass are per instance and damage revision.
  - `native/module.cpp`: `DamageAvailable`, `DamageHit`, `DamageProbe`, `DamageClear`, `DamageInfo`, `DamageStats` (client).
  - `tests/damage_tests.cpp`: CTest `damage`.
- **Lua**: `mmd_hotloader/lua/mmdhl/damage.lua` ([its page](../../packages/model-hotloader/mmd_hotloader/lua/mmdhl/damage.lua.md)):
  `mmdhl_damage_shoot [radius] [depth] [fray] [tearable]`, `mmdhl_damage_clear`, `mmdhl_damage_stats`, each refusing until
  `mmdhl_damage_test` is 1. The add-on's autorun includes it on the client; the render guard's list of the package's Lua
  files names it.
- **Rebuilt natives**: the four binaries and both records from `tools/ci/build_hotloader.ps1` (release 2.3.1, build
  `295c54957050-20261221T081157Z`), imported with the changed sources.

## Decisions taken while building

- **Where the cut starts** (the plan's "first tearable part the shot meets"): the first tearable surface along the line,
  but only within `through` (8 Source units) of the first surface. The PoC's shot into the face met the front hair
  first and tore nothing; a bare arm in front of a shirt still lets the shirt tear (C++ test).
- **The gutter texels**: bilinear filtering reads texels outside a UV island at its edge, so a hole across a seam
  would keep a half-texel strip of cloth. Texels no triangle of the part covers, within a texel of a painted triangle,
  take its nearest point (a coverage map per mask, made with it).
- **A mask a shot made and left untouched is released at once**: a part whose triangles come near the line but whose
  texels the hole and its fringe never reach would otherwise hold a mask and two draws for nothing.
- **No GPU-palette skinning** (the plan's note): RTX Remix never draws a character with hardware skinning (the
  renderer blocks it at the first draw under the fixed-function renderer, `renderer.cpp` 749), and masks exist only
  under RTX Remix.
- **More names**: the test character's own part names showed simplified Chinese words the first rule missed (face,
  teeth, head, tail, expression, neck), and pants and head scarves; they are in, with a test of each kind.

## Tests

- **C++** (`mmdhl_damage_tests`, 205 checks, all pass; the Hotloader's full CTest 44 of 45, the 45th
  `character_import_worker`, which fails in this repository's copy because its script is not kept): a plane with
  stretched UVs (the hit, both windings, a miss, a short ray; a hole round in 3D at 0.7 and whole at 1.4 units in both
  directions; the fringe darker nearer the hole; the dirty rectangle tight around every changed texel; the touched
  triangles; a second identical shot changing nothing), a sleeve over an arm (only the sleeve tears by the default rule,
  its far side kept; every part tearing cuts the arm's near side only), a bare arm in front of a shirt (the shirt tears;
  not with `through` 0.5), mirrored UVs (only the shot patch's triangles damaged, a second shot on the other patch adds
  its own without touching the first patch's, the earlier list kept for queued draws, a miss changing nothing, clear,
  a refused mask, an instance's masks going with it, no runtime), an untouched mask released, a moving bone (hit
  through posed chunk boxes, nothing where it rests, missed with boxes left at rest, found by the exhaustive test, the
  hole in the cape's own texels), a UV seam (cut on both sides of `u` 0/1), a gutter (the texel beside the island's
  edge cut, three texels out whole) and the name rule. A mutation check: with the gutter fill turned off in the build
  tree's copy, the gutter check fails.
- **Python**: [`test_hotloader_damage.py`](../../tools/tests/test_hotloader_damage.py.md) (5 tests) and
  [`test_runtime_damage_mask.py`](../../tools/tests/test_runtime_damage_mask.py.md) (the header copy).
- **The release gate** (`tools\test.ps1 -Config Release`): conventions OK; Python 3,070 + 105 + 40 + 29 tests OK; C++
  62 of 64. `nl_loader_update_bin` and `nl_loader_update_main` timed out removing a scenario's folder after it passed
  ("synthetic observer exit and cleanup") while the machine ran other sessions' games and the PoC; run again alone,
  both passed. The branch changes nothing in the loader.
- **In the PoC** (a test package built from the branch, the public build, gm_construct, 1280x720, `mat_queue_mode 2`:
  the game's own queued rendering), with the character the add-on comes with, which has her own RTX PBR. A temporary
  server add-on spawns her as a frozen ragdoll; a client probe shoots through `DamageHit` from a fixed camera. Five
  launches:
  - **Run 01** found the probe's mistake: a Model Hotloader ragdoll with the source backend is a `prop_ragdoll`
    carrier, not `mmdhl_ragdoll`; the probe looked for the wrong class. Fixed; nothing of the feature involved.
  - **Run 02** (one character): holes in the dress where the shots went, ragged with smooth alpha-tested edges and a
    darker fringe; through them the dress's unlit inside (the albedo view shows her skin there, which no light reaches);
    in the roughness view the cloth's woven roughness runs unchanged to each hole's edge: the PBR is kept. A shot into
    the face met the front hair first and tore nothing; a shot beside her missed. `mmdhl_damage_shoot` from the player's
    eye at 128 units cut the dress (1,811 texels, 1.8 ms). Unfrozen, she fell and the holes stayed on the cloth; a clear
    removed them. Counters: 55,764 draws masked and all 55,764 bound, no set without a draw, no stale draw; after the
    clear 0 masks, all 6 texture slots released, and no further draw masked. The renderer drew 43,379 masked passes and
    49,576 intact ones.
  - **Run 03** (two copies side by side, one view, two captures before as a noise floor): on the copy never shot,
    pixels changed by more than 32 stay at the floor (0.024 % against 0.014-0.021 %); the shot copy's holes show
    (0.122 % against 0.004 %) and are gone after the clear (0.013 %). Its frame time after the clear was 46 ms
    (median) against 8.1 ms before: not reproduced in runs 04 and 05 (below).
  - **Run 04** (as 03, with the Hotloader's own counters each frame and two later samples):

    | | mean ms | median | Hotloader CPU ms | upload ms | draw calls | binds | buffer updates |
    |---|---|---|---|---|---|---|---|
    | before | 7.46 | 7.26 | 1.94 | 1.30 | 94 | 74 | 74 |
    | 6 parts with holes | 7.76 | 7.54 | 2.08 | 1.38 | 103 | 83 | 80 |
    | cleared | 8.21 | 7.95 | 2.22 | 1.49 | 94 | 74 | 74 |
    | 15 s later | 7.57 | 7.39 | 1.95 | 1.31 | 94 | 74 | 74 |
    | 40 s later | 7.75 | 7.62 | 1.90 | 1.27 | 94 | 74 | 74 |

    Per frame and per 300-frame sample, with both characters' vertices uploaded every frame (they follow their Source
    bones). The holes cost the Hotloader about 0.14 ms of CPU and 17 KB of upload a frame; the frame times move within
    the samples' spread.
  - **Run 05**: run 03's probe again, nothing changed: 8.08 ms before (median 7.73), 8.40 ms with holes (8.24) and
    8.01 ms after the clear (7.95); every masked draw bound (16,461), none without a draw, all six slots released. After
    the clear the shot copy's pixels are back at the floor where the holes were; what still differs from the first
    capture is the sky's moving clouds at the top of the frame.
- **Time per shot** (runs 03 and 04): the model's chunk index is built once, 21-22 ms at the first shot or probe of a
  model, then a probe costs 0.27-0.29 ms; shots 0.9-8.5 ms, most of it painting (the 8.3 ms shot cut 16,212 texels of a
  leaf ornament and 4,296 of the dress) and a new mask's coverage map. CPU copies: 7.9 MB for the six damaged parts.

## What was not tested, and limits

- Hardware skinning paths, the edge (outline) pass and the stream path's masked draw: the PoC's characters drew through
  the live buffers only. The stream path sets the mask the same way around its draws and flushes.
- A mirrored garment in a game: the C++ test covers it; the test character has no mirrored sleeves to shoot. Many of her
  leaves share texels: a shot through several leaves cuts the shared texels for each, so every damaged leaf shows the
  union of the holes there.
- Large triangles: a triangle is damaged as a whole, so a sock of 483 triangles had 245 of them in its masked pass after
  one shot (the mask still cuts only the hole).
- The first shot at a model pays its chunk index (about 21 ms); phase 3 can build it when a character spawns.
- Depth 2 cut the dress's inner skirt and the pants under it too; what a hole shows (an inner layer or the inside) is a
  setting of phase 3.
- Players: nothing goes over the network yet; another client sees no hole.
- The 46 ms of run 03: the machine is shared, and other sessions' game copies ran games during these runs (two copies
  had eleven games open after run 04). Runs 04 and 05 repeated the steps and measured 8.0-8.2 ms after the clear, and
  run 04's counters show no rebuild or extra upload after it. Run 03's steady 46 ms (median 46.0, 90th percentile 48.0)
  is not explained by anything in the test; another game on the same GPU is the likely cause.

## Next

Phase 3 (the user's word first): hits in the game (a server hook on carriers, the network message, the client call),
the settings with the user's defaults (hole size and fray, holes per character, mask resolution, cut through to inner
layers, who takes damage, clear), their translations; the chunk index built at spawn.
