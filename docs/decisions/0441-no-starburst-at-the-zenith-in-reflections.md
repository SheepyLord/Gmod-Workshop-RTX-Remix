# 0441. No starburst at the zenith in reflections and refractions

- **Status** Accepted 2026-12-20, the user's "Approved, merge and publish". Found by the coordinating session while
  testing [ADR 0440](0440-rtx-waters-camera-starts-in-the-water-under-the-surface.md) on gm_construct's lake: straight
  down at calm RTX Water the sky's reflection had a starburst of streaks at the zenith's mirror image, and straight up
  from under the water the refracted sky had the same at the zenith.
- **Scope** Runtime patch 0144 (the Enhanced sky's host in the runtime fork). No loader, companion or package Lua
  change. Extends [ADR 0267](0267-the-enhanced-sky-is-the-numos-library-as-a-second-sky.md) and
  [ADR 0300](0300-the-enhanced-ground-seen-through-glass.md); supersedes nothing.
- **Report** [zenith-starburst-report.md](../handover/zenith-starburst-report.md).

## Context

- **Where a reflection's clouds come from.** The camera's own sky takes its clouds from the library's screen cloud
  pass, marched per pixel. A ray that leaves the scene after a reflection or a refraction takes them from the
  library's reflection cloud dome ("Fast Cloud Reflections"): `numosPsrSky` and `numosVisibleSky` for PSR misses
  (`numos_psr_sky.slangh:42-43`, `numos_visible_discs.slangh:139-142`) and the library's `evalSkyRadiance` for the
  other secondary misses, all through `sampleCloudDomeLutSmooth(..., cloudDomeDirToUv(direction), 0)`.
- **The dome's mapping.** NUMOS bakes it each frame (a quarter of its rows by default) into 256 x 256 RGBA16F over the
  whole sphere, keyed by azimuth (u) and a signed elevation `l * |l| * pi / 2` with `l = 2v - 1` (the pinned library's
  `atmosphere_common.slangh`, `cloudDomeUvToDir` and `cloudDomeDirToUv`), which crowds its rows toward the horizon.
  Rows lie `2 pi |l| / 256` radians apart, 1.41 degrees at the top, and columns `cos(elevation)` of 1.41 degrees of arc
  apart: 0.017 degrees in the top row (89.3 degrees). Above 45 degrees, and below -45, a texel is taller than wide.
- **The cause.** The bake (`cloud_secondary_lut.comp.slang`) marches one direction per texel with a fresh jitter each
  frame and blends a quarter of it into the texel's history, so each texel keeps a residue of its own. The reader's
  cubic B-spline is 0.58 texels wide each way: 0.8 degrees along the meridian and almost nothing across it next to the
  pole. Every texel there is drawn as a streak pointing at the pole, and the clouds overhead in every mirror, window
  and water surface as a starburst. A CPU model of the bake and the reader draws the same picture.
- **Reproduced in the PoC** (the public build, gm_construct's lake, noon with the clock stopped, calm RTX Water at its
  defaults, the Enhanced sky, drifting cumulus overhead): the starburst straight down at the water and straight up from
  under it, as reported; the camera's own sky straight up from land has none.

## Decision

1. **A copy of the dome whose polar rows are blurred along the azimuth.** After NUMOS's `beginFrame`, which bakes the
   dome and its mips, a fork pass (`numos_dome_zenith.comp.slang`) writes a copy in which every row within 45 degrees
   of the zenith or the nadir is blurred around its ring with a Gaussian of `0.577 * sqrt(r^2 - 1)` columns, where `r`
   is the row's span over its columns' span (`numos_dome_zenith.h`): with the reader's own B-spline the footprint is
   then as wide across the meridian as along it. Rows within 45 degrees of the horizon are copied unchanged, and a
   row wraps without taking its first column twice. The copy's six mips are rebuilt (Gaussian) as the library
   rebuilds its own.
2. **The readers take the copy.** The ray tracing passes and the sky composite bind it in the dome's place
   (`BINDING_SKY_CLOUD_SECONDARY_LUT`, `COMPOSITE_SKY_CLOUD_SECONDARY_LUT_INPUT`); on a frame without it (the option off,
   Fast Cloud Reflections off, no dome) they bind the library's dome as before.
3. **`rtx.atmosphere.numos.cloudDomeZenithFilter`**, on by default, turns the copy off and releases it.
4. The library stays unmodified (ADR 0267, ADR 0272): its own passes read their own dome.

## Alternatives

- **Change the dome's mapping or bake in the library** (an octahedral map, a separate zenith cap). The library is
  pinned unmodified, and its own readers would change with it.
- **Taps on a disc around each reader's direction.** A cost on every PSR miss, and a fixed pattern of taps near the
  pole draws a pattern of its own; the copy filters 256 x 256 texels once a frame.
- **Bake a zenith cap with the library's march.** Sharper clouds overhead than the dome has anywhere, but the march
  needs the library's whole set of resources and its interleave and history; the dome's resolution at 45 degrees
  is what reflections show elsewhere.
- **Blur in the library's dome in place.** Its texels carry their own history: a blur there would be blurred again
  every frame the bake skips a row.

## Consequences

- Clouds overhead in a reflection or a refraction are soft and round, at the dome's own resolution near the pole
  (about 1.4 degrees), instead of radial streaks; the dome nearer the horizon, and so every reflection that looks at
  the sky below 45 degrees, is the same to the bit. The camera's own sky never read the dome and is unchanged.
- Measured in the PoC with the filter switched inside each launch: the mean difference between neighbouring samples on
  rings 1, 2, 4 and 8 degrees from the zenith, over the ring's mean, fell from 0.0013, 0.0032, 0.0064, 0.0065 to
  0.0002, 0.0003, 0.0011, 0.0025 in the reflection and from 0.0014, 0.0036, 0.0051, 0.0065 to 0.0003, 0.0005, 0.0011,
  0.0028 in the refraction; a second launch's reflection 0.0012, 0.0030, 0.0052, 0.0093 to 0.0008, 0.0017, 0.0024,
  0.0035. The camera's own sky: 0.0001, 0.0003, 0.0005, 0.0015 and 0.0001, 0.0003, 0.0005, 0.0013. Under a thick static
  deck the streaks were faint and changed little. In the fork's unit test, rings below 43 degrees read the same values
  to the bit.
- Cost: one 256 x 256 dispatch a frame (rows within 45 degrees of the horizon copy one texel; the top rows take up to
  256 taps) and a five-level mip chain; 0.7 MB of video memory with the Enhanced sky.
- The Standard sky has a dome of its own with the same mapping (256 x 128, sampled bilinearly); this change does not
  touch it.
