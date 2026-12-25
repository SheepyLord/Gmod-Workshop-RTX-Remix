# 0554. Sunlight under water follows the waves

- **Status** Accepted 2026-12-24, in the round "alive".
- **Scope** runtime patches 0172 and 0178 and what RTX Water's native core tells it
  ([0543](0543-rtx-waters-core-the-same-waves-for-less.md)). Package only. Extends
  [0397](0397-rtx-water-looks-like-water.md): its numbers for the water's colour hold for the way to the eye.

## Context

Sunlight crossed the game's water as if it were not there: a shadow ray does not bend, so a pool's ground was lit like
a floor. Rings and wakes were seen in the mirror and nowhere else. Whoever plays with nearly colourless water sees the
ground most of all.

## Decision

1. **RTX Water tells the renderer where the map's water lies and how high its waves are**, through plain C functions
   of `d3d9.dll` (`rtxwater_*`, version 1, `rtx_water_api.h`): copied, bounded, callable from any thread. A wrong call
   changes nothing. Without them nothing of this runs.
2. **The light under water is worked out forwards, in light maps**: a grid over the surface, each cell's light bent at
   its corners, followed to what it meets (one ray for 4 x 4 texels) and spread over the patch it lands on. The maps
   lie where the straight light enters the water, so ground, walls and bodies in between share one map, and flat water
   changes nothing. Four of them, 256 to 2,048 units wide, lie where the camera looks.
3. **The direct light moves the sun's sample to the place where its light enters the water.** Shadows under water fall
   where the bent light puts them, the water takes its colour from the light on the whole way, and nothing of it is a
   guess on the screen.
4. **The light bends as in real water, by 1.333**, whatever the surface's material says. Calm water stays a mirror
   ([0430](0430-rtx-water-is-calm-by-default.md)); only its light has a faint wind of its own (steepness 0.02). The
   net gets softer with the depth and fades under a low sun.
5. **Indirect light knows that it is in the water, too** (`rtx.gmod.water.indirectLight`). In an indoor pool that is
   the difference between a dull tank and a swimming pool.
6. **The sun's light that the waves throw up** plays on walls, bridges and ceilings, from two further maps for the
   mirrored direction. Where a place holds no water a map takes the answer of the water beside it, and none where
   there is none, or every pool under a roof has a glowing rim.
7. **Each map is made only as often as it needs**: over calm water 60 times a second for the finest and 8 for the
   widest, 1.6 times as often while waves run, none when no water is in the picture. Half a minute without water in
   reach has the shaders compiled without the water's code
   ([0527](0527-options-compiled-into-the-path-tracing-shaders.md)), and both versions are prepared at the start.

## Consequences

- The net shows for the sun, or for the moon while it is the brightest distant light. Lamps shine through water as
  before.
- One height of water counts at a place, the one nearest to the camera's height.
- Reflections and indirect light see the ground without the net.
- Ground under coloured water is darker than before, because the light loses its colour on the way in as well.
- On NVIDIA cards water that is not there costs nothing. Cards of other makers run the general shaders everywhere,
  whose first pass has 6 % more code for it.
- Some 75 MiB while water is near (30 with small maps), given back ten seconds after it is out of reach.

## Alternatives considered

- **The net inside murky water, seen from above**: it looked like scratches.
