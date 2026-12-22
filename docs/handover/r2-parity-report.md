# R2: the classic install's last 15 options (report)

The user's request of 2026-12-21 to finish R2, field parity with the classic install: item 3 of the four they picked
from their "Unshipped work" list, R2's open item since 2026-10-31 ("R2 maps the classic layer's 15 obsolete options
to their current options"). Done by Claude in a side session on the branch `r2-parity` (worktree
`out/worktrees/r2p`), from `origin/main` `df0d6799`; that session merged, pushed and published nothing. Reviewed the
same day before the merge: what the review corrected is in the text and [listed at the end](#the-review).
[ADR 0447](../decisions/0447-classic-options-no-runtime-reads.md).

## What R2 was, and what was left

R2 (from 2026-10-29) was to make the field install behave and render like the user's classic RTXLauncher install,
`GarrysMod_RTX_c`; done when "the pool rooms render like the classic install at a pinned camera; settings persist;
the requested add-ons ship". Its eight field rounds of October did most of it: the start-up crash (ADR 0018), the
classic settings as the package's defaults (ADR 0020) in one low layer the player's own files override, so saved
settings persist (ADR 0021), the RTX Remix tab and the guide (ADR 0022), the classic Remix mods, Modern House, the
bundled add-ons and their native modules (ADRs 0023-0028). Left open:

1. **The 15 options.** R6 found that the classic layer (`packages/runtime/layers/classic_remix_defaults.conf`, the
   `high` tier's base) set 15 options the runtime did not declare, and the user asked to map them to their current
   options. Since then the runtime merged NVIDIA's `main` three times (0093, 0106, 0140) and carries 0001-0145.
2. **The pool rooms' warm cast** of 2026-10-29: with the effective Remix values, the hash lists, the pool rooms' own
   mods and the per-map configs equal, the package's frame was warmer than the classic install's blue-grey, 14.90
   against 0.60 between repeat captures ([RESEARCH.md](../RESEARCH.md) section 19). It is
   [still open](#r2s-other-open-point-the-pool-rooms).
3. A public loader release, long done (GitHub releases since R4; the latest loader is 1.1.0).

## The 15 options

### Nothing reads them, the classic install's runtime included

- **The runtime of 0001-0145.** The new [`tools/remix_layer_options.py`](../../tools/remix_layer_options.py.md)
  reads every option declaration of a runtime source tree (the `RTX_OPTION*` calls, with the Moon's macro-made
  categories and the Enhanced weather's named constant; the DXVK and D3D9 settings read with `getOption`; the dynamic
  namespaces; since the review also the NUMOS library's settings table). On the fork's `88998c236` (0145): 1,691 names,
  and 221 more in the NUMOS table; of the packaged layers' 247 keys, exactly these 15 are undeclared. No dynamic
  namespace covers them (only `rtx.gpuOverride.*` exist). No message says a key is unknown. The start-up list
  "Effective Combined Config for DXVK Options" in the runtime's log prints every key of the `dxvk.conf` and `rtx.conf`
  layers, declared or not, and so these 15 too; only "Effective RtxOption values" shows what the runtime took.
- **The classic install's runtime, as R2 measured it on 2026-10-29.** RTX_c ran `d3d9.dll` `a8e39d93...` (338,675,200
  bytes), byte-identical in RTX_c and in the package at M5; it is still in the fork checkout's
  `_CompRelease_x64\src\d3d9`, built on 2026-10-27 from the fork's `gmod-1.6.1` working tree, which patch 0001
  snapshots on 2026-10-29 (`a39434bb3`). In that DLL
  `finalizeWithACES`, `exposureWeightCurve`, `useExposureCompensation`, `boostLocalContrast`, `exposurePreferenceSigma`,
  `occluderTextures` and `localtonemap` occur 0 times, while declared names do (`burnIntensity`, `hueRestore`,
  `stochasticAlphaBlendOpacityThreshold`: 1 each; `samplingRateResolutionExponent`, which only patch 0001's working
  tree declares: 4). Those seven strings cover 11 of the 15 keys. The names of the other four do occur, in other names
  (`evMinValue` 6 times and `evMaxValue` once, which the debug view has too; `sigma` 16, `intensity` 55), so for those
  the evidence is the source: the checker on `a39434bb3` gives the same 15 undeclared keys (plus the low tier's three
  star-map keys, which patch 0004 added afterwards).
- **Its runtime before that had one of them.** Until 2026-10-25 RTX_c ran `remix-main+384581b1` (built 2026-08-09; the
  note in the backup made before that day's update). That DLL holds `rtx.occluderTextures` and none of the other
  distinctive names, and the `rtx.conf` beside it sets the same list, so geometry with that one texture was to show the
  sky until then.
- So **the 15 keys did not shape the classic picture R2 measured**: parity does not need any of them, and mapping one
  to a current option would move the picture away from the classic install's.

### Where they came from

- **Fourteen from the RTX fixes' stock `dxvk.conf`.** The fixes' nightly `garrys-mod-rtx-remixed-nightly-aaefa35.zip`
  ships a root `dxvk.conf` (1,971 bytes, `acbf765d...`, 32 keys) holding exactly these 14 with these values; the
  legacy fixture's archive of an RTXLauncher install has the same file. They were written for NVIDIA's Remix:
  - its histogram auto exposure (`evMinValue`, `evMaxValue`, `useExposureCompensation`, `exposureWeightCurve0`, `1`,
    `3`, `4`), its local tonemapper (`boostLocalContrast`, `exposure`, `exposurePreferenceSigma`, `highlights`) and its
    ACES finish (`rtx.tonemap.finalizeWithACES`), which the fork's line replaced in Kim2091's "Sync Remix Plus onto
    NVIDIA upstream 2522e69a" (`c5740aae5`, 2026-06-21) with Remix Plus's adaptation auto exposure and tonemap
    operators;
  - the bloom pair `rtx.bloom.sigma` and `intensity`, which NVIDIA replaced with the multistep bloom on 2024-06-10
    (`ac797fc24`).

  Remix never writes `dxvk.conf`, so these keys outlived every runtime update.
- **`rtx.occluderTextures`** was saved into the user's own `rtx.conf` or `user.conf` by a nightly of another branch
  of the fork: the sky-occluder category of `gmod-ex-plus` ("occluder category", `cdee64782`, 2026-05-12; "textures on
  geometry that should act as a sky occluder ... show the sky instead"). The public RTXLauncher nightly of 2026-10-30
  declares it, as the classic install's runtime until 2026-10-25 did; the user's own build that followed does not. The
  classic list is one hash, `0xC8B5FA72B85EADC1`, with five removals of the kind Remix's texture menu writes; that hash
  is also in `rtx.decalTextures`, so the classic install R2 measured drew the texture as a decal, as the runtime does
  now.

### What each was and what the runtime has now

| Key | Classic value | What it was (NVIDIA's default) | What the runtime has now |
|---|---|---|---|
| `rtx.autoExposure.evMinValue`, `evMaxValue` | -3.45, 6 | the range of the histogram's average EV (-2, 5) | the fork's adaptation model; `rtx.autoExposure.maxExposure` (the layer's 16) limits how far a dark view is brightened; no lower limit |
| `rtx.autoExposure.useExposureCompensation`, `exposureWeightCurve0`, `1`, `3`, `4` | True; 0.138, 0.759, 0.759, 0.155 | a curve weighting the histogram's exposure levels (False, 1) | none |
| `rtx.localtonemap.boostLocalContrast`, `exposure`, `exposurePreferenceSigma`, `highlights` | True, 0.3, 3, 5 | the local tonemapper, exposure fusion (False, 0.75, 4, 4) | none; the fork's global operators, the layer's `rtx.tonemap.tonemapOperator = 6` (PsychoV17) with its own highlights, shadows and contrast |
| `rtx.tonemap.finalizeWithACES` | True | the global tone curve finished with ACES (False) | `rtx.tonemap.tonemapOperator` 1 or 2 (Hill or Narkowicz ACES); the layer selects 6, as the classic install did |
| `rtx.bloom.sigma`, `intensity` | 0.3, 0.01 | the bloom before 2024-06 (0.1, 0.06) | the multistep bloom: `burnIntensity` (1), `steps` (5), `luminanceThreshold` (the layer's 0.5), as in the classic install |
| `rtx.occluderTextures` | one hash, five removals | another branch's nightly: geometry with these textures shows the sky | none; the hash stays a decal |

NVIDIA's `main` of 2026-12-17 still declares twelve of them (the seven auto-exposure keys, the four local-tonemap
keys, `rtx.tonemap.finalizeWithACES`), and the fork's nightly lines declare `rtx.occluderTextures`: a later merge
that took one of those would wake the classic values.

### Everything else in the layer

The other 213 classic keys are declared at 0145 with the same C++ type and default as in the classic source, every
enum type's body unchanged, and none lost its uses (a whole-word count of each name outside its declaration, both
trees). The two differences: `rtx.skyMode` gained the value 2 (Enhanced, patch 0108; the layer's 1 is still the
Standard sky) and `rtx.pathMaxBounces`'s default went from 4 to 12 (patch 0013; the layer pins 12). Of the classic
runtime's 1,391 option names, only `rtx.eye.irisDepth` is gone at 0145 (NVIDIA's merge 0093 renamed it
`irisDepthScale`); no layer sets it. 301 names are new, the NUMOS table's aside. The field's and the PoC's own root
`rtx.conf` and `user.conf` set none of the 15, and the checker finds every key they set declared, the NUMOS settings in
the library's table (574 keys in the four files on 2026-12-21).

## What the branch changes

- **The layer leaves the 15 out.** [`tools/remix_defaults.py`](../../tools/remix_defaults.py.md) drops them
  (`INERT`) whatever its inputs say and names the rule in the header. The layer, regenerated from itself and imported
  with `inputs.py`, holds 213 settings and is 613 bytes smaller; it regenerates byte for byte. The package built from
  the branch differs from the published item in two of its 2,462 files, by size and CRC: the manifest (same size; the
  version and the layer's hash) and the layer. (The review adds the low tier's file, one comment.)
- **Every runtime build checks the layers.** `runtime/build_runtime.ps1` runs `tools/remix_layer_options.py --tree
  <its tree>` after its source checks and before compiling (also with `-Verify`; in GitHub's package workflow whenever
  that builds the runtime instead of taking it from its cache): a key of `packages/runtime/layers/*.conf` that the tree
  does not declare stops the build with the key and its line. Keys under a prefix whose names it does not list (the
  weather presets' pasted names) are reported as unchecked. **After a layer change without a runtime build it has to be
  run by hand**: [`remix_defaults.py.md`](../../tools/remix_defaults.py.md) has the step. `--list` prints a tree's
  option names, to compare the trees before and after a merge.
- Tests: [`test_remix_layer_options.py`](../../tools/tests/test_remix_layer_options.py.md) (14 since the review: each
  form of declaration, commented-out and disabled ones, the NUMOS table, the failures, the unchecked families, linked
  folders, `--list`, the build script's call before compiling and before `-Verify` returns, refusals),
  a new case in [`test_remix_defaults.py`](../../tools/tests/test_remix_defaults.py.md) (the 15 left out, their
  neighbours kept, no packaged layer holding one), the classic layer's new pin in `test_runtime_tiers.py`.

After the work the branch was rebased onto `origin/main` `7682c1cd` (runtime patch 0147,
[ADR 0445](../decisions/0445-old-api-clients-material-extensions-read-at-their-own-size.md)): on the fork's
`ff35942b2` (0001-0145 and 0147) the check reads the same 1,691 names and finds all 232 layer keys declared, and the
Python tests pass again on the rebased branch (3,072). The shared documents were merged with both sides kept.

## In the PoC

One hold of `out\r10\poc.lock` (2026-12-21 02:18-02:28), the PoC on the public build, the loader built from the branch.
A scratch driver (`out/r2/r2run.py` in the worktree) backed up the PoC's `cfg/client.vdf` and `server.vdf`, installed
each package with `poc_session.py install --allow-local ... --replace-config`, ran gm_construct with `--addons
--extra=-insecure --camera 823,-657,-79,0,0,0 --hide-hud`, the sky held (`nativeloader_sky_time_passes 0`,
`nativeloader_sky_time noon`, `nativeloader_weather_seconds 0`, `nativeloader_weather clear`), 30 s to settle and three
captures 3 s apart, then uninstalled with the PoC's own manifests and wrote the vdf files back.

- **A1**: the published package `0.0.0-dev.20261221044831+b44e1046` (the classic layer with the 15 keys).
- **A2**: the same install, started with `DXVK_RTX_CONFIG_FILE=nl_r2_inert.conf`, a copy of the PoC's `rtx.conf` with
  the 15 keys added at values that would change the picture a lot if anything read them (the auto exposure's EV range
  10-12 with a zero weighting curve, local tonemap exposure 8 and highlights 0, `finalizeWithACES` False, bloom sigma 5
  and intensity 10, the classic occluder hash). With no package `rtx.conf` layer, the loader passes the variable
  through, so this file is the strongest `rtx.conf` layer; the runtime log says "Using config paths from
  DXVK_RTX_CONFIG_FILE: nl_r2_inert.conf ... Found config file".
- **B1**: the package built from the branch, `0.0.0-dev.20261221091518+abe72d74` (the layer without them).

| Run | Effective values (non-default) | Of them the 15 | Differs from A1 | Two frames of the run | Last frame against A1's | Mean RGB |
|---|---|---|---|---|---|---|
| A1 | 159 | none | | 0.57, 0.57 | | 110.69, 127.47, 145.18 |
| A2 | 159 | none | none | 0.60, 0.60 | 0.61 (0.04 % of pixels by more than 8) | 110.72, 127.58, 145.09 |
| B1 | 159 | none | none | 0.62, 0.61 | 0.73 (0.07 %) | 110.78, 127.56, 145.34 |

The effective values are the runtime's own list at start-up ("Effective RtxOption values (after all config layers
and migrations)", only options away from their defaults): the same 159 names and values in all three. That is the
evidence that nothing changed. (The list above it in the log, "Effective Combined Config for DXVK Options", has 300
entries in A1 and A2 and 285 in B1: it prints undeclared keys too.) The frame differences are the mean absolute
difference per channel in levels of 255. Over all pairs of captures they are 0.57-0.62 within a run, 0.60-0.63 between
A1 and A2, 0.73-0.78 between A1 and B1, and 0.74-0.79 between A2 and B1: too little to see, but more for B1 than within
a run or between the two runs of the published package. B1 was one launch, so the captures do not show whether that is
chance. Every run quit normally, with three window captures (`PrintWindow`) and no Lua error; the uninstall verified
2,902 files of the PoC with no difference, its `rtx.conf` and `user.conf` hashed the same before and after, and the
vdf files were written back. Evidence: the worktree's `out/r2/ev` (each run's `remix-dxvk.log`, captures, status) and
`out/r2/r2-ab-sheet.png`.

## What would need real work

None of this is needed for parity, and each would move the picture away from the classic install's. Listed for the
user to choose as new work:

| What | Cost | What the player would see |
|---|---|---|
| NVIDIA's histogram auto exposure as a second mode (the 7 auto-exposure keys) | A runtime patch porting NVIDIA's pass (histogram, weighting curve, EV range) beside the fork's adaptation model, its options, menu rows in six languages, tuning in the PoC: two to three days | Exposure that adapts differently between dark and bright places: the histogram's average held between EV -3.45 and 6 and weighted by the classic curve, in place of the fork's adaptation with its 16x limit; how different would need the PoC |
| NVIDIA's local tonemapper (the 4 local-tonemap keys and the ACES finish) | A runtime patch porting its passes (luminance, exposure weights, the blend pyramid, the final combine) into the fork's post chain beside its operators, options, menu rows, translations, tuning: about three days | A local "HDR" look: highlights pulled down and shadows lifted region by region and local contrast boosted, finished with ACES (the local tonemapper's own default), in place of the classic install's single PsychoV17 curve |
| The sky-occluder category (`rtx.occluderTextures`) | A runtime patch porting the nightly's category (the primary and reflected-ray resolvers, the category flag, the menu row), extended to the Enhanced sky: about a day | Nothing until a texture is tagged; then the sky through that geometry. The classic list's one texture is a decal, which would show the sky, so it would not be carried over. No installed Remix mod in the field or the PoC uses the category (none of their conf files, 597 `.usda` files or binary `.usd`/`.usdc` files names it) |
| ACES or a fainter bloom as layer values (no runtime work) | One line each in the layer: `rtx.tonemap.tonemapOperator` 1 or 2; `rtx.bloom.burnIntensity` about 0.17 (the old 0.01 against NVIDIA's old default 0.06) | ACES's contrast and colour in place of PsychoV17's; much less glow around lights than the classic install had |

My recommendation: none of them.

## R2's other open point, the pool rooms

R2's first measure, the pool rooms at a pinned camera against the classic install, **was not reached**. Its last value
is 14.90 against 0.60 between repeat captures of the classic install (2026-10-29), a uniform warm cast. Every effective
Remix value was equal on both sides then, so none of these options caused it; its cause was not found (left open there:
the classic install's other 23 Remix mods and local add-ons, and the older game build).

It was not repeated. The user replaced `GarrysMod_RTX_c` with this project on 2026-10-30, and the October captures (the
worktree's `out/round2`) are gone. A backup of the classic install exists ([RESEARCH.md](../RESEARCH.md), "Classic map
mods as content packs"), but it was made after the loader had gone in: it has the settings files, the add-ons' saved
settings, 28 add-on folders and 21 Remix mod folders, no Remix runtime, and fewer mods than the 29 the install loaded in
October. A comparison would take the classic install rebuilt from that backup with the `a8e39d93` runtime from the fork
checkout, and would be approximate. The package has also moved away from the classic look since then, on the user's own
decisions (the Enhanced sky by default, ToPBR, the tiers), so it would measure those too.

## Not tested, and limits

- The runs were on the PoC (the public build) with gm_construct only; not in the field install, not on other GPUs.
- `build_runtime.ps1` was not run on a full runtime tree: this branch changes no runtime source, the live fork tree
  r17 holds another session's patch 0147, and a fresh tree needs the submodules and clones. The check ran on the
  fork's 0145 and classic sources (extracted with `git archive`), and the test pins where the script calls it. The
  review ran the check, not the script, on two full trees with their clones ([below](#the-review)).
- The checker reads declarations, not their effect: a declared option the runtime no longer uses would pass. For the
  classic layer that was checked by hand for this round (the use counts above).

## For the merge

- Numbers: ADR 0447 is the brief's; no runtime patch. The branch sits on `origin/main` `7682c1cd`.
- AGENTS.md's status sentence ("R2 ... in progress") and its "latest is" chain, and ADR 0447's status, are left to the
  coordinating session.
- A merge to `main` publishes the package (two of the runtime part's layers changed): the content differs from the
  item's.

## The review

Before the merge (the user, 2026-12-21: "Review and merge all items") three readers went over the branch, and a fourth
checked their findings against the code and the data. The change itself held: nothing reads any of the 15, the layer is
the earlier one without them, and the three logs list the same 159 values. What was corrected:

- **The check counted what the compiler does not see.** An option left in a comment or under `#if 0` passed as
  declared, and a comment between an option's arguments could hide a live one. Both are read as the compiler reads them
  now, nested conditions included. No such case exists in today's sources; NVIDIA's of 2023 had four commented-out
  options.
- **The Enhanced sky's settings are checked too**, against the NUMOS library's table in the tree: a deprecated or
  misspelt one is undeclared. They were reported as unchecked before.
- **`--list` prints names only.** Its prefix lines had been counted as an option: 301 names are new since the classic
  runtime, not 302.
- **A layer changed without a runtime build was checked by nothing**, and six of the nine earlier commits to the layers
  were of that kind. The step is in `remix_defaults.py.md` and `packages/README.md` now, and the test that pins the
  classic layer names it when it fails. It stays a step by hand: the tests have no runtime source.
- **The low tier's file** still described the texture cut `rtx.lowMemoryGpu` made before patch 0140. Its comment says
  what the option does now ([RESEARCH.md](../RESEARCH.md)).
- **Statements that were wrong or too strong**: the 15 "never" shaped the classic picture (its runtime until 2026-10-25
  had one of them), "nothing logs an unknown key", none of the 15 names in the classic DLL, frames as far apart as two
  of one launch, a comparison that "can no longer be taken", and two counts. The tier test's document and
  [TESTING.md](../TESTING.md) still had the 15 keys in the layer.

The check no longer follows the USD kits linked into the source, so a run takes under a second instead of ten and more.
On the two full patched trees of that day (0147 with the ice halos; the same with the damage mask and the FSR fix) it
finds all 232 layer keys declared, among 1,917 and 1,918 option names.
