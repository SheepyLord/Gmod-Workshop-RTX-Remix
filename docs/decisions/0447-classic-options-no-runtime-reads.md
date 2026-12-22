# 0447. The classic layer's 15 options no runtime reads are left out, and every runtime build checks the layers

- **Status** Accepted 2026-12-21 (the user: "Review and merge all items"). The user's request of 2026-12-21 to finish R2 (field parity with the classic
  install), item 3 of the four they picked from their "Unshipped work" list; R2's open item since 2026-10-31 (the
  user: "R2 maps the classic layer's 15 obsolete options to their current options").
- **Scope** The runtime part's classic layer (`packages/runtime/layers/classic_remix_defaults.conf`, package only),
  [`tools/remix_defaults.py`](../../tools/remix_defaults.py.md), the new
  [`tools/remix_layer_options.py`](../../tools/remix_layer_options.py.md) and
  [`runtime/build_runtime.ps1`](../../runtime/build_runtime.ps1.md). No runtime patch, no loader change.
- **Report** [r2-parity-report.md](../handover/r2-parity-report.md).

## Context

- The package's Remix defaults are one layer merged from the classic install's `dxvk.conf`, `rtx.conf` and
  `user.conf` ([ADR 0020](0020-classic-rtx-settings-as-defaults.md), [ADR 0021](0021-remix-defaults-in-one-low-layer.md)).
  R6 found 15 of its keys that the runtime of the day did not declare ([R6 report](../handover/R6-report.md)); the
  runtime has merged NVIDIA's `main` three times since (patches 0093, 0106, 0140) and carries patches 0001-0145 and
  0147.
- **The runtime passes over a key it does not declare, and no message says so.** At 0145, and with 0147, no
  `RTX_OPTION`, no `getOption("...")` setting and no dynamic namespace (only `rtx.gpuOverride.*`) names any of the 15.
  The start-up list "Effective Combined Config for DXVK Options" in the runtime's log prints every key of the
  `dxvk.conf` and `rtx.conf` layers, declared or not, these 15 among them; only "Effective RtxOption values" shows what
  the runtime took.
- **The classic install's own runtime ignored them too, as R2 measured it on 2026-10-29.** It ran `d3d9.dll`
  `a8e39d93...`, byte-identical in the classic install and in the package at M5 ([M5 report](../handover/M5-report.md)),
  built on 2026-10-27 from the fork's `gmod-1.6.1` working tree. Patch 0001's snapshot of that working tree (the fork's
  `a39434bb3`, 2026-10-29) declares none of the 15. The DLL confirms 11 of them: seven distinctive strings that cover
  those keys occur 0 times in it, while names it declares do occur. `evMinValue`, `evMaxValue`, `sigma` and `intensity`
  do occur, in other names (the debug view has an `evMinValue` too), so for those four the evidence is the source. The
  15 did not shape the classic picture R2 measured.
- **One of them had counted before.** Until 2026-10-25 the classic install ran an earlier runtime
  (`remix-main+384581b1`, built 2026-08-09) that declared `rtx.occluderTextures`, with the same list set: geometry with
  its one texture was to show the sky until then. That DLL holds none of the distinctive names of the others.
- **Where they came from.** Fourteen are in the RTX fixes' stock `dxvk.conf` (the fixes' nightly `aaefa35`, as
  RTXLauncher installs it, byte for byte), written for NVIDIA's Remix: its histogram auto exposure (7 keys), its local
  tonemapper (4) and its ACES finish (1), which the gmod fork's line replaced with Remix Plus's adaptation auto
  exposure and tonemap operators on 2026-06-21 (`c5740aae5`), and the bloom pair NVIDIA itself replaced on
  2024-06-10 (`ac797fc24`). Remix never rewrites `dxvk.conf`, so they stayed. The fifteenth, `rtx.occluderTextures`,
  was saved into the user's own files by a nightly of another branch of the fork (the sky-occluder category of
  `gmod-ex-plus`, 2026-05-12); its one effective hash is also in `rtx.decalTextures`, so the classic install R2
  measured drew that texture as a decal, as the runtime does now.
- **Everything else in the layer still means what it meant.** The other 213 keys are declared at 0145 with the same
  type, default and enum values as in the classic source and are still read; the only differences are `rtx.skyMode`'s
  new value 2 (Enhanced; the layer's 1 is still the Standard sky) and `rtx.pathMaxBounces`'s default, which the layer
  pins to 12. Of the classic runtime's 1,391 option names only `rtx.eye.irisDepth` is gone (patch 0093 renamed it
  `irisDepthScale`), and no layer sets it.
- **A later runtime could wake them.** NVIDIA's runtime still declares twelve of the 15 (the seven auto-exposure keys,
  the four local-tonemap keys and `rtx.tonemap.finalizeWithACES`), and the fork's nightly lines declare
  `rtx.occluderTextures`. A merge that took one of those would start using values the classic install no longer used.

## Decision

