# 0730. The radiance cache learns the light itself, not the light divided by a surface's colour

Proposed 30 December 2026 UTC. Package only: one line in the renderer's settings. No renderer, no loader change.

## Context

On gm_construct a shaded doorway was lit warmly after the map's start and by the sky alone after a tour of seven views
([report](../handover/pr64-review-report.md#known-limits)). A shaded wall and a character's face did the same.

On NVIDIA cards the bounced light comes from NVIDIA's neural radiance cache. The same view without a cache
(`rtx.integrateIndirectMode` 0) says what is right: **the warm light is real, and the cache loses it**, close to an imported
character in the sun. The empty lawn, a white plate and a game model in the same place do no harm.

The renderer lets the cache learn the light that leaves a surface **divided by what the surface reflects**
(`rtx.neuralRadianceCache.learnIrradiance`, on since 2025; NVIDIA's own library has it off). What a surface reflects is taken
times its opacity (`calcBaseReflectivity`, `albedoToAdjustedAlbedo` in `brdf.slangh`). A see-through texel, as at the tips of hair or in lace,
so reflects next to nothing. The cache still counts it as a surface before the path goes on through it, and credits it with
all the light from behind. A texel counts from an opacity of 0.004 on, so that light can be multiplied by some 250. A few such
samples upset the network for the whole scene: too dark on walls and lawn, too bright on arms and clothes. How wrong it is
changes with what the view has trained it on, which is why a tour could change it.

The doorway with one character, a cache started anew four times for each setting, in steps of 255 against the picture without a
cache (two of those differ by 0.2):

| Setting | Mean error of the scenery | Worst block of 144 |
|---|---|---|
| **As it was** | **7.9, 7.0, 11.6, 7.5** | 10 to 22 |
| Told to expect ten times the brightness (`maxExpectedAverageRadianceValue` 25) | 0.6, 0.6, 0.5, 0.5 | 3 to 4 |
| **Without the division** | **0.3, 0.4, 0.4, 0.4** | 3 to 4 |
| Both | 0.5, 0.4, 0.5, 0.6 | 3 to 4 |

With see-through surfaces left out of the scene (`rtx.enableAlphaBlend` off) the setting as it was is right as well: 0.9, and 2 in the
worst block, instead of 7.6 and 16.

## Decision

The package sets **`rtx.neuralRadianceCache.learnIrradiance = False`** for everybody, in the generated layer (`RADIANCE_CACHE` in
[`remix_defaults.py`](../../tools/remix_defaults.py.md)). A player's own `rtx.conf` still overrides it.

## Considered

- **More expected brightness instead** (25 for 2.5) was the first attempt. It makes the outliers weigh less and does not remove them.
  The average luminance of these scenes is 0.2 to 0.5, so 2.5 was never too little.
- **Clamping what the cache is trained with** (`luminanceClampMultiplier` 4 or 40) changed nothing: 7.7 and 7.5. The light is not too
  bright before the division.
- **A patch of the renderer** that adds the light passing through (1 - opacity) to what the cache divides by. It would keep the
  division for opaque textures, for a new `d3d9.dll`. The places below show nothing that the division is needed for.
- **Starting the cache anew after a tour**, or not keeping it over a jump of the view
  ([0461](0461-the-radiance-cache-stays-over-a-camera-cut.md)): a cache that starts anew is wrong as well.

## Consequences

**Nothing got worse by more than the scatter of the pictures.** Mean error against the picture without a cache, the cache kept from place to place:

| Where | As it was | Without the division |
|---|---|---|
| gm_construct, ten places without a character | 0.86 | 0.85 |
| gm_csgoagency, nine places without a character | 2.63 | 2.59 |
| Four rooms of gm_construct | 3.63 | 3.68 |
| Night on gm_construct, a character two metres away (scenery) | 0.13 | 0.10 |
| gm_csgoagency, nine places with a character close to the camera (scenery) | 2.76 | 2.53 |
| **gm_flatgrass, a character close to the camera in the sun (scenery)** | **21.2, and 21.3 after a tour** | **0.3 and 0.4** |

**The report's procedure with the changed file itself**, two characters at the doorway, no setting touched by hand (scenery, mean
error and worst block; the shaded wall in red, green and blue):

| | As it was | With the change | The truth |
|---|---|---|---|
| After the start | 5.2 / 17, wall 95 110 117 | 0.4 / 2, wall 101 117 124 | wall 101 117 124 |
| After a tour of seven views | 6.9 / 13, wall 94 108 114 | 0.5 / 2, wall 102 118 124 | |
| After a second tour | 8.2 / 14, wall 93 106 113 | 0.4 / 2, wall 102 117 124 | |

The doorway itself is 27, 29, 29 each time; the truth is 26, 27, 27.

**Frame time and memory are the same**, in windows of five seconds taken in turn: 3.52 ms as it was and 3.51 now on gm_construct at 1080p, 5.40
and 5.45 on gm_csgoagency (5.15 and 5.14 in the quietest pair), 8.09 ms with either at 4K (eight pairs). Video memory was between
0.05 GB less and 0.01 GB more.

**The cache's presets of the medium and low tiers** suffered little at the doorway: 1.2 and 0.8, and 0.6 and 0.7, as it was; 0.8 and 0.6, and 0.6 and 0.6,
with the change (a cache started anew twice each).

The switch is compiled into the ray tracing shaders ([0527](0527-options-compiled-into-the-path-tracing-shaders.md)), so the first start after the
update prepares them once more in the background. The renderer's own default stays on: a test that starts `d3d9.dll` without
the package's settings still shows the fault. Cards without the cache (AMD, Intel) never had it.
