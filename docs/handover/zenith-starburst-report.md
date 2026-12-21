# The zenith starburst in reflections, and a lens flare (2026-12-20)

Claude, a side session of the coordinating session, on the branch `claude/vibrant-wing-ab3375`: runtime patches 0144
and 0145, [ADR 0441](../decisions/0441-no-starburst-at-the-zenith-in-reflections.md) and
[ADR 0442](../decisions/0442-a-lens-flare-from-the-sun.md). Merged into `main` as one commit on the user's "Approved,
merge and publish" (see [The publication](#the-publication)). The runtime fork's commits are on the fork clone's local
branches `claude/zenith-dome` (`7b1452fc9`) and `claude/lens-flare` (`88998c236`), not pushed: the patches in
`runtime/patches` are what the build applies.

## The starburst

### What was seen

While testing ADR 0440 on gm_construct's lake (the copy of the public build, noon, calm RTX Water), the sky's
reflection straight down at the water had a starburst of streaks at the zenith's mirror image, and the refracted sky
straight up from under the water had the same at the zenith.

### The cause

- The camera's own sky takes its clouds from NUMOS's screen cloud pass, marched per pixel. Every ray that leaves the
  scene after a reflection or a refraction takes them from the library's reflection cloud dome: `numosPsrSky`
  (`src/dxvk/shaders/rtx/pass/numos/numos_psr_sky.slangh` 42-43), `numosVisibleSky` (`numos_visible_discs.slangh`
  139-142) and the library's `evalSkyRadiance`, through `sampleCloudDomeLutSmooth(..., cloudDomeDirToUv(dir), 0)`.
- The dome is 256 x 256 over the sphere, keyed by azimuth and a signed elevation `l * |l| * pi / 2`
  (`submodules/numos/shaders/numos/lib/atmosphere_common.slangh` 633-652). Its rows crowd toward the horizon: beside
  the poles a texel is 1.4 degrees tall and, in the top row, 0.017 degrees wide.
- The bake (`cloud_secondary_lut.comp.slang` 137-174) writes one jittered march per texel, blended into its history,
  so each texel keeps its own residue, and the reader's cubic B-spline (679-702) is 0.58 texels wide each way: 0.8
  degrees along the meridian, almost nothing across it next to the pole. Each texel becomes a streak toward the pole.