1. **None of the 15 is mapped or brought back for parity.** Parity is the classic picture R2 measured, which did not
   use them. What each was and what the runtime has now:

   | Key | Classic value | What it was | What the runtime has now |
   |---|---|---|---|
   | `rtx.autoExposure.evMinValue`, `evMaxValue` | -3.45, 6 | NVIDIA's auto exposure: the range of the histogram's average EV (defaults -2, 5) | the fork's adaptation model; `rtx.autoExposure.maxExposure` (the layer's 16) limits how far a dark view is brightened; no lower limit |
   | `rtx.autoExposure.useExposureCompensation`, `exposureWeightCurve0`, `1`, `3`, `4` | True; 0.138, 0.759, 0.759, 0.155 | a curve weighting the histogram's exposure levels (default off, points 1) | none |
   | `rtx.localtonemap.boostLocalContrast`, `exposure`, `exposurePreferenceSigma`, `highlights` | True, 0.3, 3, 5 | NVIDIA's local tonemapper, exposure fusion (defaults False, 0.75, 4, 4) | none; the fork's global operators, the layer's `rtx.tonemap.tonemapOperator = 6` (PsychoV17) with its own highlights, shadows and contrast |
   | `rtx.tonemap.finalizeWithACES` | True | NVIDIA's global tone curve finished with ACES (default False) | `rtx.tonemap.tonemapOperator` 1 or 2 (Hill or Narkowicz ACES); the layer selects 6, as the classic install did |
   | `rtx.bloom.sigma`, `intensity` | 0.3, 0.01 | NVIDIA's bloom before 2024-06 (defaults 0.1, 0.06) | the multistep bloom: `rtx.bloom.burnIntensity` (1), `steps` (5), `luminanceThreshold` (the layer's 0.5), as in the classic install |
   | `rtx.occluderTextures` | one hash (and five removals) | another branch's nightly: geometry with these textures shows the sky | none; the hash stays a decal |

2. **They are left out of the layer.** [`tools/remix_defaults.py`](../../tools/remix_defaults.py.md) drops them
   (`INERT`) whatever its inputs say and names the rule in the layer's header; the layer, regenerated from itself,
   holds 213 settings. No effective value changes: in the PoC the runtime's own list of its options away from their
   defaults held the same 159 names and values with the published layer, with the 15 keys at extreme values in the
   strongest `rtx.conf` layer, and with the new layer. That list is the evidence. The pinned frames differed by
   0.60-0.63 levels a channel between the two launches of the published package and by 0.73-0.78 between the first of
   them and the new package's, against 0.57-0.62 within a launch: too little to see, but more than the noise of one
   launch, and the new package was launched only once (the report).
3. **Every runtime build checks the layers.** [`tools/remix_layer_options.py`](../../tools/remix_layer_options.py.md)
   reads the declarations of the tree being built (`RTX_OPTION` calls with their macro-made and constant categories,
   `getOption` settings, dynamic namespaces, the NUMOS library's settings table; nothing in a comment or under `#if 0`)
   and fails when a key of `packages/runtime/layers/*.conf` is not one of them; the weather presets' pasted names, which
   it does not list, are reported as unchecked. `build_runtime.ps1` runs it after its source checks and before
   compiling, also with `-Verify`, so an upstream merge that drops or renames an option a layer sets stops the build;
   GitHub's package workflow runs that script whenever it builds the runtime instead of taking it from its cache. A
   layer changed without a runtime build is checked by hand: [`remix_defaults.py.md`](../../tools/remix_defaults.py.md)
   has the command among its steps, and the test that pins the classic layer names it when it fails. `--list` gives a
   tree's option names, for comparing the trees before and after a merge.
4. **The old intents are the user's to choose, as new work.** The report lists what would bring each back and what
   the player would see; none is needed for parity and each would move the picture away from the classic install's.

## Alternatives

- **Map each key to its nearest current option** (R2's plan of 2026-10-31). Every mapping changes the classic look:
  ACES in place of the PsychoV17 operator the layer selects, a bloom of about a sixth of the classic install's, an
  exposure range the classic install's auto exposure did not have.
- **Keep them in the layer as a record.** Inert today, but a later merge could wake twelve of them; the values are
  kept in this record, the report and the layer's history.
- **Port NVIDIA's auto exposure or local tonemapper.** Days of runtime work for a look the classic install R2 measured
  did not have; left to the user (decision 4).
- **A pinned list of every runtime option name in the repository**, so the gate could check without a runtime tree.
  About 1,900 names to refresh at every runtime change; the build reads the tree it builds, which is the runtime that
  will ship. The price is the check by hand after a layer change between two runtime builds (decision 3).

## Consequences

- No effective value changes, so the picture does not; the layer is 613 bytes smaller and holds only options the
  runtime reads.
- A runtime update that drops or renames an option a packaged layer sets stops `build_runtime.ps1` before compiling,
  with the key and its line, instead of the setting being lost without a word.
- R2 closes with one of its three measures not reached. The classic settings are the defaults (ADR 0020) and every
  option of the classic layer is accounted for; settings persist (ADR 0021) and the requested add-ons ship (R2's
  rounds 4-8). The first measure, the pool rooms rendering like the classic install at a pinned camera, last came out at
  14.90 against 0.60 between repeat captures, on 2026-10-29 ([RESEARCH.md](../RESEARCH.md) section 19): a uniform warm
  cast whose cause was not found. The Remix settings were equal on both sides then, so these options were not its
  cause. It was not repeated: the install was replaced on 2026-10-30 and its captures are gone, so that would need the
  classic install rebuilt from its backup (RESEARCH.md, "Classic map mods as content packs"), which lacks the Remix
  runtime and some of the mods, with the `a8e39d93` runtime.