- A CPU model of the bake and the reader draws the same starburst, and blurring each row past 45 degrees around its
  ring removes it (the scratch model is not kept; the fork's unit test does the same with the shipped header).

### The fix (0144)

After NUMOS's `beginFrame` (which bakes the dome), `numos_dome_zenith.comp.slang` writes a copy whose rows within 45
degrees of a pole are blurred around their ring with a Gaussian of `0.577 * sqrt(r^2 - 1)` columns (`r` = the row's
span over its columns' span; `numos_dome_zenith.h`), which makes the reader's footprint as wide across the meridian as
along it. Other rows are copied; the copy's six mips are rebuilt; `rtx_numos.cpp` binds the copy for the ray tracing
passes and the composite. `rtx.atmosphere.numos.cloudDomeZenithFilter` (default True) turns it off. The library is
not changed.

### Tests

- The fork's `test_numos_dome_zenith` (also built and run by the gate's
  [`test_runtime_dome_zenith.py`](../../tools/tests/test_runtime_dome_zenith.py.md)): the rows the filter acts on, its
  width, its response to the azimuthal harmonics, and rings around the zenith read as the shader reads them from a dome
  of one jittered value per texel: the roughness between neighbouring directions falls from 0.0066 to 0.00003 half a
  degree from the zenith, 0.0046 to 0.00045 at 8 degrees, 0.0049 to 0.00094 at 15; rings below 43 degrees read the
  same values to the bit.
- `build_runtime.ps1`'s shader binding check: 717 declarations at 0144, 718 at 0145, no mismatch.

### Measured in the PoC

Three launches of a package built from this branch (0144 only) in the PoC (the public build), gm_construct, the probe
`out/zenith-starburst/zenith_probe.lua` (in the main checkout's git-ignored `out`, with the runner `zenrun.py`) through
`poc_session.py` and the shared lock, the filter switched inside each launch with `RTXDebug.Remix.SetConfig`, 1280 x
720 window captures. Evidence: `out/zenith-starburst/ev/run02/zen-02` and `ev/run03/zen-03`, each with
`analysis.json` from `analyse.py`; the sheets `zenith-before-after.png` and `lens-flare-off-on.png`.

| Rings 1, 2, 4, 8 degrees from the zenith (roughness / ring mean) | off | on |
|---|---|---|
| Reflection, straight down from 72 units, drifting cumulus (launch 2) | 0.0013, 0.0032, 0.0064, 0.0065 | 0.0002, 0.0003, 0.0011, 0.0025 |
| The same, launch 3 | 0.0012, 0.0030, 0.0052, 0.0093 | 0.0008, 0.0017, 0.0024, 0.0035 |
| Refraction, straight up from 160 units under the surface (launch 2) | 0.0014, 0.0036, 0.0051, 0.0065 | 0.0003, 0.0005, 0.0011, 0.0028 |
| The camera's own sky, straight up from land (never reads the dome) | 0.0001, 0.0003, 0.0005, 0.0015 | 0.0001, 0.0003, 0.0005, 0.0013 |

Under a thick static deck (72% cover, no wind) the streaks were faint and the rings changed little. The pictures:
`zen-02/shot-16` (off) against `shot-15` (on), the reflection; `shot-18` against `shot-17`, the refraction.

### Pitfalls met

- **This PoC keeps the Standard sky.** `nativeloader_sky_enhanced 0` was saved in the copy by an earlier session; the
  first two launches ran the Standard sky, on which the switch does nothing. The probe now sets the Enhanced sky and
  puts the saved value back. The copy also keeps `nativeloader_weather clear`.
- **The weather follows the game's.** NUMOS cloud options set from Lua hold only with
  `rtx.atmosphere.numos.weather.followGame` off.
- **`jpeg` in a probe makes Steam show a toast over the window capture.** The probe uses the runner's capture alone.
- **Two captures of one view with one setting differ by 7-13 of 255** (the water, exposure, the clouds' detail), so a
  whole-image difference cannot show that the sky below 45 degrees is unchanged; the unit test's rings can.

### Not tested

The Standard sky's own dome (256 x 128, read bilinearly) has the same mapping and likely the same streaks; no clouds
lay over the lake in the Standard sky's weather here, and the fix does not touch it: the user wants it for the
Enhanced sky only (see The publication). VR, other maps, 4K and mirrors and windows other than water were not run;
they read the same dome.

## The lens flare

The user's request during this work: "Also, please implement lens flare effect (can be turned off)."

### The design (0145)

- One compute pass after motion blur and before tonemapping (`fork_lens_flare.comp.slang`, the hook
  `fork_hooks::dispatchLensFlare` in `rtx_fork_lens_flare.cpp`), while the brightest distant light (the sun under
  either RTX sky, or a map's own sun) lies in front of the camera within the image.
- **Visibility from the image**: each workgroup reads the light's disc on a 16 x 16 grid from the HDR image; the share
  of it brighter than `rtx.postfx.lensFlareThreshold` (32) after exposure is how much of the sun shows (geometry,
  clouds and haze included), and its mean colour is the sun's. The pass never writes within the disc plus 1.5 pixels,
  so every workgroup reads the same pixels: one dispatch, no storage.
- **The flare** (`fork_lens_flare_shapes.h`): eight ghosts of a six-bladed aperture along the line through the image's
  centre (one only a rim), wider in red than in blue; a faint ring around the sun; six diffraction spikes and finer
  rays. Designed in display brightness and divided by the tonemapper's exposure.
- **Switches**: `rtx.postfx.enableLensFlare` (on; it also needs `rtx.postfx.enable`), `lensFlareIntensity`,
  `lensFlareGhosts`, `lensFlareStarburst`, `lensFlareThreshold`; the Remix menu's post effects have the first four, in
  six languages; the RTX Remix tab's **Lens flare** row (beside Post effects) sets the switch, kept like the tab's
  other Remix rows (ADR 0044). Not drawn in VR or on a poster's tiles.

### Tests

- The fork's `test_lens_flare` (built and run by the gate's
  [`test_runtime_lens_flare.py`](../../tools/tests/test_runtime_lens_flare.py.md), which also checks the hook's place,
  the gates, the options' rows, the translations and the tab's row): every pixel the pass reads lies inside the zone it
  never writes (400 positions and radii, worst 0.71 pixels past the radius against 1.5), the aperture, the dispersion,
  six spikes at right angles to the blades, the strength rule, and the whole flare at most 0.43 times white outside the
  sun's disc.
- Both catalogs: the Remix menu's 4,330 texts translated in each of the six languages, the companion's two new texts.

### Measured in the PoC

One launch of a package with 0001-0145 (`out/zenith-starburst/ev/lens01/lens-01`, probe `lens_probe.lua`; the dev
and x86-64 copies' runs in `ev/dev01` and `ev/x6401`), gm_construct, the Enhanced sky, the clock stopped at 15:00 (the sun 48.8 degrees high), clear weather, the switch toggled inside the
launch: s01/s02 the sun at the centre on/off, s03/s04 the sun 22 degrees right and 9 up on/off (ghosts, ring and spikes
with it on, none off), s05 the sun in the lower left (ghosts over a wall, as lens ghosts lie), s06 the sun in a corner,
s07 overcast (the sun's glow through the deck and no flare), s08/s09 the sun 1.2 degrees high behind the map's outer
wall (no flare). The sunset colour was not captured: the low sun was behind the wall.

### Not tested

The RTX Remix tab's row in a game (it sets the same option through `RemixConfig.SetConfigVariable`, which the fixes'
policy allows for `rtx.postfx.*`); the Remix menu's rows; frame generation; the moon at night; the Standard sky and a
map's own sky; VR and posters (skipped by design). The look is a first tuning; its intensities are options.

## The gate

`tools\test.ps1 -Config Release` in `<main>/out/worktrees/zen` at `fdfd93b3`: repository conventions, 64 of 64 CTest
tests, 3,057 Python tests (15 skipped), all passed. Each of the four PoC launches ended with the loader uninstalled and
the PoC verified vanilla against its own depot manifests (2,902 files).

## The publication

The user's "Approved, merge and publish": the branch's commits squashed into one commit on `main`, `6dfe3081` (the
intermediate 0144-only `d3d9.dll` stays out of Git LFS), then the checks before an upload (ADR 0399):

- `tools\test.ps1 -SkipNative` on the squash: conventions and 3,057 Python tests (15 skipped), after the full Release
  gate above on the same code (only these documents' words changed since).
- The package `0.0.0-dev.20261221042844+d21d91a7` (3,553,794,797 bytes, SHA-256
  `7d7a1dfff6eb7374ba0daa659e5eb48921dc3128b5fb1685872e12db93cf3690`, checked by the built `nlctl`) and its 2,463
  unpacked files clean in Windows Defender (`av_check.py --copy`).
- The same package in the dev build's copy (build 27327625) with the lens flare probe: all nine shots, the flare on and
  off as in the PoC, no Lua error, the copy verified against its own manifests after the uninstall (2,861 files); and
  in the x86-64 copy: the same, no Lua error. There the first uninstall was refused while the game was still closing and
  ran again a minute later; that copy has no manifests of its own, so its check against the current x86-64 build's lists
  the older build's files as before.

Pushed as `82a2a54d` (with the record of these checks) and published by the push's hook as
`0.0.0-dev.20261221044831+b44e1046`: content digest `d92dd88ba8ff47ed41f06be147b9e418821ae74f937b26bfb8f83b68ffcc0b7d`,
the checked package's; Steam's record of item 3829070317: 3,553,794,797 bytes, updated 2026-12-21 04:49 UTC.

Not pursued: the Standard sky's own dome has the same polar mapping and was not checked with clouds overhead. Asked
whether to check it, the user answered (2026-12-20): "No, only it should only support the enhanced sky."
